---
name: moonvite
description: Multi-target frontend scaffold (mvite), incremental HMR dev server, and content-hashed bundler for MoonBit.
---

# moonvite

Use `moonbitstack/moonvite` to scaffold `moonegui`/`moonetui` web projects, serve them with HMR over `moonasgi`/`mooncat`, and emit content-hashed bundles.

```mbt
test "skill bundle" {
  let data = @moonvite.encode_utf8("export const app = 'moonvite';\n")
  let out = @moonvite.build_bundle([@moonvite.Asset::new("app.js", data)])
  assert_eq(out.manifest.entries.get("app.js").unwrap().file, "app.bf963f72.js")
}
```
