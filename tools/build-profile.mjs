import { readFile, writeFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';
import Ajv from 'ajv';
import luaparse from 'luaparse';
import { grid, GridScript, initLuaFormatter } from '@intechstudio/grid-protocol';

const root = new URL('../', import.meta.url);
const read = path => readFile(new URL(path, root), 'utf8');
const json = async path => JSON.parse(await read(path));

// Keep this surface narrow: add device calls only after checking firmware support.
function aliases(type, names) {
  return new Set(names.map(name => {
    const api = grid.getProperty('LUA').find(api => api.type === type && api.human === name);
    if (!api) throw new Error('Missing Grid API: ' + name);
    return api.short;
  }));
}
// Stable, Z-prefixed private globals shared by packed events.
const privateGlobals = new Map(Object.entries({
  XYA: 'Za', XYB: 'Zb', XYLatch: 'Zl', XYLift: 'Zu', XYMove: 'Zm',
  XYPick: 'Zk', XYPhase: 'Zt', XYWhite: 'Zw', XYMode: 'Zh', XYPaint: 'Zp', XYReturning: 'Zr',
  XYLinked: 'Zj', XYMerge: 'Zg', XYSync: 'Zs', XYBeat: 'Zq', XYRelease: 'Ze',
  XYWave: 'Zf', XYLayers: 'Zo', XYStars: 'Zi', XYDivisor: 'Zv', XYPeak: 'Zx', XYWake: 'Zn'
}));
const packedGlobals = new Set(privateGlobals.values());
// Dual XY reserves these named table keys for its voice records across events.
const voiceFields = new Map(Object.entries({
  pixels: 'p', ink: 'i', color: 'c', send: 's', draw: 'd', rawX: 'u', rawY: 'v', fromX: 'h', fromY: 'j',
  distance: 'k', x: 'x', y: 'y', ox: 'a', oy: 'b', radius: 'r', start: 't', interval: 'w'
}));
const allowed = aliases('global', ['led_address_get', 'led_animation_phase_rate_type', 'led_color', 'led_value', 'midi_send', 'timer_start', 'micros', 'rx_mode', 'page_load', 'page_next']);
for (const name of ['self', 'next', 'ipairs', 'math', ...privateGlobals.keys()]) allowed.add(name);
const methods = aliases('touch', ['touch_x_min', 'touch_y_min', 'touch_x_max', 'touch_y_max']);

function inspectEvent(script, compactVoiceFields = false) {
  const identifiers = [];
  const fields = new Map();
  const ast = luaparse.parse(script, {
    luaVersion: '5.3', scope: true, ranges: true,
    onCreateNode(node) {
      if (node.type === 'Identifier') identifiers.push(node);
      if (node.type === 'TableKeyString') {
        const field = node.key.name;
        fields.set(node.key, compactVoiceFields ? voiceFields.get(field) ?? field : field);
      }
      if (node.type === 'IndexExpression' && !node.base.isLocal &&
          !(node.base.base?.isLocal && ['pixels', 'ink'].includes(node.base.identifier?.name))) {
        throw new Error('Dynamic device lookup is not used by this preset');
      }
      if (node.type === 'MemberExpression') {
        const field = node.identifier.name;
        fields.set(node.identifier, field);
        if ((node.base.isLocal || node.base.name === 'XYA' || node.base.name === 'XYB') && node.indexer === '.' && voiceFields.has(field)) {
          if (compactVoiceFields) fields.set(node.identifier, voiceFields.get(field));
          return;
        }
        if (node.base.name === 'math' && node.indexer === '.' && ['abs', 'min', 'max'].includes(field)) return;
        const ok = node.indexer === ':' ? methods.has(field) || ['tim', 'map'].includes(field) : ['touch_cb', 'gesture1_cb', 'rtmrx_cb'].includes(field);
        if (node.base.name !== 'self' || !ok) throw new Error('Unsupported device member: ' + field);
      }
    }
  });
  for (const { name } of ast.globals) {
    if (!allowed.has(name)) throw new Error('Unsupported device global: ' + name);
  }
  return { identifiers, fields };
}

export function validateTouchSetup(script) {
  inspectEvent(script);
}

export function packEvent(source, { compactVoiceFields = false } = {}) {
  const { comments } = luaparse.parse(source, { luaVersion: '5.3', ranges: true });
  for (const { range: [start, end] } of comments.reverse()) {
    source = source.slice(0, start) + ' ' + source.slice(end);
  }
  let script = GridScript.compressScript('--[[@cb]]\n' + source);
  const { identifiers, fields } = inspectEvent(script, compactVoiceFields);
  const used = new Set(identifiers.map(id => id.name));
  const available = [...'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'].filter(name => !used.has(name));
  const locals = new Map();
  for (const id of identifiers.sort((a, b) => b.range[0] - a.range[0])) {
    let replacement = fields.get(id) ?? privateGlobals.get(id.name);
    if (id.isLocal && !fields.has(id)) {
      if (id.name.length === 1 || id.name === 'self' || id.name === '_ENV') continue;
      if (!locals.has(id.name)) {
        let alias = available.shift() ?? id.name;
        if (packedGlobals.has(alias)) {
          do { alias += '_'; } while (used.has(alias));
        }
        locals.set(id.name, alias);
      }
      replacement = locals.get(id.name);
    }
    if (replacement && replacement !== id.name) {
      script = script.slice(0, id.range[0]) + replacement + script.slice(id.range[1]);
    }
  }
  return script;
}

export async function buildProfile(preset) {
  if (preset !== 'dual-xy') throw new Error('Unknown preset: ' + preset);
  const dir = 'presets/' + preset + '/';
  const [meta, settings, schema, systemSource, touchSource, systemTimer, touchTimer, utility] = await Promise.all([
    json(dir + 'profile.json'), json(dir + 'defaults.json'), json(dir + 'config.schema.json'),
    read(dir + 'system-setup.lua'), read(dir + 'touch-setup.lua'),
    read(dir + 'system-timer.lua'), read(dir + 'touch-timer.lua'), read(dir + 'system-utility.lua')
  ]);
  const validate = new Ajv({ useDefaults: true }).compile(schema);
  if (!validate(settings)) throw new Error(JSON.stringify(validate.errors));

  const axes = { A_X: settings.x, A_Y: settings.y, B_X: settings.secondX, B_Y: settings.secondY };
  const momentaryRadius = settings.momentaryMergeRadius ?? settings.mergeRadius;
  const mapped = systemSource.replace(/\bLATCH_MERGE_LIMIT\b/g, settings.mergeRadius ** 2 - 1)
    .replace(/\b([AB]_[XY])_(CH|CC)\b/g, (_, axis, field) => field === 'CH' ? axes[axis].channel - 1 : axes[axis].cc);
  const tracking = systemTimer.replace(/\bPICKUP_SQUARED\b/g, settings.holdPickupRadius ** 2)
    .replace(/\bMOMENTARY_MERGE_LIMIT\b/g, momentaryRadius ** 2 - 1);
  const animation = touchTimer.replace(/\bTRAIL_RETAIN\b/g, 100 - settings.trailDecayPercent)
    .replace(/\bTRAIL_CUTOFF\b/g, settings.trailCutoff);
  await initLuaFormatter();
  const scripts = new Map([['255/0', mapped], ['0/0', touchSource], ['255/6', tracking], ['0/6', animation], ['255/4', utility]]);
  for (const [key, source] of scripts) {
    scripts.set(key, packEvent(source, { compactVoiceFields: true }));
  }

  const configs = [];
  grid.get_module_element_list('ZONA').forEach((type, controlElementNumber) => {
    if (!type) return;
    const events = grid.get_element_events(type).map(({ value, defaultConfig }) => {
      const config = scripts.get(controlElementNumber + '/' + value) ?? defaultConfig;
      if (/[^ -~]/.test(config) || config.length >= grid.getProperty('CONFIG_LENGTH')) {
        throw new Error('Invalid event payload (' + config.length + ' bytes) for element ' + controlElementNumber + ', event ' + value);
      }
      return { event: value, config };
    });
    configs.push({ controlElementNumber, events });
  });
  return {
    ...meta, type: 'ZONA', version: { major: '1', minor: '7', patch: '3' },
    configType: 'profile', configs, files: [], virtualPath: ''
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const preset = process.argv[2] ?? 'dual-xy';
  const profile = await buildProfile(preset);
  const path = 'profiles/' + preset + '.json';
  await writeFile(new URL(path, root), JSON.stringify(profile, null, 2) + '\n');
  console.log(path);
  const elements = grid.get_module_element_list(profile.type);
  const max = grid.getProperty('CONFIG_LENGTH') - 1;
  for (const { controlElementNumber, events } of profile.configs) {
    const type = elements[controlElementNumber];
    const names = grid.get_element_events(type);
    const sizes = events.map(({ event, config }) => names.find(e => e.value === event).desc + ' ' + config.length + '/' + max);
    console.log(type + ': ' + sizes.join(', ') + ' bytes');
  }
}
