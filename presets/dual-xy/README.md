# Dual XY

| Gesture | Action | MIDI |
| --- | --- | --- |
| First in Momentary (cyan) | X/Y voice A | Channel 1, CC 16/17 |
| Second in Momentary (amber), while A is down | X/Y voice B | Channel 2, CC 18/19 |
| Third, while A and B are down | Toggle Hold on or off | None |
| Double-tap empty space in Hold | Exit Hold | Released controls reset to zero |

Right increases X; up increases Y. In both modes, the nearest LED and its four neighbors form a star, clipped at the edges.

- **Momentary (default):** a new press sends a narrow ripple out one LED every 10 ms. It starts at 80% brightness and dims with distance all the way to the farthest corner. Releasing B resets B’s CCs immediately; releasing A resets both voices. Their light fades to black.
- **Hold:** the whole pad flashes white when Hold turns on or off. A dim white outline stays on all four edges while Hold is on, even after all fingers lift. Released stars and CC values stay put. Touch down within `holdPickupRadius` of a free star to pick it up (default **16** on the 0–127 axes, about one LED spacing). The nearest eligible star wins; cyan wins ties. A miss cannot swipe in or claim a control. Two taps outside both pickup circles can exit Hold via the [firmware double-tap gesture](https://github.com/intechstudio/grid-fw/releases/tag/v1.5.7); a single miss does nothing. Once both stars are owned, a fresh tap anywhere toggles as usual. Each finger keeps its control until lifted; either can move alone. No press ripples in Hold.

**Trails:** every 30 ms, light no longer drawn loses `trailDecayPercent` of its current brightness (default **45%**). It switches off below `trailCutoff` (default **8** out of 255). Once the ripple passes an LED, its brightness drops to one third before normal decay resumes. Edit [defaults.json](defaults.json) before uploading; lower the percentage for longer trails.

## Hardware check

1. Press and hold near a corner: the ripple should sweep all the way to the opposite corner. Drag, then stop; the trail should fade back to a crisp star.
2. Hold two fingers down and tap a third. After the flash, drag a star into a corner and lift everything. The trail should fade, leaving the two stars and the white outline.
3. Start between two well-separated stars and slide onto amber: nothing should move. Lift and touch amber directly to move it. Touch near cyan with a second finger, tap a third spot to exit Hold, then lift. The second white flash should fade without leaving an outline. On release, MIDI resets immediately and the stars fade out.
4. Enter Hold again and lift both fingers. Double-tap on a star: the border should stay. Double-tap empty space: the pad should flash, then go dark, and both voices should reset to zero.

The two-voice hardware test passed independent movement and both release orders with fingers spaced apart. When fingers came very close, one or both markers sometimes snapped home. The cause is unconfirmed; releases are not delayed or filtered.

[Touch handling](touch-setup.lua) · [MIDI](system-setup.lua) · [LED drawing](system-timer.lua) · [Animation timing](touch-timer.lua) · [Defaults](defaults.json) · [Settings schema](config.schema.json)
