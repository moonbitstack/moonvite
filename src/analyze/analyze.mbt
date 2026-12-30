///|
/// Error raised when a bundle exceeds one or more configured byte budgets.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  /// One or more budget limits were exceeded.
  Exceeded(Array[BudgetViolation])
}

///|
/// Formats budget violations into a concise error line.
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Exceeded(vs) =>
      logger.write_string("Refused::Exceeded(\{vs.length()} violation(s))")
  }
}

///|
/// Byte budget policy enforced by `enforce_budget`.
#derive(Eq, @debug.Debug)
pub(all) struct BudgetPolicy {
  /// Maximum raw bytes allowed for any single entry asset.
  max_entry_bytes : Int32
  /// Maximum gzip bytes allowed for any `.wasm` asset.
  max_wasm_gzip_bytes : Int32
  /// Maximum total raw bytes across the entire bundle.
  max_total_bytes : Int32
}

///|
/// Default production byte budgets.
pub fn BudgetPolicy::default() -> BudgetPolicy {
  {
    max_entry_bytes: 512 * 1024,
    max_wasm_gzip_bytes: 1024 * 1024,
    max_total_bytes: 4 * 1024 * 1024,
  }
}

///|
/// Applies three-layer precedence (`preset < file_policy < overrides`).
pub fn BudgetPolicy::resolve(
  preset : BudgetPolicy,
  file_policy~ : BudgetPolicy? = None,
  max_total_override~ : Int32? = None,
) -> BudgetPolicy {
  let base = match file_policy {
    Some(p) => p
    None => preset
  }
  let max_total_bytes = match max_total_override {
    Some(m) => m
    None => base.max_total_bytes
  }
  { ..base, max_total_bytes, }
}

///|
/// One budget threshold violation reported by `enforce_budget`.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct BudgetViolation {
  /// Budget category (`entry`, `wasm-gzip`, or `total`).
  rule : String
  /// Offending asset path, or `*` for bundle-wide totals.
  asset : String
  /// Measured byte count.
  actual : Int32
  /// Configured maximum byte count.
  limit : Int32
}

///|
/// Per-asset byte breakdown included in `BundleReport`.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct AssetReport {
  /// Logical source path.
  source : String
  /// Emitted hashed filename.
  file : String
  /// Raw byte length.
  bytes : Int32
  /// Gzip byte length, or `None` when pre-compression is disabled.
  gzip_bytes : Int32?
  /// Percentage share of total raw bytes (0–100).
  share_pct : Int32
}

///|
/// Aggregated bundle size report emitted by `analyze_bundle`.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct BundleReport {
  /// Total raw bytes across all emitted assets.
  total_bytes : Int32
  /// Total gzip bytes across assets with gzip enabled.
  total_gzip_bytes : Int32
  /// Individual asset entries sorted from largest to smallest raw size.
  assets : Array[AssetReport]
}

///|
/// Analyzes a built `BundleOutput` into a size breakdown sorted by raw bytes.
pub fn analyze_bundle(output : @bundle.BundleOutput) -> BundleReport {
  let mut total_bytes = 0
  let mut total_gzip_bytes = 0
  let raw_entries : Array[@bundle.ManifestEntry] = []
  for _, e in output.manifest.entries {
    total_bytes = total_bytes + e.bytes
    match e.gzip_bytes {
      Some(g) => total_gzip_bytes = total_gzip_bytes + g
      None => ()
    }
    raw_entries.push(e)
  }
  raw_entries.sort_by(fn(a, b) { b.bytes.compare(a.bytes) })
  let denom = if total_bytes > 0 { total_bytes } else { 1 }
  let assets : Array[AssetReport] = raw_entries.map(fn(e) {
    {
      source: e.source,
      file: e.file,
      bytes: e.bytes,
      gzip_bytes: e.gzip_bytes,
      share_pct: e.bytes * 100 / denom,
    }
  })
  { total_bytes, total_gzip_bytes, assets, }
}

///|
/// Evaluates `report` against `policy` and raises `Refused::Exceeded` if any
/// threshold is breached.
pub fn enforce_budget(
  report : BundleReport,
  policy~ : BudgetPolicy = BudgetPolicy::default(),
) -> Unit raise Refused {
  let violations : Array[BudgetViolation] = []
  if report.total_bytes > policy.max_total_bytes {
    violations.push({
      rule: "total",
      asset: "*",
      actual: report.total_bytes,
      limit: policy.max_total_bytes,
    })
  }
  for a in report.assets {
    if a.bytes > policy.max_entry_bytes {
      violations.push({
        rule: "entry",
        asset: a.source,
        actual: a.bytes,
        limit: policy.max_entry_bytes,
      })
    }
    if a.source.has_suffix(".wasm") {
      match a.gzip_bytes {
        Some(g) =>
          if g > policy.max_wasm_gzip_bytes {
            violations.push({
              rule: "wasm-gzip",
              asset: a.source,
              actual: g,
              limit: policy.max_wasm_gzip_bytes,
            })
          }
        None => ()
      }
    }
  }
  if violations.length() > 0 {
    raise Refused::Exceeded(violations)
  }
}

///|
/// Serializes the report as compact JSON through `moonjson`.
pub fn BundleReport::to_json_string(self : BundleReport) -> String {
  @moonjson.dumps(@json.ToJson::to_json(self))
}

///|
/// Formats the bundle report as a concise terminal table.
pub fn BundleReport::format_table(self : BundleReport) -> String {
  let sb = StringBuilder()
  sb.write_string("file | raw | gzip | share\n")
  for a in self.assets {
    let gz = match a.gzip_bytes {
      Some(g) => "\{g}B"
      None => "-"
    }
    sb.write_string("\{a.file} | \{a.bytes}B | \{gz} | \{a.share_pct}%\n")
  }
  sb.write_string(
    "total | \{self.total_bytes}B | \{self.total_gzip_bytes}B | 100%\n",
  )
  sb.to_string()
}

///|
/// Renders an accessible horizontal proportional SVG treemap of the bundle.
pub fn BundleReport::render_treemap_svg(
  self : BundleReport,
  width~ : Int32 = 640,
  height~ : Int32 = 120,
) -> String {
  let denom = if self.total_bytes > 0 { self.total_bytes } else { 1 }
  let palette = ["#4f46e5", "#0ea5e9", "#10b981", "#f59e0b", "#ef4444"]
  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns='http://www.w3.org/2000/svg' role='img' aria-label='Bundle size treemap' viewBox='0 0 \{width} \{height}'>",
  )
  let mut x = 0
  for i = 0; i < self.assets.length(); i = i + 1 {
    let a = self.assets[i]
    let w = if i == self.assets.length() - 1 {
      width - x
    } else {
      a.bytes * width / denom
    }
    if w <= 0 {
      continue
    }
    let fill = palette[i % palette.length()]
    sb.write_string(
      "<rect x='\{x}' y='0' width='\{w}' height='\{height}' fill='\{fill}'><title>\{a.source}: \{a.bytes} bytes</title></rect>",
    )
    x = x + w
  }
  sb.write_string("</svg>")
  sb.to_string()
}
