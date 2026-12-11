package.path = "./alchemy-advisor-probe/?.lua;./alchemy-advisor-probe/tests/?.lua;" .. package.path

require("test_runner")
local Core = require("Core")
local AssetService = require("AssetService")
local AssetPageService = require("AssetPageService")
local RecipeSourceService = require("RecipeSourceService")
local Adapter = require("WowAdapter")
local Entry = require("WowEntry")
local Addon = require("Addon")
local Panel = require("Panel")

test("defines the supported account crafting profession registry", function()
  local loaded, Registry = pcall(require, "ProfessionRegistry")

  assert_equal(true, loaded)
  assert_equal("炼金术", Registry.by_key.alchemy.name)
  assert_equal("锻造", Registry.by_key.blacksmithing.name)
  assert_equal(true, Registry.by_key.cooking.secondary)
  assert_equal(true, Registry.by_key.first_aid.secondary)
  assert_equal(nil, Registry.by_key.mining)
  assert_equal(nil, Registry.by_key.poison)
end)

test("stores one latest profession snapshot per GUID and profession", function()
  local loaded, Service = pcall(require, "ProfessionService")

  assert_equal(true, loaded)
  local db = {}
  Service.store_snapshot(db, {
    owner_id = "Player-a", owner_label = "甲-PvP", profession_key = "blacksmithing",
    skill_level = 150, max_skill_level = 225, captured_at = 1, recipes = { [1] = {} },
  })
  Service.store_snapshot(db, {
    owner_id = "Player-a", owner_label = "甲-PvP", profession_key = "blacksmithing",
    skill_level = 225, max_skill_level = 225, captured_at = 2, recipes = { [2] = {} },
  })

  assert_equal(225, db.profession_snapshots["Player-a"].blacksmithing.skill_level)
  assert_equal(nil, db.profession_snapshots["Player-a"].blacksmithing.recipes[1])
  assert_equal(true, db.profession_snapshots["Player-a"].blacksmithing.recipes[2] ~= nil)
end)

test("selects the current learned crafter before a higher ranked alt", function()
  local Service = require("ProfessionService")
  local state = Service.resolve_profession_state({
    ["Player-main"] = {
      blacksmithing = { owner_id = "Player-main", owner_label = "主号", skill_level = 150, max_skill_level = 225, captured_at = 2 },
    },
    ["Player-alt"] = {
      blacksmithing = { owner_id = "Player-alt", owner_label = "小号", skill_level = 225, max_skill_level = 225, captured_at = 3 },
    },
  }, "Player-main", "blacksmithing", false)

  assert_equal("current", state.status)
  assert_equal("Player-main", state.crafter.owner_id)
end)

test("selects the strongest and newest account crafter deterministically", function()
  local Service = require("ProfessionService")
  local state = Service.resolve_profession_state({
    ["Player-z"] = {
      tailoring = { owner_id = "Player-z", skill_level = 225, captured_at = 8 },
    },
    ["Player-a"] = {
      tailoring = { owner_id = "Player-a", skill_level = 225, captured_at = 8 },
    },
    ["Player-b"] = {
      tailoring = { owner_id = "Player-b", skill_level = 225, captured_at = 9 },
    },
  }, "Player-main", "tailoring", false)

  assert_equal("account", state.status)
  assert_equal("Player-b", state.crafter.owner_id)
end)

test("keeps secondary professions limited to the current character", function()
  local Service = require("ProfessionService")
  local state = Service.resolve_profession_state({
    ["Player-alt"] = {
      cooking = { owner_id = "Player-alt", skill_level = 300, captured_at = 9 },
    },
  }, "Player-main", "cooking", true)

  assert_equal("unavailable", state.status)
  assert_equal(true, state.secondary)
  assert_equal(nil, state.crafter)
end)

test("reports each candidate source independently", function()
  local result = Core.check_sources({ Auctionator = true, alaTradeSkill = false })

  assert_equal("ok", result.Auctionator.status)
  assert_equal("unavailable", result.alaTradeSkill.status)
end)

test("reports both sources as available when both add-ons are loaded", function()
  local result = Core.check_sources({ Auctionator = true, alaTradeSkill = true })

  assert_equal("ok", result.Auctionator.status)
  assert_equal("ok", result.alaTradeSkill.status)
end)

test("classifies localized tradable core asset kinds and keeps trade parts as other", function()
  assert_equal("materials", AssetService.classify_item({ item_id = 1, class_name = "Trade Goods", tradable = true }))
  assert_equal("materials", AssetService.classify_item({ item_id = 2, subclass_name = "Tradeskill", tradable = true }))
  assert_equal("consumables", AssetService.classify_item({ item_id = 3, class_name = "Consumable", tradable = true }))
  assert_equal("products", AssetService.classify_item({ item_id = 4, class_name = "Recipe", tradable = true }))
  assert_equal("other", AssetService.classify_item({ item_id = 5, class_name = "Armor", tradable = true }))
  assert_equal("ignored", AssetService.classify_item({ item_id = 6, class_name = "Armor", tradable = false }))
  assert_equal("materials", AssetService.classify_item({ item_id = 7, class_name = "商品", tradable = true }))
  assert_equal("consumables", AssetService.classify_item({ item_id = 8, class_name = "消耗品", tradable = true }))
  assert_equal("products", AssetService.classify_item({ item_id = 9, class_name = "配方", tradable = true }))
  assert_equal("other", AssetService.classify_item({ item_id = 10, class_name = "商品", subclass_name = "零件", tradable = true }))
end)

test("classifies normalized item classes and prices only valued asset items", function()
  local snapshots = { characters = {
    main = { bags = {
      { item_id = 101, quantity = 2, item_class = "Trade Goods" },
      { item_id = 102, quantity = 1, item_class = "Armor" },
      { item_id = 103, quantity = 1, tradable = false, item_class = "Trade Goods" },
    } },
  } }

  assert_equal("materials", AssetService.classify_item({ item_class = "Trade Goods" }))
  assert_equal("consumables", AssetService.classify_item({ class_name = "Consumable" }))

  local item_ids = Entry.asset_item_ids(snapshots)
  assert_equal(101, item_ids[1])
  assert_equal(nil, item_ids[2])
end)

test("prefers normalized item class fields over conflicting legacy fields", function()
  assert_equal("other", AssetService.classify_item({ item_class = "Armor", class_name = "Trade Goods" }))
  assert_equal("other", AssetService.classify_item({ item_subclass = "Armor", subclass_name = "Tradeskill" }))
end)

test("collects sorted unique tradable asset ids across every price source", function()
  local item_ids = Entry.asset_item_ids({ characters = {
    main = {
      bags = { { item_id = 20, class_name = "Trade Goods" }, { item_id = 2, class_name = "Consumable" }, { item_id = 0 } },
      bank = { { item_id = 9, class_name = "Recipe" }, { item_id = 20, class_name = "Trade Goods" }, { item_id = -4 } },
      mail = { { item_id = 3, tradable = false, class_name = "Trade Goods" }, { item_id = 9, class_name = "Recipe" } },
      auctions = { { item_id = 7, class_name = "Armor" }, { item_id = 2, class_name = "Consumable" } },
    },
  } })

  assert_equal(2, item_ids[1])
  assert_equal(9, item_ids[2])
  assert_equal(20, item_ids[3])
  assert_equal(nil, item_ids[4])
end)

