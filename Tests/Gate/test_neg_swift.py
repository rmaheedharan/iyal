"""Swift Testing known issues are never a pass (G-6, M0-09R). Runs a tiny real Swift package through the gate.

Where the `swift` toolchain exists the gate must report the known issue (V-SKP-003, exit 14) and a package whose
tests all pass must be clean. Where `swift` does not exist, the gate must fail closed (exit 16, V-GATE-000). No
test here is skipped: each test asserts the behaviour that is right for the machine it runs on.
A cold `swift test` took about 26 s on an earlier machine; the whole file is budgeted at 120 s per gate run.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import shutil
import time
import unittest

from gate_harness import GateCase, MARK, default_tests_toml, test_entry

HAVE_SWIFT = shutil.which("swift") is not None
BUDGET_S = 120
SWIFT_MARK = "// " + MARK.lstrip("# ")
PKG = "Pkg/Tests/PkgTests/KnownTests.swift"
PACKAGE_SWIFT = ('// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: "Pkg", targets: '
                 '[.target(name: "Lib"), .testTarget(name: "PkgTests", dependencies: ["Lib"])])\n')


class TestSwiftKnownIssue(GateCase):
    def _sandbox(self, tests_src, cases):
        entry = test_entry("T-SW-1", PKG, ["AC-DOC-001"], name="KnownTests", framework="swift-testing",
                           cases=cases, extra=f"timeout_s = {BUDGET_S}\n")
        sb = self.sandbox(tests_toml=default_tests_toml(entry))
        sb.write("Pkg/Package.swift", PACKAGE_SWIFT)
        sb.write("Pkg/Sources/Lib/Lib.swift", "public func one() -> Int { 1 }\n")
        sb.write(PKG, "import Testing\n@testable import Lib\n" + tests_src + SWIFT_MARK + "AC-DOC-001\n")
        sb.commit_all("swift package")
        return sb

    def _timed(self, sb):
        t0 = time.monotonic()
        p = sb.run(["unit"])
        return p, time.monotonic() - t0

    def test_known_issue_is_reported_not_passed(self):
        sb = self._sandbox("@Test func passes() { #expect(one() == 1) }\n"
                           "@Test func known() { withKnownIssue { #expect(one() == 2) } }\n", ["passes()", "known()"])
        p, secs = self._timed(sb)
        if HAVE_SWIFT:
            self.assertBlock(p, 14, "V-SKP-003")
            self.assertLess(secs, BUDGET_S, f"cold swift test took {secs:.1f} s")
            print(f"[swift] known-issue run: {secs:.1f} s", flush=True)
        else:
            self.assertBlock(p, 16, "V-GATE-000")

    def test_all_passing_swift_package_is_clean(self):
        sb = self._sandbox("@Test func passes() { #expect(one() == 1) }\n", ["passes()"])
        p, secs = self._timed(sb)
        if HAVE_SWIFT:
            self.assertAllow(p, not_codes=("V-SKP-003", "V-TST-009"))
            self.assertLess(secs, BUDGET_S, f"cold swift test took {secs:.1f} s")
        else:
            self.assertBlock(p, 16, "V-GATE-000")

    def test_failing_swift_test_blocks(self):
        sb = self._sandbox("@Test func fails() { #expect(one() == 2) }\n", ["fails()"])
        p, _ = self._timed(sb)
        if HAVE_SWIFT:
            self.assertBlock(p, 12, "T-FAIL")
        else:
            self.assertBlock(p, 16, "V-GATE-000")

    def test_catalogued_swift_case_missing_from_results_is_V_TST_009(self):
        sb = self._sandbox("@Test func passes() { #expect(one() == 1) }\n", ["passes()", "ghost()"])
        p, _ = self._timed(sb)
        if HAVE_SWIFT:
            self.assertBlock(p, 12, "V-TST-009")
        else:
            self.assertBlock(p, 16, "V-GATE-000")

    def test_swift_missing_from_path_fails_closed(self):
        sb = self._sandbox("@Test func passes() { #expect(one() == 1) }\n", ["passes()"])
        import os
        import tempfile
        from pathlib import Path
        bindir = Path(tempfile.mkdtemp(prefix="iyal-noswift-"))
        self.addCleanup(shutil.rmtree, bindir, True)
        for tool in ("git", "python3", "bash", "env", "dirname", "sh", "cat", "uname", "mkdir", "rm", "ls"):
            src = shutil.which(tool)
            if src:
                (bindir / tool).symlink_to(src)
        p = sb.run(["unit"], env={"PATH": str(bindir)})
        self.assertBlock(p, 16, "V-GATE-000")
        self.assertIn("swift", p.stderr.lower())  # it is the missing toolchain, not another tool


if __name__ == "__main__":
    unittest.main()
