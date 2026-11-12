import os
import stat
from pathlib import Path
from urllib.parse import urlsplit


SHIM_URL = "http://127.0.0.1:54321"
API_URL = "http://127.0.0.1:8000"
APP_URL = "http://127.0.0.1:8080"


def local_url(value, expected):
    if not isinstance(value, str):
        raise ValueError("Demo addresses must be strings.")
    parsed = urlsplit(value)
    if (value != expected or parsed.hostname != "127.0.0.1"
            or parsed.username or parsed.password or parsed.query or parsed.fragment):
        raise ValueError("Demo addresses must use the expected numeric loopback URL.")
    return value


def private_directory(path, create=False):
    path = Path(path).absolute()
    for part in (path, *path.parents):
        if part.is_symlink():
            raise ValueError("Demo state cannot use symbolic links.")
    if create:
        path.mkdir(parents=True, exist_ok=True, mode=0o700)
    info = path.stat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        raise ValueError("Demo state must be a private directory owned by this user.")
    return path


def child_environment(state):
    state = private_directory(state)
    # do not inherit application, postgres, proxy, model or mail credentials
    allowed = ("PATH", "LANG", "LC_ALL", "SYSTEMROOT")
    result = {name: os.environ[name] for name in allowed if name in os.environ}
    result.update(DEMO_MODE="1", DEMO_STATE=str(state), PYTHONNOUSERSITE="1")
    return result
