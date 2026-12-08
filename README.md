# Intech ZONA presets

| Preset | Default profile | Behavior |
| --- | --- | --- |
| [Dual XY](presets/dual-xy/) | [dual-xy.json](profiles/dual-xy.json) | Two X/Y voices merge at A when close (on release in Latch). Three fingers toggle Latch. |

## Install to a slot

Use Node 22+ and a standalone ZONA over USB. Close Grid Editor and HANGAR so the serial port is free.

```sh
npm ci
npm run slots
npm run upload -- dual-xy --slot 3
```

Replace **3** with the slot you want to replace (1–4). There is no default. Upload builds the preset, waits for the device to confirm the selected page, writes and stores it, then compares all five events with the build. The side button still changes pages. If USB detection is ambiguous, append `--port <path>` to the upload, or use `npm run slots -- --port <path>` to check a port without changing slots.

**Grid Editor instead:** copy the default profile into the Editor’s user-data `configs/` folder, select the target page on the standalone ZONA, clear that page, load **Dual XY** from Local Profiles, and press **Store**. [Intech’s import guide](https://docs.intech.studio/guides/grid/grid-ai/Grid-AI/)

## Develop

Edit Lua and defaults in `presets/`, then run `npm run build` and `npm test`. The build reports packed bytes per event (908 max). Commit the rebuilt default in `profiles/`; never edit the packed Lua there. The builder checks the settings schema, device API names and per-event size against the pinned [Grid protocol](https://github.com/intechstudio/grid-protocol). Tests execute the packed touch handler and exercise slot selection on a simulated device.

`tools/` holds the builder and USB uploader. `local/` and `build/` are ignored for future personal configurations; this first version installs defaults only.
