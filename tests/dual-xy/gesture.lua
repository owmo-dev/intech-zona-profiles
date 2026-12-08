local midi, lights, ranges = {}, {[0] = {}, {}, {}}, {}
local colors = {[0] = {255, 255, 255}, {0, 160, 220}, {220, 100, 0}}
local whiteWrites = 0
local pink = {}
local pad = {
  txmi = function(_, v) ranges.xmin = v end, txma = function(_, v) ranges.xmax = v end,
  tymi = function(_, v) ranges.ymin = v end, tyma = function(_, v) ranges.ymax = v end,
}

for address = 0, 80 do lights[0][address] = 80 end -- A previous page may have left LEDs lit.
local pending = false
local now, pageLoads, rx = 0, 0, false
local api = {
  gmicros = function() return now end,
  grxm = function(kind, mode) assert(kind == 2 and mode == 3); rx = true end,
  gpn = function() return 2 end,
  gpl = function(page) assert(page == 2); pageLoads = pageLoads + 1 end,
  math = math, ipairs = ipairs, pairs = pairs,
  gtt = function(element, ms) assert(element == 0 and (ms == 5 or ms == 10)); pending = ms end,
  next = next,
  glag = function(element, cell)
    assert(element == 0 and cell >= 0 and cell <= 80 and cell % 1 == 0)
    return 80 - cell -- Firmware addresses need not match cell indices.
  end,
  gls = function(_, layer, shape) assert(colors[layer] and shape == 0) end,
  glf = function(_, layer, rate) assert(colors[layer] and rate == 0) end,
  glc = function(address, layer, r, g, b, black_min)
    local rgb = colors[layer]
    local linked = layer == 1 and r == 255 and g == 40 and b == 220
    assert((linked or r == rgb[1] and g == rgb[2] and b == rgb[3]) and black_min == 1)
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
assert(load(system_setup, 'system setup', 't', api))()
assert(rx and pageLoads == 0 and system.rtmrx_cb)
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

local latched, running = false, false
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
  local function axis(value)
    local pos = math.floor(value * 64 / 127 + 0.5) / 8
    return math.floor(pos + 0.5)
  end
  local dist = math.abs(x - axis(point[1])) + math.abs(y - axis(point[2]))
  if dist == 0 then return 255 end
  if dist == 1 then return 215 end
  return 0
end

local function frame(layer, point, divisor)
  for cell = 0, 80 do
    local x, y = cell % 9, cell // 9
    assert(light(layer, x, y) == shape(point, x, y) // (divisor or 1), 'wrong light on layer ' .. layer .. ', cell ' .. cell)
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
  frame(1, cyan, running and 2 or 1)
  frame(2, amber, running and 2 or 1)
  whiteFrame()
end

local home = at(0, 127)
local function checkStartup()
  for _, sample in ipairs({{2, 80}, {3, 76}}) do
    local radius, brightness = sample[1], sample[2]
    if radius == 3 then advance(20) end
    for layer = 1, 2 do
      local topX = layer == 1 and 8 or 0
      for y = 0, 8 do
        for x = 0, 8 do
          local top = math.abs(x - topX) + y
          local bottom = math.abs(x - (8 - topX)) + 8 - y
          if top == radius or bottom == radius then
            assert(light(layer, x, y) == brightness, 'missing startup ring')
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
pad:touch_cb(2, 4, 127, 64); expect('1/16:127,1/17:63', at(127, 64), nil)
pad:touch_cb(2, 1, 126, 64); expect('1/16:126', at(126, 64), nil) -- Same cell, distinct CC.
pad:touch_cb(2, 1, 126, 64); expect('', at(126, 64), nil)
pad:touch_cb(0, 4, 0, 0);    expect('2/18:0,2/19:127', at(126, 64), at(0, 0))
pad:touch_cb(0, 1, 100, 64); expect('2/18:100,2/19:63', at(126, 64), at(100, 64))
pad:touch_cb(2, 1, 0, 0);    expect('1/16:0,1/17:127', at(0, 0), at(100, 64))
latched = true
pad:touch_cb(3, 4, 10, 10);  expect('', at(0, 0), at(100, 64)) -- Toggle once; no MIDI.
local afterToggle = whiteWrites
pad:touch_cb(3, 4, 10, 10);  expect('', at(0, 0), at(100, 64)) -- Duplicate down.
pad:touch_cb(3, 1, 20, 20);  expect('', at(0, 0), at(100, 64))
pad:touch_cb(4, 4, 10, 10);  expect('', at(0, 0), at(100, 64)) -- Fourth finger.
pad:touch_cb(3, 5, 20, 20);  expect('', at(0, 0), at(100, 64))
assert(whiteWrites == afterToggle, 'duplicate and fourth finger must not flash')
latched = false
pad:touch_cb(3, 9, 20, 20);  expect('', at(0, 0), at(100, 64)) -- Coalesced tap toggles back.
assert(whiteWrites > afterToggle, 'toggling off must also flash')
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
-- Cross in Hold, then separate before lifting: both remain independent.
pad:touch_cb(1, 1, 34, 110); expect('2/18:34,2/19:17', at(34, 32), at(34, 110))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0);    expect('', at(34, 32), at(34, 110))
pad:touch_cb(0, 4, 33, 108); expect('2/18:33,2/19:19', at(34, 32), at(33, 108))
pad:touch_cb(1, 4, 33, 31);  expect('1/16:33,1/17:96', at(33, 31), at(33, 108))
latched = false
pad:touch_cb(2, 9, 60, 60);  expect('', at(33, 31), at(33, 108))
pad:touch_cb(1, 5, 0, 0);    expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)

