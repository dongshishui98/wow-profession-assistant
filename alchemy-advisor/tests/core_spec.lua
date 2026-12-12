package.path = "./alchemy-advisor/?.lua;./alchemy-advisor/tests/?.lua;" .. package.path

require("test_runner")
local Core = require("Core")
local Adapter = require("WowAdapter")
local Entry = require("WowEntry")

test("core exports itself for sequential WoW file loading", function()
  assert_equal(Core, _G.AlchemyAdvisorCore)
end)

test("adapter exports itself for sequential WoW file loading", function()
  assert_equal(Adapter, _G.AlchemyAdvisorAdapter)
end)

test("entry exports itself for sequential WoW file loading", function()
  assert_equal(Entry, _G.AlchemyAdvisorEntry)
end)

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

test("core scans all four configured targets in order", function()
  local db = Core.ensure_db(nil)
  local _, first = Core.start_scan(db, { api_available = true, auction_house_open = true })
  local second = Core.record_result(db, { { unit_price_copper = 1, quantity = 1 } }, 1)
  local third = Core.record_result(db, { { unit_price_copper = 1, quantity = 1 } }, 2)
  local fourth = Core.record_result(db, { { unit_price_copper = 1, quantity = 1 } }, 3)

  assert_equal(3819, first.id)
  assert_equal(250946, second.id)
  assert_equal(4625, third.id)
  assert_equal(3372, fourth.id)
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

test("adapter sends one query for the first target without trade calls", function()
  local calls = {}
  local adapter = Adapter.new({
    db = Core.ensure_db(nil),
    is_auction_house_open = function() return true end,
    now = function() return 300 end,
    api = {
      MakeItemKey = function(id)
        calls.make_key = id
        return { itemID = id }
      end,
      SendSearchQuery = function(key)
        calls.search_key = key
      end,
    },
  })

  assert_equal(true, adapter:scan())
  assert_equal(3819, calls.make_key)
  assert_equal(3819, calls.search_key.itemID)
end)

test("adapter uses the current database when saved variables replace the initial table", function()
  local initial_db = Core.ensure_db(nil)
  local current_db = initial_db
  local queried_ids = {}
  local adapter = Adapter.new({
    db = initial_db,
    get_db = function() return current_db end,
    is_auction_house_open = function() return true end,
    now = function() return 350 end,
    api = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(key) queried_ids[#queried_ids + 1] = key.itemID end,
    },
  })

  current_db = Core.ensure_db(nil)
  adapter:scan()
  adapter:on_search_results(3819, { { unit_price_copper = 123, quantity = 2 } })

  assert_equal(123, current_db.snapshots[3819].unit_price_copper)
  assert_equal(nil, initial_db.snapshots[3819])
  assert_equal(250946, queried_ids[2])
end)

test("adapter records matching results and sends only the next target query", function()
  local queried_ids = {}
  local adapter = Adapter.new({
    db = Core.ensure_db(nil),
    is_auction_house_open = function() return true end,
    now = function() return 400 end,
    api = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(key) queried_ids[#queried_ids + 1] = key.itemID end,
    },
  })

  adapter:scan()
  local accepted = adapter:on_search_results(3819, {
    { unit_price_copper = 200, quantity = 4 },
  })

  assert_equal(true, accepted)
  assert_equal(200, adapter.environment.db.snapshots[3819].unit_price_copper)
  assert_equal(2, #queried_ids)
  assert_equal(250946, queried_ids[2])
end)

test("timeout_current records timeout and advances to the second target", function()
  local db = Core.ensure_db(nil)
  Core.start_scan(db, { api_available = true, auction_house_open = true })
  local next_item = Core.timeout_current(db, 500)

  assert_equal("timeout", db.snapshots[3819].status)
  assert_equal(nil, db.snapshots[3819].unit_price_copper)
  assert_equal(250946, next_item.id)
end)

test("adapter stops an active scan when the auction house closes", function()
  local adapter = Adapter.new({
    db = Core.ensure_db(nil),
    is_auction_house_open = function() return true end,
    now = function() return 600 end,
    api = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function() end,
    },
  })

  adapter:scan()
  adapter:on_auction_house_closed()

  assert_equal("auction_house_closed", adapter.environment.db.snapshots[3819].status)
  assert_equal("auction_house_closed", adapter.environment.db.snapshots[250946].status)
  assert_equal(nil, adapter.environment.db.scan)
end)

test("entry forwards commodity results only for the active target", function()
  local queried = {}
  local entry = Entry.new({
    db = Core.ensure_db(nil),
    is_auction_house_open = function() return true end,
    now = function() return 700 end,
    api = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(key) queried[#queried + 1] = key.itemID end,
    },
    get_commodity_rows = function(item_id)
      if item_id == 3819 then return { { unit_price_copper = 321, quantity = 2 } } end
      return {}
    end,
  })

  entry:scan()
  entry:on_event("COMMODITY_SEARCH_RESULTS_UPDATED", 3819)

  assert_equal(321, entry.platform.db.snapshots[3819].unit_price_copper)
  assert_equal(250946, queried[2])
end)

test("adapter advances to the next target when the active query times out", function()
  local queried = {}
  local db = Core.ensure_db(nil)
  local adapter = Adapter.new({
    db = db,
    now = function() return 800 end,
    is_auction_house_open = function() return true end,
    get_commodity_rows = function() return {} end,
    api = {
      MakeItemKey = function(item_id) return { itemID = item_id } end,
      SendSearchQuery = function(item_key)
        table.insert(queried, item_key.itemID)
      end,
    },
  })

  adapter:scan()
  local handled = adapter:on_timeout(3819)

  assert_equal(true, handled)
  assert_equal("timeout", db.snapshots[3819].status)
  assert_equal(250946, queried[2])
end)

test("entry forwards a query timeout event", function()
  local queried = {}
  local db = Core.ensure_db(nil)
  local entry = Entry.new({
    db = db,
    now = function() return 900 end,
    is_auction_house_open = function() return true end,
    get_commodity_rows = function() return {} end,
    api = {
      MakeItemKey = function(item_id) return { itemID = item_id } end,
      SendSearchQuery = function(item_key)
        queried[#queried + 1] = item_key.itemID
      end,
    },
  })

  entry:scan()
  local handled = entry:on_event("QUERY_TIMEOUT", 3819)

  assert_equal(true, handled)
  assert_equal("timeout", db.snapshots[3819].status)
  assert_equal(250946, queried[2])
end)

finish()
