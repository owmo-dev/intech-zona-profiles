-- Setup calls this event once. Physical side-button presses still change pages.
if XYBeat then page_load(page_next()) return end
XYBeat = 50 -- Quarter note in 10 ms frames; 120 BPM until a clock is learned.
rx_mode(2, 3) -- Forward USB real-time messages and handle external input.

-- Only Start establishes a beat reference.
local previous, start, lastWindow, count, playing, phase
self.rtmrx_cb = function(_, header, byte)
  if byte == 248 then
    local now = micros()
    if not previous or now - previous < 0 or now - previous > 250000 then
      if previous and playing then phase = 0 end -- Re-anchor on the first tick after a gap.
      start, count, lastWindow = now, 0, nil
    else
      count = count + 1
      if count == 6 then
        local window = now - start
        -- Two comparable six-pulse windows reject gaps and smooth USB jitter.
        if lastWindow and window > 0 and math.abs(window - lastWindow) <= window // 8 then
          XYBeat = math.max(1, (window + lastWindow + 2500) // 5000)
        end
        start, count, lastWindow = now, 0, window
      end
    end
    previous = now
    if playing then
      if phase == 0 and XYStars and XYB and (XYA.x or XYB.x) then
        XYStars(1, now)
      end
      phase = (phase + 1) % 24
    end
  elseif byte == 250 or byte == 251 or byte == 252 then
    if byte == 250 then phase = 0 end
    playing = byte ~= 252 and phase ~= nil
    XYDivisor = playing and 2 or 1
    if XYStars and XYB then XYStars(XYDivisor, nil, true) end
    previous = nil -- Discard partial measurements, not the learned tempo.
  end
end

function XYRelease()
  local start, steps = micros(), XYBeat
  for _, v in ipairs({XYA, XYB}) do
    v.fromX, v.fromY = v.rawX, v.rawY
  end
  XYReturning = function()
    local left = math.max(0, steps - (micros() - start) // 10000)
    return left * left, steps * steps
  end
end

-- Releasing pink resets MIDI immediately, not the color of light still fading.
local pink
function XYWave(v, x, y)
  if v == XYA and XYLinked ~= pink then
    pink = XYLinked
    v.color(pink and 255 or 0, pink and 40 or 160, 220)
  end
  v.ox, v.oy, v.radius = x, y, 2
  v.start, v.interval = micros(), XYBeat * 5000 // 14
end
