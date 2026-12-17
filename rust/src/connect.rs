use std::future::{ready, Future};
use std::time::Duration;

use bytes::{BufMut, Bytes, BytesMut};
use futures_util::{Stream, StreamExt};
use reqwest::header::{HeaderMap, HeaderValue, CONTENT_TYPE};
use serde_json::Value;

use crate::error::{CoreError, CoreResult};

pub const CSRF_HEADER: &str = "x-codeium-csrf-token";
pub const CONNECT_PROTOCOL_HEADER: &str = "connect-protocol-version";
pub const CONNECT_FLAG_COMPRESSED: u8 = 0x01;
pub const CONNECT_FLAG_END_STREAM: u8 = 0x02;
pub(crate) const MAX_CONNECT_FRAME_BYTES: usize = 64 * 1024 * 1024;
const MAX_RPC_BODY_BYTES: usize = 16 * 1024 * 1024;

pub(crate) fn check_rpc_body_size(len: usize, operation: &str) -> CoreResult<()> {
    if len > MAX_RPC_BODY_BYTES {
        return Err(CoreError::InvalidInput(format!(
            "{operation}: RPC request body too large"
        )));
    }
    Ok(())
}

/// Encodes a single Connect streaming envelope: `[flags:1][length:4 BE][payload]`.
pub fn encode_connect_frame(flags: u8, payload: &[u8]) -> Bytes {
    let mut buf = BytesMut::with_capacity(5 + payload.len());
    buf.put_u8(flags);
    buf.put_u32(payload.len() as u32);
    buf.extend_from_slice(payload);
    buf.freeze()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConnectFrame {
    pub flags: u8,
    pub payload: Bytes,
}

impl ConnectFrame {
    pub fn is_end_stream(&self) -> bool {
        (self.flags & CONNECT_FLAG_END_STREAM) != 0
    }

    pub fn is_compressed(&self) -> bool {
        (self.flags & CONNECT_FLAG_COMPRESSED) != 0
    }
}

/// Incremental decoder for Connect streaming envelopes across arbitrary TCP/HTTP2 chunks.
#[derive(Debug, Default)]
pub struct ConnectFrameDecoder {
    buf: BytesMut,
}

impl ConnectFrameDecoder {
    pub fn new() -> Self {
        Self {
            buf: BytesMut::new(),
        }
    }

    pub fn push(&mut self, chunk: &[u8]) {
        self.buf.extend_from_slice(chunk);
    }

    pub fn next_frame(&mut self) -> CoreResult<Option<ConnectFrame>> {
        if self.buf.len() < 5 {
            return Ok(None);
        }
        let flags = self.buf[0];
        let len = u32::from_be_bytes([self.buf[1], self.buf[2], self.buf[3], self.buf[4]]) as usize;
        // Guard against corrupt huge frame lengths (64 MiB max per frame).
        if len > MAX_CONNECT_FRAME_BYTES {
            return Err(CoreError::Transport(format!(
                "connect frame too large: {len} bytes"
            )));
        }
        if self.buf.len() < 5 + len {
            return Ok(None);
        }
        let _header = self.buf.split_to(5);
        let payload = self.buf.split_to(len).freeze();
        Ok(Some(ConnectFrame { flags, payload }))
    }

    fn is_empty(&self) -> bool {
        self.buf.is_empty()
    }
}

/// Localhost HTTPS ConnectRPC v1 client bound to an active `language_server` port and CSRF token.
#[derive(Clone)]
pub struct ConnectClient {
    http: reqwest::Client,
    stream_http: reqwest::Client,
    base_url: String,
    csrf_token: String,
}

impl ConnectClient {
    pub fn new(port: u16, csrf_token: String) -> CoreResult<Self> {
        let base_url = format!("https://127.0.0.1:{port}");
        // Mirrors official `setupLocalCertTrust` / `mendelFlagSync`: strictly loopback 127.0.0.1
        // with the server's bundled self-signed cert, authenticated via x-codeium-csrf-token.
        let http = reqwest::Client::builder()
            .danger_accept_invalid_certs(true)
            .connect_timeout(Duration::from_secs(5))
            .http2_keep_alive_interval(Some(Duration::from_secs(15)))
            .http2_keep_alive_timeout(Duration::from_secs(10))
            .no_proxy()
            .build()
            .map_err(|e| CoreError::Transport(e.to_string()))?;

        let stream_http = reqwest::Client::builder()
            .danger_accept_invalid_certs(true)
            .connect_timeout(Duration::from_secs(5))
            .http2_keep_alive_interval(Some(Duration::from_secs(15)))
            .http2_keep_alive_timeout(Duration::from_secs(10))
            .no_proxy()
            .build()
            .map_err(|e| CoreError::Transport(e.to_string()))?;

        Ok(Self {
            http,
            stream_http,
            base_url,
            csrf_token,
        })
    }

    pub fn base_url(&self) -> &str {
        &self.base_url
    }

    fn build_headers(&self, content_type: &'static str) -> CoreResult<HeaderMap> {
        let mut headers = HeaderMap::new();
        headers.insert(CONTENT_TYPE, HeaderValue::from_static(content_type));
        headers.insert(CONNECT_PROTOCOL_HEADER, HeaderValue::from_static("1"));
        let csrf_val = HeaderValue::from_str(&self.csrf_token)
            .map_err(|e| CoreError::InvalidInput(format!("invalid csrf header: {e}")))?;
        headers.insert(CSRF_HEADER, csrf_val);
        Ok(headers)
    }

    /// Executes a Connect Protocol v1 unary JSON RPC.
    pub async fn call_unary(&self, service: &str, method: &str, body: &Value) -> CoreResult<Value> {
        let url = format!("{}/{service}/{method}", self.base_url);
        let headers = self.build_headers("application/json")?;
        let payload = serde_json::to_vec(body)?;
        check_rpc_body_size(payload.len(), method)?;
        let timeout = if method == "Login" || method.contains("SignIn") {
            Duration::from_secs(600)
        } else {
            Duration::from_secs(60)
        };

        let resp = self
            .http
            .post(&url)
            .timeout(timeout)
            .headers(headers)
            .body(payload)
            .send()
            .await
            .map_err(|e| {
                if e.is_timeout() {
                    CoreError::Transport(format!(
                        "{method}: timed out after {}s",
                        timeout.as_secs()
                    ))
                } else {
                    CoreError::Transport(format!("{method}: {e}"))
                }
            })?;

        let status = resp.status();
        let bytes = read_rpc_body(resp, method).await?;
        let text = String::from_utf8_lossy(&bytes);

        if !status.is_success() {
            if let Ok(err_val) = serde_json::from_str::<Value>(&text) {
                let code = err_val
                    .get("code")
                    .and_then(|v| v.as_str())
                    .unwrap_or("unknown")
                    .to_string();
                let message = err_val
                    .get("message")
                    .and_then(|v| v.as_str())
                    .unwrap_or(&text)
                    .to_string();
                return Err(CoreError::Rpc { code, message });
            }
            return Err(CoreError::Rpc {
                code: status.as_u16().to_string(),
                message: text.into_owned(),
            });
        }

        if text.trim().is_empty() {
            return Ok(serde_json::json!({}));
        }
        serde_json::from_str(&text)
            .map_err(|e| CoreError::Transport(format!("{method} invalid json: {e}")))
    }

    /// Executes a Connect Protocol v1 server-streaming JSON RPC (`application/connect+json`).
    pub async fn call_server_stream<F>(
        &self,
        service: &str,
        method: &str,
        body: &Value,
        mut on_message: F,
    ) -> CoreResult<()>
    where
        F: FnMut(Value),
    {
        self.call_server_stream_with_backpressure(service, method, body, |message, _| {
            on_message(message);
            ready(Ok(()))
        })
        .await
    }

    /// Awaits `on_message` before reading the next decoded JSON message.
    pub(crate) async fn call_server_stream_with_backpressure<F, Fut>(
        &self,
        service: &str,
        method: &str,
        body: &Value,
        on_message: F,
    ) -> CoreResult<()>
    where
        F: FnMut(Value, usize) -> Fut,
        Fut: Future<Output = CoreResult<()>>,
    {
        let url = format!("{}/{service}/{method}", self.base_url);
        let headers = self.build_headers("application/connect+json")?;
        let json_bytes = serde_json::to_vec(body)?;
        let framed = encode_connect_frame(0x00, &json_bytes);

        let resp = self
            .stream_http
            .post(&url)
            .headers(headers)
            .body(framed)
            .send()
            .await
            .map_err(|e| CoreError::Transport(format!("{method} stream: {e}")))?;

        let status = resp.status();
        if !status.is_success() {
            let bytes = read_rpc_body(resp, method).await?;
            return Err(CoreError::Rpc {
                code: status.as_u16().to_string(),
                message: String::from_utf8_lossy(&bytes).into_owned(),
            });
        }

        read_connect_stream(resp.bytes_stream(), method, on_message).await
    }
}

async fn read_rpc_body(mut response: reqwest::Response, method: &str) -> CoreResult<Vec<u8>> {
    let too_large = || CoreError::Transport(format!("{method}: response body too large"));
    if response
        .content_length()
        .is_some_and(|len| len > MAX_RPC_BODY_BYTES as u64)
    {
        return Err(too_large());
    }
    let mut body = Vec::new();
    while let Some(chunk) = response
        .chunk()
        .await
        .map_err(|error| CoreError::Transport(format!("{method} body: {error}")))?
    {
        if chunk.len() > MAX_RPC_BODY_BYTES - body.len() {
            return Err(too_large());
        }
        body.extend_from_slice(&chunk);
    }
    Ok(body)
}

async fn read_connect_stream<E, F, Fut>(
    chunks: impl Stream<Item = Result<Bytes, E>>,
    method: &str,
    mut on_message: F,
) -> CoreResult<()>
where
    E: std::fmt::Display,
    F: FnMut(Value, usize) -> Fut,
    Fut: Future<Output = CoreResult<()>>,
{
    let mut decoder = ConnectFrameDecoder::new();
    futures_util::pin_mut!(chunks);
    while let Some(chunk) = chunks.next().await {
        let chunk =
            chunk.map_err(|e| CoreError::Transport(format!("{method} stream read: {e}")))?;
        decoder.push(&chunk);
        while let Some(frame) = decoder.next_frame()? {
            if frame.is_compressed() {
                return Err(CoreError::Transport(format!(
                    "{method}: unexpected compressed Connect frame"
                )));
            }
            if frame.is_end_stream() {
                if !decoder.is_empty() {
                    return Err(CoreError::Transport(format!(
                        "{method}: unexpected bytes after Connect end frame"
                    )));
                }
                let end: serde_json::Map<String, Value> = serde_json::from_slice(&frame.payload)
                    .map_err(|e| CoreError::Transport(format!("{method} end frame JSON: {e}")))?;
                if let Some(error) = end.get("error").filter(|error| !error.is_null()) {
                    let code = error
                        .get("code")
                        .and_then(Value::as_str)
                        .unwrap_or("unknown");
                    let message = error
                        .get("message")
                        .and_then(Value::as_str)
                        .unwrap_or("stream error");
                    return Err(CoreError::Rpc {
                        code: code.to_owned(),
                        message: message.to_owned(),
                    });
                }
                return Ok(());
            }
            if !frame.payload.is_empty() {
                let size = frame.payload.len();
                let message = serde_json::from_slice(&frame.payload)
                    .map_err(|e| CoreError::Transport(format!("{method} frame json: {e}")))?;
                drop(frame);
                on_message(message, size).await?;
            }
        }
    }
    let reason = if decoder.is_empty() {
        "HTTP stream closed without a Connect end frame"
    } else {
        "HTTP stream closed with an incomplete Connect frame"
    };
    Err(CoreError::Transport(format!("{method}: {reason}")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_and_decodes_fragmented_connect_frames() {
        let f1 = encode_connect_frame(0x00, br#"{"hello":"world"}"#);
        let f2 = encode_connect_frame(CONNECT_FLAG_END_STREAM, br#"{}"#);
        let mut combined = BytesMut::new();
        combined.extend_from_slice(&f1);
        combined.extend_from_slice(&f2);

        let mut dec = ConnectFrameDecoder::new();
        let mut frames = Vec::new();
        for piece in combined.chunks(3) {
            dec.push(piece);
            while let Some(f) = dec.next_frame().unwrap() {
                frames.push(f);
            }
        }
        assert_eq!(frames.len(), 2);
        assert!(!frames[0].is_end_stream());
        assert_eq!(frames[0].payload.as_ref(), br#"{"hello":"world"}"#);
        assert!(frames[1].is_end_stream());
        assert_eq!(frames[1].payload.as_ref(), br#"{}"#);
    }

    #[test]
    fn rejects_oversized_frame_length() {
        let mut dec = ConnectFrameDecoder::new();
        dec.push(&[0x00, 0xFF, 0xFF, 0xFF, 0xFF]);
        assert!(dec.next_frame().is_err());
    }

    async fn read_test_frames(bytes: Vec<Bytes>) -> CoreResult<Vec<Value>> {
        let mut messages = Vec::new();
        read_connect_stream(
            futures_util::stream::iter(bytes.into_iter().map(Ok::<_, std::io::Error>)),
            "Subscribe",
            |message, _| {
                messages.push(message);
                ready(Ok(()))
            },
        )
        .await?;
        Ok(messages)
    }

    #[tokio::test]
    async fn eof_without_end_frame_reports_partial_frame_or_missing_end() {
        let frame = encode_connect_frame(0, br#"{"update":1}"#);
        for len in [2, frame.len() - 1] {
            let error = read_test_frames(vec![frame.slice(..len)])
                .await
                .unwrap_err();
            assert!(error.to_string().contains("incomplete Connect frame"));
        }
        let error = read_test_frames(vec![frame]).await.unwrap_err();
        assert!(error.to_string().contains("without a Connect end frame"));
    }

    #[tokio::test]
    async fn end_frame_reports_protocol_errors_and_preserves_rpc_error() {
        let frame = encode_connect_frame(0, br#"{"update":1}"#);
        let end = encode_connect_frame(CONNECT_FLAG_END_STREAM, b"{}");
        let messages = read_test_frames(vec![frame, end.slice(..3), end.slice(3..)])
            .await
            .unwrap();
        assert_eq!(messages, vec![serde_json::json!({"update": 1})]);

        let malformed = encode_connect_frame(CONNECT_FLAG_END_STREAM, b"{");
        let error = read_test_frames(vec![malformed]).await.unwrap_err();
        assert!(error.to_string().contains("end frame JSON"));

        let failed = encode_connect_frame(
            CONNECT_FLAG_END_STREAM,
            br#"{"error":{"code":"unavailable","message":"retry"}}"#,
        );
        let error = read_test_frames(vec![failed]).await.unwrap_err();
        assert!(
            matches!(error, CoreError::Rpc { code, message } if code == "unavailable" && message == "retry")
        );
    }
}
