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

    std::thread::sleep(std::time::Duration::from_secs(3));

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
    println!("GetAllCascadeTrajectories (after 3s): {traj_count} conversations");

    if let Ok(convs) = svc.rpc_unary(
        "jetski.product.v1.ConversationService",
        "ListConversations",
        r#"{"pageSize":20}"#,
    ) {
        println!(
            "ConversationService/ListConversations keys: {:?}",
            convs.as_object().map(|m| m.keys().collect::<Vec<_>>())
        );
        let n = convs
            .get("conversations")
            .and_then(|v| v.as_array())
            .map(|a| a.len())
            .unwrap_or(0);
        println!("ConversationService/ListConversations count: {n}");
    }

    if let Ok(projs) = svc.rpc_unary(LS_SERVICE, "ListProjects", "{}") {
        println!("ListProjects: {projs}");
    }

    if let Ok(ws) = svc.rpc_unary(LS_SERVICE, "GetWorkspaceInfos", "{}") {
        println!("GetWorkspaceInfos: {ws}");
    }

    let mcp = svc
        .rpc_unary(LS_SERVICE, "GetMcpServerStates", "{}")
        .expect("GetMcpServerStates");
    let mcp_count = mcp
        .get("states")
        .and_then(|v| v.as_array())
        .map(|a| a.len())
        .unwrap_or(0);
    println!("GetMcpServerStates (after 3s): {mcp_count} MCP servers");

    let stopped = svc.stop_server().expect("stop_server");
    assert_eq!(stopped.state, "stopped");
}
