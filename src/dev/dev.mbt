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
/// Open plugin contract for custom asset resolution and transform hooks.
pub(open) trait VitePlugin {
  /// Unique plugin name.
  fn name(Self) -> String
  /// Map a requested path to another path, or return `None` to leave it as is.
  fn resolve_id(Self, String) -> String?
  /// Transform file contents before they are sent, or return `None` to leave
  /// them unchanged.
  fn transform(Self, String, String) -> String?
}

///|
/// Hot module replacement event pushed over the dev server WebSocket.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) enum HmrEvent {
  /// Sent when a client connects; carries the current build version.
  Connected(version~ : Int32)
  /// Send a full page reload; carries the current build version.
  FullReload(version~ : Int32)
  /// Replace one module; `path` is the module path and `version` the build.
  ModuleUpdate(path~ : String, version~ : Int32)
  /// Hot-swap a non-code asset without triggering a full page reload.
  AssetUpdate(path~ : String, kind~ : String, crc32~ : String, version~ : Int32)
  /// Report a build failure; carries the message and build version.
  BuildError(message~ : String, version~ : Int32)
}

///|
/// Classifies a hot-reloadable game or frontend asset path by extension.
/// Returns `None` for non-asset source files or unknown extensions.
pub fn classify_asset_kind(path : String) -> String? {
  let lower = path.to_lower()
  if lower.has_suffix(".scene.json") {
    Some("scene")
  } else if lower.has_suffix(".png") ||
    lower.has_suffix(".webp") ||
    lower.has_suffix(".jpg") ||
    lower.has_suffix(".jpeg") ||
    lower.has_suffix(".svg") {
    Some("texture")
  } else if lower.has_suffix(".glb") || lower.has_suffix(".gltf") {
    Some("model")
  } else if lower.has_suffix(".ogg") ||
    lower.has_suffix(".wav") ||
    lower.has_suffix(".mp3") ||
    lower.has_suffix(".flac") {
    Some("audio")
  } else if lower.has_suffix(".wgsl") {
    Some("shader")
  } else {
    None
  }
}

///|
/// Serialises the event as compact JSON.
pub fn HmrEvent::to_json_string(self : HmrEvent) -> String {
  match self {
    Connected(version~) => "{\"type\":\"connected\",\"version\":\{version}}"
    FullReload(version~) => "{\"type\":\"full-reload\",\"version\":\{version}}"
    ModuleUpdate(path~, version~) =>
      "{\"type\":\"update\",\"path\":\{@moonjson.dumps(@json.Json::string(path))},\"version\":\{version}}"
    AssetUpdate(path~, kind~, crc32~, version~) =>
      "{\"type\":\"asset-update\",\"path\":\{@moonjson.dumps(@json.Json::string(path))},\"kind\":\{@moonjson.dumps(@json.Json::string(kind))},\"crc32\":\{@moonjson.dumps(@json.Json::string(crc32))},\"version\":\{version}}"
    BuildError(message~, version~) =>
      "{\"type\":\"error\",\"message\":\{@moonjson.dumps(@json.Json::string(message))},\"version\":\{version}}"
  }
}

///|
/// Encodes the event as an unmasked RFC 6455 text frame ready to send from a
/// server WebSocket connection.
pub fn HmrEvent::to_ws_frame(self : HmrEvent) -> Bytes {
  let payload = @utf8.encode(self.to_json_string())
  let frame : @ws.Frame = { fin: true, opcode: @ws.Opcode::Text, payload, }
  frame.encode()
}

///|
/// Decodes one WebSocket frame and returns its UTF-8 text plus the number of
/// bytes consumed, or `None` when the buffer does not yet hold a full frame.
pub fn decode_ws_frame(
  bytes : BytesView,
  client~ : Bool = false,
) -> (String, Int32)? raise Refused {
  match
    (@ws.decode(bytes, client~) catch {
      e => raise Refused::WsError(Show::to_string(e))
    }) {
    Some((frame, consumed)) => {
      let text = @utf8.decode(frame.payload[:]) catch {
        _ => raise Refused::WsError("invalid utf8 in websocket frame")
      }
      Some((text, consumed))
    }
    None => None
  }
}

