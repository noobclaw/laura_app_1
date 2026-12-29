# Panlio — Comprehensive Acceptance & Verification Test Suite (`TEST-CASES.md`)

Every test case below MUST have real automated XCTest (iOS) and JUnit (Android) coverage verified on GitHub Actions CI, mapped 1-to-1 to `C-01`–`C-05` and Iron Rules 1–22.

## Module 1 · Rational Quantity & Ingredient Parser (`C-03`)
- **TC-01 (Exact Rational Fractions & Scaling)**: Parse `"1 ½ cups milk"`, `"¼ tsp salt"`, `"2-3 cloves garlic"`, `"1.5 kg potatoes"`, `"250g flour"`. Verify doubling `1 ½` equals exact `3` (NEVER `1` — directly killing Paprika GB 3★ bug!). Verify zero floating-point drift (`1/3 × 3 == 1`).
- **TC-02 (Level 1 Exact Same-Dimension Merge)**:
  - `250 g flour` + `0.5 kg flour` → single line `750 g flour` with 2 source recipe references.
  - `500 ml milk` + `0.5 L milk` → single line `1 L milk`.
  - `½ cup milk` + `500 ml milk` in **US Customary mode** → `618.3 ml` (rounded display `618 ml`), vs in **Metric Cup mode** → `625 ml`.
- **TC-03 (Level 2 Cross-Dimension Non-Merge Safety — ZERO Silent Guessing!)**:
  - `250 g flour` + `1 cup flour` → grouped under `Flour`, preserves BOTH separate rows (`250 g` + `1 cup`) by default!
  - `½ cup chopped onion` + `1 medium onion` → grouped under `Onion`, preserves BOTH rows!
  - `1 can diced tomatoes` + `400 g tomatoes` → grouped under `Tomatoes`, preserves BOTH rows!
  - `salt` + `salt to taste` → never invents a numeric sum; displays `to taste`.
- **TC-04 (Level 3 Opt-In Density Estimate + Reversible Undo)**:
  - When user explicitly activates opt-in estimate on `250 g flour + 1 cup flour` with confirmed `120 g/cup`, displays `370 g` with explicit `Estimated` badge AND retains original lines; toggling off restores exact unmerged lines.
- **TC-05 (Meal Swap Full Rebuild — C-03)**:
  - Plan 3 dinners → generate list → swap Dinner 2 to a different recipe → verify removed recipe's exclusive ingredients disappear completely, shared ingredients recalculate exactly, and checked status on untouched items stays intact.

## Module 2 · Importer & Migration Suite (`C-02`)
- **TC-06 (JSON-LD & `@graph` Recipe Extraction)**:
  - Parse HTML fixtures containing: (a) top-level `application/ld+json` `Recipe`, (b) `@graph` nested `Recipe` array, (c) `Microdata` `itemtype="http://schema.org/Recipe"`, (d) malformed/empty/403-challenge HTML → verifies exact extraction on (a)-(c), clean non-crashing error + fallback instructions on (d), and **0 silent empty recipe saves**.
- **TC-07 (Structured Recipe Text & OCR Line Parsing)**:
  - Parse multi-section plain text (`Title`, `Servings: 4`, `Ingredients:`, `Directions:`) and noisy OCR lines (missing quantities, `"large pinch of salt"`, fraction typos) → preserves original text for user review without crashing.
- **TC-08 (Paprika `.paprikarecipes` Archive Migration)**:
  - Construct a valid `.paprikarecipes` ZIP archive containing multiple `.paprikarecipe` gzip-compressed JSON entries (including valid entry, Unicode fraction entry, duplicate entry, and corrupted entry) → verify lossless accounting `imported + skipped + failed == total`, preview works before commit, and Free tier imports first 10 cleanly while showing upgrade trigger for remaining items without losing data.
- **TC-09 (Starter 36 Real Recipes Verification)**:
  - Verify `starter_recipes.json` loads exactly **36** non-empty recipes, each with `>= 3` parsed ingredients, `>= 2` directions, valid `equipment` tags, valid `servings >= 1`, and zero placeholder/lorem text.

## Module 3 · Deterministic Rules, Pantry & 3-State Budget (`C-04`)
- **TC-10 (Kitchen Equipment Hard Filter)**:
  - User selects only `[Stovetop, Microwave]` → verify **0** recipes requiring `Oven` or `Air Fryer` pass the filter.
