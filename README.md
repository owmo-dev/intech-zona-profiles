# Intech ZONA profiles

A collection of custom profiles for the Intech Studio ZONA.

**[Dual XY](src/dual-xy/README.md)** — Move two pairs of MIDI CCs independently, link them to one finger, or latch them in place.

**[Joystick XY](src/joystick-xy/README.md)** — Move a joystick with a separate MIDI CC for each direction. Lift to hold its position.

## Install

Install [Node.js](https://nodejs.org/en/download) 22 or later if needed, then run `npm ci` once from the repository root.

Connect the ZONA via USB and close Grid Editor and HANGAR. To install Dual XY with its defaults, replace `3` with the slot you want to overwrite (1–4):

```sh
npm run upload -- dual-xy --slot 3
```

For Joystick XY, use `joystick-xy` instead of `dual-xy`.

## Configurations

See each profile’s **Configure** section for its settings and defaults. Keep your personal JSON files in `local/` at the repository root. Include only the settings you want to change.

For example, save this as `local/stage.json` to change Control A’s color and horizontal CC:

```json
{ "a": { "color": "#8855FF", "x": { "cc": 74 } } }
```

To install with those settings:

```sh
npm run upload -- dual-xy --slot 3 --config local/stage.json
```
