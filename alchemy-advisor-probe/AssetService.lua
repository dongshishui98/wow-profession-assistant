local AssetService = {}

local CORE_KINDS = {
  materials = true,
  products = true,
  consumables = true,
}

local PHYSICAL_SOURCES = { "bags", "character_bank", "mail" }

function AssetService.classify_item(info)
  if type(info) ~= "table" or info.tradable == false then return "ignored" end
  local class_name = info.item_class or info.class_name
  local subclass_name = info.item_subclass or info.subclass_name
  if (class_name == "Trade Goods" or class_name == "商品" or subclass_name == "Tradeskill" or subclass_name == "商业技能")
    and subclass_name ~= "Parts" and subclass_name ~= "零件" then return "materials" end
  if class_name == "Consumable" or class_name == "消耗品" then return "consumables" end
  if class_name == "Recipe" or class_name == "配方" then return "products" end
  return "other"
end

function AssetService.is_valued_kind(kind)
  return CORE_KINDS[kind] == true
end

local function sorted_values(values, less)
  local result = {}
  for _, value in pairs(values or {}) do result[#result + 1] = value end
  table.sort(result, less)
  return result
end

local function is_finite_nonnegative(value)
  return type(value) == "number" and value >= 0 and value < math.huge
end

local function is_positive_finite(value)
  return is_finite_nonnegative(value) and value > 0
end

local DAY_SECONDS = 24 * 60 * 60
local WEEK_SECONDS = 7 * DAY_SECONDS
local MARKET_RAW_WINDOW_SECONDS = 7 * DAY_SECONDS
local MARKET_RETENTION_SECONDS = 90 * DAY_SECONDS
AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM = 1000
AssetService.MAX_MARKET_HISTORY_ITEMS = 5000

local function market_point_time(point)
  if type(point) ~= "table" then return nil end
  if point.kind == "weekly_average" then return point.ended_at end
  return point.captured_at
end

local function market_point_is_valid(point)
  return type(point) == "table"
    and is_positive_finite(point.price)
    and is_finite_nonnegative(market_point_time(point))
end

local function market_week_bounds(captured_at)
  -- 1970-01-01 was a Thursday; adding three days aligns weeks to Monday.
  local week = math.floor((math.floor(captured_at / DAY_SECONDS) + 3) / 7)
  local started_at = (week * 7 - 3) * DAY_SECONDS
  return week, started_at, started_at + WEEK_SECONDS - 1
end

local function market_point_less(left, right)
  local left_time, right_time = market_point_time(left), market_point_time(right)
  if left_time ~= right_time then return left_time < right_time end
  return tostring(left.kind or "") < tostring(right.kind or "")
end

local function market_history_latest(history)
  local latest
  for _, point in ipairs(history or {}) do
    if market_point_is_valid(point) and (not latest or market_point_less(latest, point)) then latest = point end
  end
  return latest
end

local function market_item_id_less(left, right)
  if type(left) == "number" and type(right) == "number" then return left < right end
  return tostring(left) < tostring(right)
end

local function enforce_market_history_item_limit(histories)
  local items = {}
  for item_id, history in pairs(histories or {}) do
    local latest = market_history_latest(history)
    items[#items + 1] = { item_id = item_id, updated_at = latest and market_point_time(latest) or -math.huge }
  end
  table.sort(items, function(left, right)
    if left.updated_at ~= right.updated_at then return left.updated_at < right.updated_at end
    return market_item_id_less(left.item_id, right.item_id)
  end)
  while #items > AssetService.MAX_MARKET_HISTORY_ITEMS do
    histories[items[1].item_id] = nil
    table.remove(items, 1)
  end
  return #items
end

function AssetService.prune_market_history(history, now)
  if type(history) ~= "table" or not is_finite_nonnegative(now) then return history end

  local raw_cutoff = now - MARKET_RAW_WINDOW_SECONDS
  local retention_cutoff = now - MARKET_RETENTION_SECONDS
  local retained, raw_points, weekly = {}, {}, {}

  local function add_to_week(point, captured_at, sample_count)
    local week, started_at, ended_at = market_week_bounds(captured_at)
    local group = weekly[week] or { count = 0, started_at = started_at, ended_at = ended_at }
    weekly[week] = group
    local count = sample_count or 1
    local next_count = group.count + count
    if group.average == nil then
      group.average = point.price
    else
      group.average = group.average + (point.price - group.average) * (count / next_count)
    end
    group.count = next_count
  end

  for _, point in ipairs(history) do
    if market_point_is_valid(point) then
      local point_time = market_point_time(point)
      if point_time >= retention_cutoff then
        if point.kind == "scan" and point.captured_at >= raw_cutoff then
          raw_points[#raw_points + 1] = {
            kind = "scan", captured_at = point.captured_at, price = point.price,
            source = point.source or "auctionator_full_scan",
          }
        elseif point.kind == "weekly_average" then
          local sample_count = type(point.sample_count) == "number"
            and point.sample_count > 0 and point.sample_count % 1 == 0
            and is_finite_nonnegative(point.sample_count)
            and point.sample_count or 1
          add_to_week(point, point.started_at or point.ended_at, sample_count)
        else
          add_to_week(point, point.captured_at)
        end
      end
    end
  end

  for _, group in pairs(weekly) do
    local price = group.average
    if is_positive_finite(price) then
      retained[#retained + 1] = {
        kind = "weekly_average", started_at = group.started_at, ended_at = group.ended_at,
        price = price, sample_count = group.count,
      }
    end
  end

  table.sort(raw_points, market_point_less)
  while #raw_points > AssetService.MAX_MARKET_RAW_POINTS_PER_ITEM do table.remove(raw_points, 1) end
  for _, point in ipairs(raw_points) do retained[#retained + 1] = point end

  table.sort(retained, market_point_less)
  for index = #history, 1, -1 do history[index] = nil end
  for index, point in ipairs(retained) do history[index] = point end
  return history
end

function AssetService.record_market_scan(db, captured_at, prices)
  if type(db) ~= "table" or not is_finite_nonnegative(captured_at) or type(prices) ~= "table" then return end

  for item_id, quote in pairs(prices) do
    local price = type(quote) == "table" and (quote.price or quote.unit_price_copper) or nil
    if type(item_id) == "number" and quote and quote.status == "ok" and is_positive_finite(price) then
      db.asset_market_history = db.asset_market_history or {}
      local is_new_item = db.asset_market_history[item_id] == nil
      local history = db.asset_market_history[item_id] or {}
      db.asset_market_history[item_id] = history
      if type(db.asset_market_history_item_count) ~= "number" then
        db.asset_market_history_item_count = 0
        for _ in pairs(db.asset_market_history) do
          db.asset_market_history_item_count = db.asset_market_history_item_count + 1
        end
      elseif is_new_item then
        db.asset_market_history_item_count = db.asset_market_history_item_count + 1
      end
      local replaced = false
      for index, point in ipairs(history) do
        if point.kind == "scan" and point.captured_at == captured_at then
          history[index] = {
            kind = "scan", captured_at = captured_at, price = price, source = "auctionator_full_scan",
          }
          replaced = true
          break
        end
      end
      if not replaced then
        history[#history + 1] = {
          kind = "scan", captured_at = captured_at, price = price, source = "auctionator_full_scan",
        }
      end
      AssetService.prune_market_history(history, captured_at)
      if db.asset_market_history_item_count > AssetService.MAX_MARKET_HISTORY_ITEMS then
        db.asset_market_history_item_count = enforce_market_history_item_limit(db.asset_market_history)
      end
    end
  end
end

function AssetService.latest_price(history)
  return market_history_latest(history)
end

function AssetService.top_movers(histories, now, limit)
  local result = { gainers = {}, losers = {} }
  if type(histories) ~= "table" or not is_finite_nonnegative(now) then return result end
  limit = math.floor(tonumber(limit) or 5)
  if limit <= 0 then return result end

  local cutoff = now - MARKET_RAW_WINDOW_SECONDS
  for item_id, history in pairs(histories) do
    local first, last
    for _, point in ipairs(history or {}) do
      if point.kind == "scan" and market_point_is_valid(point) and point.captured_at >= cutoff and point.captured_at <= now then
        if not first or point.captured_at < first.captured_at then first = point end
        if not last or point.captured_at > last.captured_at then last = point end
      end
    end
    if first and last and first.captured_at ~= last.captured_at then
      local change_percent = (last.price - first.price) / first.price * 100
      if is_finite_nonnegative(math.abs(change_percent)) then
        local mover = {
          item_id = item_id, first_price = first.price, last_price = last.price,
          first_captured_at = first.captured_at, last_captured_at = last.captured_at,
          change_percent = change_percent,
        }
        if change_percent > 0 then result.gainers[#result.gainers + 1] = mover end
        if change_percent < 0 then result.losers[#result.losers + 1] = mover end
      end
    end
  end

  table.sort(result.gainers, function(left, right)
    if left.change_percent ~= right.change_percent then return left.change_percent > right.change_percent end
    return market_item_id_less(left.item_id, right.item_id)
  end)
  table.sort(result.losers, function(left, right)
    if left.change_percent ~= right.change_percent then return left.change_percent < right.change_percent end
    return market_item_id_less(left.item_id, right.item_id)
  end)
  while #result.gainers > limit do table.remove(result.gainers) end
  while #result.losers > limit do table.remove(result.losers) end
  return result
end

local function safe_add(total, amount)
  if not is_finite_nonnegative(total) or not is_finite_nonnegative(amount) then return total end
  local result = total + amount
  return is_finite_nonnegative(result) and result or total
end

local function add_quantity(target, quantity, value)
  target.quantity = safe_add(target.quantity, quantity)
  target.value = safe_add(target.value, value)
end

local function source_entries(source)
  local entries = {}
  if type(source) ~= "table" then return entries end
  for item_id, item in pairs(source) do
    if type(item) == "number" then
      entries[#entries + 1] = { item_id = item_id, quantity = item }
    elseif type(item) == "table" then
      entries[#entries + 1] = {
        item_id = item.item_id or item_id,
        quantity = item.quantity,
        buyout_total = item.buyout_total,
      }
    end
  end
  return entries
end

local function character_list(characters)
  if #characters > 0 then return characters end
  return sorted_values(characters, function(left, right)
    return tostring(left.owner_id or left.owner_label or "") < tostring(right.owner_id or right.owner_label or "")
  end)
end

function AssetService.build_summary(input)
  input = input or {}
  local summary = {
    topbar = {
      cash = 0, auction_value = 0, bags_value = 0, bank_value = 0, mail_value = 0,
      core_asset_value = 0, estimated_kind_count = 0, core_kind_count = 0,
    },
    characters = {},
    unvalued_items = {},
    item_sources = {},
    coverage = { estimated_kind_count = 0, core_kind_count = 0, ratio = 0 },
  }
  local core_items, estimated_items, unvalued_by_id = {}, {}, {}
  local item_info = input.items or input.item_info or {}
  local valuations = input.valuations or {}

  local function get_item(item_id)
    return item_info[item_id] or { item_id = item_id }
  end

  local function price_for(item_id)
    local valuation = valuations[item_id]
    if type(valuation) == "table" and is_positive_finite(valuation.unit_price_copper) then
      return valuation.unit_price_copper
    end
  end

  local function record_source(item_id, owner_id, source, quantity, value)
    local distribution = summary.item_sources[item_id] or { item_id = item_id, characters = {} }
    summary.item_sources[item_id] = distribution
    local total = distribution[source] or { quantity = 0, value = 0 }
    distribution[source] = total
    add_quantity(total, quantity, value)
    local character = distribution.characters[owner_id] or {}
    distribution.characters[owner_id] = character
    local contribution = character[source] or { quantity = 0, value = 0 }
    character[source] = contribution
    add_quantity(contribution, quantity, value)
  end

  for _, character in ipairs(character_list(input.characters or {})) do
    local owner_id = character.owner_id or character.owner_label or "unknown"
    local sources = character.sources or character
    local row = {
      owner_id = owner_id,
      owner_label = character.owner_label or owner_id,
      cash = safe_add(
        is_positive_finite(character.cash) and character.cash or 0,
        is_positive_finite(character.mail_cash) and character.mail_cash or 0
      ),
      categories = {
        materials = { kind = "materials", quantity = 0, value = 0, items = {} },
        products = { kind = "products", quantity = 0, value = 0, items = {} },
        consumables = { kind = "consumables", quantity = 0, value = 0, items = {} },
        other = { kind = "other", quantity = 0, value = 0, items = {} },
      },
    }
    summary.characters[#summary.characters + 1] = row
    summary.topbar.cash = safe_add(summary.topbar.cash, row.cash)

    for _, source in ipairs(PHYSICAL_SOURCES) do
      for _, item in ipairs(source_entries(sources[source])) do
        local item_id, quantity = item and item.item_id, item and item.quantity
        if type(item_id) == "number" and is_positive_finite(quantity) then
          local info, kind = get_item(item_id), AssetService.classify_item(get_item(item_id))
          if CORE_KINDS[kind] then
            local unit_price = price_for(item_id)
            local value = unit_price and quantity * unit_price or 0
            if unit_price and not is_positive_finite(value) then
              unit_price, value = nil, 0
            end
            local category = row.categories[kind]
            local category_item = category.items[item_id] or { item_id = item_id, name = info.name, kind = kind, quantity = 0, value = 0, sources = {} }
            category.items[item_id] = category_item
            category_item.quantity = safe_add(category_item.quantity, quantity)
            category_item.value = safe_add(category_item.value, value)
            category_item.sources[source] = safe_add(category_item.sources[source] or 0, quantity)
            add_quantity(category, quantity, value)
            local source_value_key = source == "character_bank" and "bank_value" or source .. "_value"
            summary.topbar[source_value_key] = safe_add(summary.topbar[source_value_key], value)
            record_source(item_id, owner_id, source, quantity, value)
            core_items[item_id] = true
            if unit_price then
              estimated_items[item_id] = true
            else
              local missing = unvalued_by_id[item_id] or { item_id = item_id, name = info.name, kind = kind, quantity = 0, sources = {} }
              unvalued_by_id[item_id] = missing
              missing.quantity = safe_add(missing.quantity, quantity)
              missing.sources[source] = safe_add(missing.sources[source] or 0, quantity)
            end
          end
        end
      end
    end

    for _, listing in ipairs(source_entries(sources.auctions)) do
      local item_id, quantity = listing and listing.item_id, listing and listing.quantity
      local buyout = listing and listing.buyout_total
      if AssetService.is_valued_kind(AssetService.classify_item(get_item(item_id))) and is_positive_finite(buyout) then
        summary.topbar.auction_value = safe_add(summary.topbar.auction_value, buyout)
        if type(item_id) == "number" and is_positive_finite(quantity) then
          record_source(item_id, owner_id, "auctions", quantity, buyout)
        end
      end
    end

    for _, category in pairs(row.categories) do
      category.items = sorted_values(category.items, function(left, right) return left.item_id < right.item_id end)
    end
  end

  for _ in pairs(core_items) do summary.topbar.core_kind_count = summary.topbar.core_kind_count + 1 end
  for _ in pairs(estimated_items) do summary.topbar.estimated_kind_count = summary.topbar.estimated_kind_count + 1 end
  summary.coverage.estimated_kind_count = summary.topbar.estimated_kind_count
  summary.coverage.core_kind_count = summary.topbar.core_kind_count
  if summary.coverage.core_kind_count > 0 then
    summary.coverage.ratio = summary.coverage.estimated_kind_count / summary.coverage.core_kind_count
  end
  summary.topbar.core_asset_value = 0
  for _, value in ipairs({ summary.topbar.cash, summary.topbar.auction_value, summary.topbar.bags_value,
    summary.topbar.bank_value, summary.topbar.mail_value }) do
    summary.topbar.core_asset_value = safe_add(summary.topbar.core_asset_value, value)
  end
  summary.unvalued_items = sorted_values(unvalued_by_id, function(left, right) return left.item_id < right.item_id end)
  return summary
end

_G.AlchemyAdvisorProbeAssetService = AssetService
return AssetService