- **TC-11 (Excluded Ingredient & Strict Unknown Filter)**:
  - User excludes `Shellfish` and `Peanuts` → any recipe containing shrimp/crab/peanut is excluded (`Excluded`); any OCR/custom recipe with unmapped ingredient is tagged `Unknown`; with `Strict Mode = ON`, `Unknown` recipes are excluded from suggestions (0 false passes!).
- **TC-12 (Confirmed Pantry Deduction + Pack-Size Ceiling Budget)**:
  - Need `750 g flour`, Confirmed Pantry `300 g` → `net = 450 g`, Pack Size `1 kg` @ `$3.49` → `packs = 1`, `cost = $3.49` (NOT prorated `$1.57`!).
  - Unconfirmed pantry item MUST NOT be deducted automatically.
  - **3-State Budget Integrity**: 15 priced items totaling `$54.00` + 5 unpriced items under `$60.00` cap → MUST return state `BudgetIncomplete` (NEVER `WithinBudget`!). When all items priced and sum `$54.00 <= $60.00` → `WithinBudget`. When sum `$64.50 > $60.00` → `OverBudget`.

## Module 4 · Share Card & `.mealpack` Handoff (`C-05`, Iron Rule 10)
- **TC-13 (1080×1350 Share Card & Text Export)**:
  - Generate grocery share card PNG → assert exact dimensions `1080 × 1350`, non-blank RGB pixels, includes app name `Panlio` and timestamp/aisle summary, respects hide-prices toggle.
- **TC-14 (`.mealpack` Backup, Restore & Revision Safety)**:
  - Export full workspace to `.mealpack` JSON → wipe state → restore → assert 100% lossless round-trip of recipes, meal plan, pantry, and list checkmarks.
  - Importing an older `revision` snapshot against a newer list triggers explicit diff/conflict preview instead of silent overwrite.

## Module 5 · Subscription Paywall, StoreKit 2 / Play Billing & Free-Tier Safety (`C-01`, Iron Rules 4, 7, 13, 22)
- **TC-15 (Cold-Start 2-Tap Free Flow — ZERO Bait-and-Switch)**:
  - Fresh state has `isPro == false`, zero onboarding quiz, zero startup paywall. Tapping `Try 3-Dinner Plan` populates 3 dinners; building grocery list succeeds 100% free.
- **TC-16 (Free Quota Fairness & Post-Expiry Preservation)**:
  - Failed URL import and preview do NOT decrement monthly free quota (`5 URL/mo`, `3 OCR/mo`).
  - Simulate active Pro → add recipes, plans, and week +2 → simulate subscription expiry/revocation → verify ALL existing recipes, plans, grocery checklist, and `.mealpack` export remain accessible, while starting a new Week +2 / saving new Template / running 6th URL import opens the Paywall!
- **TC-17 (Apple 3.1.2 Paywall Compliance & Zero Hardcoded Prices)**:
  - Static audit (`Audit.ps1`) + unit tests verify:
    - Product IDs match `com.lauraco.panlio.pro.annual`, `com.lauraco.panlio.pro.monthly`, `com.lauraco.panlio.pro.lifetime`.
    - ZERO literal `$19.99` / `$3.99` / `$49.99` price strings in Swift/Kotlin/strings resources.
    - Paywall displays Annual (default), Monthly, Lifetime, live localized price placeholder handling, auto-renewal 24h disclosure, `Restore Purchases`, `Manage Subscription`, `https://256btc.com/privacy/`, and `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`.
    - When `isEligibleForIntroOffer == false`, trial badge is hidden and CTA switches cleanly to non-trial subscribe text.
    - Direct purchase calls exist ONLY inside Store/Paywall layer.
- **TC-18 (10-Language Localization & Permissions Gate)**:
  - `Audit.ps1` verifies 100% key parity across all 10 locales on both iOS (`Localizable.strings` + `InfoPlist.strings`) and Android (`values*/strings.xml`), valid `Info.plist` & `PrivacyInfo.xcprivacy`, `UIDeviceFamily == [1]` (`verify_app.py`), exact opaque PNG icon dimensions, and exact Android permission allowlist (`BILLING`, `INTERNET`, `CAMERA`).
