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

if type(_G.SlashCmdList) == "table" then
  Addon.register({
    c_addons = _G.C_AddOns,
    is_addon_loaded = _G.IsAddOnLoaded,
    print = function(message) print("|cff33ff99" .. message .. "|r") end,
    slash_commands = _G,
    slash_handlers = _G.SlashCmdList,
  })
end

return Addon
