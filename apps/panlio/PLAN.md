# Panlio — Product Requirements & Engineering Specification (`PLAN.md`)

**Matrix ID**: `#35` (`PC-1`, `AppleID-1` `tao wen`, `GP-公司`, `noobclaw/laura_app_1@app/panlio`)
**App Store Title (30/30)**: `Meal Planner & Grocery: Panlio`
**App Store Subtitle (29/30)**: `Recipe Importer & Pantry List`
**Brand / Display Name**: `Panlio`
**Bundle ID / Application ID**: `com.lauraco.panlio`
**Primary Locale**: `en-US` (Iron Rule 20) + 10 In-App Languages (`en`, `zh-Hant`, `zh-Hans`, `ja`, `ko`, `de`, `fr`, `es`, `pt-BR`, `it`) + 14-Language Store ASO + 175/175 Countries
**Privacy Policy**: `https://256btc.com/privacy/` (App Privacy: `Data Not Collected`; `$0/mo` zero self-hosted server)
**Apple Standard EULA**: `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`
**Battle Evidence**: `noobclaw/laura/research/round-14-codex-subscription-battle-pc1.md` (Score **78/100 Conditional GO**; Candidate B Pill Reminder rejected at 50/100)

---

## 1. Product Positioning & Zero-Hype Honesty Guardrails

Panlio is a **100% local-first, zero-account, zero-AI-slop Weekly Meal Planner, Recipe Importer & Traceable Smart Grocery List** engineered specifically to capture users fleeing:
- Predatory `$9.99/wk` (`$519/yr`) / `$39.99–$99.99/yr` quiz-bait "AI slop" meal planners (`Potto` 94.7% 1–3★, `NeatEat` 82.7% 1–3★, `Chow` 37.5% 1–3★), AND
- `Paprika Recipe Manager v4` users angered by the forced subscription switch & broken v3 migration, AND
- `Meal Planner & Grocery List` users frustrated by recipes not transferring/summing cleanly into grocery lists.

### Four Mandatory Honesty Red Lines (Hard Rules from Battle Audit)
1. **NEVER claim `"Import any recipe from any website"`**: Use honest 4-tier fallback: (1) Direct public URL `schema.org/Recipe` JSON-LD / Microdata fetch (8s timeout, clean error when Cloudflare/paywall blocks) → (2) Share / Clipboard URL or text paste → (3) Structured Recipe Text parser (`Ingredients` / `Directions`) → (4) Offline Cookbook Photo / Screenshot OCR (iOS `Vision` / Android on-device OCR) with side-by-side manual verification.
2. **NEVER silently convert across incompatible unit dimensions**: `250g flour + 1 cup flour` or `1/2 cup chopped onion + 1 medium onion` MUST NOT be silently guessed into a fake total! Use our **3-Level Traceable Merge Engine** (Level 1 Exact Same-Dimension Rational/Decimal Merge → Level 2 Grouped-Together Preserve Original Lines → Level 3 Opt-In User-Confirmed Estimate badged `Estimated`).
3. **NEVER claim `"Real supermarket prices"` or `"Guaranteed allergy-safe"`**:
   - Budget uses **3-State Honest Accounting**: `Within entered budget` / `Over entered budget` / `Budget incomplete (N unpriced items)` — NEVER show green "Under budget" when any grocery item has no confirmed package price!
   - Dietary & Allergen filtering uses **Deterministic 3-State Tagging**: `Excluded` / `Unknown (unmatched or OCR-unverified)` / `Matched`, with a **Strict Filter toggle** that hides `Unknown` items from quick suggestions. NEVER use copy like "Allergy-safe" or "Medically approved".
4. **NEVER claim `"Real-time live family cloud sync"`**: Honestly offer **1-Tap Shareable Aisle Shopping Card (1080×1350 PNG + formatted text)** and **`.mealpack` Revisioned Snapshot Import/Export** (shows snapshot timestamp, revision number, and diff preview — never silently overwrites newer lists!).

---

## 2. Complaint-to-Feature Traceability (`C-01`–`C-05`)

