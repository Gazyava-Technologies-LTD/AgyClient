use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::config::client_data_dir;
use crate::error::{CoreError, CoreResult};

pub const WAL_TRUNCATE_BYTES: &[u8] = b"PRAGMA wal_checkpoint(TRUNCATE)";
pub const WAL_PASSIVE_BYTES: &[u8] = b"PRAGMA wal_checkpoint(PASSIVE) ";

#[derive(Debug, Clone, Serialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ProcessIoMemoryStats {
    pub pid: Option<u32>,
    pub working_set_bytes: u64,
    pub read_transfer_bytes: u64,
    pub write_transfer_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PatchStatusReport {
    pub original_binary_path: Option<String>,
    pub active_binary_path: Option<String>,
    pub patched_binary_path: Option<String>,
    pub wal_passive_supported: bool,
    pub wal_passive_enabled: bool,
    pub using_patched_binary: bool,
    pub process_stats: ProcessIoMemoryStats,
}

pub fn patched_binary_path(override_dir: Option<&Path>, original: &Path) -> PathBuf {
    let base = override_dir
        .map(PathBuf::from)
        .unwrap_or_else(client_data_dir);
    let ext = original
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("");
    let file_name = if ext.is_empty() {
        "language_server_patched".to_string()
    } else {
        format!("language_server_patched.{ext}")
    };
    base.join("patched").join(file_name)
}

fn find_unique_subslice(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    if needle.is_empty() || needle.len() > haystack.len() {
        return None;
    }
    let mut found: Option<usize> = None;
    let first = needle[0];
    let limit = haystack.len() - needle.len();
    let mut i = 0usize;
    while i <= limit {
        if haystack[i] == first && &haystack[i..i + needle.len()] == needle {
            if found.is_some() {
                return None; // must be unique
            }
            found = Some(i);
            i += needle.len();
        } else {
            i += 1;
        }
    }
    found
}

/// Checks whether the target binary contains the exact unique `PRAGMA wal_checkpoint(TRUNCATE)`
/// signature in `.rdata` suitable for safe equal-length in-place replacement.
pub fn supports_wal_passive_patch(binary_path: &Path) -> bool {
    if !binary_path.is_file() {
        return false;
    }
    let Ok(bytes) = std::fs::read(binary_path) else {
        return false;
    };
    find_unique_subslice(&bytes, WAL_TRUNCATE_BYTES).is_some()
}

/// Returns either the original binary path (when no binary patches are enabled)
/// or a freshly verified copy-on-write patched copy inside `AgyClient`'s data directory.
/// The original `language_server` binary is NEVER modified.
pub fn resolve_launch_binary(
    original: &Path,
    override_dir: Option<&Path>,
    wal_passive: bool,
) -> CoreResult<PathBuf> {
    if !wal_passive {
        return Ok(original.to_path_buf());
    }
    if !original.is_file() {
        return Err(CoreError::BinaryNotFound(
            original.to_string_lossy().to_string(),
        ));
    }

    assert_eq!(WAL_TRUNCATE_BYTES.len(), WAL_PASSIVE_BYTES.len());

    let dest = patched_binary_path(override_dir, original);
    let meta_path = dest.with_extension("meta");
    let orig_meta = std::fs::metadata(original)?;
    let orig_mtime = orig_meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let stamp = format!("{}:{}:wal_passive={}", orig_meta.len(), orig_mtime, wal_passive);

    // Reuse cached patched copy if original binary size/mtime and patch flags are unchanged.
    // Whenever `language_server` is updated on disk, the stamp changes and we re-apply patches automatically.
    if dest.is_file() {
        if let Ok(saved_stamp) = std::fs::read_to_string(&meta_path) {
            if saved_stamp.trim() == stamp {
                return Ok(dest);
            }
        }
    }

    let mut bytes = std::fs::read(original)?;
    let Some(offset) = find_unique_subslice(&bytes, WAL_TRUNCATE_BYTES) else {
        // Signature not found (e.g. already patched or unsupported version) — safely fall back.
        return Ok(original.to_path_buf());
    };
    bytes[offset..offset + WAL_PASSIVE_BYTES.len()].copy_from_slice(WAL_PASSIVE_BYTES);

    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent)?;
    }

    // Write via temp file + rename so an active previous copy is not partially overwritten.
    let tmp = dest.with_extension("tmp");
    std::fs::write(&tmp, &bytes)?;
    if std::fs::rename(&tmp, &dest).is_err() {
        // On Windows, rename over an existing file can fail; remove & retry or copy.
        let _ = std::fs::remove_file(&dest);
        if std::fs::rename(&tmp, &dest).is_err() {
            std::fs::write(&dest, &bytes)?;
            let _ = std::fs::remove_file(&tmp);
        }
    }
    let _ = std::fs::write(&meta_path, &stamp);

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&dest, std::fs::Permissions::from_mode(0o755));
    }

    Ok(dest)
}

