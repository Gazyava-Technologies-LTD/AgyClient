use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::LazyLock;

use directories::{BaseDirs, ProjectDirs};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

pub const DEFAULT_IDE_VERSION: &str = "2.39.0";
pub const DEFAULT_APP_DATA_DIR_NAME: &str = "antigravity";
pub const LS_API_SERVER_URL: &str = "https://generativelanguage.googleapis.com";
pub const LS_CLOUD_CODE_ENDPOINT: &str = "https://daily-cloudcode-pa.googleapis.com";
pub const LS_SERVICE: &str = "exa.language_server_pb.LanguageServerService";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct AccountProfile {
    pub id: String,
    pub app_data_dir: String,
    #[serde(default)]
    pub email: String,
    #[serde(default)]
    pub user_name: String,
    #[serde(default)]
    pub plan_name: String,
    #[serde(default)]
    pub is_pro: bool,
    #[serde(default)]
    pub label: String,
    #[serde(default)]
    pub isolated: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClientSettings {
    #[serde(default)]
    pub language_server_path: Option<String>,
    #[serde(default)]
    pub managed_backends_dir: Option<String>,
    #[serde(default = "default_theme_mode")]
    pub theme_mode: String,
    #[serde(default = "default_seed_color")]
    pub seed_color_argb: u32,
    #[serde(default = "default_true")]
    pub use_dynamic_color: bool,
    #[serde(default)]
    pub active_workspace_uri: Option<String>,
    #[serde(default)]
    pub recent_workspaces: Vec<String>,
    #[serde(default)]
    pub selected_model: Option<String>,
    #[serde(default = "default_font_scale")]
    pub code_font_size: f64,
    #[serde(default = "default_true")]
    pub show_thinking: bool,
    #[serde(default = "default_true")]
    pub show_tool_steps: bool,
    #[serde(default)]
    pub auto_start_server: bool,
    #[serde(default = "default_account_id")]
    pub active_account_id: String,
    #[serde(default)]
    pub accounts: Vec<AccountProfile>,
    #[serde(default = "default_interface_layout")]
    pub interface_layout: String,
    #[serde(default = "default_queued_delivery")]
    pub queued_message_delivery: String,
    #[serde(default = "default_send_key_mode")]
    pub send_key_mode: String,
    #[serde(default)]
    pub prevent_sleep: bool,
    #[serde(default = "default_true")]
    pub notify_task_complete: bool,
    #[serde(default = "default_true")]
    pub notify_permission_prompt: bool,
    #[serde(default)]
    pub notify_sound: bool,
    #[serde(default = "default_execution_mode")]
    pub execution_mode: String,
    #[serde(default = "default_true")]
    pub kill_on_exit_job: bool,
    #[serde(default)]
    pub alpha_channel_override: bool,
    #[serde(default = "default_conversation_width")]
    pub conversation_width: String,
    #[serde(default = "default_true")]
    pub show_context_window: bool,
}

fn default_account_id() -> String {
    "default".to_string()
}

fn default_interface_layout() -> String {
    "engineering".to_string()
}

fn default_queued_delivery() -> String {
    "queue".to_string()
}

fn default_send_key_mode() -> String {
    "enter".to_string()
}

fn default_execution_mode() -> String {
    "local".to_string()
}

fn default_theme_mode() -> String {
    "system".to_string()
}

fn default_seed_color() -> u32 {
    0xFF1A73E8
}

fn default_true() -> bool {
    true
}

fn default_font_scale() -> f64 {
    13.0
}

fn default_conversation_width() -> String {
    "standard".to_string()
}

impl Default for ClientSettings {
    fn default() -> Self {
        Self {
            language_server_path: None,
            managed_backends_dir: None,
            theme_mode: default_theme_mode(),
            seed_color_argb: default_seed_color(),
            use_dynamic_color: true,
            active_workspace_uri: None,
            recent_workspaces: Vec::new(),
            selected_model: None,
            code_font_size: default_font_scale(),
            show_thinking: true,
            show_tool_steps: true,
            auto_start_server: true,
            active_account_id: default_account_id(),
            accounts: Vec::new(),
            interface_layout: default_interface_layout(),
            queued_message_delivery: default_queued_delivery(),
            send_key_mode: default_send_key_mode(),
            prevent_sleep: false,
            notify_task_complete: true,
            notify_permission_prompt: true,
            notify_sound: false,
            execution_mode: default_execution_mode(),
            kill_on_exit_job: true,
            alpha_channel_override: false,
            conversation_width: default_conversation_width(),
            show_context_window: true,
        }
    }
}

/// Applies or clears OS sleep prevention while AgyClient is running.
pub fn apply_prevent_sleep(enabled: bool) {
    #[cfg(target_os = "windows")]
    {
        const ES_CONTINUOUS: u32 = 0x8000_0000;
        const ES_SYSTEM_REQUIRED: u32 = 0x0000_0001;
        #[link(name = "kernel32")]
        extern "system" {
            fn SetThreadExecutionState(es_flags: u32) -> u32;
        }
        let flags = if enabled {
            ES_CONTINUOUS | ES_SYSTEM_REQUIRED
        } else {
            ES_CONTINUOUS
        };
        unsafe {
            SetThreadExecutionState(flags);
        }
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = enabled;
    }
}

pub fn client_data_dir() -> PathBuf {
    if let Some(proj) = ProjectDirs::from("dev", "gitveu", "AgyClient") {
        return proj.config_dir().to_path_buf();
    }
    BaseDirs::new()
        .map(|b| b.home_dir().join(".agy_client"))
        .unwrap_or_else(|| PathBuf::from(".agy_client"))
}

pub fn resolve_data_dir(override_dir: Option<&Path>) -> PathBuf {
    override_dir
        .filter(|dir| !dir.to_str().is_some_and(|s| s.trim().is_empty()))
        .map(PathBuf::from)
        .unwrap_or_else(client_data_dir)
}

pub fn settings_file_path(override_dir: Option<&Path>) -> PathBuf {
    resolve_data_dir(override_dir).join("client_settings.json")
}

fn invalid_settings(error: impl ToString) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, error.to_string())
}

