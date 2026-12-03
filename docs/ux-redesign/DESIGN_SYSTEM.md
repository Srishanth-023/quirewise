# Ink & Paper Next - Cross-Platform Semantic Design System

**Platforms:** Windows Desktop (CSS Custom Properties in `tokens.css`) & Android Mobile (`ThemeExtension<InkPaperTokens>` in `ink_paper_theme.dart`)

---

## 1. Core Principles

- **Document-First Hierarchy:** Editorial typography, crisp hairline borders (`1px`), restrained radii (`2px-6px` Desktop, `4dp-10dp` Mobile), and zero gratuitous gradients, glassmorphism, glow effects, or decorative blobs.
- **Content Over Chrome:** Neutral paper/ink surfaces recede so the PDF page dominates.
- **Accessible by Default:** WCAG 2.2 AA contrast in Light, Dark, and Windows Forced-Colors / High-Contrast modes; `48dp` minimum touch targets on Android; visible `2px` focus rings on Desktop.

---

## 2. Canonical Semantic Token Mapping

| Semantic Role | Desktop CSS Token | Android `InkPaperTokens` Field | Light Value | Dark Value |
|---|---|---|---|---|
| App Canvas | `--bg` | `canvas` | `#F6F7F9` | `#14171A` |
| Primary Surface | `--surface` | `surface` | `#FFFFFF` | `#1C2024` |
| Raised Surface | `--surface-raised` | `surfaceRaised` | `#FFFFFF` | `#23282D` |
| Sunken Surface | `--surface-2` | `surfaceSunken` | `#ECEEF2` | `#101316` |
| Primary Text | `--text` | `textPrimary` | `#1B1F27` | `#E8E5DF` |
| Secondary Text | `--text-secondary` | `textSecondary` | `#3F4652` | `#C4C8CE` |
| Muted Text | `--text-muted` | `textMuted` | `#57606F` | `#969DA6` |
| Hairline Border | `--border` | `border` | `#DFE3E8` | `#323840` |
| Strong Border | `--border-strong` | `borderStrong` | `#AEB5C0` | `#4E5660` |
| Brand Accent (Ink Crimson) | `--accent` | `accent` | `#B71F37` | `#FF8999` |
| Accent Hover | `--accent-hover` | `accentHover` | `#97182C` | `#FFA5B1` |
| Accent Tint Surface | `--accent-surface` | `accentSurface` | `#FFF5F6` | `#2A1B21` |
| Selection Fill | `--selection` | `selection` | `#FAE7EA` | `#3D232B` |
| Focus Ring | `--focus` | `focus` | `#B71F37` | `#FF8999` |
| Success | `--success` | `success` | `#246A3B` | `#74C18A` |
| Warning | `--warning` | `warning` | `#8A5700` | `#E2B35B` |
| Error / Destructive | `--danger` | `danger` | `#B42318` | `#F08A80` |
| Info | `--info` | `info` | `#1D4ED8` | `#7CB3FF` |
| Local / Private State | `--local-badge` | `localState` | `#246A3B` | `#74C18A` |
| Paper Page Canvas | `--paper` | `paper` | `#FDFDFC` | `#FDFDFC` |

---

## 3. Typography, Spacing, Density & Motion

- **Fonts:** Desktop uses `IBM Plex Sans` + `IBM Plex Mono`; Android uses Material 3 scale with tabular figures (`fontFeatures: [FontFeature.tabularFigures()]`) for page counts, sizes, and timings.
- **Spacing Scale:** `2 / 4 / 8 / 12 / 16 / 24 / 32 / 48` (`--space-1`..`--space-8` on Desktop; `InkPaperSpacing` on Android).
- **Motion:**
  - Instant state feedback: `0ms-80ms`
  - Short control/selection transition: `120ms ease-out`
  - Panel/route transition: `160ms ease-out`
  - Reduced motion (`prefers-reduced-motion: reduce` / `MediaQuery.disableAnimations`): `0ms` spatial transitions.
