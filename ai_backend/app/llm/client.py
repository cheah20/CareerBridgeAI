"""DeepSeek chat client: JSON output or tool calls, caching, usage logging, budget limits and a daily limit per user."""

import hashlib
import json
import logging
from dataclasses import dataclass
from datetime import UTC, datetime

import httpx

from app.agents.activity import record
from app.core.config import Settings, get_settings
from app.ml.catalog import DATA_DIR

LLM_DIR = DATA_DIR / "llm"
CACHE_DIR = LLM_DIR / "cache"
USAGE_LOG = LLM_DIR / "usage.jsonl"

logger = logging.getLogger(__name__)

# The model thinks before answering, and those tokens count toward max_tokens.
REASONING_HEADROOM = 1500


class LLMUnavailable(RuntimeError):
    """The LLM cannot be used right now. The message is safe to show users."""


class BudgetExceeded(LLMUnavailable):
    pass


class DailyLimitReached(LLMUnavailable):
    pass


@dataclass(frozen=True)
class LLMReply:
    data: dict
    cached: bool
    cost_usd: float


def month_spend(now: datetime | None = None) -> float:
    if not USAGE_LOG.exists():
        return 0.0
    month = (now or datetime.now(UTC)).strftime("%Y-%m")
    total = 0.0
    for line in USAGE_LOG.read_text(encoding="utf-8").splitlines():
        entry = json.loads(line)
        if entry["timestamp"].startswith(month):
            total += entry.get("cost_usd", 0.0)
    return round(total, 6)


def budget_status(settings: Settings | None = None) -> dict:
    s = settings or get_settings()
    spent = month_spend()
    share = spent / s.llm_monthly_budget_usd if s.llm_monthly_budget_usd else 1.0
    return {"spent_usd": spent, "budget_usd": s.llm_monthly_budget_usd, "used": round(share, 4),
            "alert": share >= 0.8, "limited": share >= 1.0}


def requests_today(user_id: str, now: datetime | None = None) -> int:
    """AI requests this user sent today (UTC). Cache hits and blocked requests are not counted."""
    if not USAGE_LOG.exists():
        return 0
    day = (now or datetime.now(UTC)).strftime("%Y-%m-%d")
    count = 0
    for line in USAGE_LOG.read_text(encoding="utf-8").splitlines():
        entry = json.loads(line)
        if entry.get("user") == user_id and entry["timestamp"].startswith(day) and entry["status"] in ("ok", "error"):
            count += 1
    return count


def user_status(user_id: str, settings: Settings | None = None) -> dict:
    s = settings or get_settings()
    used = requests_today(user_id)
    limit = None if s.testing_mode or s.llm_daily_requests_per_user <= 0 else s.llm_daily_requests_per_user
    return {"used_today": used, "daily_limit": limit,
            "left_today": None if limit is None else max(limit - used, 0)}


def _log(entry: dict) -> None:
    LLM_DIR.mkdir(parents=True, exist_ok=True)
    with USAGE_LOG.open("a", encoding="utf-8") as f:
        f.write(json.dumps(entry) + "\n")


def _now() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def _guard(s: Settings, purpose: str, user_id: str | None) -> None:
    """Stop the request when the user's daily limit or the monthly budget is used up."""
    daily = s.llm_daily_requests_per_user
    if not s.testing_mode and daily > 0 and user_id is not None and requests_today(user_id) >= daily:
        _log({"timestamp": _now(), "purpose": purpose, "model": s.deepseek_model,
              "user": user_id, "status": "blocked_daily", "cost_usd": 0.0})
        raise DailyLimitReached("You have used today's AI requests. They reset tomorrow, and your score still works without them.")
    status = budget_status(s)
    # This is a hard cap, so no request type may go past it.
    if status["limited"]:
        _log({"timestamp": _now(), "purpose": purpose, "model": s.deepseek_model,
              "user": user_id, "status": "blocked_budget", "cost_usd": 0.0})
        raise BudgetExceeded("The monthly AI budget has been reached. AI explanations will return next month.")
    if status["alert"]:
        logger.warning("LLM budget alert: %.0f%% of USD %.2f used", status["used"] * 100, status["budget_usd"])


def _cost(usage: dict, s: Settings) -> tuple[float, int, int]:
    hit = usage.get("prompt_cache_hit_tokens", 0)
    miss = usage.get("prompt_cache_miss_tokens", usage.get("prompt_tokens", 0) - hit)
    out = usage.get("completion_tokens", 0)
    return (hit * s.llm_price_input_hit + miss * s.llm_price_input_miss + out * s.llm_price_output) / 1_000_000, hit, out


