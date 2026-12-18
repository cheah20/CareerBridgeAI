"""Extract plain text from an uploaded resume, choosing the method by file type."""

from __future__ import annotations

import io
import os
import logging
import re
import threading
import zipfile
from dataclasses import dataclass, field
from enum import StrEnum

from app.services.layout import Box, order_boxes, to_text

# Cap upload size at 10 MB so one file cannot use too much memory.
MAX_FILE_BYTES = 10 * 1024 * 1024
# Resumes are short, so pages beyond this are skipped to protect the server.
MAX_PAGES = 10
# A PDF page with fewer characters than this is read as a scan.
MIN_TEXT_CHARS_PER_PAGE = 40
OCR_RENDER_DPI = 200
# Large photos are scaled down before OCR to keep it fast.
MAX_IMAGE_SIDE = 3000


class FileKind(StrEnum):
    PDF = "pdf"
    DOCX = "docx"
    JPEG = "jpeg"
    PNG = "png"
    WEBP = "webp"


class UnsupportedFile(ValueError):
    """The file cannot be read as a resume. The message is safe to show users."""


@dataclass(frozen=True)
class ExtractedText:
    text: str
    kind: FileKind
    # How the text was read: pdf-text, pdf-ocr, pdf-mixed, docx or image-ocr.
    method: str
    pages: int = 1
    ocr_pages: int = 0
    # Average confidence of OCR lines, between 0 and 1.
    ocr_confidence: float | None = None
    warnings: list[str] = field(default_factory=list)
    page_details: list[dict] = field(default_factory=list)


def detect_kind(data: bytes) -> FileKind:
    """Identify the file type from its first bytes."""
    if data.startswith(b"%PDF-"):
        return FileKind.PDF
    if data.startswith(b"\xff\xd8\xff"):
        return FileKind.JPEG
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return FileKind.PNG
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return FileKind.WEBP
    if data.startswith(b"PK\x03\x04"):
        try:
            with zipfile.ZipFile(io.BytesIO(data)) as z:
                if "word/document.xml" in z.namelist():
                    return FileKind.DOCX
        except zipfile.BadZipFile:
            pass
    raise UnsupportedFile("Unsupported file type. Please upload a PDF, DOCX, JPG or PNG file.")


def extract_text(data: bytes) -> ExtractedText:
    """Read a resume file and return its text plus how it was read."""
    if not data:
        raise UnsupportedFile("The file is empty.")
    if len(data) > MAX_FILE_BYTES:
        raise UnsupportedFile("The file is larger than 10 MB.")

    kind = detect_kind(data)
    if kind is FileKind.PDF:
        result = _from_pdf(data)
    elif kind is FileKind.DOCX:
        result = _from_docx(data)
    else:
        result = _from_image(data, kind)

    if not result.text.strip():
        raise UnsupportedFile("No text could be found in this file. Please upload a clearer copy or enter your details manually.")
    return result


# PDF extraction

def _from_pdf(data: bytes) -> ExtractedText:
    import pymupdf

    # 1. Open and validate the PDF
    try:
        doc = pymupdf.open(stream=data, filetype="pdf")
    except Exception as exc:
        raise UnsupportedFile("This PDF could not be opened. It may be damaged.") from exc
    with doc:
        if doc.needs_pass:
            raise UnsupportedFile("This PDF is password-protected. Please upload a copy without a password.")

        # 2. Limit pages and check layout
        warnings = []
        page_count = doc.page_count
        if page_count > MAX_PAGES:
            warnings.append(f"Only the first {MAX_PAGES} of {page_count} pages were read.")

        texts, scores, ocr_pages = [], [], 0
        details = []
        pdf_pages = [doc[index] for index in range(min(page_count, MAX_PAGES))]
        warnings.extend(pdf_layout_warnings(pdf_pages))
        # 3. Read text or OCR each page
        for page in pdf_pages:
            text = _pdf_page_text(page)
            if len(text.strip()) >= MIN_TEXT_CHARS_PER_PAGE:
                texts.append(text)
                details.append({"number": len(details) + 1, "text": _clean(text), "boxes": [], "confidence": None})
                continue
            # Scanned pages have little text, so render them for OCR.
            png = page.get_pixmap(dpi=OCR_RENDER_DPI).tobytes("png")
            ocr_text, ocr_scores, boxes = _ocr(_image_array(png))
            details.append({"number": len(details) + 1, "text": _clean(ocr_text), "boxes": boxes, "confidence": _mean(ocr_scores)})
            texts.append(ocr_text)
            scores.extend(ocr_scores)
            ocr_pages += 1

    # 4. Summarise method and confidence
    read_pages = min(page_count, MAX_PAGES)
    method = "pdf-text" if ocr_pages == 0 else "pdf-ocr" if ocr_pages == read_pages else "pdf-mixed"
    return ExtractedText(
        text=_clean("\n\n".join(texts)),
        kind=FileKind.PDF,
        method=method,
        pages=read_pages,
        ocr_pages=ocr_pages,
        ocr_confidence=_mean(scores),
        warnings=warnings,
        page_details=details,
    )


