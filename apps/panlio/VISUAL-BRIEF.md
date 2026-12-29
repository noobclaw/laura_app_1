# Panlio — Apple Design Award Visual & Industrial Design Brief (`VISUAL-BRIEF.md`)

**Iron Rule 5 & Iron Rule 17 Mandate**: ALL visual assets (Logo options, iOS Rounded Comparison Sheet, 4-Screen UI Mockup Sheet, and Store Screenshots) are rendered independently by **Codex** (`gpt-6.3-astra`), then strictly pixel-audited by **Gemini** (`read_file`) before acceptance.

## 1. Visual Identity & Color System (100% Distinct from All 34 Existing Apps)
- **Aesthetic Anchor**: Warm Nordic Culinary Atelier × Teenage Engineering × Craft / Things 3 tactile minimalism.
- **Light Surface (Primary)**: Warm Ceramic Linen `#FAF6F0`, Elevated Card `#FFFFFF` with subtle `#E8DFD3` 1px ceramic hairline, Recessed Trough `#F1E8DC`.
- **Dark Surface (Dark Mode)**: Cast-Iron Espresso `#181512`, Elevated Stone `#24201B`, Hairline `#352F28`.
- **Signature Brand Accent**: **Glazed Terracotta Saffron `#D64E2A`** (Deep Fired `#B53B1C` shadow, Warm Highlight `#F28A68`).
- **Secondary Semantic Accents**:
  - **Fresh Sage Herb `#2D6E4E`** — Verified Pantry Stock / Checked Aisle Items / `Within Entered Budget`.
  - **Honey Ochre `#D69422`** — Transparent `"Estimated"` / `"Unpriced Items · Budget Incomplete"` pills (NEVER green when unpriced!).
  - **Deep Slate Ink `#1F1B18`** — High-contrast editorial typography (`Inter` / system rounded display for CJK).

## 2. App Icon Brief — 3 Solid 3D Sculptural Options (ZERO Line Art!)
**HARD REJECTION LIST (Instant Fail if ANY appears)**:
- ZERO flat 2D vector icons or outlines/line-art strokes!
- ZERO paper/notepad/checklist/receipt/folded-document clipart!
- ZERO horizontal "text bar" lines representing list items!
- ZERO letters, numbers, or garish neon/gold AI gloss!

**MANDATORY QUALITY STANDARD**:
- Single unmistakable **solid 3D sculptural culinary object** filling **58%–68%** of the `1024×1024` opaque RGB canvas (no alpha!).
- Authentic physical PBR material response: satin-glazed stoneware ceramic, brushed anodized brass/stone, crisp 3D bevels/chamfers, soft studio top-left key light, specular rim highlights, and realistic ambient occlusion (AO) contact shadow on a warm sculpted studio background.

### Render 3 Distinct Competing Options (`1024×1024` opaque RGB PNG each):
1. **`logo_option_a.png` — Ceramic Cocotte & Brass Lid Crown**:
   - Elevated architectural three-quarter view of a thick-walled **glazed terracotta ceramic Dutch oven / cocotte** resting on a warm alabaster-linen studio backdrop (`#FBF6EE` → `#EFE2CF`), topped with a stepped concentric ceramic lid, a machined **satin brushed-brass knob**, and a single smooth matte-ceramic **sage herb leaf** nestled cleanly beside the knob. Ultra-tactile, unmistakable home-cooking warmth, zero clutter.
2. **`logo_option_b.png` — Modular Porcelain Pantry Bento**:
   - Overhead sculptural isometric-bevel composition of a **rounded warm travertine stone culinary tray** holding **three interlocking thick glazed ceramic blocks** (Terracotta Saffron main block, Fresh Sage Herb quarter block, Warm Honey-Cream ceramic bowl recess) subtly echoing meal planning + grocery organization in pure geometric industrial sculpture (inspired by Teenage Engineering / Things 3). Deep chamfered highlights, soft contact shadows, ZERO lines or text bars!
3. **`logo_option_c.png` — Stoneware Mortar & Nested Botanical Gem**:
   - Sculpted deep **matte charcoal-basalt stoneware bowl/mortar** with a luminous glazed **terracotta interior rim**, cradling two smooth solid 3D ceramic forms (a satin terracotta culinary half-dome + a matte sage leaf-drop) against a soft sun-warmed cream studio gradient (`#F8F1E7` → `#EADCC8`). Bold silhouette recognizable down to 29px!

### Mandatory Audit Sheet:
- **`logo_comparison_sheet.png`** (`1800×1100`): Displays all 3 options side-by-side with iOS continuous-corner squircle masks at large (`320px`), medium (`120px`), AND tiny SpringBoard (`60px`) sizes over BOTH light wallpaper and dark wallpaper!

## 3. 4-Screen UI Mockup Brief (`ui_mockup_4screens.png`, `2400×1350`)
Render 4 realistic iPhone 16 Pro Max frames side-by-side showcasing Panlio's non-template culinary design:
1. **Screen 1 — `Plan` (7-Day Culinary Strip + Custom Canvas Ledger Hero)**:
   - Top bar (`Panlio`, `This Week`, Share icon, Gear icon).
   - 7-day horizontal strip (Mon–Sun) + Custom drawn segmented Ring (`62% Pantry Ready`) & honest **3-State Budget Bar** (`Known $42.50 · 2 unpriced · Incomplete` in Honey Ochre — NOT green!).
   - Active Monday–Wednesday real dinner cards (*Lemon Garlic Roast Chicken*, *Chickpea Skillet*, *Herb Tomato Pasta*) with serving pills (`4×`) and `[ Build Grocery List ]` terracotta pill CTA.
2. **Screen 2 — `List` (Traceable Smart Grocery List)**:
   - Grouped by Aisle (`Produce`, `Dairy & Eggs`, `Pantry Staples`).
   - Show our signature honesty proof right in the UI: `Onion` group showing TWO distinct unmerged sub-lines (`1 medium onion` + `½ cup chopped onion`) with recipe source pills (`Roast Chicken`, `Chickpea Skillet`) AND `Flour` cleanly merged `750 g` (`250g + 0.5kg`) + `Pantry: 300g on hand` Sage pill!
3. **Screen 3 — `Recipes` (4-Tier Real Importer & Deterministic Filters)**:
   - Equipment filter chips (`Stovetop`, `Oven`, `One-Pot`), `Exclude: Peanuts · Shellfish` with `Strict Mode` badge, plus a crisp bottom/inline import bar (`Web URL`, `Cookbook Scan OCR`, `Paprika v3`, `Paste Text`) and real typographic recipe cards (NO fake AI food photos!).
4. **Screen 4 — `Panlio Pro` (Apple 3.1.2-Compliant 3-Tier Subscription Paywall)**:
   - Clean culinary header (`Panlio Pro` — *"Plan ahead. Import more recipes. Reuse your pantry every week."*).
   - 3 clear pricing cards: **Annual `$19.99/year`** (selected terracotta border, `"7 days free, then $19.99/year"` — full annual price bold & prominent!), **Monthly `$3.99/month`**, **Lifetime `$49.99 once · No recurring charges`**.
   - Primary CTA `[ Start 7-Day Free Trial ]`, secondary `Continue Free`, full 24h auto-renewal disclosure text, and live footer links: `Restore Purchases · Manage Subscription · Privacy Policy · Terms of Use`.
