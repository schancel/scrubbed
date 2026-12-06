"""Python bindings for ``libscrubbed``.

Provides zero-dependency ``ctypes`` wrappers around the five stateless engines
exposed by ``libscrubbed``:

- :func:`fix_mojibake`
- :func:`extract_main_content`
- :func:`structured_extract`
- :func:`scan_pii`
- :func:`detect_language`
"""

from __future__ import annotations

import ctypes
import json
from typing import Any, NamedTuple, Optional, Sequence, Union

from ._ffi import (
    SCRUBBED_ABSTAINED,
    SCRUBBED_ERR_INIT,
    SCRUBBED_ERR_INTERNAL,
    SCRUBBED_ERR_INVALID_ARG,
    SCRUBBED_ERR_INVALID_UTF8,
    SCRUBBED_ERR_LIMIT,
    SCRUBBED_ERR_OOM,
    SCRUBBED_ERR_PARSE,
    SCRUBBED_OK,
    InitError,
    InternalError,
    InvalidArgError,
    InvalidUtf8Error,
    LimitError,
    OomError,
    ParseError,
    ScrubbedError,
    get_lib,
    raise_for_status,
)

__all__ = [
    "PiiResult",
    "ScrubbedError",
    "InvalidArgError",
    "InvalidUtf8Error",
    "LimitError",
    "ParseError",
    "OomError",
    "InitError",
    "InternalError",
    "SCRUBBED_OK",
    "SCRUBBED_ABSTAINED",
    "SCRUBBED_ERR_INVALID_ARG",
    "SCRUBBED_ERR_INVALID_UTF8",
    "SCRUBBED_ERR_LIMIT",
    "SCRUBBED_ERR_PARSE",
    "SCRUBBED_ERR_OOM",
    "SCRUBBED_ERR_INIT",
    "SCRUBBED_ERR_INTERNAL",
    "version",
    "get_max_html_bytes",
    "set_max_html_bytes",
    "fix_mojibake",
    "extract_main_content",
    "structured_extract",
    "scan_pii",
    "detect_language",
]


class PiiResult(NamedTuple):
    """Result of :func:`scan_pii`, unpackable as ``(text, flagged)``."""

    text: str
    flagged: bool


def _as_bytes(value: Union[str, bytes], param_name: str) -> bytes:
    if isinstance(value, str):
        return value.encode("utf-8")
    if isinstance(value, bytes):
        return value
    raise TypeError(f"{param_name} must be str or bytes, got {type(value).__name__}")


def version() -> str:
    """Return the version string compiled into ``libscrubbed``."""
    lib = get_lib()
    raw = lib.scrubbed_version()
    return raw.decode("ascii") if raw else ""


def get_max_html_bytes() -> int:
    """Return the current maximum HTML input size (bytes) accepted by HTML extractors."""
    lib = get_lib()
    return int(lib.scrubbed_get_max_html_bytes())


def set_max_html_bytes(max_bytes: int) -> None:
    """Set the maximum HTML input size (bytes) for HTML extractors (1 KiB..16 MiB, or 0 for default 1 MiB)."""
    if max_bytes < 0:
        raise InvalidArgError("max_bytes must be non-negative", code=SCRUBBED_ERR_INVALID_ARG)
    lib = get_lib()
    rc = lib.scrubbed_set_max_html_bytes(max_bytes)
    raise_for_status(rc, "scrubbed_set_max_html_bytes")


def fix_mojibake(text: Union[str, bytes]) -> str:
    """Repair UTF-8 mojibake (Latin-1/CP1252 or Windows-1251 mis-decodings)."""
    raw = _as_bytes(text, "text")
    lib = get_lib()
    out_ptr = ctypes.c_void_p()
    out_len = ctypes.c_size_t()
    try:
        rc = lib.scrubbed_fix_mojibake(
            raw, len(raw), ctypes.byref(out_ptr), ctypes.byref(out_len)
        )
        raise_for_status(rc, "scrubbed_fix_mojibake")
        return ctypes.string_at(out_ptr.value, out_len.value).decode("utf-8")
    finally:
        if out_ptr.value:
            lib.scrubbed_free(out_ptr)