fn settings_document(path: &Path) -> io::Result<(Map<String, Value>, ClientSettings)> {
    let raw = match fs::read_to_string(path) {
        Ok(raw) => raw,
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            // A dangling symlink is an existing entry and should survive a failed read.
            if fs::symlink_metadata(path).is_ok() {
                return Err(error);
            }
            let settings = ClientSettings::default();
            let document = serde_json::to_value(&settings).map_err(invalid_settings)?;
            return Ok((document.as_object().expect("settings object").clone(), settings));
        }
        Err(error) => return Err(error),
    };
    let document: Map<String, Value> = serde_json::from_str(&raw).map_err(invalid_settings)?;
    let settings = serde_json::from_value(Value::Object(document.clone())).map_err(invalid_settings)?;
    Ok((document, settings))
}

pub fn load_settings(override_dir: Option<&Path>) -> io::Result<ClientSettings> {
    settings_document(&settings_file_path(override_dir)).map(|(_, settings)| settings)
}

/// Merges edits based on the settings seen by the caller, preserving unrelated
/// changes made by another window and keys from newer versions of the client.
pub fn save_settings(
    override_dir: Option<&Path>,
    before: &ClientSettings,
    after: &ClientSettings,
) -> io::Result<ClientSettings> {
    let path = settings_file_path(override_dir);
    let parent = path.parent().expect("settings path has a parent");
    fs::create_dir_all(parent)?;
    let lock = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(path.with_extension("lock"))?;
    lock.lock()?;
    if path.symlink_metadata().is_ok_and(|metadata| metadata.is_symlink()) {
        return Err(invalid_settings("cannot replace a client settings symlink"));
    }

    let (mut document, mut settings) = settings_document(&path)?;
    let before_value = serde_json::to_value(before).map_err(invalid_settings)?;
    let after_value = serde_json::to_value(after).map_err(invalid_settings)?;
    let changes = after_value
        .as_object()
        .expect("settings serialize as an object")
        .iter()
        .filter(|(key, value)| before_value.get(*key) != Some(*value))
        .collect::<Vec<_>>();
    if changes.is_empty() {
        return Ok(settings);
    }

    for (key, value) in changes {
        let merged = match key.as_str() {
            "accounts" => merge_accounts(
                document.get(key),
                before_value[key].as_array().expect("accounts serialize as an array"),
                value.as_array().expect("accounts serialize as an array"),
            ),
            "recentWorkspaces" => merge_recent_workspaces(
                &settings.recent_workspaces,
                &before.recent_workspaces,
                &after.recent_workspaces,
            ),
            _ => value.clone(),
        };
        document.insert(key.clone(), merged);
    }

    settings = serde_json::from_value(Value::Object(document.clone())).map_err(invalid_settings)?;
    if settings.active_account_id != "default"
        && !settings.accounts.iter().any(|a| a.id == settings.active_account_id)
    {
        settings.active_account_id = default_account_id();
        document.insert("activeAccountId".into(), Value::String(default_account_id()));
    }

    let mut temporary = tempfile::NamedTempFile::new_in(parent)?;
    serde_json::to_writer_pretty(&mut temporary, &document).map_err(invalid_settings)?;
    temporary.write_all(b"\n")?;
    temporary.as_file().sync_all()?;
    temporary.persist(&path).map_err(|error| error.error)?;
    Ok(settings)
}

