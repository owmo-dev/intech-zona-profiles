import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import test from 'node:test';
import fengari from 'fengari';
import { buildArtifacts } from '../tools/build-profile.mjs';
import { profileArgs } from '../tools/profile-args.mjs';

async function localPath(t) {
  const dir = await mkdtemp(join(tmpdir(), 'zona-pc-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  return join(dir, 'program-changes.json');
}

function runLua(code) {
  const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari;
  const state = lauxlib.luaL_newstate();
  try {
    lualib.luaL_openlibs(state);
    const status = lauxlib.luaL_dostring(state, to_luastring(code));
    if (status !== lua.LUA_OK) assert.fail(to_jsstring(lua.lua_tostring(state, -1)));
  } finally { lua.lua_close(state); }
}

test('explicit opt-in is independent of --config, --slot and argument order', () => {
  const opts = { slot: { type: 'string' } };
  const args = ['dual-xy', '--config', 'local/xy.json', '--slot', '3'];
  assert.equal(profileArgs(opts, args).programChanges, undefined);
  assert.equal(profileArgs(opts, [...args, '--program-changes']).programChanges, true);
  const custom = profileArgs(opts, ['dual-xy', '--program-changes', 'local/pc.json', ...args.slice(1)]);
  assert.equal(custom.programChanges, 'local/pc.json');
  assert.equal(custom.values.config, 'local/xy.json');
  assert.equal(custom.values.slot, '3');
  assert.deepEqual(custom.positionals, ['dual-xy']);
  assert.equal(profileArgs(opts, ['dual-xy', '--program-changes', '--slot', '4']).programChanges, true);
  assert.throws(() => profileArgs(opts, [...args, '--program-changes', '--program-changes']), /only once/);
});

test('both packed profiles load their page-local module; touch exports are unchanged', async () => {
  for (const name of ['dual-xy', 'joystick-xy']) {
    const stock = await buildArtifacts(name);
    const enhanced = await buildArtifacts(name, undefined, true);
    const { profile, programChangeSnippet } = enhanced;
    assert.notEqual(profile.id, stock.profile.id);
    assert.equal(stock.programChangeSnippet, undefined);
    assert.deepEqual(stock.profile.files, []);
    assert.deepEqual(enhanced.preset, stock.preset);
    assert.equal(enhanced.library, stock.library);
    const [file] = profile.files;
    const setupOf = p => p.configs.find(c => c.controlElementNumber === 255).events.find(e => e.event === 0).config;
    assert.ok(setupOf(profile).startsWith(setupOf(stock.profile)));
    const hook = setupOf(profile).slice(setupOf(stock.profile).length);
    runLua(`
      self = {}
      local loads, mode = {}, 6
      function grxm(_, n) if n then mode=n end return mode end
      function gpc() return 2 end
      function gpl(n) loads[#loads+1] = n end
      function require(path)
        assert(path == '/02/${file.name.slice(0, -4)}')
        return assert(load([==[${file.content}]==]))()
      end
      ${hook}
      assert(mode == 7)
      for pc=1,4 do self:midirx_cb({13},{0,192,pc,0}) end
      assert(table.concat(loads,',') == '0,1,3')
    `);
    assert.ok(programChangeSnippet.length + '--[[@cb]]'.length <= 908);
  }
});

test('channel 16 accepts bare PCs across page changes and ignores remembered banks', async t => {
  const path = await localPath(t);
  await writeFile(path, JSON.stringify({ channel: 16 }));
  const { programChangeSnippet } = await buildArtifacts('dual-xy', undefined, path);
  runLua(`
    self = {}
    local page, loads = 3, {}
    function gpc() return page end
    function gpl(target) page = target; loads[#loads+1] = target end
    function grxm() return 0 end
    local function setup() ${programChangeSnippet} end
    setup()
    self:midirx_cb({13}, {0, 192, 1, 0}) -- Wrong channel.
    self:midirx_cb({14}, {15, 192, 1, 0}) -- Wrong source.
    assert(#loads == 0)
    for _, pc in ipairs({1, 2, 3, 1}) do
      self:midirx_cb({13}, {15, 192, pc, 0})
      assert(page == pc - 1)
      setup()
    end
    self:midirx_cb({13}, {15, 176, 0, 7})
    self:midirx_cb({13}, {15, 176, 32, 9})
    self:midirx_cb({13}, {15, 192, 4, 0})
    assert(table.concat(loads, ',') == '0,1,2,0,3')
  `);
});

test('bank-independent and explicit bank routes coexist without treating bank 0 as omitted', async t => {
  const path = await localPath(t);
  await writeFile(path, JSON.stringify({ slots: {
    1: { pc: 0 }, 2: { bank: 0 }, 3: { bankLsb: 1, pc: 2 }, 4: { channel: 2, pc: 0 }
  } }));
  const { programChangeSnippet } = await buildArtifacts('dual-xy', undefined, path);
  runLua(`
    self = {}
    local loads = {}
    function gpc() return 3 end
    function gpl(target) loads[#loads+1] = target end
    function grxm() return 0 end
    ${programChangeSnippet}
    local function pc(n) self:midirx_cb({13}, {0, 192, n, 0}) end
    pc(2) -- No bank seen, even bank 0 must not match.
    pc(0)
    self:midirx_cb({13}, {0, 176, 0, 0})
    pc(2)
    self:midirx_cb({13}, {0, 176, 32, 1})
    pc(2)
    pc(0)
    assert(table.concat(loads, ',') == '0,1,2,0')
  `);
});

test('editor block honors per-channel banks, overrides, active slot and existing MIDI listener', async t => {
  const path = await localPath(t);
  await writeFile(path, JSON.stringify({ channel: 16, bank: 2, bankLsb: 2, slots: {
    1: { pc: 0 }, 2: { channel: 1, bank: 0, bankLsb: 0 },
    3: { bank: 0, bankLsb: 0, pc: 127 }, 4: { bank: 127, bankLsb: 127, pc: 127 }
  } }));
  const { programChangeSnippet } = await buildArtifacts('dual-xy', undefined, path);
  runLua(`
    local loads, count, mode = {}, 0, 4
    function grxm(_, value) if value then mode=value end return mode end
    function gpc() return 2 end
    function gpl(slot) loads[#loads+1] = slot end
    self = {midirx_cb = function() count=count+1 end}
    local function setup() ${programChangeSnippet} end
    setup() setup()
    assert(mode == 5)
    local function send(ch, cmd, num, val, source)
      self:midirx_cb({source or 13},{ch,cmd,num,val or 0})
    end
    send(0,192,2)                   -- Bank required even for configured bank 0.
    send(15,176,0,2) send(15,176,32,2)
    send(0,192,0)                   -- No cross-channel bank leakage.
    send(15,192,0)                  -- Bank 2, sub-bank 2, PC 0 -> slot 1.
    send(0,176,32,0) send(0,192,2)  -- LSB-only bank 0 -> slot 2.
    send(15,176,0,127) send(15,176,32,127) send(15,192,127,0,14)
    send(15,192,127)                -- Bank 127, sub-bank 127, PC 127 -> slot 4.
    send(15,176,0,0) send(15,176,32,0) send(15,192,127) -- Already slot 3.
    send(15,144,0,127)
    setup() send(0,192,2)           -- Fresh page registration forgets bank state.
    assert(table.concat(loads,',')=='0,1,3')
    assert(count == 16)
  `);
});

test('Deluge channel 16, Bank 1 and raw Programs 1–4 select slots 1–4', async t => {
  const path = await localPath(t);
  await writeFile(path, JSON.stringify({ channel: 16, bank: 1 }));
  const { programChangeSnippet } = await buildArtifacts('dual-xy', undefined, path);
  runLua(`
    self = {}
    local page = 0
    function gpc() return page end
    function gpl(target) page = target end
    function grxm() return 0 end
    ${programChangeSnippet}
    for _, pc in ipairs({4, 1, 2, 3}) do
      self:midirx_cb({13}, {15, 176, 0, 1})
      self:midirx_cb({13}, {15, 192, pc, 0})
      assert(page == pc - 1)
    end
  `);
});

test('overlapping bank-independent and bank-specific cues fail in either slot order', async t => {
  const path = await localPath(t);
  for (const slots of [{ 2: { bank: 0, pc: 1 } }, { 1: { bankLsb: 7, pc: 2 } }]) {
    await writeFile(path, JSON.stringify({ slots }));
    await assert.rejects(buildArtifacts('dual-xy', undefined, path), /slots 1 and 2/);
  }
});

test('invalid mappings and duplicate effective cues fail before upload', async t => {
  const path = await localPath(t);
  for (const value of [null, [], {channel: 17}, {bank: 128}, {slots: {0: {}}},
    {programBase: 0}, {bankMsb: 1}, {bankLsb: -1}, {slots: {2: {bankLsb: 128}}},
    {slots: {1: {pc: -1}}}, {slots: {4: {pc: 128}}}, {slots: {3: {channel: 0}}},
    {slots: {2: {bank: -1}}}, {slots: {1: {program: 1}}}, {slots: {2: {pc: 1}}},
    {bank: 1, slots: {2: {bankLsb: 0, pc: 1}}}]) {
    await writeFile(path, JSON.stringify(value));
    await assert.rejects(buildArtifacts('dual-xy', undefined, path), /program-changes.json/);
  }
  await writeFile(path, '{');
  await assert.rejects(buildArtifacts('dual-xy', undefined, path), /program-changes.json/);
});

test('largest program-change mappings fit alongside custom profile settings', async t => {
  const pc = await localPath(t);
  const xy = join(dirname(pc), 'xy.json');
  await writeFile(pc, JSON.stringify({ channel: 16, bank: 127, bankLsb: 127, slots: {
    1: { pc: 124 }, 2: { pc: 125 }, 3: { pc: 126 }, 4: { pc: 127 }
  } }));
  const axis = { channel: 16, cc: 127 };
  const voice = { color: '#FFFFFF', x: axis, y: axis };
  const largest = {
    'dual-xy': { a: voice, b: voice, l: { color: '#FFFFFF' }, proximityRadius: 64 },
    'joystick-xy': { left: axis, right: axis, up: axis, down: axis, returnMs: 5000 }
  };
  for (const [name, settings] of Object.entries(largest)) {
    await writeFile(xy, JSON.stringify(settings));
    const { profile, programChangeSnippet } = await buildArtifacts(name, xy, pc);
    for (const row of profile.configs) assert.ok(row.events.every(e => e.config.length <= 908));
    assert.ok(programChangeSnippet.length + '--[[@cb]]'.length <= 908);
  }
});
