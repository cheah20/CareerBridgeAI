"""Response shape for the role home endpoints."""

from datetime import datetime

from pydantic import BaseModel

from app.schemas.user import UserRole


class HomeResponse(BaseModel):
    role: UserRole
    # For example "Job Seeker"
    area: str
    email: str | None
    server_time: datetime