-- Compare complete frames, including the dim arms and pixels left by the ripple.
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
  assert(light(layer, 0, 7) == 59, 'first wave stopped when the second was launched')
  assert(light(layer, 6, 1) == 76, 'crossing fronts must show the brighter ring, not add')
  pad:touch_cb(1, 9, 127, 127)
  assert(light(layer, 0, 7) == 59, 'eviction must not erase light already emitted')
  advance(15)
  assert(light(layer, 0, 7) == faded(59), 'the retired front must decay normally')
  advance(15)
  assert(light(layer, 0, 8) == 0, 'the oldest front must not advance after eviction')
  assert(light(layer, 3, 0) == 68 and light(layer, 5, 8) == 76, 'both newer waves must advance')
  if layer == 2 then
    assert(light(1, 0, 0) == 55, 'rapid B taps must not displace the A ripple')
    pad:touch_cb(0, 5, 64, 64)
  end
  midi = {}
  expect('', nil, nil) -- Settles to black without further touches or MIDI.
end
pad:touch_cb(1, 4, 64, 64)
assert(light(1, 5, 5) == 80) -- Radius two, away from the bright axes.
advance()
assert(light(1, 5, 5) == 80 and light(1, 6, 5) == 0)
advance()
assert(light(1, 6, 5) == 76)
assert(light(1, 5, 5) == 80, 'a vacated ripple pixel holds until the next fade tick')
assert(light(1, 4, 4) == 255 and light(1, 5, 4) == 215, 'the star must retain its brightness')
pad:touch_cb(1, 1, 127, 64)
assert(light(1, 6, 5) == 76, 'the ripple stays at the press location')
pending = false -- A new press must recover a dropped one-shot.
pad:touch_cb(0, 4, 0, 0)
advance()
assert(light(1, 2, 3) == 76 and light(2, 1, 1) == 80)
assert(light(1, 5, 5) == faded(80), 'a second press must not postpone the first layer’s fade tick')
pad:touch_cb(0, 4, 0, 0)
advance()
assert(light(2, 2, 1) == 76, 'duplicate down restarted the ripple')
-- At 120 BPM the 14-spacing sweep takes 250 ms (sampled every 10 ms).
local amberTail = snapshot(2)
for elapsed = 25, 250, 5 do
  advance(5)
  local motionTime = elapsed - elapsed % 10
  local radius = math.min(16, 2 + motionTime * 14 // 250)
  for y = 0, 8 do
    for x = 0, 8 do
      local expected = shape(at(0, 0), x, y)
      if x + y == radius then expected = math.ceil(20 + (16 - radius) * 60 / 14) end
      local cell = y * 9 + x
      if expected == 0 then
        expected = amberTail[cell]
        if (elapsed + 20) % 15 == 0 then expected = faded(expected) end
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
pad:touch_cb(1, 1, 40, 32)
settle()
assert(light(1, 2, 2) == 215 and light(1, 3, 2) == 255, 'the cross follows the nearest LED')

latched = true
pad:touch_cb(2, 9, 32, 32)
whiteFrame(255)
advance(14)
whiteFrame(255)
advance(1)
whiteFrame(faded(255))
advance(15)
whiteFrame(faded(faded(255)))
settle()
frame(2, at(0, 0)) -- The same star clips at the corner in Hold.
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
pad:touch_cb(2, 9, 32, 32)
whiteFrame(255)
settle()
before = snapshot(1)
pad:touch_cb(1, 5, 0, 0)
assert(light(1, 3, 2) == before[21] and before[21] == 255, 'release should not erase the footprint')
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
pad:touch_cb(2, 9, 60, 60)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:20,1/17:87,2/18:100,2/19:47', at(20, 40), at(100, 80))
local heldWrites = whiteWrites

pad:touch_cb(0, 4, 38, 58) -- Outside the 24-unit circle despite being within 24 on each axis.
pad:touch_cb(0, 1, 20, 40)
pad:touch_cb(0, 4, 20, 40) -- Duplicate down cannot turn the miss into a hit.
expect('', at(20, 40), at(100, 80))
pad:touch_cb(1, 4, 44, 40); expect('1/16:44,1/17:87', at(44, 40), at(100, 80)) -- Exactly on the boundary.
pad:touch_cb(2, 4, 44, 40) -- On occupied cyan, not near free amber.
pad:touch_cb(2, 1, 100, 80); expect('', at(44, 40), at(100, 80))
pad:touch_cb(3, 4, 100, 80); expect('2/18:100,2/19:47', at(44, 40), at(100, 80))
pad:touch_cb(0, 4, 55, 55) -- Even with both controls owned, a miss can't become the toggle.
assert(whiteWrites == heldWrites)
pad:touch_cb(1, 5, 0, 0)
pad:touch_cb(0, 1, 44, 40); expect('', at(44, 40), at(100, 80))
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(0, 9, 65, 65); expect('', at(44, 40), at(100, 80)) -- A brief missed tap also releases its ID.
pad:touch_cb(0, 4, 44, 40); expect('1/16:44,1/17:87', at(44, 40), at(100, 80))
latched = false
pad:touch_cb(1, 9, 55, 55); expect('', at(44, 40), at(100, 80))
assert(whiteWrites > heldWrites)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(3, 5, 0, 0); expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)
pad:touch_cb(2, 1, 44, 40) -- Still ignored in Momentary, and must not block a fresh first finger.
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

