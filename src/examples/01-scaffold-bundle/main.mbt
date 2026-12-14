///|
fn main {
  let cfg = @moonvite.ProjectConfig::new("demo-app", template=Etui)
  let files = try! @moonvite.scaffold_project(cfg)
  let js = @moonvite.encode_utf8("export const app = 'moonvite';\n")
  let bundle = try! @moonvite.build_bundle([
    @moonvite.Asset::new("main.js", js, mime="application/javascript"),
  ])
  let entry = bundle.manifest.entries.get("main.js").unwrap()
  println(
    "01-scaffold-bundle OK: files=\{files.length()}, hashed=\{entry.file}, gzip=\{entry.gzip_bytes.unwrap_or(0)}",
  )
}
