use std::collections::{HashMap, VecDeque};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::runtime::Runtime;
use tokio::sync::watch;
use tokio::task::JoinHandle;

use crate::config::{
    apply_prevent_sleep, discover_language_server_binary_in, load_settings, profile_gemini_dir,
    save_settings, ClientSettings,
};
use crate::connect::ConnectClient;
use crate::error::{CoreError, CoreResult};
use crate::server::{spawn_language_server, RunningServer, ServerEvent, ServerStatus};

const MAX_EVENT_QUEUE: usize = 1024;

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

#[derive(Default)]
struct EventQueue {
    events: VecDeque<CoreEvent>,
    discardable_count: usize,
}

impl EventQueue {
    fn is_discardable(event: &CoreEvent) -> bool {
        !matches!(
            event,
            CoreEvent::RpcResult { .. } | CoreEvent::ServerStatus { .. }
        )
    }

    fn push(&mut self, event: CoreEvent) {
        if Self::is_discardable(&event) {
            if self.discardable_count >= MAX_EVENT_QUEUE {
                if let Some(index) = self.events.iter().position(Self::is_discardable) {
                    self.events.remove(index);
                }
            } else {
                self.discardable_count += 1;
            }
        }
        self.events.push_back(event);
    }

    fn drain_batch(&mut self) -> Vec<CoreEvent> {
        let count = self.events.len().min(256);
        let batch: Vec<_> = self.events.drain(..count).collect();
        self.discardable_count -= batch
            .iter()
            .filter(|event| Self::is_discardable(event))
            .count();
        if self.events.is_empty() && self.events.capacity() > 512 {
            self.events.shrink_to(256);
        }
        batch
    }
}

#[derive(Default)]
struct ServerState {
    generation: u64,
    status: ServerStatus,
    running: Option<RunningServer>,
    terminating: Option<watch::Receiver<bool>>,
}

impl ServerState {
    fn set_status(&mut self, events: &Mutex<EventQueue>, next: ServerStatus) {
        self.status = next.clone();
        AgyService::push_event_into(events, CoreEvent::ServerStatus { status: next });
    }

    fn terminate_running(&mut self, runtime: &Runtime) -> Option<watch::Receiver<bool>> {
        if let Some(mut running) = self.running.take() {
            let (done, receiver) = watch::channel(false);
            runtime.spawn(async move {
                running.terminate().await;
                drop(running);
                let _ = done.send(true);
            });
            self.terminating = Some(receiver);
        }
        self.terminating.clone()
    }
}

