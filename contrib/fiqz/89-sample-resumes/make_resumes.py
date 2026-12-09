"""
    pip install reportlab
    python make_resumes.py
"""
from pathlib import Path

from reportlab import rl_config
from reportlab.lib import colors
from reportlab.lib.enums import TA_RIGHT
from reportlab.lib.fonts import addMapping
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import HRFlowable, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

HERE = Path(__file__).resolve().parent
FOOTER = "Fictional sample resume made for testing. Every name, school, company and contact detail is made up."

WIN = Path("C:/Windows/Fonts")# Font search: first set that exists on this computer wins (regular, bold, italic, bold-italic).
FONT_SETS = [
    (HERE, ("Carlito-Regular.ttf", "Carlito-Bold.ttf", "Carlito-Italic.ttf", "Carlito-BoldItalic.ttf")),
    (HERE / "fonts", ("Carlito-Regular.ttf", "Carlito-Bold.ttf", "Carlito-Italic.ttf", "Carlito-BoldItalic.ttf")),
    (Path("/usr/share/fonts/truetype/crosextra"), ("Carlito-Regular.ttf", "Carlito-Bold.ttf", "Carlito-Italic.ttf", "Carlito-BoldItalic.ttf")),
    (WIN, ("calibri.ttf", "calibrib.ttf", "calibrii.ttf", "calibriz.ttf")),
    (WIN, ("arial.ttf", "arialbd.ttf", "ariali.ttf", "arialbi.ttf")),
    (Path("/Library/Fonts"), ("Arial.ttf", "Arial Bold.ttf", "Arial Italic.ttf", "Arial Bold Italic.ttf")),
    (Path("/usr/share/fonts/truetype/liberation"), ("LiberationSans-Regular.ttf", "LiberationSans-Bold.ttf", "LiberationSans-Italic.ttf", "LiberationSans-BoldItalic.ttf")),
]


def register_fonts() -> str:
    for folder, files in FONT_SETS:
        paths = [folder / f for f in files]
        if all(p.exists() for p in paths):
            for name, path in zip(("Carlito", "Carlito-Bold", "Carlito-Italic", "Carlito-BoldItalic"), paths):
                pdfmetrics.registerFont(TTFont(name, str(path)))  # internal names stay "Carlito*"
            return files[0]
    raise SystemExit("No usable font found. Put Carlito-Regular.ttf, Carlito-Bold.ttf, Carlito-Italic.ttf and "
                     "Carlito-BoldItalic.ttf next to make_resumes.py (free download), then run it again.")


FONT_USED = register_fonts()
rl_config.canvas_basefontname = "Carlito"  # so no unembedded Helvetica is left in the PDF
addMapping("Carlito", 0, 0, "Carlito")
addMapping("Carlito", 1, 0, "Carlito-Bold")
addMapping("Carlito", 0, 1, "Carlito-Italic")
addMapping("Carlito", 1, 1, "Carlito-BoldItalic")

