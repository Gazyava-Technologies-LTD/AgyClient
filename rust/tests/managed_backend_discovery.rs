use std::fs;

use agy_core::config::discover_managed_language_server;

#[test]
fn auto_discovery_skips_incomplete_and_truncated_backends() {
    let root = tempfile::tempdir().unwrap();
    let name = if cfg!(windows) {
        "language_server.exe"
    } else {
        "language_server"
    };
    for (version, marker, bytes, size) in [
        ("1.0.0", true, b"complete".as_slice(), None),
        ("2.0.0", false, b"unfinished".as_slice(), None),
        ("3.0.0", true, b"".as_slice(), None),
        ("4.0.0", true, b"damaged".as_slice(), Some("200")),
        (".agy-backend-staging", true, b"staged".as_slice(), None),
    ] {
        let dir = root.path().join(version);
        fs::create_dir(&dir).unwrap();
        fs::write(dir.join(name), bytes).unwrap();
        if marker {
            fs::write(dir.join("version.txt"), version).unwrap();
        }
        if let Some(size) = size {
            fs::write(dir.join(".install-size"), size).unwrap();
        }
    }
    assert_eq!(
        discover_managed_language_server(root.path()),
        Some(root.path().join("1.0.0").join(name))
    );
}
