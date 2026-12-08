# Joystick XY

Move a joystick with a separate MIDI CC for each direction. Small movements around the centre stay at zero. Move farther out to increase the value, up to 127 at the edge.

## Use

Touch the white square to send all four CCs, including zeros. Drag to send changes. Returning to the centre zone sends zero on all four CCs once. Lift to leave it in place; touch down near it to pick it up again. Crossing an axis resets the previous direction to zero.

## Configure

Include only the settings you want to change in your [configuration](../../README.md#configurations). See [defaults.json](defaults.json) for all four mappings.

**MIDI** — Set `channel` (1–16) or `cc` (0–127) for `right`, `up`, `left`, or `down`. All default to channel 1: right CC 16, up CC 17, left CC 18, down CC 19.

**Proximity** — Increase `proximityRadius` to pick up the control from farther away. Range: 8–64. Default: 24, the same as Dual XY.

## Grid Editor

**Whole surface** — Copy [joystick-xy.preset.json](../../presets/joystick-xy.preset.json) into your Grid user data folder’s `configs/` directory (Preferences → Library). From Profile Cloud, load the local preset onto the ZONA touch element and store the page. This replaces the touch element, not the system events.

**Beside other touch zones** — Put [joystick_xy.lua](../../presets/joystick_xy.lua) in the target page folder using [File Manager](https://docs.intech.studio/wiki/more/file-manager/). Leave a square free and add a Code Block **after** the stock Touch Zone blocks in Touch Setup:

```lua
gr("joystick_xy")(self, 0, 0, 5, _Z)
```

This places a 5×5 joystick at the top left. The numbers are column, row (both start at 0), and size (3, 5, 7, or 9). Omit `_Z` if there are no stock zones. Store the page and include `joystick_xy.lua` when sharing the profile.

For either Editor option, run `npm run build -- joystick-xy --config local/joystick.json` to generate your configured files in `build/`.
