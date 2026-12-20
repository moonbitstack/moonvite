///|
/// Facade re-exporting the `cli` configuration, scaffolding, target and
/// template types plus the `cli_spec` command description.
pub using @cli {
  cli_spec,
  run_cli,
  scaffold_project,
  type ProjectConfig,
  type ScaffoldFile,
  type Target,
  type TemplateKind,
  type TemplateSpec,
}

///|
/// Facade re-exporting the `dev` server, plugin contract, filesystem snapshot
/// helpers and HMR event types.
pub using @dev {
  classify_asset_kind,
  decode_ws_frame,
  diff_snapshots,
  snapshot_fs,
  trait VitePlugin,
  type DevServer,
  type HmrEvent,
}

///|
/// Facade re-exporting the `bundle` pipeline: UTF-8 input, CRC-32 hashing,
/// content-hashed names, bundle building and manifest-driven HTML rewriting.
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
