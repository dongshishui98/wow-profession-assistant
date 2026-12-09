local AssetService = {}

local CORE_KINDS = {
  materials = true,
  products = true,
  consumables = true,
}

local PHYSICAL_SOURCES = { "bags", "character_bank", "mail" }

function AssetService.classify_item(info)
  if type(info) ~= "table" or info.tradable == false then return "ignored" end
  if info.class_name == "Trade Goods" or info.subclass_name == "Tradeskill" then return "materials" end
  if info.class_name == "Consumable" then return "consumables" end
  if info.class_name == "Recipe" then return "products" end
  return "other"
end

local function add_quantity(target, quantity, value)
  target.quantity = target.quantity + quantity
  target.value = target.value + value
end

local function sorted_values(values, less)
  local result = {}
  for _, value in pairs(values or {}) do result[#result + 1] = value end
  table.sort(result, less)
  return result
end

local function source_entries(source)
  local entries = {}
  if type(source) ~= "table" then return entries end
  if #source > 0 then
    for _, item in ipairs(source) do entries[#entries + 1] = item end
  else
    for item_id, item in pairs(source) do
      if type(item) == "number" then item = { item_id = item_id, quantity = item } end
      if type(item) == "table" and item.item_id == nil then item.item_id = item_id end
      entries[#entries + 1] = item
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
    local info = item_info[item_id] or { item_id = item_id }
    if info.item_id == nil then info.item_id = item_id end
    return info
  end

  local function price_for(item_id)
    local valuation = valuations[item_id]
    if type(valuation) == "table" and type(valuation.unit_price_copper) == "number" and valuation.unit_price_copper > 0 then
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
      cash = (type(character.cash) == "number" and character.cash or 0)
        + (type(character.mail_cash) == "number" and character.mail_cash or 0),
      categories = {
        materials = { kind = "materials", quantity = 0, value = 0, items = {} },
        products = { kind = "products", quantity = 0, value = 0, items = {} },
        consumables = { kind = "consumables", quantity = 0, value = 0, items = {} },
      },
    }
    summary.characters[#summary.characters + 1] = row
    summary.topbar.cash = summary.topbar.cash + row.cash

    for _, source in ipairs(PHYSICAL_SOURCES) do
      for _, item in ipairs(source_entries(sources[source])) do
        local item_id, quantity = item and item.item_id, item and item.quantity
        if type(item_id) == "number" and type(quantity) == "number" and quantity > 0 then
          local info, kind = get_item(item_id), AssetService.classify_item(get_item(item_id))
          if CORE_KINDS[kind] then
            local unit_price = price_for(item_id)
            local value = unit_price and quantity * unit_price or 0
            local category = row.categories[kind]
            local category_item = category.items[item_id] or { item_id = item_id, name = info.name, kind = kind, quantity = 0, value = 0, sources = {} }
            category.items[item_id] = category_item
            category_item.quantity = category_item.quantity + quantity
            category_item.value = category_item.value + value
            category_item.sources[source] = (category_item.sources[source] or 0) + quantity
            add_quantity(category, quantity, value)
            summary.topbar[source == "character_bank" and "bank_value" or source .. "_value"] = summary.topbar[source == "character_bank" and "bank_value" or source .. "_value"] + value
            record_source(item_id, owner_id, source, quantity, value)
            core_items[item_id] = true
            if unit_price then
              estimated_items[item_id] = true
            else
              local missing = unvalued_by_id[item_id] or { item_id = item_id, name = info.name, kind = kind, quantity = 0, sources = {} }
              unvalued_by_id[item_id] = missing
              missing.quantity = missing.quantity + quantity
              missing.sources[source] = (missing.sources[source] or 0) + quantity
            end
          end
        end
      end
    end

    for _, listing in ipairs(source_entries(sources.auctions)) do
      local item_id, quantity = listing and listing.item_id, listing and listing.quantity
      local buyout = listing and listing.buyout_total
      if type(buyout) == "number" and buyout > 0 then
        summary.topbar.auction_value = summary.topbar.auction_value + buyout
        if type(item_id) == "number" and type(quantity) == "number" and quantity > 0 then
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
  summary.topbar.core_asset_value = summary.topbar.cash + summary.topbar.auction_value
    + summary.topbar.bags_value + summary.topbar.bank_value + summary.topbar.mail_value
  summary.unvalued_items = sorted_values(unvalued_by_id, function(left, right) return left.item_id < right.item_id end)
  return summary
end

_G.AlchemyAdvisorProbeAssetService = AssetService
return AssetService
