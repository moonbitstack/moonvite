///|
test "project config defaults and enum labels" {
  let cfg = @cli.ProjectConfig::new("demo")
  assert_eq(cfg.name, "demo")
  assert_eq(cfg.template, @cli.TemplateKind::Etui)
  assert_eq(cfg.target, @cli.Target::Js)
  assert_eq(cfg.moon_range, ">=0.1.0")
  assert_eq(cfg.port, 5173)
  assert_eq(cfg.base_url, "/")
  assert_eq(@cli.TemplateKind::Etui.as_str(), "etui")
  assert_eq(@cli.TemplateKind::EguiCanvas.as_str(), "egui-canvas")
  assert_eq(@cli.TemplateKind::EguiHtml.as_str(), "egui-html")
  assert_eq(@cli.TemplateKind::Blank.as_str(), "blank")
  assert_eq(@cli.Target::Js.as_str(), "js")
  assert_eq(@cli.Target::Wasm.as_str(), "wasm")
  assert_eq(@cli.Target::WasmGc.as_str(), "wasm-gc")
  assert_eq(@cli.Target::Native.as_str(), "native")
}

///|
fn parse_error_of(toml : String) -> String {
  let mut message = ""
  let fallback = @cli.ProjectConfig::new("fallback")
  let cfg = @cli.ProjectConfig::parse_toml(toml) catch {
    e => {
      message = Show::to_string(e)
      fallback
    }
  }
  let _ = cfg
  message
}

///|
test "toml config parses every field and defaults absent ones" {
  let toml =
    #|name = "my-ui"
    #|template = "egui-html"
    #|target = "wasm-gc"
    #|moon_range = ">=0.1.0"
    #|port = 3000
    #|base_url = "/app/"
    #|
  let cfg = @cli.ProjectConfig::parse_toml(toml)
  assert_eq(cfg.name, "my-ui")
  assert_eq(cfg.template, @cli.TemplateKind::EguiHtml)
  assert_eq(cfg.target, @cli.Target::WasmGc)
  assert_eq(cfg.moon_range, ">=0.1.0")
  assert_eq(cfg.port, 3000)
  assert_eq(cfg.base_url, "/app/")
  let minimal = @cli.ProjectConfig::parse_toml("name = \"plain\"\n")
  assert_eq(minimal.name, "plain")
  assert_eq(minimal.template, @cli.TemplateKind::Etui)
  assert_eq(minimal.target, @cli.Target::Js)
  assert_eq(minimal.moon_range, ">=0.1.0")
  assert_eq(minimal.port, 5173)
  assert_eq(minimal.base_url, "/")
}

///|
test "toml config refuses bad names, templates, targets and versions" {
  assert_eq(
    parse_error_of("port = 3000\n"),
    "Refused::Config(missing project name)",
  )
  assert_true(
    parse_error_of("name = \"x\"\ntemplate = \"nope\"\n").contains(
      "unknown template: nope",
    ),
  )
  assert_true(
    parse_error_of("name = \"x\"\ntarget = \"riscv\"\n").contains(
      "unknown target: riscv",
    ),
  )
  assert_true(
    parse_error_of("name = \"x\"\nmoon_range = \">=0.9.0\"\n").contains(
      "does not satisfy >=0.9.0",
    ),
  )
  assert_true(
    parse_error_of("name = \"x\"\ntemplate = [\n").contains("Refused::Config"),
  )
  let modern = @cli.ProjectConfig::parse_toml(
    "name = \"x\"\nmoon_range = \">=0.8.0\"\n",
    moon_version="0.9.0",
  )
  assert_eq(modern.name, "x")
}

///|
test "scaffold emits three files for all four templates" {
  let cases : Array[(@cli.TemplateKind, String, String)] = [
    (@cli.TemplateKind::Etui, "moonetui app ready", "etui"),
    (@cli.TemplateKind::EguiCanvas, "moonegui canvas app ready", "egui-canvas"),
    (@cli.TemplateKind::EguiHtml, "moonegui html app ready", "egui-html"),
    (@cli.TemplateKind::Blank, "moonvite app ready", "blank"),
  ]
  for c in cases {
    let cfg = @cli.ProjectConfig::new(
      "demo-app",
      template=c.0,
      target=@cli.Target::Native,
      base_url="/play/",
    )
    let files = @cli.scaffold_project(cfg)
    assert_eq(files.length(), 3)
    assert_eq(files[0].path, "moon.mod")
    assert_eq(files[1].path, "index.html")
    assert_eq(files[2].path, "src/main.mbt")
    assert_true(files[0].content.contains("name = \"demo-app\""))
    assert_true(files[1].content.contains("data-template=\"\{c.2}\""))
    assert_true(files[1].content.contains("src=\"/play/main.js\""))
    assert_true(files[1].content.contains("mvite-theme"))
    assert_true(files[1].content.contains("scheduled"))
    assert_true(files[1].content.contains("prefers-color-scheme"))
    assert_true(files[2].content.contains(c.1))
  }
}

///|
test "cli spec exposes the four mvite commands" {
  let help = @cli.cli_spec().help()
  assert_true(help.contains("mvite"))
  assert_true(help.contains("new"))
  assert_true(help.contains("dev"))
  assert_true(help.contains("build"))
  assert_true(help.contains("preview"))
}
