use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use directories::BaseDirs;
use once_cell::sync::Lazy;
use regex::Regex;
use serde::{Deserialize, Serialize};
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::{Child, Command};
use tokio::sync::oneshot;

use crate::config::{
    build_ls_args, DEFAULT_APP_DATA_DIR_NAME, DEFAULT_IDE_VERSION, LS_SERVICE,
};
use crate::connect::ConnectClient;
use crate::error::{CoreError, CoreResult};

const MAX_LOG_LINES: usize = 600;
const STARTUP_TIMEOUT_SECS: u64 = 60;
const READY_WAIT_TIMEOUT_SECS: u64 = 30;

static PORT_REGEX: Lazy<Regex> = Lazy::new(|| {
    Regex::new(r"(?i)listening on \w+ port at (\d+) for HTTP(S)?\b").expect("valid port regex")
});

static OPEN_URL_REGEX: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"ANTIGRAVITY_OPEN_URL:\s*(\S+)").expect("valid open url regex"));

static OAUTH_URL_REGEX: Lazy<Regex> = Lazy::new(|| {
    Regex::new(r"https://accounts\.google\.com/o/oauth2/auth\S+").expect("valid oauth url regex")
});

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ServerStatus {
    pub state: String, // "stopped" | "starting" | "running" | "error"
    pub port: u16,
    pub pid: Option<u32>,
    pub binary_path: Option<String>,
    pub base_url: Option<String>,
    pub last_error: Option<String>,
}

impl Default for ServerStatus {
    fn default() -> Self {
        Self {
            state: "stopped".to_string(),
            port: 0,
            pid: None,
            binary_path: None,
            base_url: None,
            last_error: None,
        }
    }
}

#[derive(Debug, Clone)]
pub enum ServerEvent {
    StatusChanged(ServerStatus),
    OpenExternalUrl(String),
    LogLine(String),
}

pub fn parse_listening_port(line: &str) -> Option<u16> {
    let caps = PORT_REGEX.captures(line)?;
    caps.get(1)?.as_str().parse::<u16>().ok()
}

pub fn extract_open_url(line: &str) -> Option<String> {
    if let Some(caps) = OPEN_URL_REGEX.captures(line) {
        let candidate = caps.get(1)?.as_str();
        if candidate.starts_with("https://") || candidate.starts_with("http://") {
            return Some(candidate.to_string());
        }
    }
    if let Some(m) = OAUTH_URL_REGEX.find(line) {
        return Some(m.as_str().to_string());
    }
    None
}

/// Links shared user data (`conversations`, `brain`, `config/projects`, `config/skills`,
/// `config/plugins`) from the native `~/.gemini` directory into an isolated profile's
/// `--gemini_dir` so switching accounts never loses conversations or projects while
/// keeping OAuth tokens strictly isolated per profile.
fn prepare_shared_profile_links(profile_gemini_dir: &Path) {
    let Some(base_dirs) = BaseDirs::new() else {
        return;
    };
    let native_gemini = base_dirs.home_dir().join(".gemini");
    if !native_gemini.is_dir() || native_gemini == profile_gemini_dir {
        return;
    }

    let _ = std::fs::create_dir_all(profile_gemini_dir.join("antigravity"));
    let _ = std::fs::create_dir_all(profile_gemini_dir.join("config"));

    let shared_dirs = [
        ("antigravity", "conversations"),
        ("antigravity", "brain"),
        ("config", "projects"),
        ("config", "skills"),
        ("config", "plugins"),
    ];

    for (parent, name) in shared_dirs {
        let src = native_gemini.join(parent).join(name);
        if !src.is_dir() {
            continue;
        }
        let dst = profile_gemini_dir.join(parent).join(name);
        if is_reparse_or_symlink(&dst) {
            continue;
        }
        if dst.is_dir() {
            // Only replace empty auto-created folders (or folders with a single auto-created project json).
            let is_empty = std::fs::read_dir(&dst)
                .map(|mut it| it.next().is_none())
                .unwrap_or(false);
            if is_empty {
                let _ = std::fs::remove_dir(&dst);
            } else if parent == "config" && name == "projects" {
                let count = std::fs::read_dir(&dst).map(|it| it.count()).unwrap_or(99);
                if count <= 1 {
                    let _ = std::fs::remove_dir_all(&dst);
                } else {
                    continue;
                }
            } else {
                continue;
            }
        }
        if !dst.exists() {
            create_dir_link(&src, &dst);
        }
    }

    // Seed conversation_summaries.db when missing or tiny (< 64 KB) so SearchConversations
    // immediately sees all historical chats without waiting for a full rescan.
    let src_db = native_gemini.join("antigravity").join("conversation_summaries.db");
    let dst_db = profile_gemini_dir
        .join("antigravity")
        .join("conversation_summaries.db");
    if src_db.is_file() {
        let dst_len = std::fs::metadata(&dst_db).map(|m| m.len()).unwrap_or(0);
        if dst_len < 65_536 {
            let _ = std::fs::copy(&src_db, &dst_db);
        }
    }

    // Seed mcp_config.json if missing or empty.
    let src_mcp = native_gemini.join("config").join("mcp_config.json");
    let dst_mcp = profile_gemini_dir.join("config").join("mcp_config.json");
    if src_mcp.is_file() {
        let dst_len = std::fs::metadata(&dst_mcp).map(|m| m.len()).unwrap_or(0);
        if dst_len < 16 {
            let _ = std::fs::copy(&src_mcp, &dst_mcp);
        }
    }
}

