"""Remove personal details from resume text before it is sent to an external LLM."""

import re

from app.services.resume_markdown import candidate_names, remove_names, to_markdown, without_personal_details

_EMAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")
_URL = re.compile(r"(?:https?://|www\.)\S+|\b(?:linkedin\.com|github\.com)/\S+", re.IGNORECASE)
_PHONE = re.compile(r"(?<!\d)(?:\+?6?0|\+65)?[\s-]?\(?\d{1,3}\)?[\s-]?\d{3,4}[\s-]?\d{3,4}(?!\d)")
_NRIC = re.compile(r"\b\d{6}-?\d{2}-?\d{4}\b")                    # Malaysian MyKad
_SG_ID = re.compile(r"\b[STFGM]\d{7}[A-Z]\b")                       # Singapore NRIC / FIN
_ADDRESS_LINE = re.compile(
    r"^.*\b(jalan|jln|lorong|taman|persiaran|lebuh|blk|block|street|road|avenue)\b.*$|^.*\b\d{5,6}\b.*\b("
    r"johor|kedah|kelantan|melaka|malacca|negeri sembilan|pahang|penang|pulau pinang|perak|perlis|sabah|sarawak|"
    r"selangor|terengganu|kuala lumpur|putrajaya|labuan|singapore)\b.*$",
    re.IGNORECASE | re.MULTILINE,
)
_SAID_NAME = re.compile(r"\b(my name is|my name's|call me|name:)\s+((?:(?!and\b|i\b|am\b)[a-z'/-]+\s*){1,4})", re.IGNORECASE)
_PERSONAL_LINE = re.compile(r"^\s*(date of birth|dob|age|gender|religion|race|marital status|nationality|ic no|nric)\b.*$",
                            re.IGNORECASE | re.MULTILINE)


def redact_personal_info(text: str, known_names: list[str] | None = None, first_line_is_name: bool = True) -> str:
    text = _EMAIL.sub("[EMAIL]", text)
    text = _URL.sub("[LINK]", text)
    text = _NRIC.sub("[ID]", text)
    text = _SG_ID.sub("[ID]", text)
    text = _PHONE.sub(lambda m: m.group() if re.fullmatch(r"(?:19|20)\d{2}\s*[-–]\s*(?:19|20)\d{2}",
                                                        m.group().strip()) else "[PHONE]", text)
    text = _ADDRESS_LINE.sub("[ADDRESS]", text)
    text = _PERSONAL_LINE.sub("[PERSONAL DETAIL]", text)
    names = list(known_names or [])
    if first_line_is_name:
        names += candidate_names(text)
        text = without_personal_details(to_markdown(text))
    text = remove_names(text, names)
    return _SAID_NAME.sub(lambda m: f"{m.group(1)} [NAME]" + m.group(2)[len(m.group(2).rstrip()):], text)


def clean_profile(value, known_names: list[str] | None = None):
    if isinstance(value, str):
        return redact_personal_info(value, known_names, first_line_is_name=False)
    if isinstance(value, list):
        return [clean_profile(item, known_names) for item in value]
    if isinstance(value, dict):
        return {key: clean_profile(item, known_names) for key, item in value.items()}
    return value


def said_names(text: str) -> list[str]:
    """Names from explicit introductions, e.g. 'my name is aina abdullah'."""
    return [m.group(2).strip() for m in _SAID_NAME.finditer(text)]
