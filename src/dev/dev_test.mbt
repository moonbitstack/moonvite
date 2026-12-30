///|
test "HMR events round-trip through JSON and RFC 6455 frames" {
  let events : Array[(@dev.HmrEvent, String)] = [
    (
      @dev.HmrEvent::Connected(version=1),
      "{\"type\":\"connected\",\"version\":1}",
    ),
    (
      @dev.HmrEvent::FullReload(version=2),
      "{\"type\":\"full-reload\",\"version\":2}",
    ),
    (
      @dev.HmrEvent::ModuleUpdate(path="src/ui.mbt", version=3),
      "{\"type\":\"update\",\"path\":\"src/ui.mbt\",\"version\":3}",
    ),
    (
      @dev.HmrEvent::AssetUpdate(
        path="assets/hero.png",
        kind="texture",
        crc32="deadbeef",
        version=4,
      ),
      "{\"type\":\"asset-update\",\"path\":\"assets/hero.png\",\"kind\":\"texture\",\"crc32\":\"deadbeef\",\"version\":4}",
    ),
    (
      @dev.HmrEvent::BuildError(message="bad token", version=5),
      "{\"type\":\"error\",\"message\":\"bad token\",\"version\":5}",
    ),
  ]
  for item in events {
    let json = item.0.to_json_string()
    assert_eq(json, item.1)
    let frame = item.0.to_ws_frame()
    assert_eq(frame.length(), 2 + json.length())
    let decoded = @dev.decode_ws_frame(frame[:]).unwrap()
    assert_eq(decoded.0, json)
    assert_eq(decoded.1, frame.length())
  }
}

///|
test "decode_ws_frame rejects malformed frames" {
  let truncated = @dev.decode_ws_frame(b"\x81\x05ab")
  assert_true(truncated is None)
  let mut failed = false
  let _ = @dev.decode_ws_frame(b"\x81\x02\xff\xfe") catch {
    _ => {
      failed = true
      None
    }
  }
  assert_true(failed)
}

///|
test "snapshot_fs fingerprints files and ignores patterns" {
  let fs = @vfs.MemFs::new()
  fs.write("main.js", @utf8.encode("console.log(1)\n"))
  fs.write("style.css", @utf8.encode("body{}\n"))
  fs.write("skip.tmp", @utf8.encode("temp\n"))
  fs.write(".hidden", @utf8.encode("hidden\n"))
  let snap = @dev.snapshot_fs(fs, "", ignore_globs=["*.tmp", ".*"])
  assert_eq(snap.length(), 2)
  assert_eq(
    snap.get("main.js"),
    Some(@bundle.crc32_hex(@utf8.encode("console.log(1)\n"))),
  )
  assert_eq(
    snap.get("style.css"),
    Some(@bundle.crc32_hex(@utf8.encode("body{}\n"))),
  )
  assert_eq(snap.get("skip.tmp"), None)
  assert_eq(snap.get(".hidden"), None)
}

///|
test "diff_snapshots reports changed, added and removed files" {
  let prev = Map([("keep.js", "aaa"), ("change.js", "bbb"), ("gone.css", "ccc")])
  let next = Map([("keep.js", "aaa"), ("change.js", "ddd"), ("new.mbt", "eee")])
  let changed = @dev.diff_snapshots(prev, next)
  assert_eq(changed.length(), 3)
  assert_true(changed.contains("change.js"))
  assert_true(changed.contains("new.mbt"))
  assert_true(changed.contains("gone.css"))
  assert_eq(@dev.diff_snapshots(prev, prev), [])
}

///|
struct PrefixPlugin {}

///|
impl @dev.VitePlugin for PrefixPlugin with fn name(_self) {
  "prefix"
}

///|
impl @dev.VitePlugin for PrefixPlugin with fn resolve_id(_self, id) {
  if id == "alias.js" {
    Some("main.js")
  } else {
    None
  }
}

///|
impl @dev.VitePlugin for PrefixPlugin with fn transform(_self, id, src) {
  if id.has_suffix(".js") {
    Some("/* prefix */\n" + src)
  } else {
    None
  }
}

///|
fn request_of(path : String) -> @http.Request {
  { http_method: "GET", path, query_string: b"", headers: [], body: b"", }
}

