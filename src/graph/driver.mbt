///|
/// Structured compiler diagnostic surfaced in the HMR error overlay.
#derive(Eq, @debug.Debug)
pub(all) struct BuildDiagnostic {
  /// Source file path reported by the compiler.
  file : String
  /// 1-indexed line number.
  line : Int32
  /// 1-indexed column number.
  column : Int32
  /// Concise diagnostic message.
  message : String
}

///|
/// Compilation request handed to a `CompilerDriver`.
#derive(Eq, @debug.Debug)
pub(all) struct BuildRequest {
  /// Package identifier to compile.
  pkg : String
  /// Target backend string (`js`, `wasm`, `wasm-gc`, or `native`).
  target : String
  /// Whether to compile in release mode.
  release : Bool
}

///|
/// Result returned by a `CompilerDriver` invocation.
#derive(Eq, @debug.Debug)
pub(all) struct BuildResult {
  /// True when compilation succeeded without errors.
  ok : Bool
  /// Diagnostics emitted by the compiler.
  diagnostics : Array[BuildDiagnostic]
}

///|
/// Open driver contract for executing per-package MoonBit builds across
/// targets without tying the graph engine to a concrete host process API.
pub(open) trait CompilerDriver {
  /// Short driver name used in logs.
  fn name(Self) -> String
  /// Build one package for the requested target.
  fn compile(Self, BuildRequest) -> BuildResult
}

///|
/// In-memory mock compiler driver for deterministic unit tests.
pub struct MockDriver {
  /// Packages built in invocation order.
  built : Array[BuildRequest]
  /// Optional scripted failures keyed by package id.
  failures : Map[String, Array[BuildDiagnostic]]
}

///|
/// Constructs a `MockDriver` with optional scripted failures per package.
pub fn MockDriver::new(
  failures~ : Map[String, Array[BuildDiagnostic]] = Map([]),
) -> MockDriver {
  { built: [], failures, }
}

///|
/// Implements `CompilerDriver` by recording requests and returning scripted failures.
pub impl CompilerDriver for MockDriver with fn name(_self) {
  "mock"
}

///|
pub impl CompilerDriver for MockDriver with fn compile(self, req) {
  self.built.push(req)
  match self.failures.get(req.pkg) {
    Some(diags) => { ok: false, diagnostics: diags, }
    None => { ok: true, diagnostics: [], }
  }
}

///|
fn parse_int_prefix(s : String) -> Int32 {
  let mut acc = 0
  for ch in s {
    let code = ch.to_int()
    if code >= 48 && code <= 57 {
      acc = acc * 10 + (code - 48)
    } else {
      break
    }
  }
  acc
}

///|
/// Extracts `file:line:column: message` diagnostics from raw compiler stderr.
pub fn parse_diagnostics(output : String) -> Array[BuildDiagnostic] {
  let out : Array[BuildDiagnostic] = []
  for raw in output.split("\n") {
    let line = raw.trim().to_owned()
    if line == "" {
      continue
    }
    let parts : Array[String] = []
    for p in line.split(":") {
      parts.push(p.to_owned())
    }
    if parts.length() >= 4 {
      let line_no = parse_int_prefix(parts[1])
      let col_no = parse_int_prefix(parts[2])
      if line_no > 0 && col_no > 0 {
        let rest : Array[String] = []
        for i = 3; i < parts.length(); i = i + 1 {
          rest.push(parts[i])
        }
        let message = rest.join(":").trim().to_owned()
        out.push({ file: parts[0], line: line_no, column: col_no, message, })
      }
    }
  }
  out
}

///|
/// Runs an incremental build over the dirty package closure in topological
/// order, stopping at the first failing package and returning its diagnostics.
pub fn incremental_build(
  graph : PkgGraph,
  changed : ArrayView[String],
  driver : &CompilerDriver,
  target~ : String = "js",
  release~ : Bool = false,
) -> BuildResult raise Refused {
  let plan = graph.dirty_packages(changed)
  for pkg in plan {
    let res = driver.compile({ pkg, target, release, })
    if !res.ok {
      return res
    }
  }
  { ok: true, diagnostics: [], }
}
