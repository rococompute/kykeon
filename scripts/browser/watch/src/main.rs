// Runs alongside Chromium inside its VM and emits only the visible page's pixels.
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
    ws.get_mut().set_nonblocking(true)?;
    Ok(ws)
}

fn receive_frame(ws: &mut WebSocket<TcpStream>) -> Result<()> {
    loop {
        let message = match ws.read() {
            Err(tungstenite::Error::Io(err)) if err.kind() == ErrorKind::WouldBlock => {
                return Ok(())
            }
            result => result?,
        };
        if let Message::Text(text) = message {
            let event: Value = serde_json::from_str(&text)?;
            if event.get("error").is_some() {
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

fn main() -> Result<()> {
    let mut args = std::env::args().skip(1);
    let port = args.next().ok_or("missing port")?.parse()?;
    let mut chrome = Command::new(args.next().ok_or("missing Chromium")?)
        .args(args)
        .spawn()?;
    let mut current = None;
    let mut discover = Instant::now();
    loop {
        if let Some(status) = chrome.try_wait()? {
            std::process::exit(status.code().unwrap_or(1));
        }
        if Instant::now() >= discover {
            if let Ok(url) = front_page(port) {
                if current.as_ref().map(|(u, _)| u) != Some(&url) {
                    current = subscribe(&url, port).ok().map(|ws| (url, ws));
                }
            }
            discover = Instant::now() + Duration::from_secs(1);
        }
        if let Some((_, ws)) = &mut current {
            if receive_frame(ws).is_err() {
                current = None;
            }
        }
        sleep(Duration::from_millis(350));
    }
}
