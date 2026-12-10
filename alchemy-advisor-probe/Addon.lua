local Entry = _G.AlchemyAdvisorProbeEntry or require("WowEntry")
local Panel = _G.AlchemyAdvisorProbePanel or require("Panel")

local Addon = {}

function Addon.build_backpack_container_ids(wow)
  local ids = { wow.BACKPACK_CONTAINER or 0, 1, 2, 3, 4 }
  local reagent_bag = wow.Enum and wow.Enum.BagIndex and wow.Enum.BagIndex.ReagentBag
  if type(reagent_bag) == "number" then
    ids[#ids + 1] = reagent_bag
  end
  return ids
end

local function create_entry_button(environment, parent, key, text, point, entry)
  if not parent then return nil end
  local button = parent[key]
  if button then
    if type(button.ClearAllPoints) == "function" then button:ClearAllPoints() end
  end
  if not button then
    if type(environment.create_frame) ~= "function" then return nil end
    button = environment.create_frame("Button", nil, parent, "UIPanelButtonTemplate")
    if not button then return nil end
    parent[key] = button
  end
  if type(button.SetSize) == "function" then button:SetSize(118, 22) end
  if type(button.SetPoint) == "function" then button:SetPoint(point[1], point[2], point[3], point[4], point[5]) end
  if type(button.SetText) == "function" then button:SetText(text) end
  if type(button.SetScript) == "function" then
    button:SetScript("OnClick", function() entry:toggle_crafting_panel() end)
  end
  return button
end

function Addon.install_entry_points(environment, entry)
  local auction_frame = type(environment.get_auction_house_frame) == "function"
    and environment.get_auction_house_frame() or nil
  create_entry_button(environment, auction_frame, "AlchemyAdvisorProbeAuctionEntry", "专业加工助手", { "TOPLEFT", auction_frame, "TOPLEFT", 14, -44 }, entry)

  local profession_frame = type(environment.get_profession_frame) == "function"
    and environment.get_profession_frame() or nil
  create_entry_button(environment, profession_frame, "AlchemyAdvisorProbeProfessionEntry", "专业加工助手", { "TOPRIGHT", profession_frame, "TOPRIGHT", -62, -28 }, entry)
end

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
    elseif message == "inventory" then
      entry:report_inventory()
    elseif message == "inventoryowners" then
      entry:report_inventory_owners()
    elseif message == "syndicatorinventory" then
      entry:report_syndicator_inventory()
    elseif message == "inventorylink" then
      entry:report_inventory_link()
    elseif message == "inventorypreview" then
      entry:report_inventory_reconciliation_preview()
    elseif message == "materialgap" then
      entry:report_repair_potion_material_gap()
    elseif message == "panel" then
      entry:toggle_crafting_panel()
    elseif message == "bankstatus" then
      entry:report_bank_status()
    elseif message == "bankdiag" then
      entry:report_bank_diagnostics()
    elseif message == "bankslots" then
      entry:report_bank_slots()
    elseif message == "bankinventory" then
      entry:report_bank_inventory()
    elseif message == "identity" then
      entry:report_identity()
    else
      environment.print("AlchemyAdvisorProbe: 使用 panel、sources、prices、recipes、recipeowners、inventory、inventoryowners、syndicatorinventory、inventorylink、inventorypreview、materialgap、bankstatus、bankdiag、bankslots、bankinventory 或 identity")
    end
  end
  return entry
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
  local bank_container_ids = {}
  local bag_index = wow.Enum and wow.Enum.BagIndex
  if type(bag_index) == "table" then
    for index = 1, 9 do
      local bag_id = bag_index["CharacterBankTab_" .. index]
      if type(bag_id) == "number" then
        bank_container_ids[#bank_container_ids + 1] = bag_id
      end
    end
  end
  local environment = {
    db = get_db(),
    auctionator = wow.Auctionator,
    get_questie_db = function() return wow.LibQuestieDB end,
    get_questie_zone_db = function()
      local loader = wow.QuestieLoader
      if type(loader) == "table" and type(loader.ImportModule) == "function" then
        return loader:ImportModule("ZoneDB")
      end
    end,
    c_map = wow.C_Map,
    ui_map_point = wow.UiMapPoint,
    show_world_map = function()
      if wow.WorldMapFrame and type(wow.WorldMapFrame.Show) == "function" then wow.WorldMapFrame:Show() end
    end,
    panel = Panel.new({ create_frame = wow.CreateFrame, parent = wow.UIParent }),
    c_item = wow.C_Item,
    get_item_icon = wow.GetItemIcon,
    get_item_link = function(item_id)
      if type(wow.GetItemInfo) ~= "function" then return nil end
      local ok, _, item_link = pcall(wow.GetItemInfo, item_id)
      if not ok then return nil end
      return item_link or (type(item_id) == "number" and "item:" .. tostring(item_id) or nil)
    end,
    get_item_info = function(item_id)
      if type(wow.GetItemInfo) ~= "function" then return nil end
      local ok, name, _, _, _, _, item_class, item_subclass = pcall(wow.GetItemInfo, item_id)
      if not ok then return nil end
      return { name = name, class_name = item_class, subclass_name = item_subclass }
    end,
    get_money = function()
      if type(wow.GetMoney) ~= "function" then return nil end
      local ok, money = pcall(wow.GetMoney)
      return ok and money or nil
    end,
    get_mail_assets = function()
      if type(wow.GetInboxNumItems) ~= "function" or type(wow.GetInboxHeaderInfo) ~= "function"
        or type(wow.GetInboxItem) ~= "function" then
        return { availability = "unavailable" }
      end
      local count_ok, message_count = pcall(wow.GetInboxNumItems)
      if not count_ok or type(message_count) ~= "number" or message_count < 0 then return nil end
      local result = { items = {}, cash_copper = 0 }
      for message_index = 1, message_count do
        local header_ok, _, _, _, _, money = pcall(wow.GetInboxHeaderInfo, message_index)
        if not header_ok then return nil end
        if type(money) == "number" and money >= 0 then result.cash_copper = result.cash_copper + money end
        for attachment_index = 1, 16 do
          local item_ok, _, item_id, _, item_count = pcall(wow.GetInboxItem, message_index, attachment_index)
          if not item_ok then return nil end
          if item_id == nil then break end
          result.items[#result.items + 1] = { itemID = item_id, itemCount = item_count }
        end
      end
      return result
    end,
    get_auction_listings = function()
      return { availability = "unavailable", diagnostic = "no_stable_public_listing_api" }
    end,
    syndicator = wow.Syndicator,
    bank = wow.C_Bank,
    character_bank_type = wow.Enum and wow.Enum.BankType and wow.Enum.BankType.Character,
    c_addons = wow.C_AddOns,
    container = wow.C_Container,
    get_db = get_db,
    get_alatradeskill_private = function()
      local meta = wow.__ala_meta__
      return meta and meta.prof
    end,
    get_syndicator = function() return wow.Syndicator end,
    is_auction_house_open = function()
      return (wow.AuctionHouseFrame and wow.AuctionHouseFrame:IsShown())
        or (wow.AuctionFrame and wow.AuctionFrame:IsShown())
    end,
    get_auctionator_full_scan_frame = function()
      local auctionator = wow.Auctionator
      return auctionator and auctionator.State and auctionator.State.FullScanFrameRef
    end,
    get_auction_house_frame = function() return wow.AuctionHouseFrame or wow.AuctionFrame end,
    get_profession_frame = function() return wow.ProfessionsFrame or wow.TradeSkillFrame end,
    is_alchemy_profession_open = function()
      local api = wow.C_TradeSkillUI
      if type(api) ~= "table" or type(api.GetAllRecipeIDs) ~= "function"
        or type(api.GetTradeSkillLineForRecipe) ~= "function"
        or type(api.GetProfessionInfoBySkillLineID) ~= "function" then
        return false
      end
      local recipe_ids = api.GetAllRecipeIDs()
      if type(recipe_ids) ~= "table" then return false end
      for _, recipe_id in ipairs(recipe_ids) do
        local skill_line_id = api.GetTradeSkillLineForRecipe(recipe_id)
        local info = skill_line_id and api.GetProfessionInfoBySkillLineID(skill_line_id)
        local name = info and info.professionName
        if name == "炼金术" or name == "Alchemy" then return true end
      end
      return false
    end,
    get_player_identity = function()
      local unit_name = type(wow.UnitName) == "function" and wow.UnitName("player") or nil
      local full_name
      local full_realm
      if type(wow.UnitFullName) == "function" then
        full_name, full_realm = wow.UnitFullName("player")
      end
      return {
        name = unit_name,
        full_name = full_name,
        realm = full_realm or realm,
        guid = type(wow.UnitGUID) == "function" and wow.UnitGUID("player") or nil,
      }
    end,
    is_addon_loaded = wow.IsAddOnLoaded,
    is_personal_bank_open = function()
      local interaction = wow.C_PlayerInteractionManager
      local interaction_type = wow.Enum and wow.Enum.PlayerInteractionType and wow.Enum.PlayerInteractionType.Banker
      return interaction and interaction_type and type(interaction.IsInteractingWithNpcOfType) == "function"
        and interaction.IsInteractingWithNpcOfType(interaction_type) == true
    end,
    now = type(wow.time) == "function" and wow.time or function() return nil end,
    player_name = player_name,
    backpack_container_ids = Addon.build_backpack_container_ids(wow),
    bank_container_ids = bank_container_ids,
    realm = realm,
    print = function(message) wow.print("|cff33ff99" .. message .. "|r") end,
    slash_commands = wow.globals or wow,
    slash_handlers = wow.SlashCmdList,
    trade_skill_ui = wow.C_TradeSkillUI,
    create_frame = wow.CreateFrame,
  }
  local entry = Addon.register(environment)
  Addon.install_entry_points(environment, entry)
  if type(wow.CreateFrame) == "function" then
    local events = wow.CreateFrame("Frame")
    events:RegisterEvent("AUCTION_HOUSE_SHOW")
    events:RegisterEvent("TRADE_SKILL_SHOW")
    events:SetScript("OnEvent", function() Addon.install_entry_points(environment, entry) end)
  end
  return entry
end

if type(_G.SlashCmdList) == "table" then
  Addon.register_wow_environment(_G)
end

return Addon
