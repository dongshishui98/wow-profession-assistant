local function message(text)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff40c7ebAlchemyAdvisor|r " .. text)
  end
end

local function now()
  return time()
end

local function is_auction_house_open()
  local frame = _G.AuctionHouseFrame
  return frame and frame.IsShown and frame:IsShown() or false
end

local function commodity_rows(item_id)
  local api = C_AuctionHouse
  if not api or type(api.GetNumCommoditySearchResults) ~= "function"
    or type(api.GetCommoditySearchResultInfo) ~= "function" then
    return {}
  end

  local ok, count = pcall(api.GetNumCommoditySearchResults, item_id)
  count = ok and tonumber(count) or 0
  local rows = {}
  for index = 1, count do
    local row_ok, info = pcall(api.GetCommoditySearchResultInfo, item_id, index)
    if row_ok and type(info) == "table" then
      rows[#rows + 1] = {
        unit_price_copper = tonumber(info.unitPrice or info.price),
        quantity = tonumber(info.quantity),
      }
    end
  end
  return rows
end

AlchemyAdvisorDB = AlchemyAdvisorCore.ensure_db(AlchemyAdvisorDB)

local entry
local query_token = 0

entry = AlchemyAdvisorEntry.new({
  db = AlchemyAdvisorDB,
  get_db = function()
    AlchemyAdvisorDB = AlchemyAdvisorCore.ensure_db(AlchemyAdvisorDB)
    return AlchemyAdvisorDB
  end,
  now = now,
  is_auction_house_open = is_auction_house_open,
  get_commodity_rows = commodity_rows,
  api = {
    MakeItemKey = function(item_id)
      return C_AuctionHouse.MakeItemKey(item_id)
    end,
    SendSearchQuery = function(item_key)
      local result = C_AuctionHouse.SendSearchQuery(item_key, {}, false)
      query_token = query_token + 1
      local token = query_token
      if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(5, function()
          if token == query_token and entry:on_event("QUERY_TIMEOUT", item_key.itemID) then
            message("查询超时，已继续下一项或结束本轮采集。")
          end
        end)
      end
      return result
    end,
  },
})

local frame = CreateFrame("Frame")
frame:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
frame:SetScript("OnEvent", function(_, event, ...)
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    entry:on_event(event, ...)
  else
    query_token = query_token + 1
    entry:on_event(event)
    message("拍卖行已关闭，已停止本轮采集。")
  end
end)

SLASH_ALCHEMYADVISOR1 = "/alchemyadvisor"
SlashCmdList.ALCHEMYADVISOR = function(command)
  if command ~= "scan" then
    message("用法：/alchemyadvisor scan（需先打开拍卖行）")
    return
  end

  local started, reason = entry:scan()
  if started then
    message("开始采集：冬刺草、修补药水。")
  elseif reason == "auction_house_closed" then
    message("请先打开拍卖行。")
  elseif reason == "unavailable" then
    message("当前客户端不支持所需的拍卖行 API。")
  elseif reason == "scan_in_progress" then
    message("采集正在进行，请等待当前两项完成。")
  else
    message("未能开始采集：" .. tostring(reason))
  end
end
