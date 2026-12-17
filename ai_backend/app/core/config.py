"""Application settings loaded from environment variables / ai_backend/.env."""

from functools import lru_cache
import os
from pathlib import Path
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

# ai_backend/, so .env is found no matter which folder the server starts from.
BACKEND_DIR = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=BACKEND_DIR / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "CareerBridge AI API"
    app_version: str = "0.1.0"

    supabase_url: str
    supabase_publishable_key: str
    # Backend-only key that bypasses RLS.
    supabase_secret_key: str = ""

    tick_oidc_audience: str = ""
    tick_oidc_repository: str = ""
    tick_oidc_workflow_ref: str = ""
    tick_oidc_ref: str = ""

    # public web address, used in emails
    app_url: str = ""
    # empty sends nothing, console only logs that an email went out, smtp uses the settings below
    mail_provider: Literal["", "console", "smtp"] = ""
    mail_from: str = ""
    mail_smtp_host: str = ""
    mail_smtp_port: int = 587
    mail_smtp_user: str = ""
    mail_smtp_password: str = ""

    # Testing mode: analysis without login, saved locally. Keep off in production.
    testing_mode: bool = False
    # seconds between brain heartbeats in testing mode; 0 turns it off
    agent_heartbeat_seconds: int = 0

    # outside job listings from Jooble, fetched once a day; empty turns it off
    jooble_api_key: str = ""

    # close skill matches from a small sentence model in models/skill_encoder; shown only, off by default
    skill_close_match: bool = False
    # share of a skill's points a close match earns; 0 keeps every score as it is
    skill_close_match_credit: float = Field(default=0.0, ge=0.0, le=0.5)

    # Browser origins allowed to call the API (Flutter web dev server by default).
    cors_origins: list[str] = ["http://localhost:8080"]

    # LLM (DeepSeek, OpenAI-compatible).
    deepseek_api_key: str = ""
    deepseek_base_url: str = "https://api.deepseek.com"
    deepseek_model: str = "deepseek-flash"
    llm_monthly_budget_usd: float = 0.0  # set in .env; 0 pauses non-essential AI
    # AI requests one user can make per day, 0 means no limit (answers from the cache do not count).
    llm_daily_requests_per_user: int = 0
    # Token rates for estimating AI usage (set on the high side).
    llm_price_input_hit: float = 0.006
    llm_price_input_miss: float = 0.30
    llm_price_output: float = 1.20

    @property
    def supabase_issuer(self) -> str:
        return f"{self.supabase_url.rstrip('/')}/auth/v1"

    @property
    def supabase_jwks_url(self) -> str:
        return f"{self.supabase_issuer}/.well-known/jwks.json"


@lru_cache
def get_settings() -> Settings:
    if os.environ.get("DEMO_MODE"):
        from app.demo.runtime import settings
        return settings()
    return Settings()