| Code | Verified 4-Country Pain (Battle Ledger) | Panlio Killer Feature | Free vs Pro |
|---|---|---|---|
| **C-01** | 23/293 (155/216 Potto+NeatEat): Bait-and-switch quiz → `$10/wk` or `$40/yr` hard paywall before seeing any value | **K-01 · Zero-Account 2-Tap Free Weekly Plan**: Zero login, zero onboarding quiz, zero startup paywall. Cold launch opens straight onto the **7-Day Culinary Strip** with `[ Try 3-Dinner Plan ]` & `[ Import My Recipes ]`. Tap 1 populates 3 real overlapping-ingredient dinners; Tap 2 builds the live merged grocery list! | Current 7-day plan, unlimited manual recipes, basic merged grocery list **100% Free Forever** |
| **C-02** | 33/293 (21 explicit `AI slop`, 12 import/migration failures incl. Paprika v3 loss) | **K-02 · Zero AI Slop + 4-Tier Real Importer & Paprika v3 Migration**: Ships with **36 curated, chef-tested, real structured starter recipes** (zero AI-generated recipes or fake AI food photos!) + URL JSON-LD/Microdata fetch + Recipe Text parser + Offline Vision/MLKit Cookbook Photo OCR + `.paprikarecipes` (ZIP of gzip JSON) & JSON/text bulk migrator with preview & lossless count report (`imported + skipped + failed == total`). | 36 starter recipes + unlimited manual + unlimited single-text paste + 5 URL/mo + 3 OCR/mo + first 10 of bulk migration Free; **Unlimited URL/OCR/Full Bulk Migration = Pro** |
| **C-03** | 23/293: `1/2 cup milk` + `500ml milk` not merged; `1 1/2` doubled becomes `1`; swapping a meal leaves stale grocery items | **K-03 · Traceable Rational-Math 3-Level Smart Grocery Engine**: Exact `Rational` numerator/denominator (`1 1/2 × 2 = 3`, zero floating-point drift!), Level 1 exact same-dimension merges (`250g + 0.5kg = 750g`, `1/2 US cup + 500ml = 618ml` with explicit US vs Metric cup setting), Level 2 same-ingredient grouping preserving original lines & recipe provenance pills, automatic full list rebuild on meal swap/scale! | Exact merge, provenance pills, aisle grouping, check-off **Free Forever**; **Auto Pantry Deduction, Pack-Size Ceil Optimizer, Multi-Store Splitting = Pro** |
| **C-04** | 33/293 (21 fake budget caps, 4 ignored kitchen equipment, 8 allergen misses) | **K-04 · Deterministic Equipment Filter, Strict Ingredient Exclusion & 3-State Pack-Ceiling Budget**: Filter recipes deterministically by owned appliances (Stovetop, Oven, Air Fryer, Microwave, Slow Cooker, Instant Pot, Blender, Grill) and excluded ingredients (with `Unknown` safety badge — free for all users!). Ceiling-pack budget math: `net = max(0, needed - confirmedPantry)`, `packs = ceil(net / packSize)`, `cost = Σ(packs × confirmedPrice)`, with `Within / Over / Incomplete` honest status! | Equipment & allergen filter + manual pantry & basic subtotal **Free**; **Cross-Week Auto Pantry Deduction + Ceiling-Pack Cost Optimizer + Hard Budget Warning Rules = Pro** |
| **C-05** | 4/293: Sharing shopping list & recipes within a household without paying for 2 accounts | **K-05 · Free Share Card (1080×1350) + Revisioned `.mealpack` Handoff**: Top-bar 1-tap `square.and.arrow.up` generates a crisp editorial grocery card PNG (1080×1350) or structured text list grouped by aisle, plus full `.mealpack` JSON backup/restore (always free!). Pro adds Household Zone Split (e.g., Produce / Butcher / Pantry shopper split) & `.mealpack` Diff Merge preview. | Share Card, Text List, `.mealpack` Full Backup/Restore **Free Forever**; **Multi-Store & Shopper Zone Split + Diff Merge = Pro** |

---

## 3. Monetization Architecture (Iron Rule 22 + Apple 3.1.2 Strict Compliance)

### Product IDs (Identical Concept on iOS StoreKit 2 & Android Google Play Billing)
- **Subscription Group (iOS)**: `Panlio Pro` (`com.lauraco.panlio.pro_group`)
  1. **Annual (Default Selected)**: `com.lauraco.panlio.pro.annual` — **`$19.99/year`** with **Native 7-Day Free Trial** (`FREE_TRIAL`, `ONE_WEEK` intro offer for eligible users; hide trial badge & change CTA to `Subscribe for <price>/year` when `isEligibleForIntroOffer == false`!).
  2. **Monthly**: `com.lauraco.panlio.pro.monthly` — **`$3.99/month`** (no trial).
