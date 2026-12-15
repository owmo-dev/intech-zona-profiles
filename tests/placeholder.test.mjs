import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { buildProfile } from '../tools/build-profile.mjs';
import { runLua } from './run-lua.mjs';

const profile = await buildProfile('placeholder');
const event = (element, id) => profile.configs.find(c => c.controlElementNumber === element)
  .events.find(e => e.event === id).config;

test('placeholder matches its checked-in profile and has no control settings', async () => {
  const file = new URL('../profiles/placeholder.json', import.meta.url);
  assert.deepEqual(profile, JSON.parse(await readFile(file, 'utf8')));
  await assert.rejects(buildProfile('placeholder', 'xy.json'), /no --config/);
});

test('placeholder paints only the active slot in white and ignores touches', () => {
  runLua(`
    local digits = {
      { '..#..', '.##..', '..#..', '..#..', '..#..', '..#..', '.###.' },
      { '.###.', '#...#', '....#', '...#.', '..#..', '.#...', '#####' },
      { '####.', '....#', '....#', '.###.', '....#', '....#', '####.' },
      { '...#.', '..##.', '.#.#.', '#..#.', '#####', '...#.', '...#.' }
    }
    local page, pixels, writes = 0, {}, 0
    function gpc() return page end
    function gpn() return (page + 1) % 4 end
    function gpl(target) page = target end
    function glag(element, cell)
      assert(element == 0 and cell >= 0 and cell < 81)
      return 100 + cell
    end
    function gln(address, layer, r, g, b)
      assert(r == g and g == b and (r == 0 or r == 255))
      pixels[address - 100][layer] = r
      writes = writes + 1
    end
    function glpfs(address, layer, phase, rate, kind)
      assert(phase == 0 and rate == 0 and kind == 0)
      assert(pixels[address - 100][layer] ~= nil)
      writes = writes + 1
    end
    local function setup(self) ${event(0, 0)} end
    local function systemSetup(self) ${event(255, 0)} end
    local function nextPage(self) ${event(255, 4)} end
    local system, pad = {}, {touch_cb = function() error('previous control still active') end}
    for slot, digit in ipairs(digits) do
      assert(page == slot - 1)
      for i = 0, 80 do pixels[i] = {} end
      writes = 0
      systemSetup(system)
      setup(pad)
      assert(not system.midirx_cb)
      for i = 0, 80 do
        local row = digit[i // 9] or ''
        local col = i % 9 - 1
        local lit = col >= 1 and row:sub(col, col) == '#'
        assert(pixels[i][0] == 0 and pixels[i][2] == 0)
        assert(pixels[i][1] == (lit and 255 or 0), 'slot '..slot..', cell '..i)
      end
      pad:touch_cb(0, 4, 63, 63)
      pad:touch_cb(0, 1, 127, 127)
      pad:touch_cb(0, 5, 127, 127)
      assert(writes == 81 * 3 * 2)
      nextPage(system)
    end
    assert(page == 0)
  `);
});
