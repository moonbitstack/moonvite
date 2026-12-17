///|
/// Error raised by the bundler when inputs or options are invalid.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  /// The asset list was empty.
  Empty(String)
  /// A glob pattern in the bundle options was rejected.
  Glob(String)
  /// An HTML template failed to render through `moonpug`.
  Template(String)
}

///|
/// Formats the error variants as `Refused::Variant(message)` text.
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Empty(m) => logger.write_string("Refused::Empty(\{m})")
    Glob(m) => logger.write_string("Refused::Glob(\{m})")
    Template(m) => logger.write_string("Refused::Template(\{m})")
  }
}

///|
/// An input file to be hashed, emitted, and listed in the bundle manifest.
#derive(Eq, @debug.Debug)
pub(all) struct Asset {
  /// Logical source path used as the manifest key.
  path : String
  /// Raw bytes to hash, emit, and optionally gzip.
  content : Bytes
  /// Media type recorded for the asset; defaults to `application/octet-stream`.
  mime : String
}

///|
/// Constructs an asset with an optional media type.
pub fn Asset::new(
  path : String,
  content : Bytes,
  mime~ : String = "application/octet-stream",
) -> Asset {
  { path, content, mime, }
}

///|
/// One emitted asset in the bundle manifest.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct ManifestEntry {
  /// Source path exactly as passed in.
  source : String
  /// Content-hashed output filename relative to the base URL.
  file : String
  /// Eight lowercase hexadecimal digits of the CRC-32 checksum.
  crc32_hex : String
  /// Raw byte length of the asset.
  bytes : Int32
  /// Byte length of the gzip pre-compression, or none when gzip is disabled.
  gzip_bytes : Int32?
}

///|
/// Deterministic map from source paths to their hashed outputs.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct BundleManifest {
  /// Base URL prefixed to emitted files when rewriting HTML.
  base_url : String
  /// Manifest entries keyed by source path.
  entries : Map[String, ManifestEntry]
}

///|
/// Serialises the manifest as compact JSON through `moonjson`.
pub fn BundleManifest::to_json_string(self : BundleManifest) -> String {
  @moonjson.dumps(@json.ToJson::to_json(self))
}

///|
/// A file ready to be written to the output directory.
#derive(Eq, @debug.Debug)
pub(all) struct EmittedFile {
  /// Hashed output path.
  path : String
  /// Original asset bytes.
  content : Bytes
  /// Pre-compressed gzip bytes when gzip is enabled.
  gzip_content : Bytes?
}

///|
/// Result of a bundle build: emitted files plus their manifest.
#derive(Eq, @debug.Debug)
pub(all) struct BundleOutput {
  /// Files emitted in input order.
  files : Array[EmittedFile]
  /// Manifest describing every emitted file.
  manifest : BundleManifest
}

///|
/// Options controlling filtering, naming, and pre-compression.
#derive(Eq, @debug.Debug)
pub(all) struct BundleOptions {
  /// Base URL placed in the manifest and used by `rewrite_html`.
  base_url : String
  /// Glob patterns an asset must match to be included.
  include_globs : Array[String]
  /// Glob patterns that exclude an asset before the include check.
  ignore_globs : Array[String]
  /// Whether to pre-compress assets with gzip.
  gzip : Bool
}

///|
/// Default options: root base URL, include everything, skip source maps and
/// dotfiles, and pre-compress with gzip.
pub let default_options : BundleOptions = {
  base_url: "/",
  include_globs: ["**"],
  ignore_globs: ["**/*.map", "**/.*"],
  gzip: true,
}

///|
/// CRC-32 checksum of `data` as eight lowercase hexadecimal digits, matching
/// `zlib.crc32` in Python.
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
/// Inserts `.\{hex}` before the extension of `path`; paths without an
/// extension receive the hash as a suffix instead.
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
/// Rewrite HTML entry script/style references using a built `BundleManifest`
/// via `moonpug`; `{{ assets['path'] }}` expands to the base URL plus hashed
/// filename.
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
/// UTF-8 encodes a string into bytes for hashing or bundling.
pub fn encode_utf8(s : String) -> Bytes {
  @utf8.encode(s)
}
