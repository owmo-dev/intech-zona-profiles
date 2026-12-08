self:tim()
XYLatch, XYTicking, XYWhite = false, false, 0

local function voice(layer, red, green, blue, x_channel, x_cc, y_channel, y_cc)
  local v = {layer = layer, pixels = {}, ink = {}, last_x = 0, last_y = 0}
  for cell = 0, 80 do
    local led = led_address_get(0, cell)
    led_animation_type(led, layer, 0)
    led_animation_rate(led, layer, 0)
    led_color(led, layer, red, green, blue, 1)
    led_value(led, layer, 0)
    if layer == 1 then led_value(led, 0, 0) end
    v.pixels[cell] = 0
  end
  v.send = function(x, y, first)
    if first or x ~= v.last_x then midi_send(x_channel, 176, x_cc, x) end
    if first or y ~= v.last_y then midi_send(y_channel, 176, y_cc, y) end
    v.last_x, v.last_y = x, y
  end
  return v
end

XYA = voice(1, 0, 160, 220, A_X_CH, A_X_CC, A_Y_CH, A_Y_CC)
XYB = voice(2, 220, 100, 0, B_X_CH, B_X_CC, B_Y_CH, B_Y_CC)

function XYMode(on)
  XYLatch = on
  XYWhite = 255
  for cell = 0, 80 do
    local led = led_address_get(0, cell)
    led_color(led, 0, 255, 255, 255, 1)
    led_animation_phase_rate_type(led, 0, 255, 0, 0)
  end
  for _, v in ipairs({XYA, XYB}) do
    v.radius = nil
    XYPaint(v)
  end
end

function XYWake()
  if not XYTicking then
    XYTicking, XYPhase = true, 0
    timer_start(0, 10)
  end
end
