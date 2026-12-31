import re
from datetime import date

from pydantic import BaseModel, Field

from app.agents import store
from app.agents.recruit_tools import _skills, strict_aliases


class JobDraft(BaseModel):
    title: str = Field(default="", max_length=300)
    description: str = Field(default="", max_length=20000)
    required_skills: list[str] = Field(default_factory=list, max_length=100)
    location: str = Field(default="", max_length=500)
    closing_date: date | None = None
    experience: str = Field(default="", max_length=100)
    education: str = Field(default="", max_length=100)
    work_mode: str = Field(default="", max_length=100)
    work_type: str = Field(default="", max_length=100)
    vacancies: int = 1
    salary: str = Field(default="", max_length=300)


_FAIR = re.compile(
    r"\byoung\s+(?:candidates?|applicants?|workers?|staff|graduates?)\b|"
    r"\b(?:young|male|female|single|married|unmarried|chinese|malay|indian|muslim|christian|hindu)"
    r"\s+(?:(?:candidates?|applicants?|workers?|staff|graduates?)\s+)?(?:only|preferred|required|wanted)\b|"
    r"\b(?:only|must be|prefer(?:red)?|seeking)\s+(?:young|male|female|single|married|chinese|malay|indian|muslim|christian|hindu)\b|"
    r"\b(?:age[ds]?\s*[:=]?\s*\d|under\s+\d{2}\s*(?:years?\s*old|y\.?o\b)|\d{2}\s*[-–]\s*\d{2}\s*years?\s*old)|"
    r"\b(?:age|gender|race|religion|marital status)\s*(?:requirement|restriction|:|=)", re.I)
_LANGUAGE = re.compile(r"\b(?:malay|mandarin|english|tamil|chinese|arabic|japanese|korean|bahasa)"
                       r"(?:[- ]speaking|\s+(?:speakers?|language|fluency|proficiency))\b|"
                       r"\b(?:speak|fluent in|proficient in)\s+(?:malay|mandarin|english|tamil|chinese|bahasa)\b", re.I)
_CONTACT = re.compile(r"[\w.+-]+@[\w.-]+\.[a-z]{2,}|(?:https?://|www\.)\S+|"
                      r"\b[\w-]+\.(?:com|org|net|my|io)\b|(?<!\w)\+?\d[\d ()-]{7,}\d(?!\w)", re.I)


_FEE = re.compile(
    r"\b(?:pay|send|transfer|put down|must buy)\b[^.!?;\n]{0,42}\b(?:fee|deposit|registration|starter kit)\b"
    r"|\b(?:fee|deposit|registration payment|starter kit)\b\s+(?:is\s+)?(?:required|upfront|payable)\b",
    re.I,
)
_PAY_PROMISE = re.compile(
    r"\b(?:(?:easy|big|quick)\s+money|guaranteed\s+(?:pay|earnings|income)|unlimited\s+earnings"
    r"|earn\s+cash\s+(?:daily|weekly))\b",
    re.I,
)
_EARNING_PHRASE = re.compile(
    r"\b(?:earn|make|receive|get)\s+(?:up\s+to\s+)?(?:RM\s*\d|\$\s*\d|(?:cash|money)\b)",
    re.I,
)
_NO_EXPERIENCE = re.compile(r"\bno\s+experience\s+(?:needed|required)\b", re.I)
_REMOTE = re.compile(r"\b(?:work(?:ing)? from home|work-from-home|remote)\b", re.I)
_EXTERNAL_APPLICATION = re.compile(
    r"\b(?:apply|contact|message|call|text|reach out|send (?:your )?(?:resume|cv))\b[^.!?;\n]{0,65}"
    r"(?:whatsapp|telegram|wechat|signal\b|https?://|www\.|\+?\d[\d ()-]{7,}\d)",
    re.I,
)
_COMPANY_CONTACT = re.compile(
    r"\b[\w.+-]+@(?!(?:gmail|yahoo|hotmail|outlook|icloud|protonmail)\.)[\w.-]+\.[a-z]{2,}"
    r"|\b(?:jalan|lorong|persiaran|street|avenue|company address|office address)\s*:?\s+[\w\d]",
    re.I,
)