-- Compare each 10 ms frame against the MIDI curve, including unchanged axes.
local function expectReturn(a, b, beforeTick, linked, steps)
  local voices = {}
  steps = steps or 50
  for i, point in ipairs({a, b}) do
    local x, y = point[1], 127 - point[2]
    voices[i] = {x = x, y = y, last = {x, y}, steps = steps}
  end
  assert(#midi == 0, 'double-tap must not snap the controls to zero')
  for tick = 1, steps do
    if beforeTick then beforeTick(tick) end
    advance()
    local messages = {}
    for i, v in ipairs(voices) do
      if tick <= v.steps then
        local left = v.steps - tick
        local function eased(start) return math.ceil(start * left^2 / v.steps^2) end
        local x, y = eased(v.x), eased(v.y)
        for axis, value in ipairs({x, y}) do
          if value ~= v.last[axis] then
            messages[#messages + 1] = i .. '/' .. (13 + 2*i + axis) .. ':' .. value
            v.last[axis] = value
          end
        end
        if left > 0 then
          local function nearest(raw) return ((raw * 64 + 63) // 127 + 4) // 8 end
          assert(light(linked and 1 or i, nearest(x), nearest(127 - y)) >= (running and 127 or 255), 'star did not follow MIDI')
          if linked then frame(2, nil) end
        end
      end
    end
    assert(table.concat(midi, ',') == table.concat(messages, ','), 'incorrect MIDI on return tick ' .. tick)
    midi = {}
  end
end

freeze()
pad:touch_cb(3, 9, 60, 60)
pad:gesture1_cb(0, 3, 480, 480) -- An empty single tap doesn't exit.
expect('', cyan, amber)
doubleTap(20, 30); expect('1/16:20,1/17:97,1/16:20,1/17:97', cyan, amber)
doubleTap(100, 90); expect('2/18:100,2/19:37,2/18:100,2/19:37', cyan, amber)
-- A touch on the pickup boundary followed by an empty touch isn't an empty pair.
pad:touch_cb(3, 9, 44, 30)
pad:touch_cb(3, 9, 69, 30)
pad:gesture1_cb(0, 4, 552, 240)
expect('1/16:44,1/17:97', at(44, 30), amber)
pad:touch_cb(3, 9, 54, 60)
pad:touch_cb(3, 9, 58, 60)
pad:gesture1_cb(0, 4, 464, 480)
latched = false
whiteFrame(255)
expectReturn(at(44, 30), amber)
expect('', nil, nil)
local function palette(linked)
  for address = 0, 80 do assert(pink[address] == linked, 'wrong primary color') end
end

freeze()
pad:touch_cb(0, 4, 20, 30); expect('1/16:20,1/17:97', cyan, amber)
doubleTap(60, 60)
latched = false
expectReturn(cyan, amber, function(tick)
  pad:touch_cb(0, 1, 90, 90) -- Already-held finger cannot steer.
  if tick == 1 then pad:touch_cb(2, 4, 80, 80) end
  doubleTap(60, 60) -- No new controls during the return.
end)
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(2, 1, 60, 60)
pad:touch_cb(2, 4, 60, 60)
pad:touch_cb(1, 4, 40, 40) -- Fresh touch works immediately, before trails settle.
expect('1/16:40,1/17:87', at(40, 40), nil)
pad:touch_cb(1, 5, 0, 0)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(2, 5, 0, 0); expect('1/16:0,1/17:0', nil, nil)

freeze()
pad:touch_cb(1, 4, 100, 90); expect('2/18:100,2/19:37', cyan, amber)
doubleTap(100, 90); expect('', cyan, amber) -- Occupied stars are protected too.
doubleTap(60, 60)
latched = false
expectReturn(cyan, amber, function(tick)
  if tick == 1 then pad:touch_cb(1, 5, 0, 0) end -- Release does not interrupt the return.
end)
pad:touch_cb(1, 1, 60, 60)
pad:touch_cb(1, 5, 0, 0); expect('', nil, nil)

pad:touch_cb(0, 4, 127, 0)
pad:touch_cb(1, 4, 0, 127) -- One full diagonal, one already home.
pad:touch_cb(2, 9, 60, 60)
latched = true
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:127,1/17:127,2/18:0,2/19:0', at(127, 0), home)
doubleTap(0, 127) -- In Hold, the corner is still a valid pickup, not a layout switch.
expect('2/18:0,2/19:0,2/18:0,2/19:0', at(127, 0), home)
doubleTap(60, 60)
latched = false
expectReturn(at(127, 0), home)
expect('', nil, nil)

-- Merge uses continuous surface coordinates, not LED cells. 25 apart stays Dual; exactly 24 merges in Momentary.
local function emitted(messages)
  assert(table.concat(midi, ',') == messages, 'expected ' .. messages .. '; got ' .. table.concat(midi, ','))
  midi = {}
end
local function startLinked()
  pad:touch_cb(0, 4, 20, 30); expect('1/16:20,1/17:97', cyan, nil)
  pad:touch_cb(1, 4, 45, 30); expect('2/18:45,2/19:97', cyan, at(45,30))
  palette(false)
  pad:touch_cb(1, 1, 44, 30)
  emitted('2/18:44')
  palette(true)
  assert(light(1, 3, 2) == 80, 'pink ripple starts at A, not B')
  advance(); emitted('2/18:32') -- Halfway at 10 ms.
  advance(); expect('2/18:20', cyan, nil)
end
startLinked()
pad:touch_cb(1, 1, 90, 90); expect('', cyan, nil)
pad:touch_cb(0, 1, 22, 31); expect('1/16:22,1/17:96,2/18:22,2/19:96', at(22,31), nil)
pad:touch_cb(0, 5, 0, 0); expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)
pad:touch_cb(1, 1, 90, 90)
pad:touch_cb(1, 5, 0, 0); expect('', nil, nil)

-- Merging doesn't toggle. Hold pink, lift B, then use just one extra tap in either direction.
startLinked()
pad:touch_cb(1, 5, 0, 0); expect('', cyan, nil)
pad:touch_cb(1, 4, 90, 90)
latched = true
expect('', cyan, nil)
pad:touch_cb(1, 4, 90, 90) -- Duplicate down cannot toggle back.
pad:touch_cb(1, 1, 20, 30); expect('', cyan, nil)
pad:touch_cb(1, 5, 0, 0)
pad:touch_cb(0, 5, 0, 0); expect('', cyan, nil)
pad:touch_cb(1, 9, 90, 90); expect('', cyan, nil) -- A lone off-star tap cannot toggle.
pad:touch_cb(0, 4, 20, 30); expect('1/16:20,1/17:97,2/18:20,2/19:97', cyan, nil)
pad:touch_cb(1, 9, 60, 60)
latched = false
expect('', cyan, nil)
pad:touch_cb(0, 5, 0, 0); expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)

-- B crossing frozen A doesn't link until its controlling finger lifts.
freeze()
pad:touch_cb(1, 4, 100, 90); expect('2/18:100,2/19:37', cyan, amber)
pad:touch_cb(1, 1, 20, 30); expect('2/18:20,2/19:97', cyan, cyan)
palette(false)
pad:touch_cb(1, 1, 20, 55); expect('2/19:72', cyan, at(20,55))
pad:touch_cb(1, 5, 0, 0); expect('', cyan, at(20,55))
palette(false) -- Just beyond the threshold on release stays Dual.
pad:touch_cb(1, 4, 20, 54); expect('2/18:20,2/19:73', cyan, at(20,54))
pad:touch_cb(1, 5, 0, 0)
palette(true)
expect('2/19:85,2/19:97', cyan, nil)
pad:touch_cb(1, 4, 90, 90)
pad:touch_cb(1, 1, 20, 30)
pad:touch_cb(1, 5, 0, 0); expect('', cyan, nil)
pad:touch_cb(0, 4, 24, 30); expect('1/16:24,1/17:97,2/18:24,2/19:97', at(24,30), nil)
pad:touch_cb(0, 5, 0, 0)
doubleTap(90, 90)
latched = false
expectReturn(at(24,30), at(24,30), nil, true)
expect('', nil, nil)

-- Releasing A near a still-owned B freezes L at A. B's finger never inherits L.
freeze()
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(1, 4, 100, 90)
pad:touch_cb(0, 1, 100, 80)
palette(false)
emitted('1/16:20,1/17:97,2/18:100,2/19:37,1/16:100,1/17:47')
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 1, 0, 0)
pad:touch_cb(1, 5, 0, 0); expect('2/19:42,2/19:47', at(100,80), nil)
palette(true)

