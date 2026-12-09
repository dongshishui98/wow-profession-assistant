local Core = {}

Core.TARGETS = {
  { id = 3819, name = "冬刺草" },
  { id = 4625, name = "火焰花" },
  { id = 3372, name = "铅瓶" },
  { id = 250946, name = "修补药水" },
}

Core.REPAIR_POTION_MATERIALS = {
  { item_id = 3819, name = "冬刺草", quantity = 2 },
  { item_id = 4625, name = "火焰花", quantity = 2 },
  { item_id = 3372, name = "铅瓶", quantity = 1 },
}

Core.PANEL_PROFESSIONS = {
  { key = "alchemy", name = "炼金术", enabled = true },
  { key = "blacksmithing", name = "锻造", enabled = false },
  { key = "enchanting", name = "附魔", enabled = false },
  { key = "engineering", name = "工程学", enabled = false },
  { key = "leatherworking", name = "制皮", enabled = false },
  { key = "tailoring", name = "裁缝", enabled = false },
  { key = "cooking", name = "烹饪", secondary = true, enabled = false },
  { key = "first_aid", name = "急救", secondary = true, enabled = false },
  { key = "poison", name = "毒药", enabled = false },
}

local SOURCE_NAMES = {
  Auctionator = "Auctionator",
  alaTradeSkill = "AlaTradeSkill",
}

function Core.check_sources(loaded)
  local result = {}
  for key, name in pairs(SOURCE_NAMES) do
    result[key] = {
      status = loaded[key] and "ok" or "unavailable",
      name = name,
    }
  end
  return result
end

function Core.build_recipe_snapshot(input)
  if type(input) ~= "table" or type(input.recipes) ~= "table" or #input.recipes == 0 then
    return { status = "empty" }
  end

  local owner_name = input.owner_name or "未知角色"
  local realm = input.realm or "未知服务器"
  local owner_id = input.owner_id
  local snapshot = {
    owner_key = owner_id or (owner_name .. "-" .. realm),
    owner_id = owner_id,
    owner_label = owner_name .. "-" .. realm,
    owner_name = owner_name,
    realm = realm,
    profession_name = input.profession_name or "未知专业",
    skill_line_id = input.skill_line_id,
    captured_at = input.captured_at,
    recipes = {},
  }

  for _, recipe in ipairs(input.recipes) do
    snapshot.recipes[recipe.recipe_id] = {
      recipe_id = recipe.recipe_id,
      name = recipe.name,
      skill_line_id = recipe.skill_line_id,
    }
  end

  return { status = "ok", snapshot = snapshot }
end

function Core.store_recipe_snapshot(db, result)
  if result.status ~= "ok" then
    return result
  end

  db.recipe_snapshots = db.recipe_snapshots or {}
  db.legacy_recipe_snapshots = db.legacy_recipe_snapshots or {}
  if result.snapshot.owner_id ~= nil then
    for key, snapshot in pairs(db.recipe_snapshots) do
      if type(snapshot) == "table" and snapshot.owner_id == nil then
        db.legacy_recipe_snapshots[key] = snapshot
        db.recipe_snapshots[key] = nil
      end
    end
  end
  db.recipe_snapshots[result.snapshot.owner_key] = result.snapshot
  return result
end

