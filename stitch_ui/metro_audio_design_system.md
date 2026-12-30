---
name: "Metro Audio"
description: "Windows 8 / Metro UI flat tile design system for a spatial compass audio player."
---

## Overview

Metro Audio is a cross-platform tiled audio player built around a spatial 2D compass metaphor: **Now Playing** sits at the center hub, with **Queue & Playlists** (North), **Library** (West), **Equalizer & Settings** (East), and **Search & Explorer** (South) surrounding it. The visual language is strict **Windows 8 / Metro UI (Modern UI)** — flat geometry, sharp 90-degree corners, zero shadows or gradients, crisp typographic hierarchy, and large tactile tile targets.

## Colors

Contrast-driven flat surfaces anchor the tile grid. In **Dark Theme** (default for OLED clarity), pure `#000000` canvas frames `#1D1D1D` tiles with `#1BA1E2` Metro Cyan accents. In **Light Theme**, `#F3F3F3` canvas frames `#E6E6E6` tiles with `#0078D7` Metro Blue accents.

```yaml
colors:
  danger: "#E81123"
  on-danger: "#FFFFFF"
  success: "#107C10"
  on-success: "#FFFFFF"
  light:
    primary: "#0078D7"
    on-primary: "#060606"
    surface: "#F3F3F3"
    on-surface: "#000000"
    surface-variant: "#E6E6E6"
    surface-hover: "#D9D9D9"
    on-surface-variant: "#595959"
    outline: "#CCCCCC"
  dark:
    primary: "#1BA1E2"
    on-primary: "#000000"
    surface: "#000000"
    on-surface: "#FFFFFF"
    surface-variant: "#1D1D1D"
    surface-hover: "#2D2D2D"
    on-surface-variant: "#A0A0A0"
    outline: "#333333"
```

## Typography

Clean sans-serif typography inspired by **Segoe UI**, implemented with **Inter** (Light `300` for large Metro section headers, Regular `400` and Medium `500` for tile titles and metadata) and **Source Code Pro** for timecodes and audio format readouts.

```yaml
typography:
  display-lg:
    fontFamily: "Inter"
    fontSize: 48px
    fontWeight: 300
    lineHeight: 54px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Inter"
    fontSize: 32px
    fontWeight: 300
    lineHeight: 38px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Inter"
    fontSize: 36px
    fontWeight: 300
    lineHeight: 42px
    letterSpacing: -0.5px
  headline-lg-mobile:
    fontFamily: "Inter"
    fontSize: 28px
    fontWeight: 300
    lineHeight: 34px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Inter"
    fontSize: 24px
    fontWeight: 400
    lineHeight: 30px
    letterSpacing: -0.2px
  title-md:
    fontFamily: "Inter"
    fontSize: 16px
    fontWeight: 500
    lineHeight: 22px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Inter"
    fontSize: 14px
    fontWeight: 500
    lineHeight: 20px
    letterSpacing: 0.1px
  body-md:
    fontFamily: "Inter"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-sm:
    fontFamily: "Inter"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0.2px
  mono-sm:
    fontFamily: "Source Code Pro"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0px
```

## Layout & Spacing

Every screen is built on a modular **Tile Grid** with base unit `u`. Tiles snap to `1u × 1u` (small action/control), `2u × 2u` (album/playlist card), `4u × 2u` (wide track/equalizer/search tile), and `4u × 4u` (hero Now Playing cover), separated by crisp `4px` or `8px` gutters. Desktop expands horizontally; mobile reflows into a 4-module-wide vertical column.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 16px
  gutter-lg: 24px
  gutter-xl: 32px
  page-margin: 32px
```

## Elevation & Depth

Strictly **flat design**: zero drop shadows, zero blur/glassmorphism, and zero decorative gradients. Hierarchy is communicated exclusively through tonal surface contrast (`surface` vs `surface-variant` vs `surface-hover`), accent color fills (`primary`), and crisp typographic scale. During drag-and-drop, a subtle `scale(0.96)` tile tilt indicates active capture.

## Shapes

Sharp, architectural **90-degree corners** (`0px`) define every tile, button, and progress bar, with an optional `2px` micro-radius for fine-grained sliders or indicators.

```yaml
rounded:
  none: 0px
  DEFAULT: 0px
  sm: 2px
```

## Motion & Micro-interaction

Interactions are immediate and physical, echoing Windows 8 Metro and Gio UI spring physics. Pressing a tile triggers a crisp `100ms` tilt (`scale(0.96)`), while spatial compass transitions between cardinal screens decelerate smoothly over `250ms`.

```yaml
motion:
  tile-tilt:
    duration: 100ms
    delay: 0ms
    timingFunction: ease-out
  compass-pan:
    duration: 250ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  drop-zone-reveal:
    duration: 180ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
```

## Voice & Content Strategy

Copy is direct, concise, and functional, written in **Russian** with sentence-case headings and lowercase/sentence-case Metro section titles (`сейчас играет`, `очередь`, `медиатека`, `эквалайзер`, `поиск`). Track durations and technical audio specs (`FLAC 24-bit / 96 kHz`) use `tabular-nums` monospace formatting.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`

## Do's and Don'ts

- **Do** keep all tiles strictly rectangular (`rounded-none`), flat, and separated by uniform `4px` or `8px` gutters.
- **Do** use large Light-weight (`300`) typography for cardinal screen headers and clear contrast between `#000000` canvas and `#1D1D1D` tile surfaces.
- **Don't** add drop shadows, `backdrop-blur`, rounded pill buttons, or decorative gradients.
