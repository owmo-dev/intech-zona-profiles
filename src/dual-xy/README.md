# Dual XY

Control two pairs of MIDI CCs by touch. Bottom-left is zero; move right to increase X and up to increase Y. The corner ripples show the control colors on load. Ripple speed is fixed; MIDI clock has no effect.

## Use

**Momentary** — Touch and drag to move Control A (cyan). Hold Control A and drag with a second finger to move Control B (amber). Release Control B to send zero on its CCs, or release Control A to reset both controls to zero.

**Latch** — Hold both controls and double-tap the same spot with a third finger to enter Latch. A white border means Latch is active. Lift to leave a control in place. To pick it up again, touch down near it and drag.

Double-tap empty space to exit Latch. Taps within pickup range of either control do not count. Controls you’re still holding keep following your fingers; unclaimed controls reset to zero immediately.

**Link** — Bring the controls close together. In Momentary, they link immediately; in Latch, lift either finger while the controls are close. They merge at Control A’s position into one pink control that drives both CC pairs. Hold the linked control and double-tap with a second finger to enter Latch.

## Configure

Include only the settings you want to change in your [configuration](../../README.md#configurations). See [defaults.json](defaults.json) for the full configuration.

**MIDI** — Near the zero corner, axis positions 0–9 send 0 and position 10 sends 1. At the other end, 120–127 send 127. Set `channel` (1–16) or `cc` (0–127) on `a.x`, `a.y`, `b.x`, or `b.y`.

**Colors** — Set `a.color`, `b.color`, or `l.color` to a hex color (`#RRGGBB`) for Control A, Control B, or the linked control.

**Proximity** — Set `proximityRadius` (8–64) to adjust how close you must touch to pick up controls and how close they must be to link. The default is 24 (about 1½ LED spaces).
