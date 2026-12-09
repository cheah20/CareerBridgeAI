"""Adds the shared pop-up script to every page in contrib/fiqz.

Run once, from the contrib/fiqz folder:   python add_popup.py
Safe to run again: pages that already have the line are skipped.
"""
import re
from pathlib import Path

LINE = '<script src="../_shared/popup.js"></script>'
here = Path(__file__).resolve().parent

if not (here / "_shared" / "popup.js").exists():
    raise SystemExit("Missing _shared/popup.js. Put it in contrib/fiqz/_shared/ first.")

for page in sorted(here.glob("[0-9][0-9]-*/index.html")):
    html = page.read_text(encoding="utf-8")
    if "_shared/popup.js" in html:
        print("already has it :", page.parent.name)
        continue
    m = re.search(r"^([ \t]*)<script\b[^>]*\bsrc=", html, re.M)   # before the first <script src=...>
    if m:
        html = html[:m.start()] + m.group(1) + LINE + "\n" + html[m.start():]
    elif "</body>" in html:
        html = html.replace("</body>", "  " + LINE + "\n</body>", 1)
    else:
        print("skipped (no </body>):", page.parent.name)
        continue
    page.write_text(html, encoding="utf-8")
    print("added          :", page.parent.name)
