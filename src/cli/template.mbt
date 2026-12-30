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
  /// Analytics dashboard application on `moondash`.
  Dash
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
    Dash => "dash"
    Game2d => "game-2d"
    Game3d => "game-3d"
    Blank => "blank"
    Custom(spec) => spec.slug
  }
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
    Dash => "fn main {\n  println(\"moondash app ready\")\n}\n"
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
