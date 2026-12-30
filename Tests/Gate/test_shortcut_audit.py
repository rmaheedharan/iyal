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


LOOP = (
    'ForEach(1...3, id: \\.self) { n in\n'
    '    Button("Tab \\(n)") {}\n'
    '        .keyboardShortcut(KeyEquivalent(Character("\\(n)")), modifiers: .command)\n'
    '}\n'
)


class TestLoops(unittest.TestCase):
    def test_a_loop_gives_one_shortcut_per_number(self):
        found_ = audit.shortcuts_in(LOOP)
        self.assertEqual([s.key for s in found_], ["1", "2", "3"])
        self.assertTrue(all(s.modifiers == frozenset({"command"}) for s in found_))
        self.assertEqual(audit.unreadable(LOOP), [])

    def test_a_loop_number_clashes_with_a_plain_shortcut(self):
        out = found(LOOP + '.keyboardShortcut("2")\n')
        self.assertEqual(len(out), 1)
        self.assertIn("also used", out[0])

    def test_a_loop_without_a_readable_range_is_reported(self):
        source = 'ForEach(tabs) { n in x.keyboardShortcut(KeyEquivalent(Character("\\(n)")), modifiers: .command) }'
        self.assertEqual(audit.shortcuts_in(source), [])
        self.assertEqual(len(audit.unreadable(source, "F.swift")), 1)

    def test_subfolders_are_scanned(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "Sub").mkdir()
            (root / "A.swift").write_text('.keyboardShortcut("a")')
            (root / "Sub" / "B.swift").write_text('.keyboardShortcut("a")')
            out = audit.audit_tree(root)
            self.assertEqual(len(out), 1)
            self.assertIn("Sub/B.swift:1", out[0])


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


class TestScopes(unittest.TestCase):
    ONE = 'Button("A") {}.keyboardShortcut(.return, modifiers: .command)  // shortcut-scope: sidebar\n'
    TWO = 'Button("B") {}.keyboardShortcut(.return, modifiers: .command)  // shortcut-scope: assistant prompt\n'

    def test_the_scope_is_read_from_the_comment_after_the_call(self):
        (s,) = audit.shortcuts_in(self.ONE)
        self.assertEqual(s.scope, "sidebar")
        (t,) = audit.shortcuts_in('Button("A") {}.keyboardShortcut("k")\n// shortcut-scope: other\n')
        self.assertEqual(t.scope, "", "a comment on another line is not a scope")

    def test_the_same_key_in_two_named_scopes_is_allowed(self):
        self.assertEqual(found(self.ONE + self.TWO), [])

    def test_the_same_scope_twice_or_a_missing_scope_is_still_a_clash(self):
        self.assertEqual(len(found(self.ONE + self.ONE)), 1)
        self.assertEqual(len(found(self.ONE + 'Button("C") {}.keyboardShortcut(.return, modifiers: .command)\n')), 1)
        self.assertEqual(len(found('Button("C") {}.keyboardShortcut(.return, modifiers: .command)\n' + self.TWO)), 1)

    def test_a_scope_does_not_allow_a_system_key(self):
        text = 'Button("Q") {}.keyboardShortcut("q")  // shortcut-scope: panel\n'
        self.assertEqual(len(found(text)), 1)


class TestRealMenus(unittest.TestCase):
    def test_app_source_has_no_clash_and_no_system_key(self):
        shortcuts = audit.collect(APP)
        self.assertGreater(len(shortcuts), 20, "the audit found almost no shortcuts: the pattern may be broken")
        self.assertEqual(audit.audit_tree(APP), [])


if __name__ == "__main__":
    unittest.main()