def pdf_layout_warnings(pages) -> list[str]:
    # 1. Count words, rows and wide gaps
    word_count = line_count = wide_lines = 0
    has_table = False
    for page in pages:
        has_table = has_table or bool(page.find_tables().tables)
        words = sorted(page.get_text("words"), key=lambda word: word[1])
        word_count += len(words)
        rows = []
        for word in words:
            # Words within about 4.5 points of the row start belong to that row.
            if not rows or word[1] - rows[-1][0][1] > 4.5:
                rows.append([])
            rows[-1].append(word)
        line_count += len(rows)
        for row in rows:
            row.sort(key=lambda word: word[0])
            # A gap wider than a tenth of the page width looks like a column.
            if any(right[0] - left[2] > page.rect.width * 0.10 for left, right in zip(row, row[1:])):
                wide_lines += 1

    # 2. Warn about layout problems
    warnings = []
    # Tables or wide gaps on 15% of rows mean columns.
    if has_table or (line_count and wide_lines * 100 >= line_count * 15):
        warnings.append("Two-column or table layout found: some screening systems read it out of order.")
    # Fewer than 40 words are easy for screening systems to miss.
    if word_count < 40:
        warnings.append("Fewer than 40 words can be selected. Some screening systems may miss parts of this PDF.")
    return warnings


def _pdf_page_text(page) -> str:
    """Text lines of a PDF page in reading order, column by column."""
    boxes = []
    for block in page.get_text("dict")["blocks"]:
        row = None
        for line in block.get("lines", []):
            text = "".join(span["text"] for span in line["spans"]).strip()
            if not text:
                continue
            x0, y0, x1, y1 = line["bbox"]
            h = max(y1 - y0, 1)
            # Justified text may store each word as a line, so join words on one row.
            if row and abs(row.y0 - y0) < 0.5 * h and abs(row.y1 - y1) < 0.5 * h and 0 <= x0 - row.x1 < 2 * h:
                row = Box(row.x0, min(row.y0, y0), x1, max(row.y1, y1), f"{row.text} {text}")
                continue
            if row:
                boxes.append(row)
            row = Box(x0, y0, x1, y1, text)
        if row:
            boxes.append(row)
    return to_text(order_boxes(boxes))


# DOCX extraction

def _from_docx(data: bytes) -> ExtractedText:
    import docx

    try:
        document = docx.Document(io.BytesIO(data))
    except Exception as exc:
        raise UnsupportedFile("This Word document could not be opened. It may be damaged.") from exc

    parts = [p.text for p in document.paragraphs]
    # Many resume templates put skills or dates in tables.
    for table in document.tables:
        for row in table.rows:
            cells = [c.text.strip() for c in row.cells]
            # Merged cells repeat in the row, so keep each cell once.
            parts.append(" | ".join(dict.fromkeys(c for c in cells if c)))
    return ExtractedText(text=_clean("\n".join(parts)), kind=FileKind.DOCX, method="docx")


# Image OCR

def _from_image(data: bytes, kind: FileKind) -> ExtractedText:
    try:
        image = _image_array(data)
    except Exception as exc:
        raise UnsupportedFile("This image could not be opened. It may be damaged.") from exc
    text, scores, boxes = _ocr(image)
    warnings = []
    confidence = _mean(scores)
    # Below 0.8 confidence the image is likely hard to read.
    if confidence is not None and confidence < 0.8:
        warnings.append("The image is hard to read. Please check the extracted text, or upload a clearer copy.")
    return ExtractedText(
        text=_clean(text), kind=kind, method="image-ocr", ocr_pages=1, ocr_confidence=confidence, warnings=warnings,
        page_details=[{"number": 1, "text": _clean(text), "boxes": boxes, "confidence": confidence}]
    )


def _image_array(data: bytes):
    import numpy as np
    from PIL import Image, ImageOps

    with Image.open(io.BytesIO(data)) as img:
        # Phone photos may be stored rotated, so fix the orientation.
        img = ImageOps.exif_transpose(img)
        img = img.convert("RGB")
        img.thumbnail((MAX_IMAGE_SIDE, MAX_IMAGE_SIDE))
        return np.array(img)


_ocr_engine = None
_ocr_lock = threading.Lock()


def _get_ocr():
    """Load the OCR models once (about 1 s) and reuse them."""
    global _ocr_engine
    if os.environ.get("DEMO_MODE"):
        from app.demo.runtime import configuration
        configuration()
        raise UnsupportedFile("Local demo cannot read scanned pages. Use the fictional DOCX resume.")
    with _ocr_lock:
        if _ocr_engine is None:
            from rapidocr import RapidOCR

            logging.getLogger("RapidOCR").setLevel(logging.WARNING)
            _ocr_engine = RapidOCR()
        return _ocr_engine


def _ocr(image):
    result = _get_ocr()(image)
    if not result.txts:
        return "", [], []
    # Put the text back in reading order, column by column (see layout.py).
    boxes = [Box(float(min(p[0] for p in pts)), float(min(p[1] for p in pts)),
                 float(max(p[0] for p in pts)), float(max(p[1] for p in pts)), txt)
             for pts, txt in zip(result.boxes, result.txts)]
    scores = [float(s) for s in result.scores]
    height, width = image.shape[:2]
    details = [{"x0": b.x0 / width, "y0": b.y0 / height, "x1": b.x1 / width,
                "y1": b.y1 / height, "text": b.text, "confidence": score}
               for b, score in zip(boxes, scores)]
    return to_text(order_boxes(boxes)), scores, details


# Cleanup helpers

def _clean(text: str) -> str:
    text = text.replace("\x00", "").replace("\r\n", "\n").replace("\r", "\n")
    text = re.sub(r"[ \t ]+", " ", text)
    text = "\n".join(line.strip() for line in text.split("\n"))
    return re.sub(r"\n{3,}", "\n\n", text).strip()


def _mean(values: list[float]) -> float | None:
    return round(sum(values) / len(values), 3) if values else None
