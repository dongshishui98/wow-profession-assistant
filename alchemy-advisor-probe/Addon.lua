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
    else
      environment.print("AlchemyAdvisorProbe: 使用 /alchemyadvisorprobe sources 或 prices")
    end
  end
end

function Addon.register_wow_environment(wow)
  Addon.register({
    auctionator = wow.Auctionator,
    c_addons = wow.C_AddOns,
    is_addon_loaded = wow.IsAddOnLoaded,
    print = function(message) wow.print("|cff33ff99" .. message .. "|r") end,
    slash_commands = wow.globals,
    slash_handlers = wow.SlashCmdList,
  })
end

if type(_G.SlashCmdList) == "table" then
  Addon.register_wow_environment({
    Auctionator = _G.Auctionator,
    C_AddOns = _G.C_AddOns,
    IsAddOnLoaded = _G.IsAddOnLoaded,
    print = print,
    globals = _G,
    SlashCmdList = _G.SlashCmdList,
  })
end

return Addon
