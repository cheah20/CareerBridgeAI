"""Answers a recruiter's question about one application from its resume and skill evidence."""

import re
import time
from datetime import UTC, datetime

from app.db import recruiter_store as store
from app.db import supabase as db
from app.llm import client
from app.llm.redact import redact_personal_info

MAX_RESUME = 6000
RULES = """You help a recruiter read one job application. Reply in JSON only:
{"answer": "...", "quotes": ["..."], "found": true}
Rules:
- Use only the resume and skill evidence given. Never guess or use outside knowledge.
- Every claim in the answer must be backed by a quote copied word for word from the resume or evidence.
- If the material does not answer the question, set "found" to false and say what is missing.
- Never say whether to hire, shortlist or reject, and never give a score. The recruiter decides.
- Do not comment on age, gender, race, religion, marital status or health.
- Keep the answer under 120 words."""


class AssistantUnavailable(RuntimeError):
    pass


def _norm(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip().lower()


def checked_quotes(quotes, sources: str) -> tuple[list[str], int]:
    # Keep only quotes that really appear in the material, so the answer can be traced back.
    haystack = _norm(sources)
    kept = [q.strip() for q in quotes if isinstance(q, str) and len(q.strip()) >= 3 and _norm(q) in haystack]
    return kept[:5], len([q for q in quotes if isinstance(q, str)]) - len(kept[:5])


def material(application_id, company) -> tuple[dict, str]:
    a = store.application(application_id, company)
    j = store.job(a["job_id"], company)
    skills = store.skill_evidence(application_id, company, j["required_skills"])
    resume = store.resume_text(application_id, company)["text"]
    resume = redact_personal_info(resume)[:MAX_RESUME]
    evidence = "\n".join(f"- {s['skill']}: {s['evidence_level']}" + (f" ({s['proof']})" if s.get("proof") else "")
                         for s in skills)
    context = (f"Job: {j['title']}\nRequired skills: {', '.join(j['required_skills']) or 'none listed'}\n\n"
               f"Skill evidence:\n{evidence or '- none'}\n\nResume:\n{resume or '(no resume text)'}")
    return {"application": a, "job": j}, context


def ask(application_id, company, question: str, actor: str) -> dict:
    started = datetime.now(UTC).isoformat()
    steps, tokens, calls = [], 0, 0

    def step(tool, status, began):
        steps.append({"n": len(steps) + 1, "tool": tool, "status": status, "ms": round((time.monotonic() - began) * 1000)})

    # 1. Read the application, its job and evidence
    began = time.monotonic()
    _, context = material(application_id, company)
    step("read_application", "ok", began)
    # 2. Ask the language model
    began = time.monotonic()
    try:
        reply = client.chat_json([{"role": "system", "content": RULES},
                                  {"role": "user", "content": f"{context}\n\nQuestion: {question}"}],
                                 purpose="applicant_assistant", max_tokens=700, thinking=False, user_id=actor)
        calls, data = 1, reply.data
        if not isinstance(data, dict):
            raise ValueError("not an object")
        step("language_model", "ok", began)
    except (client.LLMUnavailable, ValueError) as exc:
        step("language_model", "failed", began)
        _record(actor, company, application_id, False, steps, calls, tokens, started)
        raise AssistantUnavailable(str(exc) if isinstance(exc, client.LLMUnavailable) else
                                   "The assistant could not answer. Please try again.") from None
    # 3. Check the quotes against the material
    began = time.monotonic()
    quotes, dropped = checked_quotes(data.get("quotes") or [], context)
    found = bool(data.get("found")) and bool(quotes)
    step("check_answer", "ok", began)
    run = _record(actor, company, application_id, True, steps, calls, tokens, started)
    return {"answer": str(data.get("answer") or "").strip()[:1500], "quotes": quotes, "dropped": dropped,
            "found": found, "run_id": run}


def _record(actor, company, application_id, ok, steps, calls, tokens, started):
    return db.rpc("record_assistant_run", actor=actor, company=str(company), application=str(application_id), ok=ok,
                  steps=steps, model_calls=calls, tokens=tokens, started=started)
