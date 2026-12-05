# Design System Specification

## 1. Intent

A refined macOS productivity application: calm, editorial, precise, warm where appropriate, and visually restrained. The design system should feel native rather than like a web dashboard inside a Mac window.

## 2. Source of truth

- Apple Human Interface Guidelines are the platform baseline.
- Prefer system semantic colors, materials, typography, controls, and accessibility behaviors.
- Use custom tokens only for product identity or where system tokens do not express the required semantic role.
- Avoid hard-coded colors that break in Dark Mode, Increase Contrast, or system appearance changes.

## 3. Typography

- Use system typography and text styles by default.
- Establish an editorial document typography scale separately from application chrome.
- Preserve user/system text scaling where practical.
- Avoid mixing too many typefaces or weights.
- Define line length, paragraph spacing, heading rhythm, and code typography in the design specification.

## 4. Color and materials

- Prefer semantic system colors.
- Support Light, Dark, and system appearance.
- Use accent color sparingly for actions and selection.
- Do not use color alone to communicate status.
- Materials/translucency should follow native macOS conventions and remain subtle.

## 5. Layout and spacing

- Establish a consistent spacing scale.
- Use native control dimensions and hit-target guidance.
- Main document canvas should have comfortable reading width and adaptable margins.
- Panels must resize gracefully.
- Avoid unnecessary borders and nested cards.
- Separate content through hierarchy and spacing before adding containers.

## 6. Components

Document component contracts for:
- Toolbar items
- Sidebar rows and section headers
- Tabs/document switcher
- Formatting controls
- Context menus
- Command palette
- Slash insertion menu
- Inspector sections
- Diagram canvas controls
- AI conversation and action cards
- Change review rows
- Status indicators
- Empty states and error states

For every custom component, record why a native control is insufficient.

## 7. Iconography

- Prefer SF Symbols for native macOS controls.
- Use consistent symbol weights and sizes.
- Avoid decorative icon usage.
- Custom icons must match system visual weight and optical alignment.

## 8. Motion

- Motion must communicate state and continuity.
- Keep transitions restrained and responsive.
- Respect Reduce Motion.
- Never block editing while an animation completes.
- Define duration/easing tokens after interaction prototypes.

## 9. Accessibility

- VoiceOver labels and roles.
- Keyboard navigation.
- Focus visibility.
- Contrast and Increase Contrast.
- Reduced motion.
- Dynamic text sizing.
- Diagram textual/structural alternatives.

## 10. Visual QA

Review at:
- Compact laptop window
- Standard MacBook window
- Large external display
- Full-screen
- Light and Dark appearance
- Increased contrast
- Reduced motion

Use screenshot comparison, but do not optimize solely for pixel similarity; verify interaction and native behavior too.
