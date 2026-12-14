use agy_core::config::LS_SERVICE;
use agy_core::service::{AgyService, StartServerOptions};

#[test]
#[ignore = "Requires locally installed Antigravity language_server binary"]
fn live_language_server_connect_rpc_smoke() {
    let svc = AgyService::new().expect("AgyService::new");
    let bin = svc.discover_binary().expect("language_server.exe discovered");
    println!("Discovered binary: {bin}");

    let status = svc
        .start_server(StartServerOptions::default())
        .expect("start_server");
    assert_eq!(status.state, "running");
    assert!(status.port > 0);
    println!("Started language_server on port {} (pid {:?})", status.port, status.pid);

    let auth = svc
        .rpc_unary(LS_SERVICE, "GetAuthStatus", "{}")
        .expect("GetAuthStatus");
    println!("GetAuthStatus: hasValidAuth={:?}", auth.pointer("/authResult/hasValidAuth"));

    let models = svc
        .rpc_unary(LS_SERVICE, "GetCascadeModelConfigData", "{}")
        .expect("GetCascadeModelConfigData");
    let model_count = models
        .get("clientModelConfigs")
        .and_then(|v| v.as_array())
        .map(|a| a.len())
        .unwrap_or(0);
    println!("GetCascadeModelConfigData: {model_count} models");

    let trajs = svc
        .rpc_unary(
            LS_SERVICE,
            "GetAllCascadeTrajectories",
            r#"{"excludeSubtrajectories":true}"#,
        )
        .expect("GetAllCascadeTrajectories");
    let traj_count = trajs
        .get("trajectorySummaries")
        .and_then(|v| v.as_object())
        .map(|m| m.len())
        .unwrap_or(0);
    println!("GetAllCascadeTrajectories: {traj_count} conversations");

    let mcp = svc
        .rpc_unary(LS_SERVICE, "GetMcpServerStates", "{}")
        .expect("GetMcpServerStates");
    let mcp_count = mcp
        .get("states")
        .and_then(|v| v.as_array())
        .map(|a| a.len())
        .unwrap_or(0);
    println!("GetMcpServerStates: {mcp_count} MCP servers");

    let stopped = svc.stop_server().expect("stop_server");
    assert_eq!(stopped.state, "stopped");
}
