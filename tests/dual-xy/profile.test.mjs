import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import fengari from 'fengari';
import { initLuaFormatter } from '@intechstudio/grid-protocol';
import { buildProfile, packEvent, validateTouchSetup } from '../../tools/build-profile.mjs';

const profile = JSON.parse(await readFile(new URL('../../profiles/dual-xy.json', import.meta.url), 'utf8'));

test('checked-in profile matches build, including all five events', async () => {
  assert.deepEqual(await buildProfile('dual-xy'), profile);
  assert.deepEqual(profile.configs.map(c => [c.controlElementNumber, ...c.events.map(e => e.event)]), [[0, 0, 6], [255, 0, 4, 6]]);
});

test('build rejects unknown globals and element methods', () => {
  assert.throws(() => validateTouchSetup('fake_led(1)'), /Unsupported/);
  assert.throws(() => validateTouchSetup('self:fake_led(1)'), /Unsupported/);
});

test('packing preserves table keys, strings and locals that shadow a packed global', async () => {
  await initLuaFormatter();
  const script = packEvent(`
    XYA = 7
    local Za = 1 -- a source comment must not consume the rest of the event
    local values = {XYA = 3}
    return XYA + Za + values['XYA']
  `);
  const { lua, lauxlib, to_luastring } = fengari;
  const state = lauxlib.luaL_newstate();
  assert.equal(lauxlib.luaL_dostring(state, to_luastring(script)), lua.LUA_OK);
  assert.equal(lua.lua_tointeger(state, -1), 11);
});

test('packed Lua drives the expected MIDI and LEDs', async () => {
  const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari;
  const state = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(state);
  for (const [element, event, binding] of [[255, 4, 'system_utility'], [255, 6, 'system_timer'], [255, 0, 'system_setup'], [0, 6, 'touch_timer'], [0, 0, 'setup']]) {
    const config = profile.configs.find(c => c.controlElementNumber === element).events.find(e => e.event === event).config;
    lua.lua_pushstring(state, to_luastring(config));
    lua.lua_setglobal(state, to_luastring(binding));
  }
  const defaults = JSON.parse(await readFile(new URL('../../presets/dual-xy/defaults.json', import.meta.url), 'utf8'));
  for (const [name, value] of Object.entries({ decay_percent: defaults.trailDecayPercent, cutoff: defaults.trailCutoff })) {
    lua.lua_pushinteger(state, value);
    lua.lua_setglobal(state, to_luastring(name));
  }
  const fixture = await readFile(new URL('gesture.lua', import.meta.url), 'utf8');
  const status = lauxlib.luaL_dostring(state, to_luastring(fixture));
  if (status !== lua.LUA_OK) assert.fail(to_jsstring(lua.lua_tostring(state, -1)));
});