fn is_reparse_or_symlink(path: &Path) -> bool {
    let Ok(meta) = std::fs::symlink_metadata(path) else {
        return false;
    };
    if meta.file_type().is_symlink() {
        return true;
    }
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::fs::MetadataExt;
        const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;
        (meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT) != 0
    }
    #[cfg(not(target_os = "windows"))]
    {
        false
    }
}

fn create_dir_link(src: &Path, dst: &Path) {
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        let _ = std::process::Command::new("cmd")
            .args([
                "/C",
                "mklink",
                "/J",
                &dst.to_string_lossy(),
                &src.to_string_lossy(),
            ])
            .creation_flags(0x0800_0000) // CREATE_NO_WINDOW
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = std::os::unix::fs::symlink(src, dst);
    }
}

pub struct RunningServer {
    pub child: Child,
    pub pid: Option<u32>,
    pub port: u16,
    pub csrf_token: String,
    pub binary_path: PathBuf,
    pub client: ConnectClient,
}

impl RunningServer {
    pub async fn terminate(&mut self) {
        if let Some(pid) = self.pid {
            #[cfg(target_os = "windows")]
            {
                let mut cmd = Command::new("taskkill");
                cmd.args(["/pid", &pid.to_string(), "/T", "/F"])
                    .stdout(Stdio::null())
                    .stderr(Stdio::null());
                cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
                let _ = tokio::time::timeout(Duration::from_secs(5), cmd.status()).await;
            }
            #[cfg(not(target_os = "windows"))]
            {
                let _ = self.child.start_kill();
            }
        }
        let _ = tokio::time::timeout(Duration::from_secs(3), self.child.wait()).await;
    }
}

