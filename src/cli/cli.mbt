///|
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Config(String)
  Version(String)
  Template(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Config(m) => logger.write_string("Refused::Config(\{m})")
    Version(m) => logger.write_string("Refused::Version(\{m})")
    Template(m) => logger.write_string("Refused::Template(\{m})")
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum TemplateKind {
  Etui
  EguiCanvas
  EguiHtml
  Blank
}

///|
pub fn TemplateKind::as_str(self : TemplateKind) -> String {
  match self {
    Etui => "etui"
    EguiCanvas => "egui-canvas"
    EguiHtml => "egui-html"
    Blank => "blank"
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Target {
  Js
  Wasm
  WasmGc
  Native
}

///|
pub fn Target::as_str(self : Target) -> String {
  match self {
    Js => "js"
    Wasm => "wasm"
    WasmGc => "wasm-gc"
    Native => "native"
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct ProjectConfig {
  name : String
  template : TemplateKind
  target : Target
  moon_range : String
  port : Int32
  base_url : String
}

///|
pub fn ProjectConfig::new(
  name : String,
  template~ : TemplateKind = Etui,
  target~ : Target = Js,
  moon_range~ : String = ">=0.1.0",
  port~ : Int32 = 5173,
  base_url~ : String = "/",
) -> ProjectConfig {
  { name, template, target, moon_range, port, base_url, }
}

///|
fn parse_template(s : String) -> TemplateKind raise Refused {
  match s {
    "etui" => Etui
    "egui-canvas" => EguiCanvas
    "egui-html" => EguiHtml
    "blank" => Blank
    _ => raise Refused::Config("unknown template: \{s}")
  }
}

///|
fn parse_target(s : String) -> Target raise Refused {
  match s {
    "js" => Js
    "wasm" => Wasm
    "wasm-gc" => WasmGc
    "native" => Native
    _ => raise Refused::Config("unknown target: \{s}")
  }
}

///|
pub fn ProjectConfig::parse_toml(
  toml_str : String,
  moon_version~ : String = "0.8.0",
) -> ProjectConfig raise Refused {
  let node = @moonconf.of_toml(toml_str, source="mvite.toml") catch {
    e => raise Refused::Config(Show::to_string(e))
  }
  let j = @moonconf.native(node)
  guard j is Object(m) else { raise Refused::Config("expected object root") }
  let name = match m.get("name") {
    Some(String(s)) => s
    _ => raise Refused::Config("missing project name")
  }
  let tpl = match m.get("template") {
    Some(String(s)) => parse_template(s)
    _ => Etui
  }
  let tgt = match m.get("target") {
    Some(String(s)) => parse_target(s)
    _ => Js
  }
  let moon_range = match m.get("moon_range") {
    Some(String(s)) => s
    _ => ">=0.1.0"
  }
  let ok = @moonsver.satisfies(moon_version, moon_range) catch {
    e => raise Refused::Version(Show::to_string(e))
  }
  if !ok {
    raise Refused::Version(
      "moon version \{moon_version} does not satisfy \{moon_range}",
    )
  }
  let port : Int32 = match m.get("port") {
    Some(Number(n, ..)) => n.to_int()
    _ => 5173
  }
  let base_url = match m.get("base_url") {
    Some(String(s)) => s
    _ => "/"
  }
  { name, template: tpl, target: tgt, moon_range, port, base_url, }
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct ScaffoldFile {
  path : String
  content : String
}

///|
let index_html_template : String =
  #|<!doctype html>
  #|<html lang="en" data-theme="system">
  #|<head>
  #|  <meta charset="utf-8">
  #|  <meta name="viewport" content="width=device-width,initial-scale=1">
  #|  <title>{{ title }}</title>
  #|  <script>
  #|    (function () {
  #|      var t = sessionStorage.getItem('mvite-theme') || 'system';
  #|      if (t === 'scheduled') {
  #|        var h = new Date().getHours();
  #|        t = (h >= 19 || h < 7) ? 'dark' : 'light';
  #|      } else if (t === 'system') {
  #|        t = window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
  #|      }
  #|      document.documentElement.setAttribute('data-theme', t);
  #|      var nav = (navigator.language || 'en').toLowerCase();
  #|      document.documentElement.lang = nav.startsWith('zh') ? 'zh' : 'en';
  #|    })();
  #|  </script>
  #|</head>
  #|<body>
  #|  <div id="app" data-template="{{ template }}"></div>
  #|  <script type="module" src="{{ base_url }}main.js"></script>
  #|  <script>
  #|    if ('WebSocket' in window) {
  #|      var ws = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/__mvite_hmr');
  #|      ws.onmessage = function (ev) {
  #|        try { if (JSON.parse(ev.data).type === 'full-reload') location.reload(); } catch (_) {}
  #|      };
  #|    }
  #|  </script>
  #|</body>
  #|</html>
  #|

///|
pub fn scaffold_project(
  cfg : ProjectConfig,
) -> Array[ScaffoldFile] raise Refused {
  let ctx = @json.Json::object(
    Map([
      ("title", @json.Json::string(cfg.name)),
      ("template", @json.Json::string(cfg.template.as_str())),
      ("base_url", @json.Json::string(cfg.base_url)),
    ]),
  )
  let html = @moonpug.render(index_html_template, ctx) catch {
    e => raise Refused::Template(Show::to_string(e))
  }
  let mod_str = "name = \"\{cfg.name}\"\nversion = \"0.1.0\"\nsource = \"src\"\n"
  let main_mbt = match cfg.template {
    Etui => "fn main {\n  println(\"moonetui app ready\")\n}\n"
    EguiCanvas => "fn main {\n  println(\"moonegui canvas app ready\")\n}\n"
    EguiHtml => "fn main {\n  println(\"moonegui html app ready\")\n}\n"
    Blank => "fn main {\n  println(\"moonvite app ready\")\n}\n"
  }
  [
    { path: "moon.mod", content: mod_str, },
    { path: "index.html", content: html, },
    { path: "src/main.mbt", content: main_mbt, },
  ]
}

///|
pub fn cli_spec() -> @mooncli.Spec {
  @mooncli.Spec::of(
    "mvite",
    version="0.0.1",
    about="MoonBit multi-target frontend scaffold, HMR dev server, and bundler.",
    subcommands=[
      @mooncli.Spec::of("new", about="Create a new MoonBit frontend project", positionals=[
        @mooncli.ArgSpec::of("name", about="Project directory", required=true),
      ]),
      @mooncli.Spec::of("dev", about="Start incremental HMR dev server"),
      @mooncli.Spec::of("build", about="Build content-hashed production bundle"),
      @mooncli.Spec::of("preview", about="Preview built bundle"),
    ],
  )
}
