-- Setup calls this event once. Physical side-button presses still change pages.
if XYBeat then page_load(page_next()) return end
XYBeat, XYPhase, XYPeak = 50 -- Quarter note in 10 ms frames; 120 BPM until a clock is learned.
rx_mode(2, 3) -- Forward USB real-time messages and handle external input.

-- Only Start establishes a beat reference.
local previous, start, lastWindow, count, playing, phase
self.rtmrx_cb = function(_, header, byte)
  local now = micros()
  -- A healthy one-shot fires within 10 ms. Stop may be the last clock input.
  if XYPhase and (byte == 252 or now - XYArmed >= 15000) then XYWake(true) end
  if byte == 248 then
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
  elseif byte >= 250 and byte <= 252 then
    if byte == 250 then phase = 0 end
    playing = byte ~= 252 and phase ~= nil
    XYDivisor = playing and 2 or 1
    if XYStars and XYB then XYStars(XYDivisor, nil, true) end
    previous = nil -- Discard partial measurements, not the learned tempo.
  end
end

function XYRelease()
  local start, steps = micros(), XYBeat
  XYReturning = function()
    local left = math.max(0, steps - (micros() - start) // 10000)
    return left * left, steps * steps
  end
end

-- Releasing the linked star resets MIDI immediately, not the color of light still fading.
local linkedPalette
function XYWave(v, x, y)
  if v == XYA and XYLinked ~= linkedPalette then
    linkedPalette = XYLinked
    v.color(linkedPalette and L_RED or A_RED, linkedPalette and L_GREEN or A_GREEN, linkedPalette and L_BLUE or A_BLUE)
  end
  -- Slots are newest first. Replacing the second stops the oldest front, not its trail.
  v[2], v[1] = v[1], {x = x, y = y, radius = RIPPLE_START, start = micros(), interval = XYBeat * 5000 // RIPPLE_SPAN}
end
