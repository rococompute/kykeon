use serde_json::{json, Value};
use std::error::Error;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::TcpStream;
use std::time::Duration;
use tungstenite::{Message, WebSocket};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn connect(endpoint: &str) -> Result<TcpStream> {
    let socket = TcpStream::connect_timeout(&endpoint.parse()?, Duration::from_secs(10))?;
    socket.set_read_timeout(Some(Duration::from_secs(50)))?;
    socket.set_write_timeout(Some(Duration::from_secs(10)))?;
    Ok(socket)
}

fn call(
    ws: &mut WebSocket<TcpStream>,
    id: u64,
    method: &str,
    params: Value,
    session: Option<&str>,
) -> Result<Value> {
    let mut request = json!({"id": id, "method": method, "params": params});
    if let Some(s) = session {
        request["sessionId"] = json!(s);
    }
    ws.send(Message::text(request.to_string()))?;
    loop {
        let Message::Text(text) = ws.read()? else {
            continue;
        };
        let reply: Value = serde_json::from_str(&text)?;
        if reply["id"].as_u64() != Some(id) {
            continue;
        }
        if !reply["error"].is_null() {
            return Err(format!("{method}: {}", reply["error"]).into());
        }
        return Ok(reply["result"].clone());
    }
}

fn run() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let expression = match args.as_slice() {
        [cmd] if cmd == "open" => None,
        [cmd, expr] if cmd == "eval" => Some(expr),
        _ => return Err("usage: browser-qa open | browser-qa eval EXPRESSION".into()),
    };
    let config = fs::read_to_string("/etc/kykeon/browser")?;
    let fields: Vec<_> = config.split_whitespace().collect();
    let [host, port, token, preview] = fields.as_slice() else {
        return Err("no preview assigned".into());
    };
    let mut allocator = connect(&format!("{host}:{port}"))?;
    writeln!(allocator, "{token}")?;
    let mut uri = String::new();
    BufReader::new(allocator).read_line(&mut uri)?;
    let uri = uri.trim();
    let address = uri
        .strip_prefix("ws://")
        .and_then(|s| s.split_once('/'))
        .ok_or_else(|| format!("browser allocation failed: {uri}"))?
        .0;
    // The guest announces its loopback listener before vmnet's forwarding
    // path necessarily accepts the first connection from the participant.
    let deadline = std::time::Instant::now() + Duration::from_secs(5);
    let (mut ws, _) = loop {
        let handshake = connect(address).and_then(|socket| Ok(tungstenite::client(uri, socket)?));
        match handshake {
            Ok(browser) => break browser,
            Err(_) if std::time::Instant::now() < deadline => {
                std::thread::sleep(Duration::from_millis(100));
            }
            Err(error) => return Err(error),
        }
    };
    let file = "/tmp/browser-qa-target";
    let target = if expression.is_none() {
        let tab = call(
            &mut ws,
            1,
            "Target.createTarget",
            json!({"url":preview}),
            None,
        )?;
        tab["targetId"]
            .as_str()
            .ok_or("missing CDP target")?
            .to_owned()
    } else {
        fs::read_to_string(file).map_err(|_| "run browser-qa open first")?
    };
    let attached = call(
        &mut ws,
        2,
        "Target.attachToTarget",
        json!({"targetId":target,"flatten":true}),
        None,
    )?;
    let session = attached["sessionId"]
        .as_str()
        .ok_or("missing CDP session")?;
    if let Some(expression) = expression {
        let reply = call(
            &mut ws,
            3,
            "Runtime.evaluate",
            json!({"expression":expression,"returnByValue":true,"awaitPromise":true}),
            Some(session),
        )?;
        if !reply["exceptionDetails"].is_null() {
            return Err(reply["exceptionDetails"].to_string().into());
        }
        if let Some(value) = reply["result"].get("value") {
            println!("{value}");
        }
    } else {
        let deadline = std::time::Instant::now() + Duration::from_secs(20);
        loop {
            let frames = call(&mut ws, 3, "Page.getFrameTree", json!({}), Some(session))?;
            let frame = &frames["frameTree"]["frame"];
            if let Some(url) = frame["unreachableUrl"].as_str() {
                return Err(format!("preview navigation failed: {url}").into());
            }
            if frame["url"]
                .as_str()
                .is_some_and(|url| url.starts_with(preview))
            {
                let state = call(
                    &mut ws,
                    4,
                    "Runtime.evaluate",
                    json!({"expression":"document.readyState"}),
                    Some(session),
                )?;
                if state["result"]["value"] == "complete" {
                    fs::write(file, target)?;
                    break;
                }
            }
            if std::time::Instant::now() >= deadline {
                return Err("preview load timed out".into());
            }
            std::thread::sleep(Duration::from_millis(50));
        }
    }
    Ok(())
}

fn main() {
    if let Err(err) = run() {
        eprintln!("browser-qa: {err}");
        std::process::exit(1);
    }
}
