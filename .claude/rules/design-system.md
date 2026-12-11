---
paths:
  - "Packages/WavetileKit/Sources/DesignSystem/**"
  - "scripts/design-system.py"
  - "docs/design-system.html"
  - "Packages/WavetileKit/Sources/Features/**"
  - "scripts/grid-lint.py"
---

## Design system
`DesignSystem/` is the single source of truth for how the app looks; `docs/design-system.html` is its gallery, the reference for every token, icon and component.
- The gallery is generated, never hand-edited: `scripts/design-system.py` reads `Theme.swift` (palette, type, spacing, radius, artwork), `Motion.swift`, `Glyph.swift` with the `Icons.xcassets` SVGs, and `DesignSystem/Components`. It also scans the app's Swift files for each item's "Used in" list (file, line, code). Descriptions are the code's `///` doc comments, so document a token where it's defined.
- Changing the system: edit the token in code → run `scripts/design-system.py` → check the gallery (and the sim) → commit the code and the regenerated HTML together. `scripts/design-system.py --check` exits 1 if the page is stale.
- Views read tokens via `@Environment(\.theme)` (widgets: `Theme.dark`); don't add literal sizes, spacing, radii or hex colors to views. Type sizes live only in `Theme.Typography.scale`; the theme's fonts reference it. A new value goes into `Theme` first, with a doc comment.
- An item showing "No direct references found" is unused (or used in a way the scan doesn't match); confirm with the build before deleting it. `grid.head`, `section` and `tail` are read through `headSpace`, `sectionSpace` and `tailSpace`.

## Grid (`Theme.Grid`, `DesignSystem/Grid.swift`)
After Müller-Brockmann's *Grid Systems in Graphic Design* (notes: `~/projects/grid-systems.md`).
- **Vertical:** one 20pt module (a line of 14 or 16pt text) and a 4pt sub-unit. Space inside a component is whole sub-units (`spacing.xs/sm/md/lg` = 4/8/12/16); space between blocks, shelves and sections is whole modules (`grid.lines(n)`, `headSpace` 20, `sectionSpace` 40, `tailSpace` 60). No half-steps. The tail is deeper than the head; side margins stay symmetric (`screenInset` 20).
- **Type:** set text with `.textStyle(.x)`, never a bare `.font(theme.typography.x)`: it adds the style's line height (`Typography.lineHeights`, all multiples of 4: 12/16, 14/20, 16/20, 18/24, 20/24, 22/28, 36/40). Running text (descriptions, show notes, transcripts, bios) uses `.reading` (16/24) or `.readingLead` (20/28) plus `.readingMeasure()` (about 66 characters). Stacked lines in a block get `spacing: 0`; the line heights carry the space. A section title is followed by `spacing.lg`, so title and gap make two modules.
- **Columns:** content width (screen − 2 × `screenInset`) in 14 columns with one 12pt `gutter` for every horizontal gap. Covers come in formats that span whole columns: `smallCover` 2 (row thumbnails), `mediumCover` 4 (Recently Played, 3½ on screen), `largeCover` 6 (titled shelves), `halfCover` 7 (2-up grids via `grid.coverColumns(grid.halfCover)`), `spotlightCover` 10 (show and episode art). Size them with `.gridSpan(_:square:)`; never a fixed width. Grids with captions use the gutter as row spacing (the caption block sits in the tile); artwork-only grids keep equal gaps.
- **Images beside text:** in an `HStack(alignment: .firstTextBaseline)`, `.capAligned(to: style)` puts the image's top on the first line's cap height.
- **No rules:** rows, lists and sections are separated by space and alignment alone, never a divider or hairline. Hide system separators on every list row (`.listRowSeparator(.hidden)`, set in `SettingsForm` for forms). `Divider()` only separates groups inside a menu.
- **Tinted cards:** the card spans the content width; its text is inset `spacing.lg` inside it. Full-bleed is for the monumental moments only (album/artist/playlist heroes, Now Playing art).
- **Checking:** `-gridOverlay` (debug) draws the columns and module lines over the app and Now Playing. `scripts/grid-lint.py` flags literal sizes and spacing in `Features/` (exit 1); a line that must keep a number (it matches something the system draws, or is an optical nudge) ends with `// grid-lint: allow (reason)`.
