import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import fengari from 'fengari';
import { buildArtifacts } from '../../tools/build-profile.mjs';

const root = new URL('../../', import.meta.url);
const read = path => readFile(new URL(path, root), 'utf8');
const factory = await buildArtifacts('joystick-xy');

test('profile and Editor exports match the build and share the touch events', async () => {
  const { profile, preset, library } = factory;
  assert.deepEqual(JSON.parse(await read('profiles/joystick-xy.json')), profile);
  assert.deepEqual(JSON.parse(await read('presets/joystick-xy.preset.json')), preset);
  assert.equal(await read('presets/joystick_xy.lua'), library);
  assert.equal(preset.configType, 'preset');
  assert.equal(preset.type, 'touch');
  assert.deepEqual(preset.configs, profile.configs[0]);
  assert.notEqual(profile.id, preset.id);
});

async function play({ preset, library }, scenario) {
  const { lua, lauxlib, lualib, to_jsstring, to_luastring } = fengari;
  const state = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(state);
  for (const [key, source] of [['setup', preset.configs.events[0].config],
    ['timer', preset.configs.events[1].config], ['library', library]]) {
    lua.lua_pushstring(state, to_luastring(source));
    lua.lua_setglobal(state, to_luastring(key));
  }
  const code = await read('tests/joystick-xy/device.lua') + '\n' + scenario;
  const status = lauxlib.luaL_dostring(state, to_luastring(code));
  if (status !== lua.LUA_OK) assert.fail(to_jsstring(lua.lua_tostring(state, -1)));
}

test('pickup, release, edge clipping and centre crossings work on the packed preset', async () => {
  await play(factory, `
    self:ini()
    checkGrid(4, 4)
    self:touch_cb(0, 4, 0, 0) -- A miss cannot swipe into ownership.
    self:touch_cb(0, 1, 512, 512)
    self:touch_cb(0, 1, 700, 512)
    self:touch_cb(0, 5, 700, 512)
    expect("")
    self:touch_cb(0, 4, 512, 512)
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
    self:touch_cb(1, 4, 512, 512)
    self:touch_cb(0, 1, 1023, 0)
    expect("1/16:127,1/17:127")
    checkGrid(8, 0)
    self:touch_cb(0, 1, 0, 1023)
    expect("1/16:0,1/18:127,1/17:0,1/19:127")
    self:touch_cb(0, 5, 0, 1023)
    self:touch_cb(1, 1, 0, 900)
    expect("")
    checkGrid(0, 8)
    self:touch_cb(1, 5, 0, 900)
    self:touch_cb(2, 4, 0, 1023)
    expect("1/16:0,1/18:127,1/17:0,1/19:127")
    self:touch_cb(2, 1, 511, 511)
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
    self:touch_cb(2, 3, 511, 511)
    self:touch_cb(3, 9, 512, 512) -- Down/up in one report; never sticks.
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
    self:touch_cb(3, 1, 10, 20)
    expect("")
    checkGrid(4, 4)
  `);
});

test('a quick pickup sends the resolved position once, not the previous position', async () => {
  await play(factory, `
    self:ini()
    self:touch_cb(0, 9, 576, 447) -- This near-centre diagonal tap used to send two CCs at 2.
    expect("1/18:0,1/16:0,1/19:0,1/17:0")
    self:touch_cb(0, 9, 640, 512) -- Right of the held centre, but within reach.
    expect("1/18:0,1/16:13,1/19:0,1/17:0")
    self:touch_cb(1, 4, 640, 512)
    expect("1/18:0,1/16:13,1/19:0,1/17:0")
    self:touch_cb(1, 4, 640, 512) -- Already claimed.
    self:touch_cb(1, 1, 640, 512)
    self:touch_cb(2, 9, 640, 512)
    self:touch_cb(1, 5, 640, 512)
    expect("")
  `);
});

