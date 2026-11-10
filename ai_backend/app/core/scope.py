"""Who a request acts for. Set for signed-in users; empty in local testing mode."""

from contextlib import contextmanager
from contextvars import ContextVar
from dataclasses import dataclass


@dataclass(frozen=True)
class Scope:
    user_id: str
    role: str


_scope: ContextVar[Scope | None] = ContextVar("scope", default=None)
# the one local person in testing mode
LOCAL_TESTER = "local-tester"


def current() -> Scope | None:
    return _scope.get()


def enter(scope: Scope) -> None:
    _scope.set(scope)


def owner() -> str:
    scope = _scope.get()
    return scope.user_id if scope else LOCAL_TESTER


@contextmanager
def use(scope: Scope):
    # for background work that acts for one person
    token = _scope.set(scope)
    try:
        yield
    finally:
        _scope.reset(token)
