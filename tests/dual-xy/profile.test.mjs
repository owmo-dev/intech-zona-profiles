import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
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
  assert.throws(() => validateTouchSetup('ele[1]:tim()'), /Dynamic device/);
  assert.throws(() => validateTouchSetup('ele[0]:tim() local other = ele'), /Unsupported/);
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

function runLua(profile, fixture) {
  const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari;
  const state = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(state);
  for (const [element, event, binding] of [[255, 4, 'system_utility'], [255, 6, 'system_timer'], [255, 0, 'system_setup'], [0, 6, 'touch_timer'], [0, 0, 'setup']]) {
    const config = profile.configs.find(c => c.controlElementNumber === element).events.find(e => e.event === event).config;
    lua.lua_pushstring(state, to_luastring(config));
    lua.lua_setglobal(state, to_luastring(binding));
  }
  const status = lauxlib.luaL_dostring(state, to_luastring(fixture));
  if (status !== lua.LUA_OK) assert.fail(to_jsstring(lua.lua_tostring(state, -1)));
}

test('packed Lua drives the expected MIDI and LEDs', async () => {
  runLua(profile, await readFile(new URL('gesture.lua', import.meta.url), 'utf8'));
});

async function configFile(t) {
  const dir = await mkdtemp(join(tmpdir(), 'dual-xy-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  return join(dir, 'override.json');
}

test('partial slot settings drive MIDI and all three palettes without changing factory settings', async t => {
  const path = await configFile(t);
  await writeFile(path, JSON.stringify({
    a: { color: '#aa00cc', x: { cc: 0 } },
    b: { color: '#00BB55', y: { channel: 16 } },
    l: { color: '#123456' }, proximityRadius: 8
  }));
  runLua(await buildProfile('dual-xy', path), `
    local function noop() end
    local colors, lit, midi = {[0] = {}, {}, {}}, {[0] = {}, {}, {}}, {}
    local api = {
      glpfs = noop, gtt = noop,
      glp = function(cell, layer, level) lit[layer][cell] = level end,
      math = math, next = next, ipairs = ipairs,
      glag = function(_, cell) return cell end,
      glc = function(cell, layer, r, g, b) colors[layer][cell] = r * 65536 + g * 256 + b end,
      gmicros = function() return 0 end,
      gms = function(ch, cmd, cc, value)
        assert(cmd == 176)
        midi[#midi + 1] = string.format('%d/%d:%d', ch + 1, cc, value)
      end
    }
    local function event(code) return assert(load(code, nil, 't', api)) end
    api.self = {map = event(system_utility), tim = event(system_timer)}
    api.ele = {[0] = {tim = event(touch_timer)}}
    event(system_setup)()
    assert(colors[1][6] == 0xb544cc and colors[2][2] == 0x3ebb77)
    local pad = {tim = event(touch_timer), txmi = noop, txma = noop, tymi = noop, tyma = noop}
    api.self = pad
    event(setup)()
    -- Sample each opening ring two LEDs in from its corner along the top or bottom row.
    for _, cell in ipairs({6, 74}) do assert(lit[1][cell] == 64 and not lit[2][cell]) end
    for _, cell in ipairs({2, 78}) do assert(lit[2][cell] == 64 and not lit[1][cell]) end
    assert(#midi == 0)
    pad:touch_cb(0, 4, 20, 30)
    pad:touch_cb(1, 4, 29, 30)
    assert(table.concat(midi, ',') == '1/0:4,1/17:116,2/18:10,16/19:116')
    assert(colors[1][10] == 0xaa00cc)
    pad:touch_cb(1, 1, 28, 30)
    assert(colors[1][10] == 0x123456)
    assert(colors[1][21] == 0x283f56)
    pad:touch_cb(0, 5, 20, 30)
    pad:touch_cb(1, 5, 28, 30)
    pad:touch_cb(0, 4, 50, 50)
    assert(colors[1][10] == 0xaa00cc)
  `);
  assert.deepEqual(await buildProfile('dual-xy'), profile);
});

test('largest slot settings fit; malformed and unknown settings fail before upload', async t => {
  const path = await configFile(t);
  const axis = { channel: 16, cc: 127 };
  const control = { color: '#ABCDEF', x: axis, y: axis };
  await writeFile(path, JSON.stringify({ a: control, b: control, l: { color: '#FEDCBA' }, proximityRadius: 64 }));
  const largest = await buildProfile('dual-xy', path);
  for (const row of largest.configs) for (const event of row.events) assert.ok(event.config.length <= 908);
  for (const bad of [null, [], { a: { color: 'red' } }, { b: { x: { channel: 0 } } },
    { a: { y: { cc: 128 } } }, { l: { x: {} } }, { proximityRadius: 7 }, { proximityRadius: 65 },
    { proximityRadius: 9.5 }, { trailDecayPercent: 30 }]) {
    await writeFile(path, JSON.stringify(bad));
    await assert.rejects(buildProfile('dual-xy', path), /override.json/);
  }
  await writeFile(path, '{');
  await assert.rejects(buildProfile('dual-xy', path), /override.json/);
});
