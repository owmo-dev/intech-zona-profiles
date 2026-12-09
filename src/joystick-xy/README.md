# Joystick XY

An XY joystick with easy-to-center axes. Use one MIDI CC per axis or a separate CC for each direction.

## Use

Touch the Control’s outline or its centre and drag to move it. A touch that starts outside the Control won’t move it, even if you slide onto it.

**Momentary** (default) — Lift to let the Control spring back to centre, slowly at first, then faster. You can grab it on the way back.

**Latch** — Double-tap the same spot outside the Control, with or without other fingers on the pad. A dim white border shows Latch is on: the Control stays where you leave it. Turning Latch on during a return stops the Control where it is.

Double-tap outside the Control again to turn Latch off. The Control springs back straight away unless you’re holding it, in which case it waits until you lift.

**Split** — Move away from centre to increase that direction’s CC from 0 to 127. The guide is orange at the centre and cyan at both ends.

**Centered** — Move right or up to sweep one CC from 0 (orange) to 127 (cyan), with 63 at centre.

Drag back to the centre zone to send the neutral value for every mapped CC once.

## Configure

Include only the settings you want to change in your [configuration](../../README.md#configurations). See [defaults.json](defaults.json) for the full configuration.

**MIDI** — Set `channel` (1–16) or `cc` (0–127) for `right`, `up`, `left`, or `down`. All default to channel 1: right CC 16, up CC 17, left CC 18, down CC 19.

**Return time** — Set `returnMs` to the time it takes the Control to spring back to centre (1–5000 ms; default 125).

**Axis mode** — Set `axisMode.x` and `axisMode.y` independently to `split` (default) or `centered`. For a centered axis, assign both directions the same channel and CC.

For example, use CC 74 for a centered X axis and leave Y split:

```json
{ "axisMode": { "x": "centered" }, "left": { "cc": 74 }, "right": { "cc": 74 } }
```
