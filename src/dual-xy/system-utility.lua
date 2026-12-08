-- Setup calls this event before assigning the layers. Later calls are side-button presses.
if XYLayers then page_load(page_next()) return end

function XYLift(v, force)
  if XYLatch then
    XYMerge()
  elseif v.x then
    v.send(0, 127, force)
    XYLinked, v.x = nil
    XYPaint(v, true)
  end
end

function XYMode(owner_a, owner_b)
  XYLatch = not XYLatch
  for cell = 0, GRID_LAST_CELL do
    XYWhite.ink[cell] = XYLatch and (cell < GRID_SIDE or cell >= GRID_LAST_ROW_START or
      cell % GRID_SIDE == 0 or cell % GRID_SIDE == GRID_LAST_AXIS) and 20 or 0
    XYWhite.draw(cell, 255)
  end
  if not XYLatch then
    if not owner_a then XYLift(XYA, true) end
    if not owner_b then XYLift(XYB, true) end
  end
  XYWake(true)
end

-- Releasing the linked star resets MIDI immediately, not the color of light still fading.
local linkedPalette
function XYWave(v, x, y)
  if v == XYA and XYLinked ~= linkedPalette then
    linkedPalette = XYLinked
    v.color(linkedPalette and L_RED or A_RED, linkedPalette and L_GREEN or A_GREEN, linkedPalette and L_BLUE or A_BLUE)
  end
  -- Slots are newest first. Replacing the second stops the oldest front, not its trail.
  v[2], v[1] = v[1], {x = x, y = y, radius = RIPPLE_START, start = micros()}
end

-- Recognize two raw taps even while other fingers are held. Each tap gets 220 ms;
-- the releases must be within 350 ms and the touchdown points within 12 units.
local current, previous, released
local function near(tap, x, y)
  return (tap[1] - x)^2 + (tap[2] - y)^2 <= 144 -- 12 units squared.
end

function XYTap(id, down, up, x, y)
  if not id then current, previous = nil return end
  local now = micros()
  if down then
    if current or previous and not near(previous, x, y) then previous = nil end
    current = {x, y, now, id}
  end
  if not current or current[4] ~= id then return end
  local duration = now - current[3]
  if duration < 0 or duration > 220000 or not near(current, x, y) then
    current, previous = nil
  elseif up then
    local gap = previous and now - released
    previous, current, released = current, nil, now
    if gap and gap >= 0 and gap <= 350000 then previous = nil return true end
  end
end
