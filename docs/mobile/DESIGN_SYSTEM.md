# Quirewise Android - Ink and Paper Mobile Design System

Derived directly from `apps/desktop/ui/src/lib/design/tokens.css` and `docs/design/ui-theme.md`, tuned natively for Material 3 touch ergonomics on phones, foldables, and tablets.

## 1. Color Tokens

| Token | Light Theme | Dark Theme | Role |
| --- | --- | --- | --- |
| `bg` | `#F7F8FA` | `#16191C` | App scaffold canvas |
| `surface` | `#FEFEFE` | `#1D2125` | Cards, bottom sheets, app bar |
| `surface2` | `#EFF1F4` | `#252A2F` | Secondary wells, chips, list containers |
| `border` | `#DFE2E8` | `#363C43` | 1 px hairline editorial dividers |
| `controlBorder` | `#818795` | `#6F7882` | Outlined controls (>= 3:1 contrast) |
| `text` | `#20232C` | `#E6E3DD` | Primary ink typography |
| `textMuted` | `#555D6B` | `#A3A7AD` | Captions, metadata |
| `accent` | `#B71F37` | `#FF8999` | Primary CTA, active brand, highlights |
| `accentSurface` | `#FFF6F7` | `#2A1C22` | Accent card / selected chip fill |
| `onAccent` | `#FEFEFE` | `#271116` | High-contrast label on accent |
| `selection` | `#FAE7EA` | `#3D242C` | Selected page / tool state |
| `success` | `#2E6B3F` | `#7BBF8E` | Verified output / valid signature |
| `warning` | `#8A5A00` | `#E0B160` | Optional dependency / caution |
| `danger` | `#A82135` | `#E58A80` | Errors, destructive confirmation |
| `paper` / `ink` | `#FDFDFC` / `#111827` | `#FDFDFC` / `#111827` | Rendered document paper stage |

## 2. Geometry, Motion, and Typography Rules

- **Zero Decorative Clutter**: Zero drop shadows (`elevation = 0`), zero blur/glassmorphism, zero gradients. Hierarchy comes from 1 px borders (`1.0` logical dp hairline) and crisp surface contrast steps.
- **Sharp Paper Radii**: Controls `4.0 dp` (or `2.0 dp` crisp checkboxes/tags), Cards/Panels `6.0 dp`, Document page thumbnails `0.0 dp` sharp corners.
- **Typography**: Clean editorial sans hierarchy (display titles `-0.025` tracking, bold section headers) paired with tabular monospace numbers for page counts, byte sizes, DPI, and progress fractions (`fontFeatureSettings: ['tnum']`).
- **Motion**: `120 ms` (fast toggle) and `160 ms` (panel/page transition) `Curves.easeOutCubic`, respecting `MediaQuery.disableAnimationsOf(context)`.
- **Touch & Responsive Targets**: Minimum `48 x 48 dp` interactive hit targets; responsive breakpoints:
  - Compact `< 600 dp`: Bottom navigation bar (`Home`, `Tools`, `Documents`, `Jobs` / `Settings` via overflow or 4-tab bar with Settings in top bar).
  - Medium `600 - 839 dp` (Foldables / Small Tablets): Navigation Rail + 2-column split tool/preview.
  - Expanded `>= 840 dp` (Tablets Landscape): Extended Navigation Rail + dual-pane workspace & properties drawer.