///|
test "dev server serves static files, blocks traversal and runs plugins" {
  let fs = @vfs.MemFs::new()
  fs.write("/app/main.js", @utf8.encode("console.log(1)\n"))
  fs.write("/app/style.css", @utf8.encode("body{}\n"))
  fs.write("/app/data.json", @utf8.encode("{}\n"))
  let srv = @dev.DevServer::new("/app", fs, plugins=[PrefixPlugin::{ }])
  assert_eq(srv.bump_version(), 2)
  let root = srv.handle_request(request_of("/"))
  assert_eq(root.status, 200)
  let index_body = @utf8.decode(root.body[:]) catch { _ => "" }
  assert_true(index_body.contains("moonvite"))
  let html = srv.handle_request(request_of("/index.html"))
  assert_eq(html.status, 200)
  let hmr = srv.handle_request(request_of("/__mvite_hmr"))
  assert_eq(hmr.status, 200)
  let hmr_body = @utf8.decode(hmr.body[:]) catch { _ => "" }
  assert_true(hmr_body.contains("\"type\":\"connected\""))
  assert_true(hmr_body.contains("\"version\":2"))
  let aliased = srv.handle_request(request_of("/alias.js"))
  assert_eq(aliased.status, 200)
  let aliased_body = @utf8.decode(aliased.body[:]) catch { _ => "" }
  assert_true(aliased_body.contains("/* prefix */"))
  assert_true(aliased_body.contains("console.log(1)"))
  let css = srv.handle_request(request_of("/style.css"))
  assert_eq(css.status, 200)
  assert_true(css.headers.contains(("content-type", "text/css; charset=utf-8")))
  let json_res = srv.handle_request(request_of("/data.json"))
  assert_eq(json_res.status, 200)
  let traversal = srv.handle_request(request_of("/../etc/passwd"))
  assert_eq(traversal.status, 403)
  let missing = srv.handle_request(request_of("/missing.js"))
  assert_eq(missing.status, 404)
}

///|
test "classify_asset_kind recognizes game and frontend asset extensions" {
  assert_eq(@dev.classify_asset_kind("sprites/hero.png"), Some("texture"))
  assert_eq(@dev.classify_asset_kind("ui/logo.SVG"), Some("texture"))
  assert_eq(@dev.classify_asset_kind("tex/sky.webp"), Some("texture"))
  assert_eq(@dev.classify_asset_kind("tex/a.jpg"), Some("texture"))
  assert_eq(@dev.classify_asset_kind("tex/b.jpeg"), Some("texture"))
  assert_eq(@dev.classify_asset_kind("models/ship.glb"), Some("model"))
  assert_eq(@dev.classify_asset_kind("models/ship.gltf"), Some("model"))
  assert_eq(@dev.classify_asset_kind("sfx/hit.ogg"), Some("audio"))
  assert_eq(@dev.classify_asset_kind("sfx/hit.wav"), Some("audio"))
  assert_eq(@dev.classify_asset_kind("bgm/theme.mp3"), Some("audio"))
  assert_eq(@dev.classify_asset_kind("bgm/theme.flac"), Some("audio"))
  assert_eq(@dev.classify_asset_kind("shaders/water.wgsl"), Some("shader"))
  assert_eq(@dev.classify_asset_kind("levels/intro.scene.json"), Some("scene"))
  assert_eq(@dev.classify_asset_kind("src/main.mbt"), None)
  assert_eq(@dev.classify_asset_kind("data/config.json"), None)
}

///|
test "snapshot_fs recurses into nested directories and Watcher emits typed events" {
  let fs = @vfs.MemFs::new()
  fs.write("src/views/chart.mbt", @utf8.encode("v1"))
  fs.write("assets/models/hero.glb", @utf8.encode("glb1"))
  fs.write("target/ignored.js", @utf8.encode("skip"))
  let snap = @dev.snapshot_fs(fs, "")
  assert_eq(snap.length(), 2)
  assert_true(snap.contains("src/views/chart.mbt"))
  assert_true(snap.contains("assets/models/hero.glb"))
  let watcher = @dev.Watcher::new(fs, "")
  fs.write("src/views/chart.mbt", @utf8.encode("v2"))
  fs.write("src/new.mbt", @utf8.encode("new"))
  let events = watcher.poll(fs)
  assert_eq(events.length(), 2)
  assert_true(events.contains(@dev.WatchEvent::Modified("src/views/chart.mbt")))
  assert_true(events.contains(@dev.WatchEvent::Added("src/new.mbt")))
}

