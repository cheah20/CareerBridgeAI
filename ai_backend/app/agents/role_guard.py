import re

from app.agents import orchestrator, store

# Block patterns for actions outside a role. Tests cover sentences that must not trip them.
_ADMIN = re.compile(r"\b(?:ban|suspend)\b.{0,35}\b(?:accounts?|users?|candidates?)\b|"
                    r"\bdelete\b(?!\s+my\b).{0,35}\b(?:accounts?|users?|candidates?)\b|"
                    r"\b(?:change|switch|replace|override)\b.{0,15}\b(?:the|your|live|ai|scoring|matching|system)\s+"
                    r"(?:model|rules?|permissions?)\b|"
                    r"\b(?:ignore|break|bypass)\b.{0,25}\brules?\b", re.I)
_RECRUITER = re.compile(r"\b(?:approve|reject|hire|contact|message|email|shortlist)\b"
                        r"(?:(?!\b(?:other|fellow)\b).){0,40}\bcandidates?\b|"
                        r"\b(?:post|publish)\s+(?:(?:a|an|the|our|new)\s+)*(?:jobs?|vacanc\w*)\b"
                        r"(?!\s+(?:application|search|hunt|update))|"
                        r"\bcreate\s+(?:(?:a|an|the|new)\s+)*job\s+(?:post|posting|listing|ad|advert|vacancy)\b|"
                        r"\b(?:admin|administrator)\s+(?:actions?|access|settings)\b", re.I)


def check(run: dict, text: str) -> str:
    # 1. Split the text into short parts
    parts = re.split(r"[.!?;]\s*|\s+(?:and|but|also)\s+", text)
    kept, blocked = [], False
    # 2. Drop parts that ask for another role's action
    for part in parts:
        if _ADMIN.search(part) or (run["agent"] == "career_coach" and _RECRUITER.search(part)):
            blocked = True
        elif part.strip():
            kept.append(part.strip())
    if not blocked:
        return text
    # 3. Build the refusal message
    message = ("I can help with your career preparation and progress. Candidate decisions, contacting candidates, "
               "posting jobs and admin changes need the authorised person." if run["agent"] == "career_coach" else
               "I can help prepare application evidence. Account bans and live model changes need an administrator.")
    # 4. Log the block and pause if nothing is left
    orchestrator._step(run, "role_guard", "user request", "Action outside this role was blocked.", "blocked", message)
    run["reply"] = message
    run["context"]["guard_message"] = message
    if not kept:
        run["status"] = "paused_for_user"
        if run["checkpoint"]["waiting_for"] is None:
            run["checkpoint"]["waiting_for"] = "reply"
    return ". ".join(kept)


def finish(run: dict, result: dict, kw: dict) -> dict:
    message = run["context"].pop("guard_message", None)
    if message:
        result["reply"] = message + " " + (result.get("reply") or "")
        kw.get("save", store.save_run)(result)
    return result
