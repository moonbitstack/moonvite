///|
pub using @cli {
  cli_spec,
  scaffold_project,
  type ProjectConfig,
  type ScaffoldFile,
  type Target,
  type TemplateKind,
}

///|
pub using @dev {
  decode_ws_frame,
  diff_snapshots,
  snapshot_fs,
  trait VitePlugin,
  type DevServer,
  type HmrEvent,
}

///|
pub using @bundle {
  build_bundle,
  crc32_hex,
  default_options,
  encode_utf8,
  hashed_filename,
  rewrite_html,
  type Asset,
  type BundleManifest,
  type BundleOptions,
  type BundleOutput,
  type EmittedFile,
  type ManifestEntry,
}
