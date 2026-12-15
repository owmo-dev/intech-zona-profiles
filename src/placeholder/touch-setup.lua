-- Replace any touch handler left by the previous profile during a live install.
self.touch_cb = function() end

-- One 5-bit mask per row, top to bottom. Pages are zero-based, slots are 1–4.
local digits = {
  { 4, 12, 4, 4, 4, 4, 14 },
  { 14, 17, 1, 2, 4, 8, 31 },
  { 30, 1, 1, 14, 1, 1, 30 },
  { 2, 6, 10, 18, 31, 2, 2 }
}
local digit = digits[page_current() + 1]
for cell = 0, 80 do
  -- Row 0 and row 8 are blank. Bit 4 starts at column 2.
  local row = digit[cell // 9] or 0
  local lit = (row & (64 >> (cell % 9))) ~= 0
  local address = led_address_get(0, cell)
  -- Freeze all three layers at their minimum color so no old guides or trails remain.
  for layer = 0, 2 do
    local level = layer == 1 and lit and 255 or 0
    led_color_min(address, layer, level, level, level)
    led_animation_phase_rate_type(address, layer, 0, 0, 0)
  end
end
