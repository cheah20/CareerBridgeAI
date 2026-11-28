"""
Task #62: Synthetic 10-Resume PDF Generator for Resume X-ray (Zero PII)

Clears any previous PDFs in `synthetic_resumes/` and generates strictly 10
complete, full-page fictional PDF resumes + `labels.csv`. Every single resume
embeds its own unique headshot from `avatars/` (1 through 10):
- 01-05 (`clean`): ATS-friendly single-column layouts (no tables, no columns)
  * 02 & 03 include right-aligned dates as realistic edge cases for naive rules
- 06-10 (`complex`): ATS-unfriendly layouts (two-column left sidebar, two-column
  right sidebar, borderless two-column split, bordered table grid, and 2x2 cards
  with a bottom proficiency table)

Usage:
    python generate_dataset.py
"""

import csv
import io
import random
import textwrap
from pathlib import Path

from PIL import Image, ImageDraw
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.utils import ImageReader
from reportlab.pdfgen import canvas

OUT_DIR = Path("synthetic_resumes")
AVATARS_DIR = Path("avatars")
LABELS_CSV = Path("labels.csv")

PROFILES = [
    ("Alex Tan Wei Ming", "Software Engineer", "Sample Technical University", "B.Sc. Computer Science (AI)"),
    ("Jordan Lim Jia Hao", "Backend Developer", "Demo Institute of Computing", "B.Sc. Software Engineering"),
    ("Casey Wong Mei Ling", "Data Analyst", "Mock State University", "B.Sc. Data Science"),
    ("Taylor Ng Jun Kai", "Machine Learning Intern", "Sample Technical University", "B.Sc. Computer Science (AI)"),
    ("Morgan Lee Xin Yi", "QA Automation Engineer", "Demo Institute of Computing", "B.Sc. Information Technology"),
    ("Jamie Chong Zi Xuan", "Full-Stack Developer", "Mock State University", "B.Sc. Software Engineering"),
    ("Riley Goh Zhen Wei", "Cloud Support Associate", "Sample Technical University", "B.Sc. Computer Networking"),
    ("Avery Ooi Hui Min", "Frontend Developer", "Demo Institute of Computing", "B.Sc. Computer Science"),
    ("Sam Teoh Boon Kiat", "AI Engineer Intern", "Mock State University", "B.Sc. Artificial Intelligence"),
    ("Robin Koh Pei Shan", "Product Data Analyst", "Sample Technical University", "B.Sc. Business Analytics"),
]

COMPANIES = [
    "DemoTech Solutions Sdn Bhd",
    "SampleWorks Innovation Lab",
    "MockCloud Digital Systems",
    "TestGrid Analytics Sdn Bhd",
    "Fictional Software Group",
    "Apex Sandbox Technologies",
]

BULLETS = [
    "Designed and maintained RESTful API endpoints using Python and FastAPI for internal operations dashboards.",
    "Cleaned, transformed, and analyzed tabular datasets using pandas and scikit-learn classification pipelines.",
    "Implemented automated unit and integration tests that reduced regression bugs by 30% across sprints.",
    "Collaborated with a four-member agile engineering team using GitHub pull requests, code reviews, and Jira.",
    "Optimized SQL queries and added indexing to lower average API response latency from 420ms to 180ms.",
    "Authored clear technical documentation, ER diagrams, and API contracts for smooth cross-team handoffs.",
    "Containerized prototype web services with Docker and monitored daily error logs during staging releases.",
    "Built model evaluation scripts comparing Precision, Recall, and F1 scores across baseline ML classifiers.",
    "Developed responsive frontend dashboard screens with React and Tailwind CSS for real-time review queues.",
    "Automated weekly PDF and CSV reporting workflows, saving teammates over four hours of manual checking.",
]

PROJECTS = [
    ("Smart Job Risk Screener", "Trained TF-IDF and Random Forest classifiers on 17k job listings to flag suspicious postings with 0.77 F1."),
    ("Resume Layout X-ray Analyzer", "Built pdfplumber geometry parser to detect multi-column layouts and tables that break ATS parsers."),
    ("Campus Food Ordering App", "Developed cross-platform mobile ordering prototype in React Native with live order status updates."),
    ("Student Budget Tracker", "Designed relational database schema and expense analytics charts for semester budget planning."),
]

SKILLS = [
    "Python", "FastAPI", "SQL", "Git", "Pandas", "Scikit-Learn",
    "JavaScript", "React", "Docker", "Linux", "HTML/CSS", "REST APIs",
]

CERTS = [
    "Google AI Essentials Certificate (2026)",
    "AWS Academy Cloud Foundations (2025)",
    "Python Data Analysis Specialization (2025)",
]

DATES = ["2025 - Present", "2024 - 2025", "2023 - 2024", "2022 - 2023"]

PALETTES = [
    ((30, 41, 59), (37, 99, 235), (241, 245, 249)),    # Slate Navy + Royal Blue
    ((15, 76, 92), (13, 148, 136), (240, 253, 250)),   # Deep Teal + Emerald
    ((49, 46, 129), (99, 102, 241), (238, 242, 255)),  # Indigo + Periwinkle
    ((55, 65, 81), (217, 119, 6), (249, 250, 251)),    # Charcoal + Amber
    ((88, 28, 135), (147, 51, 234), (250, 245, 255)),  # Deep Plum + Violet
]


