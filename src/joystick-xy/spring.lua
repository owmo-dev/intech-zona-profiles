if not JoyReturn then return end
local elapsed = (micros() - JoyReturn) & 0x7fffffff
local t = math.min(1, elapsed / RETURN_US)
JoyX = math.floor(JoyFromX + (512 - JoyFromX) * t * t + 0.5)
JoyY = math.floor(JoyFromY + (512 - JoyFromY) * t * t + 0.5)
JoyMove(JoyX, JoyY)
if t < 1 then
  timer_start(0, math.min(15, (RETURN_US - elapsed + 999) // 1000))
else
  JoyReturn = nil
end
