"""Finite benchmark mode aliases for explicit ownership-stage option ablations."""
import re

GENERALIZED_FLAGS = (
    "recover-fragmented-editorial",
    "repair-source-table-headers",
    "generalize-alternates",
    "generalize-discussion",
    "reconcile-source-evidence",
    "recover-unclassified-editorial",
    "include-document-support",
    "include-primary-column-support",
    "generalize-structured-alternates",
)

GENERALIZATION_ALIASES = frozenset((
    "ownership-owned-region", "ownership-generalized-editorial",
    "ownership-generalized-tables", "ownership-generalized-alternates",
    "ownership-generalized-discussion", "ownership-generalized-metadata",
    "ownership-generalized-metadata-source", "ownership-generalized-unclassified",
    "ownership-generalized-document-support", "ownership-generalized-primary-column-support",
    "ownership-generalized-structured-alternates",
))


def flags_for_mask(mask):
    if not isinstance(mask, int) or isinstance(mask, bool) or not 0 <= mask < (1 << len(GENERALIZED_FLAGS)):
        raise ValueError("generalization mask out of range")
    if mask & 128 and not mask & 64:
        raise ValueError("primary-column support requires document-support option")
    return tuple(flag for i, flag in enumerate(GENERALIZED_FLAGS) if mask & (1 << i))


def generalized_stage_allowed(stage):
    if stage in GENERALIZATION_ALIASES:
        return True
    if match := re.fullmatch(r"ownership-gen-(?:all|source)-(0|[1-9][0-9]{0,2})", stage):
        try:
            flags_for_mask(int(match[1]))
            return True
        except ValueError:
            return False
    if match := re.fullmatch(r"ownership-post-(?:all|source)-(0|[1-9][0-9]{0,5})", stage):
        try:
            post_flags_for_mask(int(match[1]))
            return True
        except ValueError:
            return False
    return False

# Distinct post-release alias namespace keeps the historical 9-bit contract.
POST_FLAGS = GENERALIZED_FLAGS + (
    "corroborate-alternate-markup", "generalize-ui-controls",
    "generalize-conventional-discussion", "reconcile-owned-metadata",
    "include-scoped-header-row-support", "recover-equivalent-editorial-ties",
    "recover-complete-native-list", "recover-source-lazy-images",
)


def post_flags_for_mask(mask):
    if not isinstance(mask, int) or isinstance(mask, bool) or not 0 <= mask < (1 << len(POST_FLAGS)):
        raise ValueError("post-release mask out of range")
    flags_for_mask(mask & 511)
    if (mask & 2048 and not mask & 8) or (mask & 4096 and not mask & 16) or (mask & 8192 and not mask & 64):
        raise ValueError("post-release prerequisite flag missing")
    return tuple(flag for i, flag in enumerate(POST_FLAGS) if mask & (1 << i))
