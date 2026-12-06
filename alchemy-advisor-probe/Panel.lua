local Panel = {}
Panel.__index = Panel

local function money(value)
  value = value or 0
  return string.format("%dg %ds %dc", math.floor(value / 10000), math.floor(value / 100) % 100, value % 100)
end

function Panel.new(environment)
  return setmetatable({ environment = environment, craft_count = 1 }, Panel)
end

function Panel:ensure_frame()
  if self.frame then return self.frame end
  local create = self.environment.create_frame
  if type(create) ~= "function" then return nil end
  local frame = create("Frame", "AlchemyAdvisorProbePanel", self.environment.parent, "BackdropTemplate")
  frame:SetSize(900, 560)
  frame:SetPoint("CENTER")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16 })

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 18, -14)
  title:SetText("炼金经营决策助手")
  local close = create("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  frame.tabs = {}
  for index, name in ipairs({ "炼金术", "锻造", "附魔", "工程学", "制皮", "裁缝", "采矿", "烹饪", "急救", "毒药" }) do
    local tab = create("Button", nil, frame, "UIPanelButtonTemplate")
    tab:SetSize(78, 24)
    tab:SetPoint("TOPLEFT", 14 + (index - 1) * 87, -48)
    tab:SetText(name)
    if index ~= 1 then tab:SetEnabled(false) end
    frame.tabs[index] = tab
  end
  local left = create("Frame", nil, frame, "BackdropTemplate")
  left:SetPoint("TOPLEFT", 14, -82); left:SetSize(360, 460)
  left:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  local listTitle = left:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  listTitle:SetPoint("TOPLEFT", 12, -12); listTitle:SetText("配方（税后利润率）")
  local row = create("Button", nil, left, "UIPanelButtonTemplate")
  row:SetSize(330, 34); row:SetPoint("TOPLEFT", 12, -42)
  row:SetText("修补药水")
  row:SetScript("OnClick", function() self:render(self.model) end)
  frame.recipe_row = row

  local right = create("Frame", nil, frame, "BackdropTemplate")
  right:SetPoint("TOPLEFT", 388, -82); right:SetSize(498, 460)
  right:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  local decrease = create("Button", nil, right, "UIPanelButtonTemplate")
  decrease:SetSize(24, 22); decrease:SetPoint("TOPRIGHT", -86, -12); decrease:SetText("-")
  local craftCount = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  craftCount:SetPoint("TOPRIGHT", -48, -16); craftCount:SetWidth(24); craftCount:SetJustifyH("CENTER")
  local increase = create("Button", nil, right, "UIPanelButtonTemplate")
  increase:SetSize(24, 22); increase:SetPoint("TOPRIGHT", -16, -12); increase:SetText("+")
  decrease:SetScript("OnClick", function()
    local recipe = self.model and self.model.recipes[1]
    if self.on_craft_count_changed and recipe then self.on_craft_count_changed(math.max(1, recipe.craft_count - 1)) end
  end)
  increase:SetScript("OnClick", function()
    local recipe = self.model and self.model.recipes[1]
    if self.on_craft_count_changed and recipe then self.on_craft_count_changed(recipe.craft_count + 1) end
  end)
  frame.craft_count = craftCount
  frame.detail = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  frame.detail:SetPoint("TOPLEFT", 16, -14); frame.detail:SetJustifyH("LEFT"); frame.detail:SetWidth(462)
  frame.status = right:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  frame.status:SetPoint("BOTTOMLEFT", 16, 14); frame.status:SetTextColor(1, .82, .1)
  local search = create("Button", nil, right, "UIPanelButtonTemplate")
  search:SetSize(130, 26); search:SetPoint("BOTTOMRIGHT", -16, 10)
  search:SetText("搜索拍卖行")
  search:SetScript("OnClick", function()
    if self.on_search and self.model and self.model.recipes[1] then self.on_search(self.model.recipes[1]) end
  end)
  frame.search = search
  frame:Hide()
  self.frame = frame
  return frame
end

function Panel:toggle(model)
  local frame = self:ensure_frame()
  if not frame then return end
  if frame:IsShown() then frame:Hide() else self:render(model); frame:Show() end
end

function Panel:render(model)
  self.model = model
  local frame = self:ensure_frame()
  if not frame or not model or not model.recipes[1] then return end
  local recipe = model.recipes[1]
  frame.craft_count:SetText(tostring(recipe.craft_count))
  local text = recipe.name .. "\n计划制作：" .. recipe.craft_count .. "\n\n"
  if recipe.market.complete then
    text = text .. "税后售价：" .. money(recipe.market.after_tax) .. "\n材料成本：" .. money(recipe.market.cost) .. "\n税后利润：" .. money(recipe.market.profit) .. "\n利润率：" .. string.format("%.2f%%", recipe.market.profit_rate or 0) .. "\n\n"
  else text = text .. "价格数据不完整\n\n" end
  text = text .. "材料（需求 / 库存 / 缺口）\n"
  for _, material in ipairs(recipe.material_list) do text = text .. material.name .. "  " .. material.required .. " / " .. material.available .. " / " .. material.missing .. "\n" end
  frame.detail:SetText(text)
end

function Panel:set_status(status)
  local frame = self:ensure_frame()
  if not frame then return end
  local labels = {
    ok = "已在 Auctionator 购物页生成临时清单",
    auction_house_closed = "请先打开拍卖行",
    unavailable = "Auctionator 购物接口不可用",
    nothing_to_buy = "当前没有需要采购的材料",
    incompatible = "无法创建 Auctionator 临时清单",
  }
  frame.status:SetText(labels[status] or tostring(status))
end

_G.AlchemyAdvisorProbePanel = Panel
return Panel
