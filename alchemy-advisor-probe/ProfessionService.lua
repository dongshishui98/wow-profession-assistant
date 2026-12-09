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

_G.AlchemyAdvisorProbeProfessionService = Service
return Service
