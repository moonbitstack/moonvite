#!/usr/bin/env python3
"""Generate docs/api.html from every published package's pkg.generated.mbti and
the `///` doc comments in its sources, then refresh data-src counters in docs.

The output is deterministic: running twice produces identical bytes, and CI
runs the script and checks `git diff --exit-code`.
"""

from __future__ import annotations

import html
import re
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
SRC = ROOT / "src"

SECTIONS = ["Values", "Errors", "Types and methods", "Type aliases", "Traits"]
PACKAGE_ORDER = [
    "moonbitstack/moonvite",
    "moonbitstack/moonvite/cli",
    "moonbitstack/moonvite/graph",
    "moonbitstack/moonvite/dev",
    "moonbitstack/moonvite/bundle",
    "moonbitstack/moonvite/analyze",
    "moonbitstack/moonvite/laws",
    "moonbitstack/moonvite/cmd/moonvite",
    "moonbitstack/moonvite/cmd/mvite",
    "moonbitstack/moonvite/cmd/mvt",
]

KIND_CLASS = {
    "fn": "k-fn",
    "let": "k-let",
    "struct": "k-type",
    "enum": "k-type",
    "error": "k-err",
    "trait": "k-type",
    "impl": "k-impl",
    "reexport": "k-reexport",
    "item": "k-type",
}

KIND_LABEL = {
    "fn": "fn",
    "let": "let",
    "struct": "struct",
    "enum": "enum",
    "error": "error",
    "trait": "trait",
    "impl": "impl",
    "reexport": "re-export",
    "item": "item",
}


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def inline_doc(text: str) -> str:
    escaped = html.escape(text)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    return escaped


def render_doc(text: Optional[str]) -> str:
    if not text or not text.strip():
        return '<p><span class="none">No description.</span></p>'
    out: List[str] = []
    for para in [p.strip() for p in re.split(r"\n\s*\n", text.strip()) if p.strip()]:
        joined = " ".join(line.strip() for line in para.splitlines() if line.strip())
        out.append(f"<p>{inline_doc(joined)}</p>")
    return "".join(out)


def package_description(pkg_dir: Path) -> str:
    pkg = pkg_dir / "moon.pkg"
    if not pkg.exists():
        return ""
    lines: List[str] = []
    for raw in pkg.read_text(encoding="utf-8").splitlines():
        stripped = raw.strip()
        if stripped.startswith("//"):
            text = stripped[2:].strip()
            if text:
                lines.append(text)
        elif stripped == "":
            continue
        else:
            break
    return " ".join(lines).strip()


