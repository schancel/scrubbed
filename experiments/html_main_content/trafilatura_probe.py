"""Offline trafilatura adapter; stdout consists of one JSON result per file."""
import json
from pathlib import Path
import sys
import trafilatura
for path in sys.argv[1:]:
    try:
        text = trafilatura.extract(Path(path).read_text(), include_comments=False) or ""
        print(json.dumps({"status":"selected" if text else "abstained","text":text}))
    except (ValueError, TypeError, UnicodeError):
        print(json.dumps({"status":"failed","text":""}))
