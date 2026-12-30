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
/// In-memory HMR broadcast hub storing pending encoded WebSocket frames per
/// connected client id.
pub struct HmrHub {
  clients : Map[String, Array[Bytes]]
  mut version : Int32
}

///|
/// Creates an empty HMR broadcast hub starting at version 1.
pub fn HmrHub::new() -> HmrHub {
  { clients: Map([]), version: 1, }
}

///|
/// Registers a client connection and enqueues its initial `Connected` frame.
pub fn HmrHub::connect(self : HmrHub, client_id : String) -> Unit {
  let frame = HmrEvent::Connected(version=self.version).to_ws_frame()
  self.clients[client_id] = [frame]
}

///|
/// Removes a client connection from the hub.
pub fn HmrHub::disconnect(self : HmrHub, client_id : String) -> Unit {
  self.clients.remove(client_id)
}

///|
/// Encodes and broadcasts an HMR event to every connected client.
pub fn HmrHub::broadcast(self : HmrHub, ev : HmrEvent) -> Int32 {
  let frame = ev.to_ws_frame()
  let mut sent = 0
  for _, queue in self.clients {
    queue.push(frame)
    sent = sent + 1
  }
  sent
}

///|
/// Drains queued WebSocket frames for a specific client id.
pub fn HmrHub::drain(self : HmrHub, client_id : String) -> Array[Bytes] {
  match self.clients.get(client_id) {
    Some(q) => {
      let copy = q.copy()
      q.clear()
      copy
    }
    None => []
  }
}

///|
/// Returns the lightweight client runtime script that handles state-preserving
/// `export_hmr`/`restore_hmr` hooks, asset hot-swaps, and build error overlays.
pub fn hmr_client_script() -> String {
  let script =
    #|(function () {
    #|  if (!('WebSocket' in window)) return;
    #|  var proto = location.protocol === 'https:' ? 'wss://' : 'ws://';
    #|  var ws = new WebSocket(proto + location.host + '/__mvite_hmr');
    #|  function clearOverlay() {
    #|    var el = document.getElementById('mvite-error-overlay');
    #|    if (el) el.remove();
    #|  }
    #|  function showOverlay(msg) {
    #|    clearOverlay();
    #|    var el = document.createElement('pre');
    #|    el.id = 'mvite-error-overlay';
    #|    el.style.cssText = 'position:fixed;inset:16px;z-index:99999;padding:16px;background:#1a1114;color:#ffb4c2;border:1px solid #ff5c7c;border-radius:8px;overflow:auto;font:13px/1.5 ui-monospace,monospace';
    #|    el.textContent = msg;
    #|    document.body.appendChild(el);
    #|  }
    #|  ws.onmessage = function (ev) {
    #|    try {
    #|      var msg = JSON.parse(ev.data);
    #|      if (msg.type === 'error') { showOverlay(msg.message || 'Build error'); return; }
    #|      clearOverlay();
    #|      if (msg.type === 'full-reload') { location.reload(); return; }
    #|      if (msg.type === 'asset-update') {
    #|        window.dispatchEvent(new CustomEvent('mvite:asset-update', { detail: msg }));
    #|        return;
    #|      }
    #|      if (msg.type === 'update' && window.__mvite_store) {
    #|        var snap = window.__mvite_store.export_hmr ? window.__mvite_store.export_hmr() : null;
    #|        window.dispatchEvent(new CustomEvent('mvite:module-update', { detail: { msg: msg, state: snap } }));
    #|      }
    #|    } catch (_) {}
    #|  };
    #|})();
  script
}
