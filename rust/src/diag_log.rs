use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Mutex;
use std::thread::JoinHandle;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use once_cell::sync::Lazy;

use crate::config::resolve_data_dir;

const MAX_LOG_FILE_BYTES: u64 = 2 * 1024 * 1024;
const FREEZE_THRESHOLD_MS: u64 = 5_000;
const FREEZE_REPEAT_MS: u64 = 15_000;
const SLOW_FFI_WARN_MS: u64 = 250;

static MONO_EPOCH: Lazy<Instant> = Lazy::new(Instant::now);

static LOG_FILE_STATE: Lazy<Mutex<LogFileState>> = Lazy::new(|| Mutex::new(LogFileState::default()));

static LAST_HEARTBEAT_MS: AtomicU64 = AtomicU64::new(0);
static WATCHDOG_PAUSED: AtomicBool = AtomicBool::new(false);
static WATCHDOG_STOP: AtomicBool = AtomicBool::new(false);
static FREEZE_ACTIVE: AtomicBool = AtomicBool::new(false);
static FREEZE_STARTED_MS: AtomicU64 = AtomicU64::new(0);

static LAST_BREADCRUMB: Lazy<Mutex<String>> = Lazy::new(|| Mutex::new(String::new()));
static ACTIVE_FFI: Lazy<Mutex<Option<(&'static str, u64)>>> = Lazy::new(|| Mutex::new(None));
static WATCHDOG_THREAD: Lazy<Mutex<Option<JoinHandle<()>>>> = Lazy::new(|| Mutex::new(None));

#[derive(Default)]
struct LogFileState {
    path: Option<PathBuf>,
}

fn mono_ms() -> u64 {
    MONO_EPOCH.elapsed().as_millis() as u64
}

/// Formats the current UTC wall clock as `YYYY-MM-DDTHH:MM:SS.mmmZ` without extra crates.
fn format_utc_now() -> String {
    let dur = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    let total_secs = dur.as_secs();
    let millis = dur.subsec_millis();
    format_unix_millis(total_secs, millis)
}

fn format_unix_millis(total_secs: u64, millis: u32) -> String {
    let days = (total_secs / 86_400) as i64;
    let sod = total_secs % 86_400;
    let hour = sod / 3_600;
    let minute = (sod % 3_600) / 60;
    let second = sod % 60;

    // Howard Hinnant's civil_from_days algorithm (UTC Gregorian calendar).
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe as i64 + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + i64::from(month <= 2);

    format!("{year:04}-{month:02}-{day:02}T{hour:02}:{minute:02}:{second:02}.{millis:03}Z")
}

pub fn default_log_path(override_dir: Option<&Path>) -> PathBuf {
    resolve_data_dir(override_dir)
        .join("logs")
        .join("agy_client.log")
}

pub fn init_log_path(override_dir: Option<&Path>) -> PathBuf {
    let path = default_log_path(override_dir);
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(mut guard) = LOG_FILE_STATE.lock() {
        guard.path = Some(path.clone());
    }
    path
}

pub fn current_log_path() -> Option<PathBuf> {
    LOG_FILE_STATE
        .lock()
        .ok()
        .and_then(|guard| guard.path.clone())
}

fn write_raw_to_path(path: &Path, entry: &str) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(meta) = fs::metadata(path) {
        if meta.len() >= MAX_LOG_FILE_BYTES {
            let prev = path.with_file_name("agy_client.prev.log");
            let _ = fs::remove_file(&prev);
            let _ = fs::rename(path, &prev);
        }
    }
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path) {
        let _ = file.write_all(entry.as_bytes());
        let _ = file.flush();
    }
}

pub fn log_line(level: &str, tag: &str, message: &str) {
    let path = match LOG_FILE_STATE.lock() {
        Ok(guard) => match &guard.path {
            Some(p) => p.clone(),
            None => return,
        },
        Err(poisoned) => match &poisoned.into_inner().path {
            Some(p) => p.clone(),
            None => return,
        },
    };
    let ts = format_utc_now();
    let sanitized = message.trim_end_matches(['\r', '\n']);
    let mut out = String::with_capacity(ts.len() + level.len() + tag.len() + sanitized.len() + 16);
    for (idx, line) in sanitized.split('\n').enumerate() {
        let clean = line.trim_end_matches('\r');
        if idx == 0 {
            out.push_str(&format!("[{ts}] [{level}] [{tag}] {clean}\n"));
        } else {
            out.push_str(&format!("  | {clean}\n"));
        }
    }
    if out.is_empty() {
        out.push_str(&format!("[{ts}] [{level}] [{tag}]\n"));
    }
    write_raw_to_path(&path, &out);
}

pub struct FfiCallGuard {
    fn_name: &'static str,
    started_ms: u64,
    track_slow: bool,
}

impl FfiCallGuard {
    pub fn enter(fn_name: &'static str) -> Self {
        let started_ms = mono_ms();
        let track_slow = !matches!(
            fn_name,
            "agy_core_free_string" | "agy_core_stop_server" | "agy_core_shutdown"
        );
        if fn_name != "agy_core_free_string" {
            if let Ok(mut guard) = ACTIVE_FFI.try_lock() {
                *guard = Some((fn_name, started_ms));
            }
        }
        Self {
            fn_name,
            started_ms,
            track_slow,
        }
    }
}

