// Site engine: moonvite compiled to JavaScript for the live module graph on
// docs/playground.html. Hashing, manifest emission, snapshot diffs, HMR frame
// encoding/decoding and invalidation results all come from this MoonBit code;
// the browser script only renders the JSON it returns.

///|
priv struct ModuleInfo {
  id : String
  path : String
  imports : Array[String]
  accept : Bool
  source : String
}

///|
priv struct TargetSpec {
  id : String
  label : String
  note : String
  ext : String
  flags : Array[String]
}

///|
priv struct Plan {
  affected : Array[String]
  boundaries : Array[String]
  full_reload : Bool
}

///|
priv struct Studio {
  mut sources : Map[String, String]
  mut hashes : Map[String, String]
  mut version : Int32
}

///|
let src_main : String =
  #|fn main {
  #|  let line = @app.boot()
  #|  println(line)
  #|}
  #|

///|
let src_app : String =
  #|pub fn boot -> String {
  #|  let screen = @ui.render()
  #|  @store.remember(screen)
  #|  screen + " · ready"
  #|}
  #|

///|
let src_ui : String =
  #|pub fn render -> String {
  #|  let label = @format.tag("panel")
  #|  label + ":" + @theme.palette()
  #|}
  #|

///|
let src_theme : String =
  #|pub fn palette -> String {
  #|  @tokens.lime() + "/" + @tokens.ink()
  #|}
  #|

///|
let src_format : String =
  #|pub fn tag(name : String) -> String {
  #|  "[" + name + "]"
  #|}
  #|

///|
let src_tokens : String =
  #|pub fn lime -> String { "lime" }
  #|
  #|pub fn ink -> String { "ink" }
  #|

///|
let src_store : String =
  #|let frames : Array[String] = []
  #|
  #|pub fn remember(line : String) -> Unit {
  #|  frames.push(line)
  #|}
  #|

///|
let module_table : Array[ModuleInfo] = [
  {
    id: "main",
    path: "src/main.mbt",
    imports: ["app"],
    accept: false,
    source: src_main,
  },
  {
    id: "app",
    path: "src/app.mbt",
    imports: ["ui", "store"],
    accept: false,
    source: src_app,
  },
  {
    id: "ui",
    path: "src/ui.mbt",
    imports: ["theme", "format"],
    accept: true,
    source: src_ui,
  },
  {
    id: "theme",
    path: "src/theme.mbt",
    imports: ["tokens"],
    accept: false,
    source: src_theme,
  },
  {
    id: "format",
    path: "src/format.mbt",
    imports: [],
    accept: false,
    source: src_format,
  },
  {
    id: "tokens",
    path: "src/tokens.mbt",
    imports: [],
    accept: false,
    source: src_tokens,
  },
  {
    id: "store",
    path: "src/store.mbt",
    imports: [],
    accept: true,
    source: src_store,
  },
]

///|
let target_table : Array[TargetSpec] = [
  {
    id: "js",
    label: "JavaScript",
    note: "ES module for the browser runtime",
    ext: ".js",
    flags: ["--target", "js", "--release"],
  },
  {
    id: "wasm",
    label: "WebAssembly",
    note: "Linear-memory module for portable hosts",
    ext: ".wasm",
    flags: ["--target", "wasm", "--release"],
  },
  {
    id: "wasm-gc",
    label: "Wasm GC",
    note: "Managed GC proposal module for compact runtimes",
    ext: ".wasm",
    flags: ["--target", "wasm-gc", "--release"],
  },
  {
    id: "native",
    label: "Native",
    note: "Ahead-of-time executable for tools and tests",
    ext: ".native",
    flags: ["--target", "native", "--release"],
  },
]

///|
fn jstr(s : String) -> Json {
  Json::string(s)
}

