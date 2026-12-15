use once_cell::sync::Lazy;
use regex::bytes::{Regex, RegexBuilder};

pub const MGR_WAL_TRUNCATE_ORIG: &[u8] = b"PRAGMA wal_checkpoint(TRUNCATE)";
pub const MGR_WAL_PASSIVE_PATCHED: &[u8] = b"PRAGMA wal_checkpoint(PASSIVE) ";
pub const MGR_WAL_PASSIVE_FIX: &[u8] = b"PRAGMA wal_checkpoint(PASSIVE) ";

/// Dotall byte mask for `alpha-x64-v1` (branch `alpha`, `LanguageServer`, `x86_64`, `.text`, `fix_at = 0`):
/// `cmp byte ptr [rax+8], 0; je rel8; mov r64, [rsp+disp]; mov [rax+disp], r64`
pub const ALPHA_ORIG_PATTERN: &str =
    r"\x80\x78\x08\x00\x74.\x48\x8b..\x24.{1,6}\x48\x89[\x40-\x8f]";

/// Already-patched head marker (`mov byte ptr [rax+8], 1`).
pub const ALPHA_PATCHED: &[u8] = &[0xC6, 0x40, 0x08, 0x01];

/// 6-byte in-place fix written at `fix_at = 0` (`mov byte ptr [rax+8], 1; nop; nop`), leaving tail untouched.
pub const ALPHA_FIX: &[u8] = &[0xC6, 0x40, 0x08, 0x01, 0x90, 0x90];

static MGR_WAL_ORIG_RE: Lazy<Regex> = Lazy::new(|| {
    RegexBuilder::new(&regex::escape(
        std::str::from_utf8(MGR_WAL_TRUNCATE_ORIG).expect("valid utf8"),
    ))
    .unicode(false)
    .build()
    .expect("valid MGR_WAL_ORIG regex")
});

static ALPHA_ORIG_RE: Lazy<Regex> = Lazy::new(|| {
    RegexBuilder::new(ALPHA_ORIG_PATTERN)
        .dot_matches_new_line(true)
        .unicode(false)
        .build()
        .expect("valid ALPHA_ORIG regex")
});

pub fn mgr_wal_orig_regex() -> &'static Regex {
    &MGR_WAL_ORIG_RE
}

pub fn alpha_orig_regex() -> &'static Regex {
    &ALPHA_ORIG_RE
}
