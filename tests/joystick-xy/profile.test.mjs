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

test('profile and Editor exports match the build and fit the event limit', async () => {
  const { profile, preset, library } = factory;
  assert.deepEqual(JSON.parse(await read('profiles/joystick-xy.json')), profile);
  assert.deepEqual(JSON.parse(await read('presets/joystick-xy.preset.json')), preset);
  assert.equal(await read('presets/joystick_xy.lua'), library);
  assert.equal(preset.configType, 'preset');
  assert.equal(preset.type, 'touch');
  assert.ok(preset.configs.events.every(({ config }) => config.length <= 908));
  assert.notEqual(profile.id, preset.id);
});

async function play({ profile, preset, library }, scenario, wholeProfile = false) {
  const { lua, lauxlib, lualib, to_jsstring, to_luastring } = fengari;
  const state = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(state);
  const touchEvents = wholeProfile ? profile.configs[0].events : preset.configs.events;
  const system = profile.configs.find(element => element.controlElementNumber === 255);
  for (const [key, source] of [['setup', touchEvents[0].config], ['timer', touchEvents[1].config],
    ['sysSetup', system.events[0].config], ['utility', system.events[1].config],
    ['sysTimer', system.events[2].config], ['library', library]]) {
    lua.lua_pushstring(state, to_luastring(source));
    lua.lua_setglobal(state, to_luastring(key));
  }
  const code = await read('tests/joystick-xy/device.lua') + '\n' + scenario;
  const status = lauxlib.luaL_dostring(state, to_luastring(code));
  if (status !== lua.LUA_OK) assert.fail(to_jsstring(lua.lua_tostring(state, -1)));
}