impl Drop for FfiCallGuard {
    fn drop(&mut self) {
        if self.fn_name != "agy_core_free_string" {
            if let Ok(mut guard) = ACTIVE_FFI.try_lock() {
                if guard.is_some_and(|(name, _)| name == self.fn_name) {
                    *guard = None;
                }
            }
        }
        if self.track_slow {
            let elapsed = mono_ms().saturating_sub(self.started_ms);
            if elapsed >= SLOW_FFI_WARN_MS {
                log_line(
                    "WARN",
                    "SLOW_FFI",
                    &format!("{} took {}ms on caller thread", self.fn_name, elapsed),
                );
            }
        }
    }
}

pub fn record_heartbeat(breadcrumb: &str, paused: bool) {
    let now = mono_ms().max(1);
    let was_frozen = FREEZE_ACTIVE.swap(false, Ordering::SeqCst);
    let freeze_started = FREEZE_STARTED_MS.load(Ordering::Relaxed);
    WATCHDOG_PAUSED.store(paused, Ordering::SeqCst);
    LAST_HEARTBEAT_MS.store(now, Ordering::SeqCst);
    if !breadcrumb.is_empty() {
        if let Ok(mut guard) = LAST_BREADCRUMB.try_lock() {
            guard.clear();
            guard.push_str(breadcrumb);
        }
    }
    if was_frozen {
        let stalled = now.saturating_sub(freeze_started);
        log_line(
            "WARN",
            "UI_RECOVERED",
            &format!("UI heartbeat resumed after {stalled}ms (breadcrumb={breadcrumb})"),
        );
    }
}

pub fn start_watchdog<F>(snapshot_fn: F)
where
    F: Fn() -> String + Send + Sync + 'static,
{
    let mut slot = match WATCHDOG_THREAD.lock() {
        Ok(g) => g,
        Err(p) => p.into_inner(),
    };
    if slot.is_some() {
        return;
    }
    WATCHDOG_STOP.store(false, Ordering::SeqCst);
    let handle = std::thread::Builder::new()
        .name("agy-watchdog".to_string())
        .spawn(move || {
            let mut last_report_ms: u64 = 0;
            while !WATCHDOG_STOP.load(Ordering::Relaxed) {
                std::thread::sleep(Duration::from_millis(1000));
                if WATCHDOG_STOP.load(Ordering::Relaxed) {
                    break;
                }
                if WATCHDOG_PAUSED.load(Ordering::Relaxed) {
                    continue;
                }
                let last_hb = LAST_HEARTBEAT_MS.load(Ordering::Relaxed);
                if last_hb == 0 {
                    continue;
                }
                let now = mono_ms();
                let stalled = now.saturating_sub(last_hb);
                if stalled < FREEZE_THRESHOLD_MS {
                    continue;
                }
                let first_report = !FREEZE_ACTIVE.swap(true, Ordering::SeqCst);
                if first_report {
                    FREEZE_STARTED_MS.store(last_hb, Ordering::Relaxed);
                } else if now.saturating_sub(last_report_ms) < FREEZE_REPEAT_MS {
                    continue;
                }
                last_report_ms = now;

                let active_ffi = match ACTIVE_FFI.try_lock() {
                    Ok(guard) => match *guard {
                        Some((name, since)) => {
                            format!("{name} ({}ms)", now.saturating_sub(since))
                        }
                        None => "none".to_string(),
                    },
                    Err(_) => "LOCKED".to_string(),
                };
                let breadcrumb = match LAST_BREADCRUMB.try_lock() {
                    Ok(guard) if !guard.is_empty() => guard.clone(),
                    Ok(_) => "<none>".to_string(),
                    Err(_) => "LOCKED".to_string(),
                };
                let snapshot = snapshot_fn();
                log_line(
                    "ERROR",
                    "UI_FREEZE",
                    &format!(
                        "UI thread stalled for {stalled}ms | active_ffi={active_ffi} | breadcrumb={breadcrumb}\n{snapshot}"
                    ),
                );
            }
        });
    if let Ok(h) = handle {
        *slot = Some(h);
    }
}

pub fn stop_watchdog() {
    WATCHDOG_STOP.store(true, Ordering::SeqCst);
    if let Ok(mut slot) = WATCHDOG_THREAD.lock() {
        if let Some(handle) = slot.take() {
            let _ = handle.join();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_utc_timestamps_accurately() {
        assert_eq!(format_unix_millis(0, 5), "1970-01-01T00:00:00.005Z");
        // 2026-12-18T14:36:28.123Z
        assert_eq!(
            format_unix_millis(1_797_604_588, 123),
            "2026-12-18T14:36:28.123Z"
        );
    }

    #[test]
    fn rotates_log_file_when_exceeding_max_size() {
        let dir = tempfile::tempdir().unwrap();
        let log_path = dir.path().join("agy_client.log");
        let big = "x".repeat(MAX_LOG_FILE_BYTES as usize + 10);
        fs::write(&log_path, big).unwrap();

        write_raw_to_path(&log_path, "fresh-entry\n");
        let prev = dir.path().join("agy_client.prev.log");
        assert!(prev.is_file());
        assert_eq!(fs::read_to_string(&log_path).unwrap(), "fresh-entry\n");
    }
}
