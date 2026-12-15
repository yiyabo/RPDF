use reqwest::{redirect::Policy, Client, Url};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{collections::HashMap, sync::Mutex, time::Duration};
use tauri::{ipc::Channel, State};
use tokio::sync::oneshot;

#[derive(Default)]
pub struct Sessions {
    cancel: Mutex<HashMap<String, oneshot::Sender<()>>>,
    keys: Mutex<HashMap<String, String>>,
}
fn endpoint(s: &str) -> Result<Url, String> {
    let u = Url::parse(s).map_err(|_| "BAD_URL")?;
    let local = matches!(u.host_str(), Some("127.0.0.1" | "localhost" | "[::1]"));
    if (u.scheme() != "https" && !(local && u.scheme() == "http"))
        || u.host_str().is_none()
        || !u.username().is_empty()
        || u.password().is_some()
        || u.fragment().is_some()
        || u.query().is_some()
    {
        return Err("BAD_URL".into());
    }
    Ok(u)
}
fn entry(url: &Url) -> Result<keyring::Entry, String> {
    keyring::Entry::new(
        "RPDF Desktop",
        &format!("{:x}", Sha256::digest(url.as_str())),
    )
    .map_err(|_| "KEYSTORE".into())
}
#[tauri::command]
pub fn set_key(
    state: State<Sessions>,
    url: String,
    key: String,
    mode: String,
) -> Result<(), String> {
    let url = endpoint(&url)?;
    if key.contains(char::is_whitespace) {
        return Err("BAD_KEY".into());
    }
    match mode.as_str() {
        "save" => entry(&url)?.set_password(&key).map_err(|_| "KEYSTORE")?,
        "forget" => match entry(&url)?.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => {}
            Err(_) => return Err("KEYSTORE".into()),
        },
        "session" => {}
        _ => return Err("BAD_KEY".into()),
    }
    let mut cache = state.keys.lock().map_err(|_| "BUSY")?;
    if mode == "forget" || key.is_empty() {
        cache.remove(url.as_str());
    } else {
        cache.insert(url.into(), key);
    }
    Ok(())
}
#[derive(Deserialize, serde::Serialize)]
pub struct Message {
    role: String,
    content: serde_json::Value,
}
#[derive(Deserialize)]
pub struct Query {
    id: String,
    url: String,
    model: String,
    stream: bool,
    #[serde(default)]
    layout: bool,
    messages: Vec<Message>,
    auth: String,
    #[serde(default)]
    key: String,
}
#[tauri::command]
pub fn stop_ai(state: State<Sessions>, id: String) {
    if let Ok(mut map) = state.cancel.lock() {
        if let Some(stop) = map.remove(&id) {
            let _ = stop.send(());
        }
    }
}
#[tauri::command]
pub async fn complete(
    state: State<'_, Sessions>,
    query: Query,
    channel: Channel<Vec<u8>>,
) -> Result<(), String> {
    let url = endpoint(&query.url)?;
    let key = match query.auth.as_str() {
        "none" => String::new(),
        "test" => query.key,
        "session" => state
            .keys
            .lock()
            .map_err(|_| "BUSY")?
            .get(url.as_str())
            .cloned()
            .ok_or("NO_KEY")?,
        "saved" => entry(&url)?.get_password().map_err(|_| "KEYSTORE")?,
        _ => return Err("NO_KEY".into()),
    };
    let client = Client::builder()
        .timeout(Duration::from_secs(220))
        .connect_timeout(Duration::from_secs(25))
        .redirect(Policy::none())
        .build()
        .map_err(|_| "NETWORK")?;
    let mut payload = serde_json::json!({
        "model":query.model,"messages":query.messages,"stream":query.stream
    });
    if query.layout && url.host_str() == Some("api.deepseek.com") {
        payload["thinking"] = serde_json::json!({"type":"disabled"});
        payload["response_format"] = serde_json::json!({"type":"json_object"});
        payload["max_tokens"] = serde_json::json!(16000);
    }
    let mut req = client.post(url).json(&payload);
    if !key.is_empty() {
        req = req.bearer_auth(key);
    }
    let (tx, rx) = oneshot::channel();
    state
        .cancel
        .lock()
        .map_err(|_| "BUSY")?
        .insert(query.id.clone(), tx);
    let send = async {
        let mut response = req.send().await.map_err(|_| "NETWORK".to_string())?;
        if !response.status().is_success() {
            return Err(format!("HTTP {}", response.status().as_u16()));
        }
        let mut received = 0;
        while let Some(chunk) = response.chunk().await.map_err(|_| "NETWORK")? {
            received += chunk.len();
            if received > 16_000_000 {
                return Err("TOO_LARGE".into());
            }
            for part in chunk.chunks(8192) {
                channel.send(part.to_vec()).map_err(|_| "STOPPED")?
            }
        }
        Ok(())
    };
    let result = tokio::select! { _=rx => Err("STOPPED".into()), result=send => result };
    state.cancel.lock().map_err(|_| "BUSY")?.remove(&query.id);
    result
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validate_model_origin() {
        assert!(endpoint("https://example.org/v1/chat/completions").is_ok());
        assert!(endpoint("http://localhost:11434/v1/chat/completions").is_ok());
        for bad in [
            "http://example.org",
            "https://user:secret@example.org",
            "https://example.org/?key=k",
            "file:///tmp/foo",
        ] {
            assert!(endpoint(bad).is_err())
        }
    }
}
