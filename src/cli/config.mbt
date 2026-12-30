///|
/// Package version synchronized with `moon.mod`.
pub let pkg_version : String = "0.2.3"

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
/// Reverse proxy configuration section parsed from `[proxy]` in `mvite.toml`.
#derive(Eq, @debug.Debug)
pub(all) struct ProxyEntry {
  /// Incoming request path prefix (for example `/api`).
  prefix : String
  /// Upstream server URL (defaults to `http://127.0.0.1:12000`).
  target : String
  /// Optional replacement prefix when forwarding upstream.
  rewrite_prefix : String?
}

///|
/// Constructs a proxy configuration entry targeting the given upstream.
pub fn ProxyEntry::new(
  prefix : String,
  target~ : String = "http://127.0.0.1:12000",
  rewrite_prefix~ : String? = None,
) -> ProxyEntry {
  { prefix, target, rewrite_prefix, }
}

///|
/// Byte budget section parsed from `[budget]` in `mvite.toml`.
#derive(Eq, @debug.Debug)
pub(all) struct BudgetSpec {
  /// Maximum raw bytes allowed for a single entry asset.
  max_entry_bytes : Int32
  /// Maximum gzip bytes allowed for any `.wasm` asset.
  max_wasm_gzip_bytes : Int32
  /// Maximum total raw bytes across the emitted bundle.
  max_total_bytes : Int32
}

///|
/// Default byte budgets for production builds.
pub fn BudgetSpec::default() -> BudgetSpec {
  {
    max_entry_bytes: 512 * 1024,
    max_wasm_gzip_bytes: 1024 * 1024,
    max_total_bytes: 4 * 1024 * 1024,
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
  /// Reverse proxy rules forwarded to the backend during `mvite dev`.
  proxies : Array[ProxyEntry]
  /// Optional production size budget policy.
  budget : BudgetSpec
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
  proxies~ : Array[ProxyEntry] = [],
  budget~ : BudgetSpec = BudgetSpec::default(),
) -> ProjectConfig {
  { name, template, target, moon_range, port, base_url, proxies, budget, }
}

///|
/// Applies three-layer precedence (`preset < file_cfg < CLI overrides`) to
/// produce a deterministic resolved `ProjectConfig`.
pub fn ProjectConfig::resolve(
  preset : ProjectConfig,
  file_cfg~ : ProjectConfig? = None,
  target_override~ : Target? = None,
  port_override~ : Int32? = None,
  base_url_override~ : String? = None,
) -> ProjectConfig {
  let base = match file_cfg {
    Some(cfg) => cfg
    None => preset
  }
  let target = match target_override {
    Some(t) => t
    None => base.target
  }
  let port = match port_override {
    Some(p) => p
    None => base.port
  }
  let base_url = match base_url_override {
    Some(u) => u
    None => base.base_url
  }
  { ..base, target, port, base_url, }
}

///|
fn parse_template(
  s : String,
  custom_templates : ArrayView[TemplateSpec],
) -> TemplateKind raise Refused {
  match s {
    "etui" => Etui
    "egui" | "egui-canvas" => EguiCanvas
    "egui-html" => EguiHtml
    "dash" => Dash
    "game" | "game-2d" => Game2d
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
  let proxies : Array[ProxyEntry] = []
  match m.get("proxy") {
    Some(Object(pm)) =>
      for prefix, val in pm {
        match val {
          String(target) => proxies.push(ProxyEntry::new(prefix, target~))
          Object(rule) => {
            let target = match rule.get("target") {
              Some(String(t)) => t
              _ => "http://127.0.0.1:12000"
            }
            let rewrite_prefix = match rule.get("rewrite_prefix") {
              Some(String(rw)) => Some(rw)
              _ => None
            }
            proxies.push(ProxyEntry::new(prefix, target~, rewrite_prefix~))
          }
          _ => ()
        }
      }
    _ => ()
  }
  let defaults = BudgetSpec::default()
  let budget = match m.get("budget") {
    Some(Object(bm)) => {
      let max_entry_bytes = match bm.get("max_entry_bytes") {
        Some(Number(n, ..)) => n.to_int()
        _ => defaults.max_entry_bytes
      }
      let max_wasm_gzip_bytes = match bm.get("max_wasm_gzip_bytes") {
        Some(Number(n, ..)) => n.to_int()
        _ => defaults.max_wasm_gzip_bytes
      }
      let max_total_bytes = match bm.get("max_total_bytes") {
        Some(Number(n, ..)) => n.to_int()
        _ => defaults.max_total_bytes
      }
      { max_entry_bytes, max_wasm_gzip_bytes, max_total_bytes, }
    }
    _ => defaults
  }
  {
    name,
    template: tpl,
    target: tgt,
    moon_range,
    port,
    base_url,
    proxies,
    budget,
  }
}
