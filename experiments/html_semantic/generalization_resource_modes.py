"""Finite benchmark mode aliases for explicit ownership-stage option ablations."""
import re

GENERALIZED_FLAGS = (
    "recover-fragmented-editorial",
    "repair-source-table-headers",
    "generalize-alternates",
    "generalize-discussion",
    "reconcile-source-evidence",
)

GENERALIZATION_ALIASES = frozenset((
    "ownership-owned-region", "ownership-generalized-editorial",
    "ownership-generalized-tables", "ownership-generalized-alternates",
    "ownership-generalized-discussion", "ownership-generalized-metadata",
    "ownership-generalized-metadata-source",
))


def flags_for_mask(mask):
    if not isinstance(mask, int) or isinstance(mask, bool) or not 0 <= mask < (1 << len(GENERALIZED_FLAGS)):
        raise ValueError("generalization mask out of range")
    return tuple(flag for i, flag in enumerate(GENERALIZED_FLAGS) if mask & (1 << i))


def generalized_stage_allowed(stage):
    if stage in GENERALIZATION_ALIASES:
        return True
    if match := re.fullmatch(r"ownership-gen-(?:all|source)-(0|[1-9][0-9]?)", stage):
        try:
            flags_for_mask(int(match[1]))
            return True
        except ValueError:
            return False
    return False
