-- BforW: compatibility layer for "The Deceiver's Gambit" (TDG), loaded after bfw_depth.lua (preload).
--   * Delfador's experience is TDG spell mana: BforW bonuses never feed it
--   * solo-Delfador scenarios stay quiet (no road decisions, champions, enemy scaling, relics, orders, hints)
--   * temporary summons and polymorph forms are marked bfw_temp (no kills, relics, traits, personalities)
--   * Part I saga from the army TDG stores away in S06, and BforW campaign state carried to Part II
-- Only wraps global bfw.* entry points; does nothing outside TDG.
local T = wml.tag
if not bfw then return end

-- ===================================================================
-- helpers
-- ===================================================================
local function undo_api(name)
  local x = wesnoth.experimental and wesnoth.experimental.game_events
  local f = x and rawget(x, name)
  if f then return f end
  local ok, g = pcall(function() return wesnoth.game_events[name] end)
  return ok and g or nil
end
local function undoable() local f = undo_api("set_undoable") if f then pcall(f, true) end end

local function safe(f, ...)
  local ok, err = pcall(f, ...)
  if not ok then pcall(wesnoth.log, "error", "BforW tdg: " .. tostring(err), true) end
  return ok
end

local function cur_unit()
  local c = wesnoth.current.event_context
  return c.x1 and wesnoth.units.get(c.x1, c.y1)
end

local function set_of(...) local s = {} for _, v in ipairs({...}) do s[v] = true end return s end

local TDG_SCN = set_of("00_Graduation", "01_Stirrings_of_War", "02_Fort_Garard", "03_The_Ambassador", "04_The_Sylvan_Seer",
  "05_The_Deceiver", "06_Ring_of_Swords", "07_The_Great_River", "07x_Weldyn_Court", "08_Ruins_of_Saurgrath",
  "08x_Field_Hospital", "09_Omaranth", "10_Houses_of_the_Dead", "10x_Elensefar_Outskirts", "11_Clan_Blackcrest",
  "11x_Revelry", "12_The_Traitor", "13_Revelry_Revisited", "13x_The_King_is_Dead", "14_Long_Live_the_Queen")

-- campaign ids of both parts start with "The Deceivers Gambit" (they share define CAMPAIGN_THE_DECEIVERS_GAMBIT);
-- the scenario ids are the fallback when the campaign entry cannot be read
local TDG_CACHE = {}
local function is_tdg()
  local scn = wesnoth.scenario.id
  if TDG_CACHE.scn == scn then return TDG_CACHE.v end
  local v
  local ok, c = pcall(function() return wesnoth.scenario.campaign end)
  local cid = ok and type(c) == "table" and c.id or nil
  if cid and tostring(cid) ~= "" then
    v = tostring(cid):find("The Deceivers Gambit", 1, true) == 1
  else
    v = TDG_SCN[scn] == true
  end
  TDG_CACHE = { scn = scn, v = v }
  return v
end
bfw.is_tdg = is_tdg

-- solo-Delfador scenarios: BforW stays out of the way
local QUIET = set_of("00_Graduation", "04_The_Sylvan_Seer", "10_Houses_of_the_Dead")
function bfw.tdg_quiet()
  return is_tdg() and QUIET[wesnoth.scenario.id] == true
end
-- hook consulted by hint_once in bfw.lua / bfw_depth.lua
bfw.quiet = bfw.tdg_quiet

local PART1_LAST, PART2_FIRST = "06_Ring_of_Swords", "07_The_Great_River"

