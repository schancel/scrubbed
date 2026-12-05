#!/usr/bin/env python3
"""Evaluation-only normalized date-label accuracy; never rewrites extractor output.

The manifest's explicit, locale-labelled reference date is canonicalized only
for a documented Gregorian shape. Unknown calendars, incomplete years and
ambiguous slash dates are excluded and counted; no date is inferred.
"""
import argparse
from collections import Counter
from datetime import date
import json
from pathlib import Path
import re
import unicodedata

from compare_corpus import probe

EN = {word: i for i, pair in enumerate((
    ("january", "jan"), ("february", "feb"), ("march", "mar"),
    ("april", "apr"), ("may", "may"), ("june", "jun"), ("july", "jul"),
    ("august", "aug"), ("september", "sep"), ("october", "oct"),
    ("november", "nov"), ("december", "dec")), 1) for word in pair}
RU = {word: i for i, words in enumerate((
    ("января", "янв"), ("февраля", "фев"), ("марта", "мар"),
    ("апреля", "апр"), ("мая", "май"), ("июня", "июн"),
    ("июля", "июл"), ("августа", "авг"), ("сентября", "сен", "сент"),
    ("октября", "окт"), ("ноября", "ноя"), ("декабря", "дек")), 1)
      for word in words}
# Explicit Gregorian month loanwords, not Solar Hijri month names.
FA_GREGORIAN = {word: i for i, words in enumerate((
    ("ژانویه",), ("فوریه",), ("مارس",), ("آوریل", "اپریل"), ("مه", "می"),
    ("ژوئن", "جون"), ("جولای", "ژوئیه"), ("اوت", "اگست"), ("سپتامبر",),
    ("اکتبر",), ("نوامبر",), ("دسامبر",)), 1) for word in words}
AR_GREGORIAN = {word: i for i, words in enumerate((
    ("يناير", "كانون الثاني", "جانفي"),
    ("فبراير", "شباط", "فيفري"),
    ("مارس", "آذار", "اذار"),
    ("أبريل", "ابريل", "نيسان", "أفريل", "افريل"),
    ("مايو", "أيار", "ايار", "ماي"),
    ("يونيو", "حزيران", "جوان"),
    ("يوليو", "تموز", "جويلية"),
    ("أغسطس", "اغسطس", "آب", "اب", "أوت", "اوت"),
    ("سبتمبر", "أيلول", "ايلول"),
    ("أكتوبر", "اكتوبر", "تشرين الأول", "تشرين الاول"),
    ("نوفمبر", "تشرين الثاني"),
    ("ديسمبر", "كانون الأول", "كانون الاول")), 1) for word in words}
AR_WEEKDAY = r"(?:الأحد|الاحد|الاثنين|الإثنين|الأثنين|الثلاثاء|الأربعاء|الاربعاء|الخميس|الجمعة|السبت|monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
AR_CLOCK = r"(?:[01]?[0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9])?(?: ?[صم])?"
AR_SUFFIX = rf"(?:(?:,? | , | - | \| ){AR_CLOCK})?"
CLOCK = r"(?:[01]?[0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9])?(?: [ap]m)?"
SUFFIX = rf"(?:(?:,? | в | \| | - ){CLOCK})?"
D = r"([0-9]{1,2})"
Y = r"([0-9]{4})"


def normalized_label(value):
    digits = "".join(str(unicodedata.decimal(c)) if c.isdecimal() else c for c in value)
    return " ".join(digits.casefold().split())


def gregorian(y, m, d):
    """A four-digit modern Gregorian year; do not mistake Solar Hijri for ISO."""
    try:
        y, m, d = int(y), int(m), int(d)
        if not 1900 <= y <= 2100:
            return None
        return date(y, m, d).isoformat()
    except (ValueError, TypeError):
        return None


