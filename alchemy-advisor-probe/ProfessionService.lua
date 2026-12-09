local Service = {}

function Service.store_snapshot(db, snapshot)
  if type(db) ~= "table" or type(snapshot) ~= "table"
    or type(snapshot.owner_id) ~= "string" or snapshot.owner_id == ""
    or type(snapshot.profession_key) ~= "string" or snapshot.profession_key == "" then
    return { status = "invalid" }
  end

  db.profession_snapshots = db.profession_snapshots or {}
  db.profession_snapshots[snapshot.owner_id] = db.profession_snapshots[snapshot.owner_id] or {}
  db.profession_snapshots[snapshot.owner_id][snapshot.profession_key] = snapshot
  return { status = "ok", snapshot = snapshot }
end

local function is_better_candidate(candidate, current)
  if not current then
    return true
  end

  local candidate_skill = tonumber(candidate.skill_level) or 0
  local current_skill = tonumber(current.skill_level) or 0
  if candidate_skill ~= current_skill then
    return candidate_skill > current_skill
  end

  local candidate_captured = tonumber(candidate.captured_at) or 0
  local current_captured = tonumber(current.captured_at) or 0
  if candidate_captured ~= current_captured then
    return candidate_captured > current_captured
  end

  return tostring(candidate.owner_id or "") < tostring(current.owner_id or "")
end

function Service.resolve_profession_state(snapshots, current_owner_id, profession_key, secondary)
  snapshots = type(snapshots) == "table" and snapshots or {}
  local current = type(snapshots[current_owner_id]) == "table"
    and snapshots[current_owner_id][profession_key] or nil
  if type(current) == "table" then
    return { status = "current", crafter = current, secondary = secondary == true }
  end

  if secondary == true then
    return { status = "unavailable", crafter = nil, secondary = true }
  end

  local best
  for owner_id, professions in pairs(snapshots) do
    local candidate = type(professions) == "table" and professions[profession_key] or nil
    if type(candidate) == "table" then
      candidate.owner_id = candidate.owner_id or owner_id
      if is_better_candidate(candidate, best) then
        best = candidate
      end
    end
  end

  if best then
    return { status = "account", crafter = best, secondary = false }
  end
  return { status = "unavailable", crafter = nil, secondary = false }
end

_G.AlchemyAdvisorProbeProfessionService = Service
return Service
