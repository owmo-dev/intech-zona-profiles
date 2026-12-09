local messages, pixels, guides, midColors = {}, {}, {}, {}
local function noop() end
-- grid_ui_register_script wraps each event and restores EFN after its body.
local function firmwareEvent(name, body)
  local prefix = 'return function(self) local _efn = EFN; EFN = "' .. name .. '"; '
  return assert(load(prefix .. body .. ' EFN = _efn end'))()
end
self = { ini = firmwareEvent("ini", setup), tim = firmwareEvent("tim", timer), txma = noop, tyma = noop, txmi = noop, tymi = noop }
function glag(element, cell)
  assert(element == 0 and cell >= 0 and cell < 81)
  return cell
end
function glp(cell, layer, level)
  assert(layer == 1)
  pixels[cell] = level
end
glpfs = noop
function gln(cell, layer, r, g, b)
  assert(layer == 1)
  guides[cell] = r * 65536 + g * 256 + b
end
function gld(cell, layer, r, g, b)
  assert(layer == 1)
  midColors[cell] = r * 65536 + g * 256 + b
end
local function colorAt(cell)
  if pixels[cell] == 128 then return midColors[cell] or 0 end
  assert(pixels[cell] == 0 or pixels[cell] == 255)
  return pixels[cell] == 255 and 0xffffff or guides[cell]
end
function glx(_, layer, r, g, b)
  assert(layer == 1 and r == 255 and g == 255 and b == 255)
end
function gms(ch, cmd, cc, value)
  assert(cmd == 176 and math.type(value) == "integer" and value >= 0 and value <= 127)
  messages[#messages + 1] = string.format("%d/%d:%d", ch + 1, cc, value)
end
local function expect(sequence)
  local result = table.concat(messages, ",")
  assert(result == sequence, "expected " .. sequence .. ", got " .. result)
  messages = {}
end
local function checkGrid(x, y)
  for cell = 0, 80 do
    local col, row = cell % 9, cell // 9
    local outline = math.max(math.abs(col - x), math.abs(row - y)) == 1
    assert(pixels[cell] == (outline and 255 or 0))
  end
end

local now, pending = 0, nil
function gmicros() return now end
function gtt(element, delay)
  assert(element == 0 and delay > 0)
  pending = delay
end
local system = {
  ini = firmwareEvent("ini", sysSetup), tim = firmwareEvent("tim", sysTimer),
  map = firmwareEvent("map", utility)
}
local function startProfile()
  system:ini()
  self:ini()
end
local function tick(elapsed)
  assert(pending)
  now, pending = now + elapsed, nil
  self:tim()
end
