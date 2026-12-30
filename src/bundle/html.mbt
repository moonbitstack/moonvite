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
/// Generates HTML5 preload/modulepreload tags and W3C `SRI` integrity script
/// tags for every emitted `.js` and `.wasm` file in a `BundleOutput`.
pub fn build_preload_tags(output : BundleOutput) -> String {
  let sb = StringBuilder()
  for f in output.files {
    let href = output.manifest.base_url + f.path
    if f.path.has_suffix(".js") || f.path.has_suffix(".mjs") {
      let sri = sri_sha384_attr(f.content[:])
      sb.write_string(
        "<link rel=\"modulepreload\" href=\"\{href}\" integrity=\"\{sri}\" crossorigin>\n",
      )
    } else if f.path.has_suffix(".wasm") {
      let sri = sri_sha384_attr(f.content[:])
      sb.write_string(
        "<link rel=\"preload\" as=\"fetch\" type=\"application/wasm\" href=\"\{href}\" integrity=\"\{sri}\" crossorigin>\n",
      )
    }
  }
  sb.to_string()
}

///|
/// Injects generated preload and `SRI` tags before `</head>` in `html`.
pub fn inject_preload_and_sri(html : String, output : BundleOutput) -> String {
  let tags = build_preload_tags(output)
  if tags == "" {
    return html
  }
  match html.find("</head>") {
    Some(idx) => {
      let head = html[:idx].to_owned()
      let tail = html[idx:].to_owned()
      "\{head}\{tags}\{tail}"
    }
    None => tags + html
  }
}

///|
/// Rewrites CSS `url(...)` asset references using entries from `manifest`.
pub fn rewrite_css_urls(css : String, manifest : BundleManifest) -> String {
  let mut out = css
  for src, entry in manifest.entries {
    let target = manifest.base_url + entry.file
    out = out.replace_all(old="url(\{src})", new="url(\{target})")
    out = out.replace_all(old="url(\"\{src}\")", new="url(\"\{target}\")")
    out = out.replace_all(old="url('\{src}')", new="url('\{target}')")
  }
  out
}
