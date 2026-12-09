-- The system initializes before the touch element installs its move callback.
JoyTap, JoyReturn, JoyLatch = nil
self:map()
local owner, grabX, grabY
-- Anchor each axis to the grab without losing either end of its travel.
local function travel(finger, position)
  return function(raw)
    if raw == finger then return position end
    if raw < finger then return raw * position // finger end
    return position + (raw - finger) * (1023 - position) // (1023 - finger)
  end
end
JoyX, JoyY = 512, 512
local function cell(raw)
  return raw * 9 // 1024
end
local function startReturn()
  if JoyX ~= 512 or JoyY ~= 512 then
    JoyReturn = micros()
    JoyFromX, JoyFromY = JoyX, JoyY
    timer_start(0, math.min(15, RETURN_MS))
  end
end
function JoyTouch(_, id, event, x, y)
  local down = event == 4 or event == 9
  local up = event == 3 or event >= 5
  if id ~= owner then
    local col, row = cell(JoyX), cell(JoyY)
    local onControl = math.abs(cell(x) - col) <= 1 and math.abs(cell(y) - row) <= 1
    if owner or not down or not onControl then
      if JoyTap(id, down, up, x, y, onControl) then
        JoyLatch = not JoyLatch
        JoyDraw(col, row, JoyLatch)
        if JoyLatch then JoyReturn = nil elseif not owner then startReturn() end
      end
      return
    end
    owner, JoyReturn = id, nil
    grabX, grabY = travel(x, JoyX), travel(y, JoyY)
    JoyMove(JoyX, JoyY, true, JoyLatch)
  elseif event == 1 then
    JoyX, JoyY = grabX(x), grabY(y)
    JoyMove(JoyX, JoyY, false, JoyLatch)
  end
  if up then
    owner = nil
    if not JoyLatch then startReturn() end
  end
end
