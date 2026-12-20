<p align="center">
  <img src="docs/assets/logo.svg" width="112" height="112" alt="moonvite logo: a two-tone coral and lime lightning bolt with an ink offset shadow">
</p>

<h1 align="center">moonvite</h1>

<p align="center">A multi-target frontend loop for MoonBit: scaffold a project, watch it rebuild, hash what changed, and push one WebSocket frame.</p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonvite/">Homepage</a> ·
  <a href="https://moonbitstack.github.io/moonvite/guide.html">Guide</a> ·
  <a href="https://moonbitstack.github.io/moonvite/api.html">API reference</a> ·
  <a href="https://mooncakes.io/docs/moonbitstack/moonvite">mooncakes</a> ·
  <a href="https://github.com/moonbitstack/moonvite">GitHub</a>
</p>

`moonvite` is the frontend workflow library for MoonBit. It renders project shells through `moonpug`, reads `mvite.toml` through `moonconf`, validates toolchain ranges through `moonsver`, fingerprints files with CRC-32 from `moonzip`, serves assets behind a jailed `moonnet/vfs` root, and encodes HMR events as RFC 6455 WebSocket frames through `moonhttp/ws`. Every package compiles on `js`, `wasm`, `wasm-gc` and `native`.

## Install

```text
moon add moonbitstack/moonvite
```

The facade re-exports the three core packages, or you can import `moonbitstack/moonvite/cli`, `moonbitstack/moonvite/dev`, `moonbitstack/moonvite/bundle` and `moonbitstack/moonvite/laws` individually.

## Packages

| Package | Responsibility |
| :---: | :--- |
| `moonvite` | Facade re-exporting the CLI, dev and bundle packages |
| `moonvite/cli` | `ProjectConfig` (`mvite.toml` parser), built-in frontend/game & custom `TemplateSpec` scaffolding, `mooncli` spec and `run_cli` |
| `moonvite/dev` | `DevServer` with path jailing, open `VitePlugin` hooks, `snapshot_fs` / `diff_snapshots`, `classify_asset_kind`, `HmrEvent` JSON and WebSocket frames |
| `moonvite/bundle` | `crc32_hex`, content-hashed filenames, deterministic `BundleManifest`, optional gzip pre-compression, `rewrite_html` |
| `moonvite/laws` | Formally proved invariants for hash width, manifest bounds, HMR versions, gzip sizes and path depth |
| `moonvite/cmd/moonvite`, `cmd/mvite`, `cmd/mvt` | Three-tier CLI executable entry points (`new`, `dev`, `build`, `preview`) |

## Quick Start

```mbt
test "readme quick start" {
  let cfg = @moonvite.ProjectConfig::new("demo-app", template=Etui)
  let files = try! @moonvite.scaffold_project(cfg)
  assert_eq(files.length(), 3)
  let js = @moonvite.encode_utf8("export const app = 'moonvite';\n")
  let bundle = try! @moonvite.build_bundle([
    @moonvite.Asset::new("main.js", js),
  ])
  let entry = bundle.manifest.entries.get("main.js").unwrap()
  assert_eq(entry.crc32_hex, "bf963f72")
  assert_eq(entry.file, "main.bf963f72.js")
  assert_eq(entry.gzip_bytes, Some(51))
}
```

## Project Config and Templates

`ProjectConfig::parse_toml` accepts `name`, `template`, `target`, `moon_range`, `port` and `base_url`. Built-in templates are `etui`, `egui-canvas`, `egui-html`, `game-2d`, `game-3d` and `blank`; custom templates can be registered via `TemplateSpec` and passed to `custom_templates`. The generated `index.html` includes a four-state theme boot script (`system`, `light`, `dark`, `scheduled` 07:00–19:00), first-visit language detection and an HMR WebSocket client that reloads on `full-reload` frames and dispatches `mvite:asset-update` custom events on `asset-update` frames.

```mbt
test "readme config" {
  let cfg = @moonvite.ProjectConfig::parse_toml(
    "name = \"my-ui\"\ntemplate = \"egui-html\"\ntarget = \"wasm-gc\"\n",
    moon_version="0.9.0",
  )
  assert_eq(cfg.name, "my-ui")
  assert_eq(cfg.target.as_str(), "wasm-gc")
  let files = try! @moonvite.scaffold_project(cfg)
  assert_true(files[1].content.contains("data-template=\"egui-html\""))
}
```

