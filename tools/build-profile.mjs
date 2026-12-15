import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { profileArgs } from './profile-args.mjs';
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
  XYPick: 'Zk', XYRendering: 'Zt', XYWhite: 'Zw', XYMode: 'Zh', XYPaint: 'Zp',
  XYLinked: 'Zj', XYMerge: 'Zg', XYSync: 'Zs', XYTap: 'Zq',
  XYWave: 'Zf', XYLayers: 'Zo', XYWake: 'Zn', XYBrush: 'Zc', XYSyncStep: 'Ze',
  JoyDraw: 'Jd', JoyTap: 'Ja', JoyTouch: 'Jh', JoyReturn: 'Jr', JoyMove: 'Jm', JoyLatch: 'Jl',
  JoyX: 'Jx', JoyY: 'Jy', JoyFromX: 'Ju', JoyFromY: 'Jv', JoyFactory: 'Jf', JoySenders: 'Js'
}));
const packedGlobals = new Set(privateGlobals.values());
// Dual XY reserves these named table keys for its voice records across events.
const voiceFields = new Map(Object.entries({
  pixels: 'p', ink: 'i', color: 'c', send: 's', draw: 'd', rawX: 'u', rawY: 'v',
  distance: 'k', x: 'x', y: 'y', radius: 'r', start: 't'
}));
const allowed = aliases('global', ['led_address_get', 'led_animation_phase_rate_type', 'led_color', 'led_color_min', 'led_color_mid', 'led_color_max', 'led_value', 'midi_send', 'timer_start', 'micros', 'page_current', 'page_load', 'page_next']);
for (const name of ['self', 'next', 'ipairs', 'math', ...privateGlobals.keys()]) allowed.add(name);
const methods = aliases('touch', ['touch_x_min', 'touch_y_min', 'touch_x_max', 'touch_y_max']);

function isTouchElement(node) {
  return node.type === 'IndexExpression' && node.base.name === 'ele' && !node.base.isLocal &&
    node.index.type === 'NumericLiteral' && node.index.value === 0;
}

function inspectEvent(script, compactVoiceFields = false) {
  const identifiers = [];
  const touchTimerTargets = new Set();
  const fields = new Map();
  const ast = luaparse.parse(script, {
    luaVersion: '5.3', scope: true, ranges: true,
    onCreateNode(node) {
      if (node.type === 'Identifier') identifiers.push(node);
      if (node.type === 'TableKeyString') {
        const field = node.key.name;
        fields.set(node.key, compactVoiceFields ? voiceFields.get(field) ?? field : field);
      }
      if (node.type === 'IndexExpression' && !isTouchElement(node) && !node.base.isLocal &&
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
        if (node.base.name === 'math' && node.indexer === '.' && ['abs', 'floor', 'min', 'max'].includes(field)) return;
        if (isTouchElement(node.base) && node.indexer === ':' && field === 'tim') {
          touchTimerTargets.add(node.base.base);
          return;
        }
        const ok = node.indexer === ':' ? methods.has(field) || ['tim', 'map'].includes(field) : ['touch_cb', 'joystickControl'].includes(field);
        if (node.base.name !== 'self' || !ok) throw new Error('Unsupported device member: ' + field);
      }
    }
  });
  for (const id of identifiers) {
    if (id.name === 'ele' && id.isLocal === false && !touchTimerTargets.has(id)) {
      throw new Error('Unsupported device element access');
    }
  }
  for (const { name } of ast.globals) {
    if (name === 'ele' && touchTimerTargets.size) continue;
    if (!allowed.has(name)) throw new Error('Unsupported device global: ' + name);
  }
  return { identifiers, fields };
}

export function validateTouchSetup(script) {
  inspectEvent(script);
}

function withoutComments(source) {
  const { comments } = luaparse.parse(source, { luaVersion: '5.3', ranges: true });
  for (const { range: [start, end] } of comments.reverse()) {
    source = source.slice(0, start) + ' ' + source.slice(end);
  }
  return source;
}