-- The still-held A owner survives a B drop; ending the gesture cancels any pending interpolation.
doubleTap(60, 60)
latched = false
expectReturn(at(100,80), at(100,80), nil, true)
expect('', nil, nil)
freeze()
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(1, 4, 100, 90)
pad:touch_cb(1, 1, 30, 40)
emitted('1/16:20,1/17:97,2/18:100,2/19:37,2/18:30,2/19:87')
palette(false)
pad:touch_cb(1, 5, 0, 0)
palette(true)
pad:touch_cb(0, 1, 60, 70)
expect('1/16:60,1/17:57,2/18:60,2/19:57', at(60,70), nil)
pad:touch_cb(1, 4, 100, 90)
latched = false
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)

-- Corner is fully playable, including linking on B's first down and releasing before the first timer tick.
pad:touch_cb(0, 4, 0, 127)
pad:touch_cb(1, 4, 8, 120)
palette(true)
emitted('1/16:0,1/17:0,2/18:8,2/19:7')
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
emitted('2/18:0,2/19:0')
advance(250)
palette(true)
assert(light(1, 8, 0) == 20, 'released merge ripple must reach the opposite corner in pink')
-- A new contact is Dual immediately, even while the pink tail is fading.
pad:touch_cb(0, 4, 0, 0)
palette(false)
pad:touch_cb(1, 4, 127, 0)
pad:touch_cb(1, 5, 127, 0)
pad:touch_cb(0, 5, 0, 0)
emitted('1/16:0,1/17:127,2/18:127,2/19:127,2/18:0,2/19:0,1/17:0')
advance(250)
assert(light(1, 8, 8) == 20 and light(2, 0, 8) == 20, 'both released waves must finish independently')
expect('', nil, nil) -- No more CCs, and every layer eventually goes dark.