const MAX_RECENT_WORKSPACES: usize = 12;

fn merge_recent_workspaces(disk: &[String], before: &[String], after: &[String]) -> Value {
    let mut kept_after = Vec::with_capacity(after.len());
    for uri in after {
        if (!before.contains(uri) || disk.contains(uri)) && !kept_after.contains(uri) {
            kept_after.push(uri.clone());
        }
    }

    let first_shared_disk_idx = disk.iter().position(|uri| kept_after.contains(uri));
    let mut front_from_disk = Vec::new();
    let mut trailing_from_disk = Vec::new();
    for (idx, uri) in disk.iter().enumerate() {
        if before.contains(uri)
            || kept_after.contains(uri)
            || front_from_disk.contains(uri)
            || trailing_from_disk.contains(uri)
        {
            continue;
        }
        if first_shared_disk_idx.is_some_and(|shared| idx < shared) {
            front_from_disk.push(uri.clone());
        } else {
            trailing_from_disk.push(uri.clone());
        }
    }

    let insert_at = kept_after
        .iter()
        .position(|uri| before.contains(uri))
        .unwrap_or(kept_after.len());

    let mut merged = Vec::with_capacity(
        kept_after.len() + front_from_disk.len() + trailing_from_disk.len(),
    );
    merged.extend_from_slice(&kept_after[..insert_at]);
    merged.extend(front_from_disk);
    merged.extend_from_slice(&kept_after[insert_at..]);
    merged.extend(trailing_from_disk);

    while merged.len() > MAX_RECENT_WORKSPACES {
        if let Some(evict_idx) = merged.iter().rposition(|uri| before.contains(uri)) {
            merged.remove(evict_idx);
        } else {
            merged.pop();
        }
    }

    Value::Array(merged.into_iter().map(Value::String).collect())
}

fn merge_accounts(current: Option<&Value>, before: &[Value], after: &[Value]) -> Value {
    let mut accounts = current.and_then(Value::as_array).cloned().unwrap_or_default();
    accounts.retain(|entry| {
        !before.iter().any(|old| old["id"] == entry["id"])
            || after.iter().any(|next| next["id"] == entry["id"])
    });
    for next in after {
        let old = before.iter().find(|old| old["id"] == next["id"]);
        if old == Some(next) {
            continue;
        }
        if let Some(saved) = accounts.iter_mut().find(|saved| saved["id"] == next["id"]) {
            let saved = saved.as_object_mut().expect("validated account");
            let next = next.as_object().expect("serialized account");
            for (key, value) in next {
                if old.and_then(|entry| entry.get(key)) != Some(value) {
                    saved.insert(key.clone(), value.clone());
                }
            }
        } else if old.is_none() {
            accounts.push(next.clone());
        }
    }
    Value::Array(accounts)
}

/// Returns the directory where AgyClient stores standalone extracted
/// `language_server` binaries (`<root>/<version>/language_server(.exe)`).
pub fn managed_backends_root_dir() -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        if let Ok(local) = std::env::var("LOCALAPPDATA") {
            if !local.trim().is_empty() {
                return PathBuf::from(local).join("AgyClient").join("backends");
            }
        }
    }
    #[cfg(target_os = "macos")]
    {
        if let Some(base) = BaseDirs::new() {
            return base
                .home_dir()
                .join("Library")
                .join("Application Support")
                .join("AgyClient")
                .join("backends");
        }
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        if let Ok(xdg) = std::env::var("XDG_DATA_HOME") {
            if !xdg.trim().is_empty() {
                return PathBuf::from(xdg).join("AgyClient").join("backends");
            }
        }
        if let Some(base) = BaseDirs::new() {
            return base
                .home_dir()
                .join(".local")
                .join("share")
                .join("AgyClient")
                .join("backends");
        }
    }
    client_data_dir().join("backends")
}

