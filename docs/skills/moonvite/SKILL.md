---
name: moonvite
description: "Multi-target MoonBit frontend loop: scaffold mvite projects, parse mvite.toml, build content-hashed bundles, serve a jailed HMR dev server, and encode RFC 6455 HMR frames."
---

# moonvite

Use `moonbitstack/moonvite` when a MoonBit project needs a frontend shell, a `mvite.toml` configuration, deterministic content-hashed assets, file fingerprinting, a jailed static dev server with plugins, or HMR WebSocket frames. All packages compile on `js`, `wasm`, `wasm-gc` and `native`.

## Install and import

```text
moon add moonbitstack/moonvite
```

```mbt
import {
  "moonbitstack/moonvite",
}
```

The facade exposes `ProjectConfig`, `TemplateSpec`, `TemplateKind`, `scaffold_project`, `cli_spec`, `run_cli`, `Asset`, `build_bundle`, `rewrite_html`, `default_options`, `crc32_hex`, `hashed_filename`, `encode_utf8`, `snapshot_fs`, `diff_snapshots`, `classify_asset_kind`, `DevServer`, `VitePlugin`, `HmrEvent` and `decode_ws_frame`.

## Scaffold a project

```mbt
test "skill scaffold" {
  let cfg = @moonvite.ProjectConfig::new(
    "my-ui",
    template=EguiHtml,
    target=WasmGc,
    base_url="/app/",
  )
  let files = try! @moonvite.scaffold_project(cfg)
  assert_eq(files.length(), 3)
  assert_eq(files[0].path, "moon.mod")
  assert_eq(files[1].path, "index.html")
  assert_eq(files[2].path, "src/main.mbt")
  assert_true(files[1].content.contains("data-template=\"egui-html\""))
}
```

Built-in templates are `etui`, `egui-canvas`, `egui-html`, `game-2d`, `game-3d` and `blank`; custom templates can be registered as `Custom(TemplateSpec)` and passed via `custom_templates`. The CLI binaries `moonvite`, `mvite` and `mvt` (`src/cmd/{moonvite,mvite,mvt}`) all delegate to `run_cli`. Read a config file with `ProjectConfig::parse_toml(text, moon_version~=..., custom_templates~=...)`; it raises `Refused` for unknown templates or targets, malformed TOML, missing `name`, or a version outside `moon_range`.

## Bundle with content hashes

```mbt
test "skill bundle" {
  let data = @moonvite.encode_utf8("export const app = 'moonvite';\n")
  let out = try! @moonvite.build_bundle([
    @moonvite.Asset::new("app.js", data, mime="application/javascript"),
  ])
  let entry = out.manifest.entries.get("app.js").unwrap()
  assert_eq(entry.file, "app.bf963f72.js")
  assert_eq(entry.crc32_hex, "bf963f72")
  assert_eq(entry.gzip_bytes, Some(51))
}
```

## HMR frames

```mbt
test "skill hmr" {
  let event = @moonvite.HmrEvent::FullReload(version=2)
  assert_eq(event.to_json_string(), "{\"type\":\"full-reload\",\"version\":2}")
  let frame = event.to_ws_frame()
  let decoded = @moonvite.decode_ws_frame(frame[:]).unwrap()
  assert_eq(decoded.0, "{\"type\":\"full-reload\",\"version\":2}")
}
```

## Rules that bite

- `build_bundle` raises `Refused::Empty` on an empty asset list and returns the original asset path as the manifest key; the hashed name lives in `ManifestEntry::file`.
- Default options skip `**/*.map` and `**/.*`; pass a custom `BundleOptions` record to change `base_url`, `include_globs`, `ignore_globs` or `gzip`.
- `rewrite_html` only knows the `assets` map from the manifest; use the original source path as the key, for example `{{ assets['main.js'] }}`.
- `decode_ws_frame` returns `None` for an incomplete frame and raises `Refused::WsError` for malformed UTF-8; check for `None` before assuming a frame arrived.
- `DevServer::handle_request` is synchronous. Attach plugins with `plugins=[MyPlugin::{ }]`; `resolve_id` runs before path jailing, `transform` only runs for UTF-8 text files.
- `snapshot_fs` fingerprints directory entries, not recursive children; run it on the directory that holds the files you want to watch.
- `HmrEvent` JSON field names are fixed (`type`, `version`, `path`, `kind`, `crc32`, `message`) with five variants (`Connected`, `FullReload`, `ModuleUpdate`, `AssetUpdate`, `BuildError`). `to_ws_frame` emits an unmasked server frame; use `client~=true` with `decode_ws_frame` for masked client frames. `classify_asset_kind` maps texture, model, audio, shader and `.scene.json` paths to asset HMR kinds.
