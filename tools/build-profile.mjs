import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';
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
  XYWave: 'Zf', XYLayers: 'Zo', XYStars: 'Zi', XYDivisor: 'Zv', XYPeak: 'Zx', XYWake: 'Zn', XYArmed: 'Zd'
}));
const packedGlobals = new Set(privateGlobals.values());
// Dual XY reserves these named table keys for its voice records across events.
const voiceFields = new Map(Object.entries({
  pixels: 'p', ink: 'i', color: 'c', send: 's', draw: 'd', rawX: 'u', rawY: 'v',
  distance: 'k', x: 'x', y: 'y', radius: 'r', start: 't', interval: 'w'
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
          !((node.base.base?.isLocal || node.base.base?.name === 'XYWhite') && ['pixels', 'ink'].includes(node.base.identifier?.name))) {
        throw new Error('Dynamic device lookup is not used by this profile');
      }
      if (node.type === 'MemberExpression') {
        const field = node.identifier.name;
        fields.set(node.identifier, field);
        if ((node.base.isLocal || ['XYA', 'XYB', 'XYWhite'].includes(node.base.name)) && node.indexer === '.' && voiceFields.has(field)) {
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

// Both inputs are schema-validated JSON objects; only supplied leaves replace defaults.
function overlay(defaults, overrides) {
  const settings = { ...defaults };
  for (const [key, value] of Object.entries(overrides)) {
    settings[key] = typeof value === 'object' ? overlay(defaults[key], value) : value;
  }
  return settings;
}

export async function buildProfile(profileName, configPath) {
  if (profileName !== 'dual-xy') throw new Error('Unknown profile: ' + profileName);
  const dir = 'src/' + profileName + '/';
  const [meta, defaults, schema, systemSource, touchSource, systemTimer, touchTimer, utility] = await Promise.all([
    json(dir + 'profile.json'), json(dir + 'defaults.json'), json(dir + 'config.schema.json'),
    read(dir + 'system-setup.lua'), read(dir + 'touch-setup.lua'),
    read(dir + 'system-timer.lua'), read(dir + 'touch-timer.lua'), read(dir + 'system-utility.lua')
  ]);
  const ajv = new Ajv({ ownProperties: true });
  const validate = ajv.compile(schema);
  function check(value, label) {
    if (validate(value)) return;
    const error = validate.errors[0];
    throw new Error(label + (error.instancePath || '') + ': ' + error.message +
      (error.params.additionalProperty ? ' (' + error.params.additionalProperty + ')' : ''));
  }
  check(defaults, 'Factory settings');
  let settings = defaults;
  if (configPath !== undefined) {
    const data = await readFile(configPath, 'utf8');
    let overrides;
    try { overrides = JSON.parse(data); }
    catch (error) { throw new Error(configPath + ': ' + error.message); }
    check(overrides, String(configPath));
    settings = overlay(defaults, overrides);
  }

  // Compile validated settings into literals; no config object is uploaded.
  const gridSide = 9;
  const lastAxis = gridSide - 1;
  const rippleStart = 2;
  const rippleEnd = 2 * lastAxis; // Corner-to-corner distance along rows and columns.
  const literals = {
    GRID_SIDE: gridSide,
    GRID_LAST_AXIS: lastAxis,
    GRID_LAST_CELL: gridSide ** 2 - 1,
    GRID_LAST_ROW_START: gridSide * lastAxis,
    RIPPLE_START: rippleStart,
    RIPPLE_END: rippleEnd,
    RIPPLE_SPAN: rippleEnd - rippleStart,
    TRAIL_RETAIN: 70, // Retain 70% on each 15 ms fade tick.
    TRAIL_CUTOFF: 8,
    PROXIMITY_SQUARED: settings.proximityRadius ** 2
  };
  for (const control of ['a', 'b', 'l']) {
    const prefix = control.toUpperCase() + '_';
    const { color } = settings[control];
    for (const [i, name] of ['RED', 'GREEN', 'BLUE'].entries()) {
      literals[prefix + name] = parseInt(color.slice(1 + i * 2, 3 + i * 2), 16);
    }
    if (control === 'l') continue;
    for (const axis of ['x', 'y']) {
      const { channel, cc } = settings[control][axis];
      literals[prefix + axis.toUpperCase() + '_CH'] = channel - 1;
      literals[prefix + axis.toUpperCase() + '_CC'] = cc;
    }
  }
  const tokens = new RegExp('\\b(' + Object.keys(literals).join('|') + ')\\b', 'g');
  const compile = source => source.replace(tokens, token => literals[token]);
  await initLuaFormatter();
  const scripts = new Map([['255/0', systemSource], ['0/0', touchSource], ['255/6', systemTimer],
    ['0/6', touchTimer], ['255/4', utility]]);
  for (const [key, source] of scripts) {
    scripts.set(key, packEvent(compile(source), { compactVoiceFields: true }));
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
  const { values, positionals } = parseArgs({ allowPositionals: true, options: { config: { type: 'string' } } });
  if (positionals.length > 1) throw new Error('Use npm run build -- [dual-xy] [--config <path>]');
  const profileName = positionals[0] ?? 'dual-xy';
  const profile = await buildProfile(profileName, values.config);
  const custom = values.config !== undefined;
  const path = (custom ? 'build/' : 'profiles/') + profileName + '.json';
  if (custom) {
    if (pathToFileURL(values.config).href === new URL(path, root).href) {
      throw new Error('The config path must differ from the build output');
    }
    await mkdir(new URL('build/', root), { recursive: true });
  }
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
