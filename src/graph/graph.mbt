///|
/// Error raised when constructing or traversing a package dependency graph.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  /// A cycle was detected among the package dependencies.
  Cycle(String)
  /// A referenced package could not be resolved in the graph.
  Unknown(String)
}

///|
/// Formats the error variants as `Refused::Variant(message)` text.
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Cycle(m) => logger.write_string("Refused::Cycle(\{m})")
    Unknown(m) => logger.write_string("Refused::Unknown(\{m})")
  }
}

///|
/// A single MoonBit package node in the incremental build graph.
#derive(Eq, @debug.Debug)
pub(all) struct PkgNode {
  /// Package identifier relative to the module root (e.g. `src/ui`).
  id : String
  /// Direct local package dependencies declared in `moon.pkg`.
  deps : Array[String]
  /// Content hash representing the package sources.
  digest : String
}

///|
/// Creates a package node from its id, direct dependencies, and digest.
pub fn PkgNode::new(
  id : String,
  deps~ : Array[String] = [],
  digest~ : String = "",
) -> PkgNode {
  { id, deps, digest, }
}

///|
/// Directed package dependency graph used for incremental builds.
#derive(Eq, @debug.Debug)
pub(all) struct PkgGraph {
  /// Registered package nodes keyed by id.
  nodes : Map[String, PkgNode]
}

///|
/// Builds a `PkgGraph` from an array of package nodes.
pub fn build_pkg_graph(nodes : ArrayView[PkgNode]) -> PkgGraph {
  let map : Map[String, PkgNode] = Map([])
  for n in nodes {
    map[n.id] = n
  }
  { nodes: map, }
}

///|
/// Extracts quoted package import paths belonging to `module_prefix` from the
/// text of a `moon.pkg` file.
pub fn parse_pkg_imports(
  moon_pkg_text : String,
  module_prefix~ : String = "",
) -> Array[String] {
  let out : Array[String] = []
  let mut in_import = false
  for raw_line in moon_pkg_text.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.has_prefix("//") {
      continue
    }
    if line.has_prefix("import") && line.contains("{") {
      in_import = true
      continue
    }
    if in_import {
      if line.has_prefix("}") {
        in_import = false
        continue
      }
      match line.find("\"") {
        Some(start) => {
          let rest = line[start + 1:].to_owned()
          match rest.find("\"") {
            Some(end) => {
              let pkg = rest[:end].to_owned()
              if module_prefix == "" || pkg.has_prefix(module_prefix) {
                if !out.contains(pkg) {
                  out.push(pkg)
                }
              }
            }
            None => ()
          }
        }
        None => ()
      }
    }
  }
  out
}

///|
/// Returns a deterministic topological build order (dependencies before
/// dependents) or raises `Refused::Cycle` if a dependency cycle exists.
pub fn PkgGraph::topo_order(self : PkgGraph) -> Array[String] raise Refused {
  let state : Map[String, Int32] = Map([])
  let order : Array[String] = []
  let keys : Array[String] = []
  for k, _ in self.nodes {
    keys.push(k)
  }
  keys.sort()
  fn visit(id : String) -> Unit raise Refused {
    match state.get(id) {
      Some(2) => return
      Some(1) => raise Refused::Cycle("dependency cycle involving \{id}")
      _ => ()
    }
    state[id] = 1
    match self.nodes.get(id) {
      Some(node) => {
        let deps = node.deps.copy()
        deps.sort()
        for d in deps {
          if self.nodes.contains(d) {
            visit(d)
          }
        }
      }
      None => ()
    }
    state[id] = 2
    order.push(id)
  }
  for k in keys {
    visit(k)
  }
  order
}

///|
/// Computes the sorted set of packages requiring rebuild in topological order
/// given a list of directly changed package ids.
pub fn PkgGraph::dirty_packages(
  self : PkgGraph,
  changed : ArrayView[String],
) -> Array[String] raise Refused {
  let dirty : Map[String, Bool] = Map([])
  for c in changed {
    if !self.nodes.contains(c) {
      raise Refused::Unknown("unknown package: \{c}")
    }
    dirty[c] = true
  }
  let order = self.topo_order()
  let result : Array[String] = []
  for id in order {
    let mut is_dirty = dirty.contains(id)
    if !is_dirty {
      match self.nodes.get(id) {
        Some(node) =>
          for d in node.deps {
            if dirty.contains(d) {
              is_dirty = true
              break
            }
          }
        None => ()
      }
    }
    if is_dirty {
      dirty[id] = true
      result.push(id)
    }
  }
  result
}

///|
/// Computes changed packages by comparing node digests between two graphs,
/// then returns the full transitive rebuild set in topological order.
pub fn PkgGraph::changed_since(
  self : PkgGraph,
  prev : PkgGraph,
) -> Array[String] raise Refused {
  let changed : Array[String] = []
  for id, node in self.nodes {
    match prev.nodes.get(id) {
      Some(old) => if old.digest != node.digest { changed.push(id) }
      None => changed.push(id)
    }
  }
  self.dirty_packages(changed)
}
