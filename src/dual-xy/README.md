# Dual XY

Control two independent pairs of X/Y MIDI CCs (one pair per tracked touch), with optional linking and latching.

## Use

**Momentary** — Touch and drag to move Control A (cyan). Hold Control A and drag with a second finger to move Control B (amber). Release Control B to send zero on its CCs, or release Control A to reset both controls to zero.

**Latch** — Hold both controls and tap with a third finger to toggle Latch mode. A white border means Latch is active. Lift to leave a control in place. To pick up the control again, touch it and drag.

Double-tap empty space to glide back to zero over one quarter note and return to Momentary with separate controls. Send MIDI Clock to the ZONA to set the tempo (120 BPM by default). If the clock stops, the ZONA keeps the last tempo.

**Link** — Bring the controls close together. In Momentary, they link immediately; in Latch, lift either finger while the controls are close. They merge at Control A’s position into one pink control that drives both CC pairs. Hold it and tap with a second finger to toggle Latch.

## Configure

Include only the settings you want to change in your [configuration](../../README.md#configurations). See [defaults.json](defaults.json) for the full configuration.

**MIDI** — Set `channel` (1–16) or `cc` (0–127) on `a.x`, `a.y`, `b.x`, or `b.y`.

**Colors** — Set `a.color`, `b.color`, or `l.color` to a hex color (`#RRGGBB`) for Control A, Control B, or the linked control.

**Proximity** — Set `proximityRadius` (8–64) to adjust how close you must touch to pick up controls and how close they must be to link. The default is 24 (about 1½ LED spaces).
