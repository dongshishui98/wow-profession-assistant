package.path = "./alchemy-advisor-probe/?.lua;./alchemy-advisor-probe/tests/?.lua;" .. package.path

require("test_runner")
local Core = require("Core")
local Adapter = require("WowAdapter")
local Entry = require("WowEntry")
local Addon = require("Addon")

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

finish()
