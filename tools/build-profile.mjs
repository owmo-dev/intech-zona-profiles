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
const allowed = aliases('global', ['led_address_get', 'led_animation_type', 'led_animation_rate', 'led_animation_phase_rate_type', 'led_color', 'led_value', 'midi_send', 'timer_start']);
for (const name of ['self', 'next', 'ipairs', 'math', 'XYA', 'XYB', 'XYLatch',
  'XYMove', 'XYClosestIsA', 'XYWake', 'XYPhase', 'XYTicking', 'XYWhite', 'XYMode', 'XYPaint']) allowed.add(name);
const voiceFields = new Set(['layer', 'pixels', 'send', 'last_x', 'last_y', 'x', 'y', 'ox', 'oy', 'radius', 'ink']);
const methods = aliases('touch', ['touch_x_min', 'touch_y_min', 'touch_x_max', 'touch_y_max']);

export function validateTouchSetup(script) {
  const ast = luaparse.parse(script, {
    luaVersion: '5.3', scope: true,
    onCreateNode(node) {
      if (node.type === 'IndexExpression' && !node.base.isLocal &&
          !(node.base.base?.isLocal && ['pixels', 'ink'].includes(node.base.identifier?.name))) {
        throw new Error('Dynamic device lookup is not used by this preset');
      }
      if (node.type === 'MemberExpression') {
        const field = node.identifier.name;
        if (node.base.isLocal && node.indexer === '.' && voiceFields.has(field)) return;
        if (node.base.name === 'math' && node.indexer === '.' && ['abs', 'min', 'max'].includes(field)) return;
        // The setup invokes the system timer body once to install the drawing functions.
        const ok = node.indexer === ':' ? methods.has(field) || field === 'tim' : field === 'touch_cb';
        if (node.base.name !== 'self' || !ok) throw new Error('Unsupported device member: ' + field);
      }
    }
  });
  for (const { name } of ast.globals) {
    if (!allowed.has(name)) throw new Error('Unsupported device global: ' + name);
  }
}

export async function buildProfile(preset) {
  if (preset !== 'dual-xy') throw new Error('Unknown preset: ' + preset);
  const dir = 'presets/' + preset + '/';
  const [meta, settings, schema, systemSource, touchSource, systemTimer, touchTimer] = await Promise.all([
    json(dir + 'profile.json'), json(dir + 'defaults.json'), json(dir + 'config.schema.json'),
    read(dir + 'system-setup.lua'), read(dir + 'touch-setup.lua'),
    read(dir + 'system-timer.lua'), read(dir + 'touch-timer.lua')
  ]);
  const validate = new Ajv({ useDefaults: true }).compile(schema);
  if (!validate(settings)) throw new Error(JSON.stringify(validate.errors));

  const axes = { A_X: settings.x, A_Y: settings.y, B_X: settings.secondX, B_Y: settings.secondY };
  const mapped = systemSource.replace(/\b([AB]_[XY])_(CH|CC)\b/g, (_, axis, field) =>
    field === 'CH' ? axes[axis].channel - 1 : axes[axis].cc);
  const animation = touchTimer.replace(/\bTRAIL_RETAIN\b/g, 100 - settings.trailDecayPercent)
    .replace(/\bTRAIL_CUTOFF\b/g, settings.trailCutoff);
  await initLuaFormatter();
  const scripts = new Map([['255/0', mapped], ['0/0', touchSource], ['255/6', systemTimer], ['0/6', animation]]);
  for (const [key, source] of scripts) {
    const script = GridScript.compressScript('--[[@cb]]\n' + source);
    validateTouchSetup(script);
    scripts.set(key, script);
  }

  const configs = [];
  grid.get_module_element_list('ZONA').forEach((type, controlElementNumber) => {
    if (!type) return;
    const events = grid.get_element_events(type).map(({ value, defaultConfig }) => {
      const config = scripts.get(controlElementNumber + '/' + value) ?? defaultConfig;
      if (/[^ -~]/.test(config) || config.length >= grid.getProperty('CONFIG_LENGTH')) {
        throw new Error('Invalid event payload for element ' + controlElementNumber + ', event ' + value);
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
}
