# Dual XY

Move two pairs of MIDI CCs independently or link them to one finger. Drag right to increase X and up to increase Y.

## Use

**Momentary** — Drag one finger to move Control A (cyan). Keep holding Control A and drag a second finger to move Control B (amber). Lift the second finger to reset Control B, or lift the first to reset both. To play Control B alone, keep Control A in the bottom-left corner; small movements there still send zero.

**Link** — Bring the Controls close together. In Momentary they link immediately; in Latch, lift either finger while they’re close. Use the pink linked Control at Control A’s position to move both CC pairs together.

**Latch** — Hold both Controls and double-tap with a third finger. For the linked Control, hold it and double-tap with a second finger. A white border means you can lift your fingers and leave the Controls in place. To move one again, touch down near it and drag.

To exit Latch, double-tap the same empty spot away from both Controls. Any Control you’re holding stays under your finger; the rest return to zero.

## Configure

Include only the settings you want to change in your [configuration](../../README.md#configurations). See [defaults.json](defaults.json) for the full configuration.

**MIDI** — Set `channel` (1–16) or `cc` (0–127) for each axis: `a.x`, `a.y`, `b.x`, or `b.y`.

**Colors** — Set `a.color`, `b.color`, or `l.color` to a hex color (`#RRGGBB`) for Control A, Control B, or the linked Control.

**Proximity** — Increase `proximityRadius` to pick up or link Controls from farther away. Range: 8–64. Default: 24 (about 1½ LED spaces).
