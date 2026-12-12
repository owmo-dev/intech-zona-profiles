-- Installed on the System element of the active page.
return function(system, routes)
  local msb, lsb = {}, {}
  -- Re-running Setup must not wrap our own listener a second time.
  if system.midirx_cb ~= system.zpcListener then
    system.zpcPrevious = system.midirx_cb
  end
  local previous = system.zpcPrevious
  local function receive(self, header, event)
    if previous then previous(self, header, event) end
    if header[1] ~= 13 then return end
    local ch, command, number, value = event[1], event[2], event[3], event[4]
    if command == 176 then
      if number == 0 then msb[ch] = value end
      if number == 32 then lsb[ch] = value end
    elseif command == 192 and (msb[ch] or lsb[ch]) then
      local bank = (msb[ch] or 0) * 128 + (lsb[ch] or 0)
      local cue = (ch * 16384 + bank) * 128 + number
      for slot, route in ipairs(routes) do
        if cue == route and slot - 1 ~= page_current() then
          page_load(slot - 1)
          return
        end
      end
    end
  end
  system.zpcListener, system.midirx_cb = receive, receive
  rx_mode(0, rx_mode(0) | 1)
end
