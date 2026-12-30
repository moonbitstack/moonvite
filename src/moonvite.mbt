///|
/// Facade re-exporting the `cli` configuration, scaffolding, target and
/// template types plus the `cli_spec` command description.
pub using @cli {
  cli_spec,
  pkg_version,
  run_cli,
  run_cli_with_fs,
  scaffold_project,
  type BudgetSpec,
  type ProjectConfig,
  type ProxyEntry,
  type ScaffoldFile,
  type Target,
  type TemplateKind,
  type TemplateSpec,
}

///|
/// Facade re-exporting the `graph` incremental package dependency graph and
/// compiler driver contract.
pub using @graph {
  build_pkg_graph,
  incremental_build,
  parse_diagnostics,
  parse_pkg_imports,
  trait CompilerDriver,
  type BuildDiagnostic,
  type BuildRequest,
  type BuildResult,
  type MockDriver,
  type PkgGraph,
  type PkgNode,
}

///|
/// Facade re-exporting the `dev` server, plugin contract, filesystem snapshot
/// helpers, proxy rules, and HMR event types.
pub using @dev {
  build_proxy_headers,
  classify_asset_kind,
  decode_ws_frame,
  diff_snapshots,
  hmr_client_script,
  is_sse_request,
  is_ws_upgrade,
  match_proxy_rule,
  rewrite_proxy_path,
  snapshot_fs,
  trait VitePlugin,
  type DevConfig,
  type DevServer,
  type HmrEvent,
  type HmrHub,
  type ProxyRule,
  type WatchEvent,
  type Watcher,
}

///|
/// Facade re-exporting the `bundle` pipeline: UTF-8 input, CRC-32 hashing,
/// content-hashed names, bundle building, SRI, Wasm stripping and HTML rewriting.
pub using @bundle {
  base64_encode,
  build_bundle,
  build_preload_tags,
  crc32_hex,
  default_options,
  encode_utf8,
  hashed_filename,
  inject_preload_and_sri,
  prune_unreferenced_assets,
  rewrite_css_urls,
  rewrite_html,
  sha384,
  source_map_v3,
  sri_sha384_attr,
  strip_wasm_custom_sections,
  type Asset,
  type BundleManifest,
  type BundleOptions,
  type BundleOutput,
  type EmittedFile,
  type ManifestEntry,
}

///|
/// Facade re-exporting the `analyze` bundle size reporting, SVG treemap and
/// budget enforcement gates.
pub using @analyze {
  analyze_bundle,
  enforce_budget,
  type AssetReport,
  type BudgetPolicy,
  type BudgetViolation,
  type BundleReport,
}
