"""The brain: one tool loop for every agent."""

import copy
import hashlib
import json
import re
import threading
import time
from contextvars import copy_context
from datetime import UTC, date, datetime, timedelta

from pydantic import ValidationError

from app.agents import store
from app.core import scope
from app.db import seeker_store as remote
from app.agents.tools import Tool, ToolError, coverage
from app.matching.roles import load_roles
from app.llm.client import BudgetExceeded, DailyLimitReached, LLMUnavailable, chat_tools
from app.llm.redact import redact_personal_info, said_names

# Cap tool steps per run
MAX_STEPS = 8
# Cap model turns per run, counting every pause and resume
MAX_MODEL_CALLS = 16
# Cap tokens used by one run
MAX_RUN_TOKENS = 80_000
# Stop a tool try after this many seconds
TOOL_TIMEOUT = 10
# Wait this many seconds before asking the model again after an outage
MODEL_RETRY_WAIT = 2
# Cap tool threads alive at once, running or stuck
MAX_STUCK_TOOLS = 4
_stuck: set[threading.Thread] = set()
_slots = threading.Lock()


class ToolTimeout(Exception):
    pass

REPLY_STATES = {"user", "reply"}
PLAN_STATE = "plan"
# Map each pause kind to a run status
PAUSE_STATUS = {"user": "paused_for_user", "plan": "paused_for_user", "candidate": "paused_for_user",
                "approval": "paused_for_approval"}


class WrongState(ValueError):
    pass


_NAME_LINKS = {"bin", "binti", "a/l", "a/p", "van", "de"}
_I_AM = re.compile(r"\b((?i:i am|i'm))\s+([A-Z][a-z'-]+(?:\s+[A-Z][a-z'-]+){0,3})")
_job_words: set[str] = set()


def _is_job_words(words: list[str]) -> bool:
    # A job title after "i am" is not a person's name.
    if not _job_words:
        for role in load_roles():
            for text in [role["title"], *role["aka"]]:
                _job_words.update(w.lower() for w in re.findall(r"[A-Za-z]+", text))
        _job_words.update({"junior", "senior", "fresh", "graduate", "intern", "student", "entry", "mid", "level", "lead"})
    return any(w.lower() in _job_words for w in words)


def _hash(word: str, salt: str) -> str:
    return hashlib.sha256(f"{salt}:{word.lower()}".encode()).hexdigest()[:16]


def clean(text: str, known_names: list[str] | None = None, run: dict | None = None) -> str:
    # Names stay in the run only as salted hashes.
    if run is not None:
        hashes = set(run["context"].setdefault("name_hashes", []))
        names = said_names(text) + [m.group(2) for m in _I_AM.finditer(text) if not _is_job_words(m.group(2).split())]
        for name in names:
            hashes |= {_hash(w, run["id"]) for w in name.split() if len(w) > 1 and w.lower() not in _NAME_LINKS}
        run["context"]["name_hashes"] = sorted(hashes)
    text = redact_personal_info(text, known_names, first_line_is_name=False)
    if run is not None and run["context"]["name_hashes"]:
        found = set(run["context"]["name_hashes"])
        text = re.sub(r"[A-Za-z'-]{2,}", lambda m: "[NAME]" if _hash(m.group(0), run["id"]) in found else m.group(0), text)
    return text


def _call_with_deadline(fn, *args):
    # A stuck thread cannot be killed, so only read-only tools retry.
    # 1. Wrap the call so errors come back
    box: dict = {}

    def work() -> None:
        try:
            box["value"] = fn(*args)
        except BaseException as exc:  # noqa: BLE001  handed back to the caller below
            box["error"] = exc

    # 2. Take a thread slot
    context = copy_context()
    worker = threading.Thread(target=context.run, args=(work,), daemon=True)
    # Take the slot before starting, so parallel runs cannot pass the cap.
    with _slots:
        _stuck.difference_update({t for t in _stuck if not t.is_alive()})
        if len(_stuck) >= MAX_STUCK_TOOLS:
            raise ToolTimeout("too many tools are still running")
        _stuck.add(worker)
    # 3. Wait for the answer
    worker.start()
    worker.join(TOOL_TIMEOUT)
    if worker.is_alive():
        raise ToolTimeout(f"no answer after {TOOL_TIMEOUT} s")
    # 4. Return the value or the error
    if "error" in box:
        raise box["error"]
    return box["value"]


