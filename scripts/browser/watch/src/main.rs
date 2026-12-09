// Runs alongside Chromium inside its VM and emits the visible page's pixels and access-denial status codes.
use serde_json::{json, Value};
use std::error::Error;
use std::io::{BufRead, BufReader, ErrorKind, Read, Write};
use std::net::TcpStream;
use std::process::Command;
use std::thread::sleep;
use std::time::{Duration, Instant};
use tungstenite::{Message, WebSocket};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn socket(port: u16) -> Result<TcpStream> {
    let stream = TcpStream::connect(("127.0.0.1", port))?;
    stream.set_read_timeout(Some(Duration::from_secs(4)))?;
    stream.set_write_timeout(Some(Duration::from_secs(4)))?;
    Ok(stream)
}

fn front_page(port: u16) -> Result<String> {
    let mut stream = socket(port)?;
    write!(
        stream,
        "GET /json/list HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n"
    )?;
    let mut reader = BufReader::new(stream);
    let mut length = None;
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line)? == 0 {
            return Err("incomplete headers".into());
        }
        if line == "\r\n" {
            break;
        }
        if let Some((key, val)) = line.split_once(':') {
            if key.eq_ignore_ascii_case("content-length") {
                length = Some(val.trim().parse::<usize>()?);
            }
        }
    }
    let mut body = vec![
        0;
        length
            .filter(|n| *n <= 1024 * 1024)
            .ok_or("invalid discovery length")?
    ];
    reader.read_exact(&mut body)?;
    let pages: Vec<Value> = serde_json::from_slice(&body)?;
    // Chromium lists inspectable pages in most-recently-activated order.
    let page = pages
        .iter()
        .find(|p| p["type"] == "page")
        .ok_or("no page")?;
    Ok(page["webSocketDebuggerUrl"]
        .as_str()
        .ok_or("missing page socket")?
        .to_owned())
}

fn subscribe(url: &str, port: u16) -> Result<WebSocket<TcpStream>> {
    let (mut ws, _) = tungstenite::client(url, socket(port)?)?;
    ws.send(Message::text(
        json!({
            "id": 1, "method": "Page.startScreencast", "params": {"format": "jpeg", "quality": 65}
        })
        .to_string(),
    ))?;
    ws.send(Message::text(
        json!({"id": 3, "method": "Page.getFrameTree"}).to_string(),
    ))?;
    ws.send(Message::text(
        json!({"id": 4, "method": "Network.enable"}).to_string(),
    ))?;
    ws.get_mut().set_nonblocking(true)?;
    Ok(ws)
}

fn denied_navigation(event: &Value, main_frame: Option<&str>) -> Option<u16> {
    let params = &event["params"];
    if event["method"] != "Network.responseReceived"
        || params["type"] != "Document"
        || params["frameId"].as_str()? != main_frame?
    {
        return None;
    }
    match params["response"]["status"].as_f64()? {
        403.0 => Some(403),
        429.0 => Some(429),
        _ => None,
    }
}

fn receive_frame(ws: &mut WebSocket<TcpStream>, main_frame: &mut Option<String>) -> Result<()> {
    loop {
        let message = match ws.read() {
            Err(tungstenite::Error::Io(err)) if err.kind() == ErrorKind::WouldBlock => {
                return Ok(())
            }
            result => result?,
        };
        if let Message::Text(text) = message {
            let event: Value = serde_json::from_str(&text)?;
            if event["id"] == 3 {
                *main_frame = event["result"]["frameTree"]["frame"]["id"]
                    .as_str()
                    .map(str::to_owned);
            }
            if let Some(status) = denied_navigation(&event, main_frame.as_deref()) {
                println!("AGORA_HTTP {status}");
            }
            if event.get("error").is_some() && (event["id"] == 1 || event["id"] == 2) {
                return Err("DevTools screencast error".into());
            }
            if event["method"] == "Page.screencastFrame" {
                let params = &event["params"];
                let frame = params["data"].as_str().ok_or("missing frame")?;
                if frame.len() <= 2 * 1024 * 1024 {
                    println!("AGORA_FRAME {frame}");
                }
                ws.send(Message::text(
                    json!({
                        "id": 2, "method": "Page.screencastFrameAck",
                        "params": {"sessionId": params["sessionId"]}
                    })
                    .to_string(),
                ))?;
                return Ok(());
            }
        }
    }
}

// Keep one authenticated connection waiting at the allocator. Each local
// debugger connection consumes one and gets its own Chromium TCP stream.
fn relay_connections(endpoint: String, token: String, port: u16) {
    loop {
        let serve = || -> std::io::Result<()> {
            let mut remote = TcpStream::connect(endpoint.as_str())?;
            writeln!(remote, "{token}")?;
            let mut start = [0u8];
            remote.read_exact(&mut start)?;
            if start != [1] {
                return Ok(());
            }
            let local = TcpStream::connect(("127.0.0.1", port))?;
            let mut request = remote.try_clone()?;
            let mut output = local.try_clone()?;
            std::thread::spawn(move || {
                let _ = std::io::copy(&mut request, &mut output);
                let _ = output.shutdown(std::net::Shutdown::Write);
            });
            std::thread::spawn(move || {
                let mut local = local;
                let _ = std::io::copy(&mut local, &mut remote);
                let _ = remote.shutdown(std::net::Shutdown::Both);
            });
            Ok(())
        };
        if serve().is_err() {
            sleep(Duration::from_millis(300));
        }
    }
}

fn main() -> Result<()> {
    let mut args = std::env::args().skip(1);
    let port = args.next().ok_or("missing port")?.parse()?;
    let mut chrome = Command::new(args.next().ok_or("missing Chromium")?)
        .env_remove("CDP_TOKEN")
        .env_remove("CDP_RELAY")
        .args(args)
        .spawn()?;
    if let (Ok(endpoint), Ok(token)) = (std::env::var("CDP_RELAY"), std::env::var("CDP_TOKEN")) {
        std::thread::spawn(move || relay_connections(endpoint, token, port));
    }
    let mut current = None;
    let mut discover = Instant::now();
    loop {
        if let Some(status) = chrome.try_wait()? {
            std::process::exit(status.code().unwrap_or(1));
        }
        if Instant::now() >= discover {
            if let Ok(url) = front_page(port) {
                if current.as_ref().map(|(u, _, _)| u) != Some(&url) {
                    current = subscribe(&url, port).ok().map(|ws| (url, ws, None));
                }
            }
            discover = Instant::now() + Duration::from_secs(1);
        }
        if let Some((_, ws, main_frame)) = &mut current {
            if receive_frame(ws, main_frame).is_err() {
                current = None;
            }
        }
        sleep(Duration::from_millis(350));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn report_only_access_denials_for_the_observed_main_document() {
        for (frame, resource_type, status, expected) in [
            ("main", "Document", 403, Some(403)),
            ("main", "Document", 429, Some(429)),
            ("main", "Document", 200, None),
            ("iframe", "Document", 403, None),
            ("main", "Image", 429, None),
        ] {
            let event = json!({"method": "Network.responseReceived", "params": {
                "type": resource_type, "frameId": frame, "response": {"status": status}
            }});
            assert_eq!(denied_navigation(&event, Some("main")), expected);
            assert_eq!(denied_navigation(&event, None), None);
        }
    }
}
