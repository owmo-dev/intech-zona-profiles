local midi, lights, ranges = {}, {[0] = {}, {}, {}}, {}
local colors = {[0] = {255, 255, 255}, {0, 160, 220}, {220, 100, 0}}
local whiteWrites = 0
local pink, tinted = {}, {[0] = {}, {}, {}}
local pad = {
  txmi = function(_, v) ranges.xmin = v end, txma = function(_, v) ranges.xmax = v end,
  tymi = function(_, v) ranges.ymin = v end, tyma = function(_, v) ranges.ymax = v end,
}

for address = 0, 80 do lights[0][address] = 80 end -- A previous page may have left LEDs lit.
local pending = false
local now, pageLoads = 0, 0
local api = {
  gmicros = function() return now end,
  gpn = function() return 2 end,
  gpl = function(page) assert(page == 2); pageLoads = pageLoads + 1 end,
  math = math, ipairs = ipairs, pairs = pairs,
  gtt = function(element, ms) assert(element == 0 and ms == 15 and not pending, "one outstanding 15 ms frame"); pending = ms end,
  next = next,
  glag = function(element, cell)
    assert(element == 0 and cell >= 0 and cell <= 80 and cell % 1 == 0)
    return 80 - cell -- Firmware addresses need not match cell indices.
  end,
  gls = function(_, layer, shape) assert(colors[layer] and shape == 0) end,
  glf = function(_, layer, rate) assert(colors[layer] and rate == 0) end,
  glc = function(address, layer, r, g, b, black_min)
    local linked = layer == 1 and r == 255
    local rgb = linked and {255, 40, 220} or colors[layer]
    local peak = math.max(rgb[1], rgb[2], rgb[3])
    local plain = r == rgb[1] and g == rgb[2] and b == rgb[3]
    assert(black_min == 1 and (plain or layer ~= 0 and
      r == (2 * rgb[1] + peak) // 3 and g == (2 * rgb[2] + peak) // 3 and b == (2 * rgb[3] + peak) // 3))
    tinted[layer][address] = not plain
    if layer == 1 then pink[address] = linked end
  end,
  glpfs = function(address, layer, phase, rate, shape)
    assert(colors[layer] and shape == 0 and rate == 0)
    assert(phase == 0)
    lights[layer][address] = phase
  end,
  glp = function(address, layer, phase)
    lights[layer][address] = phase
    if layer == 0 then whiteWrites = whiteWrites + 1 end
  end,
  gms = function(channel, command, cc, value)
    assert(command == 176)
    midi[#midi + 1] = (channel + 1) .. '/' .. cc .. ':' .. value
  end,
}

local system = {
  tim = assert(load(system_timer, 'system timer', 't', api)),
  map = assert(load(system_utility, 'system utility', 't', api)),
}
api.self = system
local tick = assert(load(touch_timer, 'touch timer', 't', api))
pad.tim = tick
api.ele = {[0] = pad}
assert(load(system_setup, 'system setup', 't', api))()
assert(pageLoads == 0 and not system.rtmrx_cb, 'the profile must not subscribe to MIDI clock')
system:map()
assert(pageLoads == 1, 'physical side button must still advance the page')
api.self = pad
assert(load(setup, 'touch setup', 't', api))()
assert(ranges.xmin == 0 and ranges.ymin == 0 and ranges.xmax == 127 and ranges.ymax == 127)

local function advance(ms)
  assert(pending, 'expected a scheduled LED frame')
  local left = ms or 10
  while pending and pending <= left do
    left = left - pending
    now = now + pending * 1000
    pending = false
    tick()
  end
  if pending then pending = pending - left end
  now = now + left * 1000
end

local latched = false
local function at(x, y)
  return {x, y}
end

local function light(layer, x, y)
  return lights[layer][80 - (y * 9 + x)] or 0
end

local function whiteFrame(body, border)
  body = body or 0
  border = border or (latched and math.max(20, body) or body)
  for y = 0, 8 do
    for x = 0, 8 do
      local edge = x == 0 or x == 8 or y == 0 or y == 8
      assert(light(0, x, y) == (edge and border or body), 'wrong white overlay at ' .. x .. ',' .. y)
    end
  end
end

local function shape(point, x, y)
  if not point then return 0 end
  local function nearestPair(value)
    return math.min(7, math.floor(value * 8 / 127))
  end
  local left, top = nearestPair(point[1]), nearestPair(point[2])
  if x >= left and x <= left + 1 and y >= top and y <= top + 1 then return 255 end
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
  whiteFrame()
end

local home = at(0, 127)
local function radialBand(x, y, cx, cy)
  return math.floor(math.sqrt((x - cx)^2 + (y - cy)^2) + 0.5)
end

local function checkStartup()
  for _, sample in ipairs({{2, 64}, {3, 52}}) do
    local radius, brightness = sample[1], sample[2]
    if radius == 3 then advance(30) end
    for layer = 1, 2 do
      local topX = layer == 1 and 8 or 0
      for y = 0, 8 do
        for x = 0, 8 do
          local top = radialBand(x, y, topX, 0)
          local bottom = radialBand(x, y, 8 - topX, 8)
          if top == radius or bottom == radius then
            assert(light(layer, x, y) == brightness and tinted[layer][80 - (9*y+x)], 'missing tinted startup ring')
          elseif top ~= 2 and bottom ~= 2 then
            assert(light(layer, x, y) == 0, 'startup must not draw a control or fill the pad')
          end
        end
      end
    end
    whiteFrame()
    assert(#midi == 0, 'loading the profile and animating its ripples must not send CCs')
  end
  expect('', nil, nil)
  assert(not pending, 'startup must stop rather than loop')
end
checkStartup()

-- Re-enter the page with touch setup first. Both setup orders must fire exactly the same cue.
api.self = pad
assert(load(setup, 'touch setup', 't', api))()
assert(not pending)
api.self = system
assert(load(system_setup, 'system setup', 't', api))()
api.self = pad
checkStartup()

local function doubleTap(id, x, y)
  pad:touch_cb(id, 9, x, y)
  pad:touch_cb(id, 9, x, y)
end

local resets = '1/16:0,1/17:0,2/18:0,2/19:0'
local function emitted(messages)
  assert(table.concat(midi, ',') == messages, 'expected ' .. messages .. '; got ' .. table.concat(midi, ','))
  midi = {}
end

-- Only two nearby, short, separate taps with the required owners held can enter.
pad:touch_cb(0, 4, 0, 127)
pad:touch_cb(1, 4, 127, 0)
emitted('1/16:0,1/17:0,2/18:127,2/19:127')
local writes = whiteWrites
pad:touch_cb(2, 9, 40, 60)
pad:touch_cb(2, 4, 60, 60)
pad:touch_cb(2, 5, 50, 60)
assert(whiteWrites == writes, 'a second tap landing far away cannot slide into a double-tap')
now = now + 400000
pad:touch_cb(2, 9, 60, 60)
now = now + 400000
pad:touch_cb(2, 9, 60, 60) -- Too slow.
pad:touch_cb(2, 9, 90, 90) -- Too far away.
pad:touch_cb(2, 4, 90, 90)
pad:touch_cb(2, 4, 90, 90) -- Duplicate down.
pad:touch_cb(2, 1, 60, 60)
pad:touch_cb(2, 5, 90, 90) -- Dragging back to the origin isn't a tap.
pad:touch_cb(2, 4, 60, 60)
now = now + 250000
pad:touch_cb(2, 5, 60, 60) -- Long press.
pad:touch_cb(2, 9, 60, 60)
pad:touch_cb(1, 5, 127, 0)
pad:touch_cb(1, 4, 127, 0) -- Replacing B between taps disarms entry.
emitted('2/18:0,2/19:0,2/18:127,2/19:127')
pad:touch_cb(2, 4, 61, 61)
pad:touch_cb(2, 5, 61, 61)
pad:touch_cb(3, 4, 60, 60) -- A new firmware ID may be assigned to the second tap.
assert(whiteWrites == writes)
pad:touch_cb(3, 5, 60, 60)
latched = true
whiteFrame(255)
expect('', home, at(127, 0))
doubleTap(2, 60, 60) -- Both owners still held.
latched = false
emitted('') -- Both claimed controls keep their positions and original fingers.
pad:touch_cb(0, 1, 0, 0)
pad:touch_cb(1, 1, 127, 127)
expect('1/17:127,2/19:0', at(0, 0), at(127, 127))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 127, 127)
expect('1/17:0,2/18:0', nil, nil)
pad:touch_cb(2, 9, 24, 96);  expect('1/16:6,1/17:12,1/16:0,1/17:0', nil, nil)
pad:touch_cb(0, 4, 0, 127);  expect('1/16:0,1/17:0', home, nil)
pad:touch_cb(1, 9, 127, 0);  expect('2/18:127,2/19:127,2/18:0,2/19:0', home, nil)
pad:touch_cb(0, 5, 0, 127);  expect('', nil, nil)

-- Latch survives release, the next gesture, and movement after the mode change.
pad:touch_cb(0, 4, 0, 0);    expect('1/16:0,1/17:127', at(0, 0), nil)
pad:touch_cb(1, 4, 127, 0);  expect('2/18:127,2/19:127', at(0, 0), at(127, 0))
latched = true
doubleTap(2, 64, 64)
pad:touch_cb(1, 1, 120, 64); expect('2/19:63', at(0, 0), at(120, 64))
pad:touch_cb(1, 5, 0, 0);    expect('', at(0, 0), at(120, 64)) -- B first: its marker stays.
pad:touch_cb(0, 1, 24, 96);  expect('1/16:6,1/17:12', at(24, 96), at(120, 64))
pad:touch_cb(1, 4, 120, 64); expect('2/18:127,2/19:63', at(24, 96), at(120, 64))
pad:touch_cb(0, 5, 0, 0);    expect('', at(24, 96), at(120, 64)) -- A first: both stay.
pad:touch_cb(1, 1, 60, 60);  expect('2/18:57,2/19:70', at(24, 96), at(60, 60)) -- B moves alone.
pad:touch_cb(3, 4, 24, 96);  expect('1/16:6,1/17:12', at(24, 96), at(60, 60)) -- New ID reclaims A.
pad:touch_cb(1, 1, 60, 61);  expect('2/19:68', at(24, 96), at(60, 61)) -- Same B, no new down.
pad:touch_cb(3, 1, 33, 32);  expect('1/16:14,1/17:114', at(33, 32), at(60, 61))
pad:touch_cb(3, 5, 0, 0);    expect('', at(33, 32), at(60, 61))
pad:touch_cb(1, 5, 0, 0);    expect('', at(33, 32), at(60, 61)) -- Both lifted: both held Controls stay.
-- B is nearer. It stays owned even when dragged past A, and the next finger gets A.
pad:touch_cb(1, 4, 64, 64);  expect('2/18:64,2/19:63', at(33, 32), at(64, 64))
pad:touch_cb(1, 1, 32, 32);  expect('2/18:13,2/19:114', at(33, 32), at(32, 32))
pad:touch_cb(0, 4, 32, 32);  expect('1/16:13,1/17:114', at(32, 32), at(32, 32))
pad:touch_cb(0, 1, 34, 32);  expect('1/16:15', at(34, 32), at(32, 32))
-- Cross in Hold, then separate before lifting: both remain independent.
pad:touch_cb(1, 1, 34, 110); expect('2/18:15,2/19:3', at(34, 32), at(34, 110))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0);    expect('', at(34, 32), at(34, 110))
pad:touch_cb(0, 4, 33, 108); expect('2/18:14,2/19:4', at(34, 32), at(33, 108))
pad:touch_cb(1, 4, 33, 31);  expect('1/16:14,1/17:115', at(33, 31), at(33, 108))
latched = false
doubleTap(2, 90, 60)
emitted('')
pad:touch_cb(0, 5, 0, 0)
emitted('2/18:0,2/19:0')
pad:touch_cb(1, 5, 0, 0)
expect('1/16:0,1/17:0', nil, nil)

-- Compare complete frames, including trails and pixels left by the ripple.
local function faded(level)
  level = level * 70 // 100
  return level >= 8 and level or 0
end
local function snapshot(layer)
  local values = {}
  for cell = 0, 80 do values[cell] = light(layer, cell % 9, cell // 9) end
  return values
end

pad:touch_cb(0, 5, 0, 0)
-- Tap three corners on the same voice while the waves are still in flight.
for layer = 1, 2 do
  if layer == 2 then pad:touch_cb(0, 4, 64, 64) end -- Keep A held while tapping B.
  pad:touch_cb(1, 9, 0, 0)
  advance(60)
  pad:touch_cb(1, 9, 127, 0)
  advance(30)
  assert(light(layer, 0, 5) == 32, 'first wave stopped when the second was launched')
  assert(light(layer, 5, 0) == 52, 'crossing fronts must show the brighter ring, not add')
  pad:touch_cb(1, 9, 127, 127)
  assert(light(layer, 0, 5) == 32, 'eviction must not erase light already emitted')
  advance(15)
  assert(light(layer, 0, 5) == faded(32), 'the retired front must decay normally')
  advance(15)
  assert(light(layer, 0, 6) == 0, 'the oldest front must not advance after eviction')
  assert(light(layer, 6, 4) == 41 and light(layer, 7, 5) == 52, 'both newer waves must advance')
  if layer == 2 then
    assert(light(1, 0, 0) == 25, 'rapid B taps must not displace the A ripple')
    pad:touch_cb(0, 5, 64, 64)
  end
  midi = {}
  expect('', nil, nil) -- Settles to black without further touches or MIDI.
end
pad:touch_cb(1, 4, 64, 64)
-- The initial ring is symmetric about (4.5, 4.5), not any one of the four LEDs.
for y = 0, 8 do
  for x = 0, 8 do
    local block = shape(at(64, 64), x, y)
    local ring = radialBand(x, y, 4.5, 4.5) == 2 and 64 or 0
    if block > 0 or ring > 0 then assert(tinted[1][80 - (9*y+x)] == (block == 0)) end
    assert(light(1, x, y) == math.max(block, ring), 'wrong initial circle')
  end
end
advance(30)
assert(light(1, 4, 7) == 52)
assert(light(1, 4, 6) == faded(64), 'a vacated ripple pixel must decay')
pad:touch_cb(1, 1, 127, 64)
assert(light(1, 4, 7) == 52, 'the ripple stays at the press location')
-- A new press must leave the pending frame alone.
pad:touch_cb(0, 4, 0, 0)
advance()
assert(light(1, 2, 3) == 52 and light(2, 2, 0) == 64)
assert(light(1, 4, 6) == faded(64), 'a second press must not postpone the first layer’s fade tick')
pad:touch_cb(0, 4, 0, 0)
advance(20)
assert(light(2, 3, 1) == 52, 'duplicate down restarted the ripple')
-- The 250 ms circular sweep reaches the farthest band on the next render frame.
local amberTail = snapshot(2)
for elapsed = 35, 255, 5 do
  advance(5)
  local motionTime = elapsed - elapsed % 15
  local radius = math.min(11, 2 + motionTime * 9 // 250)
  for y = 0, 8 do
    for x = 0, 8 do
      local expected = shape(at(0, 0), x, y)
      if radialBand(x, y, 0.5, 0.5) == radius then expected = 8 + 56 * (11 - radius)^2 // 81 end
      local cell = y * 9 + x
      if expected == 0 then
        expected = amberTail[cell]
        if elapsed % 15 == 0 then expected = faded(expected) end
      end
      amberTail[cell] = expected
      assert(light(2, x, y) == expected, 'only the front is refreshed; its tail must decay')
    end
  end
end
settle()

local before = snapshot(1)
pad:touch_cb(1, 1, 32, 32)
advance(14)
assert(light(1, 8, 4) == before[44], 'trails must not fade before 15 ms')
advance(1)
for cell = 0, 80 do
  local x, y = cell % 9, cell // 9
  local target = shape(at(32, 32), x, y)
  assert(light(1, x, y) == (target > 0 and target or faded(before[cell])))
end
settle()
pad:touch_cb(1, 1, 47, 32)
frame(1, at(47, 32)) -- Still in the same LED pair.
pad:touch_cb(1, 1, 48, 32)
assert(light(1, 4, 2) == 255, 'the next column must light immediately')
advance(15)
assert(light(1, 2, 2) == faded(255), 'the vacated column must decay')
pad:touch_cb(1, 1, 40, 32)
settle()
frame(1, at(40, 32))

latched = true
doubleTap(2, 32, 32)
whiteFrame(255)
advance(14)
whiteFrame(255)
advance(1)
whiteFrame(faded(255))
advance(15)
whiteFrame(faded(faded(255)))
settle()
frame(2, at(0, 0)) -- All four LEDs remain visible in the corner in Hold.
before = snapshot(2)
pad:touch_cb(0, 1, 96, 96)
pad:touch_cb(0, 5, 96, 96)
advance(15)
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
doubleTap(2, 64, 0)
whiteFrame(255)
before = snapshot(1)
pad:touch_cb(1, 5, 0, 0)
assert(light(1, 2, 2) == before[20] and before[20] == 255, 'release should not erase the footprint')
advance(15)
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
doubleTap(2, 60, 60)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:4,1/17:105,2/18:118,2/19:33', at(20, 40), at(100, 80))
local heldWrites = whiteWrites

pad:touch_cb(0, 4, 38, 58) -- Outside the 24-unit circle despite being within 24 on each axis.
pad:touch_cb(0, 1, 20, 40)
pad:touch_cb(0, 4, 20, 40) -- Duplicate down cannot turn the miss into a hit.
expect('', at(20, 40), at(100, 80))
pad:touch_cb(1, 4, 44, 40); expect('1/16:28,1/17:105', at(44, 40), at(100, 80)) -- Exactly on the boundary.
pad:touch_cb(2, 4, 44, 40) -- On occupied cyan, not near free amber.
pad:touch_cb(2, 1, 100, 80); expect('', at(44, 40), at(100, 80))
pad:touch_cb(3, 4, 100, 80); expect('2/18:118,2/19:33', at(44, 40), at(100, 80))
pad:touch_cb(0, 4, 55, 55) -- Even with both controls owned, a miss can't become the toggle.
assert(whiteWrites == heldWrites)
pad:touch_cb(1, 5, 0, 0)
pad:touch_cb(0, 1, 44, 40); expect('', at(44, 40), at(100, 80))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(0, 9, 65, 65); expect('', at(44, 40), at(100, 80)) -- A brief missed tap also releases its ID.
pad:touch_cb(0, 4, 44, 40); expect('1/16:28,1/17:105', at(44, 40), at(100, 80))
latched = false
doubleTap(1, 64, 0)
emitted('')
assert(whiteWrites > heldWrites)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(3, 5, 0, 0); expect(resets, nil, nil)
pad:touch_cb(2, 1, 44, 40) -- Still ignored in Momentary, and must not block a fresh first finger.
pad:touch_cb(1, 4, 10, 10); expect('1/16:1,1/17:126', at(10, 10), nil)
pad:touch_cb(2, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0); expect('1/16:0,1/17:0', nil, nil)
local cyan, amber = at(20, 30), at(100, 90)
local function freeze()
  pad:touch_cb(0, 4, 20, 30)
  pad:touch_cb(1, 4, 100, 90)
  doubleTap(2, 60, 60)
  latched = true
  pad:touch_cb(0, 5, 0, 0)
  pad:touch_cb(1, 5, 0, 0)
  expect('1/16:4,1/17:116,2/18:118,2/19:18', cyan, amber)
end

-- Pickup taps, including on an occupied control, never count toward exit.
freeze()
doubleTap(3, 20, 30)
expect('1/16:4,1/17:116,1/16:4,1/17:116', cyan, amber)
pad:touch_cb(3, 9, 60, 60)
pad:touch_cb(3, 9, 44, 30) -- A's inclusive pickup boundary, not empty.
expect('1/16:28,1/17:116', at(44,30), amber)
pad:touch_cb(3, 9, 60, 60)
expect('', at(44,30), amber)
doubleTap(3, 90, 25)
latched = false
emitted(resets)
expect('', nil, nil)

-- Only B is claimed on exit. Ignore taps on it even while the owner is down.
freeze()
pad:touch_cb(1, 4, 100, 90)
doubleTap(3, 100, 90)
expect('2/18:118,2/19:18', cyan, amber)
for _, x in ipairs({125, 124, 125}) do
  pad:touch_cb(3, 9, x, 90) -- Empty, pickup boundary, empty: not two empty taps.
end
expect('', cyan, amber)
doubleTap(3, 60, 60)
latched = false
emitted('1/16:0,1/17:0')
pad:touch_cb(1, 1, 127, 0)
expect('2/18:127,2/19:127', nil, at(127,0))
pad:touch_cb(1, 5, 127, 0)
expect('2/18:0,2/19:0', nil, nil)

-- Only A is claimed on exit.
freeze()
pad:touch_cb(1, 4, 20, 30)
emitted('1/16:4,1/17:116')
doubleTap(3, 60, 60)
latched = false
emitted('2/18:0,2/19:0')
pad:touch_cb(1, 1, 127, 0)
expect('1/16:127,1/17:127', at(127,0), nil)
pad:touch_cb(1, 5, 127, 0)
expect('1/16:0,1/17:0', nil, nil)

local function palette(linked)
  for address = 0, 80 do assert(pink[address] == linked, 'wrong primary color') end
end
-- Merge uses continuous surface coordinates, not LED cells. 25 apart stays Dual; exactly 24 merges in Momentary.
local function startLinked()
  pad:touch_cb(0, 4, 20, 30); expect('1/16:4,1/17:116', cyan, nil)
  pad:touch_cb(1, 4, 45, 30); expect('2/18:29,2/19:116', cyan, at(45,30))
  palette(false)
  pad:touch_cb(1, 1, 44, 30)
  emitted('2/18:28')
  palette(true)
  assert(light(1, 3, 2) == 64 and tinted[1][80 - (9*2+3)], 'pink ripple starts at A, not B')
  advance(15); emitted('2/18:13') -- Halfway on the first frame.
  advance(15); expect('2/18:4', cyan, nil)
end
startLinked()
pad:touch_cb(1, 1, 90, 90); expect('', cyan, nil)
pad:touch_cb(0, 1, 22, 31); expect('1/16:5,1/17:115,2/18:5,2/19:115', at(22,31), nil)
pad:touch_cb(0, 5, 0, 0); expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)
pad:touch_cb(1, 1, 90, 90)
pad:touch_cb(1, 5, 0, 0); expect('', nil, nil)


-- Only the held linked control and one tapping finger are required.
startLinked()
pad:touch_cb(1, 5, 45, 30)
pad:touch_cb(1, 9, 90, 90)
expect('', cyan, nil)
pad:touch_cb(1, 9, 90, 90)
latched = true
pad:touch_cb(0, 5, 20, 30)
expect('', cyan, nil)
doubleTap(1, 90, 90)
latched = false
emitted(resets)
expect('', nil, nil)
-- B crossing frozen A doesn't link until its controlling finger lifts.
freeze()
pad:touch_cb(1, 4, 100, 90); expect('2/18:118,2/19:18', cyan, amber)
pad:touch_cb(1, 1, 20, 30); expect('2/18:4,2/19:116', cyan, cyan)
palette(false)
pad:touch_cb(1, 1, 20, 55); expect('2/19:80', cyan, at(20,55))
pad:touch_cb(1, 5, 0, 0); expect('', cyan, at(20,55))
palette(false) -- Just beyond the threshold on release stays Dual.
pad:touch_cb(1, 4, 20, 54); expect('2/18:4,2/19:82', cyan, at(20,54))
pad:touch_cb(1, 5, 0, 0)
palette(true)
expect('2/19:102,2/19:116', cyan, nil)
pad:touch_cb(1, 4, 90, 90)
pad:touch_cb(1, 1, 20, 30)
pad:touch_cb(1, 5, 0, 0); expect('', cyan, nil)
pad:touch_cb(0, 4, 24, 30); expect('1/16:6,1/17:116,2/18:6,2/19:116', at(24,30), nil)
pad:touch_cb(0, 5, 0, 0)
doubleTap(3, 90, 90)
latched = false
emitted(resets)
expect('', nil, nil)

-- Releasing A near a still-owned B freezes L at A. B's finger never inherits L.
freeze()
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(1, 4, 100, 90)
pad:touch_cb(0, 1, 100, 80)
palette(false)
emitted('1/16:4,1/17:116,2/18:118,2/19:18,1/16:118,1/17:33')
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 1, 0, 0)
pad:touch_cb(1, 5, 0, 0); expect('2/19:25,2/19:33', at(100,80), nil)
palette(true)

-- The still-held A owner survives a B drop; ending the gesture cancels any pending interpolation.
doubleTap(3, 60, 60)
latched = false
emitted(resets)
expect('', nil, nil)
freeze()
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(1, 4, 100, 90)
pad:touch_cb(1, 1, 30, 40)
emitted('1/16:4,1/17:116,2/18:118,2/19:18,2/18:11,2/19:105')
palette(false)
pad:touch_cb(1, 5, 0, 0)
palette(true)
pad:touch_cb(0, 1, 60, 70)
expect('1/16:57,1/17:51,2/18:57,2/19:51', at(60,70), nil)
doubleTap(1, 60, 70) -- Tapping the claimed linked control cannot exit.
expect('', at(60,70), nil)
doubleTap(1, 100, 90)
latched = false
emitted('') -- Claimed linked control keeps both MIDI mappings.
pad:touch_cb(0, 1, 127, 127)
expect('1/16:127,1/17:0,2/18:127,2/19:0', at(127,127), nil)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:0,2/18:0', nil, nil)

-- Corner is fully playable, including linking on B's first down and releasing before the first timer tick.
pad:touch_cb(0, 4, 0, 127)
pad:touch_cb(1, 4, 8, 120)
palette(true)
emitted('1/16:0,1/17:0,2/18:0,2/19:0')
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
emitted('') -- Both axes were already inside the zero taper.
advance(255)
palette(true)
assert(light(1, 8, 0) == 8, 'released merge ripple must reach the opposite corner in pink')
-- A new contact is Dual immediately, even while the pink tail is fading.
pad:touch_cb(0, 4, 0, 0)
palette(false)
pad:touch_cb(1, 4, 127, 0)
pad:touch_cb(1, 5, 127, 0)
pad:touch_cb(0, 5, 0, 0)
emitted('1/16:0,1/17:127,2/18:127,2/19:127,2/18:0,2/19:0,1/17:0')
advance(255)
assert(light(1, 8, 8) == 8 and light(2, 0, 8) == 8, 'both released waves must finish independently')
expect('', nil, nil) -- No more CCs, and every layer eventually goes dark.

pad:touch_cb(0, 4, 0, 0)
pad:touch_cb(1, 4, 127, 0)
doubleTap(2, 60, 60)
latched = true
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
advance(255)
assert(light(1, 8, 8) == 8 and light(2, 0, 8) == 8, 'Latch flash must not cancel either wave')
expect('1/16:0,1/17:127,2/18:127,2/19:127', at(0,0), at(127,0))
doubleTap(3, 60, 60)
latched = false
emitted(resets)
expect('', nil, nil)

-- Replay the top-right border gesture: exit Latch, tap, then capture and drag A.
for _, delay in ipairs({4, 14, 29, 59, 61, 89}) do
  freeze()
  pad:touch_cb(0, 4, 122, 0)
  now = now + 65000
  pad:touch_cb(0, 5, 122, 0)
  now = now + 68000
  pad:touch_cb(0, 4, 119, 1)
  now = now + 65000
  pad:touch_cb(0, 5, 119, 2)
  latched = false
  emitted(resets)
  whiteFrame(255)
  advance(delay)
  pad:touch_cb(0, 4, 118, 7)
  emitted('1/16:126,1/17:127')
  local untilFade = 15 - delay % 15
  advance(untilFade)
  local level = 255
  for i = 1, delay // 15 + 1 do level = faded(level) end
  whiteFrame(level)
  advance(64 - untilFade)
  pad:touch_cb(0, 5, 118, 7)
  emitted('1/16:0,1/17:0')
  advance(85)
  pad:touch_cb(0, 4, 120, 2)
  pad:touch_cb(0, 1, 40, 98)
  expect('1/16:127,1/17:127,1/16:22,1/17:10', at(40, 98), nil)
  pad:touch_cb(0, 5, 40, 98)
  expect('1/16:0,1/17:0', nil, nil)
end

-- Park A near bottom-left while B plays. Jitter inside A's taper must stay silent.
pad:touch_cb(0, 4, 2, 126)
pad:touch_cb(1, 4, 95, 32)
emitted('1/16:0,1/17:0,2/18:114,2/19:114')
pad:touch_cb(0, 1, 9, 118)
pad:touch_cb(1, 1, 127, 0)
emitted('2/18:127,2/19:127')
pad:touch_cb(0, 1, 10, 117)
emitted('1/16:1,1/17:1')
pad:touch_cb(0, 5, 10, 117)
pad:touch_cb(1, 5, 127, 0)
expect(resets, nil, nil)

-- Sweep both raw axes and check every rounded value, including duplicate suppression.
local previous
for raw = 0, 127 do
  pad:touch_cb(0, raw == 0 and 4 or 1, raw, 127 - raw)
  local t = raw / 127
  local cc = math.floor(127 * t^2 / (t^2 + (1-t)^2) + math.min(0.5, raw / 64))
  if raw <= 9 then assert(cc == 0) end
  if raw >= 120 then assert(cc == 127) end
  emitted(cc ~= previous and ('1/16:' .. cc .. ',1/17:' .. cc) or '')
  previous = cc
end
pad:touch_cb(0, 5, 127, 0)
expect('1/16:0,1/17:0', nil, nil)