fn parse_semver_key(raw: &str) -> Vec<u64> {
    let trimmed = raw.trim().trim_start_matches(['v', 'V']);
    let core = trimmed
        .split(['-', '+'])
        .next()
        .unwrap_or(trimmed);
    core.split('.')
        .map(|p| p.trim().parse::<u64>().unwrap_or(0))
        .collect()
}

/// Scans `<root>/<version>/language_server(.exe)` and returns the highest SemVer binary.
pub fn discover_managed_language_server(root: &Path) -> Option<PathBuf> {
    static VERSION: LazyLock<regex::Regex> = LazyLock::new(|| {
        regex::Regex::new(r"^v?[0-9]+(?:\.[0-9]+)+(?:-[a-zA-Z0-9]+(?:[.-][a-zA-Z0-9]+)*)?$")
            .expect("valid version expression")
    });
    let entries = std::fs::read_dir(root).ok()?;
    #[cfg(target_os = "windows")]
    let bin_name = "language_server.exe";
    #[cfg(not(target_os = "windows"))]
    let bin_name = "language_server";

    let mut best: Option<(Vec<u64>, PathBuf)> = None;
    for entry in entries.flatten() {
        let dir = entry.path();
        if !dir.is_dir() {
            continue;
        }
        let candidate = dir.join(bin_name);
        let name = entry.file_name();
        let version = name.to_string_lossy();
        if !VERSION.is_match(&version) {
            continue;
        }
        let Ok(metadata) = candidate.metadata() else { continue };
        if !metadata.is_file() || metadata.len() == 0 {
            continue;
        }
        let Ok(marker) = fs::read_to_string(dir.join("version.txt")) else { continue };
        if marker.trim() != version {
            continue;
        }
        match fs::read_to_string(dir.join(".install-size")) {
            Ok(size) if size.trim().parse::<u64>() == Ok(metadata.len()) => {}
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            _ => continue,
        }
        let key = parse_semver_key(&version);
        match &best {
            Some((best_key, _)) if *best_key >= key => {}
            _ => best = Some((key, candidate)),
        }
    }
    best.map(|(_, path)| path)
}

pub fn resolve_managed_backends_root(custom_dir: Option<&str>) -> PathBuf {
    if let Some(dir) = custom_dir.map(str::trim).filter(|s| !s.is_empty()) {
        return PathBuf::from(dir);
    }
    managed_backends_root_dir()
}

/// Resolves the `language_server` binary path using explicit override,
/// environment variables, AgyClient's own managed backends directory, or
/// standard platform installation locations.
pub fn discover_language_server_binary(explicit: Option<&str>) -> Option<PathBuf> {
    discover_language_server_binary_in(explicit, None)
}

pub fn discover_language_server_binary_in(
    explicit: Option<&str>,
    managed_dir: Option<&str>,
) -> Option<PathBuf> {
    if let Some(p) = explicit.filter(|s| !s.trim().is_empty()) {
        let pb = PathBuf::from(p.trim());
        if pb.is_file() {
            return Some(pb);
        }
    }

    for env_key in ["AGY_LANGUAGE_SERVER_BIN", "CODEIUM_LANGUAGE_SERVER_BIN"] {
        if let Ok(val) = std::env::var(env_key) {
            let pb = PathBuf::from(val.trim());
            if pb.is_file() {
                return Some(pb);
            }
        }
    }

    let root = resolve_managed_backends_root(managed_dir);
    if let Some(managed) = discover_managed_language_server(&root) {
        return Some(managed);
    }

    platform_default_candidates()
        .into_iter()
        .find(|candidate| candidate.is_file())
}

fn platform_default_candidates() -> Vec<PathBuf> {
    let mut out = Vec::new();

    #[cfg(target_os = "windows")]
    {
        if let Ok(local) = std::env::var("LOCALAPPDATA") {
            out.push(
                PathBuf::from(&local)
                    .join("Programs")
                    .join("Antigravity")
                    .join("resources")
                    .join("bin")
                    .join("language_server.exe"),
            );
            out.push(
                PathBuf::from(&local)
                    .join("Programs")
                    .join("Antigravity Insiders")
                    .join("resources")
                    .join("bin")
                    .join("language_server.exe"),
            );
        }
        if let Ok(pf) = std::env::var("ProgramFiles") {
            out.push(
                PathBuf::from(pf)
                    .join("Antigravity")
                    .join("resources")
                    .join("bin")
                    .join("language_server.exe"),
            );
        }
    }

    #[cfg(target_os = "macos")]
    {
        out.push(PathBuf::from(
            "/Applications/Antigravity.app/Contents/Resources/bin/language_server",
        ));
        if let Some(base) = BaseDirs::new() {
            out.push(
                base.home_dir()
                    .join("Applications/Antigravity.app/Contents/Resources/bin/language_server"),
            );
        }
    }

    #[cfg(target_os = "linux")]
    {
        out.push(PathBuf::from(
            "/usr/lib/antigravity/resources/bin/language_server",
        ));
        out.push(PathBuf::from(
            "/opt/Antigravity/resources/bin/language_server",
        ));
        if let Some(base) = BaseDirs::new() {
            out.push(
                base.home_dir()
                    .join(".local/share/antigravity/resources/bin/language_server"),
            );
        }
    }

    out
}

