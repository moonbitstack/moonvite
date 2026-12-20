///|
/// Error raised when project configuration, MoonBit version constraints, or
/// scaffold templates are invalid.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  /// The TOML document is malformed or missing required fields.
  Config(String)
  /// The toolchain version does not satisfy `moon_range`, or the range is
  /// itself invalid.
  Version(String)
  /// A template failed to render through `moonpug`.
  Template(String)
}

///|
/// Formats the error variants as `Refused::Variant(message)` text.
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Config(m) => logger.write_string("Refused::Config(\{m})")
    Version(m) => logger.write_string("Refused::Version(\{m})")
    Template(m) => logger.write_string("Refused::Template(\{m})")
  }
}

///|
/// User-defined project template registered for `ProjectConfig::parse_toml`
/// and `scaffold_project`.
#derive(Eq, @debug.Debug)
pub(all) struct TemplateSpec {
  /// Unique lowercase slug matched in `mvite.toml` and `data-template`.
  slug : String
  /// Contents written to `src/main.mbt`.
  main_mbt : String
  /// Additional relative files emitted after `src/main.mbt`.
  extra_files : Array[ScaffoldFile]
}

///|
/// Builds a custom template specification with optional extra files.
pub fn TemplateSpec::new(
  slug : String,
  main_mbt : String,
  extra_files~ : Array[ScaffoldFile] = [],
) -> TemplateSpec {
  { slug, main_mbt, extra_files, }
}

///|
/// Built-in and custom project templates rendered by `scaffold_project`.
#derive(Eq, @debug.Debug)
pub(all) enum TemplateKind {
  /// Terminal UI application on `moonetui`.
  Etui
  /// Canvas application on `moonegui`.
  EguiCanvas
  /// DOM application on `moonegui`.
  EguiHtml
  /// 2D game application on `moongame`.
  Game2d
  /// 3D game application on `moongame` and `moon3d`.
  Game3d
  /// Empty project with a single greeting entry point.
  Blank
  /// User-registered custom template specification.
  Custom(TemplateSpec)
}

///|
/// Lowercase template slug used in manifests and generated HTML.
pub fn TemplateKind::as_str(self : TemplateKind) -> String {
  match self {
    Etui => "etui"
    EguiCanvas => "egui-canvas"
    EguiHtml => "egui-html"
    Game2d => "game-2d"
    Game3d => "game-3d"
    Blank => "blank"
    Custom(spec) => spec.slug
  }
}

///|
/// MoonBit compilation target configured for the project.
#derive(Eq, @debug.Debug)
pub(all) enum Target {
  /// JavaScript backend.
  Js
  /// Linear-memory WebAssembly backend.
  Wasm
  /// Garbage-collected WebAssembly backend.
  WasmGc
  /// Native backend.
  Native
}

///|
/// Lowercase target name matching `moon` target flags.
pub fn Target::as_str(self : Target) -> String {
  match self {
    Js => "js"
    Wasm => "wasm"
    WasmGc => "wasm-gc"
    Native => "native"
  }
}

///|
/// Project settings read from `mvite.toml` or built programmatically.
#derive(Eq, @debug.Debug)
pub(all) struct ProjectConfig {
  /// Project name written into `moon.mod` and the page title.
  name : String
  /// Template used for the generated entry point and HTML shell.
  template : TemplateKind
  /// Compilation target recorded in the config.
  target : Target
  /// SemVer range the local MoonBit toolchain must satisfy.
  moon_range : String
  /// Dev server port; defaults to 5173.
  port : Int32
  /// Public base URL used for generated asset references.
  base_url : String
}

///|
/// Builds a configuration with per-field defaults.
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
fn parse_template(
  s : String,
  custom_templates : ArrayView[TemplateSpec],
) -> TemplateKind raise Refused {
  match s {
    "etui" => Etui
    "egui-canvas" => EguiCanvas
    "egui-html" => EguiHtml
    "game-2d" => Game2d
    "game-3d" => Game3d
    "blank" => Blank
    _ => {
      for spec in custom_templates {
        if spec.slug == s {
          return Custom(spec)
        }
      }
      raise Refused::Config("unknown template: \{s}")
    }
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
/// Parses a `mvite.toml` document through `moonconf` and checks the local
/// toolchain version against `moon_range` through `moonsver`.
/// Supply `custom_templates` to resolve non-built-in template slugs.
pub fn ProjectConfig::parse_toml(
  toml_str : String,
  moon_version~ : String = "0.8.0",
  custom_templates~ : ArrayView[TemplateSpec] = [],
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
    Some(String(s)) => parse_template(s, custom_templates)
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
/// A generated file: its relative path and full text contents.
#derive(Eq, @debug.Debug)
pub(all) struct ScaffoldFile {
  /// Path relative to the new project root.
  path : String
  /// Complete file contents.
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
  #|        try {
  #|          var msg = JSON.parse(ev.data);
  #|          if (msg.type === 'full-reload') location.reload();
  #|          else if (msg.type === 'asset-update') window.dispatchEvent(new CustomEvent('mvite:asset-update', { detail: msg }));
  #|        } catch (_) {}
  #|      };
  #|    }
  #|  </script>
  #|</body>
  #|</html>
  #|

///|
/// Generates `moon.mod`, `index.html` (rendered through `moonpug`), and
/// `src/main.mbt` for the selected template.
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
    Game2d => "fn main {\n  println(\"moongame 2d app ready\")\n}\n"
    Game3d => "fn main {\n  println(\"moongame 3d app ready\")\n}\n"
    Blank => "fn main {\n  println(\"moonvite app ready\")\n}\n"
    Custom(spec) => spec.main_mbt
  }
  let files : Array[ScaffoldFile] = [
    { path: "moon.mod", content: mod_str, },
    { path: "index.html", content: html, },
    { path: "src/main.mbt", content: main_mbt, },
  ]
  match cfg.template {
    Custom(spec) =>
      for extra in spec.extra_files {
        files.push(extra)
      }
    _ => ()
  }
  files
}

///|
/// Declarative `mooncli` specification for `moonvite`/`mvite`/`mvt` with the
/// `new`, `dev`, `build`, and `preview` subcommands.
pub fn cli_spec(bin_name~ : String = "mvite") -> @mooncli.Spec {
  @mooncli.Spec::of(
    bin_name,
    version="0.0.1",
    about="MoonBit multi-target frontend and game scaffold, HMR dev server, and bundler.",
    subcommands=[
      @mooncli.Spec::of(
        "new",
        about="Create a new MoonBit frontend or game project",
        positionals=[
          @mooncli.ArgSpec::of("name", about="Project directory", required=true),
        ],
      ),
      @mooncli.Spec::of("dev", about="Start incremental HMR dev server"),
      @mooncli.Spec::of("build", about="Build content-hashed production bundle"),
      @mooncli.Spec::of("preview", about="Preview built bundle"),
    ],
  )
}

///|
/// Parses `argv` against `cli_spec(bin_name~)` and returns the formatted
/// output line or help/version text.
pub fn run_cli(
  argv : ArrayView[String],
  bin_name~ : String = "mvite",
) -> String {
  let spec = cli_spec(bin_name~)
  match (spec.parse(argv) catch { e => return Show::to_string(e) }) {
    @mooncli.Outcome::Help(txt) => txt
    @mooncli.Outcome::Version(v) => v
    @mooncli.Outcome::Run(res) =>
      match res.subcommand() {
        Some((cmd, _)) => "\{bin_name} \{cmd} ready"
        None => spec.help()
      }
  }
}