def gold_date(raw, lang):
    if not isinstance(raw, str) or not raw.strip():
        return None, "missing"
    label = normalized_label(raw)
    # Explicit Japanese Gregorian numeric notation, optionally with a clock.
    if lang == "ja":
        match = re.fullmatch(rf"{Y}年{D}月{D}日(?: {D}時{D}分)?", label)
        if match:
            if match[4] and (int(match[4]) > 23 or int(match[5]) > 59):
                return None, "invalid-clock"
            return finish(gregorian(*match.groups()[:3]))
    # Calendar-shaped ISO labels with explicit modern Gregorian year.
    match = re.fullmatch(rf"{Y}-{D}-{D}{SUFFIX}", label)
    if match:
        return finish(gregorian(*match.groups()))
    if lang == "ar":
        # Explicit publication prefix; do not consume an unrelated date or
        # infer a missing year. A dual publication/update label identifies
        # the publication segment itself by its own name.
        dual = re.fullmatch(r"نشر بتاريخ: ([0-9/]+) \( آخر تحديث: [0-9/]+ الساعة: [0-9:]+ \)", label)
        if dual:
            label = dual[1]
        label = re.sub(r"^(?:تاريخ النشر:|نشر بتاريخ:|نشر) ", "", label)
        label = re.sub(rf"^{AR_WEEKDAY}[،,]? ", "", label)
        match = re.fullmatch(rf"{Y}/{D}/{D}{AR_SUFFIX}", label)
        if match:
            return finish(gregorian(*match.groups()))
        match = re.fullmatch(rf"{D} ?([^\W\d_]+(?: [^\W\d_]+)?) {Y}{AR_SUFFIX}", label)
        if match:
            d, month, y = match.groups()
            if month in AR_GREGORIAN:
                return finish(gregorian(y, AR_GREGORIAN[month], d))
        # Mixed clock suffixes occur in Arabic labels. Remove only a
        # validated terminal clock; the remaining date must match exactly.
        label = re.sub(rf"(?:,? | - | \| ){AR_CLOCK}$", "", label)
        match = re.fullmatch(rf"{Y}-{D}-{D}", label)
        if match:
            return finish(gregorian(*match.groups()))
        match = re.fullmatch(rf"{D}-{D}-{Y}", label)
        if match:
            a, b, y = map(int, match.groups())
            if a > 12 >= b or a == b:
                return finish(gregorian(y, b, a))
            if b > 12 >= a:
                return finish(gregorian(y, a, b))
            return None, "ambiguous-numeric"
    # A dual-calendar label contains an independently explicit Gregorian
    # English date after a delimiter. Never convert the other calendar.
    if lang == "fa" and " - " in label:
        label = label.rsplit(" - ", 1)[-1]
    if lang == "ru":
        label = re.sub(rf"^{CLOCK} — ", "", label)
        match = re.fullmatch(rf"{D}\.{D}\.{Y}(?: г\.?)?{SUFFIX}", label)
        if match:
            d, m, y = match.groups()
            return finish(gregorian(y, m, d))
        match = re.fullmatch(rf"{D} ([а-яё]+)\.? {Y}(?: г\.?)?{SUFFIX}", label)
        if match:
            d, month, y = match.groups()
            if month in RU:
                return finish(gregorian(y, RU[month], d))
    if lang in ("fa", "so", "sw", "ur", "en"):
        months = EN | (FA_GREGORIAN if lang == "fa" else {})
        match = re.fullmatch(rf"([^\W\d_]+),? {D},? {Y}{SUFFIX}", label)
        if match:
            month, d, y = match.groups()
            if month in months:
                return finish(gregorian(y, months[month], d))
        match = re.fullmatch(rf"{D}(?:st|nd|rd|th)? ([^\W\d_]+),? {Y}{SUFFIX}", label)
        if match:
            d, month, y = match.groups()
            if month in months:
                return finish(gregorian(y, months[month], d))
    # Slash notation is ambiguous when both leading components are <=12.
    match = re.fullmatch(rf"{D}/{D}/{Y}{SUFFIX}", label)
    if match:
        a, b, y = map(int, match.groups())
        if a > 12 >= b:
            return finish(gregorian(y, b, a))
        if b > 12 >= a:
            return finish(gregorian(y, a, b))
        if a == b:
            return finish(gregorian(y, a, b))
        return None, "ambiguous-slash"
    return None, "unsupported"


def finish(value):
    return (value, "comparable") if value else (None, "invalid-or-calendar")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--split", choices=("dev", "heldout"), required=True)
    args = parser.parse_args()
    cases = [c for c in json.loads(args.manifest.read_text()) if c["split"] == args.split]
    root = args.manifest.resolve().parent
    by_language = {}
    for start in range(0, len(cases), 32):
        batch = cases[start:start + 32]
        rows, _ = probe([str(args.binary.resolve())], [root/c["path"] for c in batch])
        for c, row in zip(batch, rows):
            lang = c.get("language") or "unknown"
            counts = by_language.setdefault(lang, Counter())
            gold, reason = gold_date(c.get("metadata", {}).get("publish_date"), lang)
            counts["total"] += 1
            counts[reason] += 1
            if gold:
                actual = row.get("publish_date") or ""
                counts["present"] += bool(actual)
                counts["exact"] += actual == gold
    print(json.dumps({lang: dict(counts) for lang, counts in sorted(by_language.items())}))


if __name__ == "__main__":
    main()
