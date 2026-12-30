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
  assert_eq(@cli.TemplateKind::Dash.as_str(), "dash")
  assert_eq(@cli.TemplateKind::Game2d.as_str(), "game-2d")
  assert_eq(@cli.TemplateKind::Game3d.as_str(), "game-3d")
  assert_eq(@cli.TemplateKind::Blank.as_str(), "blank")
  let custom = @cli.TemplateSpec::new("arcade", "fn main {}\n")
  assert_eq(@cli.TemplateKind::Custom(custom).as_str(), "arcade")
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
test "scaffold emits three files for built-in templates and extra files for custom" {
  let cases : Array[(@cli.TemplateKind, String, String)] = [
    (@cli.TemplateKind::Etui, "moonetui app ready", "etui"),
    (@cli.TemplateKind::EguiCanvas, "moonegui canvas app ready", "egui-canvas"),
    (@cli.TemplateKind::EguiHtml, "moonegui html app ready", "egui-html"),
    (@cli.TemplateKind::Game2d, "moongame 2d app ready", "game-2d"),
    (@cli.TemplateKind::Game3d, "moongame 3d app ready", "game-3d"),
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
    assert_true(files[1].content.contains("mvite:asset-update"))
    assert_true(files[2].content.contains(c.1))
  }
  let custom = @cli.TemplateSpec::new(
    "roguelike",
    "fn main {\n  println(\"custom roguelike\")\n}\n",
    extra_files=[{ path: "assets/map.json", content: "{}", }],
  )
  let cfg = @cli.ProjectConfig::parse_toml(
    "name = \"rl\"\ntemplate = \"roguelike\"\n",
    custom_templates=[custom],
  )
  assert_eq(cfg.template, @cli.TemplateKind::Custom(custom))
  let files = @cli.scaffold_project(cfg)
  assert_eq(files.length(), 4)
  assert_eq(files[3].path, "assets/map.json")
  assert_eq(files[3].content, "{}")
  assert_true(files[1].content.contains("data-template=\"roguelike\""))
  assert_true(files[2].content.contains("custom roguelike"))
}

///|
test "cli spec and run_cli support moonvite, mvite and mvt binary names" {
  let help = @cli.cli_spec().help()
  assert_true(help.contains("mvite"))
  assert_true(help.contains("new"))
  assert_true(help.contains("dev"))
  assert_true(help.contains("build"))
  assert_true(help.contains("preview"))
  assert_true(
    @cli.run_cli(["--help"], bin_name="moonvite").contains("moonvite"),
  )
  assert_eq(@cli.run_cli(["--version"], bin_name="mvt"), "0.3.0")
  assert_eq(@cli.run_cli(["dev"], bin_name="mvt"), "mvt dev ready")
  assert_eq(@cli.run_cli(["analyze"], bin_name="mvite"), "mvite analyze ready")
  assert_eq(
    @cli.run_cli(["new", "demo"], bin_name="moonvite"),
    "moonvite new ready",
  )
  assert_true(@cli.run_cli([], bin_name="mvite").contains("mvite"))
}

///|
test "config resolve enforces preset < file < cli precedence and proxy/budget parsing" {
  let preset = @cli.ProjectConfig::new("app")
  let toml =
    #|name = "app"
    #|template = "dash"
    #|target = "wasm"
    #|port = 4000
    #|base_url = "/v1/"
    #|
    #|[proxy]
    #|"/api" = "http://127.0.0.1:12000"
    #|
    #|[budget]
    #|max_entry_bytes = 65536
    #|
  let file_cfg = @cli.ProjectConfig::parse_toml(toml)
  assert_eq(file_cfg.template, @cli.TemplateKind::Dash)
  assert_eq(file_cfg.proxies.length(), 1)
  assert_eq(file_cfg.proxies[0].prefix, "/api")
  assert_eq(file_cfg.proxies[0].target, "http://127.0.0.1:12000")
  assert_eq(file_cfg.budget.max_entry_bytes, 65536)
  let resolved = @cli.ProjectConfig::resolve(
    preset,
    file_cfg=Some(file_cfg),
    target_override=Some(@cli.Target::WasmGc),
    port_override=Some(5180),
  )
  assert_eq(resolved.target, @cli.Target::WasmGc)
  assert_eq(resolved.port, 5180)
  assert_eq(resolved.base_url, "/v1/")
}

///|
test "run_cli_with_fs writes scaffold files into MemFs" {
  let fs = @vfs.MemFs::new()
  let msg = @cli.run_cli_with_fs(
    ["new", "demo", "--template", "dash", "--target", "js"],
    fs,
    bin_name="mvite",
  )
  assert_true(msg.contains("wrote 3 files"))
  assert_true(fs.exists("demo/moon.mod"))
  assert_true(fs.exists("demo/index.html"))
  assert_true(fs.exists("demo/src/main.mbt"))
}