///|
/// Walks `root` in `fs` and returns a map from entry name to the CRC-32 hex
/// fingerprint of its contents, skipping names matched by `ignore_globs`.
pub fn snapshot_fs(
  fs : &@vfs.Fs,
  root : String,
  ignore_globs~ : Array[String] = ["**/.*"],
) -> Map[String, String] raise Refused {
  let entries = fs.list(root) catch {
    _ => raise Refused::FsError("failed to list directory: \{root}")
  }
  let out : Map[String, String] = Map([])
  for name in entries {
    let mut ignored = false
    for pat in ignore_globs {
      let m = @moonglob.glob_match(pat, name) catch {
        e => raise Refused::PathViolation(Show::to_string(e))
      }
      if m {
        ignored = true
        break
      }
    }
    if ignored {
      continue
    }
    let full = if root == "/" || root == "" { name } else { "\{root}/\{name}" }
    let meta = fs.stat(full) catch {
      _ => raise Refused::FsError("failed to stat: \{full}")
    }
    match meta.kind {
      @vfs.Kind::File => {
        let data = fs.read(full) catch {
          _ => raise Refused::FsError("failed to read: \{full}")
        }
        out[name] = @bundle.crc32_hex(data[:])
      }
      @vfs.Kind::Dir => ()
    }
  }
  out
}

///|
/// Returns the entry names that were added, changed, or removed between two
/// snapshots.
pub fn diff_snapshots(
  prev : Map[String, String],
  next : Map[String, String],
) -> Array[String] {
  let changed : Array[String] = []
  for k, h in next {
    match prev.get(k) {
      Some(old_h) => if old_h != h { changed.push(k) }
      None => changed.push(k)
    }
  }
  for k, _ in prev {
    if !next.contains(k) {
      changed.push(k)
    }
  }
  changed
}

///|
/// Static development server with plugin hooks, path jailing and HMR status.
pub struct DevServer {
  root : String
  fs : &@vfs.Fs
  plugins : Array[&VitePlugin]
  mut version : Int32
  index_html : String
}

///|
/// Creates a dev server rooted at `root` over `fs`; every request path is
/// jailed under `root` before it is read.
pub fn DevServer::new(
  root : String,
  fs : &@vfs.Fs,
  index_html~ : String = "<!doctype html><html><body><h1>moonvite</h1></body></html>",
  plugins~ : Array[&VitePlugin] = [],
) -> DevServer {
  { root, fs, plugins, version: 1, index_html, }
}

///|
/// Increments and returns the build version broadcast in HMR events.
pub fn DevServer::bump_version(self : DevServer) -> Int32 {
  self.version = self.version + 1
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
  } else {
    "application/octet-stream"
  }
}

///|
/// Handles a plain HTTP request: `/` and `/index.html` return `index_html`,
/// `/__mvite_hmr` returns the current `Connected` event, and other paths are
/// resolved through plugins, jailed under `root`, transformed, and served.
pub fn DevServer::handle_request(
  self : DevServer,
  req : @http.Request,
) -> @http.Response {
  if req.path == "/" || req.path == "/index.html" {
    return @http.Response::new(
      200,
      [("content-type", "text/html; charset=utf-8")],
      @utf8.encode(self.index_html),
    )
  }
  if req.path == "/__mvite_hmr" {
    return @http.Response::new(
      200,
      [("content-type", "application/json; charset=utf-8")],
      @utf8.encode(HmrEvent::Connected(version=self.version).to_json_string()),
    )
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
  let resolved = @moonglob.jail_resolve(self.root, rel) catch {
    e =>
      return @http.Response::new(
        403,
        [("content-type", "text/plain; charset=utf-8")],
        @utf8.encode("Forbidden: \{Show::to_string(e)}"),
      )
  }
  if !self.fs.exists(resolved) {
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
  @http.Response::new(200, [("content-type", guess_mime(rel))], body)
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
