"""Normalized Markdown for a resume and a copy without personal details."""

import calendar
import json
import re
from functools import lru_cache

SECTION_WORDS = (
    "summary", "profile", "objective", "about me", "experience", "employment", "work history", "career history",
    "education", "qualification", "skills", "expertise", "competenc", "certification", "licen", "training",
    "courses", "projects", "achievements", "awards", "languages", "interests", "hobbies", "activities",
    "volunteer", "references", "referees", "publications", "personal details", "personal information",
    "personal particulars", "personal data", "personal profile", "contact", "miscellaneous", "additional", "details",
    "internship", "strengths", "specialisms", "career history",
)
_BULLET = re.compile(r"^\s*(?:[•·▪◦►✓✔➢➤\-–*]|o(?=\s))\s*")
_EMAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")
_URL = re.compile(r"https?://\S+|www\.\S+|\b(?:linkedin|github|behance|facebook|instagram)(?:\.com)?/\S+", re.IGNORECASE)
_PHONE = re.compile(r"(?<![\w/])\+?\(?\d[\d ().-]{6,}\d(?![\w/])")
_YEAR_RANGE = re.compile(r"^(?:19|20)\d{2}\s*[-–]\s*(?:19|20)\d{2}$")
# Malaysian MyKad and Singapore NRIC or FIN numbers.
_ID = re.compile(r"\b\d{6}-?\d{2}-?\d{4}\b|\b[STFGM]\d{7}[A-Z]\b")
_PERSONAL = re.compile(
    r"^\s*(?:date of birth|d\.o\.b|dob|birth ?date|age|gender|sex|religion|race|ethnicity|marital status|"
    r"nationality|citizenship|ic no|i/c|nric|passport|address|alamat|phone|mobile|tel|email|e-mail)\b",
    re.IGNORECASE)
_ADDRESS = re.compile(
    r"\b(?:jalan|jln|lorong|taman|persiaran|lebuh|lebuhraya|blk|block|street|st\.|road|rd\.|avenue|ave\.|"
    r"apartment|condominium|kondominium|no\.\s*\d)\b|\b\d{5}\b.*\b(?:johor|kedah|kelantan|melaka|malacca|"
    r"negeri sembilan|pahang|penang|pulau pinang|perak|perlis|sabah|sarawak|selangor|terengganu|kuala lumpur|"
    r"putrajaya|labuan)\b|\bsingapore\s*\d{6}\b", re.IGNORECASE)
_CREDENTIALS = re.compile(r",?\s*\b(?:CA|CFA|CPA|ACCA|CIMA|CMA|MBA|PhD|Ph\.D|PE|Ir|Ts|Dr|Prof)\b\.?", re.IGNORECASE)
_JOB_WORDS = re.compile(r"\b(engineer|manager|developer|executive|analyst|officer|assistant|designer|consultant|"
                        r"specialist|accountant|nurse|teacher|lecturer|intern|student|graduate|director|clerk|"
                        r"technician|scientist|architect|supervisor|coordinator|representative|curriculum vitae|resume)\b",
                        re.IGNORECASE)


_SMALL_WORDS = {"of", "and", "&", "the", "in", "for", "to", "/"}


# Match referee headings on the whole line so "Reference Data Management" stays a skill.
_REFEREE_HEADING = re.compile(r"(references?|referees?)(\s*(&|and)\s*(references?|referees?))?", re.IGNORECASE)


def is_heading(line: str) -> bool:
    """A section title such as "WORK EXPERIENCE" or "Key Skills" (not a sentence that mentions experience)."""
    s = line.strip().rstrip(":").strip()
    if _REFEREE_HEADING.fullmatch(s):
        return True
    if not s or len(s) > 40 or _BULLET.match(line) or any(ch.isdigit() for ch in s) or s[-1] in ".,;":
        return False
    words = s.split()
    if len(words) > 4:
        return False
    title_like = s.isupper() or all(w[0].isupper() or w.lower() in _SMALL_WORDS for w in words)
    # Job titles like "Personal Assistant" are not section headings.
    low = s.lower()
    clear_section = any(w in low for w in ("summary", "experience", "education", "skills", "objective", "references",
                                            "employment", "qualifications", "certifications", "languages"))
    return title_like and any(w in low for w in SECTION_WORDS) and (clear_section or not _JOB_WORDS.search(s))


