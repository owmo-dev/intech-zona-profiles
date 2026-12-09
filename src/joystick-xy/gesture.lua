-- Setup calls the utility event once to install the gesture. Keep the side button.
if JoyTap then page_load(page_next()) return end
local active, previous = {}
local function near(point, x, y)
  return (x - point[1])^2 + (y - point[2])^2 <= 96^2
end
function JoyTap(id, down, up, x, y, onControl)
  local tap = active[id]
  if onControl then active[id] = nil return end
  if not down and not tap then return end
  local now = micros()
  if down and not tap then
    tap = {x, y, now}
    -- Only a tap that started after the first release can complete the pair.
    if previous and near(previous, x, y) then
      tap[4], previous = previous[3], nil
    end
    active[id] = tap
  end
  if ((now - tap[3]) & 0x7fffffff) > 220000 or not near(tap, x, y) then
    active[id] = nil
  elseif up then
    active[id] = nil
    if tap[4] and ((now - tap[4]) & 0x7fffffff) <= 350000 then return true end
    tap[3], previous = now, tap
  end
end