def suspicious_signals(draft: JobDraft):
    description = draft.description
    terms = f"{draft.title} {description}"
    pay_promise = _PAY_PROMISE.search(terms) or (
        _EARNING_PHRASE.search(terms) and _NO_EXPERIENCE.search(terms)
    )
    if any(_FEE.search(line) and not re.search(r"\b(?:no (?:application |registration )?(?:fees?|deposits?)|(?:never|do not|don't) (?:pay|send|transfer|buy)|not required)\b", line, re.I)
           for line in re.split(r"[.!?;\n]", terms)):
        yield "Applicants may be asked to pay a fee or buy a starter kit."
    if pay_promise:
        yield "The posting promises earnings. Check that it explains the pay and the work."
    if (_EXTERNAL_APPLICATION.search(description)
            and not _COMPANY_CONTACT.search(f"{description} {draft.location}")
            and not re.search(r"\bapply (?:through|on|via) careerbridge\b", description, re.I)):
        yield "The posting directs applicants to a phone, messaging app or outside link without giving a company email or address."
    if pay_promise and _REMOTE.search(f"{draft.work_mode} {terms}"):
        yield "The posting combines working from home with an earnings promise."


def unfair(text: str) -> bool:
    return bool(_FAIR.search(text))


def _is_contact(value, known):
    # Skip dates, salary ranges and skill names like ASP.NET, which are not contact details.
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}|\d+\s+[-–]\s+\d+", value.strip()):
        return False
    return not strict_aliases(value) & known


def check(draft: JobDraft) -> dict:
    # 1. Prepare the findings list
    started = store.now()
    findings = []
    known = set().union(*(strict_aliases(s) for s in _skills()))

    def add(level, field, text, why):
        findings.append({"level": level, "field": field, "text": text, "why": why})

    # 2. Check each text field
    for field in ("title", "description", "required_skills", "location", "experience", "education", "work_mode",
                  "work_type", "salary"):
        value = getattr(draft, field)
        text = " ".join(value) if isinstance(value, list) else value
        if _FAIR.search(text):
            add("fix", field, "Please remove personal traits as hiring requirements.",
                "Hiring must be fair. Age, gender, race, religion and marital status are not allowed as requirements.")
        if _LANGUAGE.search(text):
            add("look", field, "Check that this language is needed for the work.",
                "A language requirement is fine when the job really needs it.")
        if any(_is_contact(m.group(), known) for m in _CONTACT.finditer(text)):
            add("fix", field, "Please remove contact details and links.", "Applicants should apply through CareerBridge.")
    # 3. Look for scam patterns
    for reason in suspicious_signals(draft):
        add("look", "description", reason, "Review the job details before making a decision.")
    # 4. Check the title and description
    title = draft.title.strip()
    if len(title.split()) < 2 or title.lower() in {"job vacancy", "staff wanted", "team member", "job opening"}:
        add("look", "title", "Use a clear role name.", "The title should explain what work is offered.")
    if len(title) > 80:
        add("look", "title", "Shorten the job title.", "A title under 81 characters is easier to read.")
    if len(draft.description.split()) < 30:
        add("look", "description", "Add the main duties and a typical working day.", "The description is too short to explain the work.")
    # 5. Check the required skills
    skills = [s.strip() for s in draft.required_skills if s.strip()]
    if not skills:
        add("fix", "required_skills", "Add the skills needed for this job.", "The evidence report needs required skills to check.")
    if len(skills) > 12:
        add("look", "required_skills", "Consider a shorter list of required skills.", "More than 12 skills can make the main requirements unclear.")
    if any(not strict_aliases(s).intersection(known) for s in skills):
        add("look", "required_skills", "Some required skills are outside the skill catalogue.",
            "The evidence report cannot check those skills. Review the skill names.")
    # 6. Check experience and closing date
    if re.search(r"\b(junior|intern|internship)\b", title, re.I):
        years = re.findall(r"\b(\d+)\s*(?:\+|[-–]\s*\d+)?\s*years?", draft.description + " " + draft.experience, re.I)
        if any(int(n) >= 3 for n in years):
            add("look", "experience", "Check the experience needed for this junior or intern role.",
                "Asking for three or more years may not fit an early career role.")
    if draft.closing_date is None or draft.closing_date < date.today():
        add("fix", "closing_date", "Choose a current or future closing date.", "Applicants need an open application period.")
    return {"findings": findings, "receipt": {
        "kind": "automatic", "actor": "Job draft check", "trigger": "draft checked", "started_at": started,
        "finished_at": store.now(), "checked": {"findings": len(findings)},
        "sources": [{"type": "job_draft", "version": 1}], "policy": None, "model_used": False,
        "next_decision": "You decide what to change"}}
