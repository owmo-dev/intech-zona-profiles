# Dual XY

| Gesture | Action | MIDI |
| --- | --- | --- |
| First finger | Move cyan A | Channel 1, CC 16/17 |
| Second finger while A is down | Move amber B | Channel 2, CC 18/19 |
| Bring stars closer than 1½ LED spacings in Momentary, or one spacing in Latch and lift | Merge at A; pink ripple | Both CC pairs follow A |
| Tap a third finger with the control(s) captured | Toggle Latch | No CC from the toggle |
| Double-tap empty space in Latch | Exit and glide to bottom-left | Active voices ease to 0,0 |

Right increases X; up increases Y. The whole pad is playable, including 0,0.

**Momentary:** two active stars merge immediately when their surface positions are strictly closer than `momentaryMergeRadius` (set to 24 on the 0–127 axes, about 1½ LED spacings; falls back to `mergeRadius` if omitted). The pink star follows A’s finger; B’s finger still counts toward the three-finger toggle but cannot steer. Releasing A resets both voices and ends the link. In Dual, releasing B alone resets only B.

**Latch:** the whole pad flashes white on entry and exit, including double-tap exit. A steady white border (20/255) stays on while latched. Lift to freeze a star. Touch within `holdPickupRadius` (default 16) to pick up the nearest free star; a miss cannot swipe in. You can drag one star over another without linking. **Lift a controlling finger while the stars are closer than `mergeRadius`** (default 16, one LED spacing) to link at A. If A is unowned, the pink star stays at its latched position until picked up.

**Linked:** B’s output crosses to A in two 10 ms steps; moving A takes priority. For the Latch toggle, hold the pink star plus one other finger, then tap a third. Double-tapping empty space in Latch instead glides home over one quarter note and restores Dual. Touches already down or started during the glide must lift before playing again.

**Release timing:** enable MIDI Clock output to ZONA in your DAW. The empty-space double-tap starts the glide immediately; both stars reach zero together. Before receiving clock it uses 120 BPM (500 ms). If clock stops, the last measured tempo stays in effect until a new tempo is learned or the profile reloads. Tempo changes never retime a glide already in progress. [Intech MIDI Sync](https://docs.intech.studio/wiki/more/midi-sync/)

**Star brightness:** MIDI Start arms the pulse in both modes. Visible stars rest at half brightness and reach full brightness for the first quarter of each beat, without changing color or shape. Stop restores steady full brightness; Continue resumes pulsing only after a prior Start. An empty pad and the Latch border do not flash on the beat. Clock alone still sets tempo for ripples and releases.

**LED decay:** stars, ripples and white flashes share one fade rule. Every 15 ms, light that’s no longer refreshed loses `trailDecayPercent` of its brightness (default **30%**) and switches off below `trailCutoff` (**8/255**). A held star stays bright; a latched border keeps its dim baseline. Each voice’s one-LED-wide ripple travels for half a beat (250 ms at 120 BPM), even after lift or a Latch toggle. A new ripple on the same voice restarts it at the new origin. Lower the decay percentage in [defaults.json](defaults.json) for longer tails and flashes.

## Hardware check

1. In Momentary, start two stars apart and slowly bring B toward A. Look for a pink ripple at A; drag each finger in turn. Only A should steer, sending both CC pairs. Lift A: both should reset immediately.
2. Latch two separate stars and lift. Pick up B, drag across frozen A, then away: both should remain independent. Bring B close again and lift: pink should stay at A. Check whether your surface reports the approach before it loses either close contact.
3. Pick up pink. A second finger alone must not toggle Latch; a third should flash the whole pad and switch the border on or off. Also try an empty-space double-tap with pink latched: both CC pairs should glide to zero together.
4. Send MIDI Start and clock. Watch a moving or frozen star brighten on the beat; the idle pad should stay dark and the Latch border steady. Stop should leave stars at full brightness.
5. Send clock at 80 BPM: the double-tap return should take 750 ms. Stop sending clock without reloading and repeat: it should still take 750 ms.

[Release clock](system-utility.lua) · [Touch handling](touch-setup.lua) · [MIDI](system-setup.lua) · [LED drawing](system-timer.lua) · [Animation timing](touch-timer.lua) · [Defaults](defaults.json) · [Settings schema](config.schema.json)