test('snap on touch, release, edge clipping and centre crossings work on the packed preset', async () => {
  await play(factory, `
    self:ini()
    checkGrid(4, 4)
    self:touch_cb(0, 4, 0, 0)
    expect("1/16:0,1/18:127,1/19:0,1/17:127")
    self:touch_cb(0, 5, 0, 0)
    checkGrid(0, 0)
    self:touch_cb(0, 9, 1023, 1023) -- Jump straight to the opposite corner.
    expect("1/18:0,1/16:127,1/17:0,1/19:127")
    checkGrid(8, 8)
    self:touch_cb(0, 1, 512, 512)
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

test('a quick tap sends the resolved position once, not the previous position', async () => {
  await play(factory, `
    self:ini()
    self:touch_cb(0, 9, 576, 447) -- This near-centre diagonal tap used to send two CCs at 2.
    expect("1/18:0,1/16:0,1/19:0,1/17:0")
    self:touch_cb(0, 9, 640, 512)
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
    self:touch_cb(0, 9, 1023, 1023) -- A legacy pickup radius must not limit taps.
    expect("1/127:0,1/16:127,16/17:0,1/19:127")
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
    self:touch_cb(2, 1, 512, 398) -- Sliding in does not claim the joystick.
    self:touch_cb(2, 5, 512, 398)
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
    assert(received == 9 and pixels[4 + 3 * 9] == 0 and pixels[0] == nil)
  `);
  for (const invalid of [{ up: { channel: 0 } }, { left: { cc: 128 } }, { proximityRadius: 65 }, { returnMs: 0 }, { returnMs: 5001 }, { returnMs: 2.5 }, { color: 0 }]) {
    await writeFile(path, JSON.stringify(invalid));
    await assert.rejects(buildArtifacts('joystick-xy', path), /config.json/);
  }
  await writeFile(path, JSON.stringify(Object.fromEntries(['left', 'up', 'right', 'down'].map(
    direction => [direction, { channel: 16, cc: 127 }]
  ).concat([['proximityRadius', 64]]))));
  const largest = await buildArtifacts('joystick-xy', path);
  assert.ok(largest.preset.configs.events.every(({ config }) => config.length <= 908));
});

test('all axis-mode combinations preserve touch claims, centre snapshots and MIDI polarity', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'joystick-xy-modes-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const path = join(dir, 'config.json');
  for (const x of ['split', 'centered']) for (const y of ['split', 'centered']) {
    const left = { channel: 16, cc: 126 }, down = { channel: 16, cc: 124 };
    await writeFile(path, JSON.stringify({
      axisMode: { x, y }, proximityRadius: 64, left, down,
      right: x === 'centered' ? left : { channel: 16, cc: 127 },
      up: y === 'centered' ? down : { channel: 16, cc: 125 }
    }));
    const custom = await buildArtifacts('joystick-xy', path);
    const centre = [
      x === 'centered' ? '16/126:63' : '16/127:0,16/126:0',
      y === 'centered' ? '16/124:63' : '16/124:0,16/125:0'
    ].join(',');
    const topRight = [
      x === 'centered' ? '16/126:127' : '16/127:127',
      y === 'centered' ? '16/124:127' : '16/125:127'
    ].join(',');
    const bottomLeft = [
      x === 'centered' ? '16/126:0' : '16/127:0,16/126:127',
      y === 'centered' ? '16/124:0' : '16/125:0,16/124:127'
    ].join(',');
    for (const setup of ['self:ini()', 'assert(load(library))()(self, 0, 0, 9)']) {
      await play(custom, `
        ${setup}
        local orange, midpoint, cyan = 0x331700, 0x1a1e1a, 0x002533
        local crossing = ${x === 'centered' && y === 'centered' ? 'midpoint' : 'orange'}
        local leftTip = ${x === 'centered' ? 'orange' : 'cyan'}
        local bottomTip = ${y === 'centered' ? 'orange' : 'cyan'}
        assert(colorAt(40) == crossing and colorAt(41) == 0xffffff)
        assert(colorAt(36) == leftTip and colorAt(44) == cyan)
        assert(colorAt(76) == bottomTip and colorAt(4) == cyan)
        assert(colorAt(38) == ${x === 'centered' ? '0x261b0d' : 'midpoint'})
        assert(colorAt(58) == ${y === 'centered' ? '0x261b0d' : 'midpoint'})
        assert(colorAt(42) == ${x === 'centered' ? '0x0d2226' : 'midpoint'})
        assert(colorAt(22) == ${y === 'centered' ? '0x0d2226' : 'midpoint'})
        -- The hole shows its own cell; the old outline restores the guide behind it.
        self:touch_cb(1, 4, 512, 512)
        self:touch_cb(1, 1, 0, 512)
        assert(colorAt(36) == leftTip and colorAt(37) == 0xffffff and colorAt(40) == crossing)
        self:touch_cb(1, 1, 0, 0)
        assert(colorAt(0) == 0 and colorAt(36) == leftTip)
        ${x === 'split' ? 'assert(colorAt(39) == 0x261b0d and colorAt(41) == 0x261b0d and colorAt(43) == 0x0d2226)' : ''}
        ${y === 'split' ? 'assert(colorAt(31) == 0x261b0d and colorAt(49) == 0x261b0d and colorAt(67) == 0x0d2226)' : ''}
        self:touch_cb(1, 1, 512, 512)
        self:touch_cb(1, 5, 512, 512)
        messages = {}
        self:touch_cb(0, 4, 512, 512)
        expect("${centre}")
        self:touch_cb(0, 1, 1023, 0)
        expect("${topRight}")
        self:touch_cb(0, 1, 0, 1023)
        expect("${bottomLeft}")
        self:touch_cb(0, 1, 512, 512)
        expect("${centre}")
        self:touch_cb(0, 1, 513, 510)
        self:touch_cb(0, 5, 513, 510)
        expect("")
      `);
    }
  }
});

test('centered axes require matching MIDI destinations after defaults are applied', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'joystick-xy-settings-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const path = join(dir, 'config.json');
  for (const [config, error] of [
    [{ axisMode: { x: 'centered' } }, /axisMode.x.*same channel and CC/],
    [{ axisMode: { y: 'centered' }, down: { cc: 17, channel: 16 } }, /axisMode.y.*same channel and CC/],
    [{ axisMode: { x: 'linear' } }, /config.json/],
    [{ axisMode: { z: 'centered' } }, /config.json/]
  ]) {
    await writeFile(path, JSON.stringify(config));
    await assert.rejects(buildArtifacts('joystick-xy', path), error);
  }
  await writeFile(path, JSON.stringify({ axisMode: { x: 'centered' }, left: { cc: 16 } }));
  await play(await buildArtifacts('joystick-xy', path), `
    self:ini()
    self:touch_cb(0, 4, 512, 512)
    expect("1/16:63,1/19:0,1/17:0")
    self:touch_cb(0, 1, 640, 512)
    expect("1/16:70")
    self:touch_cb(0, 1, 383, 512)
    expect("1/16:57")
  `);
});

test('Momentary captures the visible Control, eases back and can be caught mid-return', async () => {
  await play(factory, `
    startProfile()
    self:touch_cb(1, 4, 0, 0)
    self:touch_cb(1, 1, 512, 512) -- A miss cannot swipe into ownership.
    self:touch_cb(1, 3, 512, 512)
    expect("")
    self:touch_cb(0, 4, 640, 512) -- Grab the outline without changing the value.
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
    self:touch_cb(0, 1, 640, 512)
    expect("")
    self:touch_cb(0, 1, 1023, 0)
    expect("1/16:127,1/17:127")
    self:touch_cb(0, 5, 1023, 0)
    assert(pending == 15)
    tick(31250)
    checkGrid(8, 0) -- A quarter of the time moves just 1/16 of the distance.
    tick(31250)
    checkGrid(7, 1)
    self:touch_cb(3, 4, 895, 128) -- Catch the moving Control.
    messages = {}
    tick(125000)
    checkGrid(7, 1)
    expect("")
    assert(not pending)
    self:touch_cb(3, 3, 895, 128)
    tick(125000)
    checkGrid(4, 4)
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
    assert(not pending)
  `, true);
});

test('empty-space double-taps toggle Latch without interrupting a held Control', async () => {
  await play(factory, `
    startProfile()
    local function tap(x, y) self:touch_cb(1, 9, x, y) end
    self:touch_cb(0, 4, 512, 512)
    self:touch_cb(0, 1, 1023, 512)
    messages = {}
    tap(1023, 512) tap(1023, 512) -- On the Control.
    tap(0, 0)
    now = now + 400000
    tap(0, 0) -- Too late.
    assert(pixels[0] == 0)
    self:touch_cb(1, 4, 0, 0)
    self:touch_cb(1, 1, 0, 512) -- A swipe isn't a tap.
    self:touch_cb(1, 5, 0, 512)
    tap(0, 0)
    assert(pixels[0] == 0)
    self:touch_cb(1, 4, 0, 0)
    self:touch_cb(1, 5, 0, 0)
    for _, cell in ipairs({0, 8, 72, 80}) do assert(colorAt(cell) == 0x141414) end
    assert(colorAt(4) == guides[4] and colorAt(36) == guides[36])
    assert(colorAt(43) == 0xffffff) -- The Control outline still takes priority.
    expect("")
    self:touch_cb(0, 5, 1023, 512)
    assert(not pending)
    tap(512, 512) -- A single tap cannot move or unlatch it.
    expect("")
    self:touch_cb(2, 4, 1023, 512)
    expect("1/18:0,1/16:127,1/19:0,1/17:0")
    tap(0, 0) tap(0, 0)
    expect("")
    assert(pixels[0] == 0 and not pending)
    self:touch_cb(2, 3, 1023, 512)
    tick(125000)
    checkGrid(4, 4)
    expect("1/16:0,1/18:0,1/19:0,1/17:0")
  `, true);
});

test('Latch toggles with a free Control, other contacts, or a return in progress', async () => {
  await play(factory, `
    startProfile()
    local function double()
      self:touch_cb(1, 4, 0, 0)
      self:touch_cb(1, 5, 0, 0)
      self:touch_cb(2, 9, 0, 0)
    end
    self:touch_cb(3, 4, 1023, 0) -- Unrelated contact remains down.
    double()
    assert(colorAt(0) == 0x141414 and not pending)
    expect("") -- Arming Latch at startup must not send a MIDI snapshot.
    self:touch_cb(0, 4, 512, 512)
    self:touch_cb(0, 1, 1023, 512)
    self:touch_cb(0, 5, 1023, 512)
    self:touch_cb(3, 5, 1023, 0)
    assert(not pending)
    messages = {}
    double()
    assert(colorAt(0) == 0 and pending)
    expect("")
    tick(62500)
    checkGrid(7, 4)
    messages = {}
    double() -- Freeze the Control where the last spring frame put it.
    tick(125000) -- The queued timer must not resume the return.
    assert(colorAt(0) == 0x141414 and colorAt(42) == 0xffffff and not pending)
    expect("")
    double()
    tick(125000)
    checkGrid(4, 4)
  `, true);
});

test('configured spring duration returns a mixed joystick to 63 and zero', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'joystick-spring-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const path = join(dir, 'config.json');
  await writeFile(path, JSON.stringify({ returnMs: 600, axisMode: { x: 'centered' }, left: { cc: 16 } }));
  await play(await buildArtifacts('joystick-xy', path), `
    startProfile()
    self:touch_cb(0, 4, 512, 512)
    self:touch_cb(0, 1, 0, 1023)
    self:touch_cb(0, 3, 0, 1023)
    tick(300000)
    checkGrid(1, 7)
    messages = {}
    tick(300000)
    checkGrid(4, 4)
    expect("1/16:63,1/19:0,1/17:0")
    assert(not pending)
  `, true);
});