_DECORATION = "。○◦●•·*|ㅡ—_"
# Zero-width spaces and marks that Google Docs or Word leave in text.
_INVISIBLE = re.compile("[\u200b-\u200f\u2060\ufeff\u00ad]")
# OCR often reads "AI" as "Al" with a lowercase L.
_OCR_AI = re.compile(r"\bAl\b(?![-'’])")


def _clean_ocr(text: str) -> str:
    out: list[str] = []
    for line in _INVISIBLE.sub("", text).split("\n"):
        s = line.strip()
        bare = s.strip(_DECORATION + " ")
        if s and bare != s and is_heading(bare):
            # Strip decoration around a heading, for example "。DETAILS。".
            s = bare
        # Skip a line that is only a bullet or decoration.
        if s in ("o", "O", "0") or (s and not s.strip(_DECORATION + " ")):
            continue
        s = _OCR_AI.sub("AI", s)
        if re.fullmatch(r"\([^()]{1,20}\)", s) and out and out[-1].strip():
            # Join a trailing bracket like "(NLP)" onto the previous line.
            out[-1] = f"{out[-1].rstrip()} {s}"
            continue
        out.append(s)
    return "\n".join(out)


def to_markdown(text: str) -> str:
    out = []
    for line in _clean_ocr(text).split("\n"):
        s = line.strip()
        if not s:
            if out and out[-1] != "":
                out.append("")
        elif is_heading(s):
            out += ["", f"## {s.strip(':').title() if s.isupper() else s.strip(':')}"]
        elif _BULLET.match(s):
            out.append("- " + _BULLET.sub("", s))
        else:
            out.append(s)
    return re.sub(r"\n{3,}", "\n\n", "\n".join(out)).strip() + "\n"


def _is_phone(match: str) -> bool:
    digits = re.sub(r"\D", "", match)
    return 8 <= len(digits) <= 15 and not _YEAR_RANGE.match(match.strip())


_PERSONAL_SECTIONS = ("personal details", "personal information", "personal particulars",
                      "personal data", "contact")
# Where someone lives, written as "City, State" or "City, Country" in the resume header.
_LOCATION = re.compile(r"^[A-Z][A-Za-z.' ]{1,25},\s*[A-Z][A-Za-z.' ]{1,25}$")


def _is_personal_section(heading: str) -> bool:
    h = heading.strip().lower()
    return (h in ("details", "info", "my details") or bool(_REFEREE_HEADING.fullmatch(h))
            or any(w in h for w in _PERSONAL_SECTIONS))


@lru_cache(maxsize=1)
def _catalog_names() -> set[str]:
    from app.ml.catalog import DATA_DIR
    catalog = DATA_DIR / "catalog" / "roles.json"
    names = set()

    def collect(value):
        if isinstance(value, dict):
            for key, item in value.items():
                if key in ("title", "name", "aka", "essential", "optional", "tools"):
                    names.update(x.casefold() for x in ([item] if isinstance(item, str) else item)
                                 if isinstance(x, str))
                else:
                    collect(item)
        elif isinstance(value, list):
            for item in value:
                collect(item)
    collect(json.loads(catalog.read_text()))
    return names


_CALENDAR_WORDS = {word.casefold() for words in (calendar.month_name, calendar.month_abbr,
                                               calendar.day_name, calendar.day_abbr) for word in words if word}