def extract_main_content(
    html: Union[bytes, str], *, markdown: bool = False
) -> Optional[str]:
    """Extract main content from an HTML document, discarding boilerplate.

    Returns ``None`` when ``libscrubbed`` abstains (``SCRUBBED_ABSTAINED``).
    """
    raw = _as_bytes(html, "html")
    lib = get_lib()
    out_ptr = ctypes.c_void_p()
    out_len = ctypes.c_size_t()
    try:
        rc = lib.scrubbed_extract_main_content(
            raw,
            len(raw),
            1 if markdown else 0,
            ctypes.byref(out_ptr),
            ctypes.byref(out_len),
        )
        if rc == SCRUBBED_ABSTAINED:
            return None
        raise_for_status(rc, "scrubbed_extract_main_content")
        return ctypes.string_at(out_ptr.value, out_len.value).decode("utf-8")
    finally:
        if out_ptr.value:
            lib.scrubbed_free(out_ptr)


def structured_extract(
    html: Union[bytes, str],
    *,
    field_specs: Optional[Union[Sequence[dict[str, Any]], str, bytes]] = None,
) -> dict[str, Any]:
    """Extract structured fields from an HTML document as a parsed Python ``dict``."""
    raw = _as_bytes(html, "html")
    specs_buf: Optional[bytes]
    specs_len: int
    if field_specs is None:
        specs_buf = None
        specs_len = 0
    elif isinstance(field_specs, str):
        specs_buf = field_specs.encode("utf-8")
        specs_len = len(specs_buf)
    elif isinstance(field_specs, bytes):
        specs_buf = field_specs
        specs_len = len(specs_buf)
    elif isinstance(field_specs, Sequence):
        specs_buf = json.dumps(list(field_specs)).encode("utf-8")
        specs_len = len(specs_buf)
    else:
        raise TypeError(
            f"field_specs must be list[dict], str, bytes, or None, got {type(field_specs).__name__}"
        )

    lib = get_lib()
    out_ptr = ctypes.c_void_p()
    out_len = ctypes.c_size_t()
    try:
        rc = lib.scrubbed_structured_extract(
            raw,
            len(raw),
            specs_buf,
            specs_len,
            ctypes.byref(out_ptr),
            ctypes.byref(out_len),
        )
        raise_for_status(rc, "scrubbed_structured_extract")
        payload = ctypes.string_at(out_ptr.value, out_len.value).decode("utf-8")
    finally:
        if out_ptr.value:
            lib.scrubbed_free(out_ptr)
    return json.loads(payload)


def scan_pii(text: Union[str, bytes], *, redact: bool = False) -> PiiResult:
    """Scan UTF-8 text for four-class PII (email, phone, card, IPv4).

    Returns a :class:`PiiResult` named tuple ``(text, flagged)``.
    """
    raw = _as_bytes(text, "text")
    lib = get_lib()
    out_ptr = ctypes.c_void_p()
    out_len = ctypes.c_size_t()
    out_flagged = ctypes.c_int(0)
    try:
        rc = lib.scrubbed_scan_pii(
            raw,
            len(raw),
            1 if redact else 0,
            ctypes.byref(out_ptr),
            ctypes.byref(out_len),
            ctypes.byref(out_flagged),
        )
        raise_for_status(rc, "scrubbed_scan_pii")
        result_text = ctypes.string_at(out_ptr.value, out_len.value).decode("utf-8")
    finally:
        if out_ptr.value:
            lib.scrubbed_free(out_ptr)
    return PiiResult(text=result_text, flagged=bool(out_flagged.value))


def detect_language(text: Union[str, bytes]) -> str:
    """Detect the language of UTF-8 text.

    Returns an ISO 639-1 language code (e.g. ``"en"``, ``"es"``, ``"fr"``, ``"de"``),
    ``"unsupported_script"``, or ``"abstained"``.
    """
    raw = _as_bytes(text, "text")
    lib = get_lib()
    out_ptr = ctypes.c_void_p()
    out_len = ctypes.c_size_t()
    try:
        rc = lib.scrubbed_detect_language(
            raw, len(raw), ctypes.byref(out_ptr), ctypes.byref(out_len)
        )
        raise_for_status(rc, "scrubbed_detect_language")
        return ctypes.string_at(out_ptr.value, out_len.value).decode("ascii")
    finally:
        if out_ptr.value:
            lib.scrubbed_free(out_ptr)
