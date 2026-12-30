///|
/// Open plugin contract for custom asset resolution, virtual module loading,
/// transforms, HTML injection, HMR updates, and bundle post-processing.
pub(open) trait VitePlugin {
  /// Unique plugin name.
  fn name(Self) -> String
  /// Map a requested path to another path, or return `None` to leave it as is.
  fn resolve_id(Self, String) -> String?
  /// Transform file contents before they are sent, or return `None` to leave
  /// them unchanged.
  fn transform(Self, String, String) -> String?
  /// Load virtual module bytes for an id (e.g. `\0virtual:env`). Defaults to `None`.
  fn load(Self, String) -> Bytes? = _
  /// Transform generated `index.html` before serving. Defaults to `None`.
  fn transform_index_html(Self, String) -> String? = _
  /// Handle a hot-update event for a changed path; return `false` to skip broadcast.
  fn handle_hot_update(Self, String, Int32) -> Bool = _
  /// Inspect or record emitted bundle output paths after build.
  fn generate_bundle(Self, Array[String]) -> Unit = _
}

///|
impl VitePlugin with fn load(_self, _id) {
  None
}

///|
impl VitePlugin with fn transform_index_html(_self, _html) {
  None
}

///|
impl VitePlugin with fn handle_hot_update(_self, _path, _version) {
  true
}

///|
impl VitePlugin with fn generate_bundle(_self, _files) {
  ()
}
