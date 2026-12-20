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