def _step(run: dict, tool: str, input_summary: str, result_summary: str, status: str, why: str,
          tries: int = 1, ms: int = 0) -> None:
    if scope.current():
        input_summary = ""
        result_summary = {"ok": "Step completed", "waiting": "Waiting for a person",
                          "retry": "Another attempt is needed"}.get(status, "Step could not finish")
        why = ""
    run["steps_used"] += 1
    run["steps"].append({"n": run["steps_used"], "tool": tool, "input_summary": input_summary[:160],
                         "result_summary": result_summary[:200], "status": status, "tries": tries, "ms": ms,
                         "why_next": why[:200], "created_at": store.now()})


def _inputs(args: dict) -> str:
    shown = {k: v for k, v in args.items() if k not in ("why", "message")}
    return ", ".join(f"{k}={v}" for k, v in shown.items()) if shown else "-"


class OverLimit(Exception):
    pass


def _ask_model(chat, msgs: list[dict], schemas: list[dict], run: dict):
    # A retry uses up a model call too, but a limit error is never retried.
    for attempt in (1, 2):
        # 1. Stop at the run limits
        if run.get("model_calls", 0) >= MAX_MODEL_CALLS or run.get("tokens_used", 0) >= MAX_RUN_TOKENS:
            raise OverLimit()
        # 2. Ask the model
        run["model_calls"] = run.get("model_calls", 0) + 1
        started = time.perf_counter()
        try:
            reply = chat(msgs, schemas, purpose=f"agent_{run['agent']}", user_id=run["owner_id"])
        except (DailyLimitReached, BudgetExceeded):
            raise
        # 3. Retry once after an outage
        except LLMUnavailable:
            run.setdefault("turns", []).append({"n": run["model_calls"], "tokens": 0, "ms": 0, "ok": False})
            if attempt == 2:
                raise
            time.sleep(MODEL_RETRY_WAIT)
            continue
        # 4. Record tokens and time
        run["tokens_used"] = run.get("tokens_used", 0) + reply.tokens
        run.setdefault("turns", []).append({"n": run["model_calls"], "tokens": reply.tokens,
                                            "ms": round((time.perf_counter() - started) * 1000), "ok": True})
        return reply
    raise AssertionError("unreachable")


def _run_tool(run: dict, tool: Tool, args) -> tuple[dict, str, str, int, int]:
    # 1. Start the timer
    started = time.perf_counter()

    def elapsed() -> int:
        return round((time.perf_counter() - started) * 1000)

    # 2. Try once, or twice for read-only tools
    for attempt in (1, 2) if tool.retry_safe else (1,):
        try:
            # Demo switch: fail the first try once.
            if run["context"].get("fail_once") == tool.name and not run["context"].get("failed_once"):
                run["context"]["failed_once"] = True
                raise ToolTimeout("demo timeout")
            # 3. Run the tool on a copy of the context
            result, summary = _call_with_deadline(tool.run, copy.deepcopy(run["context"]), args)
            return result, summary, "retry" if attempt == 2 else "ok", attempt, elapsed()
        # Hand tool errors back to the model so it can try another route.
        except ToolError as exc:
            return {"error": str(exc)}, str(exc), "failed", attempt, elapsed()
        except Exception as exc:  # noqa: BLE001  timeouts and crashes get one more try if the tool is read-only
            if attempt == 2 or not tool.retry_safe:
                return ({"error": "The tool failed. A person will look at it."},
                        f"failed after {attempt} {'try' if attempt == 1 else 'tries'}: {type(exc).__name__}",
                        "failed", attempt, elapsed())
    raise AssertionError("unreachable")


