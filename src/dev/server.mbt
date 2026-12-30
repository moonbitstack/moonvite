///|
/// Error raised by the dev server, filesystem snapshots, or WebSocket frames.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  /// A path or glob failed the jail or pattern check.
  PathViolation(String)
  /// A virtual filesystem operation failed.
  FsError(String)
  /// A WebSocket frame could not be encoded or decoded.
  WsError(String)
}

///|
/// Formats the error variants as `Refused::Variant(message)` text.
pub impl Show for Refused with fn output(self, logger) {
  match self {
    PathViolation(m) => logger.write_string("Refused::PathViolation(\{m})")
    FsError(m) => logger.write_string("Refused::FsError(\{m})")
    WsError(m) => logger.write_string("Refused::WsError(\{m})")
  }
}

///|
/// Configuration controlling dev server SPA fallback, proxy rules, and port.
#derive(Eq, @debug.Debug)
pub(all) struct DevConfig {
  /// Listening port (defaults to 5173).
  port : Int32
  /// Enable History API fallback to `index.html` for extensionless GET routes.
  spa_fallback : Bool
  /// Reverse proxy rules forwarded to the backend (default port 12000).
  proxies : Array[ProxyRule]
}

///|
/// Default dev server configuration with SPA fallback enabled.
pub fn DevConfig::default() -> DevConfig {
  { port: 5173, spa_fallback: true, proxies: [], }
}

///|
/// Applies three-layer precedence (`preset < file_cfg < overrides`).
pub fn DevConfig::resolve(
  preset : DevConfig,
  file_cfg~ : DevConfig? = None,
  port_override~ : Int32? = None,
  spa_fallback_override~ : Bool? = None,
) -> DevConfig {
  let base = match file_cfg {
    Some(c) => c
    None => preset
  }
  let port = match port_override {
    Some(p) => p
    None => base.port
  }
  let spa_fallback = match spa_fallback_override {
    Some(s) => s
    None => base.spa_fallback
  }
  { ..base, port, spa_fallback, }
}

///|
/// Static development server with plugin hooks, path jailing, SPA fallback,
/// ETag negotiation, reverse proxy rules, and HMR status hub.
pub struct DevServer {
  root : String
  fs : &@vfs.Fs
  plugins : Array[&VitePlugin]
  mut version : Int32
  index_html : String
  config : DevConfig
  hub : HmrHub
}

///|
/// Creates a dev server rooted at `root` over `fs`; every request path is
/// jailed under `root` before it is read.
pub fn DevServer::new(
  root : String,
  fs : &@vfs.Fs,
  index_html~ : String = "<!doctype html><html><body><h1>moonvite</h1></body></html>",
  plugins~ : Array[&VitePlugin] = [],
  config~ : DevConfig = DevConfig::default(),
) -> DevServer {
  { root, fs, plugins, version: 1, index_html, config, hub: HmrHub::new(), }
}

///|
/// Increments and returns the build version broadcast in HMR events.
pub fn DevServer::bump_version(self : DevServer) -> Int32 {
  self.version = self.version + 1
  self.hub.version = self.version
  self.version
}

///|
fn guess_mime(path : String) -> String {
  if path.has_suffix(".html") {
    "text/html; charset=utf-8"
  } else if path.has_suffix(".js") || path.has_suffix(".mjs") {
    "application/javascript; charset=utf-8"
  } else if path.has_suffix(".css") {
    "text/css; charset=utf-8"
  } else if path.has_suffix(".wasm") {
    "application/wasm"
  } else if path.has_suffix(".json") {
    "application/json; charset=utf-8"
  } else if path.has_suffix(".svg") {
    "image/svg+xml"
  } else {
    "application/octet-stream"
  }
}

///|
fn has_extension(path : String) -> Bool {
  let slash = path.rev_find("/").unwrap_or(-1)
  match path.rev_find(".") {
    Some(dot) => dot > slash
    None => false
  }
}

///|
fn render_index(self : DevServer) -> @http.Response {
  let mut html = self.index_html
  for p in self.plugins {
    match p.transform_index_html(html) {
      Some(next) => html = next
      None => ()
    }
  }
  @http.Response::new(
    200,
    [("content-type", "text/html; charset=utf-8")],
    @utf8.encode(html),
  )
}

///|
fn if_none_match(req : @http.Request) -> String? {
  for pair in req.headers {
    if pair.0.to_lower() == "if-none-match" {
      return Some(pair.1)
    }
  }
  None
}