def rgb_color(rgb: tuple[int, int, int]) -> colors.Color:
    return colors.Color(rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0)


def list_avatar_files() -> list[Path]:
    if not AVATARS_DIR.exists():
        return []
    exts = {".jpg", ".jpeg", ".png", ".webp"}
    return sorted(p for p in AVATARS_DIR.iterdir() if p.is_file() and p.suffix.lower() in exts)


def make_avatar(
    avatar_files: list[Path],
    idx: int,
    bg_rgb: tuple[int, int, int] = (255, 255, 255),
    ring_rgb: tuple[int, int, int] = (203, 213, 225),
    circular: bool = True,
) -> ImageReader:
    """Maps resume #1..#10 directly to avatar #1..#10 in `avatars/`."""
    size = 240
    canvas_img = Image.new("RGB", (size, size), bg_rgb)

    if avatar_files:
        img_path = avatar_files[(idx - 1) % len(avatar_files)]
        src = Image.open(img_path).convert("RGB")
        w, h = src.size
        side = min(w, h)
        src = src.crop(((w - side) // 2, (h - side) // 2, (w + side) // 2, (h + side) // 2))
        resample = getattr(Image, "Resampling", Image).LANCZOS
        src = src.resize((size - 16, size - 16), resample)
    else:
        src = Image.new("RGB", (size - 16, size - 16), (226, 232, 240))
        d = ImageDraw.Draw(src)
        d.ellipse([66, 36, 158, 128], fill=(100, 116, 139))
        d.chord([24, 134, 200, 260], start=180, end=360, fill=(100, 116, 139))

    if circular:
        mask = Image.new("L", (size - 16, size - 16), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, size - 17, size - 17), fill=255)
        canvas_img.paste(src, (8, 8), mask)
        ImageDraw.Draw(canvas_img).ellipse((4, 4, size - 5, size - 5), outline=ring_rgb, width=6)
    else:
        canvas_img.paste(src, (8, 8))
        ImageDraw.Draw(canvas_img).rectangle((4, 4, size - 5, size - 5), outline=ring_rgb, width=5)

    buf = io.BytesIO()
    canvas_img.save(buf, format="PNG")
    buf.seek(0)
    return ImageReader(buf)


def draw_wrapped(
    c: canvas.Canvas,
    x: float,
    y: float,
    text: str,
    max_chars: int,
    line_h: float,
    prefix: str = "",
    indent: float = 0.0,
    min_y: float = 36.0,
) -> float:
    for i, line in enumerate(textwrap.wrap(text, width=max_chars)):
        if y < min_y:
            break
        c.drawString(x if i == 0 else x + indent, y, f"{prefix}{line}" if i == 0 else line)
        y -= line_h
    return y


def build_profile(rng: random.Random, idx: int) -> dict:
    name, role, uni, degree = PROFILES[idx - 1]
    email = f"candidate{idx:02d}@example.com"
    phone = f"+60 10-000-{idx:04d}"
    skills = rng.sample(SKILLS, k=8)
    jobs = [
        (
            role if j == 0 else ("Junior Software Developer" if j == 1 else "Software Engineering Intern"),
            COMPANIES[(idx + j) % len(COMPANIES)],
            DATES[j],
            rng.sample(BULLETS, k=2),
        )
        for j in range(3)
    ]
    projs = rng.sample(PROJECTS, k=2)
    return {
        "name": name,
        "role": role,
        "uni": uni,
        "degree": degree,
        "email": email,
        "phone": phone,
        "skills": skills,
        "jobs": jobs,
        "projects": projs,
    }


# ---------------------------------------------------------------------------
# 01 - 05: CLEAN (ATS-Friendly Single-Column) Resumes — each with unique photo
# ---------------------------------------------------------------------------

def draw_clean_single_column(
    pdf_path: Path,
    rng: random.Random,
    idx: int,
    avatars: list[Path],
    accent_rgb: tuple[int, int, int] = (30, 64, 175),
    serif: bool = False,
    right_dates: bool = False,
    compact: bool = False,
) -> None:
    p = build_profile(rng, idx)
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    w, h = A4
    f_reg = "Times-Roman" if serif else "Helvetica"
    f_bold = "Times-Bold" if serif else "Helvetica-Bold"
    x, right_x = 50, w - 50
    y = h - 52

    # Dedicated headshot on top-right (uses avatar #1..#5)
    av_size = 64
    c.drawImage(
        make_avatar(avatars, idx, bg_rgb=(255, 255, 255), ring_rgb=accent_rgb, circular=True),
        right_x - av_size,
        h - 98,
        width=av_size,
        height=av_size,
    )

    c.setFillColor(rgb_color((15, 23, 42)))
    c.setFont(f_bold, 19)
    c.drawString(x, y, p["name"])
    y -= 18
    c.setFillColor(rgb_color(accent_rgb))
    c.setFont(f_bold, 10.5)
    c.drawString(x, y, p["role"])
    y -= 15
    c.setFillColor(rgb_color((71, 85, 105)))
    c.setFont(f_reg, 9.5)
    c.drawString(x, y, f"{p['email']}  |  {p['phone']}  |  Melaka, Malaysia")
    y -= 18
    c.setStrokeColor(rgb_color(accent_rgb))
    c.setLineWidth(1.2)
    c.line(x, y, right_x, y)
    y -= 20

    def section(title: str) -> None:
        nonlocal y
        c.setFillColor(rgb_color(accent_rgb))
        c.setFont(f_bold, 11)
        c.drawString(x, y, title)
        y -= 4
        c.setStrokeColor(rgb_color((203, 213, 225)))
        c.setLineWidth(0.7)
        c.line(x, y, right_x, y)
        y -= 15

    section("PROFESSIONAL SUMMARY")
    c.setFillColor(rgb_color((51, 65, 85)))
    c.setFont(f_reg, 9.5)
    y = draw_wrapped(
        c,
        x,
        y,
        f"Results-driven {p['role']} pursuing {p['degree']} at {p['uni']}. Experienced in Python backend services, data pipelines, automated testing, and collaborative agile delivery.",
        max_chars=88,
        line_h=13.5,
    )
    y -= 10

    section("WORK EXPERIENCE")
    for title, comp, dates, bullets in p["jobs"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont(f_bold, 10)
        if right_dates:
            c.drawString(x, y, f"{title} — {comp}")
            c.setFillColor(rgb_color((100, 116, 139)))
            c.setFont(f_reg, 9.2)
            c.drawRightString(right_x, y, dates)
        else:
            c.drawString(x, y, f"{title}, {comp} ({dates})")
        y -= 14
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont(f_reg, 9.3)
        for b in (bullets[:1] if compact else bullets):
            y = draw_wrapped(c, x + 10, y, b, max_chars=84, line_h=13, prefix="• ", indent=8)
        y -= 6

    section("KEY PROJECTS")
    for proj_name, proj_desc in p["projects"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont(f_bold, 10)
        if right_dates:
            c.drawString(x, y, proj_name)
            c.setFillColor(rgb_color((100, 116, 139)))
            c.setFont(f_reg, 9.2)
            c.drawRightString(right_x, y, "2025 - 2026")
        else:
            c.drawString(x, y, f"{proj_name} (2025 - 2026)")
        y -= 13.5
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont(f_reg, 9.3)
        y = draw_wrapped(c, x + 10, y, proj_desc, max_chars=84, line_h=13, prefix="• ", indent=8)
        y -= 5

    section("EDUCATION")
    c.setFillColor(rgb_color((15, 23, 42)))
    c.setFont(f_bold, 10)
    if right_dates:
        c.drawString(x, y, f"{p['degree']} — {p['uni']}")
        c.setFillColor(rgb_color((100, 116, 139)))
        c.setFont(f_reg, 9.2)
        c.drawRightString(right_x, y, "2022 - 2026")
    else:
        c.drawString(x, y, f"{p['degree']}, {p['uni']} (2022 - 2026)")
    y -= 14
    c.setFillColor(rgb_color((71, 85, 105)))
    c.setFont(f_reg, 9.3)
    c.drawString(x, y, "CGPA: 3.85 / 4.00  |  Relevant Coursework: Artificial Intelligence, Machine Learning, Software Design")
    y -= 18

    section("TECHNICAL SKILLS & CERTIFICATIONS")
    c.setFillColor(rgb_color((51, 65, 85)))
    c.setFont(f_reg, 9.3)
    y = draw_wrapped(c, x, y, "Technical Stack: " + ", ".join(p["skills"]), max_chars=88, line_h=13.5)
    y = draw_wrapped(c, x, y, "Certifications: " + " | ".join(CERTS[:2]), max_chars=88, line_h=13.5)
    draw_wrapped(c, x, y, "Languages: English (Fluent), Bahasa Melayu (Fluent), Mandarin (Native)", max_chars=88, line_h=13.5)
    c.save()


# ---------------------------------------------------------------------------
# 06 - 10: COMPLEX (Two-Column / Table / Cards+Table) — each with unique photo
# ---------------------------------------------------------------------------

def draw_complex_left_sidebar(pdf_path: Path, rng: random.Random, idx: int, avatars: list[Path]) -> None:
    p = build_profile(rng, idx)
    primary, accent, light_tint = PALETTES[0]
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    w, h = A4
    sw = 200

    c.setFillColor(rgb_color(primary))
    c.rect(0, 0, sw, h, fill=1, stroke=0)

    c.drawImage(
        make_avatar(avatars, idx, bg_rgb=primary, ring_rgb=(255, 255, 255), circular=True),
        (sw - 90) / 2,
        h - 126,
        width=90,
        height=90,
    )

    c.setFillColor(colors.white)
    c.setFont("Helvetica-Bold", 14)
    c.drawCentredString(sw / 2, h - 150, p["name"])
    c.setFillColor(rgb_color((203, 213, 225)))
    c.setFont("Helvetica", 9.5)
    c.drawCentredString(sw / 2, h - 166, p["role"])

    lx, ly = 20, h - 200

    def sb_heading(text: str) -> None:
        nonlocal ly
        c.setFillColor(rgb_color((147, 197, 253)))
        c.setFont("Helvetica-Bold", 9.5)
        c.drawString(lx, ly, text)
        ly -= 5
        c.setStrokeColor(rgb_color(accent))
        c.setLineWidth(1.4)
        c.line(lx, ly, sw - 20, ly)
        ly -= 15

    sb_heading("CONTACT")
    c.setFillColor(colors.white)
    c.setFont("Helvetica", 8.5)
    for line in [p["email"], p["phone"], "Melaka, Malaysia", "github.com/sample-dev"]:
        c.drawString(lx, ly, line)
        ly -= 14
    ly -= 12

    sb_heading("CORE SKILLS")
    for s in p["skills"]:
        c.setFillColor(colors.white)
        c.setFont("Helvetica", 8.5)
        c.drawString(lx, ly, s)
        ly -= 7
        c.setFillColor(rgb_color((71, 85, 105)))
        c.roundRect(lx, ly, sw - 40, 4.5, 2, fill=1, stroke=0)
        c.setFillColor(rgb_color(accent))
        c.roundRect(lx, ly, (sw - 40) * rng.uniform(0.68, 0.96), 4.5, 2, fill=1, stroke=0)
        ly -= 15
    ly -= 10

    sb_heading("LANGUAGES")
    c.setFillColor(colors.white)
    c.setFont("Helvetica", 8.5)
    for lang in ["English — Fluent", "Bahasa Melayu — Fluent", "Mandarin — Native"]:
        c.drawString(lx, ly, f"• {lang}")
        ly -= 14
    ly -= 10

    sb_heading("CERTIFICATIONS")
    c.setFillColor(rgb_color((226, 232, 240)))
    c.setFont("Helvetica", 8.2)
    for cert in CERTS[:2]:
        ly = draw_wrapped(c, lx, ly, cert, max_chars=26, line_h=11.5, prefix="• ", indent=6)
        ly -= 4

    rx, ry = sw + 24, h - 48
    c.setFillColor(rgb_color(light_tint))
    c.roundRect(rx - 8, ry - 52, w - rx - 18, 62, 6, fill=1, stroke=0)
    c.setFillColor(rgb_color(primary))
    c.setFont("Helvetica-Bold", 10.5)
    c.drawString(rx, ry - 8, "PROFESSIONAL PROFILE")
    c.setFillColor(rgb_color((51, 65, 85)))
    c.setFont("Helvetica", 8.8)
    draw_wrapped(
        c,
        rx,
        ry - 23,
        f"Detail-oriented {p['role']} pursuing {p['degree']} with hands-on experience in FastAPI backends, ML classification, and agile team delivery.",
        max_chars=60,
        line_h=12,
    )
    ry -= 76

    def main_h(text: str) -> None:
        nonlocal ry
        c.setFillColor(rgb_color(primary))
        c.setFont("Helvetica-Bold", 11.5)
        c.drawString(rx, ry, text)
        ry -= 5
        c.setStrokeColor(rgb_color(accent))
        c.setLineWidth(1.5)
        c.line(rx, ry, rx + 44, ry)
        ry -= 16

    main_h("WORK EXPERIENCE")
    for title, comp, dates, bullets in p["jobs"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont("Helvetica-Bold", 10)
        c.drawString(rx, ry, title)
        c.setFillColor(rgb_color(accent))
        c.setFont("Helvetica-Bold", 8.5)
        c.drawRightString(w - 26, ry, dates)
        ry -= 12.5
        c.setFillColor(rgb_color((100, 116, 139)))
        c.setFont("Helvetica-Oblique", 8.8)
        c.drawString(rx, ry, comp)
        ry -= 13.5
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont("Helvetica", 8.6)
        for b in bullets:
            ry = draw_wrapped(c, rx + 4, ry, b, max_chars=58, line_h=12, prefix="• ", indent=7)
        ry -= 8

    main_h("KEY PROJECTS")
    for pname, pdesc in p["projects"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont("Helvetica-Bold", 9.8)
        c.drawString(rx, ry, pname)
        ry -= 12.5
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont("Helvetica", 8.6)
        ry = draw_wrapped(c, rx + 4, ry, pdesc, max_chars=58, line_h=12, prefix="• ", indent=7)
        ry -= 7

    main_h("EDUCATION")
    c.setFillColor(rgb_color((15, 23, 42)))
    c.setFont("Helvetica-Bold", 9.8)
    c.drawString(rx, ry, f"{p['degree']} — {p['uni']}")
    ry -= 13
    c.setFillColor(rgb_color((71, 85, 105)))
    c.setFont("Helvetica", 8.8)
    c.drawString(rx, ry, "2022 - 2026  |  CGPA 3.85 / 4.00")
    c.save()


def draw_complex_right_sidebar(pdf_path: Path, rng: random.Random, idx: int, avatars: list[Path]) -> None:
    p = build_profile(rng, idx)
    primary, accent, _ = PALETTES[1]
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    w, h = A4
    sw = 195
    sx = w - sw

    c.setFillColor(rgb_color(primary))
    c.rect(sx, 0, sw, h, fill=1, stroke=0)

    c.drawImage(
        make_avatar(avatars, idx, bg_rgb=primary, ring_rgb=(255, 255, 255), circular=True),
        sx + (sw - 90) / 2,
        h - 126,
        width=90,
        height=90,
    )

    rx, ry = sx + 18, h - 155

    def sb_h(text: str) -> None:
        nonlocal ry
        c.setFillColor(rgb_color((153, 246, 228)))
        c.setFont("Helvetica-Bold", 9.5)
        c.drawString(rx, ry, text)
        ry -= 5
        c.setStrokeColor(rgb_color(accent))
        c.setLineWidth(1.4)
        c.line(rx, ry, w - 18, ry)
        ry -= 15

    sb_h("CONTACT")
    c.setFillColor(colors.white)
    c.setFont("Helvetica", 8.5)
    for line in [p["email"], p["phone"], "Melaka, Malaysia", "linkedin.com/in/sample"]:
        c.drawString(rx, ry, line)
        ry -= 14
    ry -= 12

    sb_h("SKILLS")
    for s in p["skills"]:
        c.setFillColor(rgb_color(accent))
        c.roundRect(rx, ry - 4, sw - 36, 16, 4, fill=1, stroke=0)
        c.setFillColor(colors.white)
        c.setFont("Helvetica-Bold", 8.4)
        c.drawString(rx + 8, ry + 1, s)
        ry -= 22
    ry -= 8

    sb_h("CERTIFICATIONS")
    c.setFillColor(rgb_color((240, 253, 250)))
    c.setFont("Helvetica", 8.2)
    for cert in CERTS:
        ry = draw_wrapped(c, rx, ry, cert, max_chars=25, line_h=11.5, prefix="• ", indent=6)
        ry -= 5

    sb_h("LANGUAGES")
    c.setFillColor(colors.white)
    c.setFont("Helvetica", 8.4)
    for lang in ["English (Fluent)", "Bahasa Melayu (Fluent)", "Mandarin (Native)"]:
        c.drawString(rx, ry, f"• {lang}")
        ry -= 13.5

    lx, ly = 36, h - 54
    c.setFillColor(rgb_color(primary))
    c.setFont("Helvetica-Bold", 20)
    c.drawString(lx, ly, p["name"])
    ly -= 18
    c.setFillColor(rgb_color(accent))
    c.setFont("Helvetica-Bold", 11)
    c.drawString(lx, ly, p["role"])
    ly -= 14
    c.setStrokeColor(rgb_color((203, 213, 225)))
    c.line(lx, ly, sx - 24, ly)
    ly -= 20

    def lh(text: str) -> None:
        nonlocal ly
        c.setFillColor(rgb_color(primary))
        c.setFont("Helvetica-Bold", 11)
        c.drawString(lx, ly, text)
        ly -= 5
        c.setStrokeColor(rgb_color(accent))
        c.setLineWidth(1.4)
        c.line(lx, ly, lx + 42, ly)
        ly -= 15

    lh("SUMMARY")
    c.setFillColor(rgb_color((51, 65, 85)))
    c.setFont("Helvetica", 8.8)
    ly = draw_wrapped(
        c,
        lx,
        ly,
        f"Adaptable {p['role']} with strong foundations in cloud infrastructure, backend development, and machine learning evaluation.",
        max_chars=58,
        line_h=12.5,
    )
    ly -= 12

    lh("EXPERIENCE")
    for title, comp, dates, bullets in p["jobs"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont("Helvetica-Bold", 10)
        c.drawString(lx, ly, title)
        c.setFillColor(rgb_color(accent))
        c.setFont("Helvetica-Bold", 8.4)
        c.drawRightString(sx - 24, ly, dates)
        ly -= 12.5
        c.setFillColor(rgb_color((100, 116, 139)))
        c.setFont("Helvetica-Oblique", 8.8)
        c.drawString(lx, ly, comp)
        ly -= 13.5
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont("Helvetica", 8.6)
        for b in bullets:
            ly = draw_wrapped(c, lx + 4, ly, b, max_chars=56, line_h=12, prefix="• ", indent=7)
        ly -= 8

    lh("PROJECTS")
    for pname, pdesc in p["projects"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont("Helvetica-Bold", 9.6)
        c.drawString(lx, ly, pname)
        ly -= 12.5
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont("Helvetica", 8.6)
        ly = draw_wrapped(c, lx + 4, ly, pdesc, max_chars=56, line_h=12, prefix="• ", indent=7)
        ly -= 7

    lh("EDUCATION")
    c.setFillColor(rgb_color((15, 23, 42)))
    c.setFont("Helvetica-Bold", 9.6)
    c.drawString(lx, ly, f"{p['degree']} — {p['uni']}")
    ly -= 13
    c.setFillColor(rgb_color((71, 85, 105)))
    c.setFont("Helvetica", 8.8)
    c.drawString(lx, ly, "2022 - 2026  |  Dean's List Honours")
    c.save()


def draw_complex_borderless_two_col(pdf_path: Path, rng: random.Random, idx: int, avatars: list[Path]) -> None:
    p = build_profile(rng, idx)
    primary, accent, _ = PALETTES[4]
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    w, h = A4

    banner_h = 112
    c.setFillColor(rgb_color(primary))
    c.rect(0, h - banner_h, w, banner_h, fill=1, stroke=0)

    c.drawImage(
        make_avatar(avatars, idx, bg_rgb=primary, ring_rgb=(255, 255, 255), circular=True),
        42,
        h - 98,
        width=82,
        height=82,
    )

    c.setFillColor(colors.white)
    c.setFont("Helvetica-Bold", 20)
    c.drawString(142, h - 46, p["name"])
    c.setFillColor(rgb_color((233, 213, 255)))
    c.setFont("Helvetica-Bold", 11)
    c.drawString(142, h - 66, p["role"])
    c.setFillColor(rgb_color((241, 245, 249)))
    c.setFont("Helvetica", 9.2)
    c.drawString(142, h - 85, f"{p['email']}   |   {p['phone']}   |   Melaka, Malaysia")

    split_y = h - 142

    def col_h(x_pos: float, y_pos: float, title: str) -> float:
        c.setFillColor(rgb_color(primary))
        c.setFont("Helvetica-Bold", 11)
        c.drawString(x_pos, y_pos, title)
        y_pos -= 5
        c.setStrokeColor(rgb_color(accent))
        c.setLineWidth(1.5)
        c.line(x_pos, y_pos, x_pos + 45, y_pos)
        return y_pos - 16

    # Left borderless column
    lx, ly = 42, split_y
    ly = col_h(lx, ly, "WORK EXPERIENCE")
    for title, comp, dates, bullets in p["jobs"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont("Helvetica-Bold", 9.8)
        c.drawString(lx, ly, title)
        ly -= 12.5
        c.setFillColor(rgb_color(accent))
        c.setFont("Helvetica-Bold", 8.4)
        c.drawString(lx, ly, f"{comp}  ({dates})")
        ly -= 13.5
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont("Helvetica", 8.6)
        for b in bullets:
            ly = draw_wrapped(c, lx + 4, ly, b, max_chars=40, line_h=12, prefix="• ", indent=7)
        ly -= 9

    ly = col_h(lx, ly, "PROFESSIONAL SUMMARY")
    c.setFillColor(rgb_color((51, 65, 85)))
    c.setFont("Helvetica", 8.7)
    draw_wrapped(
        c,
        lx,
        ly,
        f"Creative {p['role']} combining user-centric UI implementation with reliable API testing and data analysis.",
        max_chars=42,
        line_h=12.5,
    )

    # Right borderless column
    rx, ry = 315, split_y
    ry = col_h(rx, ry, "KEY PROJECTS")
    for pname, pdesc in p["projects"]:
        c.setFillColor(rgb_color((15, 23, 42)))
        c.setFont("Helvetica-Bold", 9.8)
        c.drawString(rx, ry, pname)
        ry -= 13
        c.setFillColor(rgb_color((51, 65, 85)))
        c.setFont("Helvetica", 8.6)
        ry = draw_wrapped(c, rx + 4, ry, pdesc, max_chars=39, line_h=12, prefix="• ", indent=7)
        ry -= 8

    ry = col_h(rx, ry, "EDUCATION")
    c.setFillColor(rgb_color((15, 23, 42)))
    c.setFont("Helvetica-Bold", 9.6)
    ry = draw_wrapped(c, rx, ry, p["degree"], max_chars=38, line_h=12.5)
    c.setFillColor(rgb_color((71, 85, 105)))
    c.setFont("Helvetica", 8.8)
    c.drawString(rx, ry, f"{p['uni']} (2022 - 2026)")
    ry -= 13
    c.drawString(rx, ry, "CGPA: 3.85 / 4.00")
    ry -= 20

    ry = col_h(rx, ry, "SKILLS & CERTIFICATIONS")
    c.setFillColor(rgb_color((51, 65, 85)))
    c.setFont("Helvetica", 8.7)
    ry = draw_wrapped(c, rx, ry, "Core Stack: " + ", ".join(p["skills"]), max_chars=40, line_h=12.5)
    ry -= 8
    for cert in CERTS:
        ry = draw_wrapped(c, rx + 4, ry, cert, max_chars=38, line_h=12, prefix="• ", indent=7)
        ry -= 4
    c.save()


def draw_complex_table_grid(pdf_path: Path, rng: random.Random, idx: int, avatars: list[Path]) -> None:
    p = build_profile(rng, idx)
    primary, _, light_tint = PALETTES[2]
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    w, h = A4

    c.setFillColor(rgb_color(primary))
    c.rect(0, h - 102, w, 102, fill=1, stroke=0)
    c.drawImage(
        make_avatar(avatars, idx, bg_rgb=primary, ring_rgb=(255, 255, 255), circular=True),
        w - 118,
        h - 92,
        width=78,
        height=78,
    )

    c.setFillColor(colors.white)
    c.setFont("Helvetica-Bold", 20)
    c.drawString(44, h - 44, p["name"])
    c.setFillColor(rgb_color((199, 210, 254)))
    c.setFont("Helvetica-Bold", 10.5)
    c.drawString(44, h - 63, p["role"])
    c.setFillColor(rgb_color((226, 232, 240)))
    c.setFont("Helvetica", 9.3)
    c.drawString(44, h - 81, f"{p['email']}  •  {p['phone']}  •  Melaka, Malaysia")

    left, mid, right = 42, 178, w - 42
    cur_top = h - 124
    rows = [
        (
            "PROFESSIONAL\nSUMMARY",
            86,
            f"Motivated {p['role']} pursuing {p['degree']} at {p['uni']}. Strong track record in Python backend engineering, ML model comparison, and reproducible software testing.",
        ),
        (
            "WORK\nEXPERIENCE 1",
            122,
            f"{p['jobs'][0][0]} at {p['jobs'][0][1]} ({p['jobs'][0][2]})\n• {p['jobs'][0][3][0]}\n• {p['jobs'][0][3][1]}",
        ),
        (
            "WORK\nEXPERIENCE 2",
            122,
            f"{p['jobs'][1][0]} at {p['jobs'][1][1]} ({p['jobs'][1][2]})\n• {p['jobs'][1][3][0]}\n• {p['jobs'][1][3][1]}",
        ),
        (
            "ACADEMIC\nPROJECTS",
            118,
            f"1. {p['projects'][0][0]}: {p['projects'][0][1]}\n2. {p['projects'][1][0]}: {p['projects'][1][1]}",
        ),
        (
            "EDUCATION &\nCERTIFICATIONS",
            106,
            f"{p['degree']} — {p['uni']} (2022 - 2026, CGPA 3.88)\nCertifications: {CERTS[0]} | {CERTS[1]}",
        ),
        (
            "CORE SKILLS &\nLANGUAGES",
            96,
            f"Technical Stack: {', '.join(p['skills'])}\nLanguages: English (Fluent), Bahasa Melayu (Fluent), Mandarin (Native)",
        ),
    ]

    for label, row_h, val in rows:
        y_bot = cur_top - row_h
        c.setFillColor(rgb_color(light_tint))
        c.setStrokeColor(rgb_color((148, 163, 184)))
        c.setLineWidth(0.9)
        c.rect(left, y_bot, mid - left, row_h, stroke=1, fill=1)
        c.setFillColor(colors.white)
        c.rect(mid, y_bot, right - mid, row_h, stroke=1, fill=1)

        c.setFillColor(rgb_color(primary))
        c.setFont("Helvetica-Bold", 9.5)
        ly = cur_top - 26
        for part in label.split("\n"):
            c.drawString(left + 12, ly, part)
            ly -= 13

        c.setFillColor(rgb_color((30, 41, 59)))
        c.setFont("Helvetica", 9.0)
        vy = cur_top - 22
        for para in val.split("\n"):
            vy = draw_wrapped(c, mid + 14, vy, para, max_chars=60, line_h=13, min_y=y_bot + 8)
            vy -= 3
        cur_top = y_bot
    c.save()


def draw_complex_cards_and_table(pdf_path: Path, rng: random.Random, idx: int, avatars: list[Path]) -> None:
    p = build_profile(rng, idx)
    primary, accent, light_tint = PALETTES[3]
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    w, h = A4

    banner_h = 108
    c.setFillColor(rgb_color(primary))
    c.rect(0, h - banner_h, w, banner_h, fill=1, stroke=0)

    c.setFillColor(colors.white)
    c.setFont("Helvetica-Bold", 20)
    c.drawString(42, h - 44, p["name"])
    c.setFillColor(rgb_color((253, 230, 138)))
    c.setFont("Helvetica-Bold", 10.5)
    c.drawString(42, h - 64, p["role"])
    c.setFillColor(rgb_color((226, 232, 240)))
    c.setFont("Helvetica", 9.2)
    c.drawString(42, h - 82, f"{p['email']}   |   {p['phone']}   |   Melaka, Malaysia")

    c.drawImage(
        make_avatar(avatars, idx, bg_rgb=primary, ring_rgb=(255, 255, 255), circular=True),
        w - 118,
        h - 95,
        width=80,
        height=80,
    )

    cards = [
        (40, h - 348, 250, 218, "WORK EXPERIENCE", [f"{t} ({d}): {bs[0]}" for t, _, d, bs in p["jobs"][:2]]),
        (306, h - 348, 250, 218, "KEY PROJECTS", [f"{pn}: {pd}" for pn, pd in p["projects"]]),
        (40, h - 558, 250, 192, "CORE SKILLS", p["skills"]),
        (
            306,
            h - 558,
            250,
            192,
            "EDUCATION & PROFILE",
            [
                f"Degree: {p['degree']}",
                f"University: {p['uni']} (2022 - 2026)",
                "Academic Standing: CGPA 3.85 / 4.00",
                f"Certification: {CERTS[0]}",
            ],
        ),
    ]

    for bx, by, bw, bh, heading, items in cards:
        c.setFillColor(rgb_color(light_tint))
        c.setStrokeColor(rgb_color((203, 213, 225)))
        c.setLineWidth(0.8)
        c.roundRect(bx, by, bw, bh, 8, fill=1, stroke=1)
        c.setFillColor(rgb_color(accent))
        c.roundRect(bx, by + bh - 6, bw, 6, 3, fill=1, stroke=0)

        c.setFillColor(rgb_color(primary))
        c.setFont("Helvetica-Bold", 10)
        c.drawString(bx + 12, by + bh - 24, heading)

        ty = by + bh - 44
        if heading == "CORE SKILLS":
            px = bx + 12
            for skill in items:
                pill_w = max(56, len(skill) * 5.6 + 16)
                if px + pill_w > bx + bw - 10:
                    px = bx + 12
                    ty -= 24
                c.setFillColor(colors.white)
                c.setStrokeColor(rgb_color(accent))
                c.setLineWidth(0.7)
                c.roundRect(px, ty - 4, pill_w, 18, 9, fill=1, stroke=1)
                c.setFillColor(rgb_color(primary))
                c.setFont("Helvetica-Bold", 8.2)
                c.drawCentredString(px + pill_w / 2, ty + 2, skill)
                px += pill_w + 7
        else:
            c.setFillColor(rgb_color((51, 65, 85)))
            c.setFont("Helvetica", 8.5)
            for item in items:
                ty = draw_wrapped(c, bx + 12, ty, item, max_chars=39, line_h=12, prefix="• ", indent=7, min_y=by + 10)
                ty -= 6

    # Bottom structured proficiency table (fills lower page cleanly AND tests table detection)
    tbl_top = h - 580
    c.setFillColor(rgb_color(primary))
    c.setFont("Helvetica-Bold", 10.5)
    c.drawString(40, tbl_top, "TECHNICAL PROFICIENCY & CERTIFICATIONS MATRIX")

    col_xs = [40, 195, 365, 556]
    row_h = 28
    t_rows = [
        ("Domain", "Primary Tools", "Proficiency / Credential"),
        ("Backend & APIs", "Python, FastAPI, REST, SQL", "Advanced — 3+ Projects"),
        ("Machine Learning", "Pandas, Scikit-Learn, NLP", "Intermediate — Kaggle & Capstone"),
        ("DevOps & Frontend", "Git, Docker, React, Linux", "Intermediate — Team CI/CD"),
        ("Languages", "English, Malay, Mandarin", "Fluent / Native"),
    ]
    y_cur = tbl_top - 12
    for r_idx, r_vals in enumerate(t_rows):
        y_bot = y_cur - row_h
        for c_idx in range(3):
            x0, x1 = col_xs[c_idx], col_xs[c_idx + 1]
            c.setFillColor(rgb_color(primary) if r_idx == 0 else (colors.white if r_idx % 2 == 1 else rgb_color(light_tint)))
            c.setStrokeColor(rgb_color((148, 163, 184)))
            c.setLineWidth(0.7)
            c.rect(x0, y_bot, x1 - x0, row_h, stroke=1, fill=1)
            c.setFillColor(colors.white if r_idx == 0 else rgb_color((30, 41, 59)))
            c.setFont("Helvetica-Bold" if r_idx == 0 or c_idx == 0 else "Helvetica", 8.6)
            c.drawString(x0 + 8, y_bot + 10, r_vals[c_idx])
        y_cur = y_bot
    c.save()


def main() -> None:
    rng = random.Random(42)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # Clear old PDFs so strictly 10 PDFs remain
    for old_pdf in OUT_DIR.glob("*.pdf"):
        old_pdf.unlink()

    avatars = list_avatar_files()
    specs = [
        ("resume_01_clean_classic.pdf", "clean", "clean_classic",
         lambda p, r, i, a: draw_clean_single_column(p, r, i, a, accent_rgb=(30, 41, 59), serif=False, right_dates=False)),
        ("resume_02_clean_right_dates.pdf", "clean", "clean_right_dates",
         lambda p, r, i, a: draw_clean_single_column(p, r, i, a, accent_rgb=(30, 64, 175), serif=False, right_dates=True)),
        ("resume_03_clean_right_dates_compact.pdf", "clean", "clean_right_dates_compact",
         lambda p, r, i, a: draw_clean_single_column(p, r, i, a, accent_rgb=(15, 118, 110), serif=False, right_dates=True, compact=True)),
        ("resume_04_clean_executive_serif.pdf", "clean", "clean_executive_serif",
         lambda p, r, i, a: draw_clean_single_column(p, r, i, a, accent_rgb=(55, 65, 81), serif=True, right_dates=False)),
        ("resume_05_clean_modern_indigo.pdf", "clean", "clean_modern_indigo",
         lambda p, r, i, a: draw_clean_single_column(p, r, i, a, accent_rgb=(67, 56, 202), serif=False, right_dates=False)),
        ("resume_06_complex_left_sidebar.pdf", "complex", "complex_left_sidebar", draw_complex_left_sidebar),
        ("resume_07_complex_right_sidebar.pdf", "complex", "complex_right_sidebar", draw_complex_right_sidebar),
        ("resume_08_complex_borderless_two_col.pdf", "complex", "complex_borderless_two_col", draw_complex_borderless_two_col),
        ("resume_09_complex_table_grid.pdf", "complex", "complex_table_grid", draw_complex_table_grid),
        ("resume_10_complex_cards_table.pdf", "complex", "complex_cards_table", draw_complex_cards_and_table),
    ]

    rows = []
    for idx, (fname, label, subtype, builder) in enumerate(specs, start=1):
        out_path = OUT_DIR / fname
        builder(out_path, rng, idx, avatars)
        rows.append({"filename": str(out_path), "label": label, "subtype": subtype})

    with LABELS_CSV.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["filename", "label", "subtype"])
        writer.writeheader()
        writer.writerows(rows)

    avatar_msg = f"mapping all {len(avatars)} avatar file(s) from '{AVATARS_DIR}/'" if avatars else "using built-in fallback avatars"
    print(f"Generated strictly {len(rows)} full-page synthetic PDF resumes ({avatar_msg}) in '{OUT_DIR}/' and saved '{LABELS_CSV}'.")


if __name__ == "__main__":
    main()