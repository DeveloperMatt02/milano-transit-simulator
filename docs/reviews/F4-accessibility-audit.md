# F4 accessibility audit (Flutter app)

Impeccable `audit` (native, platform `adaptive`) of `app/` at `5b6b1be`, 2026-12-08, before the F4 accessibility step. Findings come from the source and from a widget-test probe:
- every screen (map with time travel, station details, lines, settings);
- text at 100%, 130% and 200%;
- 360×740, 740×360 and 1280×800;
- Flutter's tap-target (48 dp and 44 pt), label and text-contrast guidelines, with the bundled fonts;
- screenshots.

The probe ran the light theme in English on an empty departure board. The tests written after it cover the rest (see Follow-up).

Not on hand: TalkBack on the phone, VoiceOver (iOS is not built yet) and a real screen reader on the web.

## Audit Health Score

| # | Dimension | Score | Key Finding |
|---|-----------|-------|-------------|
| 1 | Accessibility | 2 | Large text and a phone held sideways stack the time bar over the status panel, hiding "Simulated positions, not live" |
| 2 | Performance | 3 | Lists are virtualised and the service day is built off the UI thread; small per-tick scans remain |
| 3 | Appearance & Theming | 3 | Palette tokens and both themes are first-class; type sizes are hand-picked per widget |
| 4 | Platform Conformance | 3 | Back, safe areas and Material components are right on Android; iOS gets Material controls |
| 5 | Adaptivity | 2 | Landscape phones overlap panels at 100% text |
| **Total** | | **13/20** | **Acceptable** |

## Platform Conformance Verdict

**Pass on Android, with gaps.**
- Android:
  - system Back closes the details, then the shown line, then leaves the app (`PopScope`);
  - the panels sit inside the safe area;
  - every control is a Material component with 48 dp targets.
- iOS: it reads as an Android app, because Switch, radios and progress indicators are Material and the date picker is Material.
- Web:
  - keyboard users cannot open a vehicle at all, since only a click on the map selects one;
  - the details never take the keyboard focus, and Escape does nothing.

## Executive Summary

- Audit Health Score: **13/20** (Acceptable).
- Issues: P0 0, P1 3, P2 7, P3 3.
- Top issues:
  1. The time bar covers the status panel with large text or in landscape.
  2. Vehicles can be reached only by tapping the map, so keyboard and screen-reader users cannot follow one. The Lite app has a vehicles list for this.
  3. Camera flights ignore Reduce Motion / Remove animations.
- Next step: fix the P1 and P2 items in this F4 step, then rerun the probe as widget tests.

## Detailed Findings by Severity

### P1

- **[P1] Panels overlap with large text or in landscape**
  - **Location:** map screen, `app/lib/src/ui/map_screen.dart` build. The status panel and the time bar are two separate `Align`s in a `Stack`.
  - **Category:** Adaptivity / Accessibility.
  - **Impact:** the time bar covers the panel, including the "Simulated positions, not live" disclaimer (PRODUCT.md principle 1) and the Real time switch. This happens:
    - at 200% text on a 360×740 phone;
    - at 100% text on a 740×360 phone held sideways.
  - **Guideline:** WCAG 1.4.4 Resize text; Material adaptive layouts.
  - **Recommendation:** lay out the two panels together.
    - Narrow screens: one column, each panel scrolling within its share.
    - Wide but short screens: side by side.
  - **Suggested command:** `/impeccable adapt`.
- **[P1] Vehicles can only be chosen on the map**
  - **Location:** `app/lib/src/ui/line_details.dart`. There is no vehicles list; the Lite app has a Vehicles tab (`js/app.js` `renderVehicleList`).
  - **Category:** Accessibility.
  - **Impact:**
    - Keyboard users (web) and screen-reader users cannot select or follow a vehicle.
    - The map is a platform view with no accessible content.
  - **Guideline:** WCAG 2.1.1 Keyboard (A).
  - **Recommendation:** list the running vehicles in the line details, each row opening the vehicle.
  - **Suggested command:** `/impeccable harden`.
