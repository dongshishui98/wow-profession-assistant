local Panel = {}
Panel.__index = Panel

function Panel.material_scroll_top(detail_height)
  return -14 - (detail_height or 0) - 10
end

local function money(value)
  value = value or 0
  local sign = value < 0 and "-" or ""
  value = math.abs(value)
  local gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t"
  local silver = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t"
  local copper = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"
  return sign .. string.format("%d%s %d%s %d%s", math.floor(value / 10000), gold, math.floor(value / 100) % 100, silver, value % 100, copper)
end

local function plain_money(value)
  value = value or 0
  local sign = value < 0 and "-" or ""
  value = math.abs(value)
  return sign .. string.format("%dg %ds %dc", math.floor(value / 10000), math.floor(value / 100) % 100, value % 100)
end

function Panel.format_timestamp(value)
  if type(value) ~= "number" then return "—" end
  return date("%Y-%m-%d %H:%M:%S", value)
end

local function market_value(recipe, key)
  if not recipe.market or not recipe.market.complete or recipe.market[key] == nil then return "--" end
  return money(recipe.market[key])
end

local function product_location_text(hints)
  if not hints or #hints == 0 then return "\n制成品库存：|cffaaaaaa当前账号未记录该制成品库存|r\n" end
  local labels = {
    direct = "|cff55ee91本角色背包：可直接使用|r",
    retrieve = "|cffffff55本角色银行：请去银行取出|r",
    transfer = "|cff55bbff其他角色背包：请调取|r",
    withdraw_transfer = "|cffffaa33其他角色银行：先取银行再寄送|r",
    mail = "|cff99bbcc邮件在途|r",
  }
  local lines = { "\n制成品库存：" }
  for _, hint in ipairs(hints) do
    lines[#lines + 1] = string.format("%s × %d  %s", hint.owner_label or "未知角色", hint.quantity or 0, labels[hint.status] or "")
  end
  return table.concat(lines, "\n") .. "\n"
end

function Panel.new(environment)
  return setmetatable({ environment = environment, craft_count = 1 }, Panel)
end

function Panel.format_material_allocation(allocation)
  local result = { title = string.format("%s（需求 %s / 可调度 %s / 缺口 %s）", allocation.name, allocation.required, allocation.available, allocation.missing), rows = {} }
  for _, row in ipairs(allocation.rows or {}) do
    result.rows[#result.rows + 1] = {
      owner_label = row.owner_label, bags = row.bags == nil and "--" or tostring(row.bags),
      bank = row.bank == nil and "--" or tostring(row.bank), mail = row.mail == nil and "--" or tostring(row.mail),
      captured_at = row.captured_at,
      subtotal = tostring(row.subtotal or 0),
    }
  end
  return result
end

function Panel.format_recipe_row(recipe, sort_mode)
  if sort_mode == "investment_profit" then
    local investment = recipe.investment or { craft_count = 0, net_profit = 0 }
    return { first = tostring(investment.craft_count or 0), second = plain_money(recipe.market and recipe.market.profit or 0), third = plain_money(investment.net_profit or 0) }
  end
  return { first = market_value(recipe, "after_tax"), second = market_value(recipe, "profit"), third = recipe.market and recipe.market.profit_rate and string.format("%.2f%%", recipe.market.profit_rate) or "--" }
end

function Panel:ensure_frame()
  if self.frame then return self.frame end
  local create = self.environment.create_frame
  if type(create) ~= "function" then return nil end
  local frame = create("Frame", "AlchemyAdvisorProbePanel", self.environment.parent, "BackdropTemplate")
  frame:SetSize(1120, 560)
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
  left:SetPoint("TOPLEFT", 14, -82); left:SetSize(490, 460)
  left:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  local listTitle = left:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  listTitle:SetPoint("TOPLEFT", 12, -12); listTitle:SetText("配方")
  local columns = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  columns:SetPoint("TOPRIGHT", -12, -14)
  frame.columns = columns
  local filter = create("Button", nil, left, "UIPanelButtonTemplate")
  filter:SetSize(92, 22); filter:SetPoint("TOPLEFT", 12, -7)
  filter:SetScript("OnClick", function()
    if not self.model then return end
    if self.on_filter_changed then
      self.on_filter_changed(self.model.filter == "all" and "learned" or "all")
    end
  end)
  frame.filter = filter
  local sort = create("Button", nil, left, "UIPanelButtonTemplate")
  sort:SetSize(116, 22); sort:SetPoint("LEFT", filter, "RIGHT", 6, 0)
  sort:SetScript("OnClick", function()
    local modes = { "profit_rate", "after_tax_profit", "investment_profit" }
    local current = self.model and self.model.sort_mode or modes[1]
    for index, mode in ipairs(modes) do
      if mode == current and self.on_sort_mode_changed then self.on_sort_mode_changed(modes[index % #modes + 1]); return end
    end
  end)
  frame.sort = sort
  local investment_label = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  investment_label:SetPoint("TOPLEFT", 12, -34); investment_label:SetText("投入金额")
  local investment = create("EditBox", nil, left, "InputBoxTemplate")
  investment:SetSize(60, 20); investment:SetPoint("LEFT", investment_label, "RIGHT", 8, 0); investment:SetAutoFocus(false); investment:SetNumeric(true)
  investment:SetScript("OnEnterPressed", function(box)
    if self.on_investment_changed then self.on_investment_changed(tonumber(box:GetText()) or 0) end
    box:ClearFocus()
  end)
  local investment_unit = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  investment_unit:SetPoint("LEFT", investment, "RIGHT", 5, 0); investment_unit:SetText("金")
  frame.investment = investment
  local price_timestamp = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  price_timestamp:SetPoint("TOPLEFT", 12, -55); price_timestamp:SetTextColor(.5, .5, .5)
  frame.price_timestamp = price_timestamp
  frame.recipe_rows = {}
  for index = 1, 10 do
    local row = create("Button", nil, left, "BackdropTemplate")
    row:SetSize(460, 34); row:SetPoint("TOPLEFT", 12, -78 - (index - 1) * 37)
    row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    row:SetBackdropColor(0, 0, 0, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30); row.icon:SetPoint("LEFT", 2, 0)
    row.name_text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name_text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0); row.name_text:SetWidth(160); row.name_text:SetJustifyH("LEFT")
    row.sale_text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sale_text:SetPoint("LEFT", row, "LEFT", 202, 0); row.sale_text:SetWidth(82); row.sale_text:SetJustifyH("RIGHT")
    row.profit_text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.profit_text:SetPoint("LEFT", row, "LEFT", 292, 0); row.profit_text:SetWidth(82); row.profit_text:SetJustifyH("RIGHT")
    row.rate_text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.rate_text:SetPoint("LEFT", row, "LEFT", 382, 0); row.rate_text:SetWidth(70); row.rate_text:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(button)
      if not button.selected then button:SetBackdropColor(1, .82, .1, .10) end
    end)
    row:SetScript("OnLeave", function(button)
      if not button.selected then button:SetBackdropColor(0, 0, 0, 0) end
    end)
    row:SetScript("OnClick", function(button)
      if self.on_recipe_selected and button.recipe_id then self.on_recipe_selected(button.recipe_id) end
    end)
    row:Hide()
    frame.recipe_rows[index] = row
  end

  local right = create("Frame", nil, frame, "BackdropTemplate")
  right:SetPoint("TOPLEFT", 518, -82); right:SetSize(588, 460)
  right:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  local decrease = create("Button", nil, right, "UIPanelButtonTemplate")
  decrease:SetSize(24, 22); decrease:SetPoint("TOPRIGHT", -86, -12); decrease:SetText("-")
  local craftCount = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  craftCount:SetPoint("TOPRIGHT", -48, -16); craftCount:SetWidth(24); craftCount:SetJustifyH("CENTER")
  local increase = create("Button", nil, right, "UIPanelButtonTemplate")
  increase:SetSize(24, 22); increase:SetPoint("TOPRIGHT", -16, -12); increase:SetText("+")
  decrease:SetScript("OnClick", function()
    local recipe = self:selected_recipe()
    if self.on_craft_count_changed and recipe then self.on_craft_count_changed(math.max(1, recipe.craft_count - 1)) end
  end)
  increase:SetScript("OnClick", function()
    local recipe = self:selected_recipe()
    if self.on_craft_count_changed and recipe then self.on_craft_count_changed(recipe.craft_count + 1) end
  end)
  frame.craft_count = craftCount
  frame.detail = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  frame.detail:SetPoint("TOPLEFT", 16, -14); frame.detail:SetJustifyH("LEFT"); frame.detail:SetWidth(550)
  local scroll = create("ScrollFrame", nil, right, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, Panel.material_scroll_top(0)); scroll:SetPoint("BOTTOMRIGHT", -28, 44)
  local content = create("Frame", nil, scroll)
  content:SetSize(530, 1); scroll:SetScrollChild(content)
  frame.material_scroll, frame.material_content, frame.material_lines = scroll, content, {}
  frame.status = right:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  frame.status:SetPoint("BOTTOMLEFT", 16, 14); frame.status:SetTextColor(1, .82, .1)
  local search = create("Button", nil, right, "UIPanelButtonTemplate")
  search:SetSize(130, 26); search:SetPoint("BOTTOMRIGHT", -16, 10)
  search:SetText("搜索拍卖行")
  search:SetScript("OnClick", function()
    local recipe = self:selected_recipe()
    if self.on_search and recipe then self.on_search(recipe) end
  end)
  frame.search = search
  local full_scan = create("Button", nil, right, "UIPanelButtonTemplate")
  full_scan:SetSize(166, 26); full_scan:SetPoint("RIGHT", search, "LEFT", -8, 0)
  full_scan:SetText("刷新完整价格")
  full_scan:SetScript("OnClick", function()
    if self.on_full_scan_requested then self.on_full_scan_requested() end
  end)
  frame.full_scan = full_scan
  frame:Hide()
  self.frame = frame
  return frame
end

function Panel:selected_recipe()
  if not self.model then return nil end
  for _, recipe in ipairs(self.model.recipes or {}) do
    if recipe.recipe_id == self.model.selected_recipe_id then return recipe end
  end
  return self.model.recipes and self.model.recipes[1] or nil
end

function Panel:render_material_allocations(frame, materials)
  local content = frame.material_content
  if not content then return end
  local line_index, y = 0, -4
  local function line()
    line_index = line_index + 1
    local row = frame.material_lines[line_index]
    if not row then
      row = {}
      for column = 1, 5 do
        row[column] = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row[column]:SetJustifyH(column == 1 and "LEFT" or "RIGHT")
      end
      row.timestamp = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      row.timestamp:SetJustifyH("LEFT")
      row.timestamp:SetTextColor(.5, .5, .5)
      frame.material_lines[line_index] = row
    end
    for _, text in ipairs(row) do text:Show() end
    return row
  end
  local function place(row, values, color, height, captured_at)
    local offsets, widths = { 0, 242, 308, 374, 440 }, { 232, 58, 58, 58, 72 }
    for column = 1, 5 do
      local text = row[column]
      text:ClearAllPoints(); text:SetPoint("TOPLEFT", content, "TOPLEFT", offsets[column], y)
      text:SetWidth(widths[column]); text:SetText(values[column] or "")
      if color then text:SetTextColor(color[1], color[2], color[3]) else text:SetTextColor(1, 1, 1) end
    end
    row.timestamp:Hide()
    if height and height > 18 then
      row.timestamp:ClearAllPoints(); row.timestamp:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y - 13)
      row.timestamp:SetWidth(232); row.timestamp:SetText(Panel.format_timestamp(captured_at)); row.timestamp:Show()
    end
    y = y - (height or 18)
  end
  for _, material in ipairs(materials or {}) do
    local allocation = Panel.format_material_allocation(material.allocation or material)
    place(line(), { allocation.title, "", "", "", "" }, { 1, .82, .1 })
    place(line(), { "角色", "背包", "银行", "邮件", "小计" }, { .65, .65, .65 })
    for _, row in ipairs(allocation.rows) do
      place(line(), { row.owner_label, row.bags, row.bank, row.mail, row.subtotal }, nil, 30, row.captured_at)
    end
    y = y - 6
  end
  for index = line_index + 1, #frame.material_lines do
    for _, text in ipairs(frame.material_lines[index]) do text:Hide() end
    frame.material_lines[index].timestamp:Hide()
  end
  content:SetHeight(math.max(1, -y + 8))
