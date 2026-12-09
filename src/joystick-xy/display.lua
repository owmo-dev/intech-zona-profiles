local abs = math.abs
local painted = {}
local lastX, lastY, lastLatch
local function draw(x, y, latch)
  if x == lastX and y == lastY and latch == lastLatch then return end
  for index = 0, LAST_CELL do
    local col, row = index % SIDE, index // SIDE
    local outline = math.max(abs(col - x), abs(row - y)) == 1 and 255 or 0
    LATCH_BORDER
    if painted[index] ~= outline then
      local address = led_address_get(0, LED_CELL)
      if not painted[index] then
        -- Phase zero reveals this cell's fixed guide; phase 255 draws the white outline.
        local dx, dy = col - MIDDLE, MIDDLE - row
        local high = dy == 0 and X_RAMP or dx == 0 and Y_RAMP
        local r, g, b = 0, 0, 0
        if index == CENTRE_CELL then
          r, g, b = CROSS_RGB
        elseif high then
          local low = 24 - high
          r = (ORANGE_R * low + 12) // 24
          g = (ORANGE_G * low + CYAN_G * high + 12) // 24
          b = (CYAN_B * high + 12) // 24
        end
        led_color_min(address, 1, r, g, b)
        LATCH_MID_COLOR
        led_color_max(address, 1, 255, 255, 255)
        led_animation_phase_rate_type(address, 1, 0, 0, 0)
      end
      led_value(address, 1, outline)
      painted[index] = outline
    end
  end
  lastX, lastY, lastLatch = x, y, latch
end
draw(MIDDLE, MIDDLE)