function Core.list_recipe_snapshots(db)
  local snapshots = {}
  for _, snapshot in pairs((db and db.recipe_snapshots) or {}) do
    snapshots[#snapshots + 1] = snapshot
  end
  table.sort(snapshots, function(left, right)
    return left.owner_key < right.owner_key
  end)
  return snapshots
end

function Core.build_inventory_snapshot(input)
  if type(input) ~= "table" or type(input.items) ~= "table" then
    return { status = "invalid" }
  end

  local owner_name = input.owner_name or "未知角色"
  local realm = input.realm or "未知服务器"
  local owner_id = input.owner_id
  local snapshot = {
    owner_key = owner_id or (owner_name .. "-" .. realm),
    owner_id = owner_id,
    owner_label = owner_name .. "-" .. realm,
    owner_name = owner_name,
    realm = realm,
    source = input.source or "bags",
    captured_at = input.captured_at,
    items = {},
  }

  for _, item in ipairs(input.items) do
    if type(item.item_id) == "number" and item.item_id > 0
      and type(item.quantity) == "number" and item.quantity > 0 then
      local entry = snapshot.items[item.item_id] or { item_id = item.item_id, quantity = 0 }
      entry.quantity = entry.quantity + item.quantity
      snapshot.items[item.item_id] = entry
    end
  end

  return { status = "ok", snapshot = snapshot }
end

function Core.store_inventory_snapshot(db, result)
  if result.status ~= "ok" then
    return result
  end

  db.inventory_snapshots = db.inventory_snapshots or {}
  db.legacy_inventory_snapshots = db.legacy_inventory_snapshots or {}
  if result.snapshot.owner_id ~= nil then
    for key, snapshot in pairs(db.inventory_snapshots) do
      if type(snapshot) == "table" and snapshot.owner_id == nil then
        db.legacy_inventory_snapshots[key] = snapshot
        db.inventory_snapshots[key] = nil
      end
    end
  end
  local owner_key = result.snapshot.owner_key
  local existing = db.inventory_snapshots[owner_key]
  if existing and existing.sources then
    existing.sources[result.snapshot.source] = result.snapshot
  elseif existing and existing.items and existing.source ~= result.snapshot.source then
    db.inventory_snapshots[owner_key] = {
      owner_key = owner_key,
      owner_name = result.snapshot.owner_name,
      realm = result.snapshot.realm,
      sources = {
        [existing.source or "bags"] = existing,
        [result.snapshot.source] = result.snapshot,
      },
    }
  else
    db.inventory_snapshots[owner_key] = result.snapshot
  end
  return result
end

function Core.list_inventory_snapshots(db)
  local snapshots = {}
  for _, entry in pairs((db and db.inventory_snapshots) or {}) do
    if entry.sources then
      for _, snapshot in pairs(entry.sources) do
        snapshots[#snapshots + 1] = snapshot
      end
    else
      snapshots[#snapshots + 1] = entry
    end
  end
  table.sort(snapshots, function(left, right)
    if left.owner_key == right.owner_key then
      return (left.source or "") < (right.source or "")
    end
    return left.owner_key < right.owner_key
  end)
  return snapshots
end

function Core.summarize_syndicator_inventory(result)
  local summary = {
    status = result and result.status or "invalid",
    authoritative = false,
    character_count = 0,
    characters = {},
  }
  if summary.status ~= "ok" then
    return summary
  end

  for owner_label, character in pairs(result.characters or {}) do
    summary.characters[#summary.characters + 1] = {
      owner_label = owner_label,
      sources = {
        bags = character.bags or {},
        character_bank = character.character_bank or {},
      },
    }
  end
  table.sort(summary.characters, function(left, right)
    return left.owner_label < right.owner_label
  end)
  summary.character_count = #summary.characters
  return summary
end

function Core.store_syndicator_owner_link(db, link)
  if type(db) ~= "table" or type(link) ~= "table"
    or type(link.owner_id) ~= "string" or link.owner_id == ""
    or type(link.syndicator_owner) ~= "string" or link.syndicator_owner == "" then
    return { status = "invalid" }
  end
  db.syndicator_owner_links = db.syndicator_owner_links or {}
  db.syndicator_owner_links[link.owner_id] = {
    owner_id = link.owner_id,
    owner_label = link.owner_label,
    syndicator_owner = link.syndicator_owner,
    linked_at = link.linked_at,
  }
  return { status = "ok", link = db.syndicator_owner_links[link.owner_id] }
end

function Core.build_inventory_reconciliation_preview(db, syndicator_result, current_inventory)
  local preview = { status = syndicator_result and syndicator_result.status or "invalid", linked = {}, unlinked_cache = {} }
  if preview.status ~= "ok" then
    return preview
  end

  local linked_cache_owners = {}
  local function normalize_cache_items(items)
    local normalized = {}
    for item_id, quantity in pairs(items or {}) do
      normalized[item_id] = { item_id = item_id, quantity = quantity }
    end
    return normalized
  end
  local function find_snapshot(owner_entry, source)
    if owner_entry and owner_entry.sources then
      return owner_entry.sources[source]
    end
    if owner_entry and owner_entry.source == source then
      return owner_entry
    end
  end

  for owner_id, link in pairs((db and db.syndicator_owner_links) or {}) do
    local cache_character = syndicator_result.characters[link.syndicator_owner]
    local owner_entry = (db.inventory_snapshots or {})[owner_id]
    local character = {
      owner_id = owner_id,
      owner_label = link.owner_label,
      syndicator_owner = link.syndicator_owner,
      sources = {},
    }
    linked_cache_owners[link.syndicator_owner] = true
    for _, source in ipairs({ "bags", "character_bank" }) do
      local snapshot = find_snapshot(owner_entry, source)
      if source == "bags" and current_inventory and current_inventory.status == "ok"
        and current_inventory.snapshot and current_inventory.snapshot.owner_id == owner_id then
        character.sources[source] = {
          origin = "realtime", captured_at = current_inventory.snapshot.captured_at,
          items = current_inventory.snapshot.items or {},
        }
      elseif snapshot then
        character.sources[source] = {
          origin = "authoritative", captured_at = snapshot.captured_at,
          items = snapshot.items or {},
        }
      elseif cache_character then
        character.sources[source] = {
          origin = "supplemental_cache",
          items = normalize_cache_items(cache_character[source]),
        }
      else
        character.sources[source] = { origin = "missing", items = {} }
      end
    end
    if cache_character and cache_character.mail then
      character.sources.mail = { origin = "supplemental_cache", items = normalize_cache_items(cache_character.mail) }
    else
      character.sources.mail = { origin = "missing", items = {} }
    end
    preview.linked[#preview.linked + 1] = character
  end

  for owner_label, character in pairs(syndicator_result.characters or {}) do
    if not linked_cache_owners[owner_label] then
      preview.unlinked_cache[#preview.unlinked_cache + 1] = {
        owner_label = owner_label,
        sources = {
          bags = normalize_cache_items(character.bags),
          character_bank = normalize_cache_items(character.character_bank),
        },
      }
    end
  end
  table.sort(preview.linked, function(left, right) return left.owner_id < right.owner_id end)
  table.sort(preview.unlinked_cache, function(left, right) return left.owner_label < right.owner_label end)
  return preview
end

function Core.build_account_material_pool(preview)
  local pool = {
    status = preview and preview.status or "invalid",
    items = {},
    characters = {},
  }
  if pool.status ~= "ok" then
    return pool
  end

  for _, character in ipairs(preview.linked or {}) do
    pool.characters[#pool.characters + 1] = {
      owner_id = character.owner_id,
      owner_label = character.owner_label,
      sources = character.sources,
    }
    for _, source in ipairs({ "bags", "character_bank", "mail" }) do
      local resolved = character.sources and character.sources[source]
      if resolved and (resolved.origin == "realtime" or resolved.origin == "authoritative" or resolved.origin == "supplemental_cache") then
        for item_id, item in pairs(resolved.items or {}) do
          local quantity = item.quantity or 0
          local entry = pool.items[item_id] or {
            item_id = item_id,
            quantity = 0,
            contributions = {},
          }
          entry.quantity = entry.quantity + quantity
          entry.contributions[#entry.contributions + 1] = {
            owner_id = character.owner_id,
            owner_label = character.owner_label,
            source = source,
            origin = resolved.origin,
            quantity = quantity,
          }
          pool.items[item_id] = entry
        end
      end
    end
  end

  return pool
end

function Core.build_repair_potion_material_gap(pool, craft_count)
  if type(pool) ~= "table" or pool.status ~= "ok"
    or type(craft_count) ~= "number" or craft_count < 1 or craft_count % 1 ~= 0 then
    return { status = "invalid" }
  end

  local result = {
    status = "ok",
    craft_count = craft_count,
    materials = {},
  }
  for _, material in ipairs(Core.REPAIR_POTION_MATERIALS) do
    local available = ((pool.items or {})[material.item_id] or {}).quantity or 0
    local required = material.quantity * craft_count
    result.materials[material.item_id] = {
      item_id = material.item_id,
      name = material.name,
      required = required,
      available = available,
      missing = math.max(required - available, 0),
    }
  end
  return result
end

function Core.collect_learned_recipe_ids(db, profession_name)
  local learned = {}
  for _, snapshot in ipairs(Core.list_recipe_snapshots(db)) do
    if snapshot.profession_name == profession_name then
      for recipe_id in pairs(snapshot.recipes or {}) do learned[recipe_id] = true end
    end
  end
  return learned
end

function Core.build_recipe_material_gap(pool, recipe, craft_count)
  if type(pool) ~= "table" or pool.status ~= "ok" or type(recipe) ~= "table"
    or type(recipe.materials) ~= "table" or type(craft_count) ~= "number" or craft_count < 1 or craft_count % 1 ~= 0 then
    return { status = "invalid" }
  end
  local result = { status = "ok", materials = {} }
  for _, material in ipairs(recipe.materials) do
    if type(material.item_id) ~= "number" or type(material.quantity) ~= "number" then return { status = "invalid" } end
    local pooled = (pool.items or {})[material.item_id] or {}
    result.materials[material.item_id] = {
      item_id = material.item_id, name = material.name, per_craft = material.quantity,
      required = material.quantity * craft_count, available = pooled.quantity or 0,
      missing = math.max(material.quantity * craft_count - (pooled.quantity or 0), 0),
      source_count = #(pooled.contributions or {}),
    }
  end
  return result
end

function Core.build_material_allocation(pool, material)
  local result = {
    item_id = material.item_id, name = material.name, required = material.required,
    available = material.available, missing = material.missing, rows = {},
  }
  for _, character in ipairs(pool.characters or {}) do
    local captured_at
    for _, source in pairs(character.sources or {}) do
      if type(source.captured_at) == "number" and (not captured_at or source.captured_at > captured_at) then
        captured_at = source.captured_at
      end
    end
    local function source_quantity(source)
      local resolved = character.sources and character.sources[source]
      if not resolved or resolved.origin == "missing" then return nil end
      return ((resolved.items or {})[material.item_id] or {}).quantity or 0
    end
    local bags = source_quantity("bags")
    local bank = source_quantity("character_bank")
    local mail = source_quantity("mail")
    result.rows[#result.rows + 1] = {
      owner_id = character.owner_id, owner_label = character.owner_label,
      bags = bags, bank = bank, mail = mail,
      captured_at = captured_at,
      subtotal = (bags or 0) + (bank or 0) + (mail or 0),
    }
  end
  return result
end

function Core.build_product_allocation(pool, item_id, name)
  local pooled = pool and pool.items and pool.items[item_id] or {}
  return Core.build_material_allocation(pool or { characters = {} }, {
    item_id = item_id, name = name or "未知制成品", required = 0,
    available = pooled.quantity or 0, missing = 0,
  })
end

function Core.build_product_location_hints(pool, item_id, current_owner_id)
  local item = pool and pool.items and pool.items[item_id]
  local hints = {}
  for _, contribution in ipairs(item and item.contributions or {}) do
    if contribution.quantity and contribution.quantity > 0 then
      local status
      if contribution.owner_id == current_owner_id then
        status = contribution.source == "bags" and "direct" or contribution.source == "character_bank" and "retrieve" or "mail"
      else
        status = contribution.source == "bags" and "transfer" or contribution.source == "character_bank" and "withdraw_transfer" or "mail"
      end
      hints[#hints + 1] = { owner_id = contribution.owner_id, owner_label = contribution.owner_label,
        source = contribution.source, quantity = contribution.quantity, status = status }
    end
  end
  local order = { direct = 1, retrieve = 2, transfer = 3, withdraw_transfer = 4, mail = 5 }
  table.sort(hints, function(left, right)
    if order[left.status] ~= order[right.status] then return order[left.status] < order[right.status] end
    return left.owner_label < right.owner_label
  end)
  return hints
end

function Core.build_investment_plan(recipe, pool_items, prices, product_price, budget_copper, max_crafts)
  max_crafts = max_crafts or 50
  if type(recipe) ~= "table" or type(pool_items) ~= "table" or type(prices) ~= "table"
    or type(product_price) ~= "table" or product_price.status ~= "ok"
    or type(budget_copper) ~= "number" or budget_copper < 0
    or type(max_crafts) ~= "number" or max_crafts < 1 or max_crafts % 1 ~= 0 then return { status = "invalid" } end
  local function purchase_cost(crafts)
    local total = 0
    for _, material in ipairs(recipe.materials or {}) do
      local price = prices[material.item_id]
      if not price or price.status ~= "ok" then return nil end
      local available = ((pool_items[material.item_id] or {}).quantity or 0)
      total = total + math.max(material.quantity * crafts - available, 0) * price.unit_price_copper
    end
    return total
  end
  local crafts, cost = 0, 0
  while crafts < max_crafts do
    local next_cost = purchase_cost(crafts + 1)
    if not next_cost or next_cost > budget_copper then break end
    crafts, cost = crafts + 1, next_cost
  end
  local after_tax_sales = math.floor(product_price.unit_price_copper * (recipe.output_count or 1) * crafts * .95)
  return { status = "ok", craft_count = crafts, purchase_cost = cost,
    after_tax_sales = after_tax_sales, net_profit = after_tax_sales - cost }
end

function Core.build_crafting_panel_model(input)
  if type(input) ~= "table" or type(input.pool) ~= "table" then
    return { status = "invalid", professions = Core.PANEL_PROFESSIONS, recipes = {} }
  end
  local profession = input.profession
  local profession_state = input.profession_state or { status = "current" }
  if profession_state.status == "unavailable" then
    return {
      status = "unavailable", professions = input.professions or Core.PANEL_PROFESSIONS, recipes = {},
      profession = profession, profession_state = profession_state,
    }
  end
  local craft_count = input.craft_count or 1
  local catalog = input.catalog or { status = "ok", recipes = {
    { recipe_id = 1251743, name = "修补药水", product_item_id = 250946, output_count = 1, materials = Core.REPAIR_POTION_MATERIALS },
  } }
  if catalog.status ~= "ok" then return { status = catalog.status, professions = Core.PANEL_PROFESSIONS, recipes = {} } end
  local filter = input.filter or (input.catalog and "learned" or "all")
  if filter ~= "all" and filter ~= "learned" then return { status = "invalid", professions = Core.PANEL_PROFESSIONS, recipes = {} } end
  local prices = input.prices or {}
  local sort_mode = input.sort_mode or "investment_profit"
  local investment_copper = input.investment_copper or 200000
  local max_crafts = input.max_crafts or 50
  if sort_mode ~= "profit_rate" and sort_mode ~= "after_tax_profit" and sort_mode ~= "investment_profit" then
    return { status = "invalid", professions = Core.PANEL_PROFESSIONS, recipes = {} }
  end
  if type(max_crafts) ~= "number" or max_crafts < 1 or max_crafts % 1 ~= 0 then return { status = "invalid", professions = Core.PANEL_PROFESSIONS, recipes = {} } end
  local learned_recipe_ids = input.learned_recipe_ids or {}
  local recipes = {}
  for _, source in ipairs(catalog.recipes or {}) do
    local learned = learned_recipe_ids[source.recipe_id] == true
    if filter == "all" or learned or input.catalog == nil then
      local gap = Core.build_recipe_material_gap(input.pool, source, craft_count)
      if gap.status ~= "ok" then return { status = gap.status, professions = Core.PANEL_PROFESSIONS, recipes = {} } end
      local product_price = prices[source.product_item_id]
      local complete = product_price and product_price.status == "ok"
      local cost = 0
      local material_list = {}
      for _, material in ipairs(source.materials) do
        local entry = gap.materials[material.item_id]
        entry.allocation = Core.build_material_allocation(input.pool, entry)
        local price = prices[material.item_id]
        complete = complete and price and price.status == "ok"
        if price and price.status == "ok" then cost = cost + material.quantity * craft_count * price.unit_price_copper end
        material_list[#material_list + 1] = entry
      end
      local market = { complete = complete == true, status = complete and "ok" or "incomplete" }
      if complete then
        local sale_price = product_price.unit_price_copper * (source.output_count or 1) * craft_count
        market.sale_price, market.after_tax = sale_price, math.floor(sale_price * 0.95)
        market.cost, market.profit = cost, market.after_tax - cost
        if cost > 0 then market.profit_rate = market.profit / cost * 100 end
      end
      local investment = complete and Core.build_investment_plan(source, input.pool.items or {}, prices, product_price, investment_copper, max_crafts) or nil
      recipes[#recipes + 1] = {
        recipe_id = source.recipe_id, name = source.name, product_item_id = source.product_item_id,
        recipe_item_ids = source.recipe_item_ids,
        product_name = source.product_name, craft_count = craft_count, learned = learned,
        can_search_auction_house = learned or input.catalog == nil,
        materials = gap.materials, material_list = material_list, market = market, investment = investment,
        product_allocation = Core.build_product_allocation(input.pool, source.product_item_id, source.product_name or source.name),
        product_locations = Core.build_product_location_hints(input.pool, source.product_item_id, input.current_owner_id),
      }
    end
  end
  table.sort(recipes, function(left, right)
    if left.market.complete ~= right.market.complete then return left.market.complete end
    local left_profit, right_profit = left.market.profit or -math.huge, right.market.profit or -math.huge
    local left_rate, right_rate = left.market.profit_rate or -math.huge, right.market.profit_rate or -math.huge
    if sort_mode == "investment_profit" then
      local left_value = left.investment and left.investment.net_profit or -math.huge
      local right_value = right.investment and right.investment.net_profit or -math.huge
      if left_value ~= right_value then return left_value > right_value end
    elseif sort_mode == "after_tax_profit" then
      if left_profit ~= right_profit then return left_profit > right_profit end
    elseif left_rate ~= right_rate then return left_rate > right_rate end
    if left.name ~= right.name then return left.name < right.name end
    return left.recipe_id < right.recipe_id
  end)
  local selected_recipe_id = input.selected_recipe_id
  local selected_found = false
  for _, recipe in ipairs(recipes) do
    if recipe.recipe_id == selected_recipe_id then selected_found = true break end
  end
  if not selected_found then selected_recipe_id = recipes[1] and recipes[1].recipe_id or nil end
  return {
    status = "ok", professions = input.professions or Core.PANEL_PROFESSIONS, recipes = recipes,
    profession = profession, profession_state = profession_state,
    filter = filter, selected_recipe_id = selected_recipe_id, sort_mode = sort_mode, investment_copper = investment_copper, max_crafts = max_crafts,
    price_read_at = input.price_read_at,
  }
end

_G.AlchemyAdvisorProbeCore = Core
return Core