test('each direction stays at zero near centre, then follows the Dual XY taper', async () => {
  await play(factory, `
    self:ini()
    self:touch_cb(0, 4, 512, 512)
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
    for _, direction in ipairs({{1,0,16}, {-1,0,18}, {0,-1,17}, {0,1,19}}) do
      local dx, dy, cc = table.unpack(direction)
      local function move(magnitude)
        local raw = math.floor(511.5 + magnitude * 511.5 / 127 + 0.5)
        local function position(sign)
          if sign < 0 then return 1023 - raw end
          return sign > 0 and raw or 512
        end
        self:touch_cb(0, 1, position(dx), position(dy))
      end
      move(17)
      expect("")
      for _, point in ipairs({{18,1}, {21,2}, {32,13}, {64,64}, {96,115}, {127,127}}) do
        move(point[1])
        expect("1/" .. cc .. ":" .. point[2])
      end
      move(17)
      local xZeros = dx > 0 and "1/18:0,1/16:0" or "1/16:0,1/18:0"
      local yZeros = dy > 0 and "1/17:0,1/19:0" or "1/19:0,1/17:0"
      expect(xZeros .. "," .. yZeros)
      move(0)
      expect("")
    end
  `);
});

test('partial overrides apply to preset and regional library; sizes and inputs are checked', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'joystick-xy-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const path = join(dir, 'config.json');
  await writeFile(path, JSON.stringify({ up: { channel: 16 }, left: { cc: 127 }, proximityRadius: 8 }));
  const custom = await buildArtifacts('joystick-xy', path);
  await play(custom, `
    self:ini()
    self:touch_cb(0, 4, 580, 512) -- Just outside the configured 8/127 radius.
    self:touch_cb(0, 1, 0, 0)
    self:touch_cb(0, 5, 0, 0)
    expect("")
    self:touch_cb(1, 4, 512, 512)
    expect("1/16:0,1/127:0,1/19:0,16/17:0")
    self:touch_cb(1, 1, 0, 0)
    expect("1/127:127,16/17:127")
    pixels = {}
    local received = 0
    local zones = {touch = function(pad) assert(not pad.touch_pop) received = received + 1 end}
    assert(load(library))()(self, 2, 1, 5, zones)
    assert(pixels[0] == nil and pixels[4 + 3 * 9] == 0 and pixels[5 + 3 * 9] == 255)
    self:touch_cb(2, 4, 100, 250) -- Neighbouring zone.
    self:touch_cb(2, 5, 100, 250)
    expect("")
    self:touch_cb(0, 4, 512, 398)
    expect("1/16:0,1/127:0,1/19:0,16/17:0")
    self:touch_cb(0, 1, 0, 0) -- Leaving a captured region clamps to its edges.
    expect("1/127:127,16/17:127")
    assert(pixels[2 + 9] == 0 and pixels[3 + 9] == 255 and pixels[0] == nil)
    self:touch_cb(0, 1, 512, 0) -- X alone returns to zero.
    expect("1/127:0")
    self:touch_cb(0, 1, 512, 398) -- Both axes are now neutral.
    expect("1/16:0,1/127:0,1/19:0,16/17:0")
    self:touch_cb(0, 1, 513, 399)
    self:touch_cb(0, 5, 513, 399)
    expect("")
    assert(received == 8 and pixels[4 + 3 * 9] == 0 and pixels[0] == nil)
  `);
  for (const invalid of [{ up: { channel: 0 } }, { left: { cc: 128 } }, { proximityRadius: 65 }, { color: 0 }]) {
    await writeFile(path, JSON.stringify(invalid));
    await assert.rejects(buildArtifacts('joystick-xy', path), /config.json/);
  }
  await writeFile(path, JSON.stringify(Object.fromEntries(['left', 'up', 'right', 'down'].map(
    direction => [direction, { channel: 16, cc: 127 }]
  ).concat([['proximityRadius', 64]]))));
  const largest = await buildArtifacts('joystick-xy', path);
  assert.ok(largest.preset.configs.events.every(({ config }) => config.length <= 908));
});
