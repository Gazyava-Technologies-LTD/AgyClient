use std::collections::{HashMap, VecDeque};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::runtime::{Handle, Runtime};
use tokio::sync::{watch, Notify, OwnedSemaphorePermit, Semaphore};
use tokio::task::{AbortHandle, JoinHandle};

use crate::config::{
    apply_prevent_sleep, discover_language_server_binary_in, load_settings, profile_gemini_dir,
    save_settings, ClientSettings,
};
use crate::connect::{ConnectClient, MAX_CONNECT_FRAME_BYTES};
use crate::error::{CoreError, CoreResult};
use crate::lock_or_recover;
use crate::server::{
    append_log, bounded_log_line, spawn_language_server_cancellable, RunningServer, ServerEvent,
    ServerStatus, MAX_LOG_BYTES,
};

const MAX_EVENT_QUEUE: usize = 1024;
const MAX_BATCH_STREAM_BYTES: usize = 4 * 1024 * 1024;
const MAX_PENDING_RPCS: usize = 96;
const MAX_STREAM_EVENTS_PER_ID: usize = MAX_EVENT_QUEUE / 2;
// Let each subscription queue at least one full frame while reserving space for others.
const MAX_STREAM_BYTES_PER_ID: usize = MAX_CONNECT_FRAME_BYTES;
const MAX_STREAM_BYTES: usize = MAX_STREAM_BYTES_PER_ID * 2;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(
    tag = "type",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum CoreEvent {
    ServerStatus {
        status: ServerStatus,
    },
    PoolWorkerStatus {
        profile_id: String,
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
struct StreamBacklog {
    count: usize,
    bytes: usize,
}

struct QueuedEvent {
    event: CoreEvent,
    stream_bytes: usize,
    rpc_slot: Option<OwnedSemaphorePermit>,
}

#[derive(Default)]
struct EventQueue {
    events: VecDeque<QueuedEvent>,
    log_count: usize,
    streams: StreamBacklog,
    stream_backlogs: HashMap<String, StreamBacklog>,
    stream_capacity: Arc<Notify>,
}

impl EventQueue {
    fn push(&mut self, event: CoreEvent) -> Option<CoreEvent> {
        let stream_bytes = match &event {
            CoreEvent::StreamMessage { payload, .. } => payload.to_string().len(),
            _ => 0,
        };
        self.push_sized(event, stream_bytes)
    }

    fn push_sized(&mut self, mut event: CoreEvent, stream_bytes: usize) -> Option<CoreEvent> {
        match &mut event {
            CoreEvent::LogLine { line } => {
                if line.capacity() > MAX_LOG_BYTES {
                    *line = bounded_log_line(line).to_owned();
                }
                if self.log_count == MAX_EVENT_QUEUE {
                    let oldest = self
                        .events
                        .iter()
                        .position(|item| matches!(item.event, CoreEvent::LogLine { .. }));
                    if let Some(index) = oldest {
                        self.events.remove(index);
                    }
                } else {
                    self.log_count += 1;
                }
            }
            CoreEvent::StreamMessage { stream_id, .. } => {
                if self.streams.count >= MAX_EVENT_QUEUE
                    || self.streams.bytes + stream_bytes > MAX_STREAM_BYTES
                    || stream_bytes > MAX_STREAM_BYTES_PER_ID
                {
                    return Some(event);
                }
                let backlog = self.stream_backlogs.entry(stream_id.clone()).or_default();
                if backlog.count >= MAX_STREAM_EVENTS_PER_ID
                    || backlog.bytes + stream_bytes > MAX_STREAM_BYTES_PER_ID
                {
                    return Some(event);
                }
                backlog.count += 1;
                backlog.bytes += stream_bytes;
                self.streams.count += 1;
                self.streams.bytes += stream_bytes;
            }
            _ => {}
        }
        self.events.push_back(QueuedEvent {
            event,
            stream_bytes,
            rpc_slot: None,
        });
        None
    }

    fn push_rpc_result(&mut self, event: CoreEvent, slot: OwnedSemaphorePermit) {
        self.events.push_back(QueuedEvent {
            event,
            stream_bytes: 0,
            rpc_slot: Some(slot),
        });
    }

    fn discard_stream_events(&mut self, stream_id: Option<&str>) {
        self.events.retain(|item| match &item.event {
            CoreEvent::StreamMessage {
                stream_id: queued_id,
                ..
            }
            | CoreEvent::StreamClosed {
                stream_id: queued_id,
                ..
            } => stream_id.is_some_and(|id| id != queued_id),
            _ => true,
        });
        if let Some(id) = stream_id {
            if let Some(backlog) = self.stream_backlogs.remove(id) {
                self.streams.count -= backlog.count;
                self.streams.bytes -= backlog.bytes;
            }
        } else {
            self.streams = StreamBacklog::default();
            self.stream_backlogs.clear();
        }
        self.stream_capacity.notify_waiters();
    }

    fn discard_previous_server_events(&mut self) {
        self.events
            .retain(|item| matches!(item.event, CoreEvent::RpcResult { .. }));
        self.log_count = 0;
        self.streams = StreamBacklog::default();
        self.stream_backlogs.clear();
        self.stream_capacity.notify_waiters();
    }

    fn drain_batch(&mut self) -> Vec<CoreEvent> {
        let mut bytes = 0;
        let count = self
            .events
            .iter()
            .take(256)
            .enumerate()
            .take_while(|(index, item)| {
                bytes += item.stream_bytes;
                // An oversized first message must be delivered to keep the queue moving.
                *index == 0 || bytes <= MAX_BATCH_STREAM_BYTES
            })
            .count();
        let before = self.streams.count;
        let mut batch = Vec::with_capacity(count);
        for QueuedEvent {
            event,
            stream_bytes,
            rpc_slot: _rpc_slot,
        } in self.events.drain(..count)
        {
            match &event {
                CoreEvent::LogLine { .. } => self.log_count -= 1,
                CoreEvent::StreamMessage { stream_id, .. } => {
                    self.streams.count -= 1;
                    self.streams.bytes -= stream_bytes;
                    let backlog = self.stream_backlogs.get_mut(stream_id).unwrap();
                    backlog.count -= 1;
                    backlog.bytes -= stream_bytes;
                    if backlog.count == 0 {
                        self.stream_backlogs.remove(stream_id);
                    }
                }
                _ => {}
            }
            batch.push(event);
        }
        if self.streams.count < before {
            self.stream_capacity.notify_waiters();
        }
        if self.events.is_empty() && self.events.capacity() > 512 {
            self.events.shrink_to(256);
        }
        batch
    }
}

#[derive(Default)]
struct ServerState {
    generation: u64,
    next_subscription: u64,
    subscriptions: HashMap<String, Subscription>,
    status: ServerStatus,
    starting: Option<PendingStart>,
    running: Option<RunningServer>,
    terminating: Option<watch::Receiver<bool>>,
}

struct Subscription {
    generation: u64,
    task: AbortHandle,
}

struct PendingStart {
    cancel: watch::Sender<bool>,
    done: watch::Receiver<bool>,
}

impl ServerState {
    fn advance_generation(&mut self, events: &Mutex<EventQueue>) {
        self.generation += 1;
        self.abort_streams();
        lock_or_recover(events).discard_previous_server_events();
    }

    fn abort_streams(&mut self) {
        for (_, subscription) in self.subscriptions.drain() {
            subscription.task.abort();
        }
    }

    fn is_current_stream(&self, stream_id: &str, generation: u64) -> bool {
        self.subscriptions
            .get(stream_id)
            .is_some_and(|stream| stream.generation == generation)
    }

    fn stop_stream(&mut self, stream_id: &str, events: &Mutex<EventQueue>) {
        if let Some(subscription) = self.subscriptions.remove(stream_id) {
            subscription.task.abort();
        }
        lock_or_recover(events).discard_stream_events(Some(stream_id));
    }

    fn finish_stream(
        &mut self,
        stream_id: String,
        generation: u64,
        error: Option<String>,
        events: &Mutex<EventQueue>,
    ) {
        if self.is_current_stream(&stream_id, generation) {
            self.subscriptions.remove(&stream_id);
            AgyService::push_event_into(events, CoreEvent::StreamClosed { stream_id, error });
        }
    }

    fn set_status(&mut self, events: &Mutex<EventQueue>, next: ServerStatus) {
        crate::diag_log::log_line(
            if next.state == "error" { "ERROR" } else { "INFO" },
            "SERVER",
            &format!(
                "state={} port={} pid={:?} err={:?}",
                next.state, next.port, next.pid, next.last_error
            ),
        );
        self.status = next.clone();
        AgyService::push_event_into(events, CoreEvent::ServerStatus { status: next });
    }

    fn terminate_previous(&mut self, runtime: &Handle) -> Option<watch::Receiver<bool>> {
        if let Some(starting) = self.starting.take() {
            let _ = starting.cancel.send(true);
            self.terminating = Some(starting.done);
        }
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
    active_profile_id: Mutex<String>,
    server: Arc<Mutex<ServerState>>,
    pool: Arc<Mutex<HashMap<String, Arc<Mutex<ServerState>>>>>,
    logs: Arc<Mutex<VecDeque<String>>>,
    events: Arc<Mutex<EventQueue>>,
    rpc_slots: Arc<Semaphore>,
}

impl AgyService {
    pub fn new() -> CoreResult<Self> {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .worker_threads(4)
            .thread_name("agy-core")
            .build()
            .map_err(|e| CoreError::Transport(format!("tokio runtime: {e}")))?;

        let settings = load_settings(None).unwrap_or_default();
        let active_profile_id = if settings.active_account_id.trim().is_empty() {
            "default".to_string()
        } else {
            settings.active_account_id.clone()
        };
        Ok(Self {
            rt,
            data_dir: Mutex::new(None),
            settings: Mutex::new(settings),
            active_profile_id: Mutex::new(active_profile_id),
            server: Arc::new(Mutex::new(ServerState::default())),
            pool: Arc::new(Mutex::new(HashMap::new())),
            logs: Arc::new(Mutex::new(VecDeque::with_capacity(600))),
            events: Arc::new(Mutex::new(EventQueue::default())),
            rpc_slots: Arc::new(Semaphore::new(MAX_PENDING_RPCS)),
        })
    }

    fn push_event_into(queue: &Mutex<EventQueue>, event: CoreEvent) {
        if lock_or_recover(queue).push(event).is_some() {
            tracing::error!("stream event sent without backpressure");
        }
    }

    async fn push_stream_event_into(
        server: &Mutex<ServerState>,
        generation: u64,
        events: &Mutex<EventQueue>,
        stream_id: &str,
        payload: Value,
        stream_bytes: usize,
    ) -> CoreResult<()> {
        let capacity = Arc::clone(&lock_or_recover(events).stream_capacity);
        let mut event = CoreEvent::StreamMessage {
            stream_id: stream_id.to_string(),
            payload,
        };
        loop {
            // Register before checking capacity so a concurrent drain cannot be missed.
            let available = capacity.notified();
            {
                let active = lock_or_recover(server);
                if !active.is_current_stream(stream_id, generation) {
                    return Err(CoreError::StartSuperseded);
                }
                let mut queue = lock_or_recover(events);
                match queue.push_sized(event, stream_bytes) {
                    None => return Ok(()),
                    Some(pending) => event = pending,
                }
            }
            available.await;
        }
    }

    pub fn init(&self, opts: InitOptions) -> CoreResult<ClientSettings> {
        let dir = opts
            .data_dir
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(PathBuf::from);
        let loaded = load_settings(dir.as_deref())?;
        let log_path = crate::diag_log::init_log_path(dir.as_deref());
        crate::diag_log::log_line(
            "INFO",
            "CORE",
            &format!(
                "init pid={} log={} active_account={} planner_mode={}",
                std::process::id(),
                log_path.display(),
                loaded.active_account_id,
                loaded.planner_mode
            ),
        );
        let mut data_dir = lock_or_recover(&self.data_dir);
        let mut settings = lock_or_recover(&self.settings);
        apply_prevent_sleep(loaded.prevent_sleep);
        *data_dir = dir;
        *settings = loaded.clone();
        Ok(loaded)
    }

    pub fn get_settings(&self) -> ClientSettings {
        lock_or_recover(&self.settings).clone()
    }

    pub fn read_settings(&self) -> CoreResult<ClientSettings> {
        let dir = lock_or_recover(&self.data_dir).clone();
        let mut current = lock_or_recover(&self.settings);
        let loaded = load_settings(dir.as_deref())?;
        if current.prevent_sleep != loaded.prevent_sleep {
            apply_prevent_sleep(loaded.prevent_sleep);
        }
        *current = loaded.clone();
        Ok(loaded)
    }

    pub fn save_settings(
        &self,
        before: Option<ClientSettings>,
        next: ClientSettings,
    ) -> CoreResult<ClientSettings> {
        let dir = lock_or_recover(&self.data_dir).clone();
        let mut current = lock_or_recover(&self.settings);
        let merged = save_settings(dir.as_deref(), before.as_ref().unwrap_or(&current), &next)?;
        apply_prevent_sleep(merged.prevent_sleep);
        *current = merged.clone();
        Ok(merged)
    }

    pub fn get_status(&self) -> ServerStatus {
        lock_or_recover(&self.server).status.clone()
    }

    pub fn get_logs(&self) -> Vec<String> {
        lock_or_recover(&self.logs).iter().cloned().collect()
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
        let data_dir = lock_or_recover(&self.data_dir).clone();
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
        let base_override = lock_or_recover(&self.data_dir).clone();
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
        let (status, terminating) = self.begin_server_stop();
        if let Some(mut done) = terminating {
            let _ = self.rt.block_on(done.wait_for(|done| *done));
        }
        Ok(status)
    }

    pub fn stop_server_async(&self) -> ServerStatus {
        self.begin_server_stop().0
    }

    fn begin_server_stop(&self) -> (ServerStatus, Option<watch::Receiver<bool>>) {
        let status = ServerStatus::default();
        let mut server = lock_or_recover(&self.server);
        server.advance_generation(&self.events);
        server.set_status(&self.events, status.clone());
        (status, server.terminate_previous(self.rt.handle()))
    }

    fn current_client(&self) -> CoreResult<ConnectClient> {
        let server = lock_or_recover(&self.server);
        server
            .running
            .as_ref()
            .map(|running| running.client.clone())
            .ok_or(CoreError::NotRunning)
    }

    pub fn rpc_unary(&self, service: &str, method: &str, body_json: &str) -> CoreResult<Value> {
        let _slot = self.reserve_rpc(body_json)?;
        let client = self.current_client()?;
        let body: Value = if body_json.trim().is_empty() {
            json!({})
        } else {
            serde_json::from_str(body_json)?
        };
        self.rt.block_on(client.call_unary(service, method, &body))
    }

    fn reserve_rpc(&self, body_json: &str) -> CoreResult<OwnedSemaphorePermit> {
        crate::connect::check_rpc_body_size(body_json.len(), "request")?;
        self.rpc_slots.clone().try_acquire_owned().map_err(|_| {
            CoreError::Transport(
                "too many pending RPCs; try again after polling events".to_string(),
            )
        })
    }

    pub fn rpc_async(
        &self,
        request_id: String,
        service: String,
        method: String,
        body_json: String,
    ) -> CoreResult<()> {
        let slot = self.reserve_rpc(&body_json)?;
        let client = self.current_client();
        let events = Arc::clone(&self.events);
        let complete = move |result: CoreResult<Value>| {
            let (data, error) = match result {
                Ok(value) => (Some(value), None),
                Err(error) => (None, Some(error.to_string())),
            };
            lock_or_recover(&events).push_rpc_result(
                CoreEvent::RpcResult {
                    request_id,
                    ok: data.is_some(),
                    data,
                    error,
                },
                slot,
            );
        };

        let client = match client {
            Ok(client) => client,
            Err(error) => {
                complete(Err(error));
                return Ok(());
            }
        };
        self.rt.spawn(async move {
            let result = async {
                let body = if body_json.trim().is_empty() {
                    json!({})
                } else {
                    serde_json::from_str(&body_json).map_err(|error| {
                        CoreError::InvalidInput(format!("invalid json body: {error}"))
                    })?
                };
                drop(body_json);
                client.call_unary(&service, &method, &body).await
            }
            .await;
            complete(result);
        });
        Ok(())
    }

    pub fn start_server_async(&self, opts: StartServerOptions) {
        drop(self.queue_server_start(opts));
    }

    fn queue_server_start(&self, opts: StartServerOptions) -> JoinHandle<CoreResult<ServerStatus>> {
        let settings = self.get_settings();
        let normalized_profile = opts
            .profile_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("default")
            .to_string();
        // Avoid running two language_server instances for the same profile simultaneously.
        self.pool_stop_worker(&normalized_profile);
        *lock_or_recover(&self.active_profile_id) = normalized_profile;
        let binary = if let Some(path) = opts
            .binary_path
            .as_deref()
            .map(str::trim)
            .filter(|path| !path.is_empty())
        {
            let binary = PathBuf::from(path);
            binary
                .is_file()
                .then_some(binary)
                .ok_or_else(|| CoreError::BinaryNotFound(path.to_string()))
        } else {
            discover_language_server_binary_in(
                settings.language_server_path.as_deref(),
                settings.managed_backends_dir.as_deref(),
            )
            .ok_or_else(|| {
                CoreError::BinaryNotFound(settings.language_server_path.unwrap_or_else(|| {
                    "Antigravity language_server binary not found in default locations".to_string()
                }))
            })
        };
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

        let (cancel, mut cancelled) = watch::channel(false);
        let (start_done, done) = watch::channel(false);
        let (generation, terminating) = {
            let mut server = lock_or_recover(&self.server);
            server.advance_generation(&self.events);
            server.set_status(&self.events, initial_status);
            let terminating = server.terminate_previous(self.rt.handle());
            if binary.is_ok() {
                server.starting = Some(PendingStart { cancel, done });
            }
            (server.generation, terminating)
        };
        let server = Arc::clone(&self.server);
        let logs = Arc::clone(&self.logs);
        let events = Arc::clone(&self.events);
        let data_dir = lock_or_recover(&self.data_dir).clone();
        let (gemini_dir, force_file_storage) =
            self.resolve_profile_isolation(opts.profile_id.as_deref(), opts.isolated);

        self.rt.spawn(async move {
            // Closing the channel lets Stop and replacement starts proceed after cleanup.
            let _start_done = start_done;
            if let Some(mut done) = terminating {
                let _ = done.wait_for(|done| *done).await;
            }
            let binary_path = binary?;
            {
                let current = lock_or_recover(&server);
                if current.generation != generation {
                    return Err(CoreError::StartSuperseded);
                }
                lock_or_recover(&logs).clear();
            }

            let callback_events = Arc::clone(&events);
            let callback_server = Arc::clone(&server);
            let on_event = Arc::new(move |event| {
                let current = lock_or_recover(&callback_server);
                if current.generation != generation {
                    return;
                }
                let event = match event {
                    ServerEvent::StatusChanged(status) => CoreEvent::ServerStatus { status },
                    ServerEvent::OpenExternalUrl(url) => CoreEvent::OpenExternalUrl { url },
                    ServerEvent::LogLine(line) => {
                        append_log(&logs, &line);
                        CoreEvent::LogLine { line }
                    }
                };
                Self::push_event_into(&callback_events, event);
            });
            let spawned = spawn_language_server_cancellable(
                binary_path.clone(),
                opts.app_data_dir,
                gemini_dir,
                force_file_storage,
                settings.kill_on_exit_job,
                settings.alpha_channel_override,
                data_dir,
                on_event,
                async {
                    let _ = cancelled.wait_for(|cancelled| *cancelled).await;
                },
            )
            .await;

            let mut running = match spawned {
                Ok(running) => running,
                Err(err) => {
                    let mut current = lock_or_recover(&server);
                    if current.generation == generation {
                        current.starting = None;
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
                let mut current = lock_or_recover(&server);
                if current.generation == generation {
                    let status = ServerStatus {
                        state: "running".to_string(),
                        port: running.port,
                        pid: running.pid,
                        binary_path: Some(running.binary_path.to_string_lossy().to_string()),
                        base_url: Some(running.client.base_url().to_string()),
                        last_error: None,
                    };
                    current.starting = None;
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
                let mut current = lock_or_recover(&server);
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
                    current.abort_streams();
                    current.terminate_previous(&Handle::current());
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
        crate::connect::check_rpc_body_size(body_json.len(), "stream")?;
        let mut current = lock_or_recover(&self.server);
        let client = current
            .running
            .as_ref()
            .map(|running| running.client.clone())
            .ok_or(CoreError::NotRunning)?;
        let body: Value = if body_json.trim().is_empty() {
            json!({})
        } else {
            serde_json::from_str(&body_json)?
        };

        // Invalidate queued messages and completion even if the old task already returned.
        current.stop_stream(&stream_id, &self.events);
        current.next_subscription += 1;
        let generation = current.next_subscription;

        let events = Arc::clone(&self.events);
        let server = Arc::clone(&self.server);
        let id_clone = stream_id.clone();

        let handle = self.rt.spawn(async move {
            let events_for_msg = Arc::clone(&events);
            let server_for_msg = Arc::clone(&server);
            let id_for_msg = id_clone.clone();
            let res = client
                .call_server_stream_with_backpressure(
                    &service,
                    &method,
                    &body,
                    move |payload, stream_bytes| {
                        let events = Arc::clone(&events_for_msg);
                        let server = Arc::clone(&server_for_msg);
                        let stream_id = id_for_msg.clone();
                        async move {
                            Self::push_stream_event_into(
                                &server,
                                generation,
                                &events,
                                &stream_id,
                                payload,
                                stream_bytes,
                            )
                            .await
                        }
                    },
                )
                .await;

            lock_or_recover(&server).finish_stream(
                id_clone,
                generation,
                res.err().map(|e| e.to_string()),
                &events,
            );
        });

        current.subscriptions.insert(
            stream_id,
            Subscription {
                generation,
                task: handle.abort_handle(),
            },
        );
        Ok(())
    }

    pub fn stop_stream(&self, stream_id: &str) {
        lock_or_recover(&self.server).stop_stream(stream_id, &self.events);
        let workers: Vec<Arc<Mutex<ServerState>>> =
            lock_or_recover(&self.pool).values().cloned().collect();
        for worker in workers {
            lock_or_recover(&worker).stop_stream(stream_id, &self.events);
        }
    }

    pub fn stop_all_streams(&self) {
        let mut current = lock_or_recover(&self.server);
        current.abort_streams();
        let workers: Vec<Arc<Mutex<ServerState>>> =
            lock_or_recover(&self.pool).values().cloned().collect();
        for worker in workers {
            lock_or_recover(&worker).abort_streams();
        }
        lock_or_recover(&self.events).discard_stream_events(None);
    }

    fn set_pool_worker_status(
        profile_id: &str,
        worker: &mut ServerState,
        events: &Mutex<EventQueue>,
        next: ServerStatus,
    ) {
        crate::diag_log::log_line(
            if next.state == "error" { "ERROR" } else { "INFO" },
            "POOL",
            &format!(
                "profile={} state={} port={} pid={:?} err={:?}",
                profile_id, next.state, next.port, next.pid, next.last_error
            ),
        );
        worker.status = next.clone();
        Self::push_event_into(
            events,
            CoreEvent::PoolWorkerStatus {
                profile_id: profile_id.to_string(),
                status: next,
            },
        );
    }

    fn resolve_server_for_profile(&self, profile_id: &str) -> Option<Arc<Mutex<ServerState>>> {
        let trimmed = profile_id.trim();
        if trimmed.is_empty() {
            return Some(Arc::clone(&self.server));
        }
        if let Some(worker) = lock_or_recover(&self.pool).get(trimmed).cloned() {
            return Some(worker);
        }
        let active = lock_or_recover(&self.active_profile_id).clone();
        if active == trimmed {
            return Some(Arc::clone(&self.server));
        }
        None
    }

    pub fn pool_statuses(&self) -> HashMap<String, ServerStatus> {
        let mut out = HashMap::new();
        let active_id = lock_or_recover(&self.active_profile_id).clone();
        let primary_status = lock_or_recover(&self.server).status.clone();
        if !active_id.is_empty() {
            out.insert(active_id, primary_status);
        }
        let workers: Vec<(String, Arc<Mutex<ServerState>>)> = lock_or_recover(&self.pool)
            .iter()
            .map(|(k, v)| (k.clone(), Arc::clone(v)))
            .collect();
        for (pid, state) in workers {
            out.insert(pid, lock_or_recover(&state).status.clone());
        }
        out
    }

    pub fn pool_start_worker_async(&self, opts: StartServerOptions) -> CoreResult<ServerStatus> {
        let profile_id = opts
            .profile_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| CoreError::InvalidInput("profileId is required".to_string()))?
            .to_string();

        // Reuse the primary server if it is already running/starting for this exact profile.
        {
            let active_id = lock_or_recover(&self.active_profile_id).clone();
            if active_id == profile_id {
                let primary = lock_or_recover(&self.server);
                if primary.status.state == "running" || primary.status.state == "starting" {
                    let status = primary.status.clone();
                    Self::push_event_into(
                        &self.events,
                        CoreEvent::PoolWorkerStatus {
                            profile_id,
                            status: status.clone(),
                        },
                    );
                    return Ok(status);
                }
            }
        }

        let worker_state = {
            let mut pool = lock_or_recover(&self.pool);
            Arc::clone(
                pool.entry(profile_id.clone())
                    .or_insert_with(|| Arc::new(Mutex::new(ServerState::default()))),
            )
        };

        // If already running or starting, emit current status and return without respawning.
        {
            let guard = lock_or_recover(&worker_state);
            if guard.status.state == "running" || guard.status.state == "starting" {
                let status = guard.status.clone();
                Self::push_event_into(
                    &self.events,
                    CoreEvent::PoolWorkerStatus {
                        profile_id,
                        status: status.clone(),
                    },
                );
                return Ok(status);
            }
        }

        let settings = self.get_settings();
        let binary = if let Some(path) = opts
            .binary_path
            .as_deref()
            .map(str::trim)
            .filter(|path| !path.is_empty())
        {
            let binary = PathBuf::from(path);
            binary
                .is_file()
                .then_some(binary)
                .ok_or_else(|| CoreError::BinaryNotFound(path.to_string()))
        } else {
            discover_language_server_binary_in(
                settings.language_server_path.as_deref(),
                settings.managed_backends_dir.as_deref(),
            )
            .ok_or_else(|| {
                CoreError::BinaryNotFound(settings.language_server_path.unwrap_or_else(|| {
                    "Antigravity language_server binary not found in default locations".to_string()
                }))
            })
        };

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

        let (cancel, mut cancelled) = watch::channel(false);
        let (start_done, done) = watch::channel(false);
        let (generation, terminating) = {
            let mut worker = lock_or_recover(&worker_state);
            worker.generation += 1;
            worker.abort_streams();
            Self::set_pool_worker_status(
                &profile_id,
                &mut worker,
                &self.events,
                initial_status.clone(),
            );
            let terminating = worker.terminate_previous(self.rt.handle());
            if binary.is_ok() {
                worker.starting = Some(PendingStart { cancel, done });
            }
            (worker.generation, terminating)
        };

        if binary.is_err() {
            return Ok(initial_status);
        }

        let isolated = opts.isolated || profile_id != "default";
        let (gemini_dir, force_file_storage) =
            self.resolve_profile_isolation(Some(&profile_id), isolated);
        let data_dir = lock_or_recover(&self.data_dir).clone();
        let events = Arc::clone(&self.events);
        let worker_for_task = Arc::clone(&worker_state);
        let pid_for_task = profile_id.clone();

        self.rt.spawn(async move {
            let _start_done = start_done;
            if let Some(mut done) = terminating {
                let _ = done.wait_for(|done| *done).await;
            }
            let Ok(binary_path) = binary else {
                return;
            };
            {
                let current = lock_or_recover(&worker_for_task);
                if current.generation != generation {
                    return;
                }
            }
            let callback_events = Arc::clone(&events);
            let callback_worker = Arc::clone(&worker_for_task);
            let callback_pid = pid_for_task.clone();
            let on_event = Arc::new(move |event| {
                let current = lock_or_recover(&callback_worker);
                if current.generation != generation {
                    return;
                }
                if let ServerEvent::StatusChanged(status) = event {
                    Self::push_event_into(
                        &callback_events,
                        CoreEvent::PoolWorkerStatus {
                            profile_id: callback_pid.clone(),
                            status,
                        },
                    );
                }
            });
            let spawned = spawn_language_server_cancellable(
                binary_path.clone(),
                opts.app_data_dir,
                gemini_dir,
                force_file_storage,
                settings.kill_on_exit_job,
                settings.alpha_channel_override,
                data_dir,
                on_event,
                async {
                    let _ = cancelled.wait_for(|cancelled| *cancelled).await;
                },
            )
            .await;

            let mut running = match spawned {
                Ok(running) => running,
                Err(err) => {
                    let mut current = lock_or_recover(&worker_for_task);
                    if current.generation == generation {
                        current.starting = None;
                        Self::set_pool_worker_status(
                            &pid_for_task,
                            &mut current,
                            &events,
                            ServerStatus {
                                state: "error".to_string(),
                                binary_path: Some(binary_path.to_string_lossy().to_string()),
                                last_error: Some(err.to_string()),
                                ..ServerStatus::default()
                            },
                        );
                    }
                    return;
                }
            };
            {
                let mut current = lock_or_recover(&worker_for_task);
                if current.generation == generation {
                    let status = ServerStatus {
                        state: "running".to_string(),
                        port: running.port,
                        pid: running.pid,
                        binary_path: Some(running.binary_path.to_string_lossy().to_string()),
                        base_url: Some(running.client.base_url().to_string()),
                        last_error: None,
                    };
                    current.starting = None;
                    current.running = Some(running);
                    Self::set_pool_worker_status(&pid_for_task, &mut current, &events, status);
                    tokio::spawn(Self::monitor_pool_worker(
                        pid_for_task,
                        Arc::clone(&worker_for_task),
                        Arc::clone(&events),
                        generation,
                    ));
                    return;
                }
            }
            running.terminate().await;
        });

        Ok(initial_status)
    }

    async fn monitor_pool_worker(
        profile_id: String,
        worker: Arc<Mutex<ServerState>>,
        events: Arc<Mutex<EventQueue>>,
        generation: u64,
    ) {
        loop {
            {
                let mut current = lock_or_recover(&worker);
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
                    current.abort_streams();
                    current.terminate_previous(&Handle::current());
                    Self::set_pool_worker_status(&profile_id, &mut current, &events, status);
                    return;
                }
            }
            tokio::time::sleep(Duration::from_millis(250)).await;
        }
    }

    pub fn pool_stop_worker(&self, profile_id: &str) -> ServerStatus {
        let trimmed = profile_id.trim();
        let removed = lock_or_recover(&self.pool).remove(trimmed);
        let status = ServerStatus::default();
        if let Some(worker) = removed {
            let mut guard = lock_or_recover(&worker);
            guard.generation += 1;
            guard.abort_streams();
            Self::set_pool_worker_status(trimmed, &mut guard, &self.events, status.clone());
            let _ = guard.terminate_previous(self.rt.handle());
        }
        status
    }

    pub fn pool_stop_all(&self) -> Vec<watch::Receiver<bool>> {
        let drained: Vec<(String, Arc<Mutex<ServerState>>)> =
            lock_or_recover(&self.pool).drain().collect();
        let mut waiters = Vec::new();
        for (pid, worker) in drained {
            let mut guard = lock_or_recover(&worker);
            guard.generation += 1;
            guard.abort_streams();
            Self::set_pool_worker_status(&pid, &mut guard, &self.events, ServerStatus::default());
            if let Some(rx) = guard.terminate_previous(self.rt.handle()) {
                waiters.push(rx);
            }
        }
        waiters
    }

    pub fn pool_rpc_async(
        &self,
        request_id: String,
        profile_id: String,
        service: String,
        method: String,
        body_json: String,
    ) -> CoreResult<()> {
        let slot = self.reserve_rpc(&body_json)?;
        let client = match self.resolve_server_for_profile(&profile_id) {
            Some(target) => lock_or_recover(&target)
                .running
                .as_ref()
                .map(|r| r.client.clone())
                .ok_or(CoreError::NotRunning),
            None => Err(CoreError::NotRunning),
        };
        let events = Arc::clone(&self.events);
        let complete = move |result: CoreResult<Value>| {
            let (data, error) = match result {
                Ok(value) => (Some(value), None),
                Err(error) => (None, Some(error.to_string())),
            };
            lock_or_recover(&events).push_rpc_result(
                CoreEvent::RpcResult {
                    request_id,
                    ok: data.is_some(),
                    data,
                    error,
                },
                slot,
            );
        };

        let client = match client {
            Ok(client) => client,
            Err(error) => {
                complete(Err(error));
                return Ok(());
            }
        };
        self.rt.spawn(async move {
            let result = async {
                let body = if body_json.trim().is_empty() {
                    json!({})
                } else {
                    serde_json::from_str(&body_json).map_err(|error| {
                        CoreError::InvalidInput(format!("invalid json body: {error}"))
                    })?
                };
                drop(body_json);
                client.call_unary(&service, &method, &body).await
            }
            .await;
            complete(result);
        });
        Ok(())
    }

    pub fn pool_start_stream(
        &self,
        stream_id: String,
        profile_id: String,
        service: String,
        method: String,
        body_json: String,
    ) -> CoreResult<()> {
        crate::connect::check_rpc_body_size(body_json.len(), "stream")?;
        let target = self
            .resolve_server_for_profile(&profile_id)
            .ok_or(CoreError::NotRunning)?;
        let mut current = lock_or_recover(&target);
        let client = current
            .running
            .as_ref()
            .map(|running| running.client.clone())
            .ok_or(CoreError::NotRunning)?;
        let body: Value = if body_json.trim().is_empty() {
            json!({})
        } else {
            serde_json::from_str(&body_json)?
        };

        current.stop_stream(&stream_id, &self.events);
        current.next_subscription += 1;
        let generation = current.next_subscription;

        let events = Arc::clone(&self.events);
        let server = Arc::clone(&target);
        let id_clone = stream_id.clone();

        let handle = self.rt.spawn(async move {
            let events_for_msg = Arc::clone(&events);
            let server_for_msg = Arc::clone(&server);
            let id_for_msg = id_clone.clone();
            let res = client
                .call_server_stream_with_backpressure(
                    &service,
                    &method,
                    &body,
                    move |payload, stream_bytes| {
                        let events = Arc::clone(&events_for_msg);
                        let server = Arc::clone(&server_for_msg);
                        let stream_id = id_for_msg.clone();
                        async move {
                            Self::push_stream_event_into(
                                &server,
                                generation,
                                &events,
                                &stream_id,
                                payload,
                                stream_bytes,
                            )
                            .await
                        }
                    },
                )
                .await;

            lock_or_recover(&server).finish_stream(
                id_clone,
                generation,
                res.err().map(|e| e.to_string()),
                &events,
            );
        });

        current.subscriptions.insert(
            stream_id,
            Subscription {
                generation,
                task: handle.abort_handle(),
            },
        );
        Ok(())
    }

    pub fn poll_events(&self) -> Vec<CoreEvent> {
        lock_or_recover(&self.events).drain_batch()
    }

    /// Non-blocking snapshot used by the native UI-freeze watchdog.
    /// Uses `try_lock` everywhere so a mutex deadlock is reported instead of hanging the watchdog.
    pub fn diagnostic_snapshot(&self) -> String {
        let mut out = String::new();
        match self.server.try_lock() {
            Ok(s) => {
                out.push_str(&format!(
                    "server: state={} port={} pid={:?} gen={} streams={} starting={} running={}\n",
                    s.status.state,
                    s.status.port,
                    s.status.pid,
                    s.generation,
                    s.subscriptions.len(),
                    s.starting.is_some(),
                    s.running.is_some(),
                ));
            }
            Err(_) => out.push_str("server: MUTEX_LOCKED\n"),
        }
        match self.pool.try_lock() {
            Ok(pool) => {
                out.push_str(&format!("pool_workers: {}\n", pool.len()));
            }
            Err(_) => out.push_str("pool_workers: MUTEX_LOCKED\n"),
        }
        match self.events.try_lock() {
            Ok(q) => {
                out.push_str(&format!(
                    "events: total={} logs={} stream_msgs={} stream_bytes={} rpc_permits_free={}/{}\n",
                    q.events.len(),
                    q.log_count,
                    q.streams.count,
                    q.streams.bytes,
                    self.rpc_slots.available_permits(),
                    MAX_PENDING_RPCS,
                ));
            }
            Err(_) => out.push_str("events: MUTEX_LOCKED\n"),
        }
        match self.logs.try_lock() {
            Ok(buf) => {
                let tail: Vec<&String> = buf.iter().rev().take(15).collect();
                if !tail.is_empty() {
                    out.push_str("last_ls_logs:\n");
                    for line in tail.into_iter().rev() {
                        out.push_str("  ");
                        out.push_str(line);
                        out.push('\n');
                    }
                }
            }
            Err(_) => out.push_str("logs: MUTEX_LOCKED\n"),
        }
        out
    }

    pub fn shutdown(&self) {
        crate::diag_log::log_line("INFO", "CORE", "shutdown requested");
        crate::diag_log::stop_watchdog();
        apply_prevent_sleep(false);
        let pool_waiters = self.pool_stop_all();
        let _ = self.stop_server();
        for mut rx in pool_waiters {
            self.rt.block_on(async {
                let _ = tokio::time::timeout(
                    Duration::from_secs(4),
                    rx.wait_for(|done| *done),
                )
                .await;
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn service_recovers_poisoned_server_mutex() {
        let service = AgyService::new().unwrap();
        let server = Arc::clone(&service.server);
        assert!(std::thread::spawn(move || {
            let mut server = lock_or_recover(&server);
            server.status.state = "starting".to_string();
            panic!("poison server state");
        })
        .join()
        .is_err());
        assert!(service.server.is_poisoned());
        assert_eq!(service.get_status().state, "starting");
        assert_eq!(service.stop_server_async(), ServerStatus::default());
        assert_eq!(service.get_status(), ServerStatus::default());
    }

    fn stream_message(stream_id: &str, payload: Value) -> CoreEvent {
        CoreEvent::StreamMessage {
            stream_id: stream_id.to_string(),
            payload,
        }
    }

    fn register_test_stream(server: &Mutex<ServerState>, stream_id: &str, generation: u64) {
        let task = tokio::spawn(std::future::pending::<()>()).abort_handle();
        lock_or_recover(server)
            .subscriptions
            .insert(stream_id.to_string(), Subscription { generation, task });
    }

    #[test]
    fn oversized_log_lines_are_bounded_in_both_buffers() {
        let line = "日".repeat(100_000);
        let mut queue = EventQueue::default();
        let logs = Mutex::new(VecDeque::new());
        append_log(&logs, &line);
        queue.push(CoreEvent::LogLine { line });
        let CoreEvent::LogLine { line } = queue.drain_batch().pop().unwrap() else {
            panic!("expected a log");
        };
        assert!(line.capacity() <= 16 * 1024);
        assert!(line.starts_with('日'));
        assert_eq!(lock_or_recover(&logs)[0], line);
    }

    #[test]
    fn log_pressure_preserves_stream_update_url_and_close_in_order() {
        let mut queue = EventQueue::default();
        assert!(queue
            .push(stream_message("agent_state", json!({"updates": [1]})))
            .is_none());
        assert!(queue
            .push(CoreEvent::OpenExternalUrl {
                url: "https://example.test/authorize".to_string(),
            })
            .is_none());
        assert!(queue
            .push(CoreEvent::StreamClosed {
                stream_id: "agent_state".to_string(),
                error: None,
            })
            .is_none());
        for index in 0..MAX_EVENT_QUEUE * 2 {
            assert!(queue
                .push(CoreEvent::LogLine {
                    line: index.to_string(),
                })
                .is_none());
        }

        let first = queue.drain_batch();
        assert_eq!(first.len(), 256);
        let preserved: Vec<_> = first
            .iter()
            .filter_map(|event| match event {
                CoreEvent::StreamMessage { stream_id, payload }
                    if stream_id == "agent_state" && *payload == json!({"updates": [1]}) =>
                {
                    Some("update")
                }
                CoreEvent::OpenExternalUrl { url } if url == "https://example.test/authorize" => {
                    Some("url")
                }
                CoreEvent::StreamClosed { stream_id, .. } if stream_id == "agent_state" => {
                    Some("close")
                }
                _ => None,
            })
            .collect();
        assert_eq!(preserved, ["update", "url", "close"]);
        assert_eq!(queue.events.len() + first.len(), MAX_EVENT_QUEUE + 3);
    }

    #[test]
    fn noisy_stream_has_a_bounded_backlog_and_preserves_other_streams() {
        let mut queue = EventQueue::default();
        assert!(queue
            .push(stream_message("agent_state", json!({"updates": [1]})))
            .is_none());
        for index in 0..MAX_EVENT_QUEUE * 2 {
            let result = queue.push(stream_message(
                "summaries_cloud",
                json!({"updates": [index]}),
            ));
            assert_eq!(result.is_none(), index < MAX_STREAM_EVENTS_PER_ID);
        }

        assert!(queue.events.len() <= MAX_EVENT_QUEUE / 2 + 1);
        assert!(matches!(
            queue.events.front().map(|item| &item.event),
            Some(CoreEvent::StreamMessage { stream_id, .. }) if stream_id == "agent_state"
        ));
    }

    #[test]
    fn stream_byte_budget_leaves_room_for_other_streams_and_resets_after_drain() {
        let mut queue = EventQueue::default();
        let message = |id| stream_message(id, json!({}));
        assert!(queue
            .push_sized(message("agent_state"), MAX_STREAM_BYTES_PER_ID)
            .is_none());
        assert!(queue.push_sized(message("agent_state"), 1).is_some());
        assert!(queue
            .push_sized(message("summaries_cloud"), MAX_STREAM_BYTES_PER_ID)
            .is_none());
        assert!(queue.push_sized(message("third_stream"), 1).is_some());

        assert_eq!(queue.drain_batch().len(), 1);
        assert!(queue.push_sized(message("summaries_cloud"), 1).is_some());
        assert_eq!(queue.drain_batch().len(), 1);
        assert!(queue.push_sized(message("agent_state"), 1).is_none());
        assert!(queue.push_sized(message("third_stream"), 1).is_none());
    }

    #[test]
    fn poll_events_splits_stream_bytes_at_four_mib_in_fifo_order() {
        let service = AgyService::new().unwrap();
        let half_batch = 2 * 1024 * 1024;
        {
            let mut queue = lock_or_recover(&service.events);
            for index in 0..3 {
                assert!(queue
                    .push_sized(stream_message("agent_state", json!(index)), half_batch)
                    .is_none());
            }
            assert!(queue
                .push(CoreEvent::StreamClosed {
                    stream_id: "agent_state".to_string(),
                    error: None,
                })
                .is_none());
        }

        assert!(matches!(
            service.poll_events().as_slice(),
            [CoreEvent::StreamMessage { payload: first, .. }, CoreEvent::StreamMessage { payload: second, .. }]
                if *first == json!(0) && *second == json!(1)
        ));
        assert!(matches!(
            service.poll_events().as_slice(),
            [CoreEvent::StreamMessage { payload, .. }, CoreEvent::StreamClosed { .. }]
                if *payload == json!(2)
        ));
        assert!(service.poll_events().is_empty());
    }

    #[test]
    fn drain_batch_delivers_an_oversized_stream_event_on_its_own() {
        let mut queue = EventQueue::default();
        assert!(queue
            .push_sized(
                stream_message("agent_state", json!("oversized")),
                4 * 1024 * 1024 + 1,
            )
            .is_none());
        assert!(queue
            .push(CoreEvent::StreamClosed {
                stream_id: "agent_state".to_string(),
                error: None,
            })
            .is_none());

        assert!(matches!(
            queue.drain_batch().as_slice(),
            [CoreEvent::StreamMessage { payload, .. }] if *payload == json!("oversized")
        ));
        assert!(matches!(
            queue.drain_batch().as_slice(),
            [CoreEvent::StreamClosed { .. }]
        ));
        assert!(queue.drain_batch().is_empty());
    }

    #[tokio::test]
    async fn full_stream_waits_for_drain_and_delivers_pending_update_in_order() {
        let server = Mutex::new(ServerState::default());
        let events = Mutex::new(EventQueue::default());
        register_test_stream(&server, "agent_state", 1);
        for index in 0..MAX_STREAM_EVENTS_PER_ID {
            assert!(lock_or_recover(&events)
                .push(stream_message("agent_state", json!(index)))
                .is_none());
        }

        let pending = AgyService::push_stream_event_into(
            &server,
            1,
            &events,
            "agent_state",
            json!(MAX_STREAM_EVENTS_PER_ID),
            3,
        );
        tokio::pin!(pending);
        assert!(futures_util::poll!(&mut pending).is_pending());

        let mut delivered = lock_or_recover(&events).drain_batch();
        tokio::time::timeout(Duration::from_secs(1), pending)
            .await
            .unwrap()
            .unwrap();
        while !lock_or_recover(&events).events.is_empty() {
            delivered.extend(lock_or_recover(&events).drain_batch());
        }
        assert_eq!(delivered.len(), MAX_STREAM_EVENTS_PER_ID + 1);
        for (index, event) in delivered.into_iter().enumerate() {
            assert!(matches!(
                event,
                CoreEvent::StreamMessage { stream_id, payload }
                    if stream_id == "agent_state" && payload == json!(index)
            ));
        }
    }

    #[tokio::test]
    async fn blocked_stream_does_not_enqueue_after_server_generation_changes() {
        let server = Mutex::new(ServerState::default());
        let events = Mutex::new(EventQueue::default());
        register_test_stream(&server, "agent_state", 1);
        assert!(lock_or_recover(&events)
            .push_sized(
                stream_message("agent_state", json!(1)),
                MAX_STREAM_BYTES_PER_ID,
            )
            .is_none());

        let pending =
            AgyService::push_stream_event_into(&server, 1, &events, "agent_state", json!(2), 1);
        tokio::pin!(pending);
        assert!(futures_util::poll!(&mut pending).is_pending());

        lock_or_recover(&server).advance_generation(&events);
        let resumed = tokio::time::timeout(Duration::from_secs(1), pending)
            .await
            .unwrap();
        assert!(matches!(resumed, Err(CoreError::StartSuperseded)));
        assert!(lock_or_recover(&events).drain_batch().is_empty());
    }

    #[tokio::test]
    async fn replacing_stream_discards_queued_message_and_close() {
        let server = Mutex::new(ServerState::default());
        let events = Mutex::new(EventQueue::default());
        register_test_stream(&server, "agent_state", 1);
        register_test_stream(&server, "summaries_cloud", 2);
        AgyService::push_stream_event_into(&server, 1, &events, "agent_state", json!(1), 1)
            .await
            .unwrap();
        AgyService::push_stream_event_into(&server, 2, &events, "summaries_cloud", json!(2), 1)
            .await
            .unwrap();

        {
            let mut active = lock_or_recover(&server);
            active.finish_stream(
                "agent_state".to_string(),
                1,
                Some("old close".to_string()),
                &events,
            );
            active.stop_stream("agent_state", &events);
        }
        register_test_stream(&server, "agent_state", 3);
        {
            let mut active = lock_or_recover(&server);
            active.finish_stream(
                "agent_state".to_string(),
                1,
                Some("late close".to_string()),
                &events,
            );
            assert!(active.is_current_stream("agent_state", 3));
        }
        assert!(AgyService::push_stream_event_into(
            &server,
            1,
            &events,
            "agent_state",
            json!(9),
            1
        )
        .await
        .is_err());
        AgyService::push_stream_event_into(&server, 3, &events, "agent_state", json!(3), 1)
            .await
            .unwrap();
        assert!(matches!(lock_or_recover(&events).drain_batch().as_slice(), [
            CoreEvent::StreamMessage { stream_id: other_id, payload: other },
            CoreEvent::StreamMessage { stream_id: new_id, payload: new },
        ] if other_id == "summaries_cloud" && *other == json!(2) && new_id == "agent_state" && *new == json!(3)));
    }

    #[cfg(unix)]
    fn stalled_backend(dir: &tempfile::TempDir, name: &str) -> (PathBuf, StartServerOptions) {
        // Never open the executable for writing: concurrent forks could
        // inherit that descriptor briefly and cause ETXTBSY on exec.
        let path = dir.path().join(name);
        let fixture =
            PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/stalled-server.sh");
        std::os::unix::fs::symlink(fixture, &path).unwrap();
        let options = StartServerOptions {
            binary_path: Some(path.to_string_lossy().into_owned()),
            ..StartServerOptions::default()
        };
        (path, options)
    }

    #[cfg(unix)]
    fn until<T>(mut observe: impl FnMut() -> Option<T>) -> T {
        let deadline = std::time::Instant::now() + Duration::from_secs(2);
        loop {
            if let Some(value) = observe() {
                return value;
            }
            assert!(std::time::Instant::now() < deadline, "condition not met");
            std::thread::sleep(Duration::from_millis(10));
        }
    }

    #[cfg(unix)]
    fn child_pid(service: &AgyService, path: &std::path::Path) -> u32 {
        until(|| {
            let status = service.get_status();
            assert_ne!(status.state, "error", "{status:?}");
            std::fs::read_to_string(path.with_extension("pid"))
                .ok()?
                .trim()
                .parse()
                .ok()
        })
    }

    #[cfg(unix)]
    fn assert_child_gone(pid: u32) {
        until(|| {
            let running = std::process::Command::new("kill")
                .args(["-0", &pid.to_string()])
                .stderr(std::process::Stdio::null())
                .status()
                .unwrap()
                .success();
            (!running).then_some(())
        });
    }

    #[cfg(any(unix, windows))]
    #[test]
    fn lifecycle_async_stop_returns_before_reaping_the_backend() {
        let service = AgyService::new().unwrap();
        #[cfg(unix)]
        let dir = tempfile::tempdir().unwrap();
        #[cfg(unix)]
        let (path, _) = stalled_backend(&dir, "async-stop");

        #[cfg(unix)]
        let mut command = {
            let mut command = tokio::process::Command::new("sh");
            command
                .args(["-c", "trap '' TERM; exec \"$1\"", "sh"])
                .arg(&path);
            command
        };
        #[cfg(windows)]
        let mut command = {
            let mut command = tokio::process::Command::new("powershell.exe");
            command.args([
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                "Write-Output ready; Start-Sleep -Seconds 60",
            ]);
            command
        };

        command.stdout(std::process::Stdio::piped());
        let mut running = service.rt.block_on(async { RunningServer::spawn_test(command) });
        #[cfg(unix)]
        let pid = child_pid(&service, &path);
        #[cfg(unix)]
        assert_eq!(running.pid, Some(pid));
        #[cfg(windows)]
        let process = {
            use std::os::windows::io::BorrowedHandle;
            use tokio::io::AsyncBufReadExt;

            let stdout = running.child.stdout.take().unwrap();
            let ready = service.rt.block_on(async {
                let mut lines = tokio::io::BufReader::new(stdout).lines();
                tokio::time::timeout(Duration::from_secs(10), lines.next_line())
                    .await
                    .unwrap()
                    .unwrap()
            });
            assert_eq!(ready.as_deref(), Some("ready"));
            let handle = running.child.raw_handle().unwrap();
            unsafe { BorrowedHandle::borrow_raw(handle) }
                .try_clone_to_owned()
                .unwrap()
        };
        assert!(running.child.try_wait().unwrap().is_none());
        {
            let mut server = lock_or_recover(&service.server);
            server.status.state = "running".to_string();
            server.running = Some(running);
        }

        let start = std::time::Instant::now();
        let status = service.stop_server_async();
        let elapsed = start.elapsed();
        assert!(
            elapsed < Duration::from_millis(50),
            "async stop took {elapsed:?}"
        );
        assert_eq!(status, ServerStatus::default());
        assert_eq!(service.get_status(), status);

        #[cfg(unix)]
        assert_child_gone(pid);
        #[cfg(windows)]
        {
            use std::os::windows::io::AsRawHandle;

            #[link(name = "kernel32")]
            extern "system" {
                fn WaitForSingleObject(handle: std::os::windows::io::RawHandle, timeout: u32) -> u32;
            }

            const WAIT_OBJECT_0: u32 = 0;
            let result = unsafe { WaitForSingleObject(process.as_raw_handle(), 10_000) };
            assert_eq!(result, WAIT_OBJECT_0, "backend process did not exit");
        }
    }

    #[cfg(unix)]
    #[test]
    fn lifecycle_stop_during_startup_reaps_the_backend() {
        let dir = tempfile::tempdir().unwrap();
        let service = AgyService::new().unwrap();
        let (path, options) = stalled_backend(&dir, "stopped");
        service.start_server_async(options);
        let pid = child_pid(&service, &path);
        assert_eq!(service.get_status().state, "starting");

        assert_eq!(service.stop_server().unwrap().state, "stopped");
        assert_child_gone(pid);
    }

    #[cfg(unix)]
    #[test]
    fn lifecycle_stop_discards_queued_and_late_auth_events() {
        let dir = tempfile::tempdir().unwrap();
        let service = AgyService::new().unwrap();
        let (path, options) = stalled_backend(&dir, "stopped");
        service.start_server_async(options);
        until(|| {
            let status = service.get_status();
            assert_ne!(status.state, "error", "{status:?}");
            service
                .get_logs()
                .iter()
                .any(|line| line.ends_with("/stopped/queued"))
                .then_some(())
        });
        service
            .rpc_async(
                "request".to_string(),
                String::new(),
                String::new(),
                String::new(),
            )
            .unwrap();

        service.stop_server().unwrap();
        std::fs::write(path.with_extension("emit"), "").unwrap();
        std::thread::sleep(Duration::from_millis(100));
        let events = service.poll_events();
        let stale_events: Vec<_> = events
            .iter()
            .filter(|event| {
                matches!(event,
                    CoreEvent::ServerStatus { status } if status.state != "stopped"
                ) || matches!(
                    event,
                    CoreEvent::OpenExternalUrl { .. } | CoreEvent::LogLine { .. }
                )
            })
            .collect();
        assert!(
            stale_events.is_empty(),
            "old events escaped: {stale_events:?}"
        );
        assert!(matches!(
            events.as_slice(),
            [CoreEvent::RpcResult { request_id, ok: false, .. }, CoreEvent::ServerStatus { status }]
                if request_id == "request" && status.state == "stopped"
        ));
        assert!(!service
            .get_logs()
            .iter()
            .any(|line| line.ends_with("/stopped/late")));
    }

    #[cfg(unix)]
    #[test]
    fn lifecycle_rapid_restart_reaps_superseded_backend() {
        let dir = tempfile::tempdir().unwrap();
        let service = AgyService::new().unwrap();
        let (old_path, old_options) = stalled_backend(&dir, "old");
        let (new_path, new_options) = stalled_backend(&dir, "new");
        service.start_server_async(old_options);
        let old_pid = child_pid(&service, &old_path);
        service.start_server_async(new_options);
        let new_pid = child_pid(&service, &new_path);

        assert_ne!(old_pid, new_pid);
        assert_child_gone(old_pid);
        let urls: Vec<_> = service
            .poll_events()
            .into_iter()
            .filter_map(|event| match event {
                CoreEvent::OpenExternalUrl { url } => Some(url),
                _ => None,
            })
            .collect();
        assert!(!urls.iter().any(|url| url.contains("/old/")), "{urls:?}");
        assert_eq!(
            service.get_status().binary_path.as_deref(),
            new_path.to_str()
        );
        service.stop_server().unwrap();
        assert_child_gone(new_pid);
    }

    #[test]
    fn log_burst_preserves_rpc_result_and_status() {
        let service = AgyService::new().unwrap();
        AgyService::push_event_into(
            &service.events,
            CoreEvent::RpcResult {
                request_id: "req_1".to_string(),
                ok: true,
                data: Some(json!({"saved": true})),
                error: None,
            },
        );
        AgyService::push_event_into(
            &service.events,
            CoreEvent::ServerStatus {
                status: ServerStatus::default(),
            },
        );
        for index in 0..MAX_EVENT_QUEUE + 10 {
            AgyService::push_event_into(
                &service.events,
                CoreEvent::LogLine {
                    line: index.to_string(),
                },
            );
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

    #[test]
    fn rpc_slots_remain_reserved_for_undelivered_results() {
        let service = AgyService::new().unwrap();
        let enqueue = |id: usize| {
            service.rpc_async(id.to_string(), String::new(), String::new(), String::new())
        };
        for id in 0..MAX_PENDING_RPCS {
            enqueue(id).unwrap();
        }
        let error = enqueue(MAX_PENDING_RPCS).unwrap_err();
        assert!(error.to_string().contains("too many pending RPCs"));
        assert_eq!(service.poll_events().len(), MAX_PENDING_RPCS);
        enqueue(MAX_PENDING_RPCS).unwrap();
        assert!(matches!(
            service.poll_events().as_slice(),
            [CoreEvent::RpcResult { ok: false, .. }]
        ));
    }

    #[test]
    fn explicit_missing_backend_does_not_fall_back_to_discovered_binary() {
        let directory = tempfile::tempdir().unwrap();
        let available = directory.path().join("available");
        let missing = directory.path().join("missing");
        std::fs::write(&available, "").unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(&available, std::fs::Permissions::from_mode(0o755)).unwrap();
        }
        let service = AgyService::new().unwrap();
        lock_or_recover(&service.settings).language_server_path =
            Some(available.to_string_lossy().into_owned());
        assert_eq!(service.discover_binary().as_deref(), available.to_str());
        let error = service
            .start_server(StartServerOptions {
                binary_path: Some(missing.to_string_lossy().into_owned()),
                ..StartServerOptions::default()
            })
            .unwrap_err();
        assert!(
            matches!(error, CoreError::BinaryNotFound(path) if path == missing.to_string_lossy())
        );
        assert_eq!(service.get_status().state, "error");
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
                process_group: None,
            };
            {
                let mut server = lock_or_recover(&service.server);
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

    #[test]
    fn start_stream_rejects_oversized_body_before_server_check() {
        let service = AgyService::new().unwrap();
        let huge_body = format!(r#"{{"blob":"{}"}}"#, "a".repeat(16 * 1024 * 1024));
        let error = service
            .start_stream(
                "s1".to_string(),
                "svc".to_string(),
                "StreamUpdates".to_string(),
                huge_body,
            )
            .unwrap_err();
        assert!(
            matches!(error, CoreError::InvalidInput(msg) if msg.contains("RPC request body too large"))
        );
    }

    #[cfg(unix)]
    #[test]
    fn monitor_server_aborts_active_streams_on_process_exit() {
        let service = AgyService::new().unwrap();
        service.rt.block_on(async {
            let child = tokio::process::Command::new("sh")
                .args(["-c", "exit 3"])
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
                process_group: None,
            };

            assert!(lock_or_recover(&service.events)
                .push_sized(stream_message("agent_state", json!(0)), MAX_STREAM_BYTES_PER_ID)
                .is_none());

            let parked_events = Arc::clone(&service.events);
            let parked_server = Arc::clone(&service.server);
            let parked = {
                let mut server = lock_or_recover(&service.server);
                server.generation = 1;
                server.running = Some(running);
                let parked = tokio::spawn(async move {
                    AgyService::push_stream_event_into(
                        &parked_server,
                        1,
                        &parked_events,
                        "agent_state",
                        json!(999),
                        1,
                    )
                    .await
                });
                server.subscriptions.insert(
                    "agent_state".to_string(),
                    Subscription {
                        generation: 1,
                        task: parked.abort_handle(),
                    },
                );
                parked
            };
            tokio::task::yield_now().await;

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

            assert!(lock_or_recover(&service.server).subscriptions.is_empty());
            assert!(parked.await.unwrap_err().is_cancelled());

            let first_batch = service.poll_events();
            assert!(matches!(
                first_batch.as_slice(),
                [CoreEvent::StreamMessage { stream_id, payload }]
                    if stream_id == "agent_state" && *payload == json!(0)
            ));
            let second_batch = service.poll_events();
            assert!(matches!(
                second_batch.as_slice(),
                [CoreEvent::ServerStatus { status }] if status.state == "error"
            ));
            assert!(service.poll_events().is_empty());
        });
    }

    #[test]
    fn pool_rpc_async_reports_not_running_for_offline_worker() {
        let service = AgyService::new().unwrap();
        service
            .pool_rpc_async(
                "req-pool-1".to_string(),
                "profile_offline".to_string(),
                "exa.language_server_pb.LanguageServerService".to_string(),
                "GetAuthStatus".to_string(),
                "{}".to_string(),
            )
            .unwrap();

        let events = service.poll_events();
        assert!(matches!(
            events.as_slice(),
            [CoreEvent::RpcResult { request_id, ok: false, error: Some(err), .. }]
                if request_id == "req-pool-1" && err.contains("not running")
        ));
    }

    #[test]
    fn pool_start_worker_missing_binary_emits_error_status_and_updates_statuses() {
        let service = AgyService::new().unwrap();
        let status = service
            .pool_start_worker_async(StartServerOptions {
                binary_path: Some("Z:\\nonexistent_repultion_ls.exe".to_string()),
                app_data_dir: Some("antigravity".to_string()),
                profile_id: Some("profile_alpha".to_string()),
                isolated: true,
            })
            .unwrap();
        assert_eq!(status.state, "error");
        let statuses = service.pool_statuses();
        assert_eq!(
            statuses.get("profile_alpha").map(|s| s.state.as_str()),
            Some("error")
        );
        let events = service.poll_events();
        assert!(events.iter().any(|ev| matches!(
            ev,
            CoreEvent::PoolWorkerStatus { profile_id, status }
                if profile_id == "profile_alpha" && status.state == "error"
        )));

        let stopped = service.pool_stop_worker("profile_alpha");
        assert_eq!(stopped.state, "stopped");
        assert!(!service.pool_statuses().contains_key("profile_alpha"));
    }

    #[test]
    fn pool_start_worker_requires_non_empty_profile_id() {
        let service = AgyService::new().unwrap();
        let err = service
            .pool_start_worker_async(StartServerOptions {
                profile_id: Some("   ".to_string()),
                ..StartServerOptions::default()
            })
            .unwrap_err();
        assert!(err.to_string().contains("profileId"));
    }
}
