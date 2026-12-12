local Service = {}

local function valid_id(value)
  return type(value) == "number" and value > 0
end

local function append_unique(values, value)
  if type(value) ~= "string" or value == "" then return end
  for _, existing in ipairs(values) do
    if existing == value then return end
  end
  values[#values + 1] = value
end

local function source_key(source)
  return table.concat({
    source.kind or "",
    tostring(source.item_id or ""),
    tostring(source.npc_id or ""),
    tostring(source.map_id or ""),
    tostring(source.x or ""),
    tostring(source.y or ""),
  }, ":")
end

local function normalize_source(source, provenance)
  if type(source) ~= "table" or type(source.kind) ~= "string" then return nil end
  local result = {
    kind = source.kind,
    item_id = valid_id(source.item_id) and source.item_id or nil,
    npc_id = valid_id(source.npc_id) and source.npc_id or nil,
    npc_name = type(source.npc_name) == "string" and source.npc_name or nil,
    map_id = valid_id(source.map_id) and source.map_id or nil,
    x = type(source.x) == "number" and source.x or nil,
    y = type(source.y) == "number" and source.y or nil,
    price = type(source.price) == "number" and source.price or nil,
    provenance = {},
  }
  if result.kind == "" then return nil end
  append_unique(result.provenance, provenance)
  if type(source.provenance) == "table" then
    for _, label in ipairs(source.provenance) do append_unique(result.provenance, label) end
  else
    append_unique(result.provenance, source.provenance)
  end
  return result
end

local function add_source(result, index, source, provenance)
  local normalized = normalize_source(source, provenance)
  if not normalized then return end
  local key = source_key(normalized)
  local existing = index[key]
  if existing then
    for _, label in ipairs(normalized.provenance) do append_unique(existing.provenance, label) end
    if not existing.npc_name and normalized.npc_name then existing.npc_name = normalized.npc_name end
    if not existing.price and normalized.price then existing.price = normalized.price end
    return
  end
  index[key] = normalized
  result.sources[#result.sources + 1] = normalized
end

function Service.resolve(recipe, providers)
  local result = { formula_item_id = nil, sources = {} }
  if type(recipe) ~= "table" or recipe.learned == true then return result end
  providers = type(providers) == "table" and providers or {}
  local formula_ids = recipe.recipe_item_ids
  if type(formula_ids) == "table" then
    for _, item_id in ipairs(formula_ids) do
      if valid_id(item_id) then result.formula_item_id = item_id break end
    end
  end
  if not result.formula_item_id then return result end

  local index = {}
  local builtin = providers.builtin_sources
  if type(builtin) == "table" then
    for _, source in ipairs(builtin[result.formula_item_id] or {}) do
      add_source(result, index, source, "内置资料")
    end
  end
  for _, source in ipairs(providers.external_sources or {}) do
    add_source(result, index, source)
  end
  return result
end

function Service.resolve_market(price, scan)
  price = type(price) == "table" and price or {}
  scan = type(scan) == "table" and scan or {}
  if price.status == "ok" and type(price.unit_price_copper) == "number" and price.unit_price_copper > 0 then
    return { state = "in_stock", lowest_price = price.unit_price_copper, observed_at = price.observed_at }
  end
  if scan.status == "complete" then
    return { state = "out_of_stock_after_scan", observed_at = scan.completed_at }
  end
  if scan.status == "unavailable" then return { state = "unavailable" } end
  return { state = "needs_scan" }
end

_G.AlchemyAdvisorProbeRecipeSourceService = Service
return Service
