///|
/// Declarative `mooncli` specification for `moonvite`/`mvite`/`mvt` with the
/// `new`, `dev`, `build`, `preview`, and `analyze` subcommands.
pub fn cli_spec(bin_name~ : String = "mvite") -> @mooncli.Spec {
  @mooncli.Spec::of(
    bin_name,
    version=pkg_version,
    about="MoonBit multi-target frontend and game scaffold, HMR dev server, and bundler.",
    subcommands=[
      @mooncli.Spec::of(
        "new",
        about="Create a new MoonBit frontend or game project",
        positionals=[
          @mooncli.ArgSpec::of("name", about="Project directory", required=true),
        ],
        options=[
          @mooncli.OptSpec::of(
            "template",
            long="template",
            about="Template slug (etui, egui, egui-canvas, egui-html, dash, game, game-2d, game-3d, blank)",
          ),
          @mooncli.OptSpec::of(
            "target",
            long="target",
            about="Build target (js, wasm, wasm-gc, native)",
          ),
        ],
      ),
      @mooncli.Spec::of("dev", about="Start incremental HMR dev server", options=[
        @mooncli.OptSpec::of("port", long="port", about="Dev server port"),
        @mooncli.OptSpec::of("target", long="target", about="Build target"),
      ]),
      @mooncli.Spec::of(
        "build",
        about="Build content-hashed production bundle",
        options=[
          @mooncli.OptSpec::of("base", long="base", about="Public base URL"),
          @mooncli.OptSpec::of("target", long="target", about="Build target"),
        ],
      ),
      @mooncli.Spec::of("preview", about="Preview built bundle"),
      @mooncli.Spec::of(
        "analyze",
        about="Analyze bundle byte sizes and enforce budgets",
        flags=[
          @mooncli.FlagSpec::of(
            "enforce",
            long="enforce",
            about="Fail if budgets are exceeded",
          ),
        ],
      ),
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
    @mooncli.Outcome::Complete(cands) => cands.map(fn(c) { c.value }).join("\n")
    @mooncli.Outcome::Run(res) =>
      match res.subcommand() {
        Some((cmd, _)) => "\{bin_name} \{cmd} ready"
        None => spec.help()
      }
  }
}

///|
/// Executes `cli_spec` against a virtual or host filesystem. For `new`, this
/// writes the scaffolded files directly under `<name>/`.
pub fn run_cli_with_fs(
  argv : ArrayView[String],
  fs : &@vfs.Fs,
  bin_name~ : String = "mvite",
) -> String raise Refused {
  let spec = cli_spec(bin_name~)
  match (spec.parse(argv) catch { e => return Show::to_string(e) }) {
    @mooncli.Outcome::Help(txt) => txt
    @mooncli.Outcome::Version(v) => v
    @mooncli.Outcome::Complete(cands) => cands.map(fn(c) { c.value }).join("\n")
    @mooncli.Outcome::Run(res) =>
      match res.subcommand() {
        Some(("new", sub)) => {
          let name = match sub.get_string("name") {
            Some(n) => n
            None => raise Refused::Config("missing project name")
          }
          let tpl = match sub.get_string("template") {
            Some(s) => parse_template(s, [])
            None => Etui
          }
          let tgt = match sub.get_string("target") {
            Some(s) => parse_target(s)
            None => Js
          }
          let cfg = ProjectConfig::new(name, template=tpl, target=tgt)
          let files = scaffold_project(cfg)
          for f in files {
            let full = "\{name}/\{f.path}"
            fs.write(full, @utf8.encode(f.content)) catch {
              _ => raise Refused::Config("failed to write \{full}")
            }
          }
          "\{bin_name} new \{name}: wrote \{files.length()} files (\{tpl.as_str()}, \{tgt.as_str()})"
        }
        Some((cmd, _)) => "\{bin_name} \{cmd} ready"
        None => spec.help()
      }
  }
}
