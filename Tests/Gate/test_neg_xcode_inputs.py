"""Black-box tests for the inputs the Xcode checks must read exactly (GATE-OD-001, round 2 findings).

Groups: project-file parser strictness, file name case and Git submodules, exact hardened-runtime values and product
types, build settings that produce signing or entitlements, entitlement files, xcconfig files, scheme XML, Swift
package and test plan files, build-time object change detection, unresolvable base.

Inputs that depend on escapes or odd spellings are built at runtime in small helpers. Every case expects a blocking
exit 11 with the named code, or a clean result for the "must stay allowed" cases.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""

import unittest  # noqa: F401
from neg_xcode_inputs_common import *  # noqa: F401,F403


# ---------------------------------------------------------------- hardened runtime values and product types
class TestHardenedRuntimeValues(InputCase):
    def _app(self, value):
        return pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", value), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements")))

    def test_only_the_exact_value_YES_counts(self):
        for value in ('" YES"', "yes", "Yes", '"YES "', "1", '"$(FOO)"', "TRUE"):
            with self.subTest(value=value):
                self.expect(self._app(value), "S-XC-003")

    def test_inherited_at_the_target_with_YES_at_the_project_is_clean(self):
        t = pbx(project_settings=(("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", "YES")),
                app_settings=(("ENABLE_HARDENED_RUNTIME", '"$(inherited)"'), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements")))
        self.clean(t)

    def test_inherited_with_no_project_value_is_reported_as_missing(self):
        p = self.expect(self._app('"$(inherited)"'), "S-XC-003")
        self.assertIn("<missing>", p.stderr)

    def test_conditional_NO_is_refused_and_conditional_YES_is_clean(self):
        key = '"ENABLE_HARDENED_RUNTIME[sdk=macosx*]"'
        self.expect(pbx(project_settings=(("SDKROOT", "macosx"), (key, "NO"))), "S-XC-003")
        self.clean(pbx(project_settings=(("SDKROOT", "macosx"), (key, "YES"))))

    def _typed(self, ptype, hr):
        t = swap(pbx(test_settings=(("PRODUCT_NAME", "AppTests"),) + ((("ENABLE_HARDENED_RUNTIME", "YES"),) if hr else ())),
                 "com.apple.product-type.bundle.unit-test", ptype)
        return t

    def test_executable_product_types_need_hardened_runtime(self):
        # The base holds the same product type, so a product type change (its own finding) does not mix in.
        for t in ("xpc-service", "app-extension", "extensionkit-extension", "system-extension", "driver-extension",
                  "application.on-demand-install-capable", "tool"):
            ptype = "com.apple.product-type." + t
            with self.subTest(type=ptype, hardened=False):
                self.expect(self._typed(ptype, False) + "\n", "S-XC-003", base_text=self._typed(ptype, False))
            with self.subTest(type=ptype, hardened=True):
                self.clean(self._typed(ptype, True) + "\n", base_text=self._typed(ptype, True))

    def test_known_non_executable_product_types_are_exempt(self):
        for t in ("bundle.unit-test", "bundle.ui-testing", "framework", "library.dynamic", "library.static", "bundle"):
            with self.subTest(type=t):
                ptype = "com.apple.product-type." + t
                self.clean(self._typed(ptype, False) + "\n", base_text=self._typed(ptype, False))

    def test_unknown_product_type_is_refused(self):
        ptype = "com.apple.product-type.weird"
        p = self.expect(self._typed(ptype, False) + "\n", "S-XC-003", base_text=self._typed(ptype, False))
        self.assertIn("unknown product type", p.stderr)


if __name__ == "__main__":
    unittest.main()
