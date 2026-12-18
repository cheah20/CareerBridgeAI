"""Application settings loaded from environment variables / ai_backend/.env."""

from functools import lru_cache
import os
from pathlib import Path
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

# Point at the ai_backend folder, so .env is found from any start folder.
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

    # Public web address, used in emails.
    app_url: str = ""
    # Empty sends no email. Console only logs it, and smtp uses the settings below.
    mail_provider: Literal["", "console", "smtp"] = ""
    mail_from: str = ""
    mail_smtp_host: str = ""
    mail_smtp_port: int = 587
    mail_smtp_user: str = ""
    mail_smtp_password: str = ""

    # Testing mode: analysis without login, saved locally. Keep off in production.
    testing_mode: bool = False
    # Seconds between brain heartbeats in testing mode. Zero turns it off.
    agent_heartbeat_seconds: int = 0

    # Outside job listings from Jooble, fetched once a day. Empty turns it off.
    jooble_api_key: str = ""

    # Close skill matches from a small sentence model. Shown only, and off by default.
    skill_close_match: bool = False
    # Share of a skill's points that a close match earns. Zero keeps every score.
    skill_close_match_credit: float = Field(default=0.0, ge=0.0, le=0.5)

    # Browser origins allowed to call the API (Flutter web dev server by default).
    cors_origins: list[str] = ["http://localhost:8080"]

    # LLM (DeepSeek, OpenAI-compatible).
    deepseek_api_key: str = ""
    deepseek_base_url: str = "https://api.deepseek.com"
    deepseek_model: str = "deepseek-flash"
    # Set in .env. Zero pauses non-essential AI.
    llm_monthly_budget_usd: float = 0.0
    # AI requests one user can make per day. Zero means no limit, and cached answers do not count.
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