def collect_docs(pkg_dir: Path) -> Tuple[Dict[str, str], Dict[str, str]]:
    """Return (item docs, member docs) from a package's non-test sources."""
    item_docs: Dict[str, str] = {}
    member_docs: Dict[str, str] = {}
    for path in sorted(pkg_dir.glob("*.mbt")):
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        pending: List[str] = []
        depth = 0
        current_type: Optional[str] = None
        type_kind: Optional[str] = None
        for raw in lines:
            stripped = raw.strip()
            if stripped.startswith("///"):
                if stripped == "///|":
                    continue
                text = stripped[3:]
                if text.startswith(" "):
                    text = text[1:]
                if depth == 0 or current_type is not None:
                    pending.append(text)
                continue
            if stripped == "" or stripped.startswith("//"):
                continue
            if stripped.startswith("#"):
                continue
            if depth == 0:
                m_type = re.match(
                    r"^\s*pub(?:\([a-z]+\))?\s+(struct|enum|suberror|trait)\s+([A-Za-z0-9_]+)",
                    raw,
                )
                m_fn = re.match(
                    r"^\s*pub(?:\([a-z]+\))?\s+(?:async\s+)?fn\s+(?:\[[^\]]*\]\s*)?([A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)?)",
                    raw,
                )
                m_let = re.match(r"^\s*pub\s+let\s+([A-Za-z0-9_]+)", raw)
                m_using = re.match(r"^\s*pub\s+using\s+@(\w+)", raw)
                m_impl = re.match(r"^\s*pub\s+impl\s+(.+?)\s*$", raw)
                doc = "\n".join(pending).strip() if pending else ""
                pending = []
                if m_type:
                    kind, name = m_type.group(1), m_type.group(2)
                    if doc:
                        item_docs[name] = doc
                    delta = raw.count("{") - raw.count("}")
                    if delta > 0:
                        depth = delta
                        current_type = name
                        type_kind = kind
                    continue
                if m_fn:
                    if doc:
                        item_docs[m_fn.group(1)] = doc
                elif m_let:
                    if doc:
                        item_docs[m_let.group(1)] = doc
                elif m_using:
                    if doc:
                        item_docs["using:@" + m_using.group(1)] = doc
                elif m_impl:
                    impl_head = m_impl.group(1).split(" with ")[0].replace("{", "").strip()
                    key = "impl " + re.sub(r"\s+", " ", impl_head)
                    if doc:
                        item_docs[key] = doc
                elif doc:
                    item_docs.setdefault("decl:" + stripped, doc)
                depth = raw.count("{") - raw.count("}")
                current_type = None
                type_kind = None
                continue
            if current_type is not None:
                if stripped.startswith("}"):
                    depth += raw.count("{") - raw.count("}")
                    if depth <= 0:
                        current_type = None
                        type_kind = None
                        pending = []
                    continue
                doc = "\n".join(pending).strip() if pending else ""
                pending = []
                if doc:
                    if type_kind == "trait":
                        m = re.match(r"^\s*(?:pub\s+)?fn\s+([A-Za-z0-9_]+)", raw)
                        if m:
                            member_docs[f"{current_type}.{m.group(1)}"] = doc
                    elif type_kind in ("enum", "suberror"):
                        m = re.match(r"^\s*([A-Z][A-Za-z0-9_]*)", raw)
                        if m:
                            member_docs[f"{current_type}.{m.group(1)}"] = doc
                    else:
                        m = re.match(
                            r"^\s*(?:mut\s+)?([a-z_][A-Za-z0-9_]*)\s*:", raw
                        )
                        if m:
                            member_docs[f"{current_type}.{m.group(1)}"] = doc
                depth += raw.count("{") - raw.count("}")
                if depth <= 0:
                    current_type = None
                    type_kind = None
                    pending = []
                continue
            depth += raw.count("{") - raw.count("}")
    return item_docs, member_docs


def parse_members(kind: str, name: str, body_lines: List[str]) -> List[Dict[str, str]]:
    members: List[Dict[str, str]] = []
    if kind == "struct":
        for line in body_lines:
            m = re.match(r"^\s*(?:mut\s+)?([a-z_][A-Za-z0-9_]*)\s*:\s*(.+?),?\s*$", line)
            if m:
                members.append(
                    {
                        "name": m.group(1),
                        "sig": f"{m.group(1)} : {m.group(2).rstrip(',').strip()}",
                    }
                )
    elif kind in ("enum", "error"):
        for line in body_lines:
            s = line.strip().rstrip(",")
            if not s or s == "}":
                continue
            m = re.match(r"^([A-Z][A-Za-z0-9_]*)(\(.*\))?$", s)
            if m:
                members.append({"name": m.group(1), "sig": s})
    elif kind == "trait":
        current: List[str] = []
        current_name = ""
        for line in body_lines:
            s = line.strip()
            if not s or s == "}":
                continue
            if s.startswith("fn ") or s.startswith("pub fn "):
                if current and current_name:
                    members.append(
                        {"name": current_name, "sig": " ".join(current).strip()}
                    )
                current = [s]
                m = re.match(r"^(?:pub\s+)?fn\s+([A-Za-z0-9_]+)", s)
                current_name = m.group(1) if m else ""
            elif current:
                current.append(s)
        if current and current_name:
            members.append({"name": current_name, "sig": " ".join(current).strip()})
    return members