def advance(run: dict, tools: list[Tool], system: str, *, chat=chat_tools, save=store.save_run,
            on_unavailable=None) -> dict:
    # 1. Build the opening messages
    msgs = run["checkpoint"]["messages"]
    if not msgs:
        msgs.append({"role": "system", "content": system})
        msgs.append({"role": "user", "content": f"Context: {run['context'].get('note', '')}\n\n"
                                                f"Goal: {clean(run['goal'], run['context'].get('known_names'), run)}"})
    # 2. Index the allowed tools
    allowed = {t.name: t for t in tools}
    schemas = [t.schema() for t in tools]
    report_failure = "The evidence report could not be prepared." if run["agent"] == "recruitment" else None
    run["status"] = "running"
    # 3. Loop until the run stops
    while run["steps_used"] < MAX_STEPS:
        try:
            reply = _ask_model(chat, msgs, schemas, run)
        except OverLimit:
            run.update(status="failed", reply=report_failure or "This conversation reached its length limit. A person can look at this run.")
            save(run)
            return run
        except LLMUnavailable as exc:
            _step(run, "language_model", "next step", str(exc), "failed", "The AI service did not answer.")
            if on_unavailable and not any(turn["ok"] for turn in run.get("turns", [])):
                on_unavailable(run)
                save(run)
                return run
            run.update(status="failed", reply=report_failure or
                       "The coach cannot think right now. Your results are saved; please try again later.")
            save(run)
            return run
        msgs.append(reply.message)
        if not reply.tool_calls:
            run.update(status="paused_for_user", reply=reply.content)
            run["checkpoint"]["waiting_for"] = "reply"
            save(run)
            return run
        # 4. Run each tool call
        paused = None
        for call in reply.tool_calls:
            # The API needs an answer for every call, even skipped ones.
            if paused or run["steps_used"] >= MAX_STEPS:
                why = "waiting for the user" if paused else "the step limit was reached"
                msgs.append({"role": "tool", "tool_call_id": call["id"], "content": f"Skipped: {why}."})
                continue
            tool = allowed.get(call["name"])
            if tool is None:
                _step(run, "unavailable_tool" if scope.current() else call["name"], "-", "not allowed for this agent", "failed", "")
                msgs.append({"role": "tool", "tool_call_id": call["id"], "content": json.dumps({"error": "This tool is not allowed."})})
                save(run)
                continue
            try:
                args = tool.args.model_validate(call["arguments"] or {})
            except ValidationError as exc:
                _step(run, tool.name, "-", f"invalid arguments: {exc.errors()[0]['msg']}", "failed", "")
                msgs.append({"role": "tool", "tool_call_id": call["id"],
                             "content": json.dumps({"error": "Invalid arguments.", "detail": exc.errors()[0]["msg"]})})
                save(run)
                continue
            if tool.check:
                try:
                    tool.check(run["context"], args)
                except ToolError as exc:
                    _step(run, tool.name, _inputs(args.model_dump()), str(exc), "failed", args.why)
                    msgs.append({"role": "tool", "tool_call_id": call["id"], "content": json.dumps({"error": str(exc)})})
                    save(run)
                    continue
            if tool.pauses:
                text = getattr(args, "question", None) or f"{getattr(args, 'message', '')} Shall I save this plan?".strip()
                if tool.pauses == "approval":
                    text = f"Waiting for a recruiter to approve: {text}"
                _step(run, tool.name, _inputs(args.model_dump()), f"waiting for the user: {text}", "waiting", args.why)
                msgs.append({"role": "tool", "tool_call_id": call["id"], "content": "Waiting for the user."})
                run["checkpoint"]["waiting_for"] = tool.pauses
                run["checkpoint"]["draft"] = args.model_dump() if tool.pauses in (PLAN_STATE, "approval") else None
                run["reply"] = text
                paused = tool.pauses
                save(run)
                continue
            # 5. Run the tool and log the step
            result, summary, status, tries, ms = _run_tool(run, tool, args)
            _step(run, tool.name, _inputs(args.model_dump()), summary, status, args.why, tries, ms)
            # Private results stay in the run, never in the model's history.
            shown = {k: v for k, v in result.items() if k != "private"}
            msgs.append({"role": "tool", "tool_call_id": call["id"], "content": json.dumps(shown, ensure_ascii=False)})
            if tool.keep and status != "failed":
                run["context"][tool.keep] = result
            if tool.finishes and status != "failed":
                paused = "finished"
            save(run)
        # 6. Finish or pause the run
        if paused == "finished":
            retried = any(s["status"] == "retry" for s in run["steps"])
            run.update(status="recovered" if retried else "done", finished_at=store.now())
            run["checkpoint"].update(waiting_for=None, draft=None)
            save(run)
            return run
        if paused:
            run["status"] = PAUSE_STATUS[paused]
            save(run)
            return run
    run.update(status="failed", reply=report_failure or "I stopped after the step limit. A person can look at this run.")
    save(run)
    return run


