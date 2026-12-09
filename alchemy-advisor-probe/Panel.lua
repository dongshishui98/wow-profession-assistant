local Panel = {}
Panel.__index = Panel

Panel.layout = {
  frame_width = 1120,
  frame_height = 708,
  column_height = 608,
  recipe_row_count = 14,
  frame_strata = "FULLSCREEN_DIALOG",
  background_alpha = 1,
  background_texture = "Interface\\Buttons\\WHITE8X8",
}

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

function Panel.asset_overview_lines(model)
  model = model or {}
  local topbar = model.topbar or {}
  local state = model.status
  if state == "unavailable" then return { "资产数据不可用：尚未读取到兼容的角色资产快照" } end
  if state == "incompatible" then return { "资产数据不兼容：请更新依赖后重新扫描" } end
  local unvalued = topbar.unvalued or {}
  local lines = {
    "总资产：" .. plain_money(topbar.total_asset_value),
    "现金：" .. plain_money(topbar.cash) .. "  在售一口价：" .. plain_money(topbar.auction_value),
    "背包：" .. plain_money(topbar.bags_value) .. "  银行：" .. plain_money(topbar.bank_value) .. "  邮件：" .. plain_money(topbar.mail_value),
  }
  if (unvalued.kind_count or 0) > 0 then lines[#lines + 1] = "待扫描：" .. unvalued.kind_count .. " 种核心物品" end
  if state == "partial" then lines[#lines + 1] = "资产数据不完整；请查看来源状态" end
  return lines
end

function Panel.asset_item_line(item)
  item = item or {}
  return {
    name = item.name or ("物品 #" .. tostring(item.item_id or "?")), quantity = tostring(item.quantity or 0),
    price = item.pricing_state == "unvalued" and "待扫描" or plain_money(item.unit_price),
    value = item.pricing_state == "unvalued" and "—" or plain_money(item.current_value),
    auctions = tostring(item.auction_quantity or 0),
  }
end

function Panel.asset_hover_point(points, cursor_x, width)
  if type(points) ~= "table" or #points == 0 then return nil end
  width = tonumber(width) or 1
  if width <= 0 then width = 1 end
  local first, last = points[1].timestamp, points[#points].timestamp
  if type(first) ~= "number" or type(last) ~= "number" then return points[1] end
  local target = first + (last - first) * math.max(0, math.min(1, (tonumber(cursor_x) or 0) / width))
  local closest = points[1]
  for _, point in ipairs(points) do
    if math.abs(point.timestamp - target) < math.abs(closest.timestamp - target) then closest = point end
  end
  return closest
end

local function market_value(recipe, key)
  if not recipe.market or not recipe.market.complete or recipe.market[key] == nil then return "--" end
  return money(recipe.market[key])
end

function Panel.new(environment)
  return setmetatable({ environment = environment, craft_count = 1, expanded_source_kinds = {}, asset_expanded_owners = {} }, Panel)
end

function Panel:asset_owner_expanded(character)
  if not character then return false end
  local override = self.asset_expanded_owners[character.owner_id]
  return override == nil and character.expanded == true or override == true
end

function Panel:toggle_asset_owner(owner_id)
  if owner_id == nil then return end
  local current = false
  for _, character in ipairs((self.asset_model and self.asset_model.characters) or {}) do
    if character.owner_id == owner_id then current = self:asset_owner_expanded(character); break end
  end
  self.asset_expanded_owners[owner_id] = not current
end

function Panel.source_container(panel_frame)
  return panel_frame and panel_frame.detail_container
end

function Panel.source_group_action_label(expanded, count)
  if type(count) ~= "number" or count < 2 then return nil end
  return expanded and "收起" or "展开"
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

function Panel.format_product_allocation(allocation)
  allocation = allocation or { name = "未知制成品", available = 0, rows = {} }
  return {
    heading = "制成品与库存（直接购入参考）",
    title = string.format("%s（可调度 %s）", allocation.name or "未知制成品", allocation.available or 0),
    rows = Panel.format_material_allocation(allocation).rows,
  }
end

function Panel.format_recipe_row(recipe, sort_mode)
  if sort_mode == "investment_profit" then
    local investment = recipe.investment or { craft_count = 0, net_profit = 0 }
    return { first = tostring(investment.craft_count or 0), second = plain_money(recipe.market and recipe.market.profit or 0), third = plain_money(investment.net_profit or 0) }
  end
  return { first = market_value(recipe, "after_tax"), second = market_value(recipe, "profit"), third = recipe.market and recipe.market.profit_rate and string.format("%.2f%%", recipe.market.profit_rate) or "--" }
end

function Panel.format_recipe_source_lines(recipe_sources)
  if type(recipe_sources) ~= "table" then return {} end
  if type(recipe_sources.formula_item_id) ~= "number" then return { { text = "配方获取：暂无来源资料" } } end
  local lines = { { text = "图纸 #" .. recipe_sources.formula_item_id } }
  local market_labels = {
    in_stock = "拍卖行：有货 " .. money(recipe_sources.market and recipe_sources.market.lowest_price),
    needs_scan = "拍卖行：待确认（请先完整扫描拍卖行）",
    out_of_stock_after_scan = "拍卖行：扫描后无货",
    unavailable = "拍卖行：未接入 Auctionator",
  }
  lines[#lines + 1] = { text = market_labels[recipe_sources.market and recipe_sources.market.state] or "拍卖行：待确认（请先完整扫描拍卖行）" }
  local labels = { vendor = "商人购买", drop = "掉落", container = "容器/板条箱图纸", quest_reward = "任务奖励", trainer = "训练师" }
  for _, source in ipairs(recipe_sources.sources or {}) do
    local location = source.npc_name or "未知来源"
    if source.map_id and source.x and source.y then
      local map_label = source.map_name or tostring(source.map_id or "未知地图")
      location = location .. string.format("（%s %.1f, %.1f）", map_label, source.x, source.y)
    end
    local provenance = type(source.provenance) == "table" and table.concat(source.provenance, " + ") or ""
    lines[#lines + 1] = { text = (labels[source.kind] or source.kind) .. "：" .. location .. (provenance ~= "" and " [" .. provenance .. "]" or ""), source = source }
  end
  return lines
end

function Panel:ensure_frame()
  if self.frame then return self.frame end
  local create = self.environment.create_frame
  if type(create) ~= "function" then return nil end
  local frame = create("Frame", "AlchemyAdvisorProbePanel", self.environment.parent, "BackdropTemplate")
  frame:SetSize(Panel.layout.frame_width, Panel.layout.frame_height)
  frame:SetFrameStrata(Panel.layout.frame_strata)
  frame:SetPoint("CENTER")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetBackdrop({ bgFile = Panel.layout.background_texture, edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16 })
  frame:SetBackdropColor(.06, .04, .02, Panel.layout.background_alpha)

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 18, -14)
  title:SetText("专业加工助手")
  local close = create("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  frame.tabs = {}
  for index, tab_info in ipairs({
    { key = "alchemy", name = "炼金术" }, { key = "blacksmithing", name = "锻造" },
    { key = "enchanting", name = "附魔" }, { key = "engineering", name = "工程学" },
    { key = "leatherworking", name = "制皮" }, { key = "tailoring", name = "裁缝" },
    { key = "cooking", name = "烹饪" }, { key = "first_aid", name = "急救" }, { key = "poison", name = "毒药" },
  }) do
    local tab = create("Button", nil, frame, "UIPanelButtonTemplate")
    tab:SetSize(78, 24)
    tab:SetPoint("TOPLEFT", 14 + (index - 1) * 87, -48)
    tab:SetText(tab_info.name)
    tab.profession_key = tab_info.key
    tab:SetScript("OnClick", function(button)
      if self.on_profession_selected then self.on_profession_selected(button.profession_key) end
    end)
    frame.tabs[index] = tab
  end
  local asset_tab = create("Button", nil, frame, "UIPanelButtonTemplate")
  asset_tab:SetSize(78, 24); asset_tab:SetPoint("TOPRIGHT", -18, -48); asset_tab:SetText("资产")
  asset_tab:SetScript("OnClick", function()
    if self.on_asset_selected then self.on_asset_selected() end
  end)
  frame.asset_tab = asset_tab
  local left = create("Frame", nil, frame, "BackdropTemplate")
  left:SetPoint("TOPLEFT", 14, -82); left:SetSize(490, Panel.layout.column_height)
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
  local max_crafts_label = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  max_crafts_label:SetPoint("LEFT", investment_unit, "RIGHT", 12, 0); max_crafts_label:SetText("最多制作")
  local max_crafts = create("EditBox", nil, left, "InputBoxTemplate")
  max_crafts:SetSize(40, 20); max_crafts:SetPoint("LEFT", max_crafts_label, "RIGHT", 6, 0); max_crafts:SetAutoFocus(false); max_crafts:SetNumeric(true)
  max_crafts:SetScript("OnEnterPressed", function(box)
    if self.on_max_crafts_changed then self.on_max_crafts_changed(tonumber(box:GetText())) end
    box:ClearFocus()
  end)
  frame.max_crafts = max_crafts
  local price_timestamp = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  price_timestamp:SetPoint("TOPLEFT", 12, -55); price_timestamp:SetTextColor(.5, .5, .5)
  frame.price_timestamp = price_timestamp
  frame.recipe_rows = {}
  for index = 1, Panel.layout.recipe_row_count do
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
  right:SetPoint("TOPLEFT", 518, -82); right:SetSize(588, Panel.layout.column_height)
  right:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  frame.detail_container = right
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
  right.source_lines, right.source_actions = {}, {}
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
  self:ensure_asset_frames(frame)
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

function Panel:ensure_asset_frames(frame)
  if frame.asset_left then return end
  local create = self.environment.create_frame
  if type(create) ~= "function" then return end
  local overview = create("Frame", nil, frame, "BackdropTemplate")
  overview:SetPoint("TOPLEFT", 14, -80); overview:SetSize(1092, 78)
  overview:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  overview.lines = {}
  for index = 1, 5 do
    local text = overview:CreateFontString(nil, "OVERLAY", index == 1 and "GameFontHighlight" or "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 14, -8 - (index - 1) * 14); text:SetJustifyH("LEFT"); text:SetWidth(1060)
    overview.lines[index] = text
  end
  frame.asset_overview = overview

  local left = create("Frame", nil, frame, "BackdropTemplate")
  left:SetPoint("TOPLEFT", 14, -166); left:SetSize(600, 524)
  left:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  local title = left:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOPLEFT", 12, -12); title:SetText("角色资产（数量 / 最低单价 / 货值 / 挂单）")
  left.title, left.rows = title, {}
  frame.asset_left = left

  local right = create("Frame", nil, frame, "BackdropTemplate")
  right:SetPoint("TOPLEFT", 628, -166); right:SetSize(478, 524)
  right:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
  local detail = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  detail:SetPoint("TOPLEFT", 14, -14); detail:SetWidth(448); detail:SetJustifyH("LEFT")
  local chart = create("Frame", nil, right, "BackdropTemplate")
  chart:SetPoint("TOPLEFT", 14, -150); chart:SetSize(448, 180)
  chart:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 8 })
  chart:SetBackdropColor(0, 0, 0, .22)
  chart.label = chart:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  chart.label:SetPoint("TOPLEFT", 8, -8); chart.label:SetWidth(432); chart.label:SetJustifyH("LEFT")
  chart.hover = chart:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  chart.hover:SetPoint("BOTTOMLEFT", 8, 8); chart.hover:SetWidth(432); chart.hover:SetJustifyH("LEFT")
  chart:SetScript("OnEnter", function(widget) self:render_asset_hover(widget, 0) end)
  chart:SetScript("OnMouseMove", function(widget)
    local x = type(GetCursorPosition) == "function" and GetCursorPosition() or 0
    self:render_asset_hover(widget, x % 448)
  end)
  right.detail, right.chart = detail, chart
  frame.asset_right = right
  overview:Hide(); left:Hide(); right:Hide()
end

function Panel:asset_selected_item()
  if self.asset_selected_override then return self.asset_selected_override end
  local selected_id = self.asset_selected_item_id
  if not selected_id then return nil end
  for _, character in ipairs((self.asset_model and self.asset_model.characters) or {}) do
    for _, group in ipairs(character.groups or {}) do
      for _, item in ipairs(group.items or {}) do if item.item_id == selected_id then return item end end
    end
    for _, item in ipairs(character.unvalued_items or {}) do if item.item_id == selected_id then return item end end
  end
end

function Panel:render_asset_hover(chart, cursor_x)
  local item = self:asset_selected_item()
  local point = item and Panel.asset_hover_point(item.history and item.history.hover_points, cursor_x, 448)
  if not point then chart.hover:SetText("暂无可显示的价格历史") return end
  local kind = point.kind == "weekly_average" and "weekly 周均" or "raw 扫描"
  chart.hover:SetText(Panel.format_timestamp(point.timestamp) .. "  " .. plain_money(point.price) .. "  " .. kind)
end

function Panel:render_asset(model)
  self.asset_model, self.model = model, model
  local frame = self:ensure_frame()
  if not frame or not frame.asset_left then return end
  frame.asset_overview:Show(); frame.asset_left:Show(); frame.asset_right:Show()
  frame.filter:Hide(); frame.sort:Hide(); frame.investment:Hide(); frame.max_crafts:Hide(); frame.price_timestamp:Hide()
  for _, row in ipairs(frame.recipe_rows) do row:Hide() end
  frame.detail_container:Hide()
  for _, tab in ipairs(frame.tabs) do tab:UnlockHighlight() end
  frame.asset_tab:LockHighlight()
  local overview = Panel.asset_overview_lines(model)
  for index, line in ipairs(frame.asset_overview.lines) do line:SetText(overview[index] or ""); if overview[index] then line:Show() else line:Hide() end end
  local row_index, y = 0, -36
  local function add_row(text, item, owner_id, muted)
    row_index = row_index + 1
    local row = frame.asset_left.rows[row_index]
    if not row then
      row = self.environment.create_frame("Button", nil, frame.asset_left, "BackdropTemplate")
      row:SetSize(576, 20); row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
      row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.text:SetPoint("LEFT", 4, 0); row.text:SetWidth(568); row.text:SetJustifyH("LEFT")
      row:SetScript("OnClick", function(button)
        if button.owner_id then self:toggle_asset_owner(button.owner_id)
        elseif button.item_id then
          self.asset_selected_item_id, self.asset_selected_override = button.item_id, button.asset_item
          if self.on_asset_item_selected then self.on_asset_item_selected(button.item_id) end
        end
        self:render_asset(self.asset_model)
      end)
      frame.asset_left.rows[row_index] = row
    end
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", 12, y); row.text:SetText(text); row.item_id, row.owner_id, row.asset_item = item and item.item_id or nil, owner_id, item
    row:SetAlpha(muted and .62 or 1); row:Show(); y = y - 22
  end
  if model.status == "unavailable" or model.status == "incompatible" then
    add_row("没有可安全显示的资产数据", nil, nil, true)
  else
    for _, character in ipairs(model.characters or {}) do
      local expanded = self:asset_owner_expanded(character)
      add_row((expanded and "▼ " or "▶ ") .. character.owner_label .. "  " .. plain_money(character.preview and character.preview.total_value), nil, character.owner_id)
      if expanded then
        for _, group in ipairs(character.groups or {}) do
          add_row("  " .. ({ materials = "材料", products = "制成品", consumables = "消耗品", other = "其他" })[group.kind] .. "：" .. plain_money(group.value), nil, nil, true)
          for _, item in ipairs(group.items or {}) do
            local line = Panel.asset_item_line(item)
            add_row("    " .. line.name .. " ×" .. line.quantity .. "  " .. line.price .. "  " .. line.value .. "  挂单 " .. line.auctions, item)
          end
        end
        if #(character.unvalued_items or {}) > 0 then
          add_row("  待扫描核心物品（展开后请完整扫描拍卖行）", nil, nil, true)
          for _, item in ipairs(character.unvalued_items) do add_row("    " .. (item.name or "未知物品") .. " ×" .. tostring(item.quantity or 0) .. "  待扫描", item, nil, true) end
        end
      end
    end
    add_row("近7日涨幅前5（点击查看曲线）", nil, nil, true)
    for _, mover in ipairs(model.movers and model.movers.gainers or {}) do
      add_row("  ↑ " .. (mover.name or ("#" .. mover.item_id)) .. string.format(" +%.1f%%", mover.change_percent), mover)
    end
    add_row("近7日跌幅前5（点击查看曲线）", nil, nil, true)
    for _, mover in ipairs(model.movers and model.movers.losers or {}) do
      add_row("  ↓ " .. (mover.name or ("#" .. mover.item_id)) .. string.format(" %.1f%%", mover.change_percent), mover)
    end
  end
  for index = row_index + 1, #frame.asset_left.rows do frame.asset_left.rows[index]:Hide() end
  local item = self:asset_selected_item()
  if not item then
    frame.asset_right.detail:SetText("选择左侧物品以查看背包/银行/邮件/挂单来源与价格历史")
    frame.asset_right.chart.label:SetText("价格曲线：暂无选择")
    frame.asset_right.chart.hover:SetText("")
  else
    local pricing_state = item.pricing_state or (item.last_price and "historical") or "unvalued"
    local unit_price = item.unit_price or item.last_price
    local source = item.source_distribution or {}
    local source_text = {}
    for _, key in ipairs({ "bags", "character_bank", "mail", "auctions" }) do
      local value = source[key]
      if type(value) == "table" then value = value.quantity end
      source_text[#source_text + 1] = ({ bags = "背包", character_bank = "银行", mail = "邮件", auctions = "挂单" })[key] .. "：" .. tostring(value or 0)
    end
    frame.asset_right.detail:SetText((item.name or "未知物品") .. "\n定价状态：" .. (pricing_state == "unvalued" and "待扫描" or pricing_state) .. "\n最低单价：" .. (pricing_state == "unvalued" and "待扫描" or plain_money(unit_price)) .. "\n当前货值：" .. (type(item.current_value) == "number" and plain_money(item.current_value) or "—") .. "\n" .. table.concat(source_text, "  "))
    frame.asset_right.chart.label:SetText("价格曲线：" .. #(item.history and item.history.hover_points or {}) .. " 个点（移动鼠标查看 raw/weekly）")
    self:render_asset_hover(frame.asset_right.chart, 0)
  end
end

function Panel:render_recipe_sources(frame, recipe, detail_height)
  if recipe.learned then
    for _, text in ipairs(frame.source_lines or {}) do text:Hide() end
    for _, button in ipairs(frame.source_actions or {}) do button:Hide() end
    return 0
  end
  local y, index, action_index = -14 - detail_height - 8, 0, 0
  local function action(label, anchor_y, handler, right_offset)
    action_index = action_index + 1
    local button = frame.source_actions[action_index]
    if not button then
      button = self.environment.create_frame("Button", nil, frame, "UIPanelButtonTemplate")
      button:SetSize(56, 17)
      frame.source_actions[action_index] = button
    end
    button:ClearAllPoints(); button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", right_offset or -24, anchor_y + 2)
    button:SetText(label); button:SetScript("OnClick", handler); button:Show()
  end
  local groups = {}
  for _, source in ipairs((recipe.recipe_sources and recipe.recipe_sources.sources) or {}) do
    groups[source.kind] = groups[source.kind] or {}
    groups[source.kind][#groups[source.kind] + 1] = source
  end
  local lines = Panel.format_recipe_source_lines({ formula_item_id = recipe.recipe_sources and recipe.recipe_sources.formula_item_id, market = recipe.recipe_sources and recipe.recipe_sources.market, sources = {} })
  for _, line in ipairs(lines) do
    index = index + 1
    local text = frame.source_lines[index]
      if not text then
      text = frame:GetParent() and frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      text:SetJustifyH("LEFT"); text:SetWidth(440); frame.source_lines[index] = text
    end
    text:ClearAllPoints(); text:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, y); text:SetText(line.text); text:Show()
    y = y - 18
  end
  for _, kind in ipairs({ "vendor", "drop", "container", "quest_reward", "trainer" }) do
    local sources = groups[kind]
    if sources then
    local key = tostring(recipe.recipe_id) .. ":" .. kind
    local visible_count = self.expanded_source_kinds[key] and #sources or math.min(1, #sources)
    for source_index = 1, visible_count do
      local source = sources[source_index]
      index = index + 1
      local text = frame.source_lines[index]
      if not text then text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); text:SetWidth(440); frame.source_lines[index] = text end
      text:ClearAllPoints(); text:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, y)
      local labels = { vendor = "商人购买", drop = "掉落", container = "容器/板条箱图纸", quest_reward = "任务奖励", trainer = "训练师" }
      local location = source.npc_name or "未知来源"
      if source.map_id and source.x and source.y then
        local map_label = source.map_name or tostring(source.map_id or "未知地图")
        location = location .. string.format("（%s %.1f, %.1f）", map_label, source.x, source.y)
      end
      local provenance = type(source.provenance) == "table" and table.concat(source.provenance, " + ") or ""
      text:SetText((labels[source.kind] or source.kind) .. "：" .. location .. (provenance ~= "" and " [" .. provenance .. "]" or ""))
      text:SetWidth(440); text:Show()
      if source.map_id and source.x and source.y then
        action("导航", y, function()
          if self.on_source_location_selected then self.on_source_location_selected(source) end
        end)
      end
      if source_index == 1 and #sources > 1 then
        action(Panel.source_group_action_label(self.expanded_source_kinds[key], #sources), y, function()
          self.expanded_source_kinds[key] = not self.expanded_source_kinds[key]
          self:render(self.model)
        end, -86)
      end
      y = y - 18
    end
    end
  end
  for line_index = index + 1, #frame.source_lines do frame.source_lines[line_index]:Hide() end
  for button_index = action_index + 1, #frame.source_actions do frame.source_actions[button_index]:Hide() end
  return -y - 14
end

function Panel:render_material_allocations(frame, materials, product_allocation)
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
  local function place(row, values, color, height, captured_at, full_width)
    local offsets, widths = { 0, 242, 308, 374, 440 }, { 232, 58, 58, 58, 72 }
    for column = 1, 5 do
      local text = row[column]
      text:ClearAllPoints(); text:SetPoint("TOPLEFT", content, "TOPLEFT", offsets[column], y)
      if full_width and column == 1 then
        text:SetWidth(520); text:SetText(values[1] or "")
      else
        text:SetWidth(widths[column]); text:SetText(full_width and "" or values[column] or "")
      end
      if color then text:SetTextColor(color[1], color[2], color[3]) else text:SetTextColor(1, 1, 1) end
    end
    row.timestamp:Hide()
    if height and height > 18 then
      row.timestamp:ClearAllPoints(); row.timestamp:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y - 13)
      row.timestamp:SetWidth(232); row.timestamp:SetText(Panel.format_timestamp(captured_at)); row.timestamp:Show()
    end
    y = y - (height or 18)
  end
  local function render_rows(allocation, colors)
    place(line(), { allocation.title }, colors.title, 18, nil, true)
    place(line(), { "角色", "背包", "银行", "邮件", "小计" }, { .65, .65, .65 })
    for _, row in ipairs(allocation.rows) do
      place(line(), { row.owner_label, row.bags, row.bank, row.mail, row.subtotal }, nil, 30, row.captured_at)
    end
    y = y - 6
  end
  for _, material in ipairs(materials or {}) do
    render_rows(Panel.format_material_allocation(material.allocation or material), { title = { 1, .82, .1 } })
  end
  local product = Panel.format_product_allocation(product_allocation)
  place(line(), { product.heading }, { .35, 1, .55 }, 18, nil, true)
  render_rows({ title = product.title, rows = product.rows }, { title = { .7, 1, .78 } })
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
  if model and model.page == "assets" then return self:render_asset(model) end
  self.model = model
  local frame = self:ensure_frame()
  if not frame or not model then return end
  if frame.asset_overview then frame.asset_overview:Hide(); frame.asset_left:Hide(); frame.asset_right:Hide() end
  frame.detail_container:Show(); frame.filter:Show(); frame.sort:Show(); frame.investment:Show(); frame.max_crafts:Show(); frame.price_timestamp:Show()
  if frame.asset_tab then frame.asset_tab:UnlockHighlight() end
  frame.filter:SetText(model.filter == "all" and "全部配方 ▼" or "仅已学 ▼")
  local sort_labels = { profit_rate = "按利润率 ▼", after_tax_profit = "按税后利润 ▼", investment_profit = "按投入净利 ▼" }
  frame.sort:SetText(sort_labels[model.sort_mode] or sort_labels.profit_rate)
  frame.investment:SetText(string.format("%.2f", (model.investment_copper or 0) / 10000):gsub("%.00$", ""))
  frame.max_crafts:SetText(tostring(model.max_crafts or 50))
  frame.price_timestamp:SetText(Panel.format_timestamp(model.price_read_at))
  local tabs_by_key = {}
  for _, tab_info in ipairs(model.professions or {}) do tabs_by_key[tab_info.key] = tab_info end
  for _, tab in ipairs(frame.tabs) do
    local tab_info = tabs_by_key[tab.profession_key] or { name = tab:GetText(), status = "unavailable", enabled = false }
    local label = tab_info.name or tab:GetText()
    if tab_info.secondary then label = label .. "·次级" end
    tab:SetText(label)
    tab:SetEnabled(tab_info.enabled == true)
    tab:SetAlpha(tab_info.status == "unavailable" and .35 or tab_info.status == "account" and .82 or 1)
    if model.profession and tab.profession_key == model.profession.key then tab:LockHighlight() else tab:UnlockHighlight() end
  end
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
    frame.detail:SetText(model.status == "unavailable" and "本账号没有角色已学该专业" or "没有符合当前筛选条件的配方")
    frame.material_scroll:Hide()
    frame.search:SetEnabled(false)
    return
  end
  frame.craft_count:SetText(tostring(recipe.craft_count))
  local text = recipe.name .. "\n计划制作：" .. recipe.craft_count .. "\n"
  local state = model.profession_state or {}
  local crafter = state.crafter
  if crafter then
    local role = state.status == "account" and "账号加工角色" or "加工角色"
    text = text .. role .. "：" .. (crafter.owner_label or "未知角色")
      .. "（技能 " .. tostring(crafter.skill_level or 0) .. "/" .. tostring(crafter.max_skill_level or 0) .. "）\n"
  end
  if recipe.market.complete then
    text = text .. "税后售价：" .. money(recipe.market.after_tax) .. "\n材料成本：" .. money(recipe.market.cost) .. "\n税后利润：" .. money(recipe.market.profit) .. "\n利润率：" .. string.format("%.2f%%", recipe.market.profit_rate or 0) .. "\n"
  else text = text .. "价格数据不完整\n" end
  text = text .. (recipe.learned and "已学配方" or "配方获取：")
  frame.detail:SetText(text)
  local source_height = self:render_recipe_sources(Panel.source_container(frame), recipe, frame.detail:GetStringHeight())
  frame.material_scroll:ClearAllPoints()
  frame.material_scroll:SetPoint("TOPLEFT", 12, Panel.material_scroll_top(frame.detail:GetStringHeight() + source_height))
  frame.material_scroll:SetPoint("BOTTOMRIGHT", -28, 44)
  frame.material_scroll:Show()
  self:render_material_allocations(frame, recipe.material_list, recipe.product_allocation)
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
