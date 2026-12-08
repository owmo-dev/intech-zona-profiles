return function(left, top, size)
  local middle = size // 2
  local function brightness(col, row, cx, cy)
    if col == cx and row == cy then return 0 end
    if math.abs(col - cx) <= 1 and math.abs(row - cy) <= 1 then return 255 end
    return (col == middle or row == middle) and 38 or 0
  end
  local lastX, lastY
  return function(x, y)
    if x == lastX and y == lastY then return end
    for row = 0, size - 1 do
      for col = 0, size - 1 do
        local level = brightness(col, row, x, y)
        if not lastX or level ~= brightness(col, row, lastX, lastY) then
          local address = led_address_get(0, left + col + 9 * (top + row))
          if not lastX then
            led_color_min(address, 1, 0, 0, 0)
            -- The axes use the low end of this blue ramp; the outline uses full white.
            led_color_mid(address, 1, 66, 94, 128)
            led_color_max(address, 1, 255, 255, 255)
            led_animation_phase_rate_type(address, 1, 0, 0, 0)
          end
          led_value(address, 1, level)
        end
      end
    end
    lastX, lastY = x, y
  end
end
