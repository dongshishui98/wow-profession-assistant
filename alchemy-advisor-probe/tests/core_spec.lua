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

finish()