pad:touch_cb(0, 4, 0, 0)
pad:touch_cb(1, 4, 127, 0)
pad:touch_cb(2, 9, 60, 60)
latched = true
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
advance(250)
assert(light(1, 8, 8) == 20 and light(2, 0, 8) == 20, 'Latch flash must not cancel either wave')
expect('1/16:0,1/17:127,2/18:127,2/19:127', at(0,0), at(127,0))
doubleTap(60, 60)
latched = false
expectReturn(at(0,0), at(127,0))
expect('', nil, nil)

-- Feed actual RTM callbacks, then verify the resulting CC curve rather than
-- inspecting the profile's private tempo variable.
local started = false
local function clock(byte)
  if byte == 250 then started, running = true, true
  elseif byte == 251 then running = started
  elseif byte == 252 then running = false end
  system:rtmrx_cb({13}, byte)
end
local function pulses(interval, count)
  for i = 1, count do
    now = now + interval
    clock(248)
  end
end
local function timedExit(steps, during)
  doubleTap(60, 60)
  latched = false
  expectReturn(cyan, amber, during, false, steps)
  expect('', nil, nil)
end

local function dualFrame(divisor)
  frame(1, cyan, divisor)
  frame(2, amber, divisor)
  whiteFrame(0, 20)
  assert(#midi == 0, 'a beat must not send CCs')
end

-- Clock and Continue before the first Start can set tempo but never arm the lights.
clock(248)
whiteFrame()
clock(251)
pulses(31250, 25)
whiteFrame()
freeze()
pulses(31250, 24)
dualFrame(1)
clock(250)
dualFrame(2)
pulses(31250, 13) -- 80 BPM: 750 ms.
timedExit(75, function(tick)
  if tick == 2 then clock(252) end -- Losing transport cannot stall this release.
end)

freeze()
now = now + 30000000
clock(251)
pulses(20000, 3) -- Too little information to replace the last good tempo.
timedExit(75)

freeze()
pulses(20000, 13) -- Reacquire at 125 BPM: 480 ms.
timedExit(48, function(tick)
  -- Switch to 250 BPM during the glide; only the next release should change.
  clock(248)
end)
freeze()
timedExit(24) -- Clock disappeared without Stop: retain 250 BPM.

-- Start arms brightness only. The two frozen stars peak on the beat for a
-- quarter of the learned 750 ms beat. Their 5-pixel footprints and border never grow.
freeze()
pulses(31250, 13)
clock(250)
dualFrame(2)
pulses(31250, 1)
dualFrame(1)
advance(180)
dualFrame(1)
advance(15)
assert(light(1, 1, 2) == faded(255) and light(2, 6, 6) == faded(255))
whiteFrame(0, 20)
settle()
dualFrame(2)
now = now + 300000
pulses(31250, 1) -- First tick after a gap re-anchors the beat.
dualFrame(1)
clock(252)
dualFrame(1)
pulses(31250, 24)
dualFrame(1)
clock(251)
dualFrame(2)
pulses(31250, 23)
dualFrame(2)
pulses(31250, 1)
dualFrame(1)
settle() -- Without more clock, a single pulse still decays.
dualFrame(2)
clock(252)

-- A toggle flashes the entire pad even with transport stopped. The return
-- still uses the learned 80 BPM, and the colored ripple still takes half a beat.
doubleTap(0, 0)
latched = false
whiteFrame(255)
expectReturn(cyan, amber, nil, false, 75)
expect('', nil, nil)
pad:touch_cb(0, 4, 0, 0)
for tick = 1, 37 do advance(); assert(light(1, 8, 8) == 0) end
advance()
assert(light(1, 8, 8) == 20)
pad:touch_cb(0, 5, 0, 0)
expect('1/16:0,1/17:127,1/17:0', nil, nil)

startLinked()
clock(250)
pulses(31250, 1)
frame(1, cyan)
whiteFrame()
frame(2, nil)
palette(true)
assert(#midi == 0)
clock(252)
frame(1, cyan)
pad:touch_cb(0, 5, 0, 0)
pad:touch_cb(1, 5, 0, 0)
expect('1/16:0,1/17:0,2/18:0,2/19:0', nil, nil)
clock(250)
pulses(31250, 25)
whiteFrame() -- No Momentary beat flash on an empty pad.
pad:touch_cb(0, 4, 20, 30)
expect('1/16:20,1/17:97', cyan, nil)
pulses(31250, 24)
frame(1, cyan)
whiteFrame()
settle()
frame(1, cyan, 2)
whiteFrame()
clock(252)
frame(1, cyan)
pulses(31250, 24)
frame(1, cyan)
whiteFrame()
assert(#midi == 0)

-- Lose a one-shot just after a Momentary release on the beat. Clocks keep
-- arriving, but there is no star left for the beat handler to repaint.
clock(250)
clock(248)
pad:touch_cb(0, 5, 20, 30)
emitted('1/16:0,1/17:0')
assert(pending and light(1, 1, 2) == 255)
pending = false
for i = 1, 48 do
  if pending then advance(20) else now = now + 20000 end
  clock(248)
end
frame(1, nil)
frame(2, nil)
whiteFrame()
assert(not pending and #midi == 0, 'an empty pad must stay idle even with clock')

-- Stop can arrive before a missed tick is overdue, then no further input.
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(0, 5, 20, 30)
pending = false
clock(252)
expect('1/16:20,1/17:97,1/16:0,1/17:0', nil, nil)

-- If clock disappears without Stop, the release itself must restart decay.
pad:touch_cb(0, 4, 20, 30)
clock(250)
clock(248)
pending = false
pad:touch_cb(0, 5, 20, 30)
expect('1/16:20,1/17:97,1/16:0,1/17:0', nil, nil)
clock(252)

-- Recovery in Latch clears only the trail, not the stars or the border.
freeze()
clock(250)
clock(248)
pad:touch_cb(0, 4, 20, 30)
pad:touch_cb(0, 1, 50, 30)
pad:touch_cb(0, 5, 50, 30)
emitted('1/16:20,1/17:97,1/16:50')
pending = false
now = now + 20000
clock(248)
expect('', at(50,30), amber)
