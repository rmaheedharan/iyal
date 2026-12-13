"""Black-box tests for the Swift package manifest rule (GATE-OD-001, PKG-APPR-001).

Package.swift and Package@swift-*.swift: a plain target, path, source, resource, product or platform edit passes;
a new or changed dependency, plugin, macro, unsafe flag, binary target, linker setting, flag-like string or
interpolation is S-XC-001; anything the gate cannot read as simple manifest text fails closed (S-XC-001).
Package.resolved and *.xctestplan: any change is S-XC-001.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import hashlib
import unittest

from test_neg_xcode import XcodeCase, H, approval_entry

PATH = "Packages/Lib/Package.swift"
BASE = (
    "// swift-tools-version: 5.9\n"
    "import PackageDescription\n\n"
    "let package = Package(\n"
    '    name: "Lib",\n'
    "    platforms: [.macOS(.v14)],\n"
    '    products: [.library(name: "Lib", targets: ["Lib"])],\n'
    '    dependencies: [.package(url: "https://example.invalid/dep", from: "1.0.0")],\n'
    "    targets: [\n"
    '        .target(name: "Lib", dependencies: [.product(name: "Dep", package: "dep")]),\n'
    '        .testTarget(name: "LibTests", dependencies: ["Lib"]),\n'
    "    ]\n"
    ")\n")


def edit(old, new, text=BASE):
    assert old in text, old
    return text.replace(old, new, 1)


TEST_TARGET = '        .testTarget(name: "LibTests", dependencies: ["Lib"]),\n'
LIB_TARGET = '.target(name: "Lib", dependencies: [.product(name: "Dep", package: "dep")])'


def with_target(line, text=BASE):
    return edit(TEST_TARGET, TEST_TARGET + f"        {line},\n", text)


def with_lib_args(args, text=BASE):
    return edit(LIB_TARGET, LIB_TARGET[:-1] + f", {args})", text)


PASSING = {
    "plain target added": with_target('.target(name: "Extra", path: "Sources/Extra", exclude: ["a.txt"])'),
    "test target removed": edit(TEST_TARGET, ""),
    "path, sources and resources edited": with_lib_args('path: "Sources/Lib", sources: ["a.swift"], '
                                                         'resources: [.process("r")], exclude: ["x"]'),
    "dependency name list edited": edit('dependencies: ["Lib"]', 'dependencies: ["Lib", "A"]'),
    "library product added": edit('products: [.library(name: "Lib", targets: ["Lib"])]',
                                  'products: [.library(name: "Lib", targets: ["Lib"]), '
                                  '.executable(name: "tool", targets: ["Lib"])]'),
    "platform changed": edit(".macOS(.v14)", ".macOS(.v15)"),
    "define added": with_lib_args('swiftSettings: [.define("X")]'),
    "comment only": BASE.replace("import PackageDescription\n", "import PackageDescription\n// a note\n/* more */\n"),
    "reformatted": BASE.replace("    ", "  ").replace("\n\n", "\n\n\n"),
}

RISKY = {
    "dependency added": edit('dependencies: [.package(url: "https://example.invalid/dep", from: "1.0.0")]',
                             'dependencies: [.package(url: "https://example.invalid/dep", from: "1.0.0"), '
                             '.package(url: "https://example.invalid/two", from: "1.0.0")]'),
    "version changed": edit('from: "1.0.0"', 'from: "2.0.0"'),
    "url changed": edit("https://example.invalid/dep", "https://example.invalid/other"),
    "revision form": edit('from: "1.0.0"', 'revision: "abc"'),
    "dependency removed": edit('dependencies: [.package(url: "https://example.invalid/dep", from: "1.0.0")],\n', ""),
    "package label changed": edit('package: "dep"', 'package: "other"'),
    "plugin used": with_lib_args('plugins: [.plugin(name: "P", package: "dep")]'),
    "macro target": with_target('.macro(name: "M", targets: ["Lib"])'),
    "build tool plugin": with_target('.plugin(name: "P", capability: .buildTool())'),
    "command plugin": with_target('.plugin(name: "P", capability: .command(intent: .custom(verb: "v", description: "d")))'),
    "unsafe flags": with_lib_args('swiftSettings: [.unsafeFlags(["-DX"])]'),
    "flag-like string": edit('exclude: ["x"]', 'exclude: ["-Xlinker"]', PASSING["path, sources and resources edited"]),
    "binary target": with_target('.binaryTarget(name: "B", path: "B.xcframework")'),
    "linker settings": with_lib_args('linkerSettings: [.linkedLibrary("z")]'),
    "linked framework": with_lib_args('linkerSettings: [.linkedFramework("X")]'),
    "conditional block": BASE + "#if os(Linux)\n#endif\n",
    "other import": edit("import PackageDescription\n", "import PackageDescription\nimport Foundation\n"),
    "process use": BASE + "let task = Process()\n",
    "file manager use": BASE + "let here = FileManager.default\n",
    "function added": BASE + "func helper() {}\n",
    "variable added": BASE + "let extra = 1\n",
    "string interpolation": with_lib_args('path: "\\(extra)"'),
    "unterminated string": BASE + 'let broken = "abc\n',
    "unterminated block comment": BASE + "/* never closed\n",
    "unbalanced brackets": BASE + ")\n",
}


class TestManifestRule(XcodeCase):
    def _change(self, new_text, base_text=BASE, path=PATH):
        sb, base = self.project(extra={path: base_text} if base_text is not None else None)
        return sb, base, self.change(sb, base, path, new_text)

    def test_plain_manifest_edits_pass(self):
        for label, text in PASSING.items():
            with self.subTest(label):
                _, _, p = self._change(text)
                self.assertAllow(p, not_codes=("S-XC-001",))

    def test_risky_manifest_edits_are_S_XC_001(self):
        for label, text in RISKY.items():
            with self.subTest(label):
                _, _, p = self._change(text)
                self.assertXC(p, "S-XC-001")

    def test_message_names_the_reason(self):
        _, _, p = self._change(RISKY["dependency added"])
        self.assertIn("risky Swift package manifest change", p.stderr)

    def test_non_utf8_manifest_fails_closed(self):
        sb, base = self.project(extra={PATH: BASE})
        sb.write(PATH, BASE.encode() + b"\xff\xfe\xfa\n", binary=True)
        sb.commit_all("c")
        self.assertXC(sb.run(["static", "--base", base]), "S-XC-001")

    def test_new_manifest_with_only_plain_targets_passes(self):
        plain = edit('    dependencies: [.package(url: "https://example.invalid/dep", from: "1.0.0")],\n', "").replace(
            LIB_TARGET, '.target(name: "Lib")')
        _, _, p = self._change(plain, base_text=None)
        self.assertAllow(p, not_codes=("S-XC-001",))

    def test_new_manifest_with_a_dependency_is_S_XC_001(self):
        _, _, p = self._change(BASE, base_text=None)
        self.assertXC(p, "S-XC-001")

    def test_risky_entry_already_in_the_base_does_not_need_approval_again(self):
        risky = RISKY["unsafe flags"]
        _, _, p = self._change(with_target('.target(name: "Extra")', risky), base_text=risky)
        self.assertAllow(p, not_codes=("S-XC-001",))

    def test_changing_a_risky_entry_that_is_in_the_base_is_S_XC_001(self):
        risky = RISKY["unsafe flags"]
        _, _, p = self._change(edit('"-DX"', '"-DY"', risky), base_text=risky)
        self.assertXC(p, "S-XC-001")

    def test_identical_file_is_not_a_finding_even_when_risky(self):
        sb, base = self.project(extra={PATH: RISKY["unsafe flags"], "Packages/Lib/Package.resolved": "{}\n"})
        sb.write("README.md", "x\n")
        sb.commit_all("unrelated")
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-XC-001",))

    def test_versioned_and_differently_cased_manifest_names_follow_the_same_rule(self):
        for path in ("Packages/Lib/Package@swift-5.9.swift", "Packages/Lib/PACKAGE.SWIFT"):
            with self.subTest(path=path, kind="plain"):
                _, _, p = self._change(PASSING["plain target added"], path=path)
                self.assertAllow(p, not_codes=("S-XC-001",))
            with self.subTest(path=path, kind="risky"):
                _, _, p = self._change(RISKY["dependency added"], path=path)
                self.assertXC(p, "S-XC-001")


class TestManifestApproval(XcodeCase):
    def _sha(self, text):
        return hashlib.sha256(text.encode("utf-8")).hexdigest()

    def test_approval_with_the_path_and_file_hash_clears_it(self):
        new = RISKY["dependency added"]
        sb, base = self.project(extra={PATH: BASE})
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", PATH, H("S-XC-001", PATH, self._sha(new))))
        self.assertAllow(self.change(sb, base, PATH, new), not_codes=("S-XC-001",))

    def test_approval_does_not_match_after_another_edit(self):
        approved = RISKY["dependency added"]
        sb, base = self.project(extra={PATH: BASE})
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", PATH, H("S-XC-001", PATH, self._sha(approved))))
        self.assertXC(self.change(sb, base, PATH, approved + "// edited after the approval\n" + "let extra = 1\n"),
                      "S-XC-001")


if __name__ == "__main__":
    unittest.main()
