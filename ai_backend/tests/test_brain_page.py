import re
from pathlib import Path

from fastapi.testclient import TestClient

from app.main import app as main_app

PAGE = Path(__file__).resolve().parent.parent / "app" / "agents" / "brain.html"
HTML = PAGE.read_text(encoding="utf-8")


def hits(pattern):
    return [(HTML.count("\n", 0, m.start()) + 1, m.group(0)) for m in pattern.finditer(HTML)]


def test_no_inline_style_attributes_or_calls():
    style_attr = re.compile(r"""<[^>]*\sstyle\s*=\s*["']""", re.IGNORECASE)
    set_style = re.compile(r"""setAttribute\s*\(\s*["']style["']""", re.IGNORECASE)
    bad = hits(style_attr) + hits(set_style)
    assert not bad, f"inline style not allowed under CSP: {bad}"


def test_scripts_and_styles_carry_nonce():
    tags = re.compile(r"<(?:script|style)\b[^>]*>", re.IGNORECASE)
    nonce = re.compile(r"""\snonce\s*=\s*["']__NONCE__["']""")
    # A JSON data block never runs, so it needs no nonce.
    data = re.compile(r"""\stype\s*=\s*["']application/json["']""")
    bad = [(HTML.count("\n", 0, m.start()) + 1, m.group(0))
           for m in tags.finditer(HTML) if not nonce.search(m.group(0)) and not data.search(m.group(0))]
    assert not bad, f"<script>/<style> without nonce=\"__NONCE__\": {bad}"


def test_no_external_resource_references():
    # The SVG namespace is only an identifier and is never fetched.
    svg_ns = "http://www.w3.org/2000/svg"
    load = re.compile(r"<script\b[^>]*\bsrc\s*=|<link\b|@import\b|url\(\s*['\"]?\s*https?:", re.IGNORECASE)
    url = re.compile(r"""https?://[^\s'\"`)]+""", re.IGNORECASE)
    bad = hits(load) + [(line, u) for line, u in hits(url) if u != svg_ns]
    assert not bad, f"external resource references not allowed (use __CONFIG__): {bad}"


def test_no_inline_event_handlers_or_javascript_urls():
    handler = re.compile(r"<[a-zA-Z][^<>]*\s+on[a-z]+\s*=", re.IGNORECASE)
    js_url = re.compile(r"javascript\s*:", re.IGNORECASE)
    bad = hits(handler) + hits(js_url)
    assert not bad, f"inline handlers and javascript: URLs are blocked by CSP: {bad}"


def test_config_and_nonce_placeholders_present():
    for placeholder in ("__NONCE__", "__CONFIG__"):
        assert placeholder in HTML, f"{placeholder} placeholder missing from brain.html"


def test_reduced_motion_stops_animations():
    rule = re.search(
        r"@media[^{]*prefers-reduced-motion\s*:\s*reduce[^{]*\{((?:[^{}]|\{[^{}]*\})*)\}", HTML, re.IGNORECASE)
    assert rule, "missing @media (prefers-reduced-motion: reduce) rule"
    body = rule.group(1)
    assert re.search(r"animation[^;}]*:\s*(?:none|0)", body, re.IGNORECASE), (
        f"reduced-motion rule does not turn animations off: {body.strip()!r}")


def test_html_sinks_only_with_escape_helper():
    # HTML sinks are allowed only on lines that call a function with "escape" in its name.
    sink = re.compile(r"\b(?:innerHTML|outerHTML|insertAdjacentHTML)\b")
    defs = re.findall(r"(?:function\s+(\w*escape\w*)|(?:const|let|var)\s+(\w*escape\w*)\s*=)", HTML, re.IGNORECASE)
    helpers = {name for pair in defs for name in pair if name}
    bad = []
    for n, line in enumerate(HTML.splitlines(), 1):
        if not sink.search(line):
            continue
        if not any(re.search(rf"\b{re.escape(h)}\s*\(", line) for h in helpers):
            bad.append((n, line.strip()))
    assert not bad, f"HTML sink without escape helper: {bad}"


def test_served_page_csp_has_no_unsafe_inline():
    response = TestClient(main_app).get("/brain")
    assert response.status_code == 200, response.text
    policy = response.headers.get("content-security-policy", "")
    assert policy, "/brain response is missing Content-Security-Policy"
    assert "unsafe-inline" not in policy, f"CSP must not allow unsafe-inline: {policy}"
