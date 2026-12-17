///|
test "crc32 known vectors and hex width" {
  assert_eq(@bundle.crc32_hex(@bundle.encode_utf8("")), "00000000")
  assert_eq(
    @bundle.crc32_hex(@bundle.encode_utf8("export const app = 'moonvite';\n")),
    "bf963f72",
  )
  assert_eq(@bundle.crc32_hex(@bundle.encode_utf8("123456789")), "cbf43926")
  let empty : Bytes = b""
  assert_eq(@bundle.crc32_hex(empty[:]), "00000000")
}

///|
test "hashed filenames keep directory, stem and extension" {
  assert_eq(@bundle.hashed_filename("main.js", "bf963f72"), "main.bf963f72.js")
  assert_eq(
    @bundle.hashed_filename("assets/css/site.css", "00112233"),
    "assets/css/site.00112233.css",
  )
  assert_eq(@bundle.hashed_filename("a.b.c", "deadbeef"), "a.b.deadbeef.c")
  assert_eq(@bundle.hashed_filename("LICENSE", "deadbeef"), "LICENSE.deadbeef")
  assert_eq(
    @bundle.hashed_filename("dir.v1/README", "deadbeef"),
    "dir.v1/README.deadbeef",
  )
}

///|
test "default options keep gzip on and skip source maps and dotfiles" {
  let opts = @bundle.default_options
  assert_eq(opts.base_url, "/")
  assert_eq(opts.gzip, true)
  assert_eq(opts.include_globs, ["**"])
  assert_eq(opts.ignore_globs, ["**/*.map", "**/.*"])
}

///|
test "build_bundle hashes, emits gzip and filters by globs" {
  let js = @bundle.Asset::new(
    "assets/main.js",
    @bundle.encode_utf8("export const app = 'moonvite';\n"),
    mime="application/javascript",
  )
  assert_eq(js.mime, "application/javascript")
  assert_eq(@bundle.Asset::new("x", b"").mime, "application/octet-stream")
  let out = @bundle.build_bundle([js])
  assert_eq(out.files.length(), 1)
  assert_eq(out.files[0].path, "assets/main.bf963f72.js")
  assert_eq(out.files[0].gzip_content.map(fn(b) { b.length() }), Some(51))
  let entry = out.manifest.entries.get("assets/main.js").unwrap()
  assert_eq(entry.source, "assets/main.js")
  assert_eq(entry.file, "assets/main.bf963f72.js")
  assert_eq(entry.crc32_hex, "bf963f72")
  assert_eq(entry.bytes, 31)
  assert_eq(entry.gzip_bytes, Some(51))
  assert_eq(out.manifest.base_url, "/")
  let json = out.manifest.to_json_string()
  assert_true(json.contains("\"base_url\":\"/\""))
  assert_true(json.contains("\"crc32_hex\":\"bf963f72\""))
  assert_true(json.contains("\"gzip_bytes\":51"))
}

///|
test "build_bundle honours include, ignore, gzip and base_url options" {
  let assets = [
    @bundle.Asset::new("src/main.js", @bundle.encode_utf8("main")),
    @bundle.Asset::new("src/main.js.map", @bundle.encode_utf8("map")),
    @bundle.Asset::new(".env", @bundle.encode_utf8("secret")),
    @bundle.Asset::new("styles/site.css", @bundle.encode_utf8("body{}")),
  ]
  let opts : @bundle.BundleOptions = {
    base_url: "/app/",
    include_globs: ["src/**", "styles/**"],
    ignore_globs: ["**/*.map", "**/.*"],
    gzip: false,
  }
  let out = @bundle.build_bundle(assets, options=opts)
  assert_eq(out.files.length(), 2)
  assert_eq(out.manifest.base_url, "/app/")
  assert_eq(out.manifest.entries.get("src/main.js").unwrap().gzip_bytes, None)
  assert_eq(out.manifest.entries.get("src/main.js.map"), None)
  assert_eq(out.manifest.entries.get(".env"), None)
  assert_eq(
    out.manifest.entries.get("styles/site.css").unwrap().file,
    "styles/site.e2877159.css",
  )
}

///|
test "build_bundle refuses an empty asset list" {
  let mut message = ""
  let out = @bundle.build_bundle([]) catch {
    @bundle.Refused::Empty(m) => {
      message = m
      { files: [], manifest: { base_url: "/", entries: Map([]), }, }
    }
    @bundle.Refused::Glob(m) => {
      message = m
      { files: [], manifest: { base_url: "/", entries: Map([]), }, }
    }
    @bundle.Refused::Template(m) => {
      message = m
      { files: [], manifest: { base_url: "/", entries: Map([]), }, }
    }
  }
  let _ = out
  assert_true(message.contains("at least one asset"))
}

///|
test "rewrite_html maps asset keys through the manifest base url" {
  let out = @bundle.build_bundle([
    @bundle.Asset::new("main.js", @bundle.encode_utf8("console.log(1)\n")),
  ])
  let html = @bundle.rewrite_html(
    "<script src=\"{{ assets['main.js'] }}\"></script>",
    { base_url: "/app/", entries: out.manifest.entries, },
  )
  let hex = @bundle.crc32_hex(@bundle.encode_utf8("console.log(1)\n"))
  assert_eq(html, "<script src=\"/app/main.\{hex}.js\"></script>")
}