pub async fn spawn_language_server<F>(
    binary_path: PathBuf,
    app_data_dir: Option<String>,
    gemini_dir: Option<PathBuf>,
    force_file_token_storage: bool,
    logs: Arc<Mutex<VecDeque<String>>>,
    on_event: Arc<F>,
) -> CoreResult<RunningServer>
where
    F: Fn(ServerEvent) + Send + Sync + 'static,
{
    if !binary_path.is_file() {
        return Err(CoreError::BinaryNotFound(
            binary_path.to_string_lossy().to_string(),
        ));
    }

    let csrf_token = uuid::Uuid::new_v4().to_string();
    let data_dir_name = app_data_dir
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| DEFAULT_APP_DATA_DIR_NAME.to_string());
    let gemini_dir_str = if let Some(dir) = gemini_dir {
        std::fs::create_dir_all(&dir)?;
        prepare_shared_profile_links(&dir);
        Some(dir.to_string_lossy().to_string())
    } else {
        None
    };
    let args = build_ls_args(
        DEFAULT_IDE_VERSION,
        0,
        &data_dir_name,
        gemini_dir_str.as_deref(),
    );

    let mut cmd = Command::new(&binary_path);
    cmd.args(&args)
        .env("ANTIGRAVITY_SERVER_CSRF_TOKEN", &csrf_token)
        .env("AGY_REQUIRE_AUTHENTICATED_UI_BOOTSTRAP", "1")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    if force_file_token_storage {
        cmd.env("AGY_CLI_FORCE_FILE_TOKEN_STORAGE", "1");
    }

    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }

    let mut child = cmd.spawn().map_err(|e| {
        CoreError::Transport(format!(
            "failed to spawn {}: {e}",
            binary_path.to_string_lossy()
        ))
    })?;

    let pid = child.id();

    // Desktop local mode: close stdin immediately so language_server does not block waiting for stdin metadata.
    drop(child.stdin.take());

    let stdout = child
        .stdout
        .take()
        .ok_or_else(|| CoreError::Transport("failed to capture stdout".to_string()))?;
    let stderr = child
        .stderr
        .take()
        .ok_or_else(|| CoreError::Transport("failed to capture stderr".to_string()))?;

    let (port_tx, port_rx) = oneshot::channel::<u16>();
    let port_tx = Arc::new(Mutex::new(Some(port_tx)));

    let spawn_reader = |reader: Box<dyn tokio::io::AsyncRead + Unpin + Send>,
                        logs: Arc<Mutex<VecDeque<String>>>,
                        port_tx: Arc<Mutex<Option<oneshot::Sender<u16>>>>,
                        on_event: Arc<F>| {
        tokio::spawn(async move {
            let mut lines = BufReader::new(reader).lines();
            while let Ok(Some(line)) = lines.next_line().await {
                if let Some(p) = parse_listening_port(&line) {
                    if let Ok(mut guard) = port_tx.lock() {
                        if let Some(tx) = guard.take() {
                            let _ = tx.send(p);
                        }
                    }
                }
                if let Some(url) = extract_open_url(&line) {
                    on_event(ServerEvent::OpenExternalUrl(url));
                }
                {
                    if let Ok(mut buf) = logs.lock() {
                        if buf.len() >= MAX_LOG_LINES {
                            buf.pop_front();
                        }
                        buf.push_back(line.clone());
                    }
                }
                on_event(ServerEvent::LogLine(line));
            }
        });
    };

    spawn_reader(
        Box::new(stdout),
        Arc::clone(&logs),
        Arc::clone(&port_tx),
        Arc::clone(&on_event),
    );
    spawn_reader(
        Box::new(stderr),
        Arc::clone(&logs),
        Arc::clone(&port_tx),
        Arc::clone(&on_event),
    );

    let port = match tokio::time::timeout(Duration::from_secs(STARTUP_TIMEOUT_SECS), port_rx).await
    {
        Ok(Ok(p)) => p,
        Ok(Err(_)) => {
            let status = child.try_wait().ok().flatten();
            return Err(CoreError::ProcessExited(format!(
                "exited before reporting port ({status:?})"
            )));
        }
        Err(_) => {
            let _ = child.start_kill();
            return Err(CoreError::StartupTimeout(STARTUP_TIMEOUT_SECS));
        }
    };

    let client = ConnectClient::new(port, csrf_token.clone())?;

    // Wait until HTTPS listener actually accepts ConnectRPC calls (bridges the gap between
    // port binding and SQLite/plugin startup migrations).
    let deadline = tokio::time::Instant::now() + Duration::from_secs(READY_WAIT_TIMEOUT_SECS);
    loop {
        match client
            .call_unary(LS_SERVICE, "GetStatus", &serde_json::json!({}))
            .await
        {
            Ok(_) => break,
            Err(CoreError::Rpc { .. }) => {
                // Server responded over HTTPS/Connect even if status payload returned an RPC code.
                break;
            }
            Err(_) => {
                if let Ok(Some(exit)) = child.try_wait() {
                    return Err(CoreError::ProcessExited(format!(
                        "language_server exited during startup ({exit})"
                    )));
                }
                if tokio::time::Instant::now() >= deadline {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(200)).await;
            }
        }
    }

    Ok(RunningServer {
        child,
        pid,
        port,
        csrf_token,
        binary_path,
        client,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ls_listening_port_lines() {
        assert_eq!(
            parse_listening_port("I1214 00:10:00 listening on tcp port at 54321 for HTTPS"),
            Some(54321)
        );
        assert_eq!(
            parse_listening_port("listening on random port at 49152 for HTTP"),
            Some(49152)
        );
        assert_eq!(parse_listening_port("unrelated log line"), None);
    }

    #[test]
    fn extracts_open_and_oauth_urls() {
        assert_eq!(
            extract_open_url("ANTIGRAVITY_OPEN_URL: https://example.com/auth?x=1"),
            Some("https://example.com/auth?x=1".to_string())
        );
        assert_eq!(
            extract_open_url("Visit https://accounts.google.com/o/oauth2/auth?client_id=abc"),
            Some("https://accounts.google.com/o/oauth2/auth?client_id=abc".to_string())
        );
        assert_eq!(extract_open_url("ANTIGRAVITY_OPEN_URL: javascript:alert(1)"), None);
    }
}
