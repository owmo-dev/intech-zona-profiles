local messages, pixels = {}, {}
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
gln, glpfs = noop, noop
function gld(_, layer, r, g, b)
  assert(layer == 1 and r == 66 and g == 94 and b == 128)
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
    local box = math.abs(col - x) <= 1 and math.abs(row - y) <= 1
    assert(pixels[cell] == (col == x and row == y and 0 or box and 255 or (col == 4 or row == 4) and 38 or 0))
  end
end