- **[P1] Reduce Motion ignored by the camera**
  - **Location:** `app/lib/src/map/maplibre_transit_map.dart` `focus` and `fitBounds`, which use `animateCamera` with 600 ms.
  - **Category:** Accessibility.
  - **Impact:**
    - Users who turned animations off still get a 600 ms flight across the city on every search, line or vehicle.
    - The Lite app drops animations under `prefers-reduced-motion`.
  - **Guideline:** HIG Reduce Motion; Material "Remove animations"; WCAG 2.3.3.
  - **Recommendation:** move the camera at once when `MediaQuery.disableAnimations` is set. Flutter web maps `prefers-reduced-motion` to it.
  - **Suggested command:** `/impeccable animate`.
### P2

- **[P2] The clock breaks mid-number at 130% text** ("10:00:0" / "0")
  - **Location:** `app/lib/src/ui/status_panel.dart`, clock `Text`.
  - **Category:** Adaptivity.
  - **Impact:** the time reads wrong at a glance.
  - **Recommendation:** keep the clock on one line, scaling down only when it does not fit.
  - **Suggested command:** `/impeccable typeset`.
- **[P2] Date shortcuts are clipped at 200% text**
  - **Location:** `app/lib/src/ui/timeline_bar.dart`. Chip labels are single-line with a fade, so "Next Sunday or holiday" is cut at 360 dp.
  - **Category:** Accessibility.
  - **Guideline:** WCAG 1.4.4.
  - **Recommendation:** let chip labels wrap.
  - **Suggested command:** `/impeccable adapt`.
- **[P2] The "03:00" labels beside the time slider fall short of contrast**
  - **Location:** `app/lib/src/ui/timeline_bar.dart`, 11 sp IBM Plex Mono in `fg3`.
  - **Category:** Accessibility.
  - **Impact:** the colour pair is 4.93:1, but the thin strokes render lighter. Flutter's guideline measures 3.77:1 on the rendered text, under the 4.5:1 that small text needs.
  - **Guideline:** WCAG 1.4.3 Contrast (Minimum).
  - **Recommendation:** use `fg2` for these labels, and for the other small monospaced figures in `fg3` (the board's arrival time, the vehicle's next-stop time).
  - **Suggested command:** `/impeccable polish`.
- **[P2] Estimated times are read as "tilde"**
  - **Location:** `app/lib/src/ui/departure_board.dart`; `app/lib/src/ui/detail_sheet.dart` (terminus arrival, next stop, upcoming stops).
  - **Category:** Accessibility.
  - **Impact:** "~4 min" is announced as "tilde 4 min".
  - **Recommendation:** give these values a semantic label ("about 4 min" / "circa 4 min").
  - **Suggested command:** `/impeccable clarify`.
- **[P2] Details take no keyboard focus, and Escape does not close them**
  - **Location:** `app/lib/src/ui/detail_sheet.dart`.
  - **Category:** Accessibility.
  - **Impact:** on the web and desktop, after choosing a station from search or a line from the list, focus stays behind. The details must be reached by tabbing through the whole status panel.
  - **Guideline:** WCAG 2.4.3 Focus Order.
  - **Recommendation:**
    - move the focus into the details when they open;
    - make Escape close them.
  - **Suggested command:** `/impeccable harden`.
- **[P2] The status panel exposes an unlabelled tap**
  - **Location:** `app/lib/src/ui/map_screen.dart` `_Status`. A `GestureDetector` toggles the developer diagnostics.
  - **Category:** Accessibility.
  - **Impact:** screen readers announce the whole panel as activatable, with no hint of what it does.
  - **Recommendation:** keep the tap out of semantics, since the diagnostics are a developer tool.
  - **Suggested command:** `/impeccable harden`.
- **[P2] AI-looking punctuation in the interface copy**
  - **Location:**
    - `app/lib/l10n/app_*.arb`: "·" separators in the date line and the release, "…" in search hints and in the loading and retry messages, an en dash in the page title;
    - `app/lib/src/ui/lines_screen.dart`, "·" in each row;
    - `app/lib/src/ui/map_screen.dart`, "·" in the diagnostics.
  - **Category:** Conformance (copy).
  - **Impact:** the separators read as generated text, and some screen readers announce "·" as "dot".
  - **Recommendation:** use commas, line breaks or layout instead.
  - **Suggested command:** `/impeccable clarify`.

### P3

- **[P3] Duplicate announcements**
  - **Location:** `app/lib/src/ui/timeline_bar.dart` ("03:00" on both sides of the slider); `app/lib/src/ui/lines_screen.dart` (the badge "90" before "Line 90").
  - **Category:** Accessibility.
  - **Recommendation:** exclude the decorative copies from semantics.
  - **Suggested command:** `/impeccable polish`.
