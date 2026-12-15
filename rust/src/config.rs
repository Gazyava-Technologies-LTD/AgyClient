use std::path::{Path, PathBuf};

use directories::{BaseDirs, ProjectDirs};
use serde::{Deserialize, Serialize};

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
    #[serde(default)]
    pub patch_wal_passive: bool,
    #[serde(default = "default_true")]
    pub kill_on_exit_job: bool,
    #[serde(default = "default_true")]
    pub auto_restart_on_crash: bool,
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

impl Default for ClientSettings {
    fn default() -> Self {
        Self {
            language_server_path: None,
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
            patch_wal_passive: false,
            kill_on_exit_job: true,
            auto_restart_on_crash: true,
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

pub fn settings_file_path(override_dir: Option<&Path>) -> PathBuf {
    let dir = override_dir
        .map(PathBuf::from)
        .unwrap_or_else(client_data_dir);
    dir.join("client_settings.json")
}

pub fn load_settings(override_dir: Option<&Path>) -> ClientSettings {
    let path = settings_file_path(override_dir);
    let Ok(raw) = std::fs::read_to_string(&path) else {
        return ClientSettings::default();
    };
    serde_json::from_str(&raw).unwrap_or_default()
}

pub fn save_settings(override_dir: Option<&Path>, settings: &ClientSettings) -> std::io::Result<()> {
    let path = settings_file_path(override_dir);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let body = serde_json::to_string_pretty(settings)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    std::fs::write(&path, body)
}

/// Resolves the official `language_server` binary path using explicit override,
/// environment variables, or standard platform installation locations.
pub fn discover_language_server_binary(explicit: Option<&str>) -> Option<PathBuf> {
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
    let base = override_dir
        .map(PathBuf::from)
        .unwrap_or_else(client_data_dir);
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
        save_settings(Some(dir.path()), &s).unwrap();
        let loaded = load_settings(Some(dir.path()));
        assert_eq!(loaded.theme_mode, "dark");
        assert_eq!(loaded.seed_color_argb, 0xFF6750A4);
        assert_eq!(loaded.recent_workspaces, vec!["file:///d:/code"]);
    }
}