pub struct AgyService {
    rt: Runtime,
    data_dir: Mutex<Option<PathBuf>>,
    settings: Mutex<ClientSettings>,
    server: Arc<Mutex<ServerState>>,
    logs: Arc<Mutex<VecDeque<String>>>,
    events: Arc<Mutex<EventQueue>>,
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
            server: Arc::new(Mutex::new(ServerState::default())),
            logs: Arc::new(Mutex::new(VecDeque::with_capacity(600))),
            events: Arc::new(Mutex::new(EventQueue::default())),
            streams: Arc::new(Mutex::new(HashMap::new())),
        })
    }

    fn push_event_into(queue: &Mutex<EventQueue>, event: CoreEvent) {
        if let Ok(mut q) = queue.lock() {
            q.push(event);
        }
    }

    fn push_event(&self, event: CoreEvent) {
        Self::push_event_into(&self.events, event);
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
        self.server
            .lock()
            .map(|server| server.status.clone())
            .unwrap_or_default()
    }

    pub fn get_logs(&self) -> Vec<String> {
        self.logs
            .lock()
            .map(|g| g.iter().cloned().collect())
            .unwrap_or_default()
    }

    pub fn discover_binary(&self) -> Option<String> {
        let settings = self.get_settings();
        discover_language_server_binary_in(
            settings.language_server_path.as_deref(),
            settings.managed_backends_dir.as_deref(),
        )
        .map(|p| p.to_string_lossy().to_string())
    }

    pub fn get_alpha_gate_status(&self) -> crate::alpha_patch::AlphaGateStatus {
        let settings = self.get_settings();
        let data_dir = self.data_dir.lock().ok().and_then(|g| g.clone());
        let binary = discover_language_server_binary_in(
            settings.language_server_path.as_deref(),
            settings.managed_backends_dir.as_deref(),
        );
        crate::alpha_patch::inspect_alpha_gate_status(binary.as_deref(), data_dir.as_deref())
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
        let start = self.queue_server_start(opts);
        self.rt
            .block_on(start)
            .map_err(|err| CoreError::Transport(err.to_string()))?
    }

    pub fn stop_server(&self) -> CoreResult<ServerStatus> {
        self.stop_all_streams();
        let status = ServerStatus::default();
        let terminating = {
            let mut server = self.server.lock().unwrap();
            server.generation += 1;
            server.set_status(&self.events, status.clone());
            server.terminate_running(&self.rt)
        };
        if let Some(mut done) = terminating {
            let _ = self.rt.block_on(done.wait_for(|done| *done));
        }
        Ok(status)
    }

    fn current_client(&self) -> CoreResult<ConnectClient> {
        let server = self.server.lock().unwrap();
        server
            .running
            .as_ref()
            .map(|running| running.client.clone())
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
        drop(self.queue_server_start(opts));
    }

    fn queue_server_start(&self, opts: StartServerOptions) -> JoinHandle<CoreResult<ServerStatus>> {
        let settings = self.get_settings();
        let explicit = opts.binary_path.or(settings.language_server_path);
        let binary = discover_language_server_binary_in(
            explicit.as_deref(),
            settings.managed_backends_dir.as_deref(),
        )
        .ok_or_else(|| {
            CoreError::BinaryNotFound(explicit.unwrap_or_else(|| {
                "Antigravity language_server binary not found in default locations".to_string()
            }))
        });
        let initial_status = match &binary {
            Ok(path) => ServerStatus {
                state: "starting".to_string(),
                binary_path: Some(path.to_string_lossy().to_string()),
                ..ServerStatus::default()
            },
            Err(err) => ServerStatus {
                state: "error".to_string(),
                last_error: Some(err.to_string()),
                ..ServerStatus::default()
            },
        };

        self.stop_all_streams();
        let (generation, terminating) = {
            let mut server = self.server.lock().unwrap();
            server.generation += 1;
            server.set_status(&self.events, initial_status);
            (server.generation, server.terminate_running(&self.rt))
        };
        let server = Arc::clone(&self.server);
        let logs = Arc::clone(&self.logs);
        let events = Arc::clone(&self.events);
        let data_dir = self.data_dir.lock().ok().and_then(|g| g.clone());
        let (gemini_dir, force_file_storage) =
            self.resolve_profile_isolation(opts.profile_id.as_deref(), opts.isolated);

        self.rt.spawn(async move {
            if let Some(mut done) = terminating {
                let _ = done.wait_for(|done| *done).await;
            }
            let binary_path = binary?;
            {
                let current = server.lock().unwrap();
                if current.generation != generation {
                    return Err(CoreError::StartSuperseded);
                }
                if let Ok(mut lines) = logs.lock() {
                    lines.clear();
                }
            }

            let callback_events = Arc::clone(&events);
            let on_event = Arc::new(move |event| {
                let event = match event {
                    ServerEvent::StatusChanged(status) => CoreEvent::ServerStatus { status },
                    ServerEvent::OpenExternalUrl(url) => CoreEvent::OpenExternalUrl { url },
                    ServerEvent::LogLine(line) => CoreEvent::LogLine { line },
                };
                Self::push_event_into(&callback_events, event);
            });
            let spawned = spawn_language_server(
                binary_path.clone(),
                opts.app_data_dir,
                gemini_dir,
                force_file_storage,
                settings.kill_on_exit_job,
                settings.alpha_channel_override,
                data_dir,
                logs,
                on_event,
            )
            .await;

            let mut running = match spawned {
                Ok(running) => running,
                Err(err) => {
                    let mut current = server.lock().unwrap();
                    if current.generation == generation {
                        current.set_status(
                            &events,
                            ServerStatus {
                                state: "error".to_string(),
                                binary_path: Some(binary_path.to_string_lossy().to_string()),
                                last_error: Some(err.to_string()),
                                ..ServerStatus::default()
                            },
                        );
                    }
                    return Err(err);
                }
            };
            {
                let mut current = server.lock().unwrap();
                if current.generation == generation {
                    let status = ServerStatus {
                        state: "running".to_string(),
                        port: running.port,
                        pid: running.pid,
                        binary_path: Some(running.binary_path.to_string_lossy().to_string()),
                        base_url: Some(running.client.base_url().to_string()),
                        last_error: None,
                    };
                    current.running = Some(running);
                    current.set_status(&events, status.clone());
                    tokio::spawn(Self::monitor_server(
                        Arc::clone(&server),
                        Arc::clone(&events),
                        generation,
                    ));
                    return Ok(status);
                }
            }
            running.terminate().await;
            Err(CoreError::StartSuperseded)
        })
    }

    async fn monitor_server(
        server: Arc<Mutex<ServerState>>,
        events: Arc<Mutex<EventQueue>>,
        generation: u64,
    ) {
        loop {
            {
                let mut current = server.lock().unwrap();
                if current.generation != generation {
                    return;
                }
                let Some(running) = current.running.as_mut() else {
                    return;
                };
                let error = match running.child.try_wait() {
                    Ok(None) => None,
                    Ok(Some(exit)) => Some(CoreError::ProcessExited(exit.to_string())),
                    Err(err) => Some(CoreError::Io(err)),
                };
                if let Some(error) = error {
                    let status = ServerStatus {
                        state: "error".to_string(),
                        binary_path: current.status.binary_path.clone(),
                        last_error: Some(error.to_string()),
                        ..ServerStatus::default()
                    };
                    current.running = None;
                    current.set_status(&events, status);
                    return;
                }
            }
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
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
        self.events
            .lock()
            .map(|mut queue| queue.drain_batch())
            .unwrap_or_default()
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
    fn log_burst_preserves_rpc_result_and_status() {
        let service = AgyService::new().unwrap();
        service.push_event(CoreEvent::RpcResult {
            request_id: "req_1".to_string(),
            ok: true,
            data: Some(json!({"saved": true})),
            error: None,
        });
        service.push_event(CoreEvent::ServerStatus {
            status: ServerStatus::default(),
        });
        for index in 0..MAX_EVENT_QUEUE + 10 {
            service.push_event(CoreEvent::LogLine {
                line: index.to_string(),
            });
        }

        let mut batch = service.poll_events().into_iter();
        assert!(matches!(
            batch.next(),
            Some(CoreEvent::RpcResult { ok: true, .. })
        ));
        assert!(matches!(batch.next(), Some(CoreEvent::ServerStatus { .. })));
        assert!(matches!(batch.next(), Some(CoreEvent::LogLine { line }) if line == "10"));
        let mut logs = 1 + batch.count();
        loop {
            let batch = service.poll_events();
            if batch.is_empty() {
                break;
            }
            logs += batch.len();
        }
        assert_eq!(logs, MAX_EVENT_QUEUE);
    }

    #[cfg(unix)]
    #[test]
    fn child_exit_clears_the_current_server_and_notifies_clients() {
        let service = AgyService::new().unwrap();
        service.rt.block_on(async {
            let child = tokio::process::Command::new("sh")
                .args(["-c", "exit 7"])
                .kill_on_drop(true)
                .spawn()
                .unwrap();
            let running = RunningServer {
                pid: child.id(),
                child,
                port: 12345,
                csrf_token: "test".to_string(),
                binary_path: PathBuf::from("sh"),
                client: ConnectClient::new(12345, "test".to_string()).unwrap(),
            };
            {
                let mut server = service.server.lock().unwrap();
                server.generation = 1;
                server.status = ServerStatus {
                    state: "running".to_string(),
                    pid: running.pid,
                    port: running.port,
                    base_url: Some(running.client.base_url().to_string()),
                    ..ServerStatus::default()
                };
                server.running = Some(running);
            }
            AgyService::monitor_server(Arc::clone(&service.server), Arc::clone(&service.events), 0)
                .await;
            assert!(service.current_client().is_ok());
            tokio::time::timeout(
                Duration::from_secs(2),
                AgyService::monitor_server(
                    Arc::clone(&service.server),
                    Arc::clone(&service.events),
                    1,
                ),
            )
            .await
            .unwrap();
            let status = service.get_status();
            assert_eq!(status.state, "error");
            assert_eq!(status.pid, None);
            assert_eq!(status.port, 0);
            assert!(status.last_error.as_deref().unwrap().contains('7'));
            assert!(matches!(
                service.current_client(),
                Err(CoreError::NotRunning)
            ));
            assert!(matches!(
                service.poll_events().as_slice(),
                [CoreEvent::ServerStatus { status: event_status }] if event_status == &status
            ));
        });
    }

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
