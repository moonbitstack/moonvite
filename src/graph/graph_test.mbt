///|
test "parse_pkg_imports extracts local imports" {
  let txt =
    #|// sample pkg
    #|import {
    #|  "moonbitlang/core/json",
    #|  "moonbitstack/moonvite/bundle",
    #|  "moonbitstack/moonvite/cli",
    #|}
    #|
  let all = @graph.parse_pkg_imports(txt)
  assert_eq(all.length(), 3)
  let local_only = @graph.parse_pkg_imports(
    txt,
    module_prefix="moonbitstack/moonvite/",
  )
  assert_eq(local_only, [
    "moonbitstack/moonvite/bundle", "moonbitstack/moonvite/cli",
  ])
}

///|
test "topo_order, dirty_packages and changed_since propagate transitively" {
  let g1 = @graph.build_pkg_graph([
    @graph.PkgNode::new("core", digest="h1"),
    @graph.PkgNode::new("ui", deps=["core"], digest="h2"),
    @graph.PkgNode::new("audio", digest="h3"),
    @graph.PkgNode::new("app", deps=["ui", "audio"], digest="h4"),
  ])
  let order = g1.topo_order()
  assert_eq(order.length(), 4)
  assert_true(order.search("core").unwrap() < order.search("ui").unwrap())
  assert_true(order.search("ui").unwrap() < order.search("app").unwrap())
  let dirty = g1.dirty_packages(["ui"])
  assert_eq(dirty, ["ui", "app"])
  let g2 = @graph.build_pkg_graph([
    @graph.PkgNode::new("core", digest="h1"),
    @graph.PkgNode::new("ui", deps=["core"], digest="h2-next"),
    @graph.PkgNode::new("audio", digest="h3"),
    @graph.PkgNode::new("app", deps=["ui", "audio"], digest="h4"),
  ])
  assert_eq(g2.changed_since(g1), ["ui", "app"])
}

///|
test "topo_order detects dependency cycles" {
  let cyclic = @graph.build_pkg_graph([
    @graph.PkgNode::new("a", deps=["b"]),
    @graph.PkgNode::new("b", deps=["a"]),
  ])
  let mut caught = false
  let _ = cyclic.topo_order() catch {
    @graph.Refused::Cycle(_) => {
      caught = true
      []
    }
    _ => []
  }
  assert_true(caught)
}

///|
test "incremental_build invokes compiler driver only on dirty closure and parses diagnostics" {
  let g = @graph.build_pkg_graph([
    @graph.PkgNode::new("core"),
    @graph.PkgNode::new("ui", deps=["core"]),
    @graph.PkgNode::new("app", deps=["ui"]),
  ])
  let drv = @graph.MockDriver::new()
  let res = @graph.incremental_build(g, ["ui"], drv, target="wasm-gc")
  assert_true(res.ok)
  assert_eq(drv.built.length(), 2)
  assert_eq(drv.built[0].pkg, "ui")
  assert_eq(drv.built[1].pkg, "app")
  let failing = @graph.MockDriver::new(
    failures=Map([
      (
        "ui",
        [{ file: "src/ui.mbt", line: 12, column: 5, message: "type mismatch", }],
      ),
    ]),
  )
  let bad = @graph.incremental_build(g, ["ui"], failing)
  assert_false(bad.ok)
  assert_eq(bad.diagnostics.length(), 1)
  assert_eq(failing.built.length(), 1)
  let parsed = @graph.parse_diagnostics(
    "src/main.mbt:7:14: expected Int\nnoise line\n",
  )
  assert_eq(parsed.length(), 1)
  assert_eq(parsed[0].file, "src/main.mbt")
  assert_eq(parsed[0].line, 7)
  assert_eq(parsed[0].column, 14)
  assert_eq(parsed[0].message, "expected Int")
}
