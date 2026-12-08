local midi, lights, ranges = {}, {[0] = {}, {}, {}}, {}
local colors = {[0] = {255, 255, 255}, {0, 160, 220}, {220, 100, 0}}
local flashes = 0
local pad = {
  txmi = function(_, v) ranges.xmin = v end, txma = function(_, v) ranges.xmax = v end,
  tymi = function(_, v) ranges.ymin = v end, tyma = function(_, v) ranges.ymax = v end,
}

for address = 0, 80 do lights[0][address] = 80 end -- A previous page may have left LEDs lit.
local pending = false
local api = {
  math = math, ipairs = ipairs, pairs = pairs,
  gtt = function(element, ms) assert(element == 0 and ms == 10); pending = true end,
  next = next,
  glag = function(element, cell)
    assert(element == 0 and cell >= 0 and cell <= 80 and cell % 1 == 0)
    return 80 - cell -- Firmware addresses need not match cell indices.
  end,
  gls = function(_, layer, shape) assert(colors[layer] and shape == 0) end,
  glf = function(_, layer, rate) assert(colors[layer] and rate == 0) end,
  glc = function(_, layer, r, g, b, black_min)
    local rgb = colors[layer]
    assert(r == rgb[1] and g == rgb[2] and b == rgb[3] and black_min == 1)
  end,
  glpfs = function(address, layer, phase, rate, shape)
    assert(colors[layer] and shape == 0 and rate == 0)
    if layer == 0 then
      assert(phase == 255)
      flashes = flashes + 1
    else
      assert(phase == 0)
    end
    lights[layer][address] = phase
  end,
  glp = function(address, layer, phase) lights[layer][address] = phase end,
  gms = function(channel, command, cc, value)
    assert(command == 176)
    midi[#midi + 1] = (channel + 1) .. '/' .. cc .. ':' .. value
  end,
}

api.self = {tim = assert(load(system_timer, 'system timer', 't', api))}
local tick = assert(load(touch_timer, 'touch timer', 't', api))
assert(load(system_setup, 'system setup', 't', api))()
api.self = pad
assert(load(setup, 'touch setup', 't', api))()
assert(ranges.xmin == 0 and ranges.ymin == 0 and ranges.xmax == 127 and ranges.ymax == 127)

local function advance()
  assert(pending, 'expected a scheduled LED frame')
  pending = false
  tick()
end

local latched = false
local function at(x, y)
  return {x, y}
end

local function light(layer, x, y)
  return lights[layer][80 - (y * 9 + x)] or 0
end

local function whiteFrame(flash)
  for y = 0, 8 do
    for x = 0, 8 do
      local edge = x == 0 or x == 8 or y == 0 or y == 8
      local border = latched and edge and 40 or 0
      assert(light(0, x, y) == math.max(flash, border), 'wrong white overlay at ' .. x .. ',' .. y)
    end
  end
end

local function shape(point, x, y)
  if not point then return 0 end
  local function axis(value)
    local pos = math.floor(value * 64 / 127 + 0.5) / 8
    return math.floor(pos + 0.5)
  end
  local dist = math.abs(x - axis(point[1])) + math.abs(y - axis(point[2]))
  if dist == 0 then return 255 end
  if dist == 1 then return 215 end
  return 0
end

local function frame(layer, point)
  for cell = 0, 80 do
    local x, y = cell % 9, cell // 9
    assert(light(layer, x, y) == shape(point, x, y), 'wrong light on layer ' .. layer .. ', cell ' .. cell)
  end
end

local function settle()
  for i = 1, 800 do
    if not pending then return end
    advance()
  end
  error('LEDs did not settle')
end

local function expect(messages, cyan, amber)
  settle()
  assert(table.concat(midi, ',') == messages, 'expected ' .. messages .. '; got ' .. table.concat(midi, ','))
  midi = {}
  frame(1, cyan)
  frame(2, amber)
  whiteFrame(0)
end

local home = at(0, 127)
expect('', nil, nil)
pad:touch_cb(2, 4, 127, 64); expect('1/16:127,1/17:63', at(127, 64), nil)
pad:touch_cb(2, 1, 126, 64); expect('1/16:126', at(126, 64), nil) -- Same cell, distinct CC.
pad:touch_cb(2, 1, 126, 64); expect('', at(126, 64), nil)
pad:touch_cb(0, 4, 0, 0);    expect('2/18:0,2/19:127', at(126, 64), at(0, 0))
pad:touch_cb(0, 1, 126, 64); expect('2/18:126,2/19:63', at(126, 64), at(126, 64))
pad:touch_cb(2, 1, 0, 0);    expect('1/16:0,1/17:127', at(0, 0), at(126, 64)) -- A leaves the shared cell.
latched = true
pad:touch_cb(3, 4, 10, 10);  expect('', at(0, 0), at(126, 64)) -- Toggle once; no MIDI.
assert(flashes == 81)
pad:touch_cb(3, 4, 10, 10);  expect('', at(0, 0), at(126, 64)) -- Duplicate down.
pad:touch_cb(3, 1, 20, 20);  expect('', at(0, 0), at(126, 64))
pad:touch_cb(4, 4, 10, 10);  expect('', at(0, 0), at(126, 64)) -- Fourth finger.
pad:touch_cb(3, 5, 20, 20);  expect('', at(0, 0), at(126, 64))
assert(flashes == 81, 'duplicate and fourth finger must not flash')
latched = false
pad:touch_cb(3, 9, 20, 20);  expect('', at(0, 0), at(126, 64)) -- Coalesced tap toggles back.
assert(flashes == 162, 'only the two toggles should flash')
pad:touch_cb(0, 5, 0, 0);    expect('2/18:0,2/19:0', at(0, 0), nil)
pad:touch_cb(4, 1, 10, 10);  expect('', at(0, 0), nil) -- Not promoted to B.
pad:touch_cb(1, 4, 42, 96);  expect('2/18:42,2/19:31', at(0, 0), at(42, 96))
pad:touch_cb(2, 5, 0, 0);    expect('1/17:0,2/18:0,2/19:0', nil, nil)
pad:touch_cb(1, 1, 96, 96);  expect('', nil, nil)
pad:touch_cb(3, 4, 96, 96);  expect('', nil, nil) -- No new gesture until all lift.
pad:touch_cb(4, 5, 10, 10)
pad:touch_cb(1, 5, 96, 96)
pad:touch_cb(3, 5, 96, 96);  expect('', nil, nil)
pad:touch_cb(2, 9, 24, 96);  expect('1/16:24,1/17:31,1/16:0,1/17:0', nil, nil)
pad:touch_cb(0, 4, 0, 127);  expect('1/16:0,1/17:0', home, nil)
pad:touch_cb(1, 9, 127, 0);  expect('2/18:127,2/19:127,2/18:0,2/19:0', home, nil)
pad:touch_cb(0, 5, 0, 127);  expect('', nil, nil)

-- Latch survives release, the next gesture, and movement after the mode change.
pad:touch_cb(0, 4, 0, 0);    expect('1/16:0,1/17:127', at(0, 0), nil)
pad:touch_cb(1, 4, 127, 0);  expect('2/18:127,2/19:127', at(0, 0), at(127, 0))
latched = true
pad:touch_cb(2, 4, 64, 64);  expect('', at(0, 0), at(127, 0))
pad:touch_cb(1, 1, 120, 64); expect('2/18:120,2/19:63', at(0, 0), at(120, 64))
pad:touch_cb(1, 5, 0, 0);    expect('', at(0, 0), at(120, 64)) -- B first: its marker stays.
pad:touch_cb(0, 1, 24, 96);  expect('1/16:24,1/17:31', at(24, 96), at(120, 64))
pad:touch_cb(1, 4, 120, 64); expect('2/18:120,2/19:63', at(24, 96), at(120, 64))
pad:touch_cb(2, 5, 64, 64);  expect('', at(24, 96), at(120, 64)) -- Mode finger has lifted.
pad:touch_cb(0, 5, 0, 0);    expect('', at(24, 96), at(120, 64)) -- A first: both stay.
pad:touch_cb(1, 1, 60, 60);  expect('2/18:60,2/19:67', at(24, 96), at(60, 60)) -- B moves alone.
pad:touch_cb(3, 4, 24, 96);  expect('1/16:24,1/17:31', at(24, 96), at(60, 60)) -- New ID reclaims A.
pad:touch_cb(1, 1, 60, 61);  expect('2/19:66', at(24, 96), at(60, 61)) -- Same B, no new down.
pad:touch_cb(3, 1, 33, 32);  expect('1/16:33,1/17:95', at(33, 32), at(60, 61))
pad:touch_cb(3, 5, 0, 0);    expect('', at(33, 32), at(60, 61))
pad:touch_cb(1, 5, 0, 0);    expect('', at(33, 32), at(60, 61)) -- Both lifted: both Hold stars stay.
-- B is nearer. It stays owned even when dragged past A, and the next finger gets A.
pad:touch_cb(1, 4, 64, 64);  expect('2/18:64,2/19:63', at(33, 32), at(64, 64))
pad:touch_cb(1, 1, 32, 32);  expect('2/18:32,2/19:95', at(33, 32), at(32, 32))
pad:touch_cb(0, 4, 32, 32);  expect('1/16:32,1/17:95', at(32, 32), at(32, 32))
pad:touch_cb(0, 1, 34, 32);  expect('1/16:34', at(34, 32), at(32, 32))
pad:touch_cb(0, 5, 0, 0);    expect('', at(34, 32), at(32, 32))
pad:touch_cb(1, 5, 0, 0);    expect('', at(34, 32), at(32, 32))

-- Both stars occupy the same LED. Full-resolution distance picks B; a tie picks A.
pad:touch_cb(1, 9, 32, 32);  expect('2/18:32,2/19:95', at(34, 32), at(32, 32))
pad:touch_cb(1, 4, 33, 32);  expect('1/16:33,1/17:95', at(33, 32), at(32, 32))
pad:touch_cb(0, 4, 32, 32);  expect('2/18:32,2/19:95', at(33, 32), at(32, 32))
-- Separate the stars vertically and pick up B first again before switching modes.
pad:touch_cb(0, 1, 33, 110); expect('2/18:33,2/19:17', at(33, 32), at(33, 110))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0);    expect('', at(33, 32), at(33, 110))
pad:touch_cb(0, 4, 33, 108); expect('2/18:33,2/19:19', at(33, 32), at(33, 108))
pad:touch_cb(1, 4, 33, 31);  expect('1/16:33,1/17:96', at(33, 31), at(33, 108))
latched = false
pad:touch_cb(2, 9, 60, 60);  expect('', at(33, 31), at(33, 108))
pad:touch_cb(1, 5, 0, 0);    expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)

