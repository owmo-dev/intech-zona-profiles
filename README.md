# Intech ZONA profiles

A collection of custom profiles for the Intech Studio ZONA.

**[Dual XY](src/dual-xy/README.md)** — Move two X/Y controls independently, link them to one touch, or double-tap to latch them. Each control sends a pair of MIDI CCs.

## Install

The command-line uploader requires [Node.js](https://nodejs.org/en/download) 22 or later. Run `npm ci` once from the repository root to install dependencies.

To install a profile on the ZONA, connect it via USB, close Grid Editor and HANGAR, and choose a slot to replace (1–4). For slot 3:

```sh
npm run upload -- dual-xy --slot 3
```

## Configurations

Each profile has a **Configure** section with its supported settings and defaults.

Save your JSON files in a `local/` folder at the repository root (Git ignores this directory) and include only the settings you want to change; everything else uses the profile defaults.

For example, save this as `local/stage.json` to change Control A’s color and horizontal CC:

```json
{ "a": { "color": "#8855FF", "x": { "cc": 74 } } }
```

Then specify your configuration when uploading to the ZONA:

```sh
npm run upload -- dual-xy --slot 3 --config local/stage.json
```
