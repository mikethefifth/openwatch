# OpenWatch design system

A small, explicit spec for the iPhone app, its Home/Lock Screen widgets and
the Live Activity. It exists so new surfaces (session view, notifications,
CarPlay) have rules to follow instead of adjectives.

Apple's Human Interface Guidelines are the base; the spacing rhythm and token
naming borrow from Microsoft Fluent 2, Atlassian Design System and IBM Carbon
(4/8pt scales, no mixed spacing scales). Material 3's adaptive layout idea
applies to the widget families: each size shows the same state at a different
density rather than a different screen.

Tokens live in `PhoneShared/OpenWatchDesign.swift` (`OWSpace`, `OWRadius`,
`OWColor`, `OWType`). The phone app re-exports the same colours through
`OCPhone` in `App/Theme.swift`.

## Spacing

One 4pt scale. Never use 5, 6, 7, 10 or 14 as a gap, padding or inset.

| Token | Value | Use |
| --- | --- | --- |
| `xs` | 4 | Icon-to-label gap, bar height (with `sm`+) |
| `sm` | 8 | Rows inside a compact list, progress bar height |
| `md` | 12 | Gaps between related elements, widget stack spacing |
| `lg` | 16 | Card padding, screen horizontal padding, widget content inset |
| `xl` | 20 | Screen edge padding (phone), Live Activity vertical padding |
| `xxl` | 24 | Gaps between cards |
| `xxxl` | 32 | Section breaks |

## Radii

| Token | Value | Use |
| --- | --- | --- |
| `sm` | 8 | Buttons, fields, segmented controls |
| `md` | 12 | Small chips, icon tiles |
| `lg` | 16 | Nested cards |
| `xl` | 20 | Top-level cards (`phoneCard()`) |

## Type

Everything is set in system type: SF Pro (mapped to system text styles so the
phone app follows Dynamic Type), SF Rounded for numbers and headlines, SF Mono
for labels. No fonts are bundled. Widgets and Live Activities use six sizes
only:

| Role | Size / weight | Use |
| --- | --- | --- |
| `display` | 30 bold rounded | Hero metric in a small widget |
| `metric` | 24 bold rounded | Headline count, medium-widget figure |
| `title` | 17 semibold rounded | Card title |
| `body` | 15 semibold | Row title, gauge percentage |
| `footnote` | 13 regular | Secondary line, row detail |
| `caption` | 12 regular/medium | Metadata, timestamps |

Plus one decorative label: **10pt semibold monospaced, uppercase, 1.2
tracking** for section headers (`OPENWATCH`, `LIVE ACTIVITY`, `TOKEN PASS`).
Nothing smaller than 12pt carries information a person has to read.

The phone app calls `OCPhone.body(size, weight)` and `OCPhone.mono(size, weight)`
in `App/Theme.swift`; the requested size is mapped to the nearest system text
style (11 caption2 · 12 caption · 13 footnote · 15 subheadline · 16 callout ·
17 headline · 20 title3 · 28 title) so every label scales with Dynamic Type.
`OCPhone.mono` is SF Mono, used for addresses, keys and uppercase labels.

## Colour

Semantic roles, not sandwiches of literal colours:

| Role | Value | Meaning |
| --- | --- | --- |
| `canvas` | `#121212` | Screen and widget background |
| `surface` | `#1C1C1C` | Cards |
| `textPrimary` | `#F2F2F2` | Headlines, titles |
| `bodyText` | `#D9D9D9` | Assistant prose in the phone chat view |
| `textSecondary` | `#9E9E9E` | Supporting copy |
| `textTertiary` | `#6B6B6B` | Timestamps, labels that sit back |
| `userBubble` | `#282727` | User prompt bubble (neutral, not accent-coloured) |
| `accent` | user's accent (default `#FAB283`) | Brand, "needs you" |
| `success` | `#8FD99A` | Working, healthy usage |
| `warning` | `#F5C542` | Usage at 70%+ |
| `danger` | `#FF736B` | Failures, usage at 90%+ |
| `track` | white 12% | Empty progress track |

