local Entry = _G.AlchemyAdvisorProbeEntry or require("WowEntry")

local Addon = {}

function Addon.register(environment)
  local entry = Entry.new(environment)
  environment.slash_commands.SLASH_ALCHEMYADVISORPROBE1 = "/alchemyadvisorprobe"
  environment.slash_handlers.ALCHEMYADVISORPROBE = function(message)
    if message == "sources" then
      entry:report_sources()
    elseif message == "prices" then
      entry:report_prices()
    elseif message == "recipes" then
      entry:report_recipes()
    elseif message == "recipeowners" then
      entry:report_recipe_owners()
    else
      environment.print("AlchemyAdvisorProbe: 使用 /alchemyadvisorprobe sources、prices、recipes 或 recipeowners")
    end
  end
end

function Addon.register_wow_environment(wow)
  local function get_db()
    if type(wow.AlchemyAdvisorProbeDB) ~= "table" then
      wow.AlchemyAdvisorProbeDB = {}
    end
    return wow.AlchemyAdvisorProbeDB
  end
  local player_name = type(wow.UnitName) == "function" and wow.UnitName("player") or nil
  local realm = type(wow.GetRealmName) == "function" and wow.GetRealmName() or nil
  Addon.register({
    db = get_db(),
    auctionator = wow.Auctionator,
    c_addons = wow.C_AddOns,
    get_db = get_db,
    is_addon_loaded = wow.IsAddOnLoaded,
    now = type(wow.time) == "function" and wow.time or function() return nil end,
    player_name = player_name,
    realm = realm,
    print = function(message) wow.print("|cff33ff99" .. message .. "|r") end,
    slash_commands = wow.globals or wow,
    slash_handlers = wow.SlashCmdList,
    trade_skill_ui = wow.C_TradeSkillUI,
  })
end

if type(_G.SlashCmdList) == "table" then
  Addon.register_wow_environment(_G)
end

return Addon
