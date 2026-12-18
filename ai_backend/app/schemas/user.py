"""Response/data shapes related to the signed-in user."""

from enum import StrEnum
from uuid import UUID

from pydantic import BaseModel


class UserRole(StrEnum):
    JOB_SEEKER = "job_seeker"
    RECRUITER = "recruiter"
    ADMIN = "admin"


class CurrentUser(BaseModel):
    """The verified caller: identity from the JWT, role from public.profiles."""

    id: UUID
    email: str | None
    role: UserRole
    account_status: str
    # Sent on to Supabase so row security applies to backend reads.
    access_token: str
    is_super_admin: bool = False
    admin_state: str = "active"
    full_name: str | None = None
    notification_email: str | None = None

    model_config = {"frozen": True}


class MeResponse(BaseModel):
    id: UUID
    email: str | None
    role: UserRole
    is_super_admin: bool = False
    admin_state: str = "active"
    full_name: str | None = None
    notification_email: str | None = None