- **Non-Consumable Lifetime Anchor**:
  3. **Lifetime**: `com.lauraco.panlio.pro.lifetime` — **`$49.99` one-time** (`No recurring charges`).

### Strictly Recurring Weekly Value in Pro (Avoiding 3.1.2 "One-Time Unlock" Rejection)
Pro powers the **ongoing weekly household loop**:
1. **Multi-Week Planning (up to 12 weeks ahead)** & **Reusable Weekly Plan Templates** (save & duplicate favorite weeks with 1-tap list rebuild).
2. **Cross-Week Auto Pantry Deduction & Package-Size Cost Optimizer** (tracks confirmed pantry lots week over week and rounds net grocery needs up to purchasable packs).
3. **Unlimited URL Recipe Importer, Cookbook/Screenshot OCR & Full Bulk Paprika/Text Migration**.
4. **Multi-Store Grouping, Household Shopper Zone Split & `.mealpack` Diff Merge**.

### Ironclad Free-Tier & Post-Expiry Rules
- **NO** forced paywall on launch, **NO** quiz-before-paywall, **NO** hardcoded price strings anywhere in source code (`Audit.ps1` rejects `$19.99` / `$3.99` / `$49.99` literals in UI code — ALWAYS render live `Product.displayPrice` / Play Billing `formattedPrice`!).
- Failed imports, duplicates, and import previews **NEVER** consume monthly free quotas (`5 URL/mo`, `3 OCR/mo`).
- When a trial or subscription expires: **100% of user-created/imported recipes, existing weekly plans, active grocery checklists, and `.mealpack` backup/export remain permanently readable & usable**; only creating new Pro actions (e.g., week +2, template save, auto pantry deduction, unlimited import) opens the Paywall!
- **Every locked gate opens the full 3.1.2 Paywall** (NEVER direct-purchase without Paywall!).

### Mandatory Apple Guideline 3.1.2 Paywall Disclosures (Verified by Automated Tests!)
The Paywall screen MUST display simultaneously (localized in all 10 languages):
1. Title (`Panlio Pro`) & trigger-aware subtitle (e.g., `"Plan ahead. Import more recipes. Reuse your pantry every week."`).
2. All 3 options with **store-fetched live localized prices**, subscription period (`per year` / `per month` / `once`), **prominent full annual price** (NOT tiny annual price overshadowed by fake `$1.67/mo`!), and `7 days free, then <annualPrice>/year` (ONLY when eligible).
3. Clear primary CTA (`Start 7-Day Free Trial` when Annual + eligible; `Subscribe` / `Unlock Lifetime` otherwise) + secondary `Continue Free` button.
4. Full auto-renewal legal disclosure: *"Payment will be charged to your Apple ID account at confirmation of purchase (or after the 7-day free trial ends, if eligible). Subscription automatically renews unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in App Store Account Settings. Lifetime is a one-time purchase with no recurring charges."*
5. Active links & controls: **`Restore Purchases`**, **`Manage Subscription`** (`AppStore.showManageSubscriptions` on iOS / Play Subscriptions intent on Android), **`Privacy Policy`** (`https://256btc.com/privacy/`), and **`Terms of Use (EULA)`** (`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`).
6. Double-purchase guard notice if a user already has an active subscription when viewing Lifetime.

---

## 4. Core Information Architecture & Unique Culinary UI (Zero Template Clones)

### 4-Tab Culinary Workspace + Top Action Bar
- **Top Action Bar (visible on root tabs)**:
  - Left: Editorial brand title (`Panlio`) + active week selector pill (`This Week` / `Next Week` 🔒 Pro)
  - Right: Direct **Share (`square.and.arrow.up`)** button (Iron Rule 10) + Direct **Settings Gear (`gearshape`)** button (Iron Rule 7)
