///|
fn bytes_to_hex(bs : BytesView) -> String {
  let digits = "0123456789abcdef"
  let sb = StringBuilder()
  for b in bs {
    let i = b.to_int()
    sb.write_char(digits[(i >> 4) & 0xf].to_int().unsafe_to_char())
    sb.write_char(digits[i & 0xf].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
struct BannerPlugin {}

///|
impl @moonvite.VitePlugin for BannerPlugin with fn name(_self) {
  "banner"
}

///|
impl @moonvite.VitePlugin for BannerPlugin with fn resolve_id(_self, id) {
  if id == "alias.js" {
    Some("main.js")
  } else {
    None
  }
}

///|
impl @moonvite.VitePlugin for BannerPlugin with fn transform(_self, id, src) {
  if id.has_suffix(".js") {
    Some("/* moonvite */\n" + src)
  } else {
    None
  }
}

///|
test "differential parity vs python stdlib zlib.crc32, gzip and RFC 6455 WS frame" {
  let payload = @moonvite.encode_utf8("export const app = 'moonvite';\n")
  assert_eq(@moonvite.crc32_hex(payload[:]), "bf963f72")
  let bundle = @moonvite.build_bundle([
    @moonvite.Asset::new("assets/main.js", payload),
  ])
  let entry = bundle.manifest.entries.get("assets/main.js").unwrap()
  assert_eq(entry.file, "assets/main.bf963f72.js")
  assert_eq(entry.gzip_bytes, Some(51))
  let ws_bytes = @moonvite.HmrEvent::FullReload(version=1).to_ws_frame()
  assert_eq(
    bytes_to_hex(ws_bytes[:]),
    "81227b2274797065223a2266756c6c2d72656c6f6164222c2276657273696f6e223a317d",
  )
  let decoded = @moonvite.decode_ws_frame(ws_bytes[:]).unwrap()
  assert_eq(decoded.0, "{\"type\":\"full-reload\",\"version\":1}")
}

///|
test "scaffold, config, dev server jail, plugins and fs snapshot diff" {
  let toml =
    #|name = "my-ui"
    #|template = "egui-html"
    #|target = "js"
    #|moon_range = ">=0.1.0"
    #|port = 5173
    #|base_url = "/app/"
    #|
  let cfg = @moonvite.ProjectConfig::parse_toml(toml)
  assert_eq(cfg.name, "my-ui")
  let files = @moonvite.scaffold_project(cfg)
  assert_eq(files.length(), 3)
  assert_true(files[1].content.contains("mvite-theme"))
  let fs = @vfs.MemFs::new()
  fs.write("main.js", @moonvite.encode_utf8("console.log(1)\n"))
  let snap1 = @moonvite.snapshot_fs(fs, "")
  let srv = @moonvite.DevServer::new("/app", fs, plugins=[BannerPlugin::{ }])
  let jail_res = srv.handle_request(@asgi_http.Request::{
    http_method: "GET",
    path: "/../etc/passwd",
    query_string: b"",
    headers: [],
    body: b"",
  })
  assert_eq(jail_res.status, 403)
  fs.write("main.js", @moonvite.encode_utf8("console.log(2)\n"))
  let snap2 = @moonvite.snapshot_fs(fs, "")
  assert_eq(@moonvite.diff_snapshots(snap1, snap2), ["main.js"])
  let rewritten = @moonvite.rewrite_html(
    "<script src=\"{{ assets['main.js'] }}\"></script>",
    {
      base_url: "/app/",
      entries: Map([
        (
          "main.js",
          {
            source: "main.js",
            file: "main.bf963f72.js",
            crc32_hex: "bf963f72",
            bytes: 10,
            gzip_bytes: None,
          },
        ),
      ]),
    },
  )
  assert_eq(rewritten, "<script src=\"/app/main.bf963f72.js\"></script>")
  let _ = @json.Json::null()
}