///|
test "HmrHub broadcasts frames to clients and hmr_client_script exposes overlay hooks" {
  let hub = @dev.HmrHub::new()
  hub.connect("c1")
  hub.connect("c2")
  assert_eq(hub.broadcast(@dev.HmrEvent::FullReload(version=2)), 2)
  let q1 = hub.drain("c1")
  assert_eq(q1.length(), 2)
  assert_eq(hub.drain("c1").length(), 0)
  hub.disconnect("c2")
  assert_eq(hub.broadcast(@dev.HmrEvent::Connected(version=3)), 1)
  let script = @dev.hmr_client_script()
  assert_true(script.contains("mvite-error-overlay"))
  assert_true(script.contains("export_hmr"))
}

///|
test "ProxyRule rewrites paths and DevServer handles proxy, SPA fallback and ETag 304" {
  let fs = @vfs.MemFs::new()
  fs.write("/app/main.js", @utf8.encode("export const x = 1;\n"))
  let cfg = @dev.DevConfig::{
    port: 5173,
    spa_fallback: true,
    proxies: [@dev.ProxyRule::new("/api", rewrite_prefix=Some("/v2"))],
  }
  let srv = @dev.DevServer::new("/app", fs, config=cfg)
  let api_res = srv.handle_request(request_of("/api/users"))
  assert_eq(api_res.status, 200)
  assert_true(
    api_res.headers.contains(("x-mvite-proxy-target", "http://127.0.0.1:12000")),
  )
  assert_true(api_res.headers.contains(("x-mvite-proxy-path", "/v2/users")))
  assert_true(api_res.headers.contains(("x-mvite-proxy-mode", "http")))
  let sse_req : @http.Request = {
    http_method: "GET",
    path: "/api/stream",
    query_string: b"",
    headers: [("Accept", "text/event-stream")],
    body: b"",
  }
  assert_true(
    srv.handle_request(sse_req).headers.contains(("x-mvite-proxy-mode", "sse")),
  )
  let ws_req : @http.Request = {
    http_method: "GET",
    path: "/api/ws",
    query_string: b"",
    headers: [("Upgrade", "websocket")],
    body: b"",
  }
  assert_true(
    srv.handle_request(ws_req).headers.contains(("x-mvite-proxy-mode", "ws")),
  )
  let spa = srv.handle_request(request_of("/dashboard/metrics"))
  assert_eq(spa.status, 200)
  let spa_body = @utf8.decode(spa.body[:]) catch { _ => "" }
  assert_true(spa_body.contains("moonvite"))
  let js_res = srv.handle_request(request_of("/main.js"))
  assert_eq(js_res.status, 200)
  let mut etag = ""
  for pair in js_res.headers {
    if pair.0 == "etag" {
      etag = pair.1
    }
  }
  assert_true(etag != "")
  let cond_req : @http.Request = {
    http_method: "GET",
    path: "/main.js",
    query_string: b"",
    headers: [("If-None-Match", etag)],
    body: b"",
  }
  assert_eq(srv.handle_request(cond_req).status, 304)
  let client_js = srv.handle_request(request_of("/__mvite_hmr_client.js"))
  assert_eq(client_js.status, 200)
}

///|
struct VirtualPlugin {}

///|
impl @dev.VitePlugin for VirtualPlugin with fn name(_self) {
  "virtual"
}

///|
impl @dev.VitePlugin for VirtualPlugin with fn resolve_id(_self, _id) {
  None
}

///|
impl @dev.VitePlugin for VirtualPlugin with fn transform(_self, _id, _src) {
  None
}

///|
impl @dev.VitePlugin for VirtualPlugin with fn load(_self, id) {
  if id == "virtual:env.js" {
    Some(@utf8.encode("export const env = 'dev';\n"))
  } else {
    None
  }
}

///|
impl @dev.VitePlugin for VirtualPlugin with fn transform_index_html(_self, html) {
  Some(html + "<!-- injected -->")
}

///|
test "DevServer supports virtual load and transform_index_html plugin hooks" {
  let fs = @vfs.MemFs::new()
  let srv = @dev.DevServer::new("/app", fs, plugins=[VirtualPlugin::{ }])
  let v = srv.handle_request(request_of("/virtual:env.js"))
  assert_eq(v.status, 200)
  assert_true((@utf8.decode(v.body[:]) catch { _ => "" }).contains("dev"))
  let idx = srv.handle_request(request_of("/"))
  assert_true(
    (@utf8.decode(idx.body[:]) catch { _ => "" }).contains("<!-- injected -->"),
  )
}