pub fn profile_gemini_dir(override_dir: Option<&Path>, profile_id: &str) -> PathBuf {
    let base = resolve_data_dir(override_dir);
    let safe_id: String = profile_id
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect();
    let folder = if safe_id.is_empty() {
        "profile".to_string()
    } else {
        safe_id
    };
    base.join("profiles").join(folder)
}

/// Builds the exact base CLI arguments expected by standalone `language_server`.
pub fn build_ls_args(
    ide_version: &str,
    https_port: u16,
    app_data_dir: &str,
    gemini_dir: Option<&str>,
) -> Vec<String> {
    let mut args = vec![
        "--standalone".to_string(),
        "--override_ide_name".to_string(),
        "antigravity".to_string(),
        "--subclient_type".to_string(),
        "hub".to_string(),
        "--override_ide_version".to_string(),
        ide_version.to_string(),
        "--override_user_agent_name".to_string(),
        "antigravity".to_string(),
        "--https_server_port".to_string(),
        https_port.to_string(),
        "--app_data_dir".to_string(),
        app_data_dir.to_string(),
        "--api_server_url".to_string(),
        LS_API_SERVER_URL.to_string(),
        "--cloud_code_endpoint".to_string(),
        LS_CLOUD_CODE_ENDPOINT.to_string(),
        "--enable_sidecars".to_string(),
    ];
    if let Some(dir) = gemini_dir.filter(|s| !s.trim().is_empty()) {
        args.push("--gemini_dir".to_string());
        args.push(dir.to_string());
    }
    args
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_expected_standalone_args() {
        let args = build_ls_args("2.39.0", 0, "antigravity", None);
        assert!(args.contains(&"--standalone".to_string()));
        assert!(args.contains(&"--enable_sidecars".to_string()));
        assert!(!args.contains(&"--gemini_dir".to_string()));
        let idx = args
            .iter()
            .position(|a| a == "--https_server_port")
            .unwrap();
        assert_eq!(args[idx + 1], "0");

        let iso = build_ls_args("2.39.0", 0, "antigravity", Some("C:/profiles/p1"));
        let gidx = iso.iter().position(|a| a == "--gemini_dir").unwrap();
        assert_eq!(iso[gidx + 1], "C:/profiles/p1");
    }

    #[test]
    fn round_trips_client_settings() {
        let dir = tempfile::tempdir().unwrap();
        let s = ClientSettings {
            theme_mode: "dark".to_string(),
            seed_color_argb: 0xFF6750A4,
            recent_workspaces: vec!["file:///d:/code".to_string()],
            ..ClientSettings::default()
        };
        save_settings(Some(dir.path()), &ClientSettings::default(), &s).unwrap();
        let loaded = load_settings(Some(dir.path())).unwrap();
        assert_eq!(loaded.theme_mode, "dark");
        assert_eq!(loaded.seed_color_argb, 0xFF6750A4);
        assert_eq!(loaded.recent_workspaces, vec!["file:///d:/code"]);
    }

    #[test]
    fn discovers_highest_managed_backend_version() {
        let dir = tempfile::tempdir().unwrap();
        #[cfg(target_os = "windows")]
        let bin = "language_server.exe";
        #[cfg(not(target_os = "windows"))]
        let bin = "language_server";

        for ver in ["2.9.0", "2.41.1", "2.39.0"] {
            let sub = dir.path().join(ver);
            std::fs::create_dir_all(&sub).unwrap();
            std::fs::write(sub.join(bin), b"stub").unwrap();
            std::fs::write(sub.join("version.txt"), ver).unwrap();
        }
        let picked = discover_managed_language_server(dir.path()).unwrap();
        assert!(picked.parent().unwrap().ends_with("2.41.1"));
    }
}
