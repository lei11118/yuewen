# 跃文 Yuewen · Swiss International Design System (`Neue Grafik`)

## 1. Aesthetic Direction & Lineage
- **Movement**: Swiss International Typographic Style (*Internationaler Typografischer Stil* / *Neue Grafik*), synthesizing **Josef Müller-Brockmann**'s asymmetric mathematical grid, **Massimo Vignelli**'s structural hairline rules & color blocking, and **Dieter Rams / Braun**'s austere matte precision instrumentation.
- **Exception (Preserved Component)**: The dual-concentric **Arc Tool Palette** (`App/ArcToolPaletteView.swift` & `Features/Writing/ArcPaletteGeometry.swift`) preserves exact video geometry (`innerRadius = 90pt`, `outerRadius = 146pt`, `discDiameter = 38pt`) with zero drop shadows (`shadow(radius: 0)`).

## 2. Color Tokens (`App/YuewenTheme.swift`)
| Token | Light | Dark | Usage |
| :--- | :--- | :--- | :--- |
| `deskBackground` | `#F4F4F2` Matte Warm Stone | `#0A0A0B` Obsidian | Workspace field, EPUB / PDF reader ground |
| `paperSurface` | `#FFFFFF` Pure Paper | `#121214` Graphite | Masthead, sidebars, inspector drawer, form rows |
| `elevatedCard` | `#FFFFFF` Pure Paper | `#161618` Deep Charcoal | Active studio broadsheet, card stacks, floating windows |
| `primaryText` | `#0E0E10` Pitch Ink | `#F5F5F3` Paper White | Primary headings, body copy, `1pt–1.5pt` borders, primary controls |
| `secondaryText` | `#5E5E66` Neutral Slate | `#9898A0` Steel | Monospaced indices, metadata labels |
| `swissRed` | `#E10600` International Signal Red | `#FF3B30` | Active navigation underlines, active badges, live selection handles, FSRS `重来`, active toggles |
| `swissCobalt` | `#0047BB` Bauhaus Cobalt | `#4D8BFF` | Academic secondary badges, Pencil-touch indicators, FSRS `轻松` |
| `hairlineBorder` | `#D4D4D0` | `#2E2E32` | Structural grid hairlines & dividers |

## 3. Typography & Hierarchy
- **Display & Headings**: System Neo-Grotesk sans-serif (`SF Pro Display` / `PingFang SC`), `.black` weight, negative tracking (`-0.8pt` to `-1.2pt`) up to `36pt`.
- **Technical Indices & Metrics**: System `.monospaced` bold uppercase prefixes (`01 阅览`, `02 / ARCHIVE`, `03 / KNOWLEDGE`, `04 / MEMORY`, `PAGE 01 / 01`, tabular `03`).
- **Editorial Reading Surfaces**: Dedicated PDF canvas and EPUB body paragraphs (`SelectableEditorialTextView`) support user-toggleable serif/sans body typography for extended comfort.

## 4. Layout & Component Geometry
- **Zero-Radius Strictness**: Every button, masthead tab, document chip, segmented control, search field, occlusion box, index card, and floating window uses **`0pt` corner radius** with crisp `1pt`–`1.5pt` borders and **zero blur shadows**.
- **Masthead (`YuewenTopMasthead`)**: `44pt` Swiss top strip with inverted `跃 ■` mark, `01–04` numbered tabs with `3pt` `#E10600` underline, square mode toggles (`阅读 | 书写`), and `1.5pt solid #0E0E10` bottom rule.
- **Floating Windows (`FloatingResizableWindow`)**: Matte rectangular containers with a `1.5pt solid #0E0E10` frame, inverted `#0E0E10` header strip featuring an `8×8pt` `#E10600` square mark, freely draggable/resizable on screen, and crisp `ResizeCornerGrip` in lower-right.
- **Unified Primitives (`App/YuewenTheme.swift`)**: `SwissButtonStyle` (`.primary`, `.signal`, `.cobalt`, `.outline`, `.ghost`), `SwissSegmentedBar`, `SwissRule`, `YuewenPaperCard`, `YuewenBadge`, `YuewenEmptyState`.
