# Intech ZONA profiles

A collection of custom profiles for the Intech Studio ZONA.

**[Dual XY](src/dual-xy/README.md)** — Move two pairs of MIDI CCs independently, link them to one finger, or latch them in place.

**[Joystick XY](src/joystick-xy/README.md)** — An XY joystick with easy-to-center axes. Let it spring back or latch it in place. Use one MIDI CC per axis or a separate CC for each direction.

**[placeholder](profiles/placeholder.json)** — Marks an unused slot with its number in white. The pad ignores touches and sends no MIDI.

## Install

Install [Node.js](https://nodejs.org/en/download) 22 or later if needed, then run `npm ci` once from the repository root.

Connect the ZONA via USB and close Grid Editor and HANGAR. Choose a profile (`dual-xy`, `joystick-xy`, or `placeholder`) and the slot you want to overwrite (1–4):

```sh
npm run upload -- dual-xy --slot 3
```

### Mark unused slots

Install the same `placeholder` profile in each unused slot. It reads the slot
number when the page loads and draws a centered 5×7 digit on the 9×9 grid.
There are no `--config` settings. Press the side button to advance as usual.

```sh
npm run upload -- placeholder --slot 3
npm run upload -- placeholder --slot 4
```

If you switch slots over MIDI, use the same [Program Change mapping](#optional-switch-zona-slots-with-midi-program-change)
as your other profiles so you can switch back without pressing the button:

```sh
npm run upload -- placeholder --slot 3 --program-changes local/program-changes.json
npm run upload -- placeholder --slot 4 --program-changes local/program-changes.json
```

## Configurations

See each XY profile’s **Configure** section for its settings and defaults. Keep your personal JSON files in `local/` at the repository root. Include only the settings you want to change.

For example, save this as `local/stage.json` to change Dual XY’s Control A color and horizontal CC:

```json
{ "a": { "color": "#8855FF", "x": { "cc": 74 } } }
```

To install with those settings:

```sh
npm run upload -- dual-xy --slot 3 --config local/stage.json
```

### Optional: switch ZONA slots with MIDI Program Change

Stock installs do **not** listen for Program Change. To opt in, pass
`--program-changes` when installing each profile that should listen. Each
install writes only the selected slot; it recognizes cues for all four.

```sh
# Defaults: channel 1, PC 1–4 selects slot 1–4, no Bank Select required.
npm run upload -- dual-xy --slot 3 --program-changes

# Recommended: reuse your personal mapping with any profile.
npm run upload -- joystick-xy --slot 2 --program-changes local/program-changes.json
```

The local file is never discovered automatically. Use `--config` alongside
`--program-changes` if you also want to customize the XY controls. For a
controller sending only Program Changes on channel 16, save this as
`local/program-changes.json`:

```json
{ "channel": 16 }
```

With this mapping, sending PCs 1, 2, 3, 1 selects slots 1, 2, 3, 1. Omit
both `bank` and `bankLsb` to ignore Bank Select, even if another message
previously set a bank on that channel. Channels are numbered 1–16. The
`pc` value is the **MIDI program byte (0–127), with no offset**. It defaults
to the slot number. Selecting the current slot does nothing, so it won't
reset a latched control.

To require a particular bank, specify `bank` (Bank Select MSB, CC 0) or
`bankLsb` (Bank Select LSB, CC 32). For example, for a Deluge sending
channel 16, Bank 1, and PCs 1–4:

```json
{ "channel": 16, "bank": 1 }
```

Even `"bank": 0` requires a Bank Select message. **If you relied on the old
default of bank 0, set it explicitly.** For bank-specific mappings, send
Bank Select before Program Change on the same channel. At least one bank
byte must have arrived since entering the page. An omitted bank byte
defaults to zero, both in the mapping and on receipt. Bank Select alone
never switches pages. The listener remembers the bank per channel until
the page changes, so send the bank with each cue.

Each slot inherits the shared settings and can override individual fields.
For example, `"slots": { "3": { "bank": 1, "pc": 10 } }` with no shared
bank makes only slot 3 require Bank 1. Two slots can share a channel and
PC only if both specify different banks. The build rejects ambiguous mappings.

For configs from the original combined-bank, one-based PC format, split the
old bank into MSB/LSB and subtract one from the old PC to keep the same cue
(e.g. old bank 128, PC 5 becomes `"bank": 1, "pc": 4`).

Install the add-on in **all four** slots to switch from anywhere. A stock
slot can be selected but won't listen for the next cue. Reinstall a profile
without the flag to restore its original behavior.

#### Using Grid Editor (desktop or web)

Build an enhanced profile using the same option instead of uploading over USB:

```sh
npm run build -- dual-xy --program-changes local/program-changes.json
```

Import the resulting `build/dual-xy.json` into Grid Editor (on desktop you
can place it in `grid-userdata/configs/`), load it on the desired page, and
**Store**. The JSON includes the page-local Lua file; use a version of Grid
Editor with [profile file support](https://docs.intech.studio/wiki/more/file-manager/).
The stock profile and standalone joystick touch preset are unchanged.

For another profile, the build also writes `build/program-changes.lua`.
In Grid Editor, turn off Minimalist Mode, select **System → Setup**, add a
**Code Block** after the existing setup, paste the contents, and **Store**.
The block preserves an existing MIDI receive callback. It shares the
firmware's 908-byte limit with the rest of that event. If the block won't fit,
use File Manager to copy the generated profile's `files[0].content` into a
file named `files[0].name` in the target page folder (`/00/` through `/03/`).
Then paste only the trailing `require(...)(self,{...})` call from the generated
profile's System Setup. All three enhanced profiles already include both pieces.

HANGAR is the no-code editor; [export its surface to Grid Editor](https://hangar.intech.studio/guide/)
to add Lua.