Status colour is never the only signal: needs-you rows differ by icon and
text as well, so colour-blind users and monochrome Lock Screen widgets still
read them.

## Icon

The app mark is two overlapping rings — accent and success — whose
intersection forms a leaf, with two smaller leaves on the stem. It is drawn
from circular geometry only: `scripts/make-icon.swift` renders the iPhone and
Watch app icons, and `OpenWatchMark` draws the same mark in-app on dark
surfaces. The mark stays inside the circular Watch icon mask. No terminal
prompt glyph and no wordmark inside the icon.

## Widgets (HIG)

- **Glanceable:** a widget answers one question. Sessions: "does anything
  need me / what is running". Token Pass: "how much of the 5-hour window and
  monthly allowance is left".
- **No network, no secrets:** widgets render the app-group cache the phone
  writes after a refresh. Pairing tokens and the Vercel key never enter the
  app group.
- **Same state, different density:**
  - small: headline + one item
  - medium: headline column + up to three rows
  - Lock Screen circular: icon + count only
  - Lock Screen rectangular: label, headline, one line
  - inline: one phrase
- **Token Pass uses two concentric activity rings** (`TokenPassRings`): outer ring
  = monthly allowance used, inner ring = 5-hour window used, each coloured by
  `OWColor.meter` at its own thresholds. The centre figure is the tighter
  cadence (the 5-hour window); Token Pass Plus has no window so it shows one
  monthly ring. Lock Screen circular draws the same two rings in accent
  hierarchy; rectangular and inline show both numbers as text.
- **Content margins** use the system default; in-widget spacing uses `OWSpace`.
- **Deep links:** every widget should open the thing it describes. (Session
  deep links land once the phone has a session screen.)

## Live Activity

- One activity. It starts when something is working or waiting. When
  everything finishes it switches to the "All clear" state and lingers for 15
  minutes (`LiveActivityController.clearLinger`) so there is time to notice
  the result, then ends itself; a new run inside that window resumes the same
  activity. Disabling the setting, unpairing or losing the server ends it
  immediately.
- **Quiet by default:** no wordmark, no "updated N ago" footer, no icon chips,
  no status dots. A status kicker (state icon + `NEEDS YOU` / `WORKING` /
  `ALL CLEAR` / `OFFLINE`), one headline, and the single most important item —
  plus a one-line "+N more" if there are others. Server name sits quietly
  top-right in tertiary. Rows use a small state glyph (hand / leaf), never
  a coloured dot.
- Lock Screen: kicker row, `.metric` rounded headline ("2 sessions need you",
  "1 session working", "All clear"), then the top need (title + request) with
  "+N more waiting" and a "N still working" footnote, or up to two working
  items separated by a hairline. No more than two items.
- Dynamic Island: compact = icon + count (count hidden when all clear);
  expanded = icon + headline, server name trailing, and one summary item in
  the bottom region; minimal = icon only.
- Watch Smart Stack: tinted glyph + headline + one detail line.
- Colour is state: accent for needs-you, success for working, secondary for
  clear, and the icon changes with the state too — colour is never the only
  signal.

## Accessibility

- Touch targets: 44×44pt minimum in the phone app; widget tap targets are the
  whole widget.
- Dynamic Type: phone copy uses system text styles via `OCPhone.body` and scales
  with the user's text size; widget text keeps `minimumScaleFactor` on
  headlines so long session titles do not clip.
- VoiceOver: widgets and the Live Activity should combine their rows into one
  readable label ("2 working, 1 needs you: bash npm run build").
- Motion: no decorative animation; progress bars and counts update in place.

## Review checklist

1. Every spacing value is on the 4pt scale.
2. Every font size comes from the type table (or is the 10pt label).
3. Colours are semantic tokens, not literals.
4. Status is conveyed by icon or text as well as colour.
5. The smallest text that carries information is at least 12pt.
6. A widget shows the same state as the app, read from the shared cache.
