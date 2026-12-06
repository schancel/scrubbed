"""Synthetic coverage of aggregate-only, exact compiler profile attribution."""
import unittest

from generalization_selector_profile import TRACKED, EVENT_DIGESTS, summarize_entries, verify_ordinary


def profile(symbols):
    return "Counters:\n" + "".join(
        f"  {name}:\n    Hash: 0x123\n    Counters: 2\n    Function count: {count}\n    Block counts: [0]\n"
        for name, count in symbols
    ) + "Instrumentation level: Front-end\n"


class SelectorProfileTests(unittest.TestCase):
    def symbols(self):
        return [(f"ignored-file:_D7effects{len(module)}{module}{len(function)}{function}FZ",
                 i) for i, (module, function) in enumerate(TRACKED)]

    def test_exact_owner_and_nonzero_or_zero_counts(self):
        symbols = self.symbols()
        result = summarize_entries(profile([*symbols,
            ("_D7effects5otherFZ" + symbols[0][0].split(":", 1)[1], 999),
            ("_D7effects17html_main_content99selectedContentTreeFZ", 999)]))
        self.assertEqual(result, {function: i for i, (_, function) in enumerate(TRACKED)})

    def test_reject_missing_duplicate_or_nonfrontend_profile(self):
        symbols = self.symbols()
        for report in [profile(symbols[:-1]), profile([*symbols, symbols[0]]),
                       profile(symbols).replace("Front-end", "IR")]:
            with self.assertRaises(ValueError):
                summarize_entries(report)

    def test_ordinary_event_parity_required(self):
        identity = {"cohort": 1}
        revisions = {"label": "sha"}
        implementations = {"label": "stage"}
        row = dict.fromkeys(EVENT_DIGESTS, "digest")
        report = [{**identity, "revisions": revisions, "implementations": implementations},
                  {"summary": True, "mode": "label", "workers": 1, **row}]
        verify_ordinary(report, {"label": row}, identity, revisions, implementations)
        report[0]["compiler"] = "pinned"
        verify_ordinary(report, {"label": row}, identity, revisions, implementations,
                        {"compiler": "pinned"})
        with self.assertRaisesRegex(ValueError, "toolchain/probe differs"):
            verify_ordinary(report, {"label": row}, identity, revisions, implementations,
                            {"compiler": "different"})
        for key in EVENT_DIGESTS:
            with self.assertRaises(ValueError):
                verify_ordinary(report, {"label": {**row, key: "changed"}}, identity, revisions, implementations)


if __name__ == "__main__":
    unittest.main()