- **Tab 1 · `Plan` (Default Cold-Start Screen — 7-Day Culinary Strip)**:
  - Horizontal 7-day date strip (Mon–Sun) with dot indicators for planned Breakfast / Lunch / Dinner slots.
  - **Custom `Canvas` Culinary Ledger Hero** (Iron Rule 5 real-data graphic): Live segmented progress ring (`Pantry Covered %` in Sage + `To Buy` in Terracotta) paired with the **3-State Honest Budget Bar** (`Within entered budget` / `Over entered budget` / `Budget incomplete · N unpriced`) and quick CTA `[ Build Grocery List ]`.
  - Cold-start empty state (<= 2 taps!): Editorial card `[ Try 3-Dinner Plan ]` (populates 3 real overlapping-ingredient chef recipes: *Lemon Garlic Roast Chicken*, *Mediterranean Chickpea Skillet*, *Roasted Tomato & Herb Pasta*) + `[ Import My Recipes ]`.
  - Active day meal cards with serving scaler (`1× / 2× / 4× / 6×` using exact rational math), quick **Swap Meal** (respecting Equipment & Excluded Ingredient deterministic filter!), and **Save / Reuse Week Template** (Pro).
- **Tab 2 · `List` (Traceable Smart Grocery List)**:
  - Sticky filter bar: `All Aisles` | `By Store` (Pro) | `Shopper Zones` (Pro) | `Pantry Deduction Toggle` (Pro preview shows `"N pantry items can be deducted"` for free users!).
  - Grouped by 14 canonical supermarket aisles (Produce, Meat & Seafood, Dairy & Eggs, Bakery, Pantry Staples, Grains & Pasta, Canned & Jarred, Spices & Herbs, Oils & Condiments, Frozen, Baking, Beverages, Household, Other).
  - Each grocery row displays:
    - Checkbox + Canonical Ingredient Name + **Merged Exact Rational Quantity** (or stacked Level 2 lines if cross-dimension, e.g., `1 medium onion` + `½ cup chopped onion` — NEVER silently mashed!)
    - Expandable **Source Provenance Pills** (shows exact recipe titles + verbatim original lines!)
    - Optional Level 3 **`Estimate`** opt-in chip (when user confirms a density/weight conversion, clearly badged `Estimated` and undoable)
    - Confirmed Pack Price / `Unpriced` ochre chip (tap to enter pack size & price, updating the 3-State Budget immediately!).
- **Tab 3 · `Recipes` (Your Real Recipe Box + 4-Tier Importer)**:
  - Search bar + **Equipment Filter** chips (`Stovetop`, `Oven`, `Air Fryer`, `Microwave`, `Slow Cooker`, `One-Pot`) + **Excluded Ingredients** deterministic filter pill + `Strict Mode (hide Unknown)` toggle (FREE!).
  - Prominent **`+ Import`** action sheet with 5 real paths:
    1. **Import from Web URL** (fetches public HTML, extracts `schema.org/Recipe` JSON-LD / Microdata, 8s timeout, clean error + fallback prompt on Cloudflare/paywall)
    2. **Paste Recipe Text** (parses Title, Servings, Ingredients, Directions with side-by-side preview)
    3. **Scan Cookbook / Screenshot (OCR)** (iOS `Vision` `VNRecognizeTextRequest` / Android on-device OCR; displays photo & editable parsed fields before save — NEVER silently saves empty recipes!)
    4. **Import Paprika `.paprikarecipes` / `.mealpack` / JSON** (real ZIP + GZIP JSON parser; shows exact preview of first 10 recipes + total count; Free imports 10, Pro unlocks full batch!)
    5. **Create Recipe Manually** (unlimited free!)
  - Ships with **36 curated, authentic, real-cooking starter recipes** bundled as a shared UTF-8 JSON resource (`shared/starter_recipes.json`) used identically by BOTH iOS and Android!
- **Tab 4 · `Pantry` (Confirmed Kitchen Inventory & Package Costs)**:
  - Track confirmed on-hand ingredients (`name`, `confirmedQty`, `unit`, `confirmedDate`, `packSize`, `packPrice`).
  - Only **Confirmed** pantry items participate in Pro Auto Pantry Deduction (unconfirmed items are clearly marked so users never run out of staples unexpectedly).
  - Quick `"Mark Purchased → Add Surplus to Pantry"` flow when shopping list pack rounding leaves surplus!