-- Compare complete frames, including the dim arms and pixels left by the ripple.
local function faded(level)
  level = math.floor(level * (100 - decay_percent) / 100)
  return level >= cutoff and level or 0
end
local function snapshot(layer)
  local values = {}
  for cell = 0, 80 do values[cell] = light(layer, cell % 9, cell // 9) end
  return values
end

pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 4, 64, 64)
assert(light(1, 5, 5) == 204) -- Radius two, away from the bright axes.
advance()
assert(light(1, 6, 5) == 193)
assert(light(1, 5, 5) == (cutoff <= 68 and 68 or 0), 'the previous ring should dim after one 10 ms step')
assert(light(1, 4, 4) == 255 and light(1, 5, 4) == 215, 'the star must retain its brightness')
pad:touch_cb(1, 1, 127, 64)
assert(light(1, 6, 5) == 193, 'the ripple stays at the press location')
pending = false -- A new press must recover a dropped one-shot.
pad:touch_cb(0, 4, 0, 0)
advance()
assert(light(1, 2, 2) == 181 and light(2, 2, 1) == 193)
pad:touch_cb(0, 4, 0, 0)
advance()
assert(light(2, 2, 2) == 181, 'duplicate down restarted the ripple')
for radius = 5, 16 do
  advance()
  local x = math.min(radius, 8)
  assert(light(2, x, radius - x) == math.ceil(40 + (16 - radius) * 164 / 14), 'ripple stopped before the far corner')
