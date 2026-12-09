local Registry = {}

Registry.list = {
  { key = "alchemy", name = "炼金术", ala_spell_id = 2259, skill_line_names = { "炼金术", "Alchemy" } },
  { key = "blacksmithing", name = "锻造", ala_spell_id = 2018, skill_line_names = { "锻造", "Blacksmithing" } },
  { key = "enchanting", name = "附魔", ala_spell_id = 7411, skill_line_names = { "附魔", "Enchanting" } },
  { key = "engineering", name = "工程学", ala_spell_id = 4036, skill_line_names = { "工程学", "Engineering" } },
  { key = "leatherworking", name = "制皮", ala_spell_id = 2108, skill_line_names = { "制皮", "Leatherworking" } },
  { key = "tailoring", name = "裁缝", ala_spell_id = 3908, skill_line_names = { "裁缝", "Tailoring" } },
  { key = "cooking", name = "烹饪", ala_spell_id = 2550, skill_line_names = { "烹饪", "Cooking" }, secondary = true },
  { key = "first_aid", name = "急救", ala_spell_id = 3273, skill_line_names = { "急救", "First Aid" }, secondary = true },
}

Registry.by_key = {}
for _, profession in ipairs(Registry.list) do
  Registry.by_key[profession.key] = profession
end

_G.AlchemyAdvisorProbeProfessionRegistry = Registry
return Registry