export function packEvent(source, { compactVoiceFields = false } = {}) {
  let script = GridScript.compressScript('--[[@cb]]\n' + withoutComments(source));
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

function settingsValidator(schema) {
  const validate = new Ajv({ ownProperties: true }).compile(schema);
  return (value, label) => {
    if (validate(value)) return;
    const error = validate.errors[0];
    throw new Error(label + (error.instancePath || '') + ': ' + error.message +
      (error.params.additionalProperty ? ' (' + error.params.additionalProperty + ')' : ''));
  };
}

async function readConfig(path) {
  const text = await readFile(path, 'utf8');
  try { return JSON.parse(text); }
  catch (error) { throw new Error(path + ': ' + error.message); }
}

async function readSettings(dir, configPath) {
  const [defaults, schema] = await Promise.all([json(dir + 'defaults.json'), json(dir + 'config.schema.json')]);
  const check = settingsValidator(schema);
  check(defaults, 'Factory settings');
  let settings = defaults;
  if (configPath !== undefined) {
    const overrides = await readConfig(configPath);
    check(overrides, String(configPath));
    settings = overlay(defaults, overrides);
  }

  return settings;
}

async function dualXY(dir, configPath) {
  const settings = await readSettings(dir, configPath);
  const [systemSource, touchSource, systemTimer, touchTimer, utility] = await Promise.all(
    ['system-setup', 'touch-setup', 'system-timer', 'touch-timer', 'system-utility'].map(name => read(dir + name + '.lua'))
  );
  // Compile validated settings into literals; no config object is uploaded.
  const gridSide = 9;
  const lastAxis = gridSide - 1;
  const rippleStart = 2;
  const rippleEnd = Math.round(Math.hypot(lastAxis, lastAxis)); // Outermost circular ring on the grid.
  const literals = {
    GRID_SIDE: gridSide,
    GRID_LAST_AXIS: lastAxis,
    GRID_LAST_CELL: gridSide ** 2 - 1,
    GRID_LAST_ROW_START: gridSide * lastAxis,
    RIPPLE_START: rippleStart,
    RIPPLE_END: rippleEnd,
    RIPPLE_SPAN: rippleEnd - rippleStart,
    RIPPLE_SPAN_SQUARED: (rippleEnd - rippleStart) ** 2,
    FRAME_MS: 15,
    TRAIL_RETAIN: 70, // Retain 70% per frame.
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
  const scripts = new Map([['255/0', systemSource], ['0/0', touchSource], ['255/6', systemTimer],
    ['0/6', touchTimer], ['255/4', utility]]);
  for (const [key, source] of scripts) {
    scripts.set(key, packEvent(compile(source), { compactVoiceFields: true }));
  }

  return { scripts };
}

async function joystickXY(dir, configPath) {
  const settings = await readSettings(dir, configPath);
  const { axisMode } = settings;
  const modes = new Set(Object.values(axisMode));
  const [display, control, install, split, centered] = await Promise.all([
    read(dir + 'display.lua'), read(dir + 'control.lua'), read(dir + 'install.lua'),
    modes.has('split') ? read(dir + 'split.lua') : '',
    modes.has('centered') ? read(dir + 'centered.lua') : ''
  ]);
  const [touch, mode, gesture, spring] = await Promise.all(
    ['touch', 'mode', 'gesture', 'spring'].map(name => read(dir + name + '.lua'))
  );
  function sender(axis, first, second) {
    const a = settings[first], b = settings[second];
    const output = ({ channel, cc }) => `output(${channel - 1}, ${cc})`;
    if (axisMode[axis] === 'split') return `split(${output(a)}, ${output(b)})`;
    if (a.channel !== b.channel || a.cc !== b.cc) {
      throw new Error(`axisMode.${axis}: centered requires ${first} and ${second} to use the same channel and CC`);
    }
    return `centered(${output(a)})`;
  }
  function guides(geometry, border = '') {
    // Each ramp runs from 0 (orange) to 24 (cyan). The crossing is painted separately.
    const ramp = (axis, offset) => axisMode[axis] === 'split'
      ? `abs(${offset}) * ${geometry.splitStep}`
      : `(${offset} + ${geometry.MIDDLE}) * ${geometry.centeredStep}`;
    // Scale both Dual XY hues to the same guide brightness; leave the white outline independent.
    const guidePeak = 51; // 20% of 255. Both source colours peak at 220.
    const orange = [guidePeak, Math.round(100 * guidePeak / 220), 0];
    const cyan = [0, Math.round(160 * guidePeak / 220), guidePeak];
    const midpoint = orange.map((value, i) => Math.round((value + cyan[i]) / 2));
    const crossing = modes.has('split') ? orange : midpoint;
    const terms = {
      ...geometry, LATCH_BORDER: border, X_RAMP: ramp('x', 'dx'), Y_RAMP: ramp('y', 'dy'),
      LATCH_MID_COLOR: border ? 'led_color_mid(address, 1, 20, 20, 20)' : '',
      CROSS_RGB: crossing.join(', '),
      ORANGE_R: orange[0], ORANGE_G: orange[1], CYAN_G: cyan[1], CYAN_B: cyan[2]
    };
    return display.replace(/\b[A-Z][A-Z_]+\b/g, key => terms[key] ?? key);
  }
  const senders = `local function makeSenders(output)
  ${split}
  ${centered}
  return ${sender('x', 'right', 'left')}, ${sender('y', 'up', 'down')}
end`;
  const surface = { SIDE: 9, MIDDLE: 4, LAST_CELL: 80, CENTRE_CELL: 40, centeredStep: 3, splitStep: 6, LED_CELL: 'index' };
  const border = `if latch and outline == 0 and col ~= 4 and row ~= 4 and
    (col == 0 or col == 8 or row == 0 or row == 8) then outline = 128 end`;
  const ranges = `self:touch_x_min(0) self:touch_y_min(0) self:touch_x_max(1023) self:touch_y_max(1023)`;
  const factory = handler => control.replace('MOVE_HANDLER', handler);
  const scripts = new Map([
    ['0/0', packEvent(`${guides(surface, border)} ${ranges} JoyDraw = draw JoyMove = JoyFactory(0, 0, 9, draw, JoySenders) self.touch_cb = JoyTouch`)],
    ['0/6', packEvent(spring.replaceAll('RETURN_US', String(settings.returnMs * 1000)))],
    ['255/0', packEvent(`self:tim() ${mode.replaceAll('RETURN_MS', String(settings.returnMs))}`)],
    ['255/4', packEvent(`${gesture} ${senders} JoySenders = makeSenders`)],
    ['255/6', packEvent(`${factory('move')} JoyFactory = control`)]
  ]);
  // The standalone touch preset preserves its touch-and-hold behavior without
  // replacing system events on the host page.
  const presetSetup = packEvent(`${guides(surface)} ${ranges} ${senders} self:tim()
    self.touch_cb = self.joystickControl(0, 0, 9, draw, makeSenders)`);
  const presetTimer = packEvent(`${touch} ${factory('touch(move)')} self.joystickControl = control`);
  const library = GridScript.compressScript(withoutComments(
    `local function display(left, top, size)
  local middle = size // 2
  ${guides({ SIDE: 'size', MIDDLE: 'middle', LAST_CELL: 'size * size - 1', CENTRE_CELL: 'middle * (size + 1)', centeredStep: '(12 // middle)', splitStep: '(24 // middle)', LED_CELL: 'left + col + 9 * (top + row)' })}
  return draw
end
${senders}
${touch}
${factory('move')}
${install}`
  )) + '\n';
  return { scripts, library, presetSetup, presetTimer };
}

async function placeholder(dir, configPath) {
  if (configPath !== undefined) throw new Error('placeholder has no --config settings');
  // Override the factory touch drawing and timer debug prints, but keep side-button navigation.
  const empty = packEvent('');
  const scripts = new Map([
    ['0/0', packEvent(await read(dir + 'touch-setup.lua'))],
    ['0/6', empty], ['255/0', empty], ['255/6', empty]
  ]);
  return { scripts };
}

async function addProgramChanges(scripts, option) {
  const settings = option === true ? {} : await readConfig(option);
  const schema = await json('src/program-changes/config.schema.json');
  settingsValidator(schema)(settings, String(option));
  const routes = [];
  for (const slot of [1, 2, 3, 4]) {
    const { channel = settings.channel ?? 1, bank = settings.bank,
      bankLsb = settings.bankLsb, pc = slot } = settings.slots?.[slot] ?? {};
    const cue = (channel - 1) * 128 + pc;
    // Reserve bank index 0 for any bank, including no Bank Select at all.
    const bankIndex = bank === undefined && bankLsb === undefined
      ? 0 : 1 + (bank ?? 0) * 128 + (bankLsb ?? 0);
    const conflict = routes.findIndex(route => route.cue === cue &&
      (route.bankIndex === 0 || bankIndex === 0 || route.bankIndex === bankIndex));
    if (conflict !== -1) throw new Error(option + ': slots ' + (conflict + 1) + ' and ' + slot + ' have overlapping MIDI cues');
    routes.push({ cue, bankIndex });
  }
  const source = withoutComments(await read('src/program-changes/handler.lua'));
  const content = GridScript.compressScript(source);
  const hash = createHash('sha256').update(content).digest('hex').slice(0, 12);
  const name = 'zpc_' + hash;
  // Each bank has 16 channels × 128 programs. See handler.lua.
  const keys = routes.map(({ cue, bankIndex }) => bankIndex * 2048 + cue);
  const args = '(self,{' + keys.join(',') + '})';
  const setup = scripts.get('255/0') + " require('/0'..gpc()..'/" + name + "')" + args;
  scripts.set('255/0', setup);
  // The same listener can be pasted into a third-party page without a file dependency.
  const snippet = GridScript.compressScript(source.replace(/^\s*return function/, 'local function install') + ' install' + args);
  return { file: { name: name + '.lua', content }, snippet };
}

const builders = new Map([['dual-xy', dualXY], ['joystick-xy', joystickXY], ['placeholder', placeholder]]);

export async function buildArtifacts(profileName, configPath, programChanges) {
  const build = builders.get(profileName);
  if (!build) throw new Error('Unknown profile: ' + profileName);
  const dir = 'src/' + profileName + '/';
  const [meta] = await Promise.all([json(dir + 'profile.json'), initLuaFormatter()]);
  const { scripts, library, presetSetup, presetTimer } = await build(dir, configPath);
  const addon = programChanges === undefined ? null : await addProgramChanges(scripts, programChanges);
  const configs = [];
  grid.get_module_element_list('ZONA').forEach((type, controlElementNumber) => {
    if (!type) return;
    const events = grid.get_element_events(type).map(({ value, defaultConfig }) => {
      const config = scripts.get(controlElementNumber + '/' + value) ?? defaultConfig;
      if (/[^ -~]/.test(config) || config.length >= grid.getProperty('CONFIG_LENGTH')) {
        throw new Error('Invalid event payload (' + config.length + ' bytes) for element ' + controlElementNumber + ', event ' + value);
      }
      // Firmware appends EFN restoration inside the event function, even after user code.
      luaparse.parse('return function(self) local _efn = EFN; ' + config + ' EFN = _efn end', { luaVersion: '5.3' });
      return { event: value, config };
    });
    configs.push({ controlElementNumber, events });
  });
  const profile = {
    ...meta, type: 'ZONA', version: { major: '1', minor: '7', patch: '3' },
    configType: 'profile', configs, files: [], virtualPath: ''
  };
  const result = { profile };
  if (addon) {
    // Editor identifies profiles by ID. Importing an enhanced build must
    // not replace the stock entry in the user's library.
    const variantIds = {
      'dual-xy': 'e056fa8a-6fc4-4cd4-a665-8bb74ff653d6',
      'joystick-xy': '3d3ee17c-a11f-4830-9311-af77305edcd8',
      placeholder: '81f27b0c-d09c-428c-b5f3-b8bf1a0eef8e'
    };
    profile.id = variantIds[profileName];
    profile.name += ' + Program Changes';
    profile.files.push(addon.file);
    result.programChangeSnippet = addon.snippet;
  }
  if (!library) return result;
  if ([presetSetup, presetTimer].some(script => script.length >= grid.getProperty('CONFIG_LENGTH'))) {
    throw new Error('Standalone touch preset exceeds the event limit: ' + [presetSetup.length, presetTimer.length]);
  }
  const preset = {
    ...profile, name: meta.name, files: [], description: 'A standalone touch-and-hold MIDI joystick.', id: '3bd9a26c-4013-4e0a-9826-ae3111d7d1f9', type: 'touch', configType: 'preset',
    configs: { controlElementNumber: 0, events: [{ event: 0, config: presetSetup }, { event: 6, config: presetTimer }] }
  };
  return { ...result, preset, library };
}

export async function buildProfile(profileName, configPath, programChanges) {
  return (await buildArtifacts(profileName, configPath, programChanges)).profile;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { values, positionals, programChanges } = profileArgs({});
  if (positionals.length > 1) throw new Error('Use npm run build -- [profile] [--config <path>] [--program-changes [path]]');
  const profileName = positionals[0] ?? 'dual-xy';
  const { profile, preset, library, programChangeSnippet } = await buildArtifacts(profileName, values.config, programChanges);
  const custom = values.config !== undefined || programChanges !== undefined;
  const outputs = [[(custom ? 'build/' : 'profiles/') + profileName + '.json', JSON.stringify(profile, null, 2) + '\n']];
  if (programChangeSnippet) outputs.push(['build/program-changes.lua', programChangeSnippet + '\n']);
  if (preset) {
    const folder = custom ? 'build/' : 'presets/';
    outputs.push([folder + profileName + '.preset.json', JSON.stringify(preset, null, 2) + '\n'],
      [folder + 'joystick_xy.lua', library]);
  }
  const inputs = [values.config, programChanges].filter(value => typeof value === 'string').map(path => pathToFileURL(path).href);
  if (outputs.some(([path]) => inputs.includes(new URL(path, root).href))) {
    throw new Error('The config path must differ from the build output');
  }
  for (const [path, content] of outputs) {
    const file = new URL(path, root);
    await mkdir(new URL('.', file), { recursive: true });
    await writeFile(file, content);
    console.log(path);
  }
  const elements = grid.get_module_element_list(profile.type);
  const max = grid.getProperty('CONFIG_LENGTH') - 1;
  for (const { controlElementNumber, events } of profile.configs) {
    const type = elements[controlElementNumber];
    const names = grid.get_element_events(type);
    const sizes = events.map(({ event, config }) => names.find(e => e.value === event).desc + ' ' + config.length + '/' + max);
    console.log(type + ': ' + sizes.join(', ') + ' bytes');
  }
}