end
settle()

local before = snapshot(1)
pad:touch_cb(1, 1, 32, 32)
advance()
advance()
assert(light(1, 8, 4) == before[44], 'trails must not fade before 30 ms')
advance()
for cell = 0, 80 do
  local x, y = cell % 9, cell // 9
  local target = shape(at(32, 32), x, y)
  assert(light(1, x, y) == (target > 0 and target or faded(before[cell])))
end
settle()
pad:touch_cb(1, 1, 40, 32)
settle()
assert(light(1, 2, 2) == 215 and light(1, 3, 2) == 255, 'the cross follows the nearest LED')

latched = true
pad:touch_cb(2, 9, 32, 32)
whiteFrame(255)
advance()
advance()
whiteFrame(255) -- 20 ms: the flash has not decayed yet.
advance()
whiteFrame(faded(255))
settle()
frame(2, at(0, 0)) -- The same star clips at the corner in Hold.
before = snapshot(2)
pad:touch_cb(0, 1, 96, 96)
pad:touch_cb(0, 5, 96, 96)
advance()
advance()
advance()
for y = 0, 2 do
  for x = 0, 2 do
    assert(light(2, x, y) == faded(before[y * 9 + x]))
  end
end
pad:touch_cb(1, 5, 0, 0)
settle()
frame(1, at(40, 32))
frame(2, at(96, 96))

