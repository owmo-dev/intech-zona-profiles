-- Standalone Editor touch element: owns no system events or timers.
local function touch(move)
  local owner
  return function(_, id, event, x, y)
    if not owner and (event == 4 or event == 9) then
      owner = move(x, y, true) and event == 4 and id
    elseif id == owner then
      if event == 1 then move(x, y) elseif event == 3 or event >= 5 then owner = nil end
    end
  end
end
