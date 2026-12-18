use std::fs;
use std::path::Path;

#[cfg(unix)]
use agy_core::config::discover_language_server_binary_in;
use agy_core::config::discover_managed_language_server;

fn write_stub_binary(path: &Path, bytes: &[u8], mode: u32) {
    fs::write(path, bytes).unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(mode)).unwrap();
    }
    #[cfg(not(unix))]
    let _ = mode;
}

fn create_managed_version(root: &Path, version: &str, bytes: &[u8], mode: u32) {
    let name = if cfg!(windows) {
        "language_server.exe"
    } else {
        "language_server"
    };
    let dir = root.join(version);
    fs::create_dir_all(&dir).unwrap();
    write_stub_binary(&dir.join(name), bytes, mode);
    fs::write(dir.join("version.txt"), version).unwrap();
}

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
        write_stub_binary(&dir.join(name), bytes, 0o755);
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

#[test]
fn discover_managed_prefers_stable_semver_over_prerelease() {
    let name = if cfg!(windows) {
        "language_server.exe"
    } else {
        "language_server"
    };

    let root = tempfile::tempdir().unwrap();
    for version in [
        "2.0.0-alpha.1",
        "2.0.0-beta.2",
        "2.0.0-rc.1",
        "2.0.0-rc.9",
        "2.0.0",
        "1.9.9",
    ] {
        create_managed_version(root.path(), version, b"bin", 0o755);
    }
    assert_eq!(
        discover_managed_language_server(root.path()),
        Some(root.path().join("2.0.0").join(name))
    );

    let pre_root = tempfile::tempdir().unwrap();
    for version in ["2.0.0-rc.2", "2.0.0-rc.10", "2.0.0-beta.99"] {
        create_managed_version(pre_root.path(), version, b"bin", 0o755);
    }
    assert_eq!(
        discover_managed_language_server(pre_root.path()),
        Some(pre_root.path().join("2.0.0-rc.10").join(name))
    );
}

#[cfg(unix)]
#[test]
fn unix_discovery_skips_non_executable_and_symlinked_managed_binaries() {
    use std::os::unix::fs::symlink;

    let root = tempfile::tempdir().unwrap();
    create_managed_version(root.path(), "1.0.0", b"ok", 0o755);
    create_managed_version(root.path(), "9.9.9", b"not-exec", 0o644);

    let symlinked_bin_dir = root.path().join("8.8.8");
    fs::create_dir_all(&symlinked_bin_dir).unwrap();
    symlink(
        root.path().join("1.0.0").join("language_server"),
        symlinked_bin_dir.join("language_server"),
    )
    .unwrap();
    fs::write(symlinked_bin_dir.join("version.txt"), "8.8.8").unwrap();

    symlink(root.path().join("1.0.0"), root.path().join("7.7.7")).unwrap();

    assert_eq!(
        discover_managed_language_server(root.path()),
        Some(root.path().join("1.0.0").join("language_server"))
    );
}

#[cfg(unix)]
#[test]
fn unix_discovery_rejects_non_executable_explicit_binary_and_allows_symlinked_executable() {
    use std::os::unix::fs::symlink;

    let temp = tempfile::tempdir().unwrap();
    let managed_root = temp.path().join("managed");
    create_managed_version(&managed_root, "1.0.0", b"managed", 0o755);
    let expected_managed = managed_root.join("1.0.0").join("language_server");

    let non_exec = temp.path().join("non_exec_ls");
    write_stub_binary(&non_exec, b"not-exec", 0o644);
    assert_eq!(
        discover_language_server_binary_in(
            Some(non_exec.to_str().unwrap()),
            Some(managed_root.to_str().unwrap()),
        ),
        Some(expected_managed.clone())
    );

    let real_exec = temp.path().join("real_exec_ls");
    write_stub_binary(&real_exec, b"exec", 0o755);
    let exec_symlink = temp.path().join("brew_symlink_ls");
    symlink(&real_exec, &exec_symlink).unwrap();
    assert_eq!(
        discover_language_server_binary_in(
            Some(exec_symlink.to_str().unwrap()),
            Some(managed_root.to_str().unwrap()),
        ),
        Some(exec_symlink)
    );

    let non_exec_symlink = temp.path().join("non_exec_symlink_ls");
    symlink(&non_exec, &non_exec_symlink).unwrap();
    assert_eq!(
        discover_language_server_binary_in(
            Some(non_exec_symlink.to_str().unwrap()),
            Some(managed_root.to_str().unwrap()),
        ),
        Some(expected_managed)
    );
}