def classify_item(block: List[str]) -> Optional[Dict[str, object]]:
    non_attr = [l for l in block if not l.strip().startswith("#")]
    if not non_attr:
        return None
    first = non_attr[0].strip()
    signature = "\n".join(l.rstrip() for l in non_attr).strip("\n")
    m = re.match(r"^pub\s+using\s+@(\w+)\s+\{(type|trait)\s+([A-Za-z0-9_]+)\}", first)
    if m:
        return {
            "kind": "reexport",
            "name": m.group(3),
            "signature": first,
            "members": [],
            "doc_key": "using:@" + m.group(1),
        }
    m = re.match(r"^pub(?:\([a-z]+\))?\s+(struct|enum|suberror|trait)\s+([A-Za-z0-9_]+)", first)
    if m:
        raw_kind, name = m.group(1), m.group(2)
        kind = "error" if raw_kind == "suberror" else raw_kind
        body = non_attr[1:]
        if body and body[-1].strip() == "}":
            body = body[:-1]
        return {
            "kind": kind,
            "name": name,
            "signature": signature,
            "members": parse_members(kind, name, body),
            "doc_key": name,
        }
    m = re.match(
        r"^pub(?:\([a-z]+\))?\s+(?:async\s+)?fn\s+(?:\[[^\]]*\]\s*)?([A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)?)",
        first,
    )
    if m:
        return {
            "kind": "fn",
            "name": m.group(1),
            "signature": signature,
            "members": [],
            "doc_key": m.group(1),
        }
    m = re.match(r"^pub\s+let\s+([A-Za-z0-9_]+)", first)
    if m:
        return {
            "kind": "let",
            "name": m.group(1),
            "signature": signature,
            "members": [],
            "doc_key": m.group(1),
        }
    m = re.match(r"^pub\s+impl\s+(.+)$", first)
    if m:
        name = re.sub(r"\s+", " ", m.group(1).strip())
        return {
            "kind": "impl",
            "name": name,
            "signature": signature,
            "members": [],
            "doc_key": "impl " + name,
        }
    return {
        "kind": "item",
        "name": first,
        "signature": signature,
        "members": [],
        "doc_key": "decl:" + first,
    }


def parse_mbti(pkg_dir: Path) -> Dict[str, object]:
    text = (pkg_dir / "pkg.generated.mbti").read_text(encoding="utf-8")
    pkg_name = ""
    for line in text.splitlines():
        if line.startswith("package "):
            pkg_name = line.split('"')[1]
            break
    raw_sections: Dict[str, List[str]] = {s: [] for s in SECTIONS}
    current: Optional[str] = None
    for raw in text.splitlines():
        line = raw.rstrip()
        if line.startswith("// "):
            header = line[3:].strip()
            if header in raw_sections:
                current = header
                continue
            if current is not None:
                raw_sections[current].append(line)
            continue
        if current is not None:
            raw_sections[current].append(line)

    items: List[Dict[str, object]] = []
    for section in SECTIONS:
        blocks: List[List[str]] = []
        pending_attrs: List[str] = []
        buf: Optional[List[str]] = None
        depth = 0
        for raw in raw_sections[section]:
            s = raw.strip()
            if s == "" or s.startswith("//"):
                continue
            if buf is None:
                if s.startswith("#"):
                    pending_attrs.append(raw)
                    continue
                if re.match(r"^pub(?:\([a-z]+\))?\s", s):
                    buf = pending_attrs + [raw]
                    pending_attrs = []
                    depth = raw.count("{") - raw.count("}")
                    if depth <= 0:
                        blocks.append(buf)
                        buf = None
                        depth = 0
                    continue
                if raw[:1].isspace() and blocks and not pending_attrs:
                    blocks[-1].append(raw)
                    continue
                continue
            buf.append(raw)
            depth += raw.count("{") - raw.count("}")
            if depth <= 0:
                blocks.append(buf)
                buf = None
                depth = 0
        if buf is not None and buf:
            blocks.append(buf)
        for block in blocks:
            item = classify_item(block)
            if item is None:
                continue
            item["section"] = section
            items.append(item)
    item_docs, member_docs = collect_docs(pkg_dir)
    return {
        "package": pkg_name,
        "dir": pkg_dir,
        "desc": package_description(pkg_dir),
        "items": items,
        "docs": item_docs,
        "member_docs": member_docs,
    }