## Bundling and HTML Rewriting

`build_bundle` hashes every matching asset, inserts the CRC-32 before the extension, optionally pre-compresses with deterministic gzip (mtime 0), and records every file in a `BundleManifest`. `rewrite_html` substitutes `{{ assets['path'] }}` through `moonpug`.

```mbt
test "readme bundle" {
  let out = try! @moonvite.build_bundle([
    @moonvite.Asset::new("main.js", @moonvite.encode_utf8("console.log(1)\n")),
  ])
  let json = out.manifest.to_json_string()
  assert_true(json.contains("\"crc32_hex\":\"71fdee07\""))
  let html = try! @moonvite.rewrite_html(
    "<script src=\"{{ assets['main.js'] }}\"></script>",
    out.manifest,
  )
  assert_eq(html, "<script src=\"/main.71fdee07.js\"></script>")
}
```

## Dev Server, Snapshots and Plugins

`snapshot_fs` hashes a directory through any `moonnet/vfs` filesystem and `diff_snapshots` returns changed, added or removed names. `DevServer` serves the shell, answers `/__mvite_hmr` with a `Connected` event, runs plugins, rejects path traversal with 403 and maps extensions to content types. Implement `VitePlugin` to map request paths and transform text assets.

## HMR Events

`HmrEvent` has five variants: `Connected`, `FullReload`, `ModuleUpdate`, `AssetUpdate` and `BuildError`. `to_json_string` produces compact JSON and `to_ws_frame` wraps it in an unmasked RFC 6455 text frame. `classify_asset_kind` maps texture, model, audio, shader and `.scene.json` paths to asset HMR kinds.

```mbt
test "readme hmr" {
  let event = @moonvite.HmrEvent::ModuleUpdate(path="src/ui.mbt", version=4)
  assert_eq(
    event.to_json_string(),
    "{\"type\":\"update\",\"path\":\"src/ui.mbt\",\"version\":4}",
  )
  let frame = event.to_ws_frame()
  assert_eq(frame.length(), 51)
  let decoded = @moonvite.decode_ws_frame(frame[:]).unwrap()
  assert_eq(decoded.0, event.to_json_string())
}
```

## Reference Parity

| Component | Reference | Result |
| :---: | :---: | :---: |
| `crc32_hex` | Python `zlib.crc32` | Bit-for-bit identical on test vectors |
| gzip pre-compression | Python `gzip.compress(..., mtime=0)` | Deterministic, 51-byte output for the README asset |
| `HmrEvent::to_ws_frame` | RFC 6455 unmasked text frame | Byte-for-byte identical header and payload |

## Conformance

| Suite | Scope | Command |
| :---: | :--- | :--- |
| Four-target unit tests | `cli` templates & CLI, `dev` HMR/plugins/jailing, `bundle` hashing & HTML rewrite, `laws` invariants | `moon test --target all` |
| Reference vectors | CRC-32 (`zlib.crc32`), deterministic gzip (`mtime=0`), RFC 6455 text frame round-trip | Included in `moon test --target all` |
| Docs and snippets | API reference determinism, README/guide snippet compilation, site link/asset checks | `python3 scripts/gen_api.py && python3 scripts/check_snippets.py && python3 scripts/check_site.py` |

## Documentation

- [Homepage](https://moonbitstack.github.io/moonvite/) — the loop, the packages and the four targets
- [Guide](https://moonbitstack.github.io/moonvite/guide.html) — nine runnable steps with actual output
- [API reference](https://moonbitstack.github.io/moonvite/api.html) — generated from every `pkg.generated.mbti` and `///` doc comment
- [Playground](https://moonbitstack.github.io/moonvite/playground.html) — a live multi-target module graph compiled from MoonBit to JavaScript
- [mooncakes](https://mooncakes.io/docs/moonbitstack/moonvite) — package page

## Licence

Apache-2.0. See [LICENSE](LICENSE).
