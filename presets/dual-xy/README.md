# Dual XY

| Momentary gesture | Action | MIDI |
| --- | --- | --- |
| First (cyan) | X/Y voice A | Channel 1, CC 16/17 |
| Second (amber), while A is down | X/Y voice B | Channel 2, CC 18/19 |
| Third, while A and B are down | Toggle latch on touch-down | None |

Right increases X; up increases Y. In both modes, the nearest LED and its four neighbors form a star, clipped at the edges.

- **Momentary (default):** a new press sends a narrow ripple out one LED every 10 ms. It starts at 80% brightness and dims with distance all the way to the farthest corner. Releasing B resets B’s CCs immediately; releasing A resets both voices. Their light fades to black.
- **Hold:** the whole pad flashes white when Hold turns on or off. A dim white outline stays on all four edges while Hold is on, even after all fingers lift. Released stars and CC values stay put. With both controls free, touch near either star to pick it up (cyan wins an exact tie). A second finger gets the other star. Each finger keeps its control until lifted; either can move alone. No press ripples in Hold.

**Trails:** every 30 ms, light no longer drawn loses `trailDecayPercent` of its current brightness (default **45%**). It switches off below `trailCutoff` (default **8** out of 255). Once the ripple passes an LED, its brightness drops to one third before normal decay resumes. Edit [defaults.json](defaults.json) before uploading; lower the percentage for longer trails.

## Hardware check

1. Press and hold near a corner: the ripple should sweep all the way to the opposite corner. Drag, then stop; the trail should fade back to a crisp star.
2. Hold two fingers down and tap a third. After the flash, drag a star into a corner and lift everything. The trail should fade, leaving the two stars and the white outline.
3. Touch near amber first: only amber and its CCs should move. Add a second finger for cyan, tap a third spot to exit Hold, then lift. The second white flash should fade without leaving an outline. On release, MIDI resets immediately and the stars fade out.

The two-voice hardware test passed independent movement and both release orders with fingers spaced apart. When fingers came very close, one or both markers sometimes snapped home. The cause is unconfirmed; releases are not delayed or filtered.

[Touch handling](touch-setup.lua) · [MIDI](system-setup.lua) · [LED drawing](system-timer.lua) · [Animation timing](touch-timer.lua) · [Defaults](defaults.json) · [Settings schema](config.schema.json)