///|
fn jnum(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
fn jbool(b : Bool) -> Json {
  Json::boolean(b)
}

///|
fn jopt_str(v : String?) -> Json {
  match v {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
fn jopt_int(v : Int32?) -> Json {
  match v {
    Some(n) => Json::number(n.to_double())
    None => Json::null()
  }
}

///|
fn jarr(items : Array[Json]) -> Json {
  Json::array(items)
}

///|
fn jobj(pairs : Array[(String, Json)]) -> Json {
  Json::object(Map(pairs))
}

///|
fn jstrs(items : Array[String]) -> Json {
  Json::array(items.map(fn(s) { Json::string(s) }))
}

///|
fn bytes_hex(bs : BytesView) -> String {
  let digits = "0123456789abcdef"
  let sb = StringBuilder()
  for b in bs {
    let i = b.to_int()
    sb.write_char(digits[(i >> 4) & 0xf].to_int().unsafe_to_char())
    sb.write_char(digits[i & 0xf].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
fn arr_has(items : Array[String], needle : String) -> Bool {
  for item in items {
    if item == needle {
      return true
    }
  }
  false
}

///|
fn module_by_id(id : String) -> ModuleInfo? {
  for m in module_table {
    if m.id == id {
      return Some(m)
    }
  }
  None
}

///|
fn path_of(id : String) -> String {
  match module_by_id(id) {
    Some(m) => m.path
    None => ""
  }
}

///|
fn id_of_path(path : String) -> String {
  for m in module_table {
    if m.path == path {
      return m.id
    }
  }
  ""
}

///|
fn importers_of(id : String) -> Array[String] {
  let out : Array[String] = []
  for m in module_table {
    for dep in m.imports {
      if dep == id {
        out.push(m.id)
      }
    }
  }
  out
}

///|
fn make_studio() -> Studio {
  let sources : Map[String, String] = Map([])
  let hashes : Map[String, String] = Map([])
  for m in module_table {
    sources[m.id] = m.source
    hashes[m.id] = @moonvite.crc32_hex(@moonvite.encode_utf8(m.source)[:])
  }
  { sources, hashes, version: 1, }
}

///|
let studio : Studio = make_studio()

///|
fn studio_source(id : String) -> String {
  studio.sources.get(id).unwrap_or("")
}

///|
fn studio_hash(id : String) -> String {
  studio.hashes.get(id).unwrap_or("")
}

///|
fn propagate(changed : Array[String]) -> Plan {
  let affected : Array[String] = []
  let queue : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for c in changed {
    if !seen.contains(c) {
      seen[c] = true
      affected.push(c)
      queue.push(c)
    }
  }
  let boundaries : Array[String] = []
  let mut full_reload = false
  let mut cursor = 0
  while cursor < queue.length() {
    let cur = queue[cursor]
    cursor = cursor + 1
    match module_by_id(cur) {
      Some(m) =>
        if m.accept {
          if !arr_has(boundaries, cur) {
            boundaries.push(cur)
          }
        } else {
          let importers = importers_of(cur)
          if importers.length() == 0 {
            full_reload = true
          } else {
            for imp in importers {
              if !seen.contains(imp) {
                seen[imp] = true
                affected.push(imp)
                queue.push(imp)
              }
            }
          }
        }
      None => ()
    }
  }
  boundaries.sort()
  { affected, boundaries, full_reload, }
}

///|
fn artifact_json(entry : @moonvite.ManifestEntry) -> Json {
  jobj([
    ("source", jstr(entry.source)),
    ("file", jstr(entry.file)),
    ("crc32_hex", jstr(entry.crc32_hex)),
    ("bytes", jnum(entry.bytes)),
    ("gzip_bytes", jopt_int(entry.gzip_bytes)),
  ])
}

///|
fn build_target(spec : TargetSpec) -> Json {
  let assets : Array[@moonvite.Asset] = []
  for m in module_table {
    let body = "/* moonvite " +
      spec.id +
      " emission: " +
      m.path +
      " */\n" +
      studio_source(m.id)
    let path = spec.id + "/" + m.id + spec.ext
    assets.push(
      @moonvite.Asset::new(path, @moonvite.encode_utf8(body), mime="text/plain"),
    )
  }
  let out = try! @moonvite.build_bundle(assets)
  let files : Array[Json] = []
  let mut entry : Json = Json::null()
  for m in module_table {
    let key = spec.id + "/" + m.id + spec.ext
    match out.manifest.entries.get(key) {
      Some(e) => {
        let artifact = artifact_json(e)
        files.push(artifact)
        if m.id == "main" {
          entry = artifact
        }
      }
      None => ()
    }
  }
  jobj([
    ("id", jstr(spec.id)),
    ("label", jstr(spec.label)),
    ("note", jstr(spec.note)),
    ("ext", jstr(spec.ext)),
    ("flags", jstrs(spec.flags)),
    ("emitted", jnum(files.length())),
    ("entry", entry),
    ("files", jarr(files)),
  ])
}

///|
fn graph_json(
  changed : Array[String],
  affected : Array[String],
  error_id : String?,
) -> Json {
  let modules : Array[Json] = []
  let edges : Array[Json] = []
  for m in module_table {
    let is_error = match error_id {
      Some(eid) => eid == m.id
      None => false
    }
    let status = if is_error {
      "error"
    } else if m.accept && arr_has(affected, m.id) {
      "boundary"
    } else if arr_has(changed, m.id) {
      "changed"
    } else if arr_has(affected, m.id) {
      "dirty"
    } else {
      "clean"
    }
    modules.push(
      jobj([
        ("id", jstr(m.id)),
        ("path", jstr(m.path)),
        ("imports", jstrs(m.imports)),
        ("importers", jstrs(importers_of(m.id))),
        ("accept", jbool(m.accept)),
        ("entry", jbool(m.id == "main")),
        ("status", jstr(status)),
        ("hash", jstr(studio_hash(m.id))),
        ("bytes", jnum(@moonvite.encode_utf8(studio_source(m.id)).length())),
        ("source", jstr(studio_source(m.id))),
      ]),
    )
    for dep in m.imports {
      edges.push(jobj([("from", jstr(dep)), ("to", jstr(m.id))]))
    }
  }
  jobj([("modules", jarr(modules)), ("edges", jarr(edges))])
}

///|
fn event_payload(ev : @moonvite.HmrEvent, kind : String) -> Json {
  let text = ev.to_json_string()
  let frame = ev.to_ws_frame()
  let decoded_opt : (String, Int32)? = @moonvite.decode_ws_frame(frame[:]) catch {
    _ => None
  }
  let decoded = match decoded_opt {
    Some((text, _)) => text
    None => ""
  }
  jobj([
    ("kind", jstr(kind)),
    ("json", jstr(text)),
    ("frame_hex", jstr(bytes_hex(frame[:]))),
    ("frame_bytes", jnum(frame.length())),
    ("decoded", jstr(decoded)),
    ("roundtrip", jbool(decoded == text)),
  ])
}

///|
fn state_json(
  changed : Array[String],
  affected : Array[String],
  boundaries : Array[String],
  full_reload : Bool,
  events : Array[Json],
  error_id : String?,
) -> Json {
  let targets = jarr(target_table.map(fn(t) { build_target(t) }))
  let error_path = match error_id {
    Some(id) => Some(path_of(id))
    None => None
  }
  jobj([
    ("version", jnum(studio.version)),
    ("changed", jstrs(changed)),
    ("affected", jstrs(affected)),
    ("boundaries", jstrs(boundaries)),
    ("full_reload", jbool(full_reload)),
    ("events", jarr(events)),
    ("error_module", jopt_str(error_path)),
    ("graph", graph_json(changed, affected, error_id)),
    ("targets", targets),
  ])
}

///|
/// Resets the studio to its initial sources and returns the full graph and
/// per-target ledgers as JSON.
#export_name("mvite_boot")
pub fn mvite_boot(_unused : String) -> String {
  let fresh = make_studio()
  studio.sources = fresh.sources
  studio.hashes = fresh.hashes
  studio.version = fresh.version
  let json = state_json([], [], [], false, [], None)
  json.stringify()
}

///|
/// Applies an edit to one module, recomputes the snapshot diff, propagates
/// invalidation to HMR boundaries, encodes the resulting WebSocket frame and
/// rebuilds all four target ledgers. Returns the full result as JSON.
#export_name("mvite_edit")
pub fn mvite_edit(module_id : String, source : String) -> String {
  match module_by_id(module_id) {
    None => state_json([], [], [], false, [], None).stringify()
    Some(m) => {
      let old_source = studio_source(m.id)
      if old_source == source {
        return state_json([], [], [], false, [], None).stringify()
      }
      if source.trim() == "" {
        let v = studio.version + 1
        studio.version = v
        let ev = @moonvite.HmrEvent::BuildError(
          message="empty module: " + m.path,
          version=v,
        )
        let events = [event_payload(ev, "error")]
        return state_json([m.id], [m.id], [], false, events, Some(m.id)).stringify()
      }
      let new_hash = @moonvite.crc32_hex(@moonvite.encode_utf8(source)[:])
      let prev_snap : Map[String, String] = Map([])
      let next_snap : Map[String, String] = Map([])
      for item in module_table {
        let old_hash = studio_hash(item.id)
        prev_snap[item.path] = old_hash
        next_snap[item.path] = if item.id == m.id { new_hash } else { old_hash }
      }
      let changed_ids = @moonvite.diff_snapshots(prev_snap, next_snap).map(fn(
        path,
      ) {
        id_of_path(path)
      })
      changed_ids.sort()
      if changed_ids.length() == 0 {
        return state_json([], [], [], false, [], None).stringify()
      }
      studio.sources[m.id] = source
      studio.hashes[m.id] = new_hash
      let v = studio.version + 1
      studio.version = v
      let plan = propagate(changed_ids)
      let events : Array[Json] = []
      if plan.full_reload {
        let ev = @moonvite.HmrEvent::FullReload(version=v)
        events.push(event_payload(ev, "full-reload"))
      } else {
        for boundary in plan.boundaries {
          let ev = @moonvite.HmrEvent::ModuleUpdate(
            path=path_of(boundary),
            version=v,
          )
          events.push(event_payload(ev, "update"))
        }
      }
      state_json(
        changed_ids,
        plan.affected,
        plan.boundaries,
        plan.full_reload,
        events,
        None,
      ).stringify()
    }
  }
}
