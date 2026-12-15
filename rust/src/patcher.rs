use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::config::client_data_dir;
use crate::error::{CoreError, CoreResult};
use crate::opcodes::{
    alpha_orig_regex, ALPHA_FIX, ALPHA_PATCHED, MGR_WAL_PASSIVE_FIX, MGR_WAL_PASSIVE_PATCHED,
    MGR_WAL_TRUNCATE_ORIG,
};

pub const WAL_TRUNCATE_BYTES: &[u8] = MGR_WAL_TRUNCATE_ORIG;
pub const WAL_PASSIVE_BYTES: &[u8] = MGR_WAL_PASSIVE_PATCHED;
pub const MAX_MATCHES: usize = 64;

pub const KNOWN_PROFILES: &[&str] = &["core-x64-v1", "alpha-x64-v1"];

pub fn known_profile(name: &str) -> bool {
    KNOWN_PROFILES.contains(&name)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PatchTarget {
    LanguageServer,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PatchArch {
    X86_64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Site {
    pub offset: usize,
    pub fix_bytes: &'static [u8],
    pub disp: i32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Sites {
    pub profile: &'static str,
    pub target: PatchTarget,
    pub arch: PatchArch,
    pub items: Vec<Site>,
    pub already_patched: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct JournalEntry {
    pub offset: usize,
    pub original_bytes: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PlanOutcome {
    Patched {
        profile: &'static str,
        applied_offset: usize,
        journal: Vec<JournalEntry>,
    },
    AlreadyPatched {
        profile: &'static str,
    },
    NoMatch {
        profile: &'static str,
    },
}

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

fn find_subslice_positions(haystack: &[u8], needle: &[u8], max: usize) -> Vec<usize> {
    if needle.is_empty() || needle.len() > haystack.len() || max == 0 {
        return Vec::new();
    }
    let mut out = Vec::new();
    let first = needle[0];
    let limit = haystack.len() - needle.len();
    let mut i = 0usize;
    while i <= limit {
        if haystack[i] == first && &haystack[i..i + needle.len()] == needle {
            out.push(i);
            if out.len() >= max {
                break;
            }
            i += needle.len();
        } else {
            i += 1;
        }
    }
    out
}

/// Parses an x86_64 PE image and returns `(raw_offset, raw_size)` of the `.text` section.
pub fn find_pe_x64_text_section(bytes: &[u8]) -> Option<(usize, usize)> {
    if bytes.len() < 0x40 || &bytes[0..2] != b"MZ" {
        return None;
    }
    let pe_off = u32::from_le_bytes(bytes[0x3c..0x40].try_into().ok()?) as usize;
    if pe_off + 24 > bytes.len() || &bytes[pe_off..pe_off + 4] != b"PE\0\0" {
        return None;
    }
    let machine = u16::from_le_bytes(bytes[pe_off + 4..pe_off + 6].try_into().ok()?);
    if machine != 0x8664 {
        return None;
    }
    let num_sections = u16::from_le_bytes(bytes[pe_off + 6..pe_off + 8].try_into().ok()?) as usize;
    let opt_size = u16::from_le_bytes(bytes[pe_off + 20..pe_off + 22].try_into().ok()?) as usize;
    let sec_table = pe_off + 24 + opt_size;
    for i in 0..num_sections {
        let entry = sec_table + i * 40;
        if entry + 40 > bytes.len() {
            break;
        }
        let name = &bytes[entry..entry + 8];
        if name.starts_with(b".text\0") || name == b".text   " {
            let raw_size = u32::from_le_bytes(bytes[entry + 16..entry + 20].try_into().ok()?) as usize;
            let raw_ptr = u32::from_le_bytes(bytes[entry + 20..entry + 24].try_into().ok()?) as usize;
            let end = raw_ptr.checked_add(raw_size)?;
            if end <= bytes.len() {
                return Some((raw_ptr, raw_size));
            }
        }
    }
    None
}

/// Discovers `core-x64-v1` (`PRAGMA wal_checkpoint(TRUNCATE)`) sites across the binary.
pub fn pair_sites(bytes: &[u8]) -> Sites {
    let orig_hits = find_subslice_positions(bytes, MGR_WAL_TRUNCATE_ORIG, MAX_MATCHES);
    if orig_hits.is_empty() {
        let already = find_unique_subslice(bytes, MGR_WAL_PASSIVE_PATCHED).is_some();
        return Sites {
            profile: "core-x64-v1",
            target: PatchTarget::LanguageServer,
            arch: PatchArch::X86_64,
            items: Vec::new(),
            already_patched: already,
        };
    }
    Sites {
        profile: "core-x64-v1",
        target: PatchTarget::LanguageServer,
        arch: PatchArch::X86_64,
        items: orig_hits
            .into_iter()
            .map(|offset| Site {
                offset,
                fix_bytes: MGR_WAL_PASSIVE_FIX,
                disp: 0,
            })
            .collect(),
        already_patched: false,
    }
}

/// Discovers `alpha-x64-v1` sites inside `.text` of an x86_64 `LanguageServer` PE binary.
/// Extracts write displacement from the ModRM byte following `48 89`:
/// - `modrm & 7 != 0` is discarded (base register is not `rax`)
/// - `mod == 01` -> signed `disp8`
/// - `mod == 10` -> little-endian `disp32`
pub fn alpha_sites(bytes: &[u8]) -> CoreResult<Sites> {
    let (text_off, text_len) = find_pe_x64_text_section(bytes).ok_or_else(|| {
        CoreError::Transport("alpha-x64-v1 requires x86_64 PE with .text section".to_string())
    })?;
    let text = &bytes[text_off..text_off + text_len];
    let re = alpha_orig_regex();

    let mut items = Vec::new();
    for m in re.find_iter(text).take(MAX_MATCHES) {
        let modrm = text[m.end() - 1];
        if (modrm & 0b111) != 0 {
            continue;
        }
        let mod_bits = (modrm >> 6) & 0b11;
        let disp = match mod_bits {
            0b01 => {
                if m.end() + 1 > text.len() {
                    continue;
                }
                i8::from_le_bytes([text[m.end()]]) as i32
            }
            0b10 => {
                if m.end() + 4 > text.len() {
                    continue;
                }
                i32::from_le_bytes(text[m.end()..m.end() + 4].try_into().unwrap())
            }
            _ => continue,
        };

        let abs_offset = text_off + m.start();
        if abs_offset + ALPHA_FIX.len() > bytes.len() {
            continue;
        }
        items.push(Site {
            offset: abs_offset,
            fix_bytes: ALPHA_FIX,
            disp,
        });
    }

    let already_patched =
        items.is_empty() && !find_subslice_positions(text, ALPHA_PATCHED, 1).is_empty();

    Ok(Sites {
        profile: "alpha-x64-v1",
        target: PatchTarget::LanguageServer,
        arch: PatchArch::X86_64,
        items,
        already_patched,
    })
}

/// Applies `core-x64-v1` sites strictly: >1 match fails with `"Неоднозначная машинная сигнатура"`.
pub fn rewrite_sites(bytes: &mut [u8], sites: &Sites) -> CoreResult<PlanOutcome> {
    if sites.already_patched {
        return Ok(PlanOutcome::AlreadyPatched {
            profile: sites.profile,
        });
    }
    if sites.items.is_empty() {
        return Ok(PlanOutcome::NoMatch {
            profile: sites.profile,
        });
    }
    if sites.items.len() > 1 {
        return Err(CoreError::Transport(
            "Неоднозначная машинная сигнатура".to_string(),
        ));
    }
    apply_site_with_journal(bytes, sites.profile, &sites.items[0])
}

/// Applies `alpha-x64-v1` sites:
/// - 1 match -> apply
/// - >1 matches -> pick smallest write `disp`, log remaining candidates
/// - 0 matches -> AlreadyPatched or NoMatch without writing
fn rewrite_alpha_sites(bytes: &mut [u8], sites: &Sites) -> CoreResult<PlanOutcome> {
    if sites.already_patched {
        return Ok(PlanOutcome::AlreadyPatched {
            profile: sites.profile,
        });
    }
    if sites.items.is_empty() {
        return Ok(PlanOutcome::NoMatch {
            profile: sites.profile,
        });
    }
    let chosen = if sites.items.len() == 1 {
        &sites.items[0]
    } else {
        let best = sites
            .items
            .iter()
            .min_by_key(|s| (s.disp, s.offset))
            .expect("non-empty items");
        for cand in &sites.items {
            if cand.offset != best.offset {
                tracing::info!(
                    profile = sites.profile,
                    offset = format_args!("0x{:x}", cand.offset),
                    disp = cand.disp,
                    "alpha-x64-v1 skipping secondary candidate"
                );
            }
        }
        best
    };
    apply_site_with_journal(bytes, sites.profile, chosen)
}

fn apply_site_with_journal(
    bytes: &mut [u8],
    profile: &'static str,
    site: &Site,
) -> CoreResult<PlanOutcome> {
    let end = site
        .offset
        .checked_add(site.fix_bytes.len())
        .filter(|&e| e <= bytes.len())
        .ok_or_else(|| CoreError::Transport("Patch offset out of bounds".to_string()))?;

    let original_bytes = bytes[site.offset..end].to_vec();
    bytes[site.offset..end].copy_from_slice(site.fix_bytes);

    Ok(PlanOutcome::Patched {
        profile,
        applied_offset: site.offset,
        journal: vec![JournalEntry {
            offset: site.offset,
            original_bytes,
        }],
    })
}

pub fn rollback_journal(bytes: &mut [u8], journal: &[JournalEntry]) -> CoreResult<()> {
    for entry in journal.iter().rev() {
        let end = entry
            .offset
            .checked_add(entry.original_bytes.len())
            .filter(|&e| e <= bytes.len())
            .ok_or_else(|| CoreError::Transport("Rollback offset out of bounds".to_string()))?;
        bytes[entry.offset..end].copy_from_slice(&entry.original_bytes);
    }
    Ok(())
}

/// Profile dispatcher. Branches on `"alpha-x64-v1"` before the general `match`,
/// falling back to `"core-x64-v1"` when `"alpha-x64-v1"` finds zero matches.
pub fn plan_binary_mode(profile: &str, bytes: &mut [u8]) -> CoreResult<PlanOutcome> {
    if !known_profile(profile) {
        return Err(CoreError::Transport(format!("Unknown patch profile: {profile}")));
    }

    if profile == "alpha-x64-v1" {
        let sites = alpha_sites(bytes)?;
        let outcome = rewrite_alpha_sites(bytes, &sites)?;
        if !matches!(outcome, PlanOutcome::NoMatch { .. }) {
            return Ok(outcome);
        }
        // Fallback to core-x64-v1 on zero alpha matches.
        let fallback_sites = pair_sites(bytes);
        return rewrite_sites(bytes, &fallback_sites);
    }

    match profile {
        "core-x64-v1" => {
            let sites = pair_sites(bytes);
            rewrite_sites(bytes, &sites)
        }
        _ => unreachable!("checked by known_profile"),
    }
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
    match plan_binary_mode("core-x64-v1", &mut bytes)? {
        PlanOutcome::Patched { .. } | PlanOutcome::AlreadyPatched { .. } => {}
        PlanOutcome::NoMatch { .. } => {
            return Ok(original.to_path_buf());
        }
    }

    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent)?;
    }

    // Write via temp file + rename so an active previous copy is not partially overwritten.
    let tmp = dest.with_extension("tmp");
    std::fs::write(&tmp, &bytes)?;
    if std::fs::rename(&tmp, &dest).is_err() {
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

    /// Builds a minimal valid x86_64 PE image with a `.text` section containing `text_body`.
    fn build_minimal_pe_x64(text_body: &[u8]) -> Vec<u8> {
        let pe_off = 0x40usize;
        let opt_size = 0xF0usize;
        let sec_off = pe_off + 24 + opt_size;
        let text_raw_ptr = 0x200usize;
        let total_len = text_raw_ptr + text_body.len().max(0x40);
        let mut pe = vec![0u8; total_len];

        pe[0..2].copy_from_slice(b"MZ");
        pe[0x3c..0x40].copy_from_slice(&(pe_off as u32).to_le_bytes());

        pe[pe_off..pe_off + 4].copy_from_slice(b"PE\0\0");
        pe[pe_off + 4..pe_off + 6].copy_from_slice(&0x8664u16.to_le_bytes()); // x86_64
        pe[pe_off + 6..pe_off + 8].copy_from_slice(&1u16.to_le_bytes()); // 1 section
        pe[pe_off + 20..pe_off + 22].copy_from_slice(&(opt_size as u16).to_le_bytes());

        pe[sec_off..sec_off + 6].copy_from_slice(b".text\0");
        pe[sec_off + 16..sec_off + 20].copy_from_slice(&(text_body.len() as u32).to_le_bytes());
        pe[sec_off + 20..sec_off + 24].copy_from_slice(&(text_raw_ptr as u32).to_le_bytes());

        pe[text_raw_ptr..text_raw_ptr + text_body.len()].copy_from_slice(text_body);
        pe
    }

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

    #[test]
    fn alpha_single_match_patches_head_and_preserves_tail_and_rollback() {
        // \x80\x78\x08\x00\x74.\x48\x8b..\x24.{1,6}\x48\x89[\x40-\x8f]
        // modrm=0x48 (mod=01, rm=0 -> rax, disp8=0x18)
        let seq: Vec<u8> = vec![
            0x80, 0x78, 0x08, 0x00, 0x74, 0x12, 0x48, 0x8B, 0x4C, 0x00, 0x24, 0x20, 0x48, 0x89,
            0x48, 0x18,
        ];
        let mut pe = build_minimal_pe_x64(&seq);
        let original_pe = pe.clone();

        let outcome = plan_binary_mode("alpha-x64-v1", &mut pe).unwrap();
        let journal = match outcome {
            PlanOutcome::Patched {
                profile,
                applied_offset,
                journal,
            } => {
                assert_eq!(profile, "alpha-x64-v1");
                assert_eq!(applied_offset, 0x200);
                journal
            }
            other => panic!("expected Patched, got {other:?}"),
        };

        assert_eq!(&pe[0x200..0x206], ALPHA_FIX);
        assert_eq!(&pe[0x206..0x200 + seq.len()], &seq[6..]);

        rollback_journal(&mut pe, &journal).unwrap();
        assert_eq!(pe, original_pe);
    }

    #[test]
    fn alpha_tie_breaks_by_smallest_write_disp_and_ignores_non_rax() {
        // Candidate A (non-rax, modrm=0x49 -> modrm&7==1, disp=0x04) -> must be ignored!
        let cand_non_rax = [
            0x80u8, 0x78, 0x08, 0x00, 0x74, 0x10, 0x48, 0x8B, 0x4C, 0x00, 0x24, 0x20, 0x48, 0x89,
            0x49, 0x04,
        ];
        // Candidate B (rax, modrm=0x48, disp8=0x30)
        let cand_large_disp = [
            0x80u8, 0x78, 0x08, 0x00, 0x74, 0x10, 0x48, 0x8B, 0x4C, 0x00, 0x24, 0x20, 0x48, 0x89,
            0x48, 0x30,
        ];
        // Candidate C (rax, modrm=0x80 -> mod=10 disp32 LE = 0x10)
        let cand_small_disp = [
            0x80u8, 0x78, 0x08, 0x00, 0x74, 0x0A, 0x48, 0x8B, 0x54, 0x00, 0x24, 0x28, 0x48, 0x89,
            0x80, 0x10, 0x00, 0x00, 0x00,
        ];

        let mut text = Vec::new();
        text.extend_from_slice(&cand_non_rax);
        let off_large = 0x200 + text.len();
        text.extend_from_slice(&cand_large_disp);
        let off_small = 0x200 + text.len();
        text.extend_from_slice(&cand_small_disp);

        let mut pe = build_minimal_pe_x64(&text);
        let outcome = plan_binary_mode("alpha-x64-v1", &mut pe).unwrap();
        match outcome {
            PlanOutcome::Patched {
                profile,
                applied_offset,
                ..
            } => {
                assert_eq!(profile, "alpha-x64-v1");
                assert_eq!(applied_offset, off_small);
            }
            other => panic!("expected Patched at smallest disp, got {other:?}"),
        }
        assert_eq!(&pe[off_small..off_small + 6], ALPHA_FIX);
        assert_eq!(&pe[off_large..off_large + 6], &cand_large_disp[0..6]);
        assert_eq!(&pe[0x200..0x206], &cand_non_rax[0..6]);
    }

    #[test]
    fn alpha_zero_matches_falls_back_to_core_without_writing_when_none() {
        let mut pe = build_minimal_pe_x64(&[0x90; 32]);
        let before = pe.clone();
        let outcome = plan_binary_mode("alpha-x64-v1", &mut pe).unwrap();
        assert_eq!(
            outcome,
            PlanOutcome::NoMatch {
                profile: "core-x64-v1"
            }
        );
        assert_eq!(pe, before);
    }

    #[test]
    fn alpha_already_patched_detected_by_head_bytes() {
        let mut seq = vec![
            0x80, 0x78, 0x08, 0x00, 0x74, 0x12, 0x48, 0x8B, 0x4C, 0x00, 0x24, 0x20, 0x48, 0x89,
            0x48, 0x18,
        ];
        seq[0..6].copy_from_slice(ALPHA_FIX);
        let mut pe = build_minimal_pe_x64(&seq);
        let before = pe.clone();

        let outcome = plan_binary_mode("alpha-x64-v1", &mut pe).unwrap();
        assert_eq!(
            outcome,
            PlanOutcome::AlreadyPatched {
                profile: "alpha-x64-v1"
            }
        );
        assert_eq!(pe, before);
    }
}
