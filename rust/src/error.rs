use thiserror::Error;

#[derive(Debug, Error)]
pub enum CoreError {
    #[error("language server is not running")]
    NotRunning,

    #[error("language server binary not found: {0}")]
    BinaryNotFound(String),

    #[error("language server startup timed out after {0}s")]
    StartupTimeout(u64),

    #[error("language server did not become ready after {0}s")]
    ReadinessTimeout(u64),

    #[error("language server startup was superseded")]
    StartSuperseded,

    #[error("language server exited unexpectedly: {0}")]
    ProcessExited(String),

    #[error("transport error: {0}")]
    Transport(String),

    #[error("rpc error ({code}): {message}")]
    Rpc { code: String, message: String },

    #[error("invalid input: {0}")]
    InvalidInput(String),

    #[error("io error: {0}")]
    Io(#[from] std::io::Error),

    #[error("json error: {0}")]
    Json(#[from] serde_json::Error),
}

pub type CoreResult<T> = Result<T, CoreError>;
