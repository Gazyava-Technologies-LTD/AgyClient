use std::collections::{HashMap, VecDeque};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::runtime::Runtime;
use tokio::task::JoinHandle;

use crate::config::{
    apply_prevent_sleep, discover_language_server_binary, load_settings, profile_gemini_dir,
    save_settings, ClientSettings,
};
use crate::connect::ConnectClient;
use crate::error::{CoreError, CoreResult};
use crate::patcher::{
    patched_binary_path, query_process_stats, resolve_launch_binary, supports_wal_passive_patch,
    PatchStatusReport,
};
use crate::server::{spawn_language_server, RunningServer, ServerEvent, ServerStatus};

const MAX_EVENT_QUEUE: usize = 4096;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum CoreEvent {
    ServerStatus {
        status: ServerStatus,
    },
    StreamMessage {
        stream_id: String,
        payload: Value,
    },
    StreamClosed {
        stream_id: String,
        error: Option<String>,
    },
    OpenExternalUrl {
        url: String,
    },
    LogLine {
        line: String,
    },
    RpcResult {
        request_id: String,
        ok: bool,
        #[serde(skip_serializing_if = "Option::is_none")]
        data: Option<Value>,
        #[serde(skip_serializing_if = "Option::is_none")]
        error: Option<String>,
    },
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct InitOptions {
    pub data_dir: Option<String>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct StartServerOptions {
    pub binary_path: Option<String>,
    pub app_data_dir: Option<String>,
    pub profile_id: Option<String>,
    #[serde(default)]
    pub isolated: bool,
}

pub struct AgyService {
    rt: Runtime,
    data_dir: Mutex<Option<PathBuf>>,
    settings: Mutex<ClientSettings>,
    status: Arc<Mutex<ServerStatus>>,
    running: Arc<tokio::sync::Mutex<Option<RunningServer>>>,
    client_cache: Arc<Mutex<Option<ConnectClient>>>,
    logs: Arc<Mutex<VecDeque<String>>>,
    events: Arc<Mutex<VecDeque<CoreEvent>>>,
    streams: Arc<Mutex<HashMap<String, JoinHandle<()>>>>,
}

impl AgyService {
    pub fn new() -> CoreResult<Self> {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .worker_threads(4)
            .thread_name("agy-core")
            .build()
            .map_err(|e| CoreError::Transport(format!("tokio runtime: {e}")))?;

        let settings = load_settings(None);
        Ok(Self {
            rt,
            data_dir: Mutex::new(None),
            settings: Mutex::new(settings),
            status: Arc::new(Mutex::new(ServerStatus::default())),
            running: Arc::new(tokio::sync::Mutex::new(None)),
            client_cache: Arc::new(Mutex::new(None)),
            logs: Arc::new(Mutex::new(VecDeque::with_capacity(600))),
            events: Arc::new(Mutex::new(VecDeque::with_capacity(256))),
            streams: Arc::new(Mutex::new(HashMap::new())),
        })
    }

    fn push_event_into(queue: &Arc<Mutex<VecDeque<CoreEvent>>>, event: CoreEvent) {
        if let Ok(mut q) = queue.lock() {
            if q.len() >= MAX_EVENT_QUEUE {
                q.pop_front();
            }
            q.push_back(event);
        }
    }

    fn push_event(&self, event: CoreEvent) {
        Self::push_event_into(&self.events, event);
    }

    fn set_status(&self, next: ServerStatus) {
        if let Ok(mut guard) = self.status.lock() {
            *guard = next.clone();
        }
        self.push_event(CoreEvent::ServerStatus { status: next });
    }

    pub fn init(&self, opts: InitOptions) -> CoreResult<ClientSettings> {
        let dir = opts.data_dir.map(PathBuf::from);
        if let Ok(mut guard) = self.data_dir.lock() {
            *guard = dir.clone();
        }
        let loaded = load_settings(dir.as_deref());
        apply_prevent_sleep(loaded.prevent_sleep);
        if let Ok(mut guard) = self.settings.lock() {
            *guard = loaded.clone();
        }
        Ok(loaded)
    }

    pub fn get_settings(&self) -> ClientSettings {
        self.settings
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    pub fn save_settings(&self, next: ClientSettings) -> CoreResult<ClientSettings> {
        let dir = self.data_dir.lock().ok().and_then(|g| g.clone());
        save_settings(dir.as_deref(), &next)?;
        apply_prevent_sleep(next.prevent_sleep);
        if let Ok(mut guard) = self.settings.lock() {
            *guard = next.clone();
        }
        Ok(next)
    }

    pub fn get_status(&self) -> ServerStatus {
        self.status
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    pub fn get_logs(&self) -> Vec<String> {
        self.logs
            .lock()
            .map(|g| g.iter().cloned().collect())
            .unwrap_or_default()
    }

    pub fn discover_binary(&self) -> Option<String> {
        let configured = self.get_settings().language_server_path;
        discover_language_server_binary(configured.as_deref())
            .map(|p| p.to_string_lossy().to_string())
    }

    pub fn get_patch_status(&self) -> PatchStatusReport {
        let settings = self.get_settings();
        let status = self.get_status();
        let dir = self.data_dir.lock().ok().and_then(|g| g.clone());
        let orig = discover_language_server_binary(settings.language_server_path.as_deref());
        let patched_path = orig
            .as_ref()
            .map(|p| patched_binary_path(dir.as_deref(), p));
        let wal_supported = orig
            .as_ref()
            .map(|p| supports_wal_passive_patch(p))
            .unwrap_or(false);
        let active_path = status.binary_path.clone();
        let using_patched = match (&active_path, &patched_path) {
            (Some(a), Some(p)) => std::path::Path::new(a) == p.as_path(),
            _ => false,
        };
        PatchStatusReport {
            original_binary_path: orig.map(|p| p.to_string_lossy().to_string()),
            active_binary_path: active_path,
            patched_binary_path: patched_path.map(|p| p.to_string_lossy().to_string()),
            wal_passive_supported: wal_supported,
            wal_passive_enabled: settings.patch_wal_passive,
            using_patched_binary: using_patched,
            process_stats: query_process_stats(status.pid),
        }
    }

    fn resolve_profile_isolation(
        &self,
        profile_id: Option<&str>,
        isolated: bool,
    ) -> (Option<PathBuf>, bool) {
        if !isolated {
            return (None, false);
        }
        let pid = profile_id
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "default");
        let Some(profile_id) = pid else {
            return (None, false);
        };
        let base_override = self.data_dir.lock().ok().and_then(|g| g.clone());
        let dir = profile_gemini_dir(base_override.as_deref(), profile_id).join("home");
        (Some(dir), true)
    }

    pub fn start_server(&self, opts: StartServerOptions) -> CoreResult<ServerStatus> {
        // Stop any existing server first.
        let _ = self.stop_server();

        let explicit = opts
            .binary_path
            .or_else(|| self.get_settings().language_server_path);
        let binary_path = discover_language_server_binary(explicit.as_deref()).ok_or_else(|| {
            let msg = explicit.unwrap_or_else(|| {
                "Antigravity language_server binary not found in default locations".to_string()
            });
            self.set_status(ServerStatus {
                state: "error".to_string(),
                last_error: Some(msg.clone()),
                ..ServerStatus::default()
            });
            CoreError::BinaryNotFound(msg)
        })?;

        self.set_status(ServerStatus {
            state: "starting".to_string(),
            port: 0,
            pid: None,
            binary_path: Some(binary_path.to_string_lossy().to_string()),
            base_url: None,
            last_error: None,
        });

        let logs = Arc::clone(&self.logs);
        if let Ok(mut l) = logs.lock() {
            l.clear();
        }

        let events_ref = Arc::clone(&self.events);
        let on_event = Arc::new(move |ev: ServerEvent| match ev {
            ServerEvent::StatusChanged(s) => {
                Self::push_event_into(&events_ref, CoreEvent::ServerStatus { status: s });
            }
            ServerEvent::OpenExternalUrl(url) => {
                Self::push_event_into(&events_ref, CoreEvent::OpenExternalUrl { url });
            }
            ServerEvent::LogLine(line) => {
                Self::push_event_into(&events_ref, CoreEvent::LogLine { line });
            }
        });

        let settings = self.get_settings();
        let data_dir = self.data_dir.lock().ok().and_then(|g| g.clone());
        let launch_path = resolve_launch_binary(
            &binary_path,
            data_dir.as_deref(),
            settings.patch_wal_passive,
        )
        .unwrap_or_else(|_| binary_path.clone());

        let (gemini_dir, force_file_storage) =
            self.resolve_profile_isolation(opts.profile_id.as_deref(), opts.isolated);
        let spawned = self.rt.block_on(spawn_language_server(
            launch_path,
            opts.app_data_dir,
            gemini_dir,
            force_file_storage,
            settings.kill_on_exit_job,
            logs,
            on_event,
        ));

        match spawned {
            Ok(srv) => {
                let status = ServerStatus {
                    state: "running".to_string(),
                    port: srv.port,
                    pid: srv.pid,
                    binary_path: Some(srv.binary_path.to_string_lossy().to_string()),
                    base_url: Some(srv.client.base_url().to_string()),
                    last_error: None,
                };
                if let Ok(mut c) = self.client_cache.lock() {
                    *c = Some(srv.client.clone());
                }
                self.rt.block_on(async {
                    let mut guard = self.running.lock().await;
                    *guard = Some(srv);
                });
                self.set_status(status.clone());
                Ok(status)
            }
            Err(err) => {
                self.set_status(ServerStatus {
                    state: "error".to_string(),
                    port: 0,
                    pid: None,
                    binary_path: Some(binary_path.to_string_lossy().to_string()),
                    base_url: None,
                    last_error: Some(err.to_string()),
                });
                Err(err)
            }
        }
    }

    pub fn stop_server(&self) -> CoreResult<ServerStatus> {
        self.stop_all_streams();
        if let Ok(mut c) = self.client_cache.lock() {
            *c = None;
        }
        self.rt.block_on(async {
            let mut guard = self.running.lock().await;
            if let Some(mut srv) = guard.take() {
                srv.terminate().await;
            }
        });
        let status = ServerStatus::default();
        self.set_status(status.clone());
        Ok(status)
    }

    fn current_client(&self) -> CoreResult<ConnectClient> {
        self.client_cache
            .lock()
            .ok()
            .and_then(|g| g.clone())
            .ok_or(CoreError::NotRunning)
    }

    pub fn rpc_unary(&self, service: &str, method: &str, body_json: &str) -> CoreResult<Value> {
        let client = self.current_client()?;
        let body: Value = if body_json.trim().is_empty() {
            json!({})
        } else {
            serde_json::from_str(body_json)?
        };
        self.rt
            .block_on(client.call_unary(service, method, &body))
    }

    pub fn rpc_async(
        &self,
        request_id: String,
        service: String,
        method: String,
        body_json: String,
    ) {
        let client = match self.current_client() {
            Ok(c) => c,
            Err(e) => {
                self.push_event(CoreEvent::RpcResult {
                    request_id,
                    ok: false,
                    data: None,
                    error: Some(e.to_string()),
                });
                return;
            }
        };
        let body: Value = if body_json.trim().is_empty() {
            json!({})
        } else {
            match serde_json::from_str(&body_json) {
                Ok(v) => v,
                Err(e) => {
                    self.push_event(CoreEvent::RpcResult {
                        request_id,
                        ok: false,
                        data: None,
                        error: Some(format!("invalid json body: {e}")),
                    });
                    return;
                }
            }
        };
        let events = Arc::clone(&self.events);
        self.rt.spawn(async move {
            match client.call_unary(&service, &method, &body).await {
                Ok(val) => {
                    Self::push_event_into(
                        &events,
                        CoreEvent::RpcResult {
                            request_id,
                            ok: true,
                            data: Some(val),
                            error: None,
                        },
                    );
                }
                Err(e) => {
                    Self::push_event_into(
                        &events,
                        CoreEvent::RpcResult {
                            request_id,
                            ok: false,
                            data: None,
                            error: Some(e.to_string()),
                        },
                    );
                }
            }
        });
    }

    pub fn start_server_async(&self, opts: StartServerOptions) {
        let explicit = opts
            .binary_path
            .or_else(|| self.get_settings().language_server_path);
        let binary_path = match discover_language_server_binary(explicit.as_deref()) {
            Some(p) => p,
            None => {
                let msg = explicit.unwrap_or_else(|| {
                    "Antigravity language_server binary not found in default locations".to_string()
                });
                self.set_status(ServerStatus {
                    state: "error".to_string(),
                    last_error: Some(msg),
                    ..ServerStatus::default()
                });
                return;
            }
        };

        self.stop_all_streams();
        if let Ok(mut c) = self.client_cache.lock() {
            *c = None;
        }
        self.set_status(ServerStatus {
            state: "starting".to_string(),
            port: 0,
            pid: None,
            binary_path: Some(binary_path.to_string_lossy().to_string()),
            base_url: None,
            last_error: None,
        });

        let running = Arc::clone(&self.running);
        let client_cache = Arc::clone(&self.client_cache);
        let status_arc = Arc::clone(&self.status);
        let logs = Arc::clone(&self.logs);
        let events = Arc::clone(&self.events);
        let app_data_dir = opts.app_data_dir.clone();
        let settings = self.get_settings();
        let data_dir = self.data_dir.lock().ok().and_then(|g| g.clone());
        let patch_wal_passive = settings.patch_wal_passive;
        let kill_on_exit_job = settings.kill_on_exit_job;
        let (gemini_dir, force_file_storage) =
            self.resolve_profile_isolation(opts.profile_id.as_deref(), opts.isolated);

        self.rt.spawn(async move {
            {
                let mut guard = running.lock().await;
                if let Some(mut old) = guard.take() {
                    old.terminate().await;
                }
            }
            if let Ok(mut l) = logs.lock() {
                l.clear();
            }

            let launch_path = match tokio::task::spawn_blocking({
                let orig = binary_path.clone();
                let dir = data_dir.clone();
                move || resolve_launch_binary(&orig, dir.as_deref(), patch_wal_passive)
            })
            .await
            {
                Ok(Ok(p)) => p,
                _ => binary_path.clone(),
            };

            let events_for_cb = Arc::clone(&events);
            let on_event = Arc::new(move |ev: ServerEvent| match ev {
                ServerEvent::StatusChanged(s) => {
                    Self::push_event_into(&events_for_cb, CoreEvent::ServerStatus { status: s });
                }
                ServerEvent::OpenExternalUrl(url) => {
                    Self::push_event_into(&events_for_cb, CoreEvent::OpenExternalUrl { url });
                }
                ServerEvent::LogLine(line) => {
                    Self::push_event_into(&events_for_cb, CoreEvent::LogLine { line });
                }
            });

            match spawn_language_server(
                launch_path,
                app_data_dir,
                gemini_dir,
                force_file_storage,
                kill_on_exit_job,
                logs,
                on_event,
            )
            .await
            {
                Ok(srv) => {
                    let next = ServerStatus {
                        state: "running".to_string(),
                        port: srv.port,
                        pid: srv.pid,
                        binary_path: Some(srv.binary_path.to_string_lossy().to_string()),
                        base_url: Some(srv.client.base_url().to_string()),
                        last_error: None,
                    };
                    if let Ok(mut c) = client_cache.lock() {
                        *c = Some(srv.client.clone());
                    }
                    {
                        let mut guard = running.lock().await;
                        *guard = Some(srv);
                    }
                    if let Ok(mut s) = status_arc.lock() {
                        *s = next.clone();
                    }
                    Self::push_event_into(&events, CoreEvent::ServerStatus { status: next });
                }
                Err(err) => {
                    let next = ServerStatus {
                        state: "error".to_string(),
                        port: 0,
                        pid: None,
                        binary_path: Some(binary_path.to_string_lossy().to_string()),
                        base_url: None,
                        last_error: Some(err.to_string()),
                    };
                    if let Ok(mut s) = status_arc.lock() {
                        *s = next.clone();
                    }
                    Self::push_event_into(&events, CoreEvent::ServerStatus { status: next });
                }
            }
        });
    }

    pub fn start_stream(
        &self,
        stream_id: String,
        service: String,
        method: String,
        body_json: String,
    ) -> CoreResult<()> {
        let client = self.current_client()?;
        let body: Value = if body_json.trim().is_empty() {
            json!({})
        } else {
            serde_json::from_str(&body_json)?
        };

        // Cancel existing stream with the same ID if present.
        self.stop_stream(&stream_id);

        let events = Arc::clone(&self.events);
        let streams_map = Arc::clone(&self.streams);
        let id_clone = stream_id.clone();

        let handle = self.rt.spawn(async move {
            let events_for_msg = Arc::clone(&events);
            let id_for_msg = id_clone.clone();
            let res = client
                .call_server_stream(&service, &method, &body, move |payload| {
                    Self::push_event_into(
                        &events_for_msg,
                        CoreEvent::StreamMessage {
                            stream_id: id_for_msg.clone(),
                            payload,
                        },
                    );
                })
                .await;

            let err_str = res.err().map(|e| e.to_string());
            Self::push_event_into(
                &events,
                CoreEvent::StreamClosed {
                    stream_id: id_clone.clone(),
                    error: err_str,
                },
            );
            if let Ok(mut map) = streams_map.lock() {
                map.remove(&id_clone);
            }
        });

        if let Ok(mut map) = self.streams.lock() {
            map.insert(stream_id, handle);
        }
        Ok(())
    }

    pub fn stop_stream(&self, stream_id: &str) {
        if let Ok(mut map) = self.streams.lock() {
            if let Some(handle) = map.remove(stream_id) {
                handle.abort();
            }
        }
    }

    pub fn stop_all_streams(&self) {
        if let Ok(mut map) = self.streams.lock() {
            for (_, handle) in map.drain() {
                handle.abort();
            }
        }
    }

    pub fn poll_events(&self) -> Vec<CoreEvent> {
        let Ok(mut q) = self.events.lock() else {
            return Vec::new();
        };
        let mut out = Vec::with_capacity(q.len().min(256));
        while out.len() < 256 {
            if let Some(ev) = q.pop_front() {
                out.push(ev);
            } else {
                break;
            }
        }
        out
    }

    pub fn shutdown(&self) {
        apply_prevent_sleep(false);
        let _ = self.stop_server();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn serializes_core_event_fields_as_camel_case() {
        let ev = CoreEvent::RpcResult {
            request_id: "req_1".to_string(),
            ok: true,
            data: Some(json!({"hello": 1})),
            error: None,
        };
        let v = serde_json::to_value(&ev).unwrap();
        assert_eq!(v["type"], "rpcResult");
        assert_eq!(v["requestId"], "req_1");

        let sev = CoreEvent::StreamMessage {
            stream_id: "agent_state".to_string(),
            payload: json!({}),
        };
        let sv = serde_json::to_value(&sev).unwrap();
        assert_eq!(sv["type"], "streamMessage");
        assert_eq!(sv["streamId"], "agent_state");
    }
}
