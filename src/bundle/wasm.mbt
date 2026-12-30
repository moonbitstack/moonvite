///|
fn read_uleb128(data : BytesView, start : Int32) -> (Int32, Int32)? {
  let mut result = 0
  let mut shift = 0
  let mut pos = start
  while pos < data.length() && shift < 35 {
    let b = data[pos].to_int()
    pos = pos + 1
    result = result | ((b & 0x7f) << shift)
    if (b & 0x80) == 0 {
      return Some((result, pos))
    }
    shift = shift + 7
  }
  None
}

///|
/// Strips custom sections (section id `0`, such as debug names) from a valid
/// WebAssembly binary while preserving header and all executable sections.
/// Returns the input unchanged if it does not begin with the `\0asm\x01\0\0\0`
/// magic header or is truncated.
pub fn strip_wasm_custom_sections(wasm : BytesView) -> Bytes {
  if wasm.length() < 8 {
    return Bytes::from_array(wasm.to_array())
  }
  if wasm[0] != b'\x00' ||
    wasm[1] != b'\x61' ||
    wasm[2] != b'\x73' ||
    wasm[3] != b'\x6d' ||
    wasm[4] != b'\x01' ||
    wasm[5] != b'\x00' ||
    wasm[6] != b'\x00' ||
    wasm[7] != b'\x00' {
    return Bytes::from_array(wasm.to_array())
  }
  let out : Array[Byte] = []
  for i = 0; i < 8; i = i + 1 {
    out.push(wasm[i])
  }
  let mut pos = 8
  while pos < wasm.length() {
    let sec_start = pos
    let sec_id = wasm[pos].to_int()
    pos = pos + 1
    match read_uleb128(wasm, pos) {
      Some((sec_len, body_start)) => {
        let sec_end = body_start + sec_len
        if sec_end > wasm.length() || sec_end < body_start {
          return Bytes::from_array(wasm.to_array())
        }
        if sec_id != 0 {
          for i = sec_start; i < sec_end; i = i + 1 {
            out.push(wasm[i])
          }
        }
        pos = sec_end
      }
      None => return Bytes::from_array(wasm.to_array())
    }
  }
  Bytes::from_array(out)
}

///|
/// Drops assets whose paths are not present in `referenced`.
pub fn prune_unreferenced_assets(
  assets : ArrayView[Asset],
  referenced : ArrayView[String],
) -> Array[Asset] {
  let out : Array[Asset] = []
  for a in assets {
    if referenced.contains(a.path) {
      out.push(a)
    }
  }
  out
}

///|
/// Builds a minimal ECMA-426 Source Map v3 JSON document for an emitted file.
pub fn source_map_v3(
  file : String,
  sources : ArrayView[String],
  mappings~ : String = "",
) -> String {
  let src_arr = sources.map(fn(s) { @json.Json::string(s) })
  let obj : Map[String, @json.Json] = Map([
    ("version", @json.Json::number(3.0)),
    ("file", @json.Json::string(file)),
    ("sources", @json.Json::array(src_arr)),
    ("names", @json.Json::array([])),
    ("mappings", @json.Json::string(mappings)),
  ])
  @moonjson.dumps(@json.Json::object(obj))
}