end

function Panel:toggle(model)
  local frame = self:ensure_frame()
  if not frame then return end
  if frame:IsShown() then frame:Hide() else self:render(model); frame:Show() end
end

function Panel:render(model)
  self.model = model
  local frame = self:ensure_frame()
  if not frame or not model then return end
  frame.filter:SetText(model.filter == "all" and "全部配方 ▼" or "仅已学 ▼")
  local sort_labels = { profit_rate = "按利润率 ▼", after_tax_profit = "按税后利润 ▼", investment_profit = "按投入净利 ▼" }
  frame.sort:SetText(sort_labels[model.sort_mode] or sort_labels.profit_rate)
  frame.investment:SetText(string.format("%.2f", (model.investment_copper or 0) / 10000):gsub("%.00$", ""))
  frame.price_timestamp:SetText(Panel.format_timestamp(model.price_read_at))
  if model.sort_mode == "investment_profit" then
    frame.columns:SetText("预算可制    税后利润    投入净利")
  else
    frame.columns:SetText("税后售价    税后利润    利润率")
  end
  for index, row in ipairs(frame.recipe_rows) do
    local listed = model.recipes[index]
    if listed then
      row.recipe_id = listed.recipe_id
      row.selected = listed.recipe_id == model.selected_recipe_id
      row.icon:SetTexture(listed.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      row.name_text:SetText(listed.name)
      local values = Panel.format_recipe_row(listed, model.sort_mode)
      row.sale_text:SetText(values.first)
      row.profit_text:SetText(values.second)
      row.rate_text:SetText(values.third)
      row:SetAlpha(listed.learned and 1 or .5)
      row:SetBackdropColor(row.selected and 1 or 0, row.selected and .82 or 0, row.selected and .1 or 0, row.selected and .18 or 0)
      row:Show()
    else
      row.recipe_id = nil
      row.selected = false
      row:Hide()
    end
  end
  local recipe = self:selected_recipe()
  if not recipe then
    frame.detail:SetText(model.status == "unavailable" and "配方数据暂不可用" or "没有符合当前筛选条件的配方")
    frame.material_scroll:Hide()
    frame.search:SetEnabled(false)
    return
  end
  frame.craft_count:SetText(tostring(recipe.craft_count))
  local text = recipe.name .. "\n计划制作：" .. recipe.craft_count .. "\n"
  if recipe.market.complete then
    text = text .. "税后售价：" .. money(recipe.market.after_tax) .. "\n材料成本：" .. money(recipe.market.cost) .. "\n税后利润：" .. money(recipe.market.profit) .. "\n利润率：" .. string.format("%.2f%%", recipe.market.profit_rate or 0) .. "\n\n"
  else text = text .. "价格数据不完整\n\n" end
  text = text .. product_location_text(recipe.product_locations)
  if not recipe.learned then text = text .. "\n配方获取：该版本暂无来源数据\n该配方尚未由账号角色学会" end
  frame.detail:SetText(text)
  frame.material_scroll:ClearAllPoints()
  frame.material_scroll:SetPoint("TOPLEFT", 12, Panel.material_scroll_top(frame.detail:GetStringHeight()))
  frame.material_scroll:SetPoint("BOTTOMRIGHT", -28, 44)
  frame.material_scroll:Show()
  self:render_material_allocations(frame, recipe.material_list)
  frame.search:SetEnabled(recipe.can_search_auction_house == true)
  frame.search:SetText(recipe.can_search_auction_house == true and "搜索拍卖行" or "尚未学会")
end

function Panel:set_status(status)
  local frame = self:ensure_frame()
  if not frame then return end
  local labels = {
    ok = "已在 Auctionator 购物页生成临时清单",
    full_scan_requested = "已请求 Auctionator 完整扫描",
    cooldown = "等待 Auctionator 扫描冷却",
    auction_house_closed = "请先打开拍卖行",
    unavailable = "Auctionator 购物接口不可用",
    nothing_to_buy = "当前没有需要采购的材料",
    incompatible = "无法创建 Auctionator 临时清单",
    recipe_not_learned = "该配方尚未由账号角色学会",
  }
  frame.status:SetText(labels[status] or tostring(status))
end

_G.AlchemyAdvisorProbePanel = Panel
return Panel
