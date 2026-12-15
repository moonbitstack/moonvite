///|
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Empty(String)
  Glob(String)
  Template(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Empty(m) => logger.write_string("Refused::Empty(\{m})")
    Glob(m) => logger.write_string("Refused::Glob(\{m})")
    Template(m) => logger.write_string("Refused::Template(\{m})")
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Asset {
  path : String
  content : Bytes
  mime : String
}

///|
pub fn Asset::new(
  path : String,
  content : Bytes,
  mime~ : String = "application/octet-stream",
) -> Asset {
  { path, content, mime, }
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct ManifestEntry {
  source : String
  file : String
  crc32_hex : String
  bytes : Int32
  gzip_bytes : Int32?
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct BundleManifest {
  base_url : String
  entries : Map[String, ManifestEntry]
}

///|
pub fn BundleManifest::to_json_string(self : BundleManifest) -> String {
  @moonjson.dumps(@json.ToJson::to_json(self))
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct EmittedFile {
  path : String
  content : Bytes
  gzip_content : Bytes?
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct BundleOutput {
  files : Array[EmittedFile]
  manifest : BundleManifest
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct BundleOptions {
  base_url : String
  include_globs : Array[String]
  ignore_globs : Array[String]
  gzip : Bool
}

///|
pub let default_options : BundleOptions = {
  base_url: "/",
  include_globs: ["**"],
  ignore_globs: ["**/*.map", "**/.*"],
  gzip: true,
}

///|
pub fn crc32_hex(data : BytesView) -> String {
  let v = @moonzip.crc32(data)
  let digits = "0123456789abcdef"
  let buf = StringBuilder()
  for i = 7; i >= 0; i = i - 1 {
    let shift = i * 4
    let nib = ((v >> shift) & 0xFU).reinterpret_as_int()
    buf.write_char(digits[nib].to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
pub fn hashed_filename(path : String, hex : String) -> String {
  match path.rev_find(".") {
    Some(dot) => {
      let slash = path.rev_find("/").unwrap_or(-1)
      if dot > slash {
        let stem = path[:dot].to_owned()
        let ext = path[dot:].to_owned()
        "\{stem}.\{hex}\{ext}"
      } else {
        "\{path}.\{hex}"
      }
    }
    None => "\{path}.\{hex}"
  }
}

///|
fn matches_any(patterns : Array[String], path : String) -> Bool raise Refused {
  for p in patterns {
    let ok = @moonglob.glob_match(p, path) catch {
      e => raise Refused::Glob(Show::to_string(e))
    }
    if ok {
      return true
    }
  }
  false
}

///|
/// Build a deterministic content-hashed bundle and JSON manifest.
pub fn build_bundle(
  assets : ArrayView[Asset],
  options~ : BundleOptions = default_options,
) -> BundleOutput raise Refused {
  if assets.length() == 0 {
    raise Refused::Empty("bundle requires at least one asset")
  }
  let entries : Map[String, ManifestEntry] = Map([])
  let files : Array[EmittedFile] = []
  for a in assets {
    if matches_any(options.ignore_globs, a.path) {
      continue
    }
    if options.include_globs.length() > 0 &&
      !matches_any(options.include_globs, a.path) {
      continue
    }
    let hex = crc32_hex(a.content[:])
    let hashed = hashed_filename(a.path, hex)
    let gz = if options.gzip {
      Some(@gzip.gzip(a.content[:], mtime=0U))
    } else {
      None
    }
    let gz_len = match gz {
      Some(b) => Some(b.length())
      None => None
    }
    entries[a.path] = {
      source: a.path,
      file: hashed,
      crc32_hex: hex,
      bytes: a.content.length(),
      gzip_bytes: gz_len,
    }
    files.push({ path: hashed, content: a.content, gzip_content: gz, })
  }
  { files, manifest: { base_url: options.base_url, entries, }, }
}

///|
/// Rewrite HTML entry script/style references using a built BundleManifest via moonpug.
pub fn rewrite_html(
  template_html : String,
  manifest : BundleManifest,
) -> String raise Refused {
  let ctx : Map[String, @json.Json] = Map([])
  ctx["base_url"] = @json.Json::string(manifest.base_url)
  let files_map : Map[String, @json.Json] = Map([])
  for k, v in manifest.entries {
    files_map[k] = @json.Json::string(manifest.base_url + v.file)
  }
  ctx["assets"] = @json.Json::object(files_map)
  @moonpug.render(template_html, @json.Json::object(ctx)) catch {
    e => raise Refused::Template(Show::to_string(e))
  }
}

///|
pub fn encode_utf8(s : String) -> Bytes {
  @utf8.encode(s)
}
