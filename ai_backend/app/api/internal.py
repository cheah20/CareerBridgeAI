from fastapi import APIRouter, Depends

from app.agents import worker
from app.core.tick_auth import require_tick

router = APIRouter(prefix="/internal", tags=["internal"], dependencies=[Depends(require_tick)])


@router.post("/tick")
def tick() -> dict:
    return worker.run_tick()
