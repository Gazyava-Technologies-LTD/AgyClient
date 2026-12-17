use std::fs;
use std::path::Path;
use std::process::Command;

use agy_core::config::{load_settings, save_settings, settings_file_path, ClientSettings};

#[test]
fn merges_stale_edits_from_distinct_processes() {
    let directory = tempfile::tempdir().unwrap();
    let path = settings_file_path(Some(directory.path()));
    fs::write(&path, r#"{"futureSetting":{"preserve":true}}"#).unwrap();
    let test_binary = std::env::current_exe().unwrap();
    let mut processes = ["theme", "notifications"].map(|selection| {
        Command::new(&test_binary)
            .args(["--exact", "settings_writer_subprocess"])
            .env("AGY_SETTINGS_TEST_DIRECTORY", directory.path())
            .env("AGY_SETTINGS_TEST_EDIT", selection)
            .spawn()
            .unwrap()
    });
    for process in &mut processes {
        assert!(process.wait().unwrap().success());
    }

    let settings = load_settings(Some(directory.path())).unwrap();
    assert_eq!(settings.theme_mode, "dark");
    assert!(!settings.notify_task_complete);
    let saved: serde_json::Value = serde_json::from_slice(&fs::read(path).unwrap()).unwrap();
    assert_eq!(saved["futureSetting"]["preserve"], true);
}

#[test]
fn settings_writer_subprocess() {
    let Some(directory) = std::env::var_os("AGY_SETTINGS_TEST_DIRECTORY") else {
        return;
    };
    let before = ClientSettings::default();
    let after = match std::env::var("AGY_SETTINGS_TEST_EDIT").as_deref() {
        Ok("theme") => ClientSettings {
            theme_mode: "dark".into(),
            ..before.clone()
        },
        Ok("notifications") => ClientSettings {
            notify_task_complete: false,
            ..before.clone()
        },
        _ => panic!("unknown test edit"),
    };
    save_settings(Some(Path::new(&directory)), &before, &after).unwrap();
}

#[test]
fn invalid_settings_survive_a_failed_save_byte_for_byte() {
    let directory = tempfile::tempdir().unwrap();
    let path = settings_file_path(Some(directory.path()));
    for previous in [
        r#"{"futureSetting":true,"themeMode":"#,
        r#"[]"#,
        r#"{"themeMode":true}"#,
    ] {
        fs::write(&path, previous).unwrap();
        assert!(load_settings(Some(directory.path())).is_err());
        let before = ClientSettings::default();
        let after = ClientSettings {
            theme_mode: "dark".into(),
            ..before.clone()
        };
        assert!(save_settings(Some(directory.path()), &before, &after).is_err());
        assert_eq!(fs::read_to_string(&path).unwrap(), previous);
    }
}