- **[P3] Material controls on iOS**
  - **Location:** settings radios, the Real time switch, progress indicators.
  - **Category:** Conformance.
  - **Recommendation:** use the `.adaptive` constructors (iOS cannot be tried yet).
  - **Suggested command:** `/impeccable adapt`.
- **[P3] Type sizes picked per widget**
  - **Location:** every UI file (12.5, 11, 10.5 sp and others).
  - **Category:** Theming.
  - **Impact:** none for users, since they still scale with the system text size. Consistency depends on discipline.
  - **Recommendation:** map them to a small set of named styles when the design is documented (DESIGN.md).
  - **Suggested command:** `/impeccable typeset`.

## Patterns & Systemic Issues

- The map screen's overlays were placed one by one, with fixed estimates of their size (`_covered` assumes a 180 dp panel). Large text and short screens break those estimates.
- Values with a meaning beyond their glyphs ("~", the clock) have no semantic wording.

## Positive Findings

The tap-target and label guidelines pass on every screen, in all nine size and text-scale combinations; text contrast passes everywhere except the "03:00" labels. Beyond that:
- every icon button has a tooltip, so it has a label;
- panel titles and settings sections are headings;
- the slider announces the time as text;
- departure rows merge into one announcement;
- line badges choose their text colour for WCAG AA, and the palette contrast is unit-tested;
- system Back works as on Android;
- details become a side panel on wide screens;
- long lists are virtualised;
- the service day is built in an isolate.

## Recommended Actions

1. **[P1] `/impeccable adapt`:** lay the status panel and the time bar out together, in a column on narrow screens and side by side on wide but short screens.
2. **[P1] `/impeccable harden`:**
   - a vehicles list in the line details;
   - focus and Escape for the details;
   - no unlabelled tap on the panel.
3. **[P1] `/impeccable animate`:** camera jumps instead of flights under Reduce Motion.
4. **[P2] `/impeccable clarify`:** "about" wording for estimated times; no "·", "…" or dashes in the copy.
5. **[P2] `/impeccable typeset`:** clock on one line.
6. **[P3] `/impeccable polish`:** contrast of the "03:00" labels, duplicate announcements, adaptive controls.

## Checked and not an issue

- **Language of the web page.** Flutter's `Localizations` passes the app's locale to the engine (`setApplicationLocale`), and the web engine writes it to `<html lang>`. So the page language follows the language chosen in the app, not the browser's.

## Follow-up (same day)

Fixed on `f4-flutter-app` after the audit, each with tests in `app/test/accessibility_test.dart` (and `theme_test.dart` for the focus ring):

| Finding | Fix | Commit |
| --- | --- | --- |
| AI-looking punctuation | Space, commas or layout; English notices use 2024-25 like the Italian ones | `16480dc` |
| Panels overlap | One column on phones, side by side on a phone held sideways, each scrolling; the camera measures the panels | `b27f587` |
| Clock breaks mid-number | One line, shrinking to fit | `b27f587` |
| Date chips clipped | Labels shrink to fit (a chip is one line high in Material) | `b27f587` |
| Reduce Motion ignored | The camera jumps (`moveCamera`) | `f1bebf1` |
| Vehicles only on the map | Vehicles list in the line details | `050ac26` |
| "~" read as "tilde" | `spokenEstimate`: "about 4 min" | `050ac26` |
| Details focus and Escape | Focus moves into the details; Escape closes them | `050ac26` |
| Unlabelled tap on the panel | Out of semantics | `050ac26` |
| "03:00" contrast | `fg2`, out of semantics; the same for the other small monospaced figures | `050ac26` |
| Duplicate announcements | Decorative copies out of semantics | `050ac26` |

Found while testing the fixes, and fixed in the same commits:
- board rows and the shown line's chip overflowed at 200% text;
- the keyboard focus was a faint grey layer. It is now a 2 px ring in the focus blue, as on the Lite app (`a7f86fa`).

The step also added a message in place of the map when the browser has no WebGL (`a7f86fa`).

Left:
- **Material controls on iOS.** Done on 2026-12-23, by the author's decision (`app/lib/src/ui/adaptive.dart`); untried on iOS, which is not built yet.
- **Type sizes.** They stay as they are until DESIGN.md exists.
- **Untried.** TalkBack on the phone and VoiceOver.