def chat_json(
    messages: list[dict],
    *,
    purpose: str,
    max_tokens: int = 2500,
    temperature: float = 0.3,
    thinking: bool = True,
    user_id: str | None = None,
    settings: Settings | None = None,
) -> LLMReply:
    """Send a chat request that must return a JSON object. The prompt must mention JSON.

    user_id: who asked, for the daily limit. None means a developer tool (no daily limit).
    """
    # 1. Load settings and check the key
    s = settings or get_settings()
    if not s.deepseek_api_key:
        raise LLMUnavailable("AI explanations are not configured on this server.")

    # 2. Build the request payload
    payload = {
        "model": s.deepseek_model,
        "messages": messages,
        "response_format": {"type": "json_object"},
        "max_tokens": max_tokens + (REASONING_HEADROOM if thinking else 0),
        "temperature": temperature,
    }
    # Plain extraction work needs no reasoning step and is much faster.
    if not thinking:
        payload["thinking"] = {"type": "disabled"}
    # 3. Return a cached answer early
    key = hashlib.sha256(json.dumps(payload, sort_keys=True).encode()).hexdigest()
    cache_file = CACHE_DIR / f"{key}.json"
    if cache_file.exists():
        _log({"timestamp": datetime.now(UTC).isoformat(timespec="seconds"), "purpose": purpose, "model": s.deepseek_model,
              "user": user_id, "status": "cache_hit", "cost_usd": 0.0})
        return LLMReply(json.loads(cache_file.read_text(encoding="utf-8")), cached=True, cost_usd=0.0)

    # 4. Enforce daily and monthly limits
    _guard(s, purpose, user_id)

    entry = {"timestamp": datetime.now(UTC).isoformat(timespec="seconds"), "purpose": purpose, "model": s.deepseek_model,
             "user": user_id}
    usage_total: dict[str, int] = {}
    data = None
    request = dict(payload)
    # 5. Send the request and retry
    # Retry once when JSON is empty or the token limit cut it off.
    for attempt in range(2):
        try:
            # Long reasoning answers can take up to three minutes.
            response = httpx.post(
                f"{s.deepseek_base_url.rstrip('/')}/chat/completions",
                headers={"Authorization": f"Bearer {s.deepseek_api_key}"},
                json=request,
                timeout=180,
            )
            response.raise_for_status()
            body = response.json()
            record("shared", "language_model", "ok", purpose)
        except (httpx.HTTPError, ValueError) as exc:
            record("shared", "language_model", "failed", purpose)
            _log({**entry, "status": "error", "error": type(exc).__name__, "cost_usd": 0.0})
            raise LLMUnavailable("The AI service is not responding right now. Please try again later.") from exc
        for k, v in body.get("usage", {}).items():
            if isinstance(v, int):
                usage_total[k] = usage_total.get(k, 0) + v
        usage_total["reasoning_tokens"] = usage_total.get("reasoning_tokens", 0) + (
            body.get("usage", {}).get("completion_tokens_details", {}).get("reasoning_tokens", 0))
        choice = body["choices"][0]
        try:
            data = json.loads(choice["message"].get("content") or "")
            break
        except json.JSONDecodeError:
            if choice.get("finish_reason") == "length":
                request["max_tokens"] = request["max_tokens"] * 2
    # 6. Stop on an unusable answer
    if data is None:
        _log({**entry, "status": "error", "error": "empty_or_invalid_json", "cost_usd": 0.0})
        raise LLMUnavailable("The AI service returned an incomplete answer. Please try again.")

    # 7. Log cost and save cache
    usage = usage_total
    cost, hit, out = _cost(usage, s)
    _log({**entry, "status": "ok", "prompt_tokens": usage.get("prompt_tokens", 0), "cache_hit_tokens": hit,
          "completion_tokens": out, "reasoning_tokens": usage.get("reasoning_tokens", 0), "cost_usd": round(cost, 6)})

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cache_file.write_text(json.dumps(data), encoding="utf-8")
    return LLMReply(data, cached=False, cost_usd=round(cost, 6))


@dataclass(frozen=True)
class ToolReply:
    content: str
    # Each call has id, name and arguments; arguments is None for bad JSON.
    tool_calls: list[dict]
    # The assistant message kept whole so it can be sent back next turn.
    message: dict
    cost_usd: float
    tokens: int = 0


def chat_tools(
    messages: list[dict],
    tools: list[dict],
    *,
    purpose: str,
    max_tokens: int = 1500,
    temperature: float = 0.0,
    thinking: bool = False,
    user_id: str | None = None,
    settings: Settings | None = None,
) -> ToolReply:
    # 1. Check the key and enforce limits
    s = settings or get_settings()
    if not s.deepseek_api_key:
        raise LLMUnavailable("AI explanations are not configured on this server.")
    _guard(s, purpose, user_id)
    # 2. Build the tool-call payload
    payload = {"model": s.deepseek_model, "messages": messages, "tools": tools, "tool_choice": "auto",
               "max_tokens": max_tokens + (REASONING_HEADROOM if thinking else 0), "temperature": temperature}
    if not thinking:
        payload["thinking"] = {"type": "disabled"}
    # 3. Send the request and handle errors
    entry = {"timestamp": _now(), "purpose": purpose, "model": s.deepseek_model, "user": user_id}
    try:
        # Allow up to two minutes for the model to answer.
        response = httpx.post(f"{s.deepseek_base_url.rstrip('/')}/chat/completions",
                              headers={"Authorization": f"Bearer {s.deepseek_api_key}"}, json=payload, timeout=120)
        response.raise_for_status()
        body = response.json()
        record("shared", "language_model", "ok", purpose)
    except (httpx.HTTPError, ValueError) as exc:
        record("shared", "language_model", "failed", purpose)
        _log({**entry, "status": "error", "error": type(exc).__name__, "cost_usd": 0.0})
        raise LLMUnavailable("The AI service is not responding right now. Please try again later.") from exc
    # 4. Parse the tool calls
    message = body["choices"][0]["message"]
    calls = []
    for call in message.get("tool_calls") or []:
        try:
            args = json.loads(call["function"].get("arguments") or "{}")
        except json.JSONDecodeError:
            args = None
        calls.append({"id": call.get("id"), "name": call["function"]["name"], "arguments": args})
    # 5. Log usage and return reply
    usage = body.get("usage", {})
    cost, hit, out = _cost(usage, s)
    _log({**entry, "status": "ok", "prompt_tokens": usage.get("prompt_tokens", 0), "cache_hit_tokens": hit,
          "completion_tokens": out, "cost_usd": round(cost, 6)})
    clean = {k: v for k, v in message.items() if k in ("role", "content", "tool_calls")}
    return ToolReply(message.get("content") or "", calls, clean, round(cost, 6), usage.get("total_tokens", 0))