_PLACE_START = re.compile(r"^(?:kuala|johor|pulau|bukit|kampung|bandar|tanjung|sungai)\b", re.I)
_NAME_CONTEXT = re.compile(r"\b(project|optimisation|optimization|university|college|sdn|bhd|skills)\b", re.I)
_NAME_LINKS = {"bin", "binti", "bt", "b.", "a/l", "a/p", "s/o", "d/o", "@"}


def name_from_line(line: str) -> str:
    bare = _CREDENTIALS.sub("", line.strip().lstrip("#").strip()).strip(" ,")
    words = bare.split()
    if (not 2 <= len(words) <= 7 or bare.casefold() in _catalog_names() or _PLACE_START.search(bare) or is_heading(bare)
            or _JOB_WORDS.search(bare) or _NAME_CONTEXT.search(bare)
            or any(w.casefold() in _SMALL_WORDS for w in words)):
        return ""
    if not all(w == "@" or re.fullmatch(r"[A-Za-z][A-Za-z'./-]*", w) for w in words):
        return ""
    return bare


def candidate_names(text: str) -> list[str]:
    names = []
    first = True
    for line in _clean_ocr(text).splitlines():
        bare = line.strip().lstrip("#").strip()
        if is_heading(bare) and not _is_personal_section(bare):
            break
        name = name_from_line(line)
        if name and (first or any(w.casefold() in _NAME_LINKS for w in name.split())):
            names.append(name)
        if bare and not is_heading(bare) and bare.casefold() not in {"resume", "cv", "curriculum vitae"}:
            if not (_JOB_WORDS.search(bare) or bare.casefold() in _catalog_names()):
                first = False
    return names


def remove_names(text: str, names: list[str]) -> str:
    # 1. Replace longest names first
    for name in sorted(set(names), key=len, reverse=True):
        words = name.split()
        given = []
        for word in words:
            if word.lower() in _NAME_LINKS:
                break
            given.append(word)
        variants = {name}
        if len(given) >= 2:
            variants.add(" ".join(given))
        # 2. Replace each variant, longest first
        for variant in sorted(variants, key=len, reverse=True):
            text = re.sub(r"(?<!\w)" + re.escape(variant) + r"(?!\w)", "[NAME]", text, flags=re.I)
        # 3. Replace single name parts
        for word in given:
            if word.islower():
                word = word.capitalize()
            # Calendar words are skipped so month names stay intact.
            if len(word) > 1 and word[0].isupper() and word.casefold() not in _CALENDAR_WORDS:
                for spelling in {word, word.capitalize(), word.upper()}:
                    text = re.sub(r"(?<!\w)" + re.escape(spelling) + r"(?!\w)(?!\s*\d)", "[NAME]", text)
    return text


def without_personal_details(markdown: str) -> str:
    # 1. Find names and first section
    lines = markdown.split("\n")
    names = candidate_names(markdown)
    name_lines = {i for i, line in enumerate(lines) if name_from_line(line) in names}
    # Lines before the first real section may hold the home city.
    first_section = next((i for i, l in enumerate(lines) if l.startswith("## ") and not _is_personal_section(l[3:])),
                         len(lines))
    # 2. Skip personal sections while scanning lines
    out, in_references = [], False
    for i, line in enumerate(lines):
        s = line.strip()
        if s.startswith("## "):
            in_references = _is_personal_section(s[3:])
            if in_references:
                continue
        if in_references:
            continue
        # 3. Drop contact, address and identity lines
        if _EMAIL.search(s) or _URL.search(s) or _ID.search(s) or _PERSONAL.match(s) or _ADDRESS.search(s):
            continue
        if any(_is_phone(m.group()) for m in _PHONE.finditer(s)):
            continue
        if i in name_lines:
            continue
        # 4. Drop header home city lines
        if i < first_section and _LOCATION.match(s) and not _JOB_WORDS.search(s):
            continue
        out.append(line)
    # 5. Remove names and tidy spacing
    return re.sub(r"\n{3,}", "\n\n", remove_names("\n".join(out), names)).strip() + "\n"
