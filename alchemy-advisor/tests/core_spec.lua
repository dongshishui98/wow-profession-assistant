package.path = "./alchemy-advisor/?.lua;./alchemy-advisor/tests/?.lua;" .. package.path

require("test_runner")
local Core = require("Core")

test("ensure_db creates schema v1 and empty snapshots", function()
  local db = Core.ensure_db(nil)

  assert_equal(1, db.schema_version)
  assert_equal("table", type(db.snapshots))
  assert_equal(nil, next(db.snapshots))
end)

test("ensure_db preserves existing snapshots", function()
  local existing_snapshot = { status = "ok" }
  local db = Core.ensure_db({ snapshots = { [3819] = existing_snapshot } })

  assert_equal(existing_snapshot, db.snapshots[3819])
end)

test("start_scan returns the first configured item when ready", function()
  local db = Core.ensure_db(nil)
  local started, current = Core.start_scan(db, { api_available = true, auction_house_open = true })

  assert_equal(true, started)
  assert_equal(3819, current.id)
  assert_equal("冬刺草", current.name)
end)

test("start_scan reports unavailable API without creating a scan", function()
  local db = Core.ensure_db(nil)
  local started, reason = Core.start_scan(db, { api_available = false, auction_house_open = true })

  assert_equal(false, started)
  assert_equal("unavailable", reason)
  assert_equal(nil, db.scan)
end)

test("start_scan rejects a second scan while one is active", function()
  local db = Core.ensure_db(nil)
  Core.start_scan(db, { api_available = true, auction_house_open = true })
  local started, reason = Core.start_scan(db, { api_available = true, auction_house_open = true })

  assert_equal(false, started)
  assert_equal("scan_in_progress", reason)
end)

test("record_result stores the lowest valid unit price and total quantity", function()
  local db = Core.ensure_db(nil)
  Core.start_scan(db, { api_available = true, auction_house_open = true })
  local next_item = Core.record_result(db, {
    { unit_price_copper = 900, quantity = 3 },
    { unit_price_copper = 700, quantity = 5 },
    { unit_price_copper = 0, quantity = 99 },
  }, 100)
  local snapshot = db.snapshots[3819]

  assert_equal(700, snapshot.unit_price_copper)
  assert_equal(8, snapshot.available_quantity)
  assert_equal("ok", snapshot.status)
  assert_equal(250946, next_item.id)
end)

test("abort_scan marks every unfinished item and clears the active scan", function()
  local db = Core.ensure_db(nil)
  Core.start_scan(db, { api_available = true, auction_house_open = true })
  Core.abort_scan(db, "auction_house_closed", 200)

  assert_equal("auction_house_closed", db.snapshots[3819].status)
  assert_equal("auction_house_closed", db.snapshots[250946].status)
  assert_equal(nil, db.scan)
end)

finish()
