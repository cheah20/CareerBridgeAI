from contextlib import contextmanager
from contextvars import ContextVar
from dataclasses import dataclass


@dataclass(frozen=True)
class Scope:
    user_id: str
    role: str


_scope: ContextVar[Scope | None] = ContextVar("scope", default=None)
# The one local person in testing mode.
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
    # Background work uses this to act for one person.
    token = _scope.set(scope)
    try:
        yield
    finally:
        _scope.reset(token)