RESUMES = {
    "resume_strong_mobile_developer": {
        "name": "Farah Nabilah Rahman",
        "headline": "Mobile Developer (Flutter)",
        "contact": "farah.nabilah@example.com  |  012-000 0000  |  Kuala Lumpur, Malaysia  |  example.com/farah-nabilah",
        "summary": "Flutter developer with 4 years of experience building and releasing consumer apps. "
                   "I take a feature from design handoff to app store release and measure the result. "
                   "Looking for a mobile role on a product team.",
        "experience": [
            ("Mobile Developer", "Kite Harbour Digital Sdn Bhd, Kuala Lumpur", "Jan 2024 - Present", [
                "Built and maintain a Flutter and Dart food-ordering app with about 48,000 monthly users and a 4.6 store rating.",
                "Connected the app to the back end through 14 REST API endpoints; cut average screen load time from 3.1 s to 1.4 s by caching responses.",
                "Set up Firebase Crashlytics and push notifications; crash-free sessions rose from 96.2% to 99.1%.",
                "Led 3 developers on the loyalty-points feature and shipped it in 6 weeks.",
                "Wrote unit and widget tests (72% coverage) and a CI/CD pipeline that builds every pull request.",
            ]),
            ("Junior Mobile Developer", "Lanternworks Studio Sdn Bhd, Petaling Jaya", "Jul 2022 - Dec 2023", [
                "Built 6 client apps in Flutter, from first screens to Play Store and App Store release.",
                "Moved an Android-only Kotlin app to Flutter in 10 weeks, which gave the client an iOS version.",
                "Reviewed pull requests in Git every day and wrote the REST API guide used by the whole team.",
            ]),
        ],
        "education": [
            ("B.Sc. (Hons) Computer Science", "Institut Teknologi Seri Bayu", "2018 - 2022",
             "CGPA 3.62, Dean's List 4 semesters. Final-year project: a Flutter bus-arrival app with live REST data (grade A)."),
        ],
        "skills": [
            ("Mobile", "Flutter, Dart, Firebase, Kotlin (working knowledge)"),
            ("Back end and data", "REST API, SQL"),
            ("Tools", "Git, CI/CD, Figma (reading designs)"),
            ("Languages", "English, Bahasa Malaysia"),
        ],
    },
    "resume_weak_data_analyst": {
        "name": "Adam Irfan Lim",
        "headline": "Data Analyst (entry level)",
        "contact": "adam.irfan@example.com  |  012-000 0001  |  Johor Bahru, Malaysia",
        "summary": "Hardworking and fast learner graduate who is looking for a job that gives me a chance to grow "
                   "and use my skills. I am good at teamwork and communication.",
        "experience": [
            ("Data Entry Intern", "Sunrise Trading Sdn Bhd, Johor Bahru", "Jun 2024 - Aug 2024", [
                "Responsible for data and reports.",
                "Helped the team with Excel tasks.",
                "Attended meetings and learned about company processes.",
            ]),
            ("Part-time Cashier", "Corner Mart, Johor Bahru", "2022 - 2023", [
                "Served customers and handled cash.",
            ]),
        ],
        "education": [
            ("Diploma in Information Technology", "Kolej Komuniti Pelita Timur", "2021 - 2024",
             "CGPA 2.94. Class project: made a student attendance dashboard using PowerBI."),
        ],
        "skills": [
            ("Skills", "Microsoft Excel, PowerBI (basic), SQL (basic), MS Word, Python (learning)"),
            ("Personal", "Teamwork, communication, fast learner"),
            ("Languages", "English, Bahasa Malaysia"),
        ],
    },
}

STYLES = {
    # screen version: colour accent. print version: black and grey only, wider margins
    "screen": {"accent": colors.HexColor("#1F5C63"), "ink": colors.HexColor("#1B1B1B"), "grey": colors.HexColor("#555555"),
               "margin": 16 * mm, "suffix": ""},
    "print": {"accent": colors.black, "ink": colors.black, "grey": colors.HexColor("#333333"),
              "margin": 20 * mm, "suffix": "_print_A4"},
}