- **Settings Sheet (Opened via Top-Right Gear — Iron Rule 7)**:
  1. **Panlio Pro Status / Upgrade Card** (shows active Annual / Monthly / Lifetime status or opens 3.1.2 Paywall)
  2. **Row 1: App Language** (10-language instant in-app switcher — NO jump to iOS Settings!)
  3. **Row 2: Privacy Policy** (`https://256btc.com/privacy/`) + **Terms of Use (EULA)** (`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`)
  4. **Unit System Preference**: `US Customary (236.588 ml cup)` vs `Metric (250 ml cup)` (explicitly solves AU/GB vs US cup math!)
  5. **Kitchen Equipment & Excluded Ingredients** profile (deterministically applied across Plan & Recipes)
  6. **Restore Purchases** & **Manage Subscription**
  7. **Backup & Restore `.mealpack`** (100% Free Forever!)
  8. **Rate Panlio** (permanent store write-review link; plus Iron Rule 13 in-app review prompt ONLY after completing 2nd real grocery list or 1st real import, ≥30 days cooldown, never on error/paywall/first 5 mins — iOS 2-step card; Android system In-App Review only!).

---

## 5. Shared Cross-Platform Domain Architecture & Test Vectors

Both iOS (`apps/panlio/ios/Panlio/`) and Android (`apps/panlio/android/app/src/main/java/com/lauraco/panlio/`) MUST implement identical deterministic domain engines verified against the SAME shared JSON fixtures in `apps/panlio/shared/`:
1. `shared/starter_recipes.json`: **36 real, authentic, non-AI-slop starter recipes** across Breakfast, Lunch, Dinner, Quick 20-Min, Budget Staples, and Batch Prep, each with verified real ingredients, exact steps, realistic prep/cook minutes, required `equipment` tags, canonical `allergenTags`, and `servings`.
2. `shared/ingredient_catalog.json`: **500+ canonical ingredients**, 14 aisles, 150+ unit aliases (singular/plural/abbreviations/Unicode fractions `¼ ½ ¾ ⅓ ⅔ ⅛`), and optional density presets (ONLY used in opt-in Level 3 `Estimated` mode!).
3. `shared/merge_test_vectors.json`: Shared deterministic test fixture (cross-dimension non-merge assertions, US vs Metric cup assertions, rational fraction scaling `1 1/2 × 2 = 3`, pantry deduction & pack-ceiling budget 3-state assertions, equipment + strict allergen filter assertions, Paprika JSON + JSON-LD HTML parsing fixtures).

### Dual-Platform Native Stack
- **iOS (`apps/panlio/ios`)**: SwiftUI (`iOS 17.0+`, `TARGETED_DEVICE_FAMILY: "1"` in BOTH top-level and target `project.yml`, `SWIFT_VERSION: "5.9"` / `"5.0"` mode), SwiftData / JSON atomic store, `URLSession`, `Vision` OCR, `Compression` / `zlib` `.paprikarecipes` ZIP+GZIP parser, **StoreKit 2** (`Product.products`, `Transaction.currentEntitlements`, `Transaction.updates`, `AppStore.sync()`, `AppStore.showManageSubscriptions`, `.storekit` test config excluded from target sources!), `UIGraphicsImageRenderer` for `1080×1350` Share Card, `Localizable.strings` + `InfoPlist.strings` (10 locales), `PrivacyInfo.xcprivacy`.
- **Android (`apps/panlio/android`)**: Kotlin + Jetpack Compose + Material 3 (`compileSdk 36`, `targetSdk 36`, `minSdk 26`), SQLite/JSON atomic persistence, `HttpURLConnection` URL importer, on-device OCR (ML Kit Text Recognition bundled OR clean CameraX/bitmap text extractor with zero cloud call — note: bundled `com.google.mlkit:text-recognition:16.0.1` is 100% on-device offline!), `java.util.zip.ZipInputStream` + `GZIPInputStream` for `.paprikarecipes`, **Google Play Billing v7** (`BillingClient` supporting `SUBS` Annual/Monthly + `INAPP` Lifetime + `acknowledgePurchase` + `queryPurchasesAsync`), `Canvas` `1080×1350` Share Card via `FileProvider`, 10-locale `strings.xml`.
  - Allowed Android Permissions ONLY: `com.android.vending.BILLING`, `android.permission.INTERNET` (for user-initiated recipe URL import & Play Billing), `android.permission.CAMERA` (runtime-requested only when user taps Scan Cookbook). Explicitly strip any transitive `AD_ID`, `ACCESS_NETWORK_STATE` (if unused), or location permissions!
