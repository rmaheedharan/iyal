# covers: AC-UX-001
"""MENU-AUDIT-1: the shortcut audit refuses clashes and system keys, and the real menus are clean."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import shortcut_audit as audit  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
APP = REPO / "Apps" / "macOS" / "IYAL"


def found(source):
    return audit.problems(audit.shortcuts_in(source, "Fixture.swift"))


class TestParsing(unittest.TestCase):
    def test_default_modifier_is_command(self):
        (s,) = audit.shortcuts_in('Button("A") {}.keyboardShortcut("k")')
        self.assertEqual(s.combo, ("k", frozenset({"command"})))

    def test_modifier_lists_and_single_modifiers(self):
        a, b = audit.shortcuts_in('.keyboardShortcut("g", modifiers: [.command, .shift, .option])\n.keyboardShortcut("`", modifiers: .control)')
        self.assertEqual(a.modifiers, frozenset({"command", "shift", "option"}))
        self.assertEqual(b.modifiers, frozenset({"control"}))
        self.assertEqual(b.line, 2)

    def test_sheet_buttons_are_not_menu_shortcuts(self):
        self.assertEqual(audit.shortcuts_in('.keyboardShortcut(.cancelAction) .keyboardShortcut(.defaultAction)'), [])

    def test_letters_are_compared_in_lower_case(self):
        (s,) = audit.shortcuts_in('.keyboardShortcut("K", modifiers: .command)')
        self.assertEqual(s.key, "k")


class TestAudit(unittest.TestCase):
    def test_clean_source_has_no_problem(self):
        self.assertEqual(found('.keyboardShortcut("a")\n.keyboardShortcut("a", modifiers: [.command, .shift])'), [])

    def test_a_duplicate_is_refused(self):
        out = found('.keyboardShortcut("l", modifiers: .command)\n.keyboardShortcut("l", modifiers: [.command])')
        self.assertEqual(len(out), 1)
        self.assertIn("Fixture.swift:2", out[0])
        self.assertIn("also used at Fixture.swift:1", out[0])

    def test_modifier_order_does_not_hide_a_duplicate(self):
        out = found('.keyboardShortcut("g", modifiers: [.command, .shift])\n.keyboardShortcut("g", modifiers: [.shift, .command])')
        self.assertEqual(len(out), 1)

    def test_system_keys_are_refused(self):
        for key, mods in (("q", ".command"), ("h", ".command"), (",", ".command"), ("m", ".command"), ("h", "[.command, .option]")):
            with self.subTest(key=key):
                out = found(f'.keyboardShortcut("{key}", modifiers: {mods})')
                self.assertEqual(len(out), 1)
                self.assertIn("system's", out[0])

    def test_a_shortcut_in_a_form_the_audit_cannot_read_is_reported(self):
        out = audit.unreadable('.keyboardShortcut(KeyEquivalent("x"), modifiers: .command)', "F.swift")
        self.assertEqual(len(out), 1)
        self.assertIn("F.swift:1", out[0])
        self.assertEqual(audit.unreadable('.keyboardShortcut("x")', "F.swift"), [])


class TestRealMenus(unittest.TestCase):
    def test_app_source_has_no_clash_and_no_system_key(self):
        shortcuts = audit.collect(APP)
        self.assertGreater(len(shortcuts), 20, "the audit found almost no shortcuts: the pattern may be broken")
        self.assertEqual(audit.audit_tree(APP), [])


if __name__ == "__main__":
    unittest.main()
