return function(positiveChannel, positiveCC, negativeChannel, negativeCC)
  local function output(channel, cc)
    local previous = 0
    return function(value, force)
      if force or value ~= previous then midi_send(channel, 176, cc, value) end
      previous = value
    end
  end
  local positive = output(positiveChannel, positiveCC)
  local negative = output(negativeChannel, negativeCC)
  return function(isPositive, magnitude, force)
    -- Always clear the opposite direction before sending a new nonzero value.
    local inactive, active = positive, negative
    if isPositive then inactive, active = negative, positive end
    inactive(0, force)
    active(magnitude, force)
  end
end