def build(key: str, data: dict, kind: str, outdir: Path = HERE):
    s = STYLES[kind]
    ink, grey, accent = s["ink"], s["grey"], s["accent"]
    base = ParagraphStyle("base", fontName="Carlito", fontSize=11.5, leading=15, textColor=ink)
    st = {
        "name": ParagraphStyle("name", parent=base, fontName="Carlito-Bold", fontSize=28, leading=32, textColor=accent if kind == "screen" else ink),
        "headline": ParagraphStyle("headline", parent=base, fontSize=14.5, leading=18, textColor=accent if kind == "screen" else grey),
        "contact": ParagraphStyle("contact", parent=base, fontSize=10.5, leading=13, textColor=grey),
        "h": ParagraphStyle("h", parent=base, fontName="Carlito-Bold", fontSize=12, leading=15, textColor=accent, spaceBefore=10, spaceAfter=2),
        "role": ParagraphStyle("role", parent=base, fontName="Carlito-Bold", fontSize=12),
        "dates": ParagraphStyle("dates", parent=base, fontSize=11, textColor=grey, alignment=TA_RIGHT),
        "company": ParagraphStyle("company", parent=base, fontName="Carlito-Italic", textColor=grey, spaceAfter=1),
        "bullet": ParagraphStyle("bullet", parent=base, leftIndent=11, bulletIndent=1, spaceAfter=1.8),
    }
    out = outdir / f"{key}{s['suffix']}.pdf"
    width = A4[0] - 2 * s["margin"] - 12  # the page frame keeps 6 pt padding on each side

    def section(title):
        return [Paragraph(title.upper(), st["h"]), HRFlowable(width=width, thickness=0.7, color=accent, spaceAfter=4, hAlign="LEFT")]

    def row(left, right):
        t = Table([[Paragraph(left, st["role"]), Paragraph(right, st["dates"])]], colWidths=[width * 0.7, width * 0.3], hAlign="LEFT")
        t.setStyle(TableStyle([("LEFTPADDING", (0, 0), (-1, -1), 0), ("RIGHTPADDING", (0, 0), (-1, -1), 0),
                               ("TOPPADDING", (0, 0), (-1, -1), 0), ("BOTTOMPADDING", (0, 0), (-1, -1), 0)]))
        return t

    story = [Paragraph(data["name"], st["name"]), Paragraph(data["headline"], st["headline"]),
             Spacer(1, 3), Paragraph(data["contact"], st["contact"])]
    story += section("Summary") + [Paragraph(data["summary"], base)]
    story += section("Experience")
    for role, company, dates, bullets in data["experience"]:
        story += [row(role, dates), Paragraph(company, st["company"])]
        story += [Paragraph(b, st["bullet"], bulletText="\u2022") for b in bullets] + [Spacer(1, 4)]
    story += section("Education")
    for degree, school, dates, note in data["education"]:
        story += [row(degree, dates), Paragraph(school, st["company"]), Paragraph(note, base)]
    story += section("Skills")
    for label, text in data["skills"]:
        story.append(Paragraph(f"<b>{label}:</b> {text}", ParagraphStyle("sk", parent=base, spaceAfter=1.5)))

    def footer(canvas, doc):
        canvas.saveState()
        canvas.setFont("Carlito-Italic", 8)
        canvas.setFillColor(grey)
        canvas.drawCentredString(A4[0] / 2, 9 * mm, FOOTER)
        canvas.restoreState()

    doc = SimpleDocTemplate(str(out), pagesize=A4, leftMargin=s["margin"], rightMargin=s["margin"],
                            topMargin=s["margin"], bottomMargin=s["margin"] + 4 * mm,
                            title=f"{data['name']} - fictional sample resume", author="Fictional sample (CareerBridgeAI test data)")
    doc.build(story, onFirstPage=footer, onLaterPages=footer)
    return out


# ---- extras: a "good" and a "bad" example that follow a common resume checklist -------------------
GOOD = {
    "name": "Nadia Farisha Halim",
    "headline": "Accounts Assistant",
    "contact": "nadia.farisha@example.com  |  012-000 0002  |  Shah Alam, Selangor",
    "summary": "Accounts assistant with 3 years of office and finance support experience. Accurate with figures, "
               "fast with Excel, and used to closing month-end on time. Looking to grow into an accounts executive role.",
    "experience": [
        ("Accounts Assistant", "Bluepine Logistics Sdn Bhd, Shah Alam", "Mar 2026 - Present", [
            "Process about 300 supplier invoices and 120 customer receipts a month with a 99.5% data-entry accuracy rate.",
            "Match supplier statements to the ledger and chase unpaid items; overdue payables fell from 38 to 11 in 6 months.",
            "Built an Excel tracker for petty cash and claims that replaced 3 paper forms and saves the team about 5 hours a week.",
            "Prepare the month-end schedule for the finance manager and help close the books by working day 5.",
        ]),
        ("Admin Clerk", "Mutiara Hardware Trading, Klang", "Oct 2023 - Feb 2026", [
            "Handled purchase orders, delivery orders and filing for a team of 12.",
            "Moved the paper filing system to shared digital folders, which cut document search time from about 10 minutes to 2.",
            "Trained 2 new staff on the stock and invoicing process.",
        ]),
    ],
    "education": [
        ("Diploma in Accounting", "Politeknik Sri Cendana", "2020 - 2023",
         "CGPA 3.41. Subjects: financial accounting, taxation, accounting software."),
    ],
    "skills": [
        ("Finance", "Accounts payable and receivable, bank reconciliation, month-end closing"),
        ("Tools", "Microsoft Excel (pivot tables, lookups), AutoCount, Google Sheets"),
        ("Languages", "Bahasa Malaysia, English, basic Mandarin"),
        ("References", "Available on request"),
    ],
}