pad:touch_cb(1, 4, 40, 32)
pad:touch_cb(0, 4, 96, 96)
assert(light(1, 3, 0) == 0, 're-touch in Hold must not start a ripple')
latched = false
pad:touch_cb(2, 9, 32, 32)
whiteFrame(255)
settle()
before = snapshot(1)
pad:touch_cb(1, 5, 0, 0)
assert(light(1, 3, 2) == before[21] and before[21] == 255, 'release should not erase the footprint')
advance()
advance()
advance()
for cell = 0, 80 do assert(light(1, cell % 9, cell // 9) == faded(before[cell])) end
settle()
frame(1, nil)
frame(2, nil)

-- A Hold miss is ignored for its contact lifetime, even across a mode change.
pad:touch_cb(0, 5, 0, 0)
midi = {}
pad:touch_cb(0, 4, 20, 40)
pad:touch_cb(1, 4, 100, 80)
latched = true
pad:touch_cb(2, 9, 60, 60)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:20,1/17:87,2/18:100,2/19:47', at(20, 40), at(100, 80))
local held_flashes = flashes

pad:touch_cb(0, 4, 32, 52) -- Twelve units on each axis: just outside the 16-unit circle.
pad:touch_cb(0, 1, 20, 40)
pad:touch_cb(0, 4, 20, 40) -- Duplicate down cannot turn the miss into a hit.
expect('', at(20, 40), at(100, 80))
pad:touch_cb(1, 4, 36, 40); expect('1/16:36,1/17:87', at(36, 40), at(100, 80)) -- Exactly on the boundary.
pad:touch_cb(2, 4, 36, 40) -- On occupied cyan, not near free amber.
pad:touch_cb(2, 1, 100, 80); expect('', at(36, 40), at(100, 80))
pad:touch_cb(3, 4, 100, 80); expect('2/18:100,2/19:47', at(36, 40), at(100, 80))
pad:touch_cb(0, 4, 55, 55) -- Even with both controls owned, a miss can't become the toggle.
assert(flashes == held_flashes)
pad:touch_cb(1, 5, 0, 0)
pad:touch_cb(0, 1, 36, 40); expect('', at(36, 40), at(100, 80))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(0, 9, 60, 60); expect('', at(36, 40), at(100, 80)) -- A brief missed tap also releases its ID.
pad:touch_cb(0, 4, 36, 40); expect('1/16:36,1/17:87', at(36, 40), at(100, 80))
latched = false
pad:touch_cb(1, 9, 55, 55); expect('', at(36, 40), at(100, 80))
assert(flashes == held_flashes + 81)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(3, 5, 0, 0); expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)
pad:touch_cb(2, 1, 36, 40) -- Still ignored in Momentary, and must not block a fresh first finger.
pad:touch_cb(1, 4, 10, 10); expect('1/16:10,1/17:117', at(10, 10), nil)

-- Firmware dispatches raw touches before recognized gestures. Use the touch locations
-- in the same coordinate system as pickup, not the unscaled gesture coordinates.
pad:touch_cb(2, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0); expect('1/16:0,1/17:0', nil, nil)
local cyan, amber = at(20, 30), at(100, 90)
local function freeze()
  pad:touch_cb(0, 4, 20, 30)
  pad:touch_cb(1, 4, 100, 90)
  pad:touch_cb(2, 9, 60, 60)
  latched = true
  pad:touch_cb(0, 5, 0, 0)
  pad:touch_cb(1, 5, 0, 0)
  expect('1/16:20,1/17:97,2/18:100,2/19:37', cyan, amber)
end
local function doubleTap(x, y)
  pad:touch_cb(3, 9, x, y)
  pad:touch_cb(3, 9, x, y)
  pad:gesture1_cb(0, 4, x * 8, y * 8)
end

freeze()
pad:touch_cb(3, 9, 60, 60)
pad:gesture1_cb(0, 3, 480, 480) -- An empty single tap doesn't exit.
expect('', cyan, amber)
doubleTap(20, 30); expect('1/16:20,1/17:97,1/16:20,1/17:97', cyan, amber)
doubleTap(100, 90); expect('2/18:100,2/19:37,2/18:100,2/19:37', cyan, amber)
local prior = flashes
-- A touch on the pickup boundary followed by an empty touch isn't an empty pair.
pad:touch_cb(3, 9, 36, 30)
pad:touch_cb(3, 9, 53, 30)
pad:gesture1_cb(0, 4, 424, 240)
expect('1/16:36,1/17:97', at(36, 30), amber)
doubleTap(60, 60)
latched = false
whiteFrame(255)
expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)
assert(flashes == prior + 81)
doubleTap(60, 60) -- Ordinary Momentary taps, never a shortcut into Hold.
expect('1/16:60,1/17:67,1/16:0,1/17:0,1/16:60,1/17:67,1/16:0,1/17:0', nil, nil)
assert(flashes == prior + 81)

freeze()
pad:touch_cb(0, 4, 20, 30); expect('1/16:20,1/17:97', cyan, amber)
doubleTap(60, 60)
latched = false
expect('2/18:0,2/19:0', cyan, nil) -- A is still physically held.
pad:touch_cb(0, 5, 0, 0); expect('1/16:0,1/17:0', nil, nil)

freeze()
pad:touch_cb(1, 4, 100, 90); expect('2/18:100,2/19:37', cyan, amber)
doubleTap(100, 90); expect('', cyan, amber) -- Occupied stars are protected too.
doubleTap(60, 60)
latched = false
expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil) -- In Momentary, B requires A.
pad:touch_cb(1, 1, 60, 60)
pad:touch_cb(1, 5, 0, 0); expect('', nil, nil)