pub fn query_process_stats(pid: Option<u32>) -> ProcessIoMemoryStats {
    let Some(pid) = pid else {
        return ProcessIoMemoryStats::default();
    };
    #[cfg(target_os = "windows")]
    {
        win32::query_process_stats_win(pid)
    }
    #[cfg(not(target_os = "windows"))]
    {
        ProcessIoMemoryStats {
            pid: Some(pid),
            ..ProcessIoMemoryStats::default()
        }
    }
}

#[cfg(target_os = "windows")]
mod win32 {
    use std::ffi::c_void;

    use super::ProcessIoMemoryStats;

    const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;

    #[repr(C)]
    struct ProcessMemoryCounters {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
    }

    #[repr(C)]
    struct IoCounters {
        read_operation_count: u64,
        write_operation_count: u64,
        other_operation_count: u64,
        read_transfer_count: u64,
        write_transfer_count: u64,
        other_transfer_count: u64,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn OpenProcess(
            dw_desired_access: u32,
            b_inherit_handle: i32,
            dw_process_id: u32,
        ) -> *mut c_void;
        fn CloseHandle(h_object: *mut c_void) -> i32;
        fn GetProcessIoCounters(h_process: *mut c_void, lp_io_counters: *mut IoCounters) -> i32;
        fn K32GetProcessMemoryInfo(
            process: *mut c_void,
            ppsmem_counters: *mut ProcessMemoryCounters,
            cb: u32,
        ) -> i32;
    }

    pub fn query_process_stats_win(pid: u32) -> ProcessIoMemoryStats {
        let mut out = ProcessIoMemoryStats {
            pid: Some(pid),
            ..ProcessIoMemoryStats::default()
        };
        unsafe {
            let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if handle.is_null() {
                return out;
            }
            let mut mem: ProcessMemoryCounters = std::mem::zeroed();
            mem.cb = std::mem::size_of::<ProcessMemoryCounters>() as u32;
            if K32GetProcessMemoryInfo(handle, &mut mem, mem.cb) != 0 {
                out.working_set_bytes = mem.working_set_size as u64;
            }
            let mut io: IoCounters = std::mem::zeroed();
            if GetProcessIoCounters(handle, &mut io) != 0 {
                out.read_transfer_bytes = io.read_transfer_count;
                out.write_transfer_bytes = io.write_transfer_count;
            }
            CloseHandle(handle);
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn patches_wal_truncate_equal_length_without_touching_original() {
        let dir = tempfile::tempdir().unwrap();
        let orig = dir.path().join("language_server.exe");
        let payload = b"header_bytes_PRAGMA wal_checkpoint(TRUNCATE)_footer_bytes";
        std::fs::write(&orig, payload).unwrap();

        assert!(supports_wal_passive_patch(&orig));
        let patched = resolve_launch_binary(&orig, Some(dir.path()), true).unwrap();
        assert_ne!(patched, orig);
        assert_eq!(std::fs::read(&orig).unwrap(), payload);
        let patched_bytes = std::fs::read(&patched).unwrap();
        assert_eq!(patched_bytes.len(), payload.len());
        assert!(find_unique_subslice(&patched_bytes, WAL_PASSIVE_BYTES).is_some());
        assert!(find_unique_subslice(&patched_bytes, WAL_TRUNCATE_BYTES).is_none());
    }
}