def resume(run: dict, expect: set[str], text: str, tools: list[Tool], system: str, **kw) -> dict:
    if run["status"] not in ("paused_for_user", "paused_for_approval") or run["checkpoint"]["waiting_for"] not in expect:
        raise WrongState("This run is not waiting for that.")
    run["checkpoint"]["messages"].append({"role": "user", "content": clean(text, run["context"].get("known_names"), run)})
    run["checkpoint"]["waiting_for"] = None
    run["checkpoint"]["draft"] = None
    return advance(run, tools, system, **kw)


def reply(run: dict, text: str, tools: list[Tool], system: str, **kw) -> dict:
    return resume(run, REPLY_STATES, text, tools, system, **kw)


def revise_plan(run: dict, text: str, tools: list[Tool], system: str, **kw) -> dict:
    return resume(run, {PLAN_STATE}, f"Please change the plan: {text}", tools, system, **kw)


def confirm_plan(run: dict, save=store.save_run, save_mission=store.save_mission) -> dict:
    from app.agents import events

    signed_in = scope.current() is not None
    # 1. Reuse a saved mission
    # The mission id equals the run id, so a repeat call is safe.
    if run["context"].get("mission_id"):
        mission = store.get_mission(run["context"]["mission_id"])
        if not signed_in:
            events.mission_created(mission)
        return mission
    # 2. Check a plan is waiting
    draft = run["checkpoint"].get("draft")
    if run["checkpoint"].get("waiting_for") != PLAN_STATE or not draft:
        raise WrongState("There is no plan waiting for confirmation.")
    if signed_in:
        # The database saves the mission, its steps and the practice task together.
        return remote.confirm_plan(run)
    # 3. Build the local mission
    mission = store.get_mission(run["id"])
    if mission is None:
        due, steps = date.today(), []
        for i, s in enumerate(draft["steps"], 1):
            due = due + timedelta(weeks=s["weeks"])
            steps.append({"n": i, "task": s["task"], "due": due.isoformat(), "status": "todo", "evidence": None,
                          "evidence_level": None})
        # Score the plan's own role and level.
        try:
            current = coverage(run["context"], draft["role_id"], draft["level"])
        except ToolError:
            current = None
        mission = {"id": run["id"], "owner_id": run["owner_id"], "run_id": run["id"], "goal": run["goal"],
                   "target_role": draft["role_id"], "level": draft["level"], "deadline": steps[-1]["due"],
                   "current_match": current, "status": "active", "steps": steps,
                   "created_at": datetime.now(UTC).isoformat(timespec="seconds")}
        save_mission(mission)
    # 4. Log the saved plan
    events.mission_created(mission)
    _step(run, "save_mission", f"{len(mission['steps'])} steps", f"saved after the user confirmed, due {mission['deadline']}",
          "ok", "L2: the user confirmed their own plan.")
    # 5. Close the run
    retried = any(s["status"] == "retry" for s in run["steps"])
    run.update(status="recovered" if retried else "done", finished_at=store.now(),
               reply="Your plan is saved. You can follow it on your mission board.")
    run["checkpoint"].update(waiting_for=None, draft=None)
    run["context"]["mission_id"] = mission["id"]
    save(run)
    return mission