-- ===================================================================
-- 1. Delfador's experience is spell mana: BforW never adds to it
-- ===================================================================
local function delf_snapshot()
  local s = {}
  for _, u in ipairs(wesnoth.units.find_on_map { id = "Delfador" }) do s[#s + 1] = { u = u, xp = u.experience } end
  for _, u in ipairs(wesnoth.units.find_on_recall { id = "Delfador" }) do s[#s + 1] = { u = u, xp = u.experience } end
  return s
end

local function delf_restore(s)
  for _, e in ipairs(s) do
    if e.u.valid and e.u.id == "Delfador" and e.u.experience > e.xp then e.u.experience = e.xp end
  end
end

-- laurels, mentors, healers, vengeance, boasters' kills (on_die), duel / rivals (on_victory), prisoner and quarrel (road decisions)
local function no_delf_xp(name)
  local f = bfw[name]
  if type(f) ~= "function" then return end
  bfw[name] = function(...)
    if not is_tdg() then return f(...) end
    local s = delf_snapshot()
    local ok, err = pcall(f, ...)
    pcall(delf_restore, s)
    if not ok then error(err, 0) end
  end
end
for _, n in ipairs({ "mentors", "healers", "on_die", "road_decision", "on_victory" }) do no_delf_xp(n) end

-- ===================================================================
-- 3. temporary summons and forms
-- ===================================================================
-- Animate Mud / Animate Fire recruits dissipate at the end of every scenario; polymorph creates a fresh
-- animal with id=Delfador (the real Delfador, with his relic and BforW variables, waits in a stored
-- variable and is unstored unchanged when the spell ends); S12 flies a Roc "Delfador" in a cutscene;
-- S10's allied ghosts do not follow the army.
local SUMMON_TREE = "Mudcrawler,Fire Guardian"   -- Giant Mudcrawler, Fire Wraith (and any branch) via the tree
local POLY = set_of("Frost Stoat Poly", "Cave Bear Poly", "Giant Crab", "Roc")

local function temp_kind(u)
  if u.side ~= 1 then return nil end
  if u.id == "roc_delfador" then return "form" end
  if u.id == "Delfador" then return POLY[u.type] and "form" or nil end
  if u:matches { type_adv_tree = SUMMON_TREE } then return "summon" end
  if wesnoth.scenario.id == "10_Houses_of_the_Dead" and u:matches { type_adv_tree = "Ghost" } then return "ghost" end
  return nil
end

local function mark(u)
  if not u or not u.valid or u.variables.bfw_temp then return end
  local k = temp_kind(u)
  if k then
    u.variables.bfw_temp = true
    u.variables.bfw_tdg_temp = k
  end
end

local function sweep()
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do mark(u) end
end

-- mark before the inner layers run (personality / background / gift rolls skip outsiders)
local _placed = bfw.on_unit_placed
function bfw.on_unit_placed()
  if is_tdg() then safe(function() mark(cur_unit()) end) end
  if _placed then _placed() end
end

local _recruit = bfw.on_recruit
function bfw.on_recruit()
  if is_tdg() then safe(function() mark(cur_unit()) end) end
  if _recruit then _recruit() end
end

local _marks = bfw.prestart_marks
function bfw.prestart_marks()
  if is_tdg() then safe(sweep) end
  if _marks then _marks() end
end

-- captured S10 ghosts change sides without any event: catch them before they can fight
-- (only S10 needs this; elsewhere recruits / unit placed / prestart / side turn already mark everything,
-- so no per-attack sweep over the whole army)
local GHOST_SCN = "10_Houses_of_the_Dead"
local _attack = bfw.on_attack
function bfw.on_attack()
  if wesnoth.scenario.id == GHOST_SCN and is_tdg() then safe(sweep) end
  if _attack then _attack() end
end

local _turn = bfw.side_turn_reset
function bfw.side_turn_reset()
  if is_tdg() and wesnoth.current.side == 1 then safe(sweep) end
  if _turn then _turn() end
end

-- ===================================================================
-- 2. quiet scenarios
-- ===================================================================
local _road = bfw.road_decision
function bfw.road_decision()
  if bfw.tdg_quiet() then return end
  _road()
end

-- scouts, secret paths, False Camp, enemy gold bonus and enemy war council
local _ct1 = bfw.council_turn1
function bfw.council_turn1()
  if bfw.tdg_quiet() then return end
  _ct1()
end

local _capture = bfw.on_capture
function bfw.on_capture()
  if bfw.tdg_quiet() then undoable() return end
  _capture()
end

-- ===================================================================
-- 5. two-part campaign: Part I saga, carrying the army's story to Part II
-- ===================================================================
local NS = "BforW_TDG"
local CARRY = "bfw_tdg_carry"
local CARRY_KEYS = { "bfw_glory", "bfw_glory_total", "bfw_threat_glory", "bfw_threat_dial", "bfw_threat_base",
  "bfw_council", "bfw_chron_old", "bfw_fallen", "bfw_fallen_names", "bfw_seed", "bfw_scn_count", "bfw_heir_count",
  "bfw_glory_told", "bfw_hint_told", "bfw_told_gear", "bfw_dec_used", "bfw_dec_last", "bfw_pending_refugees", "bfw_pending_bandits", "bfw_relic_promise",
  -- patch 0089: road-decision rewards still due and the coin / purse campaign total (lost between the parts until 0088;
  -- an older Part I save simply has none of them)
  "bfw_pend_patrol", "bfw_pend_orphan", "bfw_pend_fire", "bfw_pend_foe", "bfw_c1_gold" }
-- S06 stores the whole army; only these come back in Part II (stored_units_s06 is cleared unused in S11)
local STORED_BACK = { "stored_deoran2", "stored_methor", "stored_garard", "stored_familiar" }
local STORED_ALL = { "stored_units_s06", "stored_deoran2", "stored_methor", "stored_garard", "stored_familiar" }

local function stored_units(names)
  local out = {}
  for _, name in ipairs(names) do
    local ok, arr = pcall(wml.array_access.get, name)
    if ok and type(arr) == "table" then
      for _, cfg in ipairs(arr) do if type(cfg) == "table" and cfg.id then out[#out + 1] = cfg end end
    end
  end
  return out
end

local function cfg_var(cfg, key)
  local v = wml.get_child(cfg, "variables")
  return v and v[key]
end

local function has_id(list, id)
  return ("," .. (list or "") .. ","):find("," .. id .. ",", 1, true) ~= nil
end

local function add_id(list, id)
  if has_id(list, id) then return list end
  return (list or "") .. "," .. id
end

-- (a) the saga after S06: TDG has already stored and removed the army, so show it from the stored copies
local _saga = bfw.saga
function bfw.saga(final, last)
  if not (final and is_tdg() and wesnoth.scenario.id == PART1_LAST) then return _saga(final, last) end
  local placed = {}
  safe(function()
    for _, cfg in ipairs(stored_units(STORED_ALL)) do
      if tonumber(cfg.side) == 1 and not wesnoth.units.find_on_map { id = cfg.id }[1]
          and not wesnoth.units.find_on_recall { id = cfg.id }[1] then
        wesnoth.units.to_recall(cfg)
        placed[#placed + 1] = cfg.id
      end
    end
  end)
  local ok, err = pcall(_saga, final, last)
  for _, id in ipairs(placed) do
    local u = wesnoth.units.find_on_recall { id = id }[1]
    if u then pcall(wesnoth.units.erase, u) end
  end
  if not ok then error(err, 0) end
end

-- (b) save at the end of Part I
local function save_carry()
  local c = {}
  for _, k in ipairs(CARRY_KEYS) do
    local v = wml.variables[k]
    if v ~= nil and type(v) ~= "table" then c[k] = v end
  end
  -- relics and trophies of the fighters who return in Part II stay taken; the rest return to the pool (c)
  local kr, kt = "", ""
  for _, cfg in ipairs(stored_units(STORED_BACK)) do
    local r, t = cfg_var(cfg, "bfw_relic"), cfg_var(cfg, "bfw_trophy")
    if r and tostring(r):sub(1, 10) == "bfw_relic_" then kr = add_id(kr, tostring(r)) end
    if t then kt = add_id(kt, tostring(t)) end
  end
  c.kept_relics, c.kept_trophies = kr, kt
  for _, p in ipairs(wml.array_access.get("bfw_chron_list")) do
    c[#c + 1] = T.chron { title = p.title, text = p.text }
  end
  local hints = {}
  for _, h in ipairs((bfw._h and bfw._h.HINTS) or {}) do
    if wml.variables[h.id] then hints[h.id] = true end
  end
  c[#c + 1] = T.hints(hints)
  -- only relics that stay with the returning fighters keep their awakening; the rest go back to the pool fresh
  local awake = {}
  for id in tostring(kr):gmatch("[^,]+") do
    if wml.variables["bfw_awake_" .. id] then awake[id] = true end
  end
  -- awakened heirlooms (r6) keep their awakening too (their definitions travel below)
  for i = 1, tonumber(wml.variables.bfw_heir_count) or 0 do
    if wml.variables["bfw_awake_bfw_heir" .. i] then awake["bfw_heir" .. i] = true end
  end
  c[#c + 1] = T.awake(awake)
  for i = 1, tonumber(wml.variables.bfw_heir_count) or 0 do
    local id = "bfw_heir" .. i
    local h = wml.variables["bfw_heir_" .. id]
    if type(h) == "table" then
      c[#c + 1] = T.heir { id = id, kind = h.kind, arg = h.arg, name = h.name, description = h.description }
    end
  end
  wml.variables[CARRY] = c
  wesnoth.wml_actions.set_global_variable { namespace = NS, from_local = CARRY, to_global = CARRY, side = 1, immediate = true }
  wml.variables[CARRY] = nil
end

-- (b) load at the very start of Part II (before bfw.on_prestart rolls a new seed)
local function load_carry()
  wml.variables.bfw_tdg_carried = true
  wesnoth.wml_actions.get_global_variable { namespace = NS, from_global = CARRY, to_local = CARRY, side = 1 }
  local c = wml.variables[CARRY]
  wml.variables[CARRY] = nil
  if type(c) ~= "table" or (c.bfw_seed == nil and c.bfw_glory_total == nil) then return false end
  for _, k in ipairs(CARRY_KEYS) do
    if c[k] ~= nil then wml.variables[k] = c[k] end
  end
  local pages = {}
  for p in wml.child_range(c, "chron") do pages[#pages + 1] = { title = p.title, text = p.text } end
  if #pages > 0 then wml.array_access.set("bfw_chron_list", pages) end
  local hints = wml.get_child(c, "hints")
  if hints then for k, v in pairs(hints) do if type(k) == "string" and v then wml.variables[k] = true end end end
  local awake = wml.get_child(c, "awake")
  if awake then for k, v in pairs(awake) do if type(k) == "string" and v then wml.variables["bfw_awake_" .. k] = true end end end
  for h in wml.child_range(c, "heir") do
    if h.id then wml.variables["bfw_heir_" .. h.id] = { kind = h.kind, arg = h.arg, name = h.name, description = h.description } end
  end
  -- (c) rebuilt from what still exists; relic_sync() adds what side 1 holds now
  wml.variables.bfw_relics_taken = c.kept_relics or ""
  wml.variables.bfw_trophies = c.kept_trophies or ""
  if bfw.chron then
    bfw.chron("Армия помнит первый поход: славы за него — " .. tostring(c.bfw_glory_total or 0) .. ", битв — " .. tostring(c.bfw_scn_count or 0) .. ".")
  end
  return true
end

-- (c) relics and trophies that side 1 (map, recall list, fighters TDG keeps in variables) holds count as taken
local function relic_sync()
  local taken, troph = wml.variables.bfw_relics_taken or "", wml.variables.bfw_trophies or ""
  local t0, r0 = taken, troph
  local function note(r, t)
    if r and tostring(r):sub(1, 10) == "bfw_relic_" then taken = add_id(taken, tostring(r)) end
    if t and t ~= "" then troph = add_id(troph, tostring(t)) end
  end
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do note(u.variables.bfw_relic, u.variables.bfw_trophy) end
  for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do note(u.variables.bfw_relic, u.variables.bfw_trophy) end
  for _, cfg in ipairs(stored_units(STORED_BACK)) do note(cfg_var(cfg, "bfw_relic"), cfg_var(cfg, "bfw_trophy")) end
  if taken ~= t0 then wml.variables.bfw_relics_taken = taken end
  if troph ~= r0 then wml.variables.bfw_trophies = troph end
end

local _pre = bfw.on_prestart
function bfw.on_prestart()
  local tdg = is_tdg()
  local scn = wesnoth.scenario.id
  -- "fresh Part II": BforW's prestart has never run in this campaign (bfw_threat_scn is set by it).
  -- Not bfw_seed: S07's own prestart places Lynyan/Ritharran with [unit], and their "unit placed"
  -- event (personality roll) sets bfw_seed before this runs.
  if tdg and scn == PART2_FIRST and not wml.variables.bfw_tdg_carried and wml.variables.bfw_threat_scn == nil
      and wml.variables.bfw_scn_count == nil then
    safe(load_carry)
  end
  _pre()
  if not tdg then return end
  safe(relic_sync)
  if QUIET[scn] then
    -- no champions (turn 2/8/14), defectors, enemy veterans, enemy gold bonus / war council; no council orders
    wml.variables.bfw_threat = 0
    wml.variables.bfw_threat_t1 = scn
    wml.variables.bfw_champ_scn = scn
    wml.variables.bfw_champ_key = scn .. ":2"
    wml.variables.bfw_defect_scn = scn
    wml.variables.bfw_council_used_scn = scn
    wml.variables.bfw_council_used = ",reserves,banner,medal,miracle"
    wml.variables.bfw_tdg_quiet = true   -- read by WesMart's shop menus
  else
    wml.variables.bfw_tdg_quiet = nil
  end
end

function bfw.laurel_skip(u)
  return is_tdg() and u.id == "Delfador"
end

local _vic = bfw.on_victory
function bfw.on_victory()
  if not is_tdg() then return _vic() end
  safe(function()
    for _, u in ipairs(wesnoth.units.find_on_map { id = "Delfador" }) do
      -- laurels go to the best fighter other than Delfador (bfw.laurel_skip below); his damage stays counted: until
      -- patch 0088 it was erased here, and his «Счастливая монета» / «Кошель атамана» never paid (bfw.c1_victory)
      -- a polymorph form is replaced by the real Delfador in TDG's own victory handler: never erase it here
      if u.variables.bfw_tdg_temp == "form" then
        u.variables.bfw_temp = nil
        u.variables.bfw_tdg_temp = nil
      end
    end
  end)
  -- the Part I -> II carry-over is saved even if an inner victory layer fails
  local ok, err = pcall(_vic)
  if wesnoth.scenario.id == PART1_LAST then safe(save_carry) end
  if not ok then error(err, 0) end
end

bfw.tdg = { is_tdg = is_tdg, quiet = bfw.tdg_quiet, mark = mark, save = save_carry, load = load_carry, sync = relic_sync }

-- solo scenarios (S00, S04, S10) give no army glory: Delfador fights alone, the army's renown doesn't grow
local _glory = bfw.glory
function bfw.glory(n, threat)
  if is_tdg() and bfw.tdg_quiet() then return end
  return _glory(n, threat)
end

-- ===================================================================
-- 6. enemy strength in TDG (balance review r2) -- self-contained block, keep it LAST in this file
-- TDG counts as a short campaign (5 glory per victory, BFW_SHORT_CAMPAIGN) but has 14+ battles,
-- fought by a small army that Delfador's spells carry. Here the glory part of «Сила врага» counts
-- victory glory at the normal rate (x3/5), and the tier before the «Испытание» dial is capped
-- (Part I <= 2, Part II <= 4). Only ever LOWERS bfw_threat, which enemy veterans, champions, the
-- enemy war council and the enemy gold bonus read; bfw_threat_base (bfw.lua's own bookkeeping
-- and change messages) stays untouched. The player's dial still applies on top of the cap.
-- ===================================================================
local TDG_THREAT_CAP = { part1 = 2, part2 = 4 }
local TDG_GLORY_RATE = 3 / 5   -- 3 glory per victory (normal campaigns) instead of 5

-- level-3+ recruits of the army (same count as bfw.lua's threat_base: no leader, no heroes, no helpers)
local function tdg_threat_n3()
  local n = 0
  local function count(list)
    for _, u in ipairs(list) do
      if u.level >= 3 and not u.canrecruit and not (bfw.outsider and bfw.outsider(u))
          and tostring(u.id):match("%-%d+$") then n = n + 1 end
    end
  end
  count(wesnoth.units.find_on_map { side = 1 })
  count(wesnoth.units.find_on_recall { side = 1 })
  return n
end

local function tdg_threat_part1(scn)
  local n = tonumber(tostring(scn):match("^(%d+)"))
  return n ~= nil and n <= 6
end

-- the TDG tier for a raw tier, under the cap of the part scenario scn belongs to
local function tdg_threat_capped(raw, scn)
  local gt = math.floor((tonumber(wml.variables.bfw_threat_glory) or 0) * TDG_GLORY_RATE)
  local dial = math.floor(tonumber(wml.variables.bfw_threat_dial) or 0)
  local cap = tdg_threat_part1(scn) and TDG_THREAT_CAP.part1 or TDG_THREAT_CAP.part2
  local base = math.min(cap, math.min(5, gt // (bfw.THREAT_DIV or 16)) + math.min(1, tdg_threat_n3() // 4))
  return math.floor(math.max(0, math.min(raw, base + dial))), cap
end

local function tdg_threat_adjust()
  local scn = wesnoth.scenario.id
  if wml.variables.bfw_threat_scn ~= scn or QUIET[scn] then return end
  local s1 = wesnoth.sides[1]
  if not s1 or s1.controller == "ai" or s1.controller == "null" then return end
  local raw = tonumber(wml.variables.bfw_threat) or 0
  if raw <= 0 then return end
  local tier, cap = tdg_threat_capped(raw, scn)
  if tier >= raw then return end
  wml.variables.bfw_threat = tier
  local key = scn .. ":" .. raw .. ">" .. tier
  if bfw.chron and wml.variables.bfw_tdg_threat_told ~= key then
    wml.variables.bfw_tdg_threat_told = key
    bfw.chron("Отряд Делфадора невелик: сила врага в этом бою — " .. tier .. " вместо " .. raw
      .. " (в этом походе слава побед весит меньше, предел до испытания — " .. cap .. ").")
  end
end

-- «Штаб → Испытание» shows the tier "from the next battle": in TDG the same cap applies (bfw.lua asks this hook)
function bfw.threat_preview(raw)
  if not is_tdg() then return raw end
  local nxt = tostring(wesnoth.scenario.next or "")
  local scn = TDG_SCN[nxt] and nxt or wesnoth.scenario.id
  return (tdg_threat_capped(tonumber(raw) or 0, scn))
end

local _pre_r2 = bfw.on_prestart
function bfw.on_prestart()
  _pre_r2()
  if is_tdg() then safe(tdg_threat_adjust) end
end