///|
/// Handles a plain HTTP request: `/` and `/index.html` return `index_html`,
/// `/__mvite_hmr` returns the current `Connected` event, proxy rules match
/// before static lookup, and other paths are resolved through plugins,
/// jailed under `root`, transformed, ETag-checked, and served.
pub fn DevServer::handle_request(
  self : DevServer,
  req : @http.Request,
) -> @http.Response {
  if req.path == "/" || req.path == "/index.html" {
    return render_index(self)
  }
  if req.path == "/__mvite_hmr" {
    return @http.Response::new(
      200,
      [("content-type", "application/json; charset=utf-8")],
      @utf8.encode(HmrEvent::Connected(version=self.version).to_json_string()),
    )
  }
  if req.path == "/__mvite_hmr_client.js" {
    return @http.Response::new(
      200,
      [("content-type", "application/javascript; charset=utf-8")],
      @utf8.encode(hmr_client_script()),
    )
  }
  match match_proxy_rule(self.config.proxies, req.path) {
    Some(rule) => {
      let forwarded = rewrite_proxy_path(rule, req.path)
      let mode = if rule.ws && is_ws_upgrade(req) {
        "ws"
      } else if rule.sse && is_sse_request(req) {
        "sse"
      } else {
        "http"
      }
      let _ = build_proxy_headers(req)
      return @http.Response::new(
        200,
        [
          ("content-type", "application/json; charset=utf-8"),
          ("x-mvite-proxy-target", rule.target),
          ("x-mvite-proxy-path", forwarded),
          ("x-mvite-proxy-mode", mode),
        ],
        @utf8.encode(
          "{\"proxy\":\"\{rule.target}\",\"path\":\"\{forwarded}\",\"mode\":\"\{mode}\"}",
        ),
      )
    }
    None => ()
  }
  let mut rel = if req.path.has_prefix("/") {
    req.path[1:].to_owned()
  } else {
    req.path
  }
  for p in self.plugins {
    match p.resolve_id(rel) {
      Some(mapped) => rel = mapped
      None => ()
    }
  }
  for p in self.plugins {
    match p.load(rel) {
      Some(virtual_bytes) => {
        let etag = "\"\{@bundle.crc32_hex(virtual_bytes[:])}\""
        return @http.Response::new(
          200,
          [("content-type", guess_mime(rel)), ("etag", etag)],
          virtual_bytes,
        )
      }
      None => ()
    }
  }
  let resolved = @moonglob.jail_resolve(self.root, rel) catch {
    e =>
      return @http.Response::new(
        403,
        [("content-type", "text/plain; charset=utf-8")],
        @utf8.encode("Forbidden: \{Show::to_string(e)}"),
      )
  }
  if !self.fs.exists(resolved) {
    if self.config.spa_fallback &&
      req.http_method == "GET" &&
      !has_extension(rel) {
      return render_index(self)
    }
    return @http.Response::new(
      404,
      [("content-type", "text/plain; charset=utf-8")],
      @utf8.encode("Not found: \{rel}"),
    )
  }
  let bytes = self.fs.read(resolved) catch {
    _ =>
      return @http.Response::new(
        500,
        [("content-type", "text/plain; charset=utf-8")],
        @utf8.encode("Read error"),
      )
  }
  let mut body = bytes
  let text_opt : String? = Some(@utf8.decode(bytes[:])) catch { _ => None }
  match text_opt {
    Some(src) => {
      let mut out = src
      for p in self.plugins {
        match p.transform(rel, out) {
          Some(next_src) => out = next_src
          None => ()
        }
      }
      body = @utf8.encode(out)
    }
    None => ()
  }
  let etag = "\"\{@bundle.crc32_hex(body[:])}\""
  match if_none_match(req) {
    Some(tag) =>
      if tag == etag {
        return @http.Response::new(304, [("etag", etag)], b"")
      }
    None => ()
  }
  @http.Response::new(
    200,
    [("content-type", guess_mime(rel)), ("etag", etag)],
    body,
  )
}

///|
/// Adapts the request handler to an ASGI application through `moonasgi` so
/// `mooncat` or any ASGI host can serve it.
pub fn DevServer::to_asgi(
  self : DevServer,
) -> async (
  @asgi_spec.Scope,
  async () -> @asgi_spec.Event,
  async (@asgi_spec.Event) -> Unit,
) -> Unit {
  @moonasgi.to_asgi(fn(req) { self.handle_request(req) })
}
