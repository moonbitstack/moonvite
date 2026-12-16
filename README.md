# moonvite

Multi-target (`js`/`wasm`/`wasm-gc`/`native`) frontend scaffold (`mvite`), incremental HMR dev server (`mooncat`/`moonasgi`/`moonhttp`), and content-hashed bundler (`moonzip`/`moonglob`/`moonpug`) for MoonBit.

## Packages

| Package | Responsibility |
| :---: | :--- |
| `cli` | `ProjectConfig` (`moonconf` + `moonsver`), `scaffold_project` (`moonpug` HTML/4-state theme/i18n), `mooncli` command spec |
| `dev` | `VitePlugin` trait, `HmrEvent` + RFC 6455 WS framing (`moonhttp/ws`), `snapshot_fs`/`diff_snapshots` (`moonnet/vfs`), `DevServer` (`moonasgi`/`mooncat` + `moonglob.jail_resolve`) |
| `bundle` | Deterministic `crc32` content-hashed assets, `BundleManifest`, optional `gzip` pre-compression, `rewrite_html` |
| `laws` | Formally proved bundler & HMR invariants (`moon prove`) |

## Quick Start

```mbt
test "readme quick start" {
  let cfg = @moonvite.ProjectConfig::new("demo-app", template=Etui)
  let files = @moonvite.scaffold_project(cfg)
  assert_eq(files.length(), 3)
  let js = @moonvite.encode_utf8("export const app = 'moonvite';\n")
  let bundle = @moonvite.build_bundle([@moonvite.Asset::new("main.js", js)])
  assert_eq(bundle.manifest.entries.get("main.js").unwrap().crc32_hex, "bf963f72")
}
```

## Consistency

| Component | Reference | Error |
| :---: | :---: | :---: |
| `crc32_hex` & `gzip` | Python `zlib.crc32` / `gzip` | Exact bit-for-bit |
| `HmrEvent::to_ws_frame` | RFC 6455 unmasked text frame | Exact byte-for-byte |

## Conformance

- ESM import graph, HMR boundary invalidation, and bundle manifest invariants proved in `src/laws` (`moon prove src/laws`) and checked via `scripts/verify_vite_ref.py`.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
