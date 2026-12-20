# BlindBid — Design Identity: "The Sealed Vault"

Semantic design system for BlindBid, authored following the taste-design
methodology of [google-labs-code/stitch-skills](https://github.com/google-labs-code/stitch-skills)
(single source of truth, anti-generic rules, precise values). This document is
the project's own visual identity — every screen must be derivable from it.

## Atmosphere

A procurement vault, not a casino. BlindBid feels like a sealed envelope
sliding into a steel slot: quiet, weighty, exact. Density 5 (daily-app
balanced), variance 7 (offset asymmetric), motion 4 (fluid CSS, restrained).
Confidence comes from precision — mono-spaced hashes, ruled lines, one seal
of color — never from glow or gradient.

## Color calibration

One accent only. Saturation below 80%. No purple/blue neon, no gradients,
never pure black.

| Name | Hex | Role |
|---|---|---|
| Vault Off-Black | `#101014` | Page background |
| Steel Panel | `#17171d` | Card / panel surface |
| Ruled Line | `#26262f` | Borders, dividers |
| Paper White | `#f2f0ea` | Primary text (warm, like envelope paper) |
| Ash | `#9b978c` | Secondary text |
| Seal Amber | `#e8a33d` | THE accent — seal, primary action, live status |
| Verdigris | `#4fae8b` | Success / revealed winner only |
| Wax Red | `#c2544a` | Errors only |

## Typography

- Display: **Outfit**, track-tight (-0.03em), hierarchy by weight + color.
- Body: Outfit, relaxed leading, max 65ch.
- Numbers, addresses, hashes, amounts: **JetBrains Mono**, always.
- Inter is banned. Serif is banned in this software UI.

## Layout principles

- Left-aligned, asymmetric: hero text occupies the left 7 columns of a
  12-column mental grid; the seal mark sits offset right.
- Sections are numbered ledger entries (01 Tender, 02 Sealed Bid,
  03 Finalize & Reveal) separated by ruled lines, not floating card soup.
- Tender facts render as a ledger table: label left in Ash, value right in
  mono. No 3-equal-card rows.
- Max width 1080px. Mobile (<768px): single column, no horizontal scroll,
  touch targets ≥44px, headline scales with clamp().

## Component behavior

- Primary button: Seal Amber fill, Vault text, 10px radius, tactile
  translateY(1px) on active. No glow, no shadow bloom.
- Secondary button: transparent, Ruled Line border, Paper text.
- Inputs: Steel Panel fill, Ruled Line border, amber focus ring (1px),
  label above in Ash small caps.
- Status line: left amber rule (3px), mono text — reads like a vault log.
- Result (winner): Verdigris left rule, mono amount large.
- Micro-motion: status dot pulses (opacity only); sections fade-rise on
  load with staggered delays; transform/opacity only, spring-like easing
  `cubic-bezier(0.22, 1, 0.36, 1)`.

## Signature elements

- **The Seal**: a circular amber wax-seal mark with an eye-slash glyph —
  "seen by no one". Used in header and favicon.
- **Redaction bars**: losing-bid amounts are shown as solid bars (████),
  never asterisks or fake numbers.
- **Proof strip**: real on-chain proof (contract, finalize tx, winner 650)
  in mono — evidence, not marketing metrics.

## Anti-patterns (never)

No emojis in UI. No Inter. No pure black. No neon/glow/gradient text.
No centered hero. No 3-column equal cards. No fabricated metrics or
statistics — only real chain data. No AI copy clichés ("seamless",
"unleash", "next-gen"). No filler scroll hints. No overlapping elements.

## Update 2026-12-20 — navbar + shader hero + CTA
References (web-design-references skill): navbar.gallery mechanism (brand left, links center, connect right, sticky blur bar), Scrolltide shaders mechanism (dependency-free shader hero, pauses off-screen — fragment shader written in-house, amber seal ring+slash glow over vault grain, pointer-reactive, reduced-motion static frame), cta.gallery mechanism (one conversion block before footer). Identity unchanged: Sealed Vault palette/type.