# deliberately weak resume: every problem below is on purpose (see NOTES.md for the list)
BAD_LINES = [
    ("n", "Aiman Zulkifli"),
    ("n", "Lot 18, Jalan Contoh 4/2, Taman Rekaan Indah, 00000 Bandar Rekaan, Selangor"),
    ("n", "kucingcomel_99@example.com"),
    ("n", ""),
    ("u", "Education"),
    ("n", "2012 - 2017 Sekolah Rendah Rekaan Jaya"),
    ("n", "2018 - 2022   Sekolah Menengah Rekaan Utama"),
    ("n", "Certificate in Office admin"),
    ("n", ""),
    ("b", "work history"),
    ("n", "2023 - 2024 - Receptionist at Dental clinic"),
    ("n", "Responsibilities"),
    ("n", "Answering phone"),
    ("n", "Help the doctor"),
    ("n", "Doing cash"),
    ("n", ""),
    ("n", "Jan 2025 until now: Admin Assistant at Nusa Parts Sdn Bhd"),
    ("n", "This is my 1st job in a car parts company and i work with the team to prepare invoice and delivery order for the customer. "
          "Also looked after some stock check."),
    ("n", ""),
    ("i", "INTERESTS"),
    ("n", "I like to play mobile games like Mobile Legends and PUBG."),
    ("n", "Also like to watch movie and sleep."),
    ("n", ""),
    ("n", "References:"),
    ("n", "Encik Rahman 012-000 0003"),
    ("n", "Puan Salmah 012-000 0004"),
]


def build_bad(outdir: Path):
    out = outdir / "resume_bad_receptionist.pdf"
    fonts = {"n": ("Carlito", 11), "b": ("Carlito-Bold", 12), "u": ("Carlito", 11), "i": ("Carlito-Italic", 13)}
    story = []
    for kind, text in BAD_LINES:
        font, size = fonts[kind]
        style = ParagraphStyle("bad", fontName=font, fontSize=size, leading=size + 3.5, textColor=colors.black)
        if kind == "u":
            text = f"<u>{text}</u>"
        story.append(Paragraph(text or "&nbsp;", style))
    doc = SimpleDocTemplate(str(out), pagesize=A4, leftMargin=22 * mm, rightMargin=22 * mm, topMargin=22 * mm,
                            bottomMargin=20 * mm, title="Aiman Zulkifli - fictional BAD sample resume",
                            author="Fictional sample (CareerBridgeAI test data)")
    doc.build(story, onFirstPage=lambda c, d: _footer(c), onLaterPages=lambda c, d: _footer(c))
    return out


def _footer(canvas):
    canvas.saveState()
    canvas.setFont("Carlito-Italic", 8)
    canvas.setFillColor(colors.HexColor("#555555"))
    canvas.drawCentredString(A4[0] / 2, 9 * mm, FOOTER + " This one is deliberately weak.")
    canvas.restoreState()


if __name__ == "__main__":
    for key, data in RESUMES.items():
        for kind in ("screen", "print"):
            print("wrote", build(key, data, kind).name)
    extras = HERE / "extras"
    extras.mkdir(exist_ok=True)
    for kind in ("screen", "print"):
        print("wrote extras/" + build("resume_good_accounts_assistant", GOOD, kind, extras).name)
    print("wrote extras/" + build_bad(extras).name)