def target_count(packages: List[Dict[str, object]]) -> int:
    for pkg in packages:
        for item in pkg["items"]:
            if item["name"] == "Target" and item["kind"] == "enum":
                return len(item["members"])
    return 0


def refresh_data_src(values: Dict[str, str]) -> None:
    pattern = re.compile(
        r'(<([A-Za-z][A-Za-z0-9]*)\b[^>]*\bdata-src="([^"]+)"[^>]*>)(.*?)(</\2>)',
        re.S,
    )

    def repl(match: re.Match) -> str:
        key = match.group(3)
        if key not in values:
            return match.group(0)
        return f"{match.group(1)}{values[key]}{match.group(5)}"

    for page in sorted(DOCS.glob("*.html")):
        text = page.read_text(encoding="utf-8")
        new = pattern.sub(repl, text)
        if new != text:
            page.write_text(new, encoding="utf-8", newline="\n")


def main() -> int:
    index = (DOCS / "index.html").read_text(encoding="utf-8")
    head_end = index.index("</head>")
    head = index[:head_end]
    head = re.sub(r"<title>.*?</title>", "<title>API reference — moonvite</title>", head, count=1, flags=re.S)
    head = re.sub(
        r'<meta name="description" content="[^"]*">',
        '<meta name="description" content="Every public type, function, value, error, trait and impl in moonvite, generated from package interfaces and source doc comments.">',
        head,
        count=1,
    )
    header_start = index.index('<a class="skip-link"')
    header_end = index.index("</header>") + len("</header>")
    header = index[header_start:header_end]
    header = header.replace(
        '<a class="nav-key is-current" href="./index.html" aria-current="page">Home</a>',
        '<a class="nav-key" href="./index.html">Home</a>',
    )
    header = header.replace(
        '<a class="nav-key" href="./api.html">API</a>',
        '<a class="nav-key is-current" href="./api.html" aria-current="page">API</a>',
    )
    foot_start = index.index('<footer class="rack-foot">')
    foot_end = index.index("</footer>") + len("</footer>")
    footer = index[foot_start:foot_end]

    mbti_files = sorted(
        p for p in SRC.rglob("pkg.generated.mbti") if "examples" not in p.relative_to(SRC).parts
    )
    packages: List[Dict[str, object]] = []
    for mbti in mbti_files:
        pkg = parse_mbti(mbti.parent)
        packages.append(pkg)
    order = {name: idx for idx, name in enumerate(PACKAGE_ORDER)}
    packages.sort(key=lambda p: (order.get(str(p["package"]), 999), str(p["package"])))
    if not packages:
        print("gen_api: no packages found", file=sys.stderr)
        return 1

    mod_text = (ROOT / "moon.mod").read_text(encoding="utf-8")
    m_ver = re.search(r'^version\s*=\s*"([^"]+)"', mod_text, re.M)
    version = m_ver.group(1) if m_ver else "0.0.0"

    global_docs: Dict[str, str] = {}
    for pkg in packages:
        for key, doc in pkg["docs"].items():  # type: ignore[union-attr]
            if key.startswith("using:@") or "::" in key or key.startswith("impl "):
                continue
            if doc and key not in global_docs:
                global_docs[key] = doc

    total_items = 0
    kind_counts: Dict[str, int] = {}
    package_sections: List[str] = []
    sidebar_links: List[str] = []
    used_anchors: Dict[str, int] = {}

    for pidx, pkg in enumerate(packages, start=1):
        pkg_name = str(pkg["package"])
        items: List[Dict[str, object]] = pkg["items"]  # type: ignore[assignment]
        docs: Dict[str, str] = pkg["docs"]  # type: ignore[assignment]
        member_docs: Dict[str, str] = pkg["member_docs"]  # type: ignore[assignment]
        short = pkg_name.replace("moonbitstack/", "")
        scope = short.replace("moonvite/", "").replace("/", "-") or "root"
        pkg_anchor = "pkg-" + slug(short)
        count = len(items)
        total_items += count
        for item in items:
            kind = str(item["kind"])
            kind_counts[kind] = kind_counts.get(kind, 0) + 1

        body_parts: List[str] = []
        sidebar_items: List[str] = []
        if count == 0:
            body_parts.append(
                '<div class="api-list"><p class="api-empty">Executable package with no published declarations.</p></div>\n'
            )
        section_order = [s for s in SECTIONS if any(i["section"] == s for i in items)]
        for section in section_order:
            section_items = [i for i in items if i["section"] == section]
            body_parts.append(
                f'<div class="api-section-label">{html.escape(section)}</div>\n<div class="api-list">\n'
            )
            for item in section_items:
                kind = str(item["kind"])
                name = str(item["name"])
                sig = str(item["signature"])
                anchor_base = f"{scope}-{slug(name)}"
                anchor = anchor_base
                if anchor in used_anchors:
                    used_anchors[anchor_base] += 1
                    anchor = f"{anchor_base}-{used_anchors[anchor_base]}"
                else:
                    used_anchors[anchor_base] = 1
                doc = docs.get(str(item["doc_key"])) or global_docs.get(name) or ""
                if kind == "reexport":
                    doc = global_docs.get(name) or doc
                kind_class = KIND_CLASS.get(kind, "k-type")
                kind_label = KIND_LABEL.get(kind, kind)
                display = name if kind != "impl" else f"impl {name}"

                members_html = ""
                members = item["members"]  # type: ignore[assignment]
                if members:
                    rows = []
                    for member in members:  # type: ignore[union-attr]
                        mname = str(member["name"])
                        mdoc = member_docs.get(f"{name}.{mname}")
                        doc_html = inline_doc(mdoc) if mdoc else ""
                        rows.append(
                            '<div class="api-member">'
                            f'<code>{html.escape(str(member["sig"]))}</code>'
                            f"<span>{doc_html}</span>"
                            "</div>"
                        )
                    members_html = '<div class="api-members">' + "".join(rows) + "</div>"

                search = f"{pkg_name} {name} {sig} {doc}"
                for member in members:  # type: ignore[union-attr]
                    mdoc = member_docs.get(f"{name}.{member['name']}")
                    search += f" {member['name']} {member['sig']} {mdoc or ''}"
                body_parts.append(
                    f'<article class="api-item" id="{anchor}" data-search="{html.escape(search)}">'
                    '<div class="api-item-head">'
                    f'<span class="api-kind {kind_class}">{html.escape(kind_label)}</span>'
                    f'<span class="api-anchor">#{anchor}</span>'
                    "</div>"
                    f'<pre class="api-sig scroll"><code>{html.escape(sig)}</code></pre>'
                    f'<div class="api-doc">{render_doc(doc)}{members_html}</div>'
                    "</article>\n"
                )
                sidebar_items.append(f'<a class="side-item" href="#{anchor}">{html.escape(display)}</a>')
            body_parts.append("</div>\n")

        sidebar_links.append(
            f'<a class="pkg-link" href="#{pkg_anchor}">{html.escape(short)}<span>{count}</span></a>\n'
        )
        if sidebar_items:
            sidebar_links.append(
                '<div class="side-group"><span class="micro">'
                + html.escape(short)
                + "</span>"
                + "".join(sidebar_items)
                + "</div>\n"
            )
        pkg_desc = str(pkg["desc"])
        package_sections.append(
            f'<section class="api-package" id="{pkg_anchor}">\n'
            '<header class="pkg-head">'
            f'<span class="pkg-index">{pidx:02d}</span>'
            f"<h2>{html.escape(pkg_name).replace('/', '/<wbr>')}</h2>"
            f'<span class="pkg-source">{count} items</span>'
            "</header>\n"
            + (f'<p class="pkg-desc">{inline_doc(pkg_desc)}</p>\n' if pkg_desc else "")
            + "".join(body_parts)
            + "</section>\n"
        )

    kind_summary = " · ".join(
        f"{kind_counts[k]} {label}"
        for k, label in [
            ("struct", "structs"),
            ("enum", "enums"),
            ("error", "errors"),
            ("fn", "functions"),
            ("let", "values"),
            ("trait", "traits"),
            ("impl", "impls"),
            ("reexport", "re-exports"),
        ]
        if kind_counts.get(k)
    )

    body = f'''<main id="main">
<div class="api-layout">
  <aside class="api-side scroll" aria-label="API navigation">
    <div class="side-filter plate">
      <label class="micro" for="apiFilter">FILTER ITEMS</label>
      <input class="field" id="apiFilter" type="search" placeholder="Filter by name…" autocomplete="off" spellcheck="false">
      <span class="micro"><b id="apiCount" data-total="{total_items}">{total_items}</b> items indexed</span>
    </div>
    <nav aria-label="Packages">
      {"".join(sidebar_links)}
    </nav>
  </aside>

  <div class="api-main">
    <header class="api-mast plate">
      <div class="api-mast-grid">
        <div>
          <p class="eyebrow"><span class="eyebrow-key">API REFERENCE</span>generated from pkg.generated.mbti</p>
          <h1>Every name,<br><span class="hot">on the panel.</span></h1>
          <p>This page is generated from each package's <code>pkg.generated.mbti</code> and the <code>///</code> comments above the declarations. Every public type, function, value, error, trait and impl emitted by the compiler appears below.</p>
          <div class="api-meta-row">
            <span class="meta-chip">version <b data-src="version">{version}</b></span>
            <span class="meta-chip"><b>{len(packages)}</b> packages</span>
            <span class="meta-chip"><b>{total_items}</b> public items</span>
            <span class="meta-chip">{html.escape(kind_summary)}</span>
          </div>
        </div>
        <div class="title-block" aria-label="Document title block">
          <div class="title-block-row"><span>Project</span><span>moonvite</span></div>
          <div class="title-block-row"><span>Sheet</span><span>API · 01/01</span></div>
          <div class="title-block-row"><span>Revision</span><span>{version}</span></div>
          <div class="title-block-row"><span>Packages</span><span>{len(packages)}</span></div>
          <div class="title-block-row"><span>Items</span><span>{total_items}</span></div>
        </div>
      </div>
    </header>

    {"".join(package_sections)}
    <p class="api-empty" id="apiEmpty" hidden>No public item matches that filter.</p>
  </div>
</div>
</main>'''

    api_html = (
        head
        + "\n<body>\n"
        + header
        + "\n"
        + body
        + "\n"
        + footer
        + "\n</body>\n</html>\n"
    )
    (DOCS / "api.html").write_text(api_html, encoding="utf-8", newline="\n")
    refresh_data_src(
        {
            "version": version,
            "packages": str(len(packages)),
            "api_items": str(total_items),
            "targets": str(target_count(packages)),
        }
    )
    print(
        f"gen_api: wrote docs/api.html ({len(packages)} packages, {total_items} items, version {version})"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