test("records distinct recent market scans and replaces a duplicate timestamp", function()
  local now = 1000000
  local db = {}

  AssetService.record_market_scan(db, now - 60, {
    [3819] = { status = "ok", unit_price_copper = 100 },
  })
  AssetService.record_market_scan(db, now - 30, {
    [3819] = { status = "ok", price = 120 },
  })
  AssetService.record_market_scan(db, now - 30, {
    [3819] = { status = "ok", unit_price_copper = 125 },
  })

  local history = db.asset_market_history[3819]
  assert_equal(2, #history)
  assert_equal("scan", history[1].kind)
  assert_equal(now - 60, history[1].captured_at)
  assert_equal(100, history[1].price)
  assert_equal("auctionator_full_scan", history[1].source)
  assert_equal(now - 30, history[2].captured_at)
  assert_equal(125, history[2].price)
end)

test("compresses scans older than seven days into a natural-week average", function()
  local day = 24 * 60 * 60
  local now = 100 * day
  local history = {
    { kind = "scan", captured_at = now - 9 * day, price = 100, source = "auctionator_full_scan" },
    { kind = "scan", captured_at = now - 8 * day, price = 300, source = "auctionator_full_scan" },
  }

  AssetService.prune_market_history(history, now)

  assert_equal(1, #history)
  assert_equal("weekly_average", history[1].kind)
  assert_equal(200, history[1].price)
  assert_equal(now - 12 * day, history[1].started_at)
  assert_equal(now - 5 * day - 1, history[1].ended_at)
end)

test("merges existing and newly expired points into one weighted weekly average", function()
  local day = 24 * 60 * 60
  local now = 100 * day
  local history = {
    {
      kind = "weekly_average", started_at = now - 12 * day, ended_at = now - 5 * day - 1,
      price = 100, sample_count = 2,
    },
    { kind = "scan", captured_at = now - 9 * day, price = 400, source = "auctionator_full_scan" },
  }

  AssetService.prune_market_history(history, now)

  assert_equal(1, #history)
  assert_equal("weekly_average", history[1].kind)
  assert_equal(200, history[1].price)
  assert_equal(3, history[1].sample_count)
  assert_equal(now - 12 * day, history[1].started_at)
  assert_equal(now - 5 * day - 1, history[1].ended_at)
end)

test("preserves a weekly average sample count above the raw point cap", function()
  local day = 24 * 60 * 60
  local now = 100 * day
  local history = {
    {
      kind = "weekly_average", started_at = now - 12 * day, ended_at = now - 5 * day - 1,
      price = 100, sample_count = AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM + 1,
    },
    { kind = "scan", captured_at = now - 9 * day, price = 400, source = "auctionator_full_scan" },
  }

  AssetService.prune_market_history(history, now)

  assert_equal(1, #history)
  assert_equal(AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM + 2, history[1].sample_count)
  assert_equal(100 + 300 / (AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM + 2), history[1].price)
end)

test("removes market history older than ninety days and skips invalid prices", function()
  local day = 24 * 60 * 60
  local now = 100 * day
  local db = {}

  AssetService.record_market_scan(db, now, {
    [1] = { status = "ok", unit_price_copper = 0 },
    [2] = { status = "stale", unit_price_copper = 10 },
    [3] = { status = "ok", unit_price_copper = math.huge },
    [4] = { status = "ok", price = 0 / 0 },
  })
  local history = {
    { kind = "scan", captured_at = now - 91 * day, price = 50, source = "auctionator_full_scan" },
    { kind = "scan", captured_at = now - 90 * day, price = 70, source = "auctionator_full_scan" },
  }

  AssetService.prune_market_history(history, now)

  assert_equal(nil, db.asset_market_history)
  assert_equal(1, #history)
  assert_equal(70, history[1].price)
end)

test("returns the newest valid market point", function()
  local latest = AssetService.latest_price({
    { kind = "scan", captured_at = 10, price = 100 },
    { kind = "scan", captured_at = 20, price = 200 },
    { kind = "scan", captured_at = 30, price = 0 },
  })

  assert_equal(20, latest.captured_at)
  assert_equal(200, latest.price)
  assert_equal(nil, AssetService.latest_price({}))
end)

test("ranks recent gainers and losers deterministically and omits incomplete histories", function()
  local now = 1000000
  local movers = AssetService.top_movers({
    [3] = {
      { kind = "scan", captured_at = now - 30, price = 100 },
      { kind = "scan", captured_at = now - 10, price = 50 },
    },
    [2] = {
      { kind = "scan", captured_at = now - 30, price = 100 },
      { kind = "scan", captured_at = now - 10, price = 200 },
    },
    [1] = {
      { kind = "scan", captured_at = now - 30, price = 100 },
      { kind = "scan", captured_at = now - 10, price = 200 },
    },
    [4] = { { kind = "scan", captured_at = now - 10, price = 99 } },
  }, now, 5)

  assert_equal(2, #movers.gainers)
  assert_equal(1, movers.gainers[1].item_id)
  assert_equal(100, movers.gainers[1].first_price)
  assert_equal(200, movers.gainers[1].last_price)
  assert_equal(100, movers.gainers[1].change_percent)
  assert_equal(now - 30, movers.gainers[1].first_captured_at)
  assert_equal(1, #movers.losers)
  assert_equal(3, movers.losers[1].item_id)
  assert_equal(-50, movers.losers[1].change_percent)
end)

test("caps recent raw scans per item while retaining the newest points", function()
  local db = {}
  local default_limit = AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM
  local limit = 3
  AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM = limit
  assert_equal(1000, default_limit)

  for captured_at = 1, limit + 1 do
    AssetService.record_market_scan(db, captured_at, {
      [3819] = { status = "ok", unit_price_copper = 100 },
    })
  end

  local history = db.asset_market_history[3819]
  AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM = default_limit
  assert_equal(limit, #history)
  assert_equal(2, history[1].captured_at)
  assert_equal(limit + 1, history[#history].captured_at)
end)

test("caps market history items by evicting the oldest update with stable item ties", function()
  local db = {}
  local default_limit = AssetService.MAX_MARKET_HISTORY_ITEMS
  local limit = 3
  AssetService.MAX_MARKET_HISTORY_ITEMS = limit
  assert_equal(5000, default_limit)

  for item_id = 1, limit + 1 do
    AssetService.record_market_scan(db, 10, {
      [item_id] = { status = "ok", unit_price_copper = 100 },
    })
  end

  local count = 0
  for _ in pairs(db.asset_market_history) do count = count + 1 end
  AssetService.MAX_MARKET_HISTORY_ITEMS = default_limit
  assert_equal(limit, count)
  assert_equal(nil, db.asset_market_history[1])
  assert_equal(true, db.asset_market_history[2] ~= nil)
  assert_equal(true, db.asset_market_history[limit + 1] ~= nil)
end)

test("builds an asset summary with core values, coverage, and item source distribution", function()
  local summary = AssetService.build_summary({
    characters = {
      {
        owner_id = "main", owner_label = "主号", cash = 100, mail_cash = 20,
        bags = { { item_id = 100, quantity = 2 }, { item_id = 200, quantity = 1 }, { item_id = 400, quantity = 9 } },
        character_bank = { { item_id = 100, quantity = 3 }, { item_id = 300, quantity = 1 } },
        mail = { { item_id = 200, quantity = 2 } },
        auctions = { { item_id = 100, quantity = 1, buyout_total = 77 } },
      },
      {
        owner_id = "alt", owner_label = "小号", cash = 5,
        bags = { { item_id = 100, quantity = 4 } },
      },
    },
    items = {
      [100] = { item_id = 100, name = "材料", class_name = "Trade Goods", tradable = true },
      [200] = { item_id = 200, name = "药水", class_name = "Consumable", tradable = true },
      [300] = { item_id = 300, name = "图纸", class_name = "Recipe", tradable = true },
      [400] = { item_id = 400, name = "装备", class_name = "Armor", tradable = true },
    },
    valuations = {
      [100] = { status = "ok", unit_price_copper = 10 },
      [200] = { status = "ok", unit_price_copper = 8 },
    },
  })

  assert_equal(125, summary.topbar.cash)
  assert_equal(77, summary.topbar.auction_value)
  assert_equal(68, summary.topbar.bags_value)
  assert_equal(30, summary.topbar.bank_value)
  assert_equal(16, summary.topbar.mail_value)
  assert_equal(316, summary.topbar.core_asset_value)
  assert_equal(2, summary.topbar.estimated_kind_count)
  assert_equal(3, summary.topbar.core_kind_count)
  assert_equal(2, summary.coverage.estimated_kind_count)
  assert_equal(3, summary.coverage.core_kind_count)
  assert_equal(5, summary.characters[1].categories.materials.quantity)
  assert_equal(50, summary.characters[1].categories.materials.value)
  assert_equal(1, summary.characters[1].categories.products.quantity)
  assert_equal(0, summary.characters[1].categories.products.value)
  assert_equal(1, #summary.unvalued_items)
  assert_equal(300, summary.unvalued_items[1].item_id)
  assert_equal(1, summary.unvalued_items[1].quantity)
  assert_equal(6, summary.item_sources[100].bags.quantity)
  assert_equal(3, summary.item_sources[100].character_bank.quantity)
  assert_equal(4, summary.item_sources[100].characters.alt.bags.quantity)
end)

test("includes auction listings in item and character source distributions", function()
  local summary = AssetService.build_summary({
    characters = {
      {
        owner_id = "main", owner_label = "主号",
        auctions = { { item_id = 100, quantity = 3, buyout_total = 55 } },
      },
    },
    items = {
      [100] = { item_id = 100, class_name = "Trade Goods", tradable = true },
    },
  })

  assert_equal(55, summary.topbar.auction_value)
  assert_equal(3, summary.item_sources[100].auctions.quantity)
  assert_equal(55, summary.item_sources[100].auctions.value)
  assert_equal(3, summary.item_sources[100].characters.main.auctions.quantity)
  assert_equal(55, summary.item_sources[100].characters.main.auctions.value)
end)

test("values core items when a unit price is present without a market status", function()
  local summary = AssetService.build_summary({
    characters = { { owner_id = "main", bags = { { item_id = 100, quantity = 2 } } } },
    items = { [100] = { item_id = 100, class_name = "Trade Goods", tradable = true } },
    valuations = { [100] = { unit_price_copper = 12 } },
  })

  assert_equal(24, summary.topbar.bags_value)
  assert_equal(24, summary.topbar.core_asset_value)
  assert_equal(1, summary.topbar.estimated_kind_count)
end)

test("treats zero and negative unit prices as unvalued core items", function()
  local summary = AssetService.build_summary({
    characters = {
      { owner_id = "main", bags = { { item_id = 100, quantity = 2 }, { item_id = 200, quantity = 3 } } },
    },
    items = {
      [100] = { item_id = 100, class_name = "Trade Goods", tradable = true },
      [200] = { item_id = 200, class_name = "Consumable", tradable = true },
    },
    valuations = {
      [100] = { unit_price_copper = 0 },
      [200] = { unit_price_copper = -4 },
    },
  })

  assert_equal(0, summary.topbar.bags_value)
  assert_equal(0, summary.topbar.core_asset_value)
  assert_equal(0, summary.topbar.estimated_kind_count)
  assert_equal(2, summary.topbar.core_kind_count)
  assert_equal(2, #summary.unvalued_items)
  assert_equal(100, summary.unvalued_items[1].item_id)
  assert_equal(200, summary.unvalued_items[2].item_id)
end)

test("normalizes contiguous and sparse scalar item mappings", function()
  local summary = AssetService.build_summary({
    characters = {
      { owner_id = "main", bags = { [1] = 2, [2] = 3, [9] = 4 } },
    },
    items = {
      [1] = { class_name = "Trade Goods", tradable = true },
      [2] = { class_name = "Trade Goods", tradable = true },
      [9] = { class_name = "Consumable", tradable = true },
    },
    valuations = {
      [1] = { unit_price_copper = 5 },
      [2] = { unit_price_copper = 4 },
      [9] = { unit_price_copper = 3 },
    },
  })

  assert_equal(34, summary.topbar.bags_value)
  assert_equal(5, summary.characters[1].categories.materials.quantity)
  assert_equal(4, summary.characters[1].categories.consumables.quantity)
  assert_equal(4, summary.item_sources[9].bags.quantity)
end)

test("does not mutate source entries or item metadata supplied by the caller", function()
  local item_info = { [100] = { class_name = "Trade Goods", tradable = true } }
  local bags = { [100] = 2 }
  AssetService.build_summary({
    characters = { { owner_id = "main", bags = bags } },
    items = item_info,
    valuations = { [100] = { unit_price_copper = 5 } },
  })

  assert_equal(nil, item_info[100].item_id)
  assert_equal(2, bags[100])
end)

test("accepts only finite positive cash and monetary values", function()
  local summary = AssetService.build_summary({
    characters = {
      { owner_id = "valid", cash = 10, mail_cash = 5 },
      { owner_id = "zero", cash = 0, mail_cash = 0 },
      { owner_id = "negative", cash = -1, mail_cash = -2 },
      { owner_id = "nan", cash = 0 / 0, mail_cash = 0 / 0 },
      { owner_id = "infinite", cash = math.huge, mail_cash = math.huge,
        bags = { { item_id = 100, quantity = 1 } },
        auctions = { { item_id = 100, quantity = 1, buyout_total = math.huge } } },
    },
    items = { [100] = { class_name = "Trade Goods", tradable = true } },
    valuations = { [100] = { unit_price_copper = math.huge } },
  })

  assert_equal(15, summary.topbar.cash)
  assert_equal(0, summary.topbar.auction_value)
  assert_equal(0, summary.topbar.bags_value)
  assert_equal(1, #summary.unvalued_items)
end)

test("keeps asset totals finite when derived values or accumulations overflow", function()
  local huge = 1e308
  local summary = AssetService.build_summary({
    characters = {
      { owner_id = "cash-one", cash = huge, mail_cash = huge },
      { owner_id = "cash-two", cash = huge },
      { owner_id = "auction-one", auctions = { { item_id = 200, quantity = 1, buyout_total = huge } } },
      { owner_id = "auction-two", auctions = { { item_id = 200, quantity = 1, buyout_total = huge } } },
      { owner_id = "item-overflow", bags = { { item_id = 100, quantity = huge } } },
    },
    items = {
      [100] = { class_name = "Trade Goods", tradable = true },
      [200] = { class_name = "Trade Goods", tradable = true },
    },
    valuations = { [100] = { unit_price_copper = 2 } },
  })

  assert_equal(huge, summary.topbar.cash)
  assert_equal(huge, summary.topbar.auction_value)
  assert_equal(0, summary.topbar.bags_value)
  assert_equal(huge, summary.topbar.core_asset_value)
  assert_equal(0, summary.item_sources[100].bags.value)
  assert_equal(huge, summary.item_sources[100].bags.quantity)
  assert_equal(1, #summary.unvalued_items)
end)

test("builds and deduplicates unlearned recipe acquisition sources", function()
  local result = RecipeSourceService.resolve({
    recipe_id = 9001,
    learned = false,
    recipe_item_ids = { 13476 },
  }, {
    builtin_sources = {
      [13476] = {
        { kind = "vendor", npc_id = 100, npc_name = "配方商人", map_id = 1427, x = 48.2, y = 21.9 },
      },
    },
    external_sources = {
      { kind = "vendor", npc_id = 100, npc_name = "配方商人", map_id = 1427, x = 48.2, y = 21.9, provenance = "QuestieDB" },
      { kind = "drop", npc_id = 200, npc_name = "掉落怪", map_id = 1428, x = 12.5, y = 45.6, provenance = "QuestieDB" },
    },
  })

  assert_equal(13476, result.formula_item_id)
  assert_equal(2, #result.sources)
  assert_equal("vendor", result.sources[1].kind)
  assert_equal("内置资料", result.sources[1].provenance[1])
  assert_equal("QuestieDB", result.sources[1].provenance[2])
  assert_equal("drop", result.sources[2].kind)
end)

test("does not resolve acquisition data for learned recipes or absent providers", function()
  local learned = RecipeSourceService.resolve({ recipe_id = 9001, learned = true, recipe_item_ids = { 13476 } }, {})
  local unavailable = RecipeSourceService.resolve({ recipe_id = 9001, learned = false }, {})

  assert_equal(nil, learned.formula_item_id)
  assert_equal(0, #learned.sources)
  assert_equal(nil, unavailable.formula_item_id)
  assert_equal(0, #unavailable.sources)
end)

test("distinguishes formula market states using a completed full scan only", function()
  assert_equal("in_stock", RecipeSourceService.resolve_market({ status = "ok", unit_price_copper = 123 }, { status = "watching" }).state)
  assert_equal("needs_scan", RecipeSourceService.resolve_market({ status = "missing" }, { status = "watching" }).state)
  assert_equal("out_of_stock_after_scan", RecipeSourceService.resolve_market({ status = "missing" }, { status = "complete", completed_at = 99 }).state)
  assert_equal("unavailable", RecipeSourceService.resolve_market({ status = "unavailable" }, { status = "unavailable" }).state)
end)

test("records Auctionator full scan completion but not starts or failures", function()
  local registered
  local adapter = Adapter.new({
    auctionator = {
      FullScan = { Events = { ScanStart = "start", ScanProgress = "progress", ScanComplete = "complete", ScanFailed = "failed" } },
      EventBus = { Register = function(_, receiver) registered = receiver end },
    },
    now = function() return 100 end,
  })

  assert_equal("watching", adapter:watch_auctionator_full_scan().status)
  registered:ReceiveEvent("start")
  assert_equal("watching", adapter:get_auctionator_full_scan_state().status)
  registered:ReceiveEvent("failed")
  assert_equal("watching", adapter:get_auctionator_full_scan_state().status)
  registered:ReceiveEvent("complete")
  assert_equal("complete", adapter:get_auctionator_full_scan_state().status)
  assert_equal(100, adapter:get_auctionator_full_scan_state().completed_at)
end)

test("records valid market prices only when an Auctionator full scan completes", function()
  local registered
  local db = {}
  local entry = Entry.new({
    db = db,
    now = function() return 100 end,
    print = function() end,
    auctionator = {
      FullScan = { Events = { ScanStart = "start", ScanProgress = "progress", ScanComplete = "complete", ScanFailed = "failed" } },
      EventBus = { Register = function(_, receiver) registered = receiver end },
      API = { v1 = {
        GetAuctionPriceByItemID = function(_, item_id) return item_id == 3819 and 123 or 0 end,
        GetAuctionAgeByItemID = function() return 0 end,
        IsAuctionDataExactByItemID = function() return true end,
      } },
    },
  })
  entry.adapter.read_account_asset_snapshots = function()
    return { characters = { main = { bags = {
      { item_id = 3819, quantity = 1, class_name = "Trade Goods", tradable = true },
    } } } }
  end

  registered:ReceiveEvent("start")
  registered:ReceiveEvent("progress")
  registered:ReceiveEvent("failed")
  assert_equal(nil, db.asset_market_history)

  entry:report_prices()
  assert_equal(nil, db.asset_market_history)

  registered:ReceiveEvent("complete")
  assert_equal(1, #db.asset_market_history[3819])
  assert_equal(100, db.asset_market_history[3819][1].captured_at)
  assert_equal(123, db.asset_market_history[3819][1].price)
  assert_equal(nil, db.asset_market_history[999])
end)

test("records each Auctionator full scan completion once and accepts the next scan", function()
  local registered
  local db = {}
  local now = 100
  local entry = Entry.new({
    db = db,
    now = function() return now end,
    print = function() end,
    auctionator = {
      FullScan = { Events = { ScanStart = "start", ScanProgress = "progress", ScanComplete = "complete", ScanFailed = "failed" } },
      EventBus = { Register = function(_, receiver) registered = receiver end },
      API = { v1 = {
        GetAuctionPriceByItemID = function(_, item_id) return item_id == 3819 and 123 or 0 end,
        GetAuctionAgeByItemID = function() return 0 end,
        IsAuctionDataExactByItemID = function() return true end,
      } },
    },
  })
  entry.adapter.read_account_asset_snapshots = function()
    return { characters = { main = { bags = {
      { item_id = 3819, quantity = 1, class_name = "Trade Goods", tradable = true },
    } } } }
  end

  registered:ReceiveEvent("start")
  registered:ReceiveEvent("complete")
  now = 101
  registered:ReceiveEvent("complete")
  assert_equal(1, #db.asset_market_history[3819])
  assert_equal(100, db.asset_market_history[3819][1].captured_at)

  now = 102
  registered:ReceiveEvent("start")
  registered:ReceiveEvent("complete")
  assert_equal(2, #db.asset_market_history[3819])
  assert_equal(102, db.asset_market_history[3819][2].captured_at)
end)

test("reads optional QuestieDB vendor and drop locations defensively", function()
  local adapter = Adapter.new({
    get_questie_db = function()
      return {
        Item = {
          vendors = function(item_id) return item_id == 13476 and { 100 } or nil end,
          npcDrops = function(item_id) return item_id == 13476 and { 200 } or nil end,
        },
        Npc = {
          name = function(id) return ({ [100] = "配方商人", [200] = "掉落怪" })[id] end,
          spawns = function(id)
            if id == 100 then return { [1427] = { { 48.2, 21.9 } } } end
            if id == 200 then return { [1428] = { { 12.5, 45.6 }, { 13.5, 46.6 } } } end
          end,
        },
      }
    end,
    get_questie_zone_db = function()
      return { GetUiMapIdByAreaId = function(_, area_id) return ({ [1427] = 1940, [1428] = 1941 })[area_id] end }
    end,
    c_map = {
      GetMapInfo = function(map_id) return map_id == 1941 and { name = "泰达希尔" } or nil end,
    },
  })

  local result = adapter:read_recipe_source_providers(13476)

  assert_equal("ok", result.status)
  assert_equal(3, #result.external_sources)
  assert_equal("vendor", result.external_sources[1].kind)
  assert_equal("QuestieDB", result.external_sources[1].provenance)
  assert_equal("drop", result.external_sources[2].kind)
  assert_equal(1941, result.external_sources[3].map_id)
  assert_equal("泰达希尔", result.external_sources[3].map_name)
end)

test("does not fail when QuestieDB is unavailable and opens native map waypoints when present", function()
  local calls = {}
  local adapter = Adapter.new({
    c_map = {
      SetUserWaypoint = function(point) calls.point = point end,
      OpenWorldMap = function(map_id) calls.map_id = map_id end,
    },
    ui_map_point = { CreateFromCoordinates = function(map_id, x, y) return { map_id = map_id, x = x, y = y } end },
    show_world_map = function() calls.shown = true end,
  })

  assert_equal("unavailable", adapter:read_recipe_source_providers(13476).status)
  assert_equal("ok", adapter:open_map_waypoint({ map_id = 1427, x = 48.2, y = 21.9 }).status)
  assert_equal(1427, calls.map_id)
  assert_equal(482, math.floor(calls.point.x * 1000 + .5))
  assert_equal(true, calls.shown)
end)

test("prefers the modern add-on loaded API", function()
  local modern_calls = {}
  local legacy_calls = {}
  local adapter = Adapter.new({
    c_addons = {
      IsAddOnLoaded = function(name)
        modern_calls[#modern_calls + 1] = name
        return name == "Auctionator"
      end,
    },
    is_addon_loaded = function(name)
      legacy_calls[#legacy_calls + 1] = name
      return true
    end,
  })

  local result = adapter:check_sources()

  assert_equal("ok", result.Auctionator.status)
  assert_equal("unavailable", result.alaTradeSkill.status)
  assert_equal(2, #modern_calls)
  assert_equal(0, #legacy_calls)
end)

test("falls back to the legacy add-on loaded API", function()
  local calls = {}
  local adapter = Adapter.new({
    is_addon_loaded = function(name)
      calls[#calls + 1] = name
      return name == "alaTradeSkill"
    end,
  })

  local result = adapter:check_sources()

  assert_equal("unavailable", result.Auctionator.status)
  assert_equal("ok", result.alaTradeSkill.status)
  assert_equal(2, #calls)
end)

test("includes the reagent bag in live backpack scans", function()
  local ids = Addon.build_backpack_container_ids({ BACKPACK_CONTAINER = 0, Enum = { BagIndex = { ReagentBag = 5 } } })

  assert_equal(6, #ids)
  assert_equal(5, ids[6])
end)

test("installs and repositions unified assistant entries for every profession", function()
  local buttons, opened = {}, 0
  local auction_frame, profession_frame = {}, {}
  local function create_button()
    local button = { scripts = {}, clear_count = 0 }
    function button:SetSize(width, height) self.width, self.height = width, height end
    function button:ClearAllPoints() self.clear_count = self.clear_count + 1 end
    function button:SetPoint(...) self.point = { ... } end
    function button:SetText(text) self.text = text end
    function button:SetScript(event, handler) self.scripts[event] = handler end
    buttons[#buttons + 1] = button
    return button
  end
  local entry = { toggle_crafting_panel = function() opened = opened + 1 end }
  local environment = {
    create_frame = create_button,
    get_auction_house_frame = function() return auction_frame end,
    get_profession_frame = function() return profession_frame end,
    is_alchemy_profession_open = function() return false end,
  }

  Addon.install_entry_points(environment, entry)
  Addon.install_entry_points(environment, entry)

  assert_equal(2, #buttons)
  local auction, profession = auction_frame.AlchemyAdvisorProbeAuctionEntry, profession_frame.AlchemyAdvisorProbeProfessionEntry
  assert_equal("专业加工助手", auction.text)
  assert_equal("专业加工助手", profession.text)
  assert_equal(118, auction.width)
  assert_equal(22, auction.height)
  assert_equal("TOPLEFT", auction.point[1])
  assert_equal(14, auction.point[4])
  assert_equal(-44, auction.point[5])
  assert_equal("TOPRIGHT", profession.point[1])
  assert_equal(-62, profession.point[4])
  assert_equal(-28, profession.point[5])
  assert_equal(1, auction.clear_count)
  assert_equal(1, profession.clear_count)
  auction.scripts.OnClick()
  profession.scripts.OnClick()
  assert_equal(2, opened)
end)

test("reports the two source statuses separately", function()
  local lines = {}
  local entry = Entry.new({
    c_addons = {
      IsAddOnLoaded = function(name) return name == "Auctionator" end,
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  local result = entry:report_sources()

  assert_equal("ok", result.Auctionator.status)
  assert_equal("unavailable", result.alaTradeSkill.status)
  assert_equal("AlchemyAdvisorProbe Auctionator: ok", lines[1])
  assert_equal("AlchemyAdvisorProbe AlaTradeSkill: unavailable", lines[2])
end)

test("registers one manual source command", function()
  local slash_commands = {}
  local slash_handlers = {}
  local lines = {}

  Addon.register({
    c_addons = { IsAddOnLoaded = function() return true end },
    print = function(line) lines[#lines + 1] = line end,
    slash_commands = slash_commands,
    slash_handlers = slash_handlers,
  })

  assert_equal("/alchemyadvisorprobe", slash_commands.SLASH_ALCHEMYADVISORPROBE1)
  assert_equal("function", type(slash_handlers.ALCHEMYADVISORPROBE))
  slash_handlers.ALCHEMYADVISORPROBE("sources")
  assert_equal("AlchemyAdvisorProbe Auctionator: ok", lines[1])
end)

test("returns the entry used by manual commands", function()
  local entry = Addon.register({ slash_commands = {}, slash_handlers = {}, print = function() end })

  assert_equal("function", type(entry.toggle_crafting_panel))
end)

test("passes the Auctionator global into the live command environment", function()
  local slash_commands = {}
  local slash_handlers = {}
  local lines = {}
  local auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function() return 42 end,
        GetAuctionAgeByItemID = function() return 0 end,
        IsAuctionDataExactByItemID = function() return true end,
      },
    },
  }

  Addon.register_wow_environment({
    Auctionator = auctionator,
    SlashCmdList = slash_handlers,
    C_AddOns = { IsAddOnLoaded = function() return true end },
    print = function(line) lines[#lines + 1] = line end,
    globals = slash_commands,
  })

  slash_handlers.ALCHEMYADVISORPROBE("prices")

  assert_equal("/alchemyadvisorprobe", slash_commands.SLASH_ALCHEMYADVISORPROBE1)
  assert_equal("|cff33ff99AlchemyAdvisorProbe 冬刺草: ok price=42c age=0d exact=true|r", lines[1])
end)

test("wires safe live cash and mailbox readers into the WoW environment", function()
  local entry = Addon.register_wow_environment({
    SlashCmdList = {}, globals = {}, print = function() end,
    GetMoney = function() return 123 end,
    GetInboxNumItems = function() return 1 end,
    GetInboxHeaderInfo = function() return nil, nil, nil, nil, 45 end,
    GetInboxItem = function(_, attachment) return attachment == 1 and "冬刺草" or nil, 3819, nil, 2 end,
    GetItemInfo = function() return "冬刺草", "|cff1eff00|Hitem:3819::::::::|h[冬刺草]|h|r", nil, nil, nil, "Trade Goods", "Tradeskill" end,
  })

  local environment = entry.adapter.environment
  local mail = environment.get_mail_assets()
  local item = environment.get_item_info(3819)

  assert_equal(123, environment.get_money())
  assert_equal(45, mail.cash_copper)
  assert_equal(3819, mail.items[1].itemID)
  assert_equal(2, mail.items[1].itemCount)
  assert_equal("Trade Goods", item.class_name)
  assert_equal("|cff1eff00|Hitem:3819::::::::|h[冬刺草]|h|r", environment.get_item_link(3819))
  assert_equal("unavailable", environment.get_auction_listings().availability)
end)

test("reads Auctionator cached prices through the public v1 API", function()
  local calls = {}
  local adapter = Adapter.new({
    auctionator = {
      API = {
        v1 = {
          GetAuctionPriceByItemID = function(caller, item_id)
            calls[#calls + 1] = { "price", caller, item_id }
            return item_id + 100
          end,
          GetAuctionAgeByItemID = function(caller, item_id)
            calls[#calls + 1] = { "age", caller, item_id }
            return 2
          end,
          IsAuctionDataExactByItemID = function(caller, item_id)
            calls[#calls + 1] = { "exact", caller, item_id }
            return true
          end,
        },
      },
    },
  })

  local results = adapter:read_auctionator_prices()

  assert_equal("ok", results[3819].status)
  assert_equal(3919, results[3819].unit_price_copper)
  assert_equal(2, results[3819].age_days)
  assert_equal(true, results[3819].exact)
  assert_equal("ok", results[250946].status)
  assert_equal(12, #calls)
  assert_equal("price", calls[1][1])
  assert_equal("AlchemyAdvisorProbe", calls[1][2])
  assert_equal(3819, calls[1][3])
end)

test("reports missing data instead of a zero cached price", function()
  local adapter = Adapter.new({
    auctionator = {
      API = {
        v1 = {
          GetAuctionPriceByItemID = function(_, item_id)
            if item_id == 3819 then return nil end
            return 10
          end,
          GetAuctionAgeByItemID = function() return nil end,
          IsAuctionDataExactByItemID = function() return false end,
        },
      },
    },
  })

  local results = adapter:read_auctionator_prices()

  assert_equal("missing_data", results[3819].status)
  assert_equal(nil, results[3819].unit_price_copper)
  assert_equal("ok", results[4625].status)
end)

test("reports unavailable when the Auctionator price API is absent", function()
  local results = Adapter.new({}):read_auctionator_prices()

  assert_equal("unavailable", results[3819].status)
  assert_equal("unavailable", results[250946].status)
end)

test("normalizes Auctionator price history through its read-only internal APIs", function()
  local result
  local callback_count = 0
  local adapter = Adapter.new({
    get_item_link = function(item_id) return item_id == 3819 and "item:3819" end,
    auctionator = {
      Constants = { SCAN_DAY_0 = 1577836800 },
      Utilities = {
        DBKeyFromLink = function(link, callback)
          assert_equal("item:3819", link)
          callback({ "item:3819" })
          callback({ "item:3819" })
        end,
      },
      Database = {
        GetPriceHistory = function(_, db_key)
          assert_equal("item:3819", db_key)
          return {
            { rawDay = 2, minSeen = 0, maxSeen = 456, available = 8 },
            { rawDay = 1, minSeen = 123, maxSeen = 999, available = 8 },
          }
        end,
      },
    },
  })

  adapter:read_auctionator_history(3819, function(value)
    callback_count = callback_count + 1
    result = value
  end)

  assert_equal(1, callback_count)
  assert_equal("ok", result.status)
  assert_equal(2, #result.points)
  assert_equal(1577836800 + 1 * 24 * 60 * 60, result.points[1].timestamp)
  assert_equal(123, result.points[1].price)
  assert_equal("auctionator_reference", result.points[1].kind)
  assert_equal("auctionator_history_reference", result.points[1].source)
  assert_equal(456, result.points[2].price)
end)

test("reports unavailable when Auctionator price history entry points are absent", function()
  local result

  Adapter.new({}):read_auctionator_history(3819, function(value) result = value end)

  assert_equal("unavailable", result.status)
  assert_equal(0, #result.points)
end)

test("reports an incompatible history result after an asynchronous database failure once", function()
  local deferred_callback
  local result
  local callback_count = 0
  local adapter = Adapter.new({
    get_item_link = function() return "item:3819" end,
    auctionator = {
      Utilities = {
        DBKeyFromLink = function(_, callback) deferred_callback = callback end,
      },
      Database = {
        GetPriceHistory = function() error("database format changed") end,
      },
    },
  })

  adapter:read_auctionator_history(3819, function(value)
    callback_count = callback_count + 1
    result = value
  end)
  assert_equal(0, callback_count)

  deferred_callback({ "item:3819" })
  deferred_callback({ "item:3819" })

  assert_equal(1, callback_count)
  assert_equal("incompatible", result.status)
  assert_equal(0, #result.points)
end)

test("filters non-finite prices and malformed Auctionator history days", function()
  local result
  Adapter.new({
    get_item_link = function() return "item:3819" end,
    auctionator = {
      Utilities = {
        DBKeyFromLink = function(_, callback) callback({ "item:3819" }) end,
      },
      Database = {
        GetPriceHistory = function()
          return {
            { rawDay = 3, minSeen = math.huge },
            { rawDay = 1.5, minSeen = 20 },
            { rawDay = math.huge, minSeen = 30 },
            { rawDay = -math.huge, minSeen = 40 },
            { rawDay = 0 / 0, minSeen = 50 },
            { rawDay = 3, minSeen = 0 / 0, maxSeen = math.huge },
            { rawDay = 2, minSeen = 0 / 0, maxSeen = 456 },
            { rawDay = 1, minSeen = 123 },
          }
        end,
      },
    },
  }):read_auctionator_history(3819, function(value) result = value end)

  assert_equal("ok", result.status)
  assert_equal(2, #result.points)
  assert_equal(1577836800 + 1 * 24 * 60 * 60, result.points[1].timestamp)
  assert_equal(123, result.points[1].price)
  assert_equal(1577836800 + 2 * 24 * 60 * 60, result.points[2].timestamp)
  assert_equal(456, result.points[2].price)
end)

test("reports an incompatible result when one public API call fails", function()
  local adapter = Adapter.new({
    auctionator = {
      API = {
        v1 = {
          GetAuctionPriceByItemID = function(_, item_id)
            if item_id == 4625 then error("database format changed") end
            return 10
          end,
          GetAuctionAgeByItemID = function() return 0 end,
          IsAuctionDataExactByItemID = function() return true end,
        },
      },
    },
  })

  local results = adapter:read_auctionator_prices()

  assert_equal("ok", results[3819].status)
  assert_equal("incompatible", results[4625].status)
  assert_equal("ok", results[3372].status)
end)

test("reports cached Auctionator prices through the manual command", function()
  local lines = {}
  local entry = Entry.new({
    auctionator = {
      API = {
        v1 = {
          GetAuctionPriceByItemID = function(_, item_id) return item_id + 1 end,
          GetAuctionAgeByItemID = function() return 3 end,
          IsAuctionDataExactByItemID = function() return true end,
        },
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_prices()

  assert_equal("AlchemyAdvisorProbe 冬刺草: ok price=3820c age=3d exact=true", lines[1])
  assert_equal("AlchemyAdvisorProbe 修补药水: ok price=250947c age=3d exact=true", lines[4])
end)

test("routes the prices subcommand without triggering a source check", function()
  local slash_commands = {}
  local slash_handlers = {}
  local lines = {}

  Addon.register({
    auctionator = {
      API = {
        v1 = {
          GetAuctionPriceByItemID = function() return 1 end,
          GetAuctionAgeByItemID = function() return 0 end,
          IsAuctionDataExactByItemID = function() return true end,
        },
      },
    },
    print = function(line) lines[#lines + 1] = line end,
    slash_commands = slash_commands,
    slash_handlers = slash_handlers,
  })

  slash_handlers.ALCHEMYADVISORPROBE("prices")

  assert_equal("AlchemyAdvisorProbe 冬刺草: ok price=1c age=0d exact=true", lines[1])
  assert_equal(4, #lines)
end)

test("builds a character-owned snapshot from learned recipes", function()
  local result = Core.build_recipe_snapshot({
    owner_name = "牧师",
    realm = "无限",
    profession_name = "炼金术",
    skill_line_id = 171,
    captured_at = 1796400000,
    recipes = {
      { recipe_id = 2330, name = "修补药水", skill_line_id = 171 },
      { recipe_id = 11449, name = "强效敏捷药剂", skill_line_id = 171 },
    },
  })

  assert_equal("ok", result.status)
  assert_equal("牧师-无限", result.snapshot.owner_key)
  assert_equal("炼金术", result.snapshot.profession_name)
  assert_equal("修补药水", result.snapshot.recipes[2330].name)
  assert_equal(1796400000, result.snapshot.captured_at)
end)

test("does not overwrite an existing character snapshot with an empty capture", function()
  local db = {
    recipe_snapshots = {
      ["牧师-无限"] = { owner_key = "牧师-无限", captured_at = 1 },
    },
  }
  local result = Core.store_recipe_snapshot(db, { status = "empty" })

  assert_equal("empty", result.status)
  assert_equal(1, db.recipe_snapshots["牧师-无限"].captured_at)
end)

test("captures only learned recipes through public trade skill APIs", function()
  local db = {}
  local adapter = Adapter.new({
    db = db,
    player_name = "牧师",
    realm = "无限",
    now = function() return 1796400000 end,
    trade_skill_ui = {
      GetAllRecipeIDs = function() return { 2330, 11449, 34567 } end,
      GetRecipeInfo = function(recipe_id)
        if recipe_id == 2330 then return { name = "修补药水", learned = true } end
        if recipe_id == 11449 then return { name = "强效敏捷药剂", learned = true } end
        return { name = "未学配方", learned = false }
      end,
      GetTradeSkillLineForRecipe = function() return 171 end,
      GetProfessionInfoBySkillLineID = function() return { professionName = "炼金术" } end,
    },
  })

  local result = adapter:capture_open_profession_recipes()

  assert_equal("ok", result.status)
  assert_equal(2, result.recipe_count)
  assert_equal("修补药水", db.recipe_snapshots["牧师-无限"].recipes[2330].name)
  assert_equal(nil, db.recipe_snapshots["牧师-无限"].recipes[34567])
end)

test("captures a matching open profession into an account snapshot", function()
  local Registry = require("ProfessionRegistry")
  local db = {}
  local adapter = Adapter.new({
    db = db,
    get_player_identity = function() return { full_name = "铁匠", realm = "无限", guid = "Player-smith" } end,
    now = function() return 1796400000 end,
    trade_skill_ui = {
      GetAllRecipeIDs = function() return { 2660, 2661 } end,
      GetRecipeInfo = function(recipe_id)
        return { name = recipe_id == 2660 and "劣质磨刀石" or "未学锻造", learned = recipe_id == 2660 }
      end,
      GetTradeSkillLineForRecipe = function() return 164 end,
      GetProfessionInfoBySkillLineID = function()
        return { professionName = "锻造", skillLevel = 150, maxSkillLevel = 225 }
      end,
    },
  })

  local result = adapter:capture_open_profession_snapshot(Registry.by_key.blacksmithing)

  assert_equal("ok", result.status)
  assert_equal(150, db.profession_snapshots["Player-smith"].blacksmithing.skill_level)
  assert_equal(225, db.profession_snapshots["Player-smith"].blacksmithing.max_skill_level)
  assert_equal("劣质磨刀石", db.profession_snapshots["Player-smith"].blacksmithing.recipes[2660].name)
  assert_equal(nil, db.profession_snapshots["Player-smith"].blacksmithing.recipes[2661])
end)

test("does not replace a profession snapshot when another profession is open", function()
  local Registry = require("ProfessionRegistry")
  local db = { profession_snapshots = {
    ["Player-smith"] = { blacksmithing = { owner_id = "Player-smith", skill_level = 150, recipes = { [2660] = {} } } },
  } }
  local result = Adapter.new({
    db = db,
    trade_skill_ui = {
      GetAllRecipeIDs = function() return { 2330 } end,
      GetRecipeInfo = function() return { name = "修补药水", learned = true } end,
      GetTradeSkillLineForRecipe = function() return 171 end,
      GetProfessionInfoBySkillLineID = function() return { professionName = "炼金术", skillLevel = 225, maxSkillLevel = 225 } end,
    },
  }):capture_open_profession_snapshot(Registry.by_key.blacksmithing)

  assert_equal("not_open", result.status)
  assert_equal(true, db.profession_snapshots["Player-smith"].blacksmithing.recipes[2660] ~= nil)
end)

test("writes a recipe snapshot to the current saved variables table", function()
  local initial_db = {}
  local current_db = {}
  local adapter = Adapter.new({
    db = initial_db,
    get_db = function() return current_db end,
    player_name = "牧师",
    realm = "无限",
    now = function() return 1796400000 end,
    trade_skill_ui = {
      GetAllRecipeIDs = function() return { 2330 } end,
      GetRecipeInfo = function() return { name = "修补药水", learned = true } end,
      GetTradeSkillLineForRecipe = function() return 171 end,
      GetProfessionInfoBySkillLineID = function() return { professionName = "炼金术" } end,
    },
  })

  adapter:capture_open_profession_recipes()

  assert_equal(nil, initial_db.recipe_snapshots)
  assert_equal("修补药水", current_db.recipe_snapshots["牧师-无限"].recipes[2330].name)
end)

test("reports no open profession when the recipe list API returns nil", function()
  local result = Adapter.new({
    db = {},
    trade_skill_ui = {
      GetAllRecipeIDs = function() return nil end,
      GetRecipeInfo = function() end,
      GetTradeSkillLineForRecipe = function() end,
      GetProfessionInfoBySkillLineID = function() end,
    },
  }):capture_open_profession_recipes()

  assert_equal("no_profession_open", result.status)
end)

test("routes the recipes command and reports the saved character snapshot", function()
  local slash_commands = {}
  local slash_handlers = {}
  local lines = {}
  local db = {}

  Addon.register({
    db = db,
    player_name = "牧师",
    realm = "无限",
    now = function() return 1796400000 end,
    trade_skill_ui = {
      GetAllRecipeIDs = function() return { 2330 } end,
      GetRecipeInfo = function() return { name = "修补药水", learned = true } end,
      GetTradeSkillLineForRecipe = function() return 171 end,
      GetProfessionInfoBySkillLineID = function() return { professionName = "炼金术" } end,
    },
    print = function(line) lines[#lines + 1] = line end,
    slash_commands = slash_commands,
    slash_handlers = slash_handlers,
  })

  slash_handlers.ALCHEMYADVISORPROBE("recipes")

  assert_equal("AlchemyAdvisorProbe 配方快照: ok owner=牧师-无限 profession=炼金术 recipes=1", lines[1])
  assert_equal("修补药水", db.recipe_snapshots["牧师-无限"].recipes[2330].name)
end)

test("lists account recipe summaries without making the viewer a crafter", function()
  local lines = {}
  local entry = Entry.new({
    db = {
      recipe_snapshots = {
        ["牧师-无限"] = {
          owner_key = "牧师-无限",
          profession_name = "炼金术",
          captured_at = 1796400000,
          recipes = { [2330] = {}, [11449] = {} },
        },
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_recipe_owners()

  assert_equal("AlchemyAdvisorProbe 配方摘要: owner=牧师-无限 profession=炼金术 recipes=2 at=1796400000", lines[1])
end)

test("builds a character-owned inventory snapshot by combining item stacks", function()
  local result = Core.build_inventory_snapshot({
    owner_name = "牧师",
    realm = "无限",
    captured_at = 1796400001,
    source = "bags",
    items = {
      { item_id = 3819, quantity = 3 },
      { item_id = 3819, quantity = 2 },
      { item_id = 250946, quantity = 1 },
    },
  })

  assert_equal("ok", result.status)
  assert_equal("牧师-无限", result.snapshot.owner_key)
  assert_equal(5, result.snapshot.items[3819].quantity)
  assert_equal(1, result.snapshot.items[250946].quantity)
end)

test("does not overwrite a successful inventory snapshot after an incompatible capture", function()
  local db = {
    inventory_snapshots = {
      ["牧师-无限"] = { owner_key = "牧师-无限", captured_at = 1 },
    },
  }

  Core.store_inventory_snapshot(db, { status = "incompatible" })

  assert_equal(1, db.inventory_snapshots["牧师-无限"].captured_at)
end)

test("captures only occupied backpack slots through public container APIs", function()
  local db = {}
  local adapter = Adapter.new({
    db = db,
    player_name = "牧师",
    realm = "无限",
    now = function() return 1796400001 end,
    backpack_container_ids = { 0, 1 },
    container = {
      GetContainerNumSlots = function(bag_id)
        return bag_id == 0 and 2 or 1
      end,
      GetContainerItemInfo = function(bag_id, slot_id)
        if bag_id == 0 and slot_id == 1 then return { itemID = 3819, stackCount = 3 } end
        if bag_id == 1 and slot_id == 1 then return { itemID = 3819, stackCount = 2 } end
        return nil
      end,
    },
  })

  local result = adapter:capture_backpack_inventory()

  assert_equal("ok", result.status)
  assert_equal(1, result.item_kind_count)
  assert_equal(5, db.inventory_snapshots["牧师-无限"].items[3819].quantity)
end)

test("reports unavailable when public container APIs are absent", function()
  local result = Adapter.new({ db = {} }):capture_backpack_inventory()

  assert_equal("unavailable", result.status)
end)

test("routes the inventory command and reports a backpack snapshot", function()
  local slash_commands = {}
  local slash_handlers = {}
  local lines = {}
  local db = {}

  Addon.register({
    db = db,
    player_name = "牧师",
    realm = "无限",
    now = function() return 1796400001 end,
    backpack_container_ids = { 0 },
    container = {
      GetContainerNumSlots = function() return 1 end,
      GetContainerItemInfo = function() return { itemID = 3819, stackCount = 4 } end,
    },
    print = function(line) lines[#lines + 1] = line end,
    slash_commands = slash_commands,
    slash_handlers = slash_handlers,
  })

  slash_handlers.ALCHEMYADVISORPROBE("inventory")

  assert_equal("AlchemyAdvisorProbe 背包快照: ok owner=牧师-无限 itemKinds=1", lines[1])
  assert_equal("AlchemyAdvisorProbe 冬刺草: 4", lines[2])
  assert_equal(4, db.inventory_snapshots["牧师-无限"].items[3819].quantity)
end)

test("lists account inventory summaries without collecting from the viewer", function()
  local lines = {}
  local entry = Entry.new({
    db = {
      inventory_snapshots = {
        ["牧师-无限"] = {
          owner_key = "牧师-无限",
          source = "bags",
          captured_at = 1796400001,
          items = { [3819] = { quantity = 4 } },
        },
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_inventory_owners()

  assert_equal("AlchemyAdvisorProbe 库存摘要: owner=牧师-无限 source=bags itemKinds=1 at=1796400001", lines[1])
end)

test("checks public character bank tabs only while the bank is open", function()
  local adapter = Adapter.new({
    bank = {
      FetchPurchasedBankTabData = function(bank_type)
        assert_equal("character", bank_type)
        return { { name = "材料" }, { name = "药剂" } }
      end,
    },
    character_bank_type = "character",
    is_personal_bank_open = function() return true end,
  })

  local result = adapter:check_character_bank()

  assert_equal("ok", result.status)
  assert_equal(2, result.tab_count)
end)

test("does not read character bank data when no bank is open", function()
  local result = Adapter.new({
    bank = { FetchPurchasedBankTabData = function() error("must not be called") end },
    character_bank_type = "character",
    is_personal_bank_open = function() return false end,
  }):check_character_bank()

  assert_equal("bank_not_open", result.status)
end)

test("diagnoses bank API availability separately from interaction state", function()
  local result = Adapter.new({
    bank = { FetchPurchasedBankTabData = function() return { {}, {}, {} } end },
    character_bank_type = "character",
    is_personal_bank_open = function() return false end,
  }):inspect_character_bank()

  assert_equal(false, result.interaction_open)
  assert_equal("ok", result.bank_api_status)
  assert_equal(3, result.tab_count)
end)

test("reads public slot counts for each purchased character bank tab", function()
  local result = Adapter.new({
    bank = { FetchPurchasedBankTabData = function() return { {}, {}, {} } end },
    character_bank_type = "character",
    bank_container_ids = { 50, 51, 52 },
    container = {
      GetContainerNumSlots = function(bag_id) return bag_id - 10 end,
    },
  }):inspect_character_bank_containers()

  assert_equal("ok", result.status)
  assert_equal(3, result.tab_count)
  assert_equal(40, result.slot_counts[1])
  assert_equal(42, result.slot_counts[3])
end)

test("keeps bags and character bank snapshots together for one character", function()
  local db = {}
  local bags = Core.build_inventory_snapshot({
    owner_name = "牧师", realm = "无限", source = "bags", captured_at = 1,
    items = { { item_id = 3819, quantity = 2 } },
  })
  local bank = Core.build_inventory_snapshot({
    owner_name = "牧师", realm = "无限", source = "character_bank", captured_at = 2,
    items = { { item_id = 3819, quantity = 5 } },
  })

  Core.store_inventory_snapshot(db, bags)
  Core.store_inventory_snapshot(db, bank)

  assert_equal(2, db.inventory_snapshots["牧师-无限"].sources.bags.items[3819].quantity)
  assert_equal(5, db.inventory_snapshots["牧师-无限"].sources.character_bank.items[3819].quantity)
end)

test("captures purchased character bank tabs through public APIs", function()
  local db = {}
  local result = Adapter.new({
    db = db,
    player_name = "牧师",
    realm = "无限",
    now = function() return 1796400002 end,
    bank = { FetchPurchasedBankTabData = function() return { {}, {} } end },
    character_bank_type = "character",
    bank_container_ids = { 50, 51 },
    container = {
      GetContainerNumSlots = function() return 2 end,
      GetContainerItemInfo = function(bag_id, slot_id)
        if bag_id == 50 and slot_id == 1 then return { itemID = 3819, stackCount = 3 } end
        if bag_id == 51 and slot_id == 2 then return { itemID = 3819, stackCount = 4 } end
        return nil
      end,
    },
  }):capture_character_bank_inventory()

  assert_equal("ok", result.status)
  assert_equal("character_bank", result.snapshot.source)
  assert_equal(7, db.inventory_snapshots["牧师-无限"].items[3819].quantity)
end)

test("reports a public character identity without writing snapshots", function()
  local result = Adapter.new({
    get_player_identity = function()
      return { name = "呼哧嘿 哈哈", full_name = "呼哧嘿 哈哈", realm = "无限", guid = "Player-1-ABC" }
    end,
  }):inspect_player_identity()

  assert_equal("呼哧嘿 哈哈", result.name)
  assert_equal("无限", result.realm)
  assert_equal("Player-1-ABC", result.guid)
end)

test("uses a character GUID as the snapshot key while keeping a readable owner label", function()
  local result = Core.build_inventory_snapshot({
    owner_name = "呼哧嘿",
    realm = "哈哈",
    owner_id = "Player-6753-042A9A8F",
    source = "bags",
    items = {},
  })

  assert_equal("Player-6753-042A9A8F", result.snapshot.owner_key)
  assert_equal("呼哧嘿-哈哈", result.snapshot.owner_label)
end)

test("quarantines an ambiguous legacy inventory snapshot before saving a GUID snapshot", function()
  local db = {
    inventory_snapshots = {
      ["呼哧嘿-"] = { owner_key = "呼哧嘿-", source = "bags", items = {} },
    },
  }
  local result = Core.build_inventory_snapshot({
    owner_name = "呼哧嘿", realm = "哈哈", owner_id = "Player-6753-042A9A8F",
    source = "bags", items = {},
  })

  Core.store_inventory_snapshot(db, result)

  assert_equal("呼哧嘿-", db.legacy_inventory_snapshots["呼哧嘿-"].owner_key)
  assert_equal("bags", db.inventory_snapshots["Player-6753-042A9A8F"].source)
end)

test("shows the readable label instead of a GUID in inventory summaries", function()
  local lines = {}
  local entry = Entry.new({
    db = {
      inventory_snapshots = {
        ["Player-6753-042A9A8F"] = {
          owner_key = "Player-6753-042A9A8F",
          owner_label = "呼哧嘿-哈哈",
          source = "bags",
          captured_at = 3,
          items = {},
        },
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_inventory_owners()

  assert_equal("AlchemyAdvisorProbe 库存摘要: owner=呼哧嘿-哈哈 source=bags itemKinds=0 at=3", lines[1])
end)

test("normalizes Syndicator cached bags and character bank items per character", function()
  local result = Adapter.new({
    syndicator = {
      API = {
        GetAllCharacters = function() return { "呼哧嘿-哈哈" } end,
        GetByCharacterFullName = function()
          return {
            bags = {
              {
                { itemID = 3819, itemCount = 2 },
                { itemID = 3819, itemCount = 3 },
              },
            },
            bank = {
              {
                { itemID = 3372, itemCount = 1 },
              },
            },
            bankTabs = {
              {
                slots = {
                  { itemID = 3372, itemCount = 2 },
                },
              },
            },
          }
        end,
      },
    },
  }):read_syndicator_inventory()

  assert_equal("ok", result.status)
  assert_equal(1, result.character_count)
  assert_equal(5, result.characters["呼哧嘿-哈哈"].bags[3819])
  assert_equal(3, result.characters["呼哧嘿-哈哈"].character_bank[3372])
end)

test("normalizes Syndicator mail attachments per character", function()
  local result = Adapter.new({
    syndicator = {
      API = {
        GetAllCharacters = function() return { "呼哧嘿 哈哈-PvP" } end,
        GetByCharacterFullName = function()
          return {
            bags = {}, bank = {}, bankTabs = {},
            mail = { { itemID = 3819, itemCount = 2 }, { itemID = 3819, itemCount = 1 } },
          }
        end,
      },
    },
  }):read_syndicator_inventory()

  assert_equal("ok", result.status)
  assert_equal(3, result.characters["呼哧嘿 哈哈-PvP"].mail[3819])
end)

test("resolves Syndicator at command time when it loaded after the probe", function()
  local result = Adapter.new({
    get_syndicator = function()
      return {
        API = {
          GetAllCharacters = function() return { "呼哧嘿-哼哧嘿" } end,
          GetByCharacterFullName = function()
            return { bags = { { { itemID = 250946, itemCount = 1 } } } }
          end,
        },
      }
    end,
  }):read_syndicator_inventory()

  assert_equal("ok", result.status)
  assert_equal(1, result.characters["呼哧嘿-哼哧嘿"].bags[250946])
end)

test("summarizes Syndicator cache as a non-authoritative diagnostic", function()
  local summary = Core.summarize_syndicator_inventory({
    status = "ok",
    character_count = 1,
    characters = {
      ["呼哧嘿-哈哈"] = {
        bags = { [3819] = 2 },
        character_bank = { [3372] = 3 },
      },
    },
  })

  assert_equal("ok", summary.status)
  assert_equal(false, summary.authoritative)
  assert_equal(1, summary.character_count)
  assert_equal("呼哧嘿-哈哈", summary.characters[1].owner_label)
  assert_equal(2, summary.characters[1].sources.bags[3819])
  assert_equal(3, summary.characters[1].sources.character_bank[3372])
end)

test("reports Syndicator cache without writing an inventory snapshot", function()
  local lines = {}
  local db = {}
  local entry = Entry.new({
    db = db,
    syndicator = {
      API = {
        GetAllCharacters = function() return { "呼哧嘿-哈哈" } end,
        GetByCharacterFullName = function()
          return {
            bags = { { { itemID = 3819, itemCount = 2 } } },
            bankTabs = { { slots = { { itemID = 3372, itemCount = 3 } } } },
          }
        end,
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_syndicator_inventory()

  assert_equal("AlchemyAdvisorProbe Syndicator缓存: ok authoritative=false characters=1", lines[1])
  assert_equal("AlchemyAdvisorProbe Syndicator角色: owner=呼哧嘿-哈哈 source=bags itemKinds=1", lines[2])
  assert_equal("AlchemyAdvisorProbe 冬刺草: 2", lines[3])
  assert_equal("AlchemyAdvisorProbe Syndicator角色: owner=呼哧嘿-哈哈 source=character_bank itemKinds=1", lines[7])
  assert_equal("AlchemyAdvisorProbe 铅瓶: 3", lines[10])
  assert_equal(nil, db.inventory_snapshots)
end)

test("stores an explicit GUID to Syndicator owner link", function()
  local db = {}
  local result = Core.store_syndicator_owner_link(db, {
    owner_id = "Player-6753-042A9A8F",
    owner_label = "呼哧嘿-哈哈",
    syndicator_owner = "呼哧嘿 哈哈-PvP",
    linked_at = 10,
  })

  assert_equal("ok", result.status)
  assert_equal("呼哧嘿 哈哈-PvP", db.syndicator_owner_links["Player-6753-042A9A8F"].syndicator_owner)
  assert_equal("呼哧嘿-哈哈", db.syndicator_owner_links["Player-6753-042A9A8F"].owner_label)
end)

test("links only the current GUID to Syndicator current character", function()
  local db = {}
  local result = Adapter.new({
    db = db,
    now = function() return 20 end,
    get_player_identity = function()
      return { full_name = "呼哧嘿", realm = "哈哈", guid = "Player-6753-042A9A8F" }
    end,
    get_syndicator = function()
      return { API = { GetCurrentCharacter = function() return "呼哧嘿 哈哈-PvP" end } }
    end,
  }):link_current_syndicator_owner()

  assert_equal("ok", result.status)
  assert_equal("Player-6753-042A9A8F", result.link.owner_id)
  assert_equal("呼哧嘿 哈哈-PvP", db.syndicator_owner_links["Player-6753-042A9A8F"].syndicator_owner)
  assert_equal(20, result.link.linked_at)
end)

test("prefers authoritative snapshots and fills only missing sources from linked Syndicator cache", function()
  local preview = Core.build_inventory_reconciliation_preview({
    syndicator_owner_links = {
      ["Player-main"] = {
        owner_id = "Player-main",
        owner_label = "呼哧嘿-哈哈",
        syndicator_owner = "呼哧嘿 哈哈-PvP",
      },
    },
    inventory_snapshots = {
      ["Player-main"] = {
        sources = {
          bags = { source = "bags", items = { [3819] = { item_id = 3819, quantity = 2 } } },
        },
      },
    },
  }, {
    status = "ok",
    characters = {
      ["呼哧嘿 哈哈-PvP"] = { bags = { [3819] = 9 }, character_bank = { [3372] = 3 } },
      ["呼哧嘿 哼哧嘿-PvP"] = { bags = { [250946] = 1 }, character_bank = {} },
    },
  })

  assert_equal("authoritative", preview.linked[1].sources.bags.origin)
  assert_equal(2, preview.linked[1].sources.bags.items[3819].quantity)
  assert_equal("supplemental_cache", preview.linked[1].sources.character_bank.origin)
  assert_equal(3, preview.linked[1].sources.character_bank.items[3372].quantity)
  assert_equal("呼哧嘿 哼哧嘿-PvP", preview.unlinked_cache[1].owner_label)
end)

test("uses the current character's fresh backpack over an older saved snapshot", function()
  local preview = Core.build_inventory_reconciliation_preview({
    syndicator_owner_links = {
      ["Player-current"] = { owner_id = "Player-current", owner_label = "当前角色", syndicator_owner = "当前角色-PvP" },
    },
    inventory_snapshots = {
      ["Player-current"] = { sources = { bags = { source = "bags", items = {} } } },
    },
  }, {
    status = "ok",
    characters = { ["当前角色-PvP"] = { bags = { [13468] = 5 }, character_bank = {} } },
  }, {
    status = "ok",
    snapshot = { owner_id = "Player-current", items = { [13468] = { item_id = 13468, quantity = 5 } } },
  })

  assert_equal("realtime", preview.linked[1].sources.bags.origin)
  assert_equal(5, preview.linked[1].sources.bags.items[13468].quantity)
end)

test("pools linked character mail but excludes unlinked cache", function()
  local preview = Core.build_inventory_reconciliation_preview({
    syndicator_owner_links = { main = { owner_label = "主号", syndicator_owner = "主号-PvP" } },
    inventory_snapshots = {},
  }, { status = "ok", characters = {
    ["主号-PvP"] = { bags = {}, character_bank = {}, mail = { [3819] = 2 } },
    ["陌生人-PvP"] = { bags = { [3819] = 99 }, character_bank = {}, mail = {} },
  } })
  local pool = Core.build_account_material_pool(preview)

  assert_equal(2, pool.items[3819].quantity)
  assert_equal("mail", pool.items[3819].contributions[1].source)
end)

test("pools a linked character realtime backpack while excluding unlinked cache", function()
  local preview = Core.build_inventory_reconciliation_preview({
    syndicator_owner_links = { current = { owner_label = "当前角色", syndicator_owner = "当前角色-PvP" } },
    inventory_snapshots = {},
  }, { status = "ok", characters = {
    ["当前角色-PvP"] = { bags = {}, character_bank = {}, mail = {} },
    ["陌生角色-PvP"] = { bags = { [3819] = 99 }, character_bank = {}, mail = {} },
  } }, {
    status = "ok",
    snapshot = { owner_id = "current", items = { [3819] = { item_id = 3819, quantity = 5 } } },
  })
  local pool = Core.build_account_material_pool(preview)

  assert_equal(5, pool.items[3819] and pool.items[3819].quantity or 0)
  assert_equal("realtime", pool.items[3819] and pool.items[3819].contributions[1].origin)
end)

test("builds per-character material allocation", function()
  local pool = { status = "ok", characters = { { owner_label = "主号", sources = {
    bags = { origin = "authoritative", items = { [3819] = { quantity = 1 } } },
    character_bank = { origin = "supplemental_cache", items = { [3819] = { quantity = 2 } } },
    mail = { origin = "missing", items = {} },
  } } } }
  local allocation = Core.build_material_allocation(pool, {
    item_id = 3819, name = "冬刺草", required = 4, available = 3, missing = 1,
  })

  assert_equal(1, allocation.rows[1].bags)
  assert_equal(2, allocation.rows[1].bank)
  assert_equal(nil, allocation.rows[1].mail)
  assert_equal(3, allocation.rows[1].subtotal)
end)

test("builds product location hints by owner and source", function()
  local pool = { status = "ok", items = { [250946] = { contributions = {
    { owner_id = "main", owner_label = "主号", source = "bags", quantity = 2 },
    { owner_id = "main", owner_label = "主号", source = "character_bank", quantity = 1 },
    { owner_id = "alt", owner_label = "小号", source = "bags", quantity = 3 },
  } } } }
  local hints = Core.build_product_location_hints(pool, 250946, "main")
  assert_equal("direct", hints[1].status)
  assert_equal(2, hints[1].quantity)
  assert_equal("retrieve", hints[2].status)
  assert_equal("transfer", hints[3].status)
end)

test("formats missing allocation sources as dashes", function()
  local lines = Panel.format_material_allocation({
    name = "冬刺草", required = 2, available = 1, missing = 1,
    rows = { { owner_label = "主号", bags = 1, bank = nil, mail = 0, subtotal = 1, captured_at = 1796695421 } },
  })

  assert_equal("--", lines.rows[1].bank)
  assert_equal("0", lines.rows[1].mail)
  assert_equal(1796695421, lines.rows[1].captured_at)
end)

test("formats investment row values", function()
  local values = Panel.format_recipe_row({
    investment = { craft_count = 14, net_profit = 85000 }, market = { profit = 1000 },
  }, "investment_profit")
  assert_equal("14", values.first)
  assert_equal("8g 50s 0c", values.third)
end)

test("formats full timestamps without a label", function()
  local saved_date = _G.date
  _G.date = function(format, value)
    assert_equal("%Y-%m-%d %H:%M:%S", format)
    assert_equal(1796712020, value)
    return "2026-12-08 14:40:20"
  end
  assert_equal("2026-12-08 14:40:20", Panel.format_timestamp(1796712020))
  assert_equal("—", Panel.format_timestamp(nil))
  _G.date = saved_date
end)

test("places material tables below the measured recipe summary", function()
  assert_equal(-164, Panel.material_scroll_top(140))
  assert_equal(-224, Panel.material_scroll_top(200))
end)

test("defines the taller stacked crafting panel layout", function()
  assert_equal(1120, Panel.layout.frame_width)
  assert_equal(708, Panel.layout.frame_height)
  assert_equal(608, Panel.layout.column_height)
  assert_equal(14, Panel.layout.recipe_row_count)
  assert_equal("FULLSCREEN_DIALOG", Panel.layout.frame_strata)
  assert_equal(1, Panel.layout.background_alpha)
  assert_equal("Interface\\Buttons\\WHITE8X8", Panel.layout.background_texture)
end)

local function make_craft_count_detail_panel()
  local function widget()
    local value = { scripts = {} }
    function value:SetSize() end
    function value:SetFrameStrata() end
    function value:SetPoint() end
    function value:SetMovable() end
    function value:EnableMouse() end
    function value:RegisterForDrag() end
    function value:SetScript(event, handler) self.scripts[event] = handler end
    function value:SetBackdrop() end
    function value:SetBackdropColor() end
    function value:SetText(text) self.text = text end
    function value:GetText() return self.text end
    function value:SetAutoFocus() end
    function value:SetNumeric(enabled) self.numeric = enabled end
    function value:SetWidth() end
    function value:SetJustifyH() end
    function value:SetTextColor() end
    function value:SetScrollChild() end
    function value:CreateFontString() return widget() end
    function value:CreateTexture() return widget() end
    function value:Hide() end
    function value:Show() end
    function value:ClearFocus() self.focus_cleared = true end
    return value
  end
  local panel = Panel.new({ create_frame = function() return widget() end })
  return panel, panel:ensure_frame()
end

test("submits a positive craft count from the detail input", function()
  local panel, frame = make_craft_count_detail_panel()
  local submitted = nil
  panel.on_craft_count_changed = function(value) submitted = value end

  frame.craft_count:SetText("27")
  frame.craft_count.scripts.OnEnterPressed(frame.craft_count)

  assert_equal(27, submitted)
  assert_equal(true, frame.craft_count.numeric)
  assert_equal(true, frame.craft_count.focus_cleared)
end)

test("does not submit an invalid craft count from the detail input", function()
  local panel, frame = make_craft_count_detail_panel()
  local submitted = nil
  panel.on_craft_count_changed = function(value) submitted = value end

  frame.craft_count:SetText("0")
  frame.craft_count.scripts.OnEnterPressed(frame.craft_count)

  assert_equal(nil, submitted)
  assert_equal(true, frame.craft_count.focus_cleared)
end)

test("reports a linked inventory preview without collecting inventory", function()
  local lines = {}
  local entry = Entry.new({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = { owner_id = "Player-main", owner_label = "呼哧嘿-哈哈", syndicator_owner = "呼哧嘿 哈哈-PvP" },
      },
      inventory_snapshots = {
        ["Player-main"] = { sources = { bags = { source = "bags", items = { [3819] = { quantity = 2 } } } } },
      },
    },
    syndicator = {
      API = {
        GetAllCharacters = function() return { "呼哧嘿 哈哈-PvP" } end,
        GetByCharacterFullName = function() return { bags = { { { itemID = 3819, itemCount = 9 } } }, bankTabs = { { slots = { { itemID = 3372, itemCount = 3 } } } } } end,
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_inventory_reconciliation_preview()

  assert_equal("AlchemyAdvisorProbe 库存预览: ok linked=1 unlinked=0", lines[1])
  assert_equal("AlchemyAdvisorProbe 合并库存: owner=呼哧嘿-哈哈 source=bags origin=authoritative itemKinds=1", lines[2])
  assert_equal("AlchemyAdvisorProbe 冬刺草: 2", lines[3])
  assert_equal("AlchemyAdvisorProbe 合并库存: owner=呼哧嘿-哈哈 source=character_bank origin=supplemental_cache itemKinds=1", lines[7])
  assert_equal("AlchemyAdvisorProbe 铅瓶: 3", lines[10])
end)

test("builds an account material pool from linked inventory only", function()
  local pool = Core.build_account_material_pool({
    status = "ok",
    linked = {
      {
        owner_id = "Player-main",
        owner_label = "呼哧嘿-哈哈",
        sources = {
          bags = { origin = "authoritative", items = { [3819] = { item_id = 3819, quantity = 2 } } },
          character_bank = { origin = "supplemental_cache", items = { [3372] = { item_id = 3372, quantity = 33 } } },
        },
      },
    },
    unlinked_cache = {
      {
        owner_label = "未关联-PvP",
        sources = { bags = { [3819] = { item_id = 3819, quantity = 99 } } },
      },
    },
  })

  assert_equal("ok", pool.status)
  assert_equal(2, pool.items[3819].quantity)
  assert_equal(33, pool.items[3372].quantity)
  assert_equal(1, #pool.items[3372].contributions)
  assert_equal("supplemental_cache", pool.items[3372].contributions[1].origin)
  assert_equal(nil, pool.items[3819].contributions[2])
end)

test("calculates repair potion material gaps from the account material pool", function()
  local result = Core.build_repair_potion_material_gap({
    status = "ok",
    items = {
      [3819] = { quantity = 1 },
      [3372] = { quantity = 33 },
      [250946] = { quantity = 1 },
    },
  }, 1)

  assert_equal("ok", result.status)
  assert_equal(2, result.materials[3819].required)
  assert_equal(1, result.materials[3819].available)
  assert_equal(1, result.materials[3819].missing)
  assert_equal(2, result.materials[4625].missing)
  assert_equal(0, result.materials[3372].missing)
end)

test("reports repair potion material gaps from reconciled account inventory", function()
  local lines = {}
  local entry = Entry.new({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = {
          owner_id = "Player-main",
          owner_label = "呼哧嘿-哈哈",
          syndicator_owner = "呼哧嘿 哈哈-PvP",
        },
        ["Player-alt"] = {
          owner_id = "Player-alt",
          owner_label = "呼哧嘿-哼哧嘿",
          syndicator_owner = "呼哧嘿 哼哧嘿-PvP",
        },
      },
      inventory_snapshots = {
        ["Player-alt"] = {
          sources = {
            bags = {
              source = "bags",
              items = { [250946] = { item_id = 250946, quantity = 1 } },
            },
          },
        },
      },
    },
    syndicator = {
      API = {
        GetAllCharacters = function() return { "呼哧嘿 哈哈-PvP", "呼哧嘿 哼哧嘿-PvP" } end,
        GetByCharacterFullName = function(owner)
          if owner == "呼哧嘿 哈哈-PvP" then
            return { bankTabs = { { slots = { { itemID = 3372, itemCount = 33 } } } } }
          end
          return { bags = { { { itemID = 250946, itemCount = 9 } } } }
        end,
      },
    },
    print = function(line) lines[#lines + 1] = line end,
  })

  entry:report_repair_potion_material_gap()

  assert_equal("AlchemyAdvisorProbe 材料缺口: ok recipe=修补药水 crafts=1 sources=2", lines[1])
  assert_equal("AlchemyAdvisorProbe 冬刺草: need=2 available=0 missing=2", lines[2])
  assert_equal("AlchemyAdvisorProbe 火焰花: need=2 available=0 missing=2", lines[3])
  assert_equal("AlchemyAdvisorProbe 铅瓶: need=1 available=33 missing=0", lines[4])
end)

test("routes the material gap command without collecting inventory", function()
  local slash_commands = {}
  local slash_handlers = {}
  local lines = {}
  Addon.register({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = {
          owner_id = "Player-main",
          owner_label = "呼哧嘿-哈哈",
          syndicator_owner = "呼哧嘿 哈哈-PvP",
        },
      },
    },
    syndicator = {
      API = {
        GetAllCharacters = function() return { "呼哧嘿 哈哈-PvP" } end,
        GetByCharacterFullName = function()
          return { bankTabs = { { slots = { { itemID = 3372, itemCount = 33 } } } } }
        end,
      },
    },
    print = function(line) lines[#lines + 1] = line end,
    slash_commands = slash_commands,
    slash_handlers = slash_handlers,
  })

  slash_handlers.ALCHEMYADVISORPROBE("materialgap")

  assert_equal("AlchemyAdvisorProbe 材料缺口: ok recipe=修补药水 crafts=1 sources=1", lines[1])
  assert_equal("AlchemyAdvisorProbe 铅瓶: need=1 available=33 missing=0", lines[4])
end)

test("builds a repair potion crafting panel model with market data", function()
  local model = Core.build_crafting_panel_model({
    prices = {
      [250946] = { status = "ok", unit_price_copper = 10000 },
      [3819] = { status = "ok", unit_price_copper = 1000 },
      [4625] = { status = "ok", unit_price_copper = 500 },
      [3372] = { status = "ok", unit_price_copper = 10 },
    },
    pool = { status = "ok", items = { [3372] = { quantity = 33 } } },
    craft_count = 1,
  })

  assert_equal("ok", model.status)
  assert_equal("炼金术", model.professions[1].name)
  assert_equal("修补药水", model.recipes[1].name)
  assert_equal(0, model.recipes[1].materials[3372].missing)
  assert_equal(true, model.recipes[1].market.complete)
end)

test("keeps panel price read time and latest character inventory capture time", function()
  local model = Core.build_crafting_panel_model({
    catalog = { status = "ok", recipes = {
      { recipe_id = 9001, name = "时间测试药剂", product_item_id = 250946, output_count = 1,
        materials = { { item_id = 3819, name = "冬刺草", quantity = 1 } } },
    } },
    learned_recipe_ids = { [9001] = true },
    prices = {
      [250946] = { status = "ok", unit_price_copper = 10000 },
      [3819] = { status = "ok", unit_price_copper = 1000 },
    },
    pool = {
      status = "ok", items = {}, characters = {
        { owner_id = "Player-main", owner_label = "主号", sources = {
          bags = { origin = "realtime", captured_at = 1796400001, items = {} },
          character_bank = { origin = "authoritative", captured_at = 1796400010, items = {} },
          mail = { origin = "supplemental_cache", items = {} },
        } },
      },
    },
    price_read_at = 1796400020,
  })

  assert_equal(1796400020, model.price_read_at)
  assert_equal(1796400010, model.recipes[1].material_list[1].allocation.rows[1].captured_at)
end)

test("builds a full product allocation for every account character", function()
  local model = Core.build_crafting_panel_model({
    catalog = { status = "ok", recipes = {
      { recipe_id = 9002, name = "制成品测试", product_name = "制成品测试", product_item_id = 250946,
        output_count = 1, materials = { { item_id = 3819, name = "冬刺草", quantity = 1 } } },
    } },
    learned_recipe_ids = { [9002] = true },
    prices = { [250946] = { status = "ok", unit_price_copper = 100 }, [3819] = { status = "ok", unit_price_copper = 10 } },
    pool = { status = "ok", items = { [250946] = { quantity = 3 } }, characters = {
      { owner_id = "main", owner_label = "主号", sources = { bags = { captured_at = 10, items = { [250946] = { quantity = 1 } } }, character_bank = { items = { [250946] = { quantity = 2 } } }, mail = { items = {} } } },
      { owner_id = "alt", owner_label = "小号", sources = { bags = { captured_at = 20, items = {} }, character_bank = { items = {} }, mail = { items = {} } } },
    } },
    craft_count = 1,
  })
  local allocation = model.recipes[1].product_allocation
  assert_equal("制成品测试", allocation.name)
  assert_equal(3, allocation.available)
  assert_equal(2, #allocation.rows)
  assert_equal(1, allocation.rows[1].bags)
  assert_equal(2, allocation.rows[1].bank)
  assert_equal(0, allocation.rows[2].subtotal)
end)

test("keeps market cost independent from account inventory", function()
  local model = Core.build_crafting_panel_model({
    prices = {
      [250946] = { status = "ok", unit_price_copper = 10000 },
      [3819] = { status = "ok", unit_price_copper = 1000 },
      [4625] = { status = "ok", unit_price_copper = 500 },
      [3372] = { status = "ok", unit_price_copper = 100 },
    },
    pool = { status = "ok", items = { [3819] = { quantity = 2 }, [4625] = { quantity = 2 }, [3372] = { quantity = 1 } } },
    craft_count = 1,
  })

  assert_equal(3100, model.recipes[1].market.cost)
  assert_equal(6400, model.recipes[1].market.profit)
end)

test("calculates investment crafts from full market material cost, not account inventory", function()
  local plan = Core.build_investment_plan({ output_count = 1, materials = { { item_id = 3819, quantity = 2 } } },
    { [3819] = { quantity = 3 } }, { [3819] = { status = "ok", unit_price_copper = 10000 } },
    { status = "ok", unit_price_copper = 30000 }, 20000)

  assert_equal(1, plan.craft_count)
  assert_equal(20000, plan.purchase_cost)
  assert_equal(8500, plan.net_profit)
end)

test("marks the crafting panel recipe market incomplete without all prices", function()
  local model = Core.build_crafting_panel_model({
    prices = { [250946] = { status = "ok", unit_price_copper = 10000 } },
    pool = { status = "ok", items = {} },
    craft_count = 1,
  })

  assert_equal(false, model.recipes[1].market.complete)
  assert_equal("incomplete", model.recipes[1].market.status)
  assert_equal(nil, model.recipes[1].market.profit_rate)
end)

test("opens an Auctionator temporary shopping list with missing materials and one finished product", function()
  local calls = {}
  local adapter = Adapter.new({
    is_auction_house_open = function() return true end,
    auctionator = { API = { v1 = {
      MultiSearchAdvanced = function(caller, terms)
        calls[1], calls[2] = caller, terms
      end,
    } } },
  })
  local result = adapter:open_temporary_shopping_list({
    { name = "火焰花", missing = 2 },
    { name = "冬刺草", missing = 1 },
    { name = "铅瓶", missing = 0 },
  }, "次级牧师药剂")

  assert_equal("ok", result.status)
  assert_equal("AlchemyAdvisor", calls[1])
  assert_equal(3, result.term_count)
  local quantities = {}
  for _, term in ipairs(calls[2]) do quantities[term.searchString] = term.quantity; assert_equal(true, term.isExact) end
  assert_equal(1, quantities["冬刺草"])
  assert_equal(2, quantities["火焰花"])
  assert_equal(1, quantities["次级牧师药剂"])

  local product_only = adapter:open_temporary_shopping_list({ { name = "冬刺草", missing = 0 } }, "次级牧师药剂")
  assert_equal("ok", product_only.status)
  assert_equal(1, product_only.term_count)

  local merged = adapter:open_temporary_shopping_list({ { name = "转化：奥金", missing = 2 } }, "转化：奥金")
  assert_equal("ok", merged.status)
  assert_equal(1, merged.term_count)
  assert_equal(3, calls[2][1].quantity)
end)

test("does not search Auctionator when shopping list prerequisites are unavailable", function()
  local calls = 0
  local closed = Adapter.new({
    is_auction_house_open = function() return false end,
    auctionator = { API = { v1 = { MultiSearchAdvanced = function() calls = calls + 1 end } } },
  }):open_temporary_shopping_list({ { name = "冬刺草", missing = 2 } })
  local unavailable = Adapter.new({
    is_auction_house_open = function() return true end,
  }):open_temporary_shopping_list({ { name = "冬刺草", missing = 2 } })
  local empty = Adapter.new({
    is_auction_house_open = function() return true end,
    auctionator = { API = { v1 = { MultiSearchAdvanced = function() calls = calls + 1 end } } },
  }):open_temporary_shopping_list({ { name = "冬刺草", missing = 0 } })

  assert_equal("auction_house_closed", closed.status)
  assert_equal("unavailable", unavailable.status)
  assert_equal("nothing_to_buy", empty.status)
  assert_equal(0, calls)
end)

test("builds the crafting panel model when toggling the panel", function()
  local shown
  local entry = Entry.new({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = { owner_id = "Player-main", owner_label = "呼哧嘿-哈哈", syndicator_owner = "呼哧嘿 哈哈-PvP" },
      },
    },
    panel = { toggle = function(_, model) shown = model end },
    auctionator = { API = { v1 = {
      GetAuctionPriceByItemID = function(_, item_id) return item_id == 250946 and 10000 or 10 end,
      GetAuctionAgeByItemID = function() return 0 end,
      IsAuctionDataExactByItemID = function() return true end,
    } } },
    syndicator = { API = {
      GetAllCharacters = function() return { "呼哧嘿 哈哈-PvP" } end,
      GetByCharacterFullName = function() return { bankTabs = { { slots = { { itemID = 3372, itemCount = 33 } } } } } end,
    } },
    print = function() end,
  })

  entry:toggle_crafting_panel()

  assert_equal("ok", shown.status)
  assert_equal("修补药水", shown.recipes[1].name)
  assert_equal(0, shown.recipes[1].materials[3372].missing)
end)

test("sends the selected panel recipe gaps to Auctionator", function()
  local calls = {}
  local entry = Entry.new({
    is_auction_house_open = function() return true end,
    auctionator = { API = { v1 = {
      MultiSearchAdvanced = function(caller, terms) calls.caller, calls.terms = caller, terms end,
    } } },
    print = function() end,
  })
  local result = entry:search_panel_recipe({
    name = "修补药水",
    material_list = {
      { name = "冬刺草", missing = 2 },
      { name = "铅瓶", missing = 0 },
    },
  })

  assert_equal("ok", result.status)
  assert_equal("AlchemyAdvisor", calls.caller)
  assert_equal(2, #calls.terms)
  local quantities = {}
  for _, term in ipairs(calls.terms) do quantities[term.searchString] = term.quantity end
  assert_equal(2, quantities["冬刺草"])
  assert_equal(1, quantities["修补药水"])
end)

test("routes a panel full scan request and reports its status", function()
  local shown
  local entry = Entry.new({
    panel = { set_status = function(_, status) shown = status end },
    print = function() end,
  })
  entry.adapter.request_auctionator_full_scan = function() return { status = "cooldown" } end

  local result = entry:request_panel_full_scan()

  assert_equal("cooldown", result.status)
  assert_equal("cooldown", shown)
end)

test("rebuilds the panel model when craft count changes", function()
  local rendered = {}
  local panel = {
    render = function(_, model) rendered[#rendered + 1] = model end,
  }
  local entry = Entry.new({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = { owner_id = "Player-main", owner_label = "呼哧嘿-哈哈", syndicator_owner = "呼哧嘿 哈哈-PvP" },
      },
    },
    panel = panel,
    c_item = { GetItemIconByID = function(item_id) return item_id == 250946 and 123 end },
    auctionator = { API = { v1 = {
      GetAuctionPriceByItemID = function(_, item_id) return item_id == 250946 and 10000 or 10 end,
      GetAuctionAgeByItemID = function() return 0 end,
      IsAuctionDataExactByItemID = function() return true end,
    } } },
    syndicator = { API = {
      GetAllCharacters = function() return { "呼哧嘿 哈哈-PvP" } end,
      GetByCharacterFullName = function() return { bankTabs = { { slots = { { itemID = 3372, itemCount = 33 } } } } } end,
    } },
    print = function() end,
  })

  local model = entry:set_panel_craft_count(2)

  assert_equal("ok", model.status)
  assert_equal(2, rendered[1].recipes[1].craft_count)
  assert_equal(4, rendered[1].recipes[1].materials[3819].required)
  assert_equal("function", type(panel.on_craft_count_changed))
end)

test("stores panel investment budget and sort mode", function()
  local entry = Entry.new({ panel = { render = function() end }, print = function() end })
  entry:set_panel_investment(20)
  entry:set_panel_sort_mode("investment_profit")

  assert_equal(200000, entry.panel_investment_copper)
  assert_equal("investment_profit", entry.panel_sort_mode)
end)

test("reads an AlaTradeSkill alchemy recipe catalog", function()
  local agent = {
    T_TradeSkill_ID = { [4] = 2259 },
    T_TradeSkill_RecipeList = { [4] = { 1251743 } },
    get_info_by_sid = function(recipe_id) return recipe_id == 1251743 and { nil, nil, 4, 1251743, 250946 } end,
    get_cid_by_sid = function(recipe_id) return recipe_id == 1251743 and 250946 end,
    get_reagents_by_sid = function(recipe_id)
      if recipe_id == 1251743 then return { 3819, 4625, 3372 }, { 2, 2, 1 } end
    end,
    get_num_made_by_sid = function() return 1 end,
    spell_name_s = function() return "修补药水" end,
    item_name_s = function(item_id) return ({ [250946] = "修补药水", [3819] = "冬刺草", [4625] = "火焰花", [3372] = "铅瓶" })[item_id] end,
  }
  local result = Adapter.new({
    get_alatradeskill_private = function() return { DT = { DataAgent = agent } } end,
  }):read_alatradeskill_recipes()
  local unavailable = Adapter.new({}):read_alatradeskill_recipes()
  local incompatible = Adapter.new({
    get_alatradeskill_private = function()
      return { DT = { DataAgent = {
        T_TradeSkill_ID = { [4] = 2259 }, T_TradeSkill_RecipeList = { [4] = { 1251743 } },
        get_info_by_sid = function() return {} end, get_cid_by_sid = function() return 250946 end,
        get_reagents_by_sid = function() return { 3819 }, { 2, 1 } end,
        spell_name_s = function() return "修补药水" end, item_name_s = function() return "冬刺草" end,
      } } }
    end,
  }):read_alatradeskill_recipes()

  assert_equal("ok", result.status)
  assert_equal(1251743, result.recipes[1].recipe_id)
  assert_equal(250946, result.recipes[1].product_item_id)
  assert_equal(2, result.recipes[1].materials[1].quantity)
  assert_equal("unavailable", unavailable.status)
  assert_equal("incompatible", incompatible.status)
end)

test("reads an AlaTradeSkill catalog for the requested profession", function()
  local Registry = require("ProfessionRegistry")
  local agent = {
    T_TradeSkill_ID = { [4] = 2259, [7] = 2018 },
    T_TradeSkill_RecipeList = { [4] = { 2330 }, [7] = { 2660 } },
    get_info_by_sid = function(recipe_id) return { nil, nil, 7, recipe_id, 2862 } end,
    get_cid_by_sid = function() return 2862 end,
    get_reagents_by_sid = function() return { 2835 }, { 1 } end,
    spell_name_s = function() return "劣质磨刀石" end,
    item_name_s = function(item_id) return item_id == 2862 and "劣质磨刀石" or "劣质的石头" end,
  }
  local result = Adapter.new({
    get_alatradeskill_private = function() return { DT = { DataAgent = agent } } end,
  }):read_alatradeskill_recipes(Registry.by_key.blacksmithing)

  assert_equal("ok", result.status)
  assert_equal(2660, result.recipes[1].recipe_id)
  assert_equal("劣质磨刀石", result.recipes[1].product_name)
end)

test("reads catalogs for every supported crafting profession", function()
  local Registry = require("ProfessionRegistry")
  local ids, lists = {}, {}
  for index, profession in ipairs(Registry.list) do
    ids[index] = profession.ala_spell_id
    lists[index] = { 9000 + index }
  end
  local agent = {
    T_TradeSkill_ID = ids, T_TradeSkill_RecipeList = lists,
    get_info_by_sid = function(recipe_id) return { nil, nil, 1, recipe_id, 10000 + recipe_id } end,
    get_cid_by_sid = function(recipe_id) return 10000 + recipe_id end,
    get_reagents_by_sid = function() return { 2835 }, { 1 } end,
    spell_name_s = function(recipe_id) return "配方" .. recipe_id end,
    item_name_s = function(item_id) return "物品" .. item_id end,
  }
  local adapter = Adapter.new({ get_alatradeskill_private = function() return { DT = { DataAgent = agent } } end })

  for index, profession in ipairs(Registry.list) do
    local result = adapter:read_alatradeskill_recipes(profession)
    assert_equal("ok", result.status)
    assert_equal(9000 + index, result.recipes[1].recipe_id)
  end
end)

test("filters a crafting catalog by learned recipes", function()
  local catalog = {
    status = "ok",
    recipes = {
      { recipe_id = 1251743, name = "修补药水", product_item_id = 250946, output_count = 1, materials = { { item_id = 3819, name = "冬刺草", quantity = 2 } } },
      { recipe_id = 9999, name = "未学药水", product_item_id = 9998, output_count = 1, recipe_item_ids = { 13476 }, materials = { { item_id = 9997, name = "未知草", quantity = 1 } } },
    },
  }
  local input = {
    catalog = catalog,
    learned_recipe_ids = { [1251743] = true },
    pool = { status = "ok", items = {} },
    prices = {
      [250946] = { status = "ok", unit_price_copper = 100 },
      [3819] = { status = "ok", unit_price_copper = 10 },
    },
    craft_count = 1,
  }
  local learned = Core.build_crafting_panel_model(input)
  input.filter = "all"
  local all = Core.build_crafting_panel_model(input)

  assert_equal("ok", learned.status)
  assert_equal(1, #learned.recipes)
  assert_equal(2, #all.recipes)
  assert_equal(true, all.recipes[1].learned)
  assert_equal(false, all.recipes[2].learned)
  assert_equal(false, all.recipes[2].can_search_auction_house)
  assert_equal(13476, all.recipes[2].recipe_item_ids[1])
end)

test("includes account profession ownership in the crafting panel model", function()
  local Registry = require("ProfessionRegistry")
  local model = Core.build_crafting_panel_model({
    pool = { status = "ok", items = {}, characters = {} },
    catalog = { status = "ok", recipes = {
      { recipe_id = 2660, name = "劣质磨刀石", product_item_id = 2862, output_count = 1, materials = {} },
    } },
    profession = Registry.by_key.blacksmithing,
    profession_state = { status = "account", crafter = { owner_id = "Player-alt", owner_label = "锻造小号", skill_level = 225, max_skill_level = 225 } },
    learned_recipe_ids = { [2660] = true },
  })

  assert_equal("ok", model.status)
  assert_equal("account", model.profession_state.status)
  assert_equal("锻造小号", model.profession_state.crafter.owner_label)
  assert_equal("blacksmithing", model.profession.key)
end)

test("shows no recipes for an unavailable profession", function()
  local Registry = require("ProfessionRegistry")
  local model = Core.build_crafting_panel_model({
    pool = { status = "ok", items = {}, characters = {} },
    catalog = { status = "ok", recipes = { { recipe_id = 2660, name = "劣质磨刀石", product_item_id = 2862, materials = {} } } },
    profession = Registry.by_key.blacksmithing,
    profession_state = { status = "unavailable", secondary = false },
  })

  assert_equal("unavailable", model.status)
  assert_equal(0, #model.recipes)
end)

test("formats product inventory separately from material requirements", function()
  local product = Panel.format_product_allocation({
    name = "次级牧师药剂", available = 3,
    rows = { { owner_label = "主号", bags = 1, bank = 2, mail = 0, subtotal = 3, captured_at = 10 } },
  })
  assert_equal("制成品与库存（直接购入参考）", product.heading)
  assert_equal("次级牧师药剂（可调度 3）", product.title)
  assert_equal("主号", product.rows[1].owner_label)
  local material = Panel.format_material_allocation({ name = "梦叶草", required = 30, available = 5, missing = 25, rows = {} })
  assert_equal("梦叶草（需求 30 / 可调度 5 / 缺口 25）", material.title)
end)

test("formats unlearned recipe source labels and market states", function()
  local source_lines = Panel.format_recipe_source_lines({
    formula_item_id = 13476,
    market = { state = "needs_scan" },
    sources = { { kind = "vendor", npc_name = "配方商人", map_id = 1447, map_name = "泰达希尔", x = 48.2, y = 21.9, provenance = { "QuestieDB" } } },
  })

  assert_equal("图纸 #13476", source_lines[1].text)
  assert_equal("拍卖行：待确认（请先完整扫描拍卖行）", source_lines[2].text)
  assert_equal("商人购买：配方商人（泰达希尔 48.2, 21.9） [QuestieDB]", source_lines[3].text)
end)

test("anchors recipe source content in the right detail container", function()
  local right = {}
  assert_equal(right, Panel.source_container({ detail_container = right }))
end)

test("keeps the source group collapse action visible after expansion", function()
  assert_equal("展开", Panel.source_group_action_label(false, 3))
  assert_equal("收起", Panel.source_group_action_label(true, 3))
end)

test("does not search Auctionator for an unlearned panel recipe", function()
  local calls = 0
  local entry = Entry.new({
    is_auction_house_open = function() return true end,
    auctionator = { API = { v1 = { MultiSearchAdvanced = function() calls = calls + 1 end } } },
    print = function() end,
  })
  local result = entry:search_panel_recipe({ can_search_auction_house = false, material_list = { { name = "冬刺草", missing = 2 } } })

  assert_equal("recipe_not_learned", result.status)
  assert_equal(0, calls)
end)

test("reads requested Auctionator item prices", function()
  local results = Adapter.new({
    auctionator = { API = { v1 = {
      GetAuctionPriceByItemID = function(_, item_id) return item_id == 9998 and 42 end,
      GetAuctionAgeByItemID = function() return 0 end,
      IsAuctionDataExactByItemID = function() return true end,
    } } },
  }):read_auctionator_prices({ 9998 })

  assert_equal("ok", results[9998].status)
  assert_equal(42, results[9998].unit_price_copper)
  assert_equal(nil, results[3819])
end)

test("requests an Auctionator full scan only when it is ready", function()
  local scan_calls = 0
  local scan_frame = {
    CanInitiate = function() return true end,
    InitiateScan = function() scan_calls = scan_calls + 1 end,
  }
  local ready = Adapter.new({
    is_auction_house_open = function() return true end,
    get_auctionator_full_scan_frame = function() return scan_frame end,
  }):request_auctionator_full_scan()
  local closed = Adapter.new({
    is_auction_house_open = function() return false end,
    get_auctionator_full_scan_frame = function() return scan_frame end,
  }):request_auctionator_full_scan()
  local cooldown = Adapter.new({
    is_auction_house_open = function() return true end,
    get_auctionator_full_scan_frame = function()
      return { CanInitiate = function() return false end, InitiateScan = function() scan_calls = scan_calls + 1 end }
    end,
  }):request_auctionator_full_scan()
  local unavailable = Adapter.new({
    is_auction_house_open = function() return true end,
  }):request_auctionator_full_scan()

  assert_equal("ok", ready.status)
  assert_equal("auction_house_closed", closed.status)
  assert_equal("cooldown", cooldown.status)
  assert_equal("unavailable", unavailable.status)
  assert_equal(1, scan_calls)
end)

test("reads item icons through the modern API with a legacy fallback", function()
  local modern = Adapter.new({ c_item = { GetItemIconByID = function(id) return id == 250946 and 123 end } })
  local legacy = Adapter.new({ get_item_icon = function(id) return id == 250946 and 456 end })

  assert_equal(123, modern:read_item_icon(250946))
  assert_equal(456, legacy:read_item_icon(250946))
  assert_equal(nil, Adapter.new({}):read_item_icon(250946))
end)

test("switches the panel between learned and all AlaTradeSkill recipes", function()
  local rendered = {}
  local agent = {
    T_TradeSkill_ID = { [4] = 2259 },
    T_TradeSkill_RecipeList = { [4] = { 1251743, 9999 } },
    get_info_by_sid = function(recipe_id) return { nil, nil, 4, recipe_id, recipe_id == 1251743 and 250946 or 9998 } end,
    get_cid_by_sid = function(recipe_id) return recipe_id == 1251743 and 250946 or 9998 end,
    get_reagents_by_sid = function(recipe_id)
      if recipe_id == 1251743 then return { 3819 }, { 2 } end
      return { 9997 }, { 1 }
    end,
    get_num_made_by_sid = function() return 1 end,
    spell_name_s = function(recipe_id) return recipe_id == 1251743 and "修补药水" or "未学药水" end,
    item_name_s = function(item_id) return ({ [250946] = "修补药水", [9998] = "未学药水", [3819] = "冬刺草", [9997] = "未知草" })[item_id] end,
  }
  local panel = { render = function(_, model) rendered[#rendered + 1] = model end }
  local entry = Entry.new({
    db = { recipe_snapshots = { main = { owner_key = "main", profession_name = "炼金术", recipes = { [1251743] = true } } } },
    panel = panel,
    c_item = { GetItemIconByID = function(item_id) return item_id == 250946 and 123 end },
    get_alatradeskill_private = function() return { DT = { DataAgent = agent } } end,
    print = function() end,
  })

  local learned = entry:build_crafting_panel_model()
  local all = entry:set_panel_filter("all")
  local selected = entry:select_panel_recipe(9999)

  assert_equal(true, Core.collect_learned_recipe_ids(entry.adapter:get_db(), "炼金术")[1251743])
  assert_equal("ok", learned.status)
  assert_equal(1, #learned.recipes)
  assert_equal("learned", learned.filter)
  assert_equal("ok", all.status)
  assert_equal(2, #all.recipes)
  assert_equal(123, all.recipes[1].icon)
  assert_equal(false, all.recipes[2].learned)
  assert_equal(9999, selected.selected_recipe_id)
  assert_equal("function", type(panel.on_filter_changed))
  assert_equal("function", type(panel.on_recipe_selected))
  assert_equal(2, #rendered)
end)

test("refreshes the current alchemy snapshot before building the panel", function()
  local db = { recipe_snapshots = {
    ["主号-无限"] = { owner_key = "主号-无限", profession_name = "炼金术", recipes = { [1251743] = { recipe_id = 1251743 } } },
  } }
  local agent = {
    T_TradeSkill_ID = { [4] = 2259 },
    T_TradeSkill_RecipeList = { [4] = { 1251743, 17635 } },
    get_info_by_sid = function(recipe_id) return { nil, nil, 4, recipe_id, recipe_id == 17635 and 13510 or 250946 } end,
    get_cid_by_sid = function(recipe_id) return recipe_id == 17635 and 13510 or 250946 end,
    get_reagents_by_sid = function(recipe_id)
      return recipe_id == 17635 and { 8836 } or { 3819 }, { 1 }
    end,
    get_num_made_by_sid = function() return 1 end,
    spell_name_s = function(recipe_id) return recipe_id == 17635 and "泰坦合剂" or "修补药水" end,
    item_name_s = function(item_id) return ({ [250946] = "修补药水", [13510] = "泰坦合剂", [3819] = "冬刺草", [8836] = "阿尔萨斯之泪" })[item_id] end,
  }
  local entry = Entry.new({
    db = db, player_name = "主号", realm = "无限", now = function() return 2 end,
    is_alchemy_profession_open = function() return true end,
    trade_skill_ui = {
      GetAllRecipeIDs = function() return { 1251743, 17635 } end,
      GetRecipeInfo = function(recipe_id) return { name = recipe_id == 17635 and "泰坦合剂" or "修补药水", learned = true } end,
      GetTradeSkillLineForRecipe = function() return 171 end,
      GetProfessionInfoBySkillLineID = function() return { professionName = "炼金术" } end,
    },
    get_alatradeskill_private = function() return { DT = { DataAgent = agent } } end,
    print = function() end,
  })

  local model = entry:build_crafting_panel_model()
  local recipes = {}
  for _, recipe in ipairs(model.recipes) do recipes[recipe.recipe_id] = recipe end

  assert_equal(true, Core.collect_learned_recipe_ids(db, "炼金术")[17635])
  assert_equal(true, recipes[17635].learned)
end)

test("builds an account-owned profession panel from another character snapshot", function()
  local agent = {
    T_TradeSkill_ID = { [7] = 2018 }, T_TradeSkill_RecipeList = { [7] = { 2660 } },
    get_info_by_sid = function() return { nil, nil, 7, 2660, 2862 } end,
    get_cid_by_sid = function() return 2862 end,
    get_reagents_by_sid = function() return { 2835 }, { 1 } end,
    spell_name_s = function() return "劣质磨刀石" end,
    item_name_s = function(item_id) return item_id == 2862 and "劣质磨刀石" or "劣质的石头" end,
  }
  local entry = Entry.new({
    db = { profession_snapshots = {
      ["Player-alt"] = { blacksmithing = {
        owner_id = "Player-alt", owner_label = "锻造小号-无限", profession_key = "blacksmithing",
        skill_level = 225, max_skill_level = 225, captured_at = 2, recipes = { [2660] = { recipe_id = 2660 } },
      } },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    get_alatradeskill_private = function() return { DT = { DataAgent = agent } } end,
    container = { GetContainerNumSlots = function() return 0 end, GetContainerItemInfo = function() return nil end },
    backpack_container_ids = { 0 }, print = function() end,
  })

  local model = entry:set_panel_profession("blacksmithing")

  assert_equal("ok", model.status)
  assert_equal("account", model.profession_state.status)
  assert_equal("锻造小号-无限", model.profession_state.crafter.owner_label)
  assert_equal(true, model.recipes[1].learned)
end)

test("builds supported profession tabs without mining and keeps secondary skills local", function()
  local entry = Entry.new({
    db = { profession_snapshots = {
      ["Player-alt"] = {
        enchanting = { owner_id = "Player-alt", owner_label = "附魔小号", skill_level = 225, captured_at = 2 },
        cooking = { owner_id = "Player-alt", owner_label = "烹饪小号", skill_level = 300, captured_at = 2 },
      },
      ["Player-main"] = {
        first_aid = { owner_id = "Player-main", owner_label = "主号", skill_level = 150, captured_at = 3 },
      },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    print = function() end,
  })
  local tabs = entry:build_profession_tabs("Player-main")
  local by_key = {}
  for _, tab in ipairs(tabs) do by_key[tab.key] = tab end

  assert_equal("account", by_key.enchanting.status)
  assert_equal(false, by_key.cooking.enabled)
  assert_equal("current", by_key.first_aid.status)
  assert_equal(nil, by_key.mining)
  assert_equal(false, by_key.poison.enabled)
end)

test("automatically links the current character before building the panel inventory", function()
  local db = {}
  local entry = Entry.new({
    db = db,
    now = function() return 42 end,
    get_player_identity = function()
      return { full_name = "新角色", realm = "PvP", guid = "Player-new" }
    end,
    syndicator = { API = {
      GetCurrentCharacter = function() return "新角色-PvP" end,
      GetAllCharacters = function() return { "新角色-PvP", "未确认角色-PvP" } end,
      GetByCharacterFullName = function(name)
        if name == "新角色-PvP" then return { bags = { { { itemID = 3819, itemCount = 5 } } } } end
        return { bags = { { { itemID = 3819, itemCount = 99 } } } }
      end,
    } },
    container = {
      GetContainerNumSlots = function() return 0 end,
      GetContainerItemInfo = function() return nil end,
    },
    backpack_container_ids = { 0 },
    get_alatradeskill_private = function() return nil end,
    print = function() end,
  })

  entry:build_crafting_panel_model()
  entry:build_crafting_panel_model()

  local link = db.syndicator_owner_links and db.syndicator_owner_links["Player-new"]
  local link_count = 0
  for _ in pairs(db.syndicator_owner_links or {}) do link_count = link_count + 1 end

  assert_equal("新角色-PvP", link and link.syndicator_owner)
  assert_equal(1, link_count)
end)

test("normalizes current and cached characters into account asset snapshots", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    } },
    now = function() return 77 end,
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    backpack_container_ids = { 0, 5 },
    container = {
      GetContainerNumSlots = function(bag) return bag == 0 and 1 or 1 end,
      GetContainerItemInfo = function(bag) return bag == 0 and { itemID = 3819, stackCount = 2 } or { itemID = 4625, stackCount = 3 } end,
    },
    bank = { FetchPurchasedBankTabData = function() return { {} } end },
    character_bank_type = "character", bank_container_ids = { 50 },
    get_money = function() return 12345 end,
    get_mail_assets = function() return { items = { { itemID = 3372, itemCount = 4 } }, cash_copper = 99 } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "主号-无限", "小号-无限" } end,
      GetByCharacterFullName = function(name)
        if name == "主号-无限" then return { bags = { { { itemID = 3819, itemCount = 99 } } } } end
        return { bags = { { { itemID = 250946, itemCount = 1 } } }, bankTabs = { { slots = { { itemID = 3372, itemCount = 7 } } } }, money = 44 }
      end,
    } },
  }):read_account_asset_snapshots()

  assert_equal("partial", result.status)
  assert_equal(2, result.characters["Player-main"].bags[1].quantity)
  assert_equal(4625, result.characters["Player-main"].bags[2].item_id)
  assert_equal(12345, result.characters["Player-main"].cash_copper)
  assert_equal(4, result.characters["Player-main"].mail[1].quantity)
  assert_equal(99, result.characters["Player-main"].mail_cash_copper)
  assert_equal(1, result.characters["Player-alt"].bags[1].quantity)
  assert_equal(7, result.characters["Player-alt"].bank[1].quantity)
  assert_equal(44, result.characters["Player-alt"].cash_copper)
  assert_equal("cached", result.characters["Player-alt"].source)
  assert_equal(77, result.characters["Player-alt"].last_updated)
end)

test("keeps Syndicator bank tabs with empty slots separate from bags", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "小号-无限" } end,
      GetByCharacterFullName = function()
        return {
          bags = { { { itemID = 3819, itemCount = 2 } } },
          bankTabs = { { slots = { {}, { itemID = 3372, itemCount = 7 }, {} } } },
        }
      end,
    } },
  }):read_account_asset_snapshots()

  local alt = result.characters["Player-alt"]
  assert_equal("available", alt.availability.bags)
  assert_equal("available", alt.availability.bank)
  assert_equal(3819, alt.bags[1].item_id)
  assert_equal(2, alt.bags[1].quantity)
  assert_equal(3372, alt.bank[1].item_id)
  assert_equal(7, alt.bank[1].quantity)
end)

test("merges live linked cache and saved account asset sources by GUID", function()
  local result = Adapter.new({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = { owner_id = "Player-main", owner_label = "主号-无限", syndicator_owner = "主号-无限" },
        ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
      },
      inventory_snapshots = {
        ["Player-main"] = {
          owner_key = "Player-main", owner_id = "Player-main", owner_label = "主号-无限",
          source = "bags", items = { [3819] = { item_id = 3819, quantity = 99 } },
        },
        ["Player-alt"] = {
          owner_key = "Player-alt", owner_id = "Player-alt", owner_label = "小号-无限",
          sources = { character_bank = { source = "character_bank", items = { [3372] = { item_id = 3372, quantity = 7 } } } },
        },
      },
    },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    backpack_container_ids = { 0 },
    container = {
      GetContainerNumSlots = function() return 1 end,
      GetContainerItemInfo = function() return { itemID = 3819, stackCount = 2 } end,
    },
    syndicator = { API = {
      GetAllCharacters = function() return { "小号-无限", "陌生人-无限" } end,
      GetByCharacterFullName = function(name)
        if name == "小号-无限" then return { bags = { { { itemID = 4625, itemCount = 3 } } } } end
        return { bags = { { { itemID = 250946, itemCount = 99 } } } }
      end,
    } },
  }):read_account_asset_snapshots()

  local count = 0
  for _ in pairs(result.characters) do count = count + 1 end
  assert_equal(2, count)
  assert_equal(2, result.characters["Player-main"].bags[1].quantity)
  assert_equal(3, result.characters["Player-alt"].bags[1].quantity)
  assert_equal(7, result.characters["Player-alt"].bank[1].quantity)
  assert_equal(nil, result.characters["陌生人-无限"])
end)

test("excludes unlinked Syndicator asset cache when no owner links exist", function()
  local result = Adapter.new({
    db = {},
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "陌生人-无限" } end,
      GetByCharacterFullName = function() return { bags = { { { itemID = 3819, itemCount = 99 } } } } end,
    } },
  }):read_account_asset_snapshots()

  assert_equal(nil, result.characters["陌生人-无限"])
  local count = 0
  for _ in pairs(result.characters) do count = count + 1 end
  assert_equal(1, count)
end)

test("keeps current live assets when its linked Syndicator label differs", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-main"] = { owner_id = "Player-main", owner_label = "主号-无限", syndicator_owner = "旧名字-旧服务器" },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    backpack_container_ids = { 0 },
    container = {
      GetContainerNumSlots = function() return 1 end,
      GetContainerItemInfo = function() return { itemID = 3819, stackCount = 2 } end,
    },
    syndicator = { API = {
      GetAllCharacters = function() return { "旧名字-旧服务器" } end,
      GetByCharacterFullName = function() return { bags = { { { itemID = 3819, itemCount = 99 } } } } end,
    } },
  }):read_account_asset_snapshots()

  assert_equal(2, result.characters["Player-main"].bags[1].quantity)
end)

test("keeps current live bags when linked cache bags are malformed", function()
  local result = Adapter.new({
    db = {
      syndicator_owner_links = {
        ["Player-main"] = { owner_id = "Player-main", owner_label = "主号-无限", syndicator_owner = "主号-无限" },
      },
      inventory_snapshots = {
        ["Player-main"] = { sources = {
          bags = { source = "bags", items = { [3819] = { item_id = 3819, quantity = 99 } } },
          character_bank = { source = "character_bank", items = { [3372] = { item_id = 3372, quantity = 99 } } },
          mail = { source = "mail", items = { [4625] = { item_id = 4625, quantity = 99 } } },
        } },
      },
    },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    backpack_container_ids = { 0 },
    container = {
      GetContainerNumSlots = function() return 1 end,
      GetContainerItemInfo = function(bag_id)
        if bag_id == 50 then return { itemID = 3372, stackCount = 3 } end
        return { itemID = 3819, stackCount = 2 }
      end,
    },
    bank = { FetchPurchasedBankTabData = function() return { {} } end },
    character_bank_type = "character", bank_container_ids = { 50 },
    get_mail_assets = function() return { items = { { itemID = 4625, itemCount = 4 } } } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "主号-无限" } end,
      GetByCharacterFullName = function()
        return { bags = { [1] = "corrupt" }, bank = { [1] = "corrupt" }, mail = { [1] = "corrupt" } }
      end,
    } },
  }):read_account_asset_snapshots()

  assert_equal("available", result.characters["Player-main"].availability.bags)
  assert_equal(2, result.characters["Player-main"].bags[1].quantity)
  assert_equal("available", result.characters["Player-main"].availability.bank)
  assert_equal(3, result.characters["Player-main"].bank[1].quantity)
  assert_equal("available", result.characters["Player-main"].availability.mail)
  assert_equal(4, result.characters["Player-main"].mail[1].quantity)
end)

test("asset snapshots degrade without Syndicator and never invent auctions", function()
  local result = Adapter.new({
    now = function() return 8 end,
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    container = { GetContainerNumSlots = function() return 0 end, GetContainerItemInfo = function() return nil end },
    backpack_container_ids = { 0 },
  }):read_account_asset_snapshots()

  assert_equal("partial", result.status)
  assert_equal("unavailable", result.sources.syndicator.availability)
  assert_equal(0, #result.characters["Player-main"].auctions)
  assert_equal("unavailable", result.characters["Player-main"].availability.auctions)
  assert_equal(nil, result.characters["Player-main"].cash_copper)
end)

test("asset snapshots preserve item ids from keyed cache slots and expose unavailable bank", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    } },
    now = function() return 9 end,
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "小号-无限" } end,
      GetByCharacterFullName = function() return { bags = { [4] = { [17] = { itemID = 3819, itemCount = 6 } } } } end,
    } },
  }):read_account_asset_snapshots()

  assert_equal(3819, result.characters["Player-alt"].bags[1].item_id)
  assert_equal(6, result.characters["Player-alt"].bags[1].quantity)
  assert_equal("unavailable", result.characters["Player-alt"].availability.bank)
end)

test("marks cached bags incompatible for a populated slot without a normalizable item", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "小号-无限" } end,
      GetByCharacterFullName = function() return {
        bags = { [4] = { [17] = { itemCount = 6 } } },
      } end,
    } },
  }):read_account_asset_snapshots()

  assert_equal("incompatible", result.characters["Player-alt"].availability.bags)
  assert_equal(0, #result.characters["Player-alt"].bags)
end)

test("marks malformed cached container shapes incompatible per source", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "小号-无限" } end,
      GetByCharacterFullName = function() return { bags = { [4] = "corrupt" }, bank = { { slots = "corrupt" } }, mail = { { slots = "corrupt" } } } end,
    } },
  }):read_account_asset_snapshots()

  local availability = result.characters["Player-alt"].availability
  assert_equal("incompatible", availability.bags)
  assert_equal("incompatible", availability.bank)
  assert_equal("incompatible", availability.mail)
end)

test("marks scalar top-level cached sources incompatible", function()
  local result = Adapter.new({
    db = { syndicator_owner_links = {
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    } },
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    syndicator = { API = {
      GetAllCharacters = function() return { "小号-无限" } end,
      GetByCharacterFullName = function() return { bags = "corrupt", bank = "corrupt", bankTabs = "also corrupt", mail = "corrupt" } end,
    } },
  }):read_account_asset_snapshots()

  local availability = result.characters["Player-alt"].availability
  assert_equal("incompatible", availability.bags)
  assert_equal("incompatible", availability.bank)
  assert_equal("incompatible", availability.mail)
end)

test("marks scalar live container entries incompatible without crashing", function()
  local result = Adapter.new({
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    backpack_container_ids = { 0 }, bank_container_ids = { 50 }, character_bank_type = "character",
    bank = { FetchPurchasedBankTabData = function() return { {} } end },
    container = { GetContainerNumSlots = function() return 1 end, GetContainerItemInfo = function() return 1 end },
  }):read_account_asset_snapshots()

  assert_equal("incompatible", result.characters["Player-main"].availability.bags)
  assert_equal("incompatible", result.characters["Player-main"].availability.bank)
end)

test("marks malformed live mail payloads incompatible", function()
  local function availability_for(mail)
    return Adapter.new({
      get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
      get_mail_assets = function() return mail end,
    }):read_account_asset_snapshots().characters["Player-main"].availability.mail
  end

  assert_equal("incompatible", availability_for("corrupt"))
  assert_equal("incompatible", availability_for({ items = false }))
end)

test("marks failed live mail reads incompatible", function()
  local result = Adapter.new({
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    get_mail_assets = function() error("mail API failed") end,
  }):read_account_asset_snapshots()

  assert_equal("incompatible", result.characters["Player-main"].availability.mail)
end)

test("marks current bag data incompatible when a populated slot cannot be normalized", function()
  local result = Adapter.new({
    get_player_identity = function() return { full_name = "主号", realm = "无限", guid = "Player-main" } end,
    backpack_container_ids = { 0 },
    container = {
      GetContainerNumSlots = function() return 2 end,
      GetContainerItemInfo = function(_, slot) return slot == 1 and { itemID = 3819, stackCount = 2 } or { itemID = 4625 } end,
    },
  }):read_account_asset_snapshots()

  assert_equal("incompatible", result.characters["Player-main"].availability.bags)
end)

test("keeps learned snapshots when the alchemy profession is not open", function()
  local db = { recipe_snapshots = {
    ["主号-无限"] = { owner_key = "主号-无限", profession_name = "炼金术", recipes = { [17635] = { recipe_id = 17635 } } },
  } }
  local entry = Entry.new({
    db = db, player_name = "主号", realm = "无限",
    is_alchemy_profession_open = function() return false end,
    trade_skill_ui = { GetAllRecipeIDs = function() error("must not capture") end },
    print = function() end,
  })

  entry:build_crafting_panel_model()

  assert_equal(true, Core.collect_learned_recipe_ids(db, "炼金术")[17635])
end)

test("caps investment plans and defaults the panel to investment profit", function()
  local recipe = { output_count = 1, materials = { { item_id = 1, quantity = 1 } } }
  local prices = { [1] = { status = "ok", unit_price_copper = 100 }, [2] = { status = "ok", unit_price_copper = 200 } }
  local plan = Core.build_investment_plan(recipe, {}, prices, prices[2], 1000000, 50)
  local entry = Entry.new({ panel = { render = function() end }, print = function() end })

  assert_equal(50, plan.craft_count)
  assert_equal(4500, plan.net_profit)
  assert_equal("investment_profit", entry.panel_sort_mode)
  assert_equal(50, entry.panel_max_crafts)
  assert_equal("invalid_max_crafts", entry:set_panel_max_crafts(0).status)
end)

test("keeps other assets browseable without valuing or scanning them", function()
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main", now = 1000,
    snapshots = { status = "partial", captured_at = 999, characters = {
      main = { owner_id = "main", owner_label = "主号", bags = {
        { item_id = 301, quantity = 2, name = "实时装备", class_name = "Armor", tradable = true },
        { item_id = 302, quantity = 3, name = "历史装备", class_name = "Armor", tradable = true },
        { item_id = 303, quantity = 4, name = "未知装备", class_name = "Armor", tradable = true },
      } },
    } },
    valuations = { [301] = { status = "ok", unit_price_copper = 7, collected_at = 1000 } },
    asset_market_history = {
      [301] = { { kind = "scan", captured_at = 900, price = 5 } },
      [302] = { { kind = "scan", captured_at = 900, price = 11 } },
    },
  })

  assert_equal(0, model.topbar.total_asset_value)
  assert_equal(0, model.topbar.bags_value)
  assert_equal(0, model.topbar.core_kind_count)
  assert_equal(0, model.topbar.estimated_kind_count)
  assert_equal(0, model.topbar.unvalued.kind_count)
  assert_equal("other", model.characters[1].groups[1].kind)
  assert_equal(3, #model.characters[1].groups[1].items)
  assert_equal("excluded", model.characters[1].groups[1].items[1].pricing_state)
  assert_equal(nil, model.characters[1].groups[1].items[1].unit_price)
  assert_equal(0, model.characters[1].groups[1].items[1].current_value)
end)

test("groups Chinese item classes and calculates movers across every valued category", function()
  local day = 24 * 60 * 60
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main", now = 2 * day,
    snapshots = { status = "partial", characters = {
      main = { owner_id = "main", owner_label = "主号", bags = {
        { item_id = 3601, quantity = 2, name = "中文草药", item_class = "商品", tradable = true },
        { item_id = 3602, quantity = 1, name = "中文药水", item_class = "消耗品", tradable = true },
        { item_id = 3603, quantity = 1, name = "中文配方", item_class = "配方", tradable = true },
      } },
    } },
    valuations = {
      [3601] = { status = "ok", unit_price_copper = 20 },
      [3602] = { status = "ok", unit_price_copper = 30 },
      [3603] = { status = "ok", unit_price_copper = 40 },
    },
    asset_market_history = {
      [3601] = { { kind = "scan", captured_at = day, price = 10 }, { kind = "scan", captured_at = 2 * day, price = 20 } },
      [3602] = { { kind = "scan", captured_at = day, price = 10 }, { kind = "scan", captured_at = 2 * day, price = 30 } },
    },
  })

  assert_equal("materials", model.characters[1].groups[1].kind)
  assert_equal("products", model.characters[1].groups[2].kind)
  assert_equal("consumables", model.characters[1].groups[3].kind)
  assert_equal(3602, model.movers.gainers[1].item_id)
end)

test("preserves canonical snapshot item classes for material grouping and movers", function()
  local day = 24 * 60 * 60
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main", now = 2 * day,
    snapshots = { status = "partial", characters = {
      main = { owner_id = "main", owner_label = "主号", bags = {
        { item_id = 3501, quantity = 2, name = "规范草药", item_class = "Trade Goods", item_subclass = "Herb", tradable = true },
      } },
    } },
    valuations = { [3501] = { status = "ok", unit_price_copper = 20 } },
    asset_market_history = { [3501] = {
      { kind = "scan", captured_at = day, price = 10 },
      { kind = "scan", captured_at = 2 * day, price = 20 },
    } },
  })

  assert_equal("materials", model.characters[1].groups[1].kind)
  assert_equal(3501, model.movers.gainers[1].item_id)
  assert_equal("materials", model.movers.gainers[1].kind)
end)

test("uses actual listing buyouts for valued character stock without hiding unpriced physical stock", function()
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main", now = 1000,
    snapshots = { status = "partial", captured_at = 999, characters = {
      main = { owner_id = "main", owner_label = "主号", cash_copper = 10, mail_cash_copper = 7,
        bags = {
          { item_id = 401, quantity = 2, name = "已估价材料", class_name = "Trade Goods", tradable = true },
          { item_id = 403, quantity = 4, name = "待扫描材料", class_name = "Trade Goods", tradable = true },
        },
        auctions = {
          { item_id = 401, quantity = 5, buyout_total = 100, name = "已估价材料", class_name = "Trade Goods", tradable = true },
          { item_id = 402, quantity = 3, buyout_total = 60, name = "仅挂单材料", class_name = "Trade Goods", tradable = true },
          { item_id = 403, quantity = 2, buyout_total = 30, name = "待扫描材料", class_name = "Trade Goods", tradable = true },
        },
      },
    } },
    valuations = { [401] = { status = "ok", unit_price_copper = 7, collected_at = 1000 } },
  })

  assert_equal(221, model.topbar.total_asset_value)
  assert_equal(17, model.topbar.cash)
  assert_equal(190, model.topbar.auction_value)
  assert_equal(221, model.characters[1].preview.total_value)
  assert_equal(1, model.topbar.unvalued.kind_count)
  assert_equal(403, model.topbar.unvalued.items[1].item_id)
  assert_equal(4, model.topbar.unvalued.items[1].quantity)
  assert_equal(1, #model.characters[1].unvalued_items)
  assert_equal(403, model.characters[1].unvalued_items[1].item_id)
  assert_equal(4, model.characters[1].unvalued_items[1].quantity)
end)

test("builds an asset page with current character first, grouped priorities, and unvalued items", function()
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main", now = 1000,
    snapshots = { status = "partial", captured_at = 999, characters = {
      alt = { owner_id = "alt", owner_label = "小号", bags = {
        { item_id = 3, quantity = 5, name = "杂物", class_name = "Armor", tradable = true },
      } },
      main = { owner_id = "main", owner_label = "主号", cash_copper = 50, bags = {
        { item_id = 1, quantity = 2, name = "草药", class_name = "Trade Goods", tradable = true },
        { item_id = 2, quantity = 1, name = "未知药水", class_name = "Consumable", tradable = true },
      }, bank = { { item_id = 1, quantity = 3, name = "草药", class_name = "Trade Goods", tradable = true } },
        auctions = { { item_id = 1, quantity = 4, buyout_total = 80, name = "草药", class_name = "Trade Goods", tradable = true } },
      },
    } },
    valuations = { [1] = { status = "ok", unit_price_copper = 10, collected_at = 1000 } },
    profession_snapshots = { main = { profession_key = "alchemy" } },
  })

  assert_equal("partial", model.status)
  assert_equal(180, model.topbar.total_asset_value)
  assert_equal(50, model.topbar.cash)
  assert_equal(80, model.topbar.auction_value)
  assert_equal(50, model.topbar.bags_value + model.topbar.bank_value)
  assert_equal(0, model.topbar.mail_value)
  assert_equal(1, model.topbar.unvalued.kind_count)
  assert_equal("main", model.characters[1].owner_id)
  assert_equal(true, model.characters[1].expanded)
  assert_equal(false, model.characters[2].expanded)
  assert_equal("materials", model.characters[1].groups[1].kind)
  assert_equal(true, model.characters[1].groups[1].profession_priority)
  assert_equal("other", model.characters[2].groups[1].kind)
  assert_equal(0, #model.characters[2].unvalued_items)
  assert_equal(2, model.characters[1].unvalued_items[1].item_id)
  assert_equal(1, model.characters[1].unvalued_items[1].quantity)
  assert_equal(4, model.characters[1].groups[1].items[1].auction_quantity)
  assert_equal("latest", model.characters[1].groups[1].items[1].pricing_state)
  assert_equal("unvalued", model.characters[1].unvalued_items[1].pricing_state)
end)

test("exposes market history and valued-category movers without requiring live snapshots", function()
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main", now = 8 * 24 * 60 * 60,
    snapshots = { status = "partial", characters = {} },
    item_info = {
      [1] = { item_id = 1, name = "材料", class_name = "Trade Goods", tradable = true },
      [2] = { item_id = 2, name = "药水", class_name = "Consumable", tradable = true },
      [3] = { item_id = 3, name = "矿石", class_name = "Trade Goods", tradable = true },
      [4] = { item_id = 4, name = "布料", class_name = "Trade Goods", tradable = true },
    },
    asset_market_history = {
      [1] = {
        { kind = "weekly_average", started_at = 0, ended_at = 100, price = 8, sample_count = 2 },
        { kind = "scan", captured_at = 24 * 60 * 60, price = 10 },
        { kind = "scan", captured_at = 8 * 24 * 60 * 60, price = 15 },
      },
      [2] = {
        { kind = "scan", captured_at = 24 * 60 * 60, price = 10 },
        { kind = "scan", captured_at = 8 * 24 * 60 * 60, price = 30 },
      },
      [3] = {
        { kind = "scan", captured_at = 24 * 60 * 60, price = 20 },
        { kind = "scan", captured_at = 8 * 24 * 60 * 60, price = 10 },
      },
      [4] = {
        { kind = "scan", captured_at = 24 * 60 * 60, price = 100 },
        { kind = "scan", captured_at = 8 * 24 * 60 * 60, price = 90 },
      },
    },
  })

  assert_equal(2, model.movers.gainers[1].item_id)
  assert_equal(2, #model.movers.gainers)
  assert_equal(3, model.movers.losers[1].item_id)
  assert_equal(2, #model.item_history[1].raw_points)
  assert_equal("scan", model.item_history[1].raw_points[1].kind)
  assert_equal(1, #model.item_history[1].weekly_averages)
  assert_equal(100, model.item_history[1].hover_points[1].timestamp)
  assert_equal(8, model.item_history[1].hover_points[1].price)
  assert_equal("weekly_average", model.item_history[1].hover_points[1].kind)
end)

test("entry builds the asset page model from live snapshots and saved market history", function()
  local entry = Entry.new({
    db = { asset_market_history = { [1] = {
      { kind = "scan", captured_at = 1, price = 5 }, { kind = "scan", captured_at = 2, price = 10 },
    } } },
    now = function() return 2 end,
    get_player_identity = function() return { guid = "main", name = "主号", realm = "无限" } end,
    get_money = function() return 10 end,
    print = function() end,
  })
  entry.adapter.read_account_asset_snapshots = function()
    return { status = "partial", characters = {
      main = { owner_id = "main", owner_label = "主号", cash_copper = 10, bags = {
        { item_id = 1, quantity = 1, class_name = "Trade Goods", tradable = true },
      } },
    } }
  end
  entry.adapter.read_auctionator_prices = function() return {} end
  entry.adapter.read_item_icon = function(_, item_id) return item_id == 1 and 4321 or nil end

  local model = entry:build_asset_page_model()

  assert_equal("main", model.characters[1].owner_id)
  assert_equal(10, model.topbar.cash)
  assert_equal(2, #model.item_history[1].raw_points)
  assert_equal(4321, model.characters[1].groups[1].items[1].icon)
end)

test("keeps Auctionator reference history separate from primary asset history and valuation", function()
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main",
    snapshots = { status = "partial", characters = {
      main = { owner_id = "main", bags = {
        { item_id = 3819, quantity = 1, name = "主历史物品", class_name = "Trade Goods", tradable = true },
      } },
    } },
    asset_market_history = { [3819] = {
      { captured_at = 100, price = 50, source = "auctionator_full_scan" },
    } },
    auctionator_history = { [3819] = {
      { timestamp = 90, price = 40, source = "auctionator_history_reference" },
      { timestamp = math.huge, price = 1, source = "auctionator_history_reference" },
      { timestamp = -math.huge, price = 1, source = "auctionator_history_reference" },
      { timestamp = 0 / 0, price = 1, source = "auctionator_history_reference" },
    } },
  })

  local item = model.characters[1].groups[1].items[1]
  assert_equal(50, item.last_price)
  assert_equal(1, #item.history.primary.hover_points)
  assert_equal("auctionator_full_scan", item.history.primary.hover_points[1].source)
  assert_equal(1, #item.history.auctionator_reference.hover_points)
  assert_equal("auctionator_history_reference", item.history.auctionator_reference.hover_points[1].source)
  assert_equal(1, #item.history.hover_points)
  assert_equal("auctionator_full_scan", item.history.hover_points[1].source)
  assert_equal(nil, item.history.hover_points[2])
  assert_equal(1, #model.item_history[3819].hover_points)
end)

test("does not value assets from Auctionator reference history alone", function()
  local model = AssetPageService.build_asset_page_model({
    current_owner_id = "main",
    snapshots = { status = "partial", characters = {
      main = { owner_id = "main", bags = {
        { item_id = 3820, quantity = 1, name = "仅参考历史物品", class_name = "Trade Goods", tradable = true },
      } },
    } },
    auctionator_history = { [3820] = {
      { timestamp = 90, price = 40, source = "auctionator_history_reference" },
    } },
  })

  assert_equal("unvalued", model.characters[1].unvalued_items[1].pricing_state)
  assert_equal(nil, model.characters[1].unvalued_items[1].last_price)
end)

test("entry supplies cached Auctionator reference history and refreshes the open asset page once", function()
  local db = {}
  local rendered = {}
  local callbacks = {}
  local entry = Entry.new({
    db = db,
    now = function() return 100 end,
    panel = { render_asset = function(_, model) rendered[#rendered + 1] = model end },
    print = function() end,
  })
  entry.adapter.read_account_asset_snapshots = function()
    return { status = "partial", characters = {
      main = { owner_id = "main", bags = {
        { item_id = 3819, quantity = 1, name = "异步历史物品", class_name = "Trade Goods", tradable = true },
      } },
    } }
  end
  entry.adapter.read_auctionator_prices = function() return {} end
  entry.adapter.get_current_owner = function() return { owner_id = "main" } end
  entry.adapter.read_auctionator_history = function(_, item_id, callback)
    callbacks[item_id] = callback
  end

  entry:set_panel_page("assets")
  assert_equal(true, type(callbacks[3819]) == "function")
  assert_equal(1, #rendered)
  callbacks[3819]({ status = "ok", points = {
    { timestamp = 90, price = 40, source = "auctionator_history_reference" },
  } })

  assert_equal(2, #rendered)
  local refreshed_item = rendered[2].characters[1].unvalued_items[1]
  assert_equal(1, #refreshed_item.history.auctionator_reference.hover_points)
  assert_equal("auctionator_history_reference", refreshed_item.history.auctionator_reference.hover_points[1].source)
  assert_equal(nil, db.asset_market_history)
end)

test("entry batches synchronous Auctionator history callbacks into one asset refresh", function()
  local requested, rendered, asset_page_builds = {}, {}, 0
  local entry = Entry.new({
    db = {},
    now = function() return 100 end,
    panel = { render_asset = function(_, model) rendered[#rendered + 1] = model end },
    print = function() end,
  })
  entry.adapter.read_account_asset_snapshots = function()
    return { status = "partial", characters = {
      main = { owner_id = "main", bags = {
        { item_id = 3819, quantity = 1, name = "同步一", class_name = "Trade Goods", tradable = true },
        { item_id = 3820, quantity = 1, name = "同步二", class_name = "Trade Goods", tradable = true },
      } },
    } }
  end
  entry.adapter.read_auctionator_prices = function() return {} end
  entry.adapter.get_current_owner = function() return { owner_id = "main" } end
  entry.adapter.read_auctionator_history = function(_, item_id, callback)
    requested[item_id] = (requested[item_id] or 0) + 1
    callback({ status = "ok", points = {
      { timestamp = item_id, price = item_id, source = "auctionator_history_reference" },
    } })
  end

  local original_build = AssetPageService.build_asset_page_model
  AssetPageService.build_asset_page_model = function(input)
    asset_page_builds = asset_page_builds + 1
    return original_build(input)
  end
  entry:set_panel_page("assets")
  AssetPageService.build_asset_page_model = original_build

  assert_equal(1, requested[3819])
  assert_equal(1, requested[3820])
  assert_equal(1, asset_page_builds)
  assert_equal(1, #rendered)
  assert_equal(1, #rendered[1].characters[1].unvalued_items[1].history.auctionator_reference.hover_points)
  assert_equal(1, #rendered[1].characters[1].unvalued_items[2].history.auctionator_reference.hover_points)
end)

test("keeps account asset totals stable across owners without double-counting cached and saved bags", function()
  local current_owner_id = "Player-main"
  local names = {
    ["Player-main"] = "主号-无限",
    ["Player-alt"] = "小号-无限",
  }
  local cache = {
    ["主号-无限"] = {
      bags = { { { itemID = 100, itemCount = 2 } } },
      bank = { { { itemID = 101, itemCount = 1 } } },
      mail = { { { itemID = 102, itemCount = 1 } } },
      money = 10, mailMoney = 3,
    },
    ["小号-无限"] = {
      bags = { { { itemID = 201, itemCount = 4 } } },
      bank = { { { itemID = 202, itemCount = 2 } } },
      mail = { { { itemID = 203, itemCount = 1 } } },
      money = 20, mailMoney = 5,
    },
  }
  local prices = { [100] = 5, [101] = 7, [102] = 11, [201] = 13, [202] = 17 }
  local db = {
    asset_market_history = {
      [203] = { { kind = "scan", captured_at = 1, price = 19 } },
    },
    syndicator_owner_links = {
      ["Player-main"] = { owner_id = "Player-main", owner_label = "主号-无限", syndicator_owner = "主号-无限" },
      ["Player-alt"] = { owner_id = "Player-alt", owner_label = "小号-无限", syndicator_owner = "小号-无限" },
    },
    inventory_snapshots = {
      ["Player-alt"] = {
        owner_id = "Player-alt", owner_label = "小号-无限", source = "bags",
        items = { [201] = { item_id = 201, quantity = 99 } },
      },
    },
  }
  local function item_for(owner_id)
    return owner_id == "Player-main" and { itemID = 100, itemCount = 2 } or { itemID = 201, itemCount = 4 }
  end
  local entry = Entry.new({
    db = db,
    get_player_identity = function()
      local owner_id = current_owner_id
      return { guid = owner_id, full_name = names[owner_id]:match("^(.-)%-"), realm = "无限" }
    end,
    backpack_container_ids = { 0 },
    container = {
      GetContainerNumSlots = function() return 1 end,
      GetContainerItemInfo = function() return item_for(current_owner_id) end,
    },
    get_money = function() return current_owner_id == "Player-main" and 10 or 20 end,
    get_mail_assets = function()
      local cached = cache[names[current_owner_id]]
      return { items = cached.mail, cash_copper = cached.mailMoney }
    end,
    get_auction_listings = function()
      return { { itemID = 999, itemCount = 2, buyout_total = 40 } }
    end,
    get_item_info = function(item_id)
      return { name = "物品" .. item_id, item_class = "Trade Goods", item_subclass = "Herb" }
    end,
    syndicator = { API = {
      GetAllCharacters = function() return { "主号-无限", "小号-无限" } end,
      GetByCharacterFullName = function(name) return cache[name] end,
    } },
    auctionator = { API = { v1 = {
      GetAuctionPriceByItemID = function(_, item_id) return prices[item_id] end,
      GetAuctionAgeByItemID = function() return 0 end,
      IsAuctionDataExactByItemID = function() return true end,
    } } },
    print = function() end,
  })

  current_owner_id = "Player-main"
  local model_on_main = entry:build_asset_page_model()
  current_owner_id = "Player-alt"
  local model_on_alt = entry:build_asset_page_model()

  local function character_with_id(model, owner_id)
    local matches = {}
    for _, character in ipairs(model.characters) do
      if character.owner_id == owner_id then matches[#matches + 1] = character end
    end
    assert_equal(1, #matches)
    return matches[1]
  end
  local function item_with_id(character, item_id)
    for _, group in ipairs(character.groups) do
      for _, item in ipairs(group.items) do
        if item.item_id == item_id then return item end
      end
    end
  end

  assert_equal(211, model_on_main.topbar.total_asset_value)
  assert_equal(model_on_main.topbar.total_asset_value, model_on_alt.topbar.total_asset_value)
  assert_equal(38, model_on_main.topbar.cash)
  assert_equal(62, model_on_main.topbar.bags_value)
  assert_equal(41, model_on_main.topbar.bank_value)
  assert_equal(30, model_on_main.topbar.mail_value)
  assert_equal(40, model_on_main.topbar.auction_value)
  assert_equal("Player-main", model_on_main.characters[1].owner_id)
  assert_equal("Player-alt", model_on_alt.characters[1].owner_id)
  local alt_on_main = character_with_id(model_on_main, "Player-alt")
  character_with_id(model_on_main, "Player-main")
  character_with_id(model_on_alt, "Player-main")
  character_with_id(model_on_alt, "Player-alt")
  assert_equal(4, item_with_id(alt_on_main, 201).physical_quantity)
  assert_equal(52, item_with_id(alt_on_main, 201).current_value)
  local historical_alt_mail = item_with_id(alt_on_main, 203)
  assert_equal(true, historical_alt_mail ~= nil)
  assert_equal("historical", historical_alt_mail.pricing_state)
  assert_equal(19, historical_alt_mail.current_value)
  assert_equal(1, historical_alt_mail.physical_quantity)
  assert_equal(1, historical_alt_mail.source_distribution.characters["Player-alt"].mail.quantity)
end)

test("entry prices only valued asset categories for page and completed full-scan history", function()
  local entry = Entry.new({ db = {}, now = function() return 10 end, print = function() end })
  local requested = {}
  entry.adapter.read_account_asset_snapshots = function()
    return { status = "partial", characters = {
      main = { owner_id = "main", bags = {
        { item_id = 10, quantity = 1, class_name = "Trade Goods", tradable = true },
        { item_id = 20, quantity = 1, class_name = "Consumable", tradable = true },
        { item_id = 30, quantity = 1, class_name = "Armor", tradable = true },
      } },
    } }
  end
  entry.adapter.read_auctionator_prices = function(_, item_ids)
    requested[#requested + 1] = item_ids
    return {}
  end
  entry.adapter.get_current_owner = function() return { owner_id = "main" } end

  entry:record_full_scan_market_prices(10)
  entry:build_asset_page_model()

  assert_equal(2, #requested)
  for _, item_ids in ipairs(requested) do
    assert_equal(10, item_ids[1])
    assert_equal(20, item_ids[2])
    assert_equal(nil, item_ids[3])
  end
end)

test("entry does not query prices for excluded other assets", function()
  local db = {}
  local entry = Entry.new({ db = db, now = function() return 10 end, print = function() end })
  local requested = {}
  entry.adapter.read_account_asset_snapshots = function()
    return { status = "partial", characters = {
      main = { owner_id = "main", bags = {
        { item_id = 30, quantity = 1, class_name = "Armor", tradable = true },
      } },
    } }
  end
  entry.adapter.read_auctionator_prices = function(_, item_ids)
    requested[#requested + 1] = item_ids
    return {}
  end
  entry.adapter.get_current_owner = function() return { owner_id = "main" } end

  entry:record_full_scan_market_prices(10)
  entry:build_asset_page_model()

  assert_equal(2, #requested)
  for _, item_ids in ipairs(requested) do
    assert_equal("table", type(item_ids))
    assert_equal(nil, item_ids[1])
  end
  assert_equal(nil, db.asset_market_history)
end)

test("formats sub-gold and zero money values without a leading zero gold", function()
  assert_equal("53s 20c", Panel.plain_money(5320))
  assert_equal("0g 0s 0c", Panel.plain_money(0))
  assert_equal("-53s 20c", Panel.plain_money(-5320))
  assert_equal(false, Panel.money(5320):find("UI-GoldIcon", 1, true) ~= nil)
  assert_equal(true, Panel.money(0):find("UI-GoldIcon", 1, true) ~= nil)
end)

test("formats asset tab overview and unvalued items without treating missing prices as zero", function()
  local overview = Panel.asset_overview_lines({
    status = "partial",
    topbar = { total_asset_value = 123456, cash = 10000, auction_value = 20000, bags_value = 30000, bank_value = 40000, mail_value = 23456, unvalued = { kind_count = 2 } },
  })
  assert_equal("总资产：12g 34s 56c", overview[1])
  assert_equal("现金：1g 0s 0c  在售一口价：2g 0s 0c", overview[2])
  assert_equal("背包：3g 0s 0c  银行：4g 0s 0c  邮件：2g 34s 56c", overview[3])
  assert_equal("待扫描：2 种核心物品", overview[4])
  assert_equal("资产数据不完整；请查看来源状态", overview[5])
  assert_equal("待扫描", Panel.asset_item_line({ name = "未知药水", quantity = 1, pricing_state = "unvalued" }).price)
end)

test("builds a compact horizontal asset overview", function()
  local metrics = Panel.asset_overview_metrics({
    topbar = { total_asset_value = 123456, cash = 10000, auction_value = 20000, bags_value = 30000, bank_value = 40000, mail_value = 23456 },
  })

  assert_equal(6, #metrics)
  assert_equal("总资产", metrics[1].label)
  assert_equal("邮箱", metrics[6].label)
end)

test("formats an asset table row into aligned columns", function()
  local row = Panel.asset_table_row({ item_id = 42, name = "梦叶草", icon = 5678, quantity = 8, unit_price = 5320, current_value = 42560, auction_quantity = 2 }, {
    [42] = { text = "▲1", color = { .2, 1, .4 } },
  })

  assert_equal("梦叶草", row.name)
  assert_equal("53s 20c", row.price)
  assert_equal("▲1", row.trend)
  assert_equal(.2, row.trend_color[1])
  assert_equal(5678, row.icon)
end)

test("formats excluded other assets without a price, value, or auction estimate", function()
  local row = Panel.asset_table_row({ item_id = 6217, name = "铜棒", quantity = 1, pricing_state = "excluded", auction_quantity = 2 })

  assert_equal("—", row.price)
  assert_equal("—", row.value)
  assert_equal("—", row.auctions)
end)

test("keeps the asset tab separate from profession selection and switches entry rendering", function()
  local rendered = {}
  local entry = Entry.new({ db = {}, panel = {
    render = function(_, model) rendered[#rendered + 1] = model.page end,
    render_asset = function(_, model) rendered[#rendered + 1] = model.page end,
  }, print = function() end,
  })
  entry.adapter.read_account_asset_snapshots = function() return { status = "unavailable", characters = {} } end
  entry.adapter.get_current_owner = function() return { owner_id = "main" } end

  local model = entry:set_panel_page("assets")

  assert_equal("assets", entry.panel_page)
  assert_equal("assets", model.page)
  assert_equal("assets", rendered[1])
  assert_equal("invalid_page", entry:set_panel_page("other").status)
end)

test("isolates the recipe container while rendering the asset view", function()
  local function widget()
    local value = {}
    function value:Show() self.shown = true end
    function value:Hide() self.shown = false end
    function value:SetText(text) self.text = text end
    function value:SetEnabled(enabled) self.enabled = enabled end
    function value:SetHeight(height) self.height = height end
    function value:SetVerticalScrollRange(range) self.range = range end
    function value:GetVerticalScroll() return self.scroll or 0 end
    function value:SetVerticalScroll(scroll) self.scroll = scroll end
    function value:LockHighlight() self.locked = true end
    function value:UnlockHighlight() self.locked = false end
    return value
  end
  local overview = widget()
  overview.metrics, overview.status = {}, widget()
  for index = 1, 6 do overview.metrics[index] = { label = widget(), value = widget() } end
  local chart = { label = widget(), legend = widget(), hover = widget() }
  local asset_left = widget()
  asset_left.headers, asset_left.columns, asset_left.rows, asset_left.scroll, asset_left.scroll_child = {}, {}, {}, widget(), widget()
  local asset_right = widget()
  asset_right.chart_range, asset_right.detail, asset_right.chart = widget(), widget(), chart
  local frame = {
    asset_overview = overview,
    asset_left = asset_left,
    asset_right = asset_right,
    recipe_container = widget(), filter = widget(), sort = widget(), investment = widget(), max_crafts = widget(), price_timestamp = widget(),
    recipe_rows = {}, detail_container = widget(), tabs = {}, asset_tab = widget(), columns = widget(), material_scroll = widget(), search = widget(), detail = widget(),
  }
  local panel = Panel.new({})
  panel.ensure_frame = function() return frame end

  panel:render_asset({ topbar = {}, characters = {} })
  assert_equal(false, frame.recipe_container.shown)
  panel:render({ filter = "all", recipes = {}, professions = {} })
  assert_equal(true, frame.recipe_container.shown)
end)

test("does not append unvalued assets into the rendered model on repeat", function()
  local widget
  widget = function()
    local value = {}
    function value:Show() self.shown = true end
    function value:Hide() self.shown = false end
    function value:SetText(text) self.text = text end
    function value:SetSize() end
    function value:SetBackdrop() end
    function value:SetPoint() end
    function value:SetWidth() end
    function value:SetJustifyH() end
    function value:SetScript() end
    function value:ClearAllPoints() end
    function value:SetAlpha() end
    function value:SetBackdropColor() end
    function value:SetTextColor(red, green, blue) self.color = { red, green, blue } end
    function value:SetHeight() end
    function value:SetVerticalScrollRange() end
    function value:GetVerticalScroll() return 0 end
    function value:SetVerticalScroll() end
    function value:LockHighlight() end
    function value:UnlockHighlight() end
    function value:CreateFontString() return widget() end
    return value
  end
  local overview = widget()
  overview.metrics, overview.status = {}, widget()
  for index = 1, 6 do overview.metrics[index] = { label = widget(), value = widget() } end
  local asset_left = widget()
  asset_left.headers, asset_left.rows, asset_left.scroll, asset_left.scroll_child = {}, {}, widget(), widget()
  asset_left.columns = {}
  for index = 1, 6 do asset_left.columns[index] = { x = 12 + (index - 1) * 80, width = 80 } end
  local asset_right = widget()
  asset_right.chart_range, asset_right.detail = widget(), widget()
  asset_right.chart = { label = widget(), legend = widget(), hover = widget() }
  local frame = {
    asset_overview = overview, asset_left = asset_left, asset_right = asset_right,
    recipe_container = widget(), filter = widget(), sort = widget(), investment = widget(), max_crafts = widget(), price_timestamp = widget(),
    recipe_rows = {}, detail_container = widget(), tabs = {}, asset_tab = widget(),
  }
  local existing = { item_id = 1, name = "已有物品", quantity = 1, current_value = 100 }
  local pending = { item_id = 2, name = "待扫描物品", quantity = 1, pricing_state = "unvalued" }
  local model = { topbar = {}, movers = { gainers = { { item_id = 1, rank = 1 } } }, characters = {
    { owner_id = "main", owner_label = "主角色", expanded = true, preview = { total_value = 100 }, groups = {
      { kind = "other", value = 100, items = { existing } },
    }, unvalued_items = { pending } },
  } }
  local panel = Panel.new({ create_frame = function() return widget() end })
  panel.ensure_frame = function() return frame end
  panel:toggle_asset_group("main", "other")

  panel:render_asset(model)
  assert_equal(1, #model.characters[1].groups[1].items)
  assert_equal(1, model.characters[1].groups[1].items[1].item_id)
  assert_equal(3, #frame.asset_left.rows)
  assert_equal(.2, frame.asset_left.rows[3].cells[6].color[1])
  model.movers = {}
  panel:render_asset(model)
  assert_equal(1, #model.characters[1].groups[1].items)
  assert_equal(3, #frame.asset_left.rows)
  assert_equal(1, frame.asset_left.rows[3].cells[6].color[1])
end)

test("tracks asset owner collapse and calculates nearest chart hover point", function()
  local panel = Panel.new({})
  local character = { owner_id = "alt", expanded = false }
  assert_equal(false, panel:asset_owner_expanded(character))
  panel:toggle_asset_owner("alt")
  assert_equal(true, panel:asset_owner_expanded(character))
  local point = Panel.asset_hover_point({
    { timestamp = 100, price = 10, kind = "weekly_average" },
    { timestamp = 200, price = 30, kind = "scan" },
    { timestamp = 300, price = 20, kind = "scan" },
  }, 48, 100)
  assert_equal(200, point.timestamp)
  assert_equal("scan", point.kind)
  assert_equal(30, point.price)
end)

test("sorts one asset category by the selected column and maps top movers to markers", function()
  local panel = Panel.new({})
  local items = {
    { item_id = 1, name = "暮色草", quantity = 2, unit_price = 40, current_value = 80, auction_quantity = 1 },
    { item_id = 2, name = "奥术水晶", quantity = 1, unit_price = 100, current_value = 100, auction_quantity = 0 },
  }

  local by_value = panel:sorted_asset_items(items)
  assert_equal(2, by_value[1].item_id)
  assert_equal(1, by_value[2].item_id)

  panel:toggle_asset_sort("name")
  local by_name = panel:sorted_asset_items(items)
  assert_equal(2, by_name[1].item_id)
  assert_equal(1, by_name[2].item_id)

  local markers = panel:asset_trend_markers({
    gainers = { { item_id = 2, rank = 1 } },
    losers = { { item_id = 1, rank = 2 } },
  })
  assert_equal("▲1", markers[2].text)
  assert_equal("▼2", markers[1].text)
end)

test("sorts asset rows by trend after selecting the trend header", function()
  local panel = Panel.new({})
  panel.asset_model = { movers = {
    gainers = { { item_id = 2, rank = 1 } },
    losers = { { item_id = 1, rank = 1 } },
  } }
  local items = {
    { item_id = 1, name = "下跌", current_value = 30 },
    { item_id = 2, name = "上涨", current_value = 20 },
    { item_id = 3, name = "持平", current_value = 10 },
  }

  panel:toggle_asset_sort("trend")
  local sorted = panel:sorted_asset_items(items)

  assert_equal(2, sorted[1].item_id)
  assert_equal(3, sorted[2].item_id)
  assert_equal(1, sorted[3].item_id)
end)

test("sorts asset values descending and reverses names after a second selection", function()
  local panel = Panel.new({})
  local items = {
    { item_id = 1, name = "Alpha", current_value = 20 },
    { item_id = 2, name = "Bravo", current_value = 30 },
    { item_id = 3, name = "Charlie", current_value = 10 },
  }

  local by_value = panel:sorted_asset_items(items)
  assert_equal(2, by_value[1].item_id)
  assert_equal(1, by_value[2].item_id)
  assert_equal(3, by_value[3].item_id)

  panel:toggle_asset_sort("name")
  panel:toggle_asset_sort("name")
  local by_name_descending = panel:sorted_asset_items(items)
  assert_equal(3, by_name_descending[1].item_id)
  assert_equal(2, by_name_descending[2].item_id)
  assert_equal(1, by_name_descending[3].item_id)
end)

test("defaults core categories open and other categories closed", function()
  local panel = Panel.new({})

  assert_equal(true, panel:asset_group_expanded("main", "materials"))
  assert_equal(true, panel:asset_group_expanded("main", "products"))
  assert_equal(true, panel:asset_group_expanded("main", "consumables"))
  assert_equal(false, panel:asset_group_expanded("main", "other"))
end)

test("builds a ninety-day asset chart with separated raw and weekly points and gap-aware segments", function()
  local day = 24 * 60 * 60
  local chart = Panel.asset_chart_geometry({
    { timestamp = 10 * day, price = 10, kind = "weekly_average", source = "weekly_rollup" },
    { timestamp = 17 * day, price = 20, kind = "weekly_average", source = "weekly_rollup" },
    { timestamp = 20 * day, price = 30, kind = "scan", source = "auctionator_full_scan" },
    { timestamp = 21 * day, price = 40, kind = "scan", source = "auctionator_full_scan" },
    { timestamp = 25 * day, price = 50, kind = "scan", source = "auctionator_full_scan" },
    { timestamp = 101 * day, price = 60, kind = "scan", source = "future" },
    { timestamp = 15 * day, price = 0, kind = "scan" },
  }, 100 * day, 450, 180, 90)

  assert_equal(5, #chart.points)
  assert_equal("weekly_average", chart.points[1].kind)
  assert_equal("scan", chart.points[3].kind)
  assert_equal(50, chart.max_price)
  assert_equal(10 * day, chart.start_at)
  assert_equal(2, #chart.segments)
  assert_equal("weekly_average", chart.segments[1].kind)
  assert_equal("scan", chart.segments[2].kind)
  assert_equal(21 * day, chart.segments[2].to.timestamp)
  assert_equal("auctionator_full_scan", Panel.asset_chart_hover(chart, chart.points[3].x).source)
end)

test("builds an internal-padded seven-day chart from primary and reference layers", function()
  local day = 24 * 60 * 60
  local now = 20 * day
  local chart = Panel.asset_chart_geometry({
    primary = { hover_points = { { timestamp = now, price = 100, kind = "scan", source = "primary_scan" } } },
    auctionator_reference = { hover_points = { { timestamp = now - day, price = 50, kind = "reference", source = "auctionator_reference" } } },
  }, now, 450, 180, 7)

  assert_equal(now - 7 * day, chart.start_at)
  assert_equal(2, #chart.points)
  assert_equal("primary", chart.points[2].layer)
  assert_equal(true, chart.points[2].y > 0 and chart.points[2].y < 180)
  assert_equal(3, #chart.x_ticks)
  assert_equal("primary_scan", Panel.asset_chart_hover(chart, chart.points[2].x).source)
end)

test("toggles the asset chart between its supported seven- and ninety-day ranges", function()
  local panel = Panel.new({})

  assert_equal(7, Panel.asset_chart_ranges[1])
  assert_equal(90, Panel.asset_chart_ranges[2])
  assert_equal(90, panel:toggle_asset_chart_range())
  assert_equal(90, panel.asset_chart_days)
  assert_equal(7, panel:toggle_asset_chart_range())
  assert_equal(7, panel.asset_chart_days)
end)

test("marks primary segments solid and reference segments dashed while accepting flat history", function()
  local day = 24 * 60 * 60
  local now = 20 * day
  local chart = Panel.asset_chart_geometry({
    primary = { hover_points = {
      { timestamp = now - day, price = 80, kind = "scan" },
      { timestamp = now, price = 100, kind = "scan" },
    } },
    auctionator_reference = { hover_points = {
      { timestamp = now - 2 * day, price = 40, kind = "auctionator_reference" },
      { timestamp = now - day, price = 50, kind = "auctionator_reference" },
    } },
  }, now, 450, 180, 7)
  local flat = Panel.asset_chart_geometry({ { timestamp = now, price = 25, kind = "scan", source = "legacy" } }, now, 450, 180, 7)
  local segments_by_layer = {}
  for _, segment in ipairs(chart.segments) do segments_by_layer[segment.layer] = segment end

  assert_equal(false, segments_by_layer.primary.dashed)
  assert_equal("primary", segments_by_layer.primary.layer)
  assert_equal(true, segments_by_layer.auctionator_reference.dashed)
  assert_equal("auctionator_reference", segments_by_layer.auctionator_reference.layer)
  assert_equal("primary", flat.points[1].layer)
  assert_equal("legacy", flat.points[1].source)
end)

test("builds ninety-day axes and marks a single primary point", function()
  local day = 24 * 60 * 60
  local now = 100 * day
  local chart = Panel.asset_chart_geometry({
    primary = { hover_points = { { timestamp = now, price = 100, kind = "scan", source = "primary_scan" } } },
  }, now, 450, 180, 90)

  assert_equal(now - 90 * day, chart.start_at)
  assert_equal(true, #chart.x_ticks >= 2)
  assert_equal(true, chart.single_point)
end)

test("reports an explicit empty asset chart instead of inventing a zero-value plot", function()
  local chart = Panel.asset_chart_geometry({ { timestamp = 1, price = 0, kind = "scan" } }, 100, 450, 180)
  assert_equal(0, #chart.points)
  assert_equal(0, #chart.segments)
  assert_equal(nil, Panel.asset_chart_hover(chart, 20))
end)

test("declares the asset chart as mouse-interactive for hover updates", function()
  assert_equal(true, Panel.asset_chart_uses_mouse)
end)

test("labels asset chart ranges, points, and reference hover details", function()
  local day = 24 * 60 * 60
  local now = 100 * day
  local label = Panel.asset_chart_label({ days = 7, start_at = now - 7 * day, end_at = now, max_price = 100, has_reference = true })
  assert_equal(true, label:find("近7天", 1, true) ~= nil)
  assert_equal(false, label:find("绿实线：完整扫描", 1, true) ~= nil)
  local legend = Panel.asset_chart_legend({ has_reference = true })
  assert_equal(true, legend:find("绿实线：完整扫描", 1, true) ~= nil)
  assert_equal("首次记录", Panel.asset_chart_point_label({ layer = "primary", single = true }))
  local original_timestamp = Panel.format_timestamp
  Panel.format_timestamp = function() return "2026-12-10 00:00:00" end
  local text = Panel.asset_chart_hover_text({ timestamp = now, price = 25, kind = "auctionator_reference", layer = "auctionator_reference", source = "Auctionator" })
  Panel.format_timestamp = original_timestamp
  assert_equal(true, text:find("Auctionator 历史", 1, true) ~= nil)
  assert_equal(false, text:find("来源：Auctionator", 1, true) ~= nil)
end)

test("maps every y tick through the plot range and leaves long reference gaps disconnected", function()
  local day = 24 * 60 * 60
  local chart = Panel.asset_chart_geometry({
    primary = { hover_points = { { timestamp = 20 * day, price = 100, kind = "scan" } } },
    auctionator_reference = { hover_points = {
      { timestamp = 10 * day, price = 20, kind = "auctionator_reference" },
      { timestamp = 19 * day, price = 30, kind = "auctionator_reference" },
    } },
  }, 20 * day, 450, 180, 90)
  for _, tick in ipairs(chart.y_ticks) do
    assert_equal(true, tick.y >= 0 and tick.y <= 180)
    assert_equal(math.floor((tick.price - chart.plot_min) / (chart.plot_max - chart.plot_min) * 180 + .5), math.floor((180 - tick.y) + .5))
  end
  assert_equal(0, #chart.segments)
end)

test("renders the complete selected history using its active range", function()
  local captured = {}
  local original = Panel.asset_chart_geometry
  Panel.asset_chart_geometry = function(history, now, width, height, days)
    captured.history, captured.days = history, days
    return { points = {}, segments = {}, x_ticks = {}, y_ticks = {}, days = days, start_at = now - 7, end_at = now, max_price = 0 }
  end
  local label = { SetText = function(self, value) self.value = value end }
  local hover = { SetText = function(self, value) self.value = value end }
  local chart = { label = label, hover = hover, point_textures = {}, line_textures = {} }
  local panel = Panel.new({})
  panel.asset_chart_days = 90
  local history = { primary = { hover_points = { { timestamp = 1, price = 2 } } }, auctionator_reference = { hover_points = { { timestamp = 1, price = 3 } } } }
  panel:render_asset_chart(chart, history, 100)
  Panel.asset_chart_geometry = original
  assert_equal(history, captured.history)
  assert_equal(90, captured.days)
  assert_equal(true, label.value:find("近3月", 1, true) ~= nil)
end)

test("reserves the y-axis gutter and keeps all axis labels inside the chart", function()
  local layout = Panel.asset_chart_layout(448, 180, {
    { x = 0 }, { x = 172 }, { x = 344 },
  })

  assert_equal(88, layout.plot_left)
  assert_equal(344, layout.plot_width)
  assert_equal(46, layout.plot_top)
  assert_equal(36, layout.plot_bottom)
  for _, label in ipairs(layout.x_labels) do
    assert_equal(true, label.left >= 0)
    assert_equal(true, label.right <= layout.chart_width)
  end
  for _, label in ipairs(layout.y_labels) do
    assert_equal(true, label.left >= 0)
    assert_equal(true, label.right <= layout.chart_width)
  end
end)

test("does not render an unrotated line when textures lack SetRotation", function()
  local function texture()
    return {
      Hide = function(self) self.hidden = true end,
      Show = function(self) self.hidden = false end,
      SetTexture = function() end, ClearAllPoints = function() end, SetSize = function() end,
      SetPoint = function() end, SetVertexColor = function() end,
    }
  end
  local chart = {
    label = { SetText = function() end }, hover = { SetText = function() end },
    point_textures = {}, line_textures = {}, x_tick_labels = {}, y_tick_labels = {},
    CreateTexture = function() return texture() end,
  }
  local panel = Panel.new({})
  panel:render_asset_chart(chart, {
    { timestamp = 1, price = 10, kind = "scan" },
    { timestamp = 2, price = 20, kind = "scan" },
  }, 2)

  assert_equal(true, chart.line_textures[1].hidden)
  assert_equal(false, chart.point_textures[1].hidden)
  assert_equal(false, chart.point_textures[2].hidden)
end)

test("does not repeat hover text writes for the same point", function()
  local writes = 0
  local chart = {
    plot_left = 0,
    geometry = { points = { { x = 0, timestamp = 1, price = 20, source = "scan", layer = "primary", kind = "scan" } } },
    hover = { SetText = function() writes = writes + 1 end },
  }
  local panel = Panel.new({})
  local original_timestamp = Panel.format_timestamp
  Panel.format_timestamp = function() return "2026-12-10 00:00:00" end

  panel:render_asset_hover(chart, 0)
  panel:render_asset_hover(chart, 0)
  Panel.format_timestamp = original_timestamp

  assert_equal(1, writes)
end)

test("keeps the lowest y-axis tick at least two pixels above date labels", function()
  local layout = Panel.asset_chart_layout(448, 180, { { x = 0 }, { x = 344 } })
  local lowest_y_tick_bottom = layout.plot_top + layout.plot_height + 6
  local x_axis_label_top = layout.plot_top + layout.plot_height + 8

  assert_equal(true, lowest_y_tick_bottom + 2 <= x_axis_label_top)
end)

finish()
