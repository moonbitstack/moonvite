///|
test "analyze_bundle reports sorted sizes, table, json and accessible SVG treemap" {
  let out = @bundle.build_bundle([
    @bundle.Asset::new("small.css", @bundle.encode_utf8("a{}")),
    @bundle.Asset::new(
      "app.js",
      @bundle.encode_utf8(
        "export const long_payload = 'moonvite-bundle-analyzer';\n",
      ),
    ),
  ])
  let report = @analyze.analyze_bundle(out)
  assert_eq(report.assets.length(), 2)
  assert_eq(report.assets[0].source, "app.js")
  assert_true(report.total_bytes > 0)
  assert_true(report.total_gzip_bytes > 0)
  let table = report.format_table()
  assert_true(table.contains("app."))
  assert_true(table.contains("total |"))
  let json = report.to_json_string()
  assert_true(json.contains("\"total_bytes\""))
  let svg = report.render_treemap_svg()
  assert_true(svg.contains("xmlns='http://www.w3.org/2000/svg'"))
  assert_true(svg.contains("role='img'"))
  assert_true(svg.contains("<title>app.js"))
}

///|
test "enforce_budget passes within limit and raises Exceeded above limit" {
  let out = @bundle.build_bundle([
    @bundle.Asset::new("engine.wasm", @bundle.encode_utf8("0123456789abcdef")),
  ])
  let report = @analyze.analyze_bundle(out)
  @analyze.enforce_budget(report)
  let tight = @analyze.BudgetPolicy::{
    max_entry_bytes: 8,
    max_wasm_gzip_bytes: 4,
    max_total_bytes: 10,
  }
  let mut count = 0
  @analyze.enforce_budget(report, policy=tight) catch {
    @analyze.Refused::Exceeded(vs) => count = vs.length()
  }
  assert_eq(count, 3)
}
