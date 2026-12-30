///|
/// Reverse proxy rule forwarding frontend dev requests (HTTP, SSE, or
/// WebSocket upgrades) to a backend service (default port `12000`).
#derive(Eq, @debug.Debug)
pub(all) struct ProxyRule {
  /// Incoming URL path prefix to match (e.g. `/api`, `/sse`, `/ws`).
  prefix : String
  /// Upstream base URL (defaults to `http://127.0.0.1:12000`).
  target : String
  /// Optional replacement prefix for the forwarded path.
  rewrite_prefix : String?
  /// Enable WebSocket upgrade forwarding.
  ws : Bool
  /// Enable unbuffered Server-Sent Events passthrough.
  sse : Bool
}

///|
/// Creates a reverse proxy rule defaulting to the standard `12000` backend.
pub fn ProxyRule::new(
  prefix : String,
  target~ : String = "http://127.0.0.1:12000",
  rewrite_prefix~ : String? = None,
  ws~ : Bool = true,
  sse~ : Bool = true,
) -> ProxyRule {
  { prefix, target, rewrite_prefix, ws, sse, }
}

///|
/// Finds the first proxy rule whose prefix matches `path`.
pub fn match_proxy_rule(
  rules : ArrayView[ProxyRule],
  path : String,
) -> ProxyRule? {
  for r in rules {
    if path.has_prefix(r.prefix) {
      return Some(r)
    }
  }
  None
}

///|
/// Rewrites `path` according to `rule.rewrite_prefix`, keeping the remainder.
pub fn rewrite_proxy_path(rule : ProxyRule, path : String) -> String {
  match rule.rewrite_prefix {
    Some(next) =>
      if path.has_prefix(rule.prefix) {
        let tail = path[rule.prefix.length():].to_owned()
        let out = next + tail
        if out == "" {
          "/"
        } else {
          out
        }
      } else {
        path
      }
    None => path
  }
}

///|
/// Returns true if the request accepts `text/event-stream`.
pub fn is_sse_request(req : @http.Request) -> Bool {
  for pair in req.headers {
    if pair.0.to_lower() == "accept" &&
      pair.1.to_lower().contains("text/event-stream") {
      return true
    }
  }
  false
}

///|
/// Returns true if the request asks for an RFC 6455 WebSocket upgrade.
pub fn is_ws_upgrade(req : @http.Request) -> Bool {
  let mut has_upgrade = false
  for pair in req.headers {
    let k = pair.0.to_lower()
    let v = pair.1.to_lower()
    if k == "upgrade" && v == "websocket" {
      has_upgrade = true
    }
  }
  has_upgrade
}

///|
/// Builds RFC 9110 forwarded request headers from an incoming dev request.
pub fn build_proxy_headers(
  req : @http.Request,
  client_ip~ : String = "127.0.0.1",
) -> Array[(String, String)] {
  let out : Array[(String, String)] = req.headers.copy()
  let mut host = "127.0.0.1:5173"
  for pair in req.headers {
    if pair.0.to_lower() == "host" {
      host = pair.1
      break
    }
  }
  out.push(("x-forwarded-for", client_ip))
  out.push(("x-forwarded-proto", "http"))
  out.push(("x-forwarded-host", host))
  out
}
