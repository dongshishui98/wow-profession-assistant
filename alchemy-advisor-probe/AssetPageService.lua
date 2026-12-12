local AssetService = _G.AlchemyAdvisorProbeAssetService or require("AssetService")

local AssetPageService = {}
local GROUP_ORDER = { "materials", "products", "consumables", "other" }
local PHYSICAL_SOURCES = { "bags", "character_bank", "mail" }

local function finite_positive(value)
  return type(value) == "number" and value > 0 and value < math.huge
end

local function sorted_values(values, less)
  local result = {}
  for _, value in pairs(values or {}) do result[#result + 1] = value end
  table.sort(result, less)
  return result
end

local function character_list(characters)
  if type(characters) ~= "table" then return {} end
  if #characters > 0 then return characters end
  return sorted_values(characters, function(left, right)
    return tostring(left.owner_id or left.owner_label or "") < tostring(right.owner_id or right.owner_label or "")
  end)
end

local function source_entries(source)
  local entries = {}
  for item_id, item in pairs(source or {}) do
    if type(item) == "number" then
      entries[#entries + 1] = { item_id = item_id, quantity = item }
    elseif type(item) == "table" then
      entries[#entries + 1] = item
    end
  end
  return entries
end

local function copy_history(history)
  local result = { raw_points = {}, weekly_averages = {}, hover_points = {} }
  for _, point in ipairs(history or {}) do
    if type(point) == "table" and finite_positive(point.price) then
      local timestamp = point.kind == "weekly_average" and point.ended_at or point.captured_at
      if type(timestamp) == "number" and timestamp >= 0 then
        local copy = { timestamp = timestamp, price = point.price, kind = point.kind or "scan" }
        if point.kind == "weekly_average" then
          copy.started_at, copy.ended_at, copy.sample_count = point.started_at, point.ended_at, point.sample_count
          result.weekly_averages[#result.weekly_averages + 1] = copy
        else
          copy.captured_at, copy.source = point.captured_at, point.source
          result.raw_points[#result.raw_points + 1] = copy
        end
        result.hover_points[#result.hover_points + 1] = copy
      end
    end
  end
  table.sort(result.raw_points, function(left, right) return left.timestamp < right.timestamp end)
  table.sort(result.weekly_averages, function(left, right) return left.timestamp < right.timestamp end)
  table.sort(result.hover_points, function(left, right) return left.timestamp < right.timestamp end)
  return result
end

local function copy_reference_history(history)
  local result = { raw_points = {}, weekly_averages = {}, hover_points = {} }
  for _, point in ipairs(history or {}) do
    if type(point) == "table" and point.source == "auctionator_history_reference"
      and finite_positive(point.price) and type(point.timestamp) == "number"
      and point.timestamp == point.timestamp and point.timestamp >= 0 and point.timestamp < math.huge then
      local copy = {
        timestamp = point.timestamp,
        price = point.price,
        kind = point.kind or "auctionator_reference",
        source = point.source,
      }
      result.raw_points[#result.raw_points + 1] = copy
      result.hover_points[#result.hover_points + 1] = copy
    end
  end
  table.sort(result.raw_points, function(left, right) return left.timestamp < right.timestamp end)
  table.sort(result.hover_points, function(left, right) return left.timestamp < right.timestamp end)
  return result
end

local function current_profession_present(snapshots, owner_id)
  for key, snapshot in pairs(snapshots or {}) do
    if type(snapshot) == "table" and snapshot.profession_key
      and (snapshot.owner_id == owner_id or key == owner_id) then return true end
  end
  return false
end

local function quote_for(valuations, item_id)
  local quote = valuations and valuations[item_id]
  if type(quote) == "table" and finite_positive(quote.unit_price_copper) then return quote end
end

local function add_snapshot_metadata(item_info, characters)
  for _, character in ipairs(characters) do
    for _, source_name in ipairs({ "bags", "bank", "character_bank", "mail", "auctions" }) do
      for _, item in ipairs(source_entries(character[source_name])) do
        if type(item.item_id) == "number" and item_info[item.item_id] == nil then
          item_info[item.item_id] = {
            item_id = item.item_id, name = item.name,
            item_class = item.item_class or item.class_name,
            item_subclass = item.item_subclass or item.subclass_name,
            class_name = item.class_name, subclass_name = item.subclass_name,
            tradable = item.tradable,
          }
        end
      end
    end
  end
end

local function summary_characters(characters)
  local result = {}
  for _, character in ipairs(characters) do
    result[#result + 1] = {
      owner_id = character.owner_id, owner_label = character.owner_label,
      cash = character.cash_copper or character.cash,
      mail_cash = character.mail_cash_copper or character.mail_cash,
      sources = {
        bags = character.bags, character_bank = character.character_bank or character.bank,
        mail = character.mail, auctions = character.auctions,
      },
    }
  end
  return result
end

local function build_character(character, input, item_info, summary, histories)
  local owner_id = character.owner_id or character.owner_label or "unknown"
  local by_id = {}
  local function add(source, item)
    local item_id, quantity = item.item_id, item.quantity
    if type(item_id) ~= "number" or type(quantity) ~= "number" or quantity <= 0 then return end
    local info = item_info[item_id] or { item_id = item_id }
    local kind = AssetService.classify_item(info)
    if kind == "ignored" then return end
    local row = by_id[item_id] or {
      item_id = item_id, name = info.name, kind = kind, quantity = 0, auction_quantity = 0,
      physical_quantity = 0, source_distribution = {}, current_value = 0,
    }
    by_id[item_id] = row
    row.quantity = row.quantity + quantity
    row.source_distribution[source] = (row.source_distribution[source] or 0) + quantity
    if source == "auctions" then
      row.auction_quantity = row.auction_quantity + quantity
      row.auction_value = (row.auction_value or 0) + (finite_positive(item.buyout_total) and item.buyout_total or 0)
    else
      row.physical_quantity = row.physical_quantity + quantity
    end
  end
  for _, source in ipairs(PHYSICAL_SOURCES) do
    local source_items = source == "character_bank" and (character.character_bank or character.bank) or character[source]
    for _, item in ipairs(source_entries(source_items)) do add(source, item) end
  end
  for _, item in ipairs(source_entries(character.auctions)) do add("auctions", item) end

  local groups = {}
  local unvalued_items = {}
  for _, row in pairs(by_id) do
    local valued = AssetService.is_valued_kind(row.kind)
    local latest = valued and AssetService.latest_price(histories[row.item_id]) or nil
    if not valued then
      row.pricing_state = "excluded"
    else
      local quote = quote_for(input.valuations, row.item_id)
      if quote then
        row.unit_price, row.pricing_state = quote.unit_price_copper, "latest"
        row.last_updated = quote.collected_at or quote.captured_at or input.captured_at
      elseif latest then
        row.unit_price, row.pricing_state, row.last_updated = latest.price, "historical", latest.kind == "weekly_average" and latest.ended_at or latest.captured_at
      elseif (row.auction_value or 0) > 0 then
        row.pricing_state = "listing"
      else
        row.pricing_state, row.last_updated = "unvalued", input.captured_at
      end
    end
    row.last_price = latest and latest.price or nil
    row.current_value = valued and ((row.unit_price and row.physical_quantity * row.unit_price or 0) + (row.auction_value or 0)) or 0
    local primary_history = valued and copy_history(histories[row.item_id]) or { raw_points = {}, weekly_averages = {}, hover_points = {} }
    row.history = {
      primary = primary_history,
      auctionator_reference = valued and copy_reference_history((input.auctionator_history or {})[row.item_id]) or { raw_points = {}, weekly_averages = {}, hover_points = {} },
      raw_points = primary_history.raw_points,
      weekly_averages = primary_history.weekly_averages,
      hover_points = primary_history.hover_points,
    }
    row.source_distribution = summary.item_sources[row.item_id] or row.source_distribution
    if valued and not row.unit_price and row.physical_quantity > 0 then
      local pending = {}
      for key, value in pairs(row) do pending[key] = value end
      pending.quantity, pending.auction_quantity, pending.auction_value, pending.current_value = row.physical_quantity, 0, 0, 0
      pending.pricing_state = "unvalued"
      pending.source_distribution = {}
      for _, source in ipairs(PHYSICAL_SOURCES) do
        if row.source_distribution[source] then pending.source_distribution[source] = row.source_distribution[source] end
      end
      unvalued_items[#unvalued_items + 1] = pending
    end
    groups[row.kind] = groups[row.kind] or { kind = row.kind, items = {}, value = 0, quantity = 0 }
    local group = groups[row.kind]
    group.items[#group.items + 1] = row
    group.quantity = group.quantity + row.quantity
    group.value = group.value + row.current_value
  end
  local has_profession = current_profession_present(input.profession_snapshots, owner_id)
  local ordered_groups = {}
  for _, kind in ipairs(GROUP_ORDER) do
    local group = groups[kind]
    if group then
      group.profession_priority = has_profession and (kind == "materials" or kind == "products")
      table.sort(group.items, function(left, right)
        if left.current_value ~= right.current_value then return left.current_value > right.current_value end
        return left.item_id < right.item_id
      end)
      ordered_groups[#ordered_groups + 1] = group
    end
  end
  table.sort(unvalued_items, function(left, right) return left.item_id < right.item_id end)
  return {
    owner_id = owner_id, owner_label = character.owner_label or owner_id,
    expanded = owner_id == input.current_owner_id, groups = ordered_groups,
    unvalued_items = unvalued_items,
    preview = {
      total_value = 0,
      cash = (finite_positive(character.cash_copper or character.cash) and (character.cash_copper or character.cash) or 0)
        + (finite_positive(character.mail_cash_copper or character.mail_cash) and (character.mail_cash_copper or character.mail_cash) or 0),
    },
  }
end

function AssetPageService.build_asset_page_model(input)
  input = type(input) == "table" and input or {}
  local snapshots = input.snapshots or input.asset_snapshots or {}
  local characters = character_list(snapshots.characters or input.characters)
  local item_info = {}
  for item_id, info in pairs(input.item_info or input.items or {}) do item_info[item_id] = info end
  add_snapshot_metadata(item_info, characters)
  local histories = input.asset_market_history or input.histories or {}
  local summary_valuations = {}
  for item_id, quote in pairs(input.valuations or {}) do
    if quote_for(input.valuations, item_id) then summary_valuations[item_id] = quote end
  end
  for item_id, history in pairs(histories) do
    if not quote_for(summary_valuations, item_id) then
      local latest = AssetService.latest_price(history)
      if latest then summary_valuations[item_id] = { unit_price_copper = latest.price } end
    end
  end
  local summary = AssetService.build_summary({
    characters = summary_characters(characters), items = item_info, valuations = summary_valuations,
  })
  local model = {
    status = snapshots.status or "unavailable", captured_at = snapshots.captured_at or input.captured_at,
    topbar = summary.topbar, coverage = summary.coverage, unvalued_items = summary.unvalued_items,
    characters = {}, item_history = {}, movers = { gainers = {}, losers = {} },
  }
  model.topbar.total_asset_value = summary.topbar.core_asset_value
  model.topbar.unvalued = { kind_count = #summary.unvalued_items, items = summary.unvalued_items }
  for item_id, history in pairs(histories) do
    if AssetService.is_valued_kind(AssetService.classify_item(item_info[item_id] or { item_id = item_id })) then
      model.item_history[item_id] = copy_history(history)
    end
  end
  for _, character in ipairs(characters) do model.characters[#model.characters + 1] = build_character(character, input, item_info, summary, histories) end
  table.sort(model.characters, function(left, right)
    if left.expanded ~= right.expanded then return left.expanded end
    return tostring(left.owner_label) < tostring(right.owner_label)
  end)
  for _, character in ipairs(model.characters) do
    local total = character.preview.cash
    for _, group in ipairs(character.groups) do total = total + group.value end
    for _, item in ipairs(character.unvalued_items) do total = total + (item.auction_value or 0) end
    character.preview.total_value = total
  end
  local now = input.now or model.captured_at
  local material_histories = {}
  for item_id, history in pairs(histories) do
    if AssetService.is_valued_kind(AssetService.classify_item(item_info[item_id] or { item_id = item_id })) then
      material_histories[item_id] = history
    end
  end
  local all = AssetService.top_movers(material_histories, now, 5)
  local function decorate(rows)
    local result = {}
    for rank, mover in ipairs(rows) do
      local info = item_info[mover.item_id] or { item_id = mover.item_id }
      mover.name, mover.kind, mover.history, mover.rank = info.name, AssetService.classify_item(info), model.item_history[mover.item_id], rank
      result[#result + 1] = mover
    end
    table.sort(result, function(left, right) return left.rank < right.rank end)
    while #result > 5 do table.remove(result) end
    return result
  end
  model.movers.gainers = decorate(all.gainers)
  model.movers.losers = decorate(all.losers)
  return model
end

_G.AlchemyAdvisorProbeAssetPageService = AssetPageService
return AssetPageService
