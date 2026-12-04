local passed = 0
local failed = 0

function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("PASS " .. name)
  else
    failed = failed + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

function assert_equal(expected, actual)
  if expected ~= actual then
    error("expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function finish()
  print(string.format("%d passed, %d failed", passed, failed))
  if failed > 0 then
    os.exit(1)
  end
end
