local function centered(send)
  return function(isPositive, magnitude, force)
    local signed = isPositive and magnitude or -magnitude
    send((127 + signed) // 2, force)
  end
end
