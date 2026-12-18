import base64
import io
import re

from app.services.resume_text import MAX_PAGES, detect_kind, extract_text, pdf_layout_warnings
from app.services.layout import Box, layout_problems


def prepare(data: bytes, entry: dict) -> dict:
    # 1. Reuse saved pages or extract again
    file = entry.get("file") or {}
    saved = file.get("page_details")
    kind = detect_kind(data)
    if saved:
        pages = [dict(page) for page in saved]
        problems = list(file.get("warnings", []))
        method = file["method"]
    else:
        extracted = extract_text(data)
        pages = extracted.page_details or [{"number": 1, "text": extracted.text, "boxes": [], "confidence": None}]
        problems = list(extracted.warnings)
        method = extracted.method
    # 2. Render page images and check layout
    images = []
    if kind == "pdf":
        import pymupdf

        with pymupdf.open(stream=data, filetype="pdf") as document:
            pdf_pages = [document[index] for index in range(min(len(document), MAX_PAGES))]
            if saved:
                problems.extend(pdf_layout_warnings(pdf_pages))
            for page in pdf_pages:
                images.append(page.get_pixmap(dpi=100).tobytes("png"))
                boxes = [Box(*line["bbox"], "") for block in page.get_text("dict")["blocks"]
                         for line in block.get("lines", [])]
                problems.extend(layout_problems(boxes))
    elif kind != "docx":
        from PIL import Image, ImageOps

        with Image.open(io.BytesIO(data)) as original:
            image = ImageOps.exif_transpose(original).convert("RGB")
            # Keep previews at most 1600 pixels on each side.
            image.thumbnail((1600, 1600))
            output = io.BytesIO()
            image.save(output, format="PNG")
            images = [output.getvalue()]
    # 3. Check layout problems in page boxes
    for page in pages:
        problems.extend(layout_problems([Box(b["x0"], b["y0"], b["x1"], b["y1"], b["text"])
                                        for b in page["boxes"]]))
    # 4. Attach images to their pages
    for page, image in zip(pages, images):
        page["image"] = base64.b64encode(image).decode("ascii")
    # 5. Find proof lines for skills
    proofs = []
    for skill in (entry.get("profile") or {}).get("skills", []):
        name = skill.get("name", "") if isinstance(skill, dict) else str(skill)
        match = next(((page["number"], line) for page in pages for line in page["text"].splitlines()
                      if name and re.search(r"(?<!\w)" + re.escape(name) + r"(?!\w)", line, re.I)), None)
        proofs.append({"skill": name, "page": match[0] if match else None,
                       "line": match[1] if match else "No matching text found. Check this skill."})
    # 6. Return pages, proofs and problems
    return {"pages": pages, "proofs": proofs, "layout_problems": list(dict.fromkeys(problems)),
            "method": method, "document": base64.b64encode(data).decode("ascii") if kind == "docx" else None,
            "mime_type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document" if kind == "docx" else None}
