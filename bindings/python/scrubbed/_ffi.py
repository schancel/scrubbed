"""Low-level ctypes bindings and runtime loader for ``libscrubbed``."""

from __future__ import annotations

import ctypes
import ctypes.util
import os
import sys
import threading
from pathlib import Path
from typing import Optional

# Status codes matching include/scrubbed.h verbatim.
SCRUBBED_OK: int = 0
SCRUBBED_ABSTAINED: int = 1
SCRUBBED_ERR_INVALID_ARG: int = -1
SCRUBBED_ERR_INVALID_UTF8: int = -2
SCRUBBED_ERR_LIMIT: int = -3
SCRUBBED_ERR_PARSE: int = -4
SCRUBBED_ERR_OOM: int = -5
SCRUBBED_ERR_INIT: int = -6
SCRUBBED_ERR_INTERNAL: int = -7


class ScrubbedError(Exception):
    """Base exception for errors returned by ``libscrubbed``."""

    def __init__(self, message: str, *, code: Optional[int] = None) -> None:
        super().__init__(message)
        self.code = code


class InvalidArgError(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_INVALID_ARG`` (-1)."""


class InvalidUtf8Error(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_INVALID_UTF8`` (-2)."""


class LimitError(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_LIMIT`` (-3)."""


class ParseError(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_PARSE`` (-4)."""


class OomError(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_OOM`` (-5)."""


class InitError(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_INIT`` (-6) or library load failure."""


class InternalError(ScrubbedError):
    """Raised on ``SCRUBBED_ERR_INTERNAL`` (-7)."""


_ERROR_MAP: dict[int, tuple[type[ScrubbedError], str]] = {
    SCRUBBED_ERR_INVALID_ARG: (InvalidArgError, "invalid argument"),
    SCRUBBED_ERR_INVALID_UTF8: (InvalidUtf8Error, "invalid UTF-8 input"),
    SCRUBBED_ERR_LIMIT: (LimitError, "input or output size/resource limit exceeded"),
    SCRUBBED_ERR_PARSE: (ParseError, "HTML parse failure"),
    SCRUBBED_ERR_OOM: (OomError, "out of memory"),
    SCRUBBED_ERR_INIT: (InitError, "libscrubbed runtime initialization failed"),
    SCRUBBED_ERR_INTERNAL: (InternalError, "internal libscrubbed error"),
}


def raise_for_status(code: int, context: str = "") -> None:
    """Raise a typed ``ScrubbedError`` if *code* is a negative error status."""
    if code >= 0:
        return
    exc_cls, default_msg = _ERROR_MAP.get(
        code, (ScrubbedError, f"unknown libscrubbed error ({code})")
    )
    msg = f"{context}: {default_msg}" if context else default_msg
    raise exc_cls(msg, code=code)


def _candidate_library_names() -> list[str]:
    if sys.platform == "darwin":
        return ["libscrubbed.dylib", "scrubbed.dylib"]
    if sys.platform == "win32":
        return ["scrubbed.dll", "libscrubbed.dll"]
    return ["libscrubbed.so", "scrubbed.so"]


def _discover_library_paths() -> list[str]:
    candidates: list[str] = []

    env_path = os.environ.get("SCRUBBED_LIB_PATH")
    if env_path:
        candidates.append(env_path)

    env_dir = os.environ.get("SCRUBBED_LIB_DIR")
    if env_dir:
        base = Path(env_dir)
        for name in _candidate_library_names():
            candidates.append(str(base / name))

    pkg_dir = Path(__file__).resolve().parent
    for name in _candidate_library_names():
        candidate = pkg_dir / name
        if candidate.is_file():
            candidates.append(str(candidate))

    found = ctypes.util.find_library("scrubbed")
    if found:
        candidates.append(found)

    candidates.extend(_candidate_library_names())
    return candidates


def _configure_signatures(lib: ctypes.CDLL) -> None:
    c_void_p_ptr = ctypes.POINTER(ctypes.c_void_p)
    c_size_t_ptr = ctypes.POINTER(ctypes.c_size_t)
    c_int_ptr = ctypes.POINTER(ctypes.c_int)

    lib.scrubbed_version.argtypes = []
    lib.scrubbed_version.restype = ctypes.c_char_p

    lib.scrubbed_get_max_html_bytes.argtypes = []
    lib.scrubbed_get_max_html_bytes.restype = ctypes.c_size_t

    lib.scrubbed_set_max_html_bytes.argtypes = [ctypes.c_size_t]
    lib.scrubbed_set_max_html_bytes.restype = ctypes.c_int

    lib.scrubbed_init.argtypes = []
    lib.scrubbed_init.restype = ctypes.c_int

    lib.scrubbed_free.argtypes = [ctypes.c_void_p]
    lib.scrubbed_free.restype = None

    lib.scrubbed_fix_mojibake.argtypes = [
        ctypes.c_char_p,
        ctypes.c_size_t,
        c_void_p_ptr,
        c_size_t_ptr,
    ]
    lib.scrubbed_fix_mojibake.restype = ctypes.c_int

    lib.scrubbed_extract_main_content.argtypes = [
        ctypes.c_char_p,
        ctypes.c_size_t,
        ctypes.c_int,
        c_void_p_ptr,
        c_size_t_ptr,
    ]
    lib.scrubbed_extract_main_content.restype = ctypes.c_int

    lib.scrubbed_structured_extract.argtypes = [
        ctypes.c_char_p,
        ctypes.c_size_t,
        ctypes.c_char_p,
        ctypes.c_size_t,
        c_void_p_ptr,
        c_size_t_ptr,
    ]
    lib.scrubbed_structured_extract.restype = ctypes.c_int

    lib.scrubbed_scan_pii.argtypes = [
        ctypes.c_char_p,
        ctypes.c_size_t,
        ctypes.c_int,
        c_void_p_ptr,
        c_size_t_ptr,
        c_int_ptr,
    ]
    lib.scrubbed_scan_pii.restype = ctypes.c_int

    lib.scrubbed_detect_language.argtypes = [
        ctypes.c_char_p,
        ctypes.c_size_t,
        c_void_p_ptr,
        c_size_t_ptr,
    ]
    lib.scrubbed_detect_language.restype = ctypes.c_int


_load_lock = threading.Lock()
_lib: Optional[ctypes.CDLL] = None


def get_lib() -> ctypes.CDLL:
    """Return the loaded and initialized ``libscrubbed`` shared library."""
    global _lib
    if _lib is not None:
        return _lib

    with _load_lock:
        if _lib is not None:
            return _lib

        errors: list[str] = []
        loaded: Optional[ctypes.CDLL] = None
        for path in _discover_library_paths():
            try:
                loaded = ctypes.CDLL(path)
                break
            except OSError as exc:
                errors.append(f"{path}: {exc}")

        if loaded is None:
            tried = "; ".join(errors) if errors else "no candidates"
            raise InitError(
                "Could not load libscrubbed shared library. Set SCRUBBED_LIB_PATH "
                "or SCRUBBED_LIB_DIR to the directory containing libscrubbed.dylib / "
                f"libscrubbed.so. Tried: {tried}",
                code=SCRUBBED_ERR_INIT,
            )

        _configure_signatures(loaded)
        rc = loaded.scrubbed_init()
        raise_for_status(rc, "scrubbed_init")
        _lib = loaded
        return _lib
