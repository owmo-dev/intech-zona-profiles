local function split(positive, negative)
  return function(isPositive, magnitude, force)
    -- Always clear the opposite direction before sending a new nonzero value.
    local inactive, active = positive, negative
    if isPositive then inactive, active = negative, positive end
    inactive(0, force)
    active(magnitude, force)
  end
end
