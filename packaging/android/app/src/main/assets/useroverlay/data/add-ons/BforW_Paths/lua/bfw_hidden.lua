-- BforW «Скрытые ветки» (hidden branches): a fighter of the player's army who fights in a particular way unlocks a
-- hidden unit type, offered at its next advancement next to the normal options. Loaded last by the preload event
-- (after bfw.lua … bfw_legend.lua); data in lua/bfw_hidden_data.lua (generated from gen/specs_r8.py).
-- Design: /root/tdgw/design/hidden_branches.md.
--
--   counters  u.variables.bfw_hb_* (+ the existing bfw_race_undead / bfw_race_troll of bfw.on_die), kept for the
--             fighter's whole life: die (kills), attack end (fights), side turn -> turn refresh (heals), capture.
--   teaser    a floating note once per stage (half the need: «что-то пробуждается…», met: «путь пробудился!») and a line /
--             a sign in «Боец». The class is never named.
--   offer     pre advance (player sides only): the object bfw_hb_offer (bfw.offer_once, new_advancement types=…);
--             bfw.on_post_advance removes it again (no sticky advances_to), the prestart sweep too.
--   blocks    bfw.HB_BLOCK[type] (preload events under the campaign #ifdef, specs_r8.HB_BLOCK): campaigns whose
--             type_adv_tree checks would miss the hidden type.
-- Hidden types are classes, not «отличия»: they take no slot (bfw.slots_used never counts them).
local T = wml.tag
if not bfw or not BFW_HIDDEN or not BFW_HB then return end
-- Match the unit WML filters. Bare C* and K* exclude even decorative overlays.
local FORT_OR_VILLAGE = "C*,K*,C*^Kov,C*^Cov,C*^Edt,C*^Edb,C*^Es,C*^Esa,C*^Eb,C*^Ebn,C*^Ecf,C*^Efm,C*^Em,C*^Emf,K*^Kov,K*^Cov,K*^Edt,K*^Edb,K*^Es,K*^Esa,K*^Eb,K*^Ebn,K*^Ecf,K*^Efm,K*^Em,K*^Emf,*^V*"
local P, D = BFW_HIDDEN, BFW_HB

-- ===================================================================
-- small helpers (mirrors of bfw.lua's file-local ones)
-- ===================================================================
local function player_side(side)
  local s = wesnoth.sides[side]
  return s and s.controller ~= "ai" and s.controller ~= "null"
end
local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function uname(u)
  if bfw_uname then return bfw_uname(u) end
  if u.name and tostring(u.name) ~= "" then return esc(u.name) end
  local t = wesnoth.unit_types[u.type]
  return esc(t and t.name or u.type)
end
local function sfx(name) pcall(wesnoth.audio.play, name) end
local function label(u, text, color)
  if not u or u.valid ~= "map" then return end
  wesnoth.interface.float_label(u.x, u.y, string.format("<span color='%s'>%s</span>", color or "#ffd700", text))
end
local function charmed(u) return u.status.cse_charmed or u.variables.real_side ~= nil end
local function outsider(u)
  if bfw.outsider then return bfw.outsider(u) end
  return u.variables.bfw_temp or charmed(u)
end
-- the capture that moved a counter must not be undone (a redo would count it twice); same lookup as bfw.lua's
local function no_undo()
  local x = wesnoth.experimental and wesnoth.experimental.game_events
  local f = x and rawget(x, "set_undoable")
  if not f then
    local ok, ge = pcall(function() return wesnoth.game_events.set_undoable end)
    f = ok and ge or nil
  end
  if f then pcall(f, false) end
end
local function have_sound(p)
  local ok, have = pcall(function() return filesystem.have_file("~add-ons/BforW_Paths/sounds/" .. p) end)
  return ok and have
end

local HINTS = {
  { id = "bfw_hint_hidden", title = "Скрытые пути",
    text = "Некоторые бойцы, сражаясь особым образом, пробуждают в себе иной путь развития. Признаки видны в окне «Боец» (долгое нажатие на бойца). Пробудившийся путь появится среди вариантов при следующем повышении уровня.\n\nВ окне повышения скрытый путь ничем не помечен. Если выбрать другой путь, скрытый пропадает: у нового класса свои скрытые пути." },
}
local HINT_BY = {}
do
  local EXP = bfw._h
  for _, h in ipairs(HINTS) do
    HINT_BY[h.id] = h
    if EXP and EXP.HINTS and EXP.HINT_BY and not EXP.HINT_BY[h.id] then
      EXP.HINTS[#EXP.HINTS + 1] = h
      EXP.HINT_BY[h.id] = h
    end
  end
end
local function hint_once(var, u)
  -- the shared note (bfw.lua): first hint of a campaign in normal size, unread counter in «Штаб → Справка»
  if bfw.hint_note then return bfw.hint_note(var, u, HINT_BY[var] and HINT_BY[var].title) end
  if wml.variables[var] then return end
  if bfw.quiet and bfw.quiet() then return end
  wml.variables[var] = true
  local at = u
  if not (at and at.valid == "map") then at = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1] end
  if at and HINT_BY[var] then
    wesnoth.interface.float_label(at.x, at.y, "<span color='#a0d0ff'><small>справка: " .. HINT_BY[var].title .. "</small></span>")
  end
end

-- ===================================================================
-- who
-- ===================================================================
bfw.HB_BLOCK = bfw.HB_BLOCK or {}
function bfw.hb_block(list)
  for _, t in ipairs(list or {}) do bfw.HB_BLOCK[t] = true end
end
local DENY = D.deny or {}

-- counters are kept for the army's own fighters (no helpers, charmed foes, plague-raised corpses). Content C1: leaders
-- and story heroes count too (a relic in their hands can wake by a counter); the offer (hb_eligible) stays strict.
local function countable(u)
  if not u or not u.valid or not player_side(u.side) then return false end
  if outsider(u) or u.variables.bfw_raised then return false end
  return true
end
function bfw.hb_eligible(u)
  if not countable(u) then return false end
  if u.canrecruit or not u.renamable then return false end
  if DENY[u.id] then return false end
  if bfw.HERO_TYPES and bfw.HERO_TYPES[u.type] then return false end
  return true
end
-- bugfix: the target must have the fighter's gender (Saurian Skirmisher -> female-only Raider, Saurian Augur ->
-- male-only Clutchkeeper: the fighter kept its gender on a type without that variant)
local function entry_ok(e, u)
  local ut = wesnoth.unit_types[e.t]
  if ut == nil or bfw.HB_BLOCK[e.t] then return false end
  if not u then return true end
  local want = u.gender or "male"
  for x in tostring(ut.__cfg.gender or "male"):gmatch("[^,%s]+") do if x == want then return true end end
  return false
end
-- a counter's value toward a need. Balance r11: villages = enemy-owned captures (bfw_hb_villages, 1 each) + half the
-- neutral ones (bfw_hb_vneutral, ½ each, rounded down) — two counters, so older saves keep their count as it was.
-- HBL3: rows with the pseudo-counter PATH offer the hidden L3 of a hidden L2 (standing on that L2 is the proof):
-- always met, never teased (the surprise of that level-up), and they silence the teaser of a counter row to the same type
local PATH = "bfw_hb_path"
local function path_to(list, t)
  for _, e in ipairs(list) do if e.c == PATH and e.t == t then return true end end
  return false
end
local function hb_val(u, c)
  if c == PATH then return 1000000 end
  local v = tonumber(u.variables[c]) or 0
  if c == "bfw_hb_villages" then v = v + math.floor((tonumber(u.variables.bfw_hb_vneutral) or 0) / 2) end
  return v
end
bfw.hb_val = hb_val

-- balance r12: the need of an entry in this campaign. Paced campaign (bfw.pace > 1, bfw_legend.lua): n' = max(1,
-- round(n / s)), s = pace^HB_PACE_EXP; the teaser at round(tz / s) inside 1 … n'−1 (none when n' = 1). Pace 1: the
-- generated n / tz. Square root, not the full pace: counters grow with fights like XP does, so the chance per level-up
-- hardly depends on the campaign's length (real-engine TB r12: 4–7 offers in 4 battles); only the slow counters
-- (hold, heals, villages: per turn, lifetime of the fighter) are battle-bound. Counters themselves are never touched.
bfw.HB_PACE_EXP = 0.5
local function need_of(e)
  local p = bfw.pace and bfw.pace() or 1
  if p <= 1 then return e.n, e.tz end
  local s = p ^ bfw.HB_PACE_EXP
  local n = math.max(1, math.floor(e.n / s + 0.5))
  local tz = 0
  if e.tz > 0 and n >= 2 then tz = math.max(1, math.min(n - 1, math.floor(e.tz / s + 0.5))) end
  return n, tz
end
bfw.hb_need = need_of

-- 0: nothing, 1: half way (teaser), 2: met — for the entries of u's current type
local function stage(u)
  local list = P[u.type]
  if not list or not bfw.hb_eligible(u) then return 0 end
  local best = 0
  for _, e in ipairs(list) do
    if entry_ok(e, u) and not path_to(list, e.t) then
      local v = hb_val(u, e.c)
      local n, tz = need_of(e)
      if v >= n then best = 2
      elseif tz > 0 and v >= tz and best < 1 then best = 1 end
    end
  end
  return best
end
bfw.hb_stage = stage

-- ===================================================================
-- teaser
-- ===================================================================
function bfw.hb_tease(u)
  if not u or not u.valid then return end
  if bfw.relic_wake_check then pcall(bfw.relic_wake_check, u) end   -- content C1: relic awakening by counters
  local st = stage(u)
  if st == 0 then return end
  local v = u.variables
  local seen = (v.bfw_hb_seen_at == u.type) and (tonumber(v.bfw_hb_seen) or 0) or 0
  if st <= seen then return end
  v.bfw_hb_seen = st
  v.bfw_hb_seen_at = u.type
  if st == 2 then
    label(u, "путь пробудился!", "#c080ff")
    if bfw.moment then bfw.moment(u, "awaken") end   -- with its sound (bfw_look.lua bfw.MOMENT_SFX.awaken)
    if bfw.say then bfw.say(uname(u) .. ": путь пробудился!", "#c080ff") end
  else
    label(u, "что-то пробуждается…", "#c080ff")
  end
  hint_once("bfw_hint_hidden", u)
end

local function inc(u, key, n)
  local v = u.variables
  v[key] = (tonumber(v[key]) or 0) + (n or 1)
end

-- ===================================================================
-- counters: kills (die)
-- ===================================================================
local function has_special(u, sid)
  for _, a in ipairs(u.attacks) do
    local ok, sp = pcall(function() return a.specials end)
    if ok and type(sp) == "table" then
      for _, c in ipairs(sp) do
        if type(c) == "table" and type(c[2]) == "table" and c[2].id == sid then return true end
      end
    end
  end
  return false
end
local function has_attack_type(u, typ)
  for _, a in ipairs(u.attacks) do if a.type == typ then return true end end
  return false
end
local function lawful_bonus(x, y)
  local sch = wesnoth.schedule
  if not (sch and sch.get_illumination) then return 0 end
  local ok, tod = pcall(sch.get_illumination, { x, y })
  if ok and type(tod) == "table" then return tonumber(tod.lawful_bonus) or 0 end
  return 0
end

-- content C1 fliers fix: in 1.19.29 the drake movetypes have flying=yes commented out; ships report flying=yes.
-- A flier = flying but not a ship, or a drake whose movetype is not drakefoot (the Clasher line walks).
local function movetype(u)
  local ut = wesnoth.unit_types[u.type]
  local ok, mt = pcall(function() return ut and ut.__cfg.movement_type end)
  return ok and mt or nil
end
local function flier(u)
  local mt = movetype(u)
  if u.flying then return mt ~= "ship" end
  return u.race == "drake" and mt ~= "drakefoot"
end
bfw.hb_flier = flier
local BEASTS = { wolf = true, monster = true, bats = true, gryphon = true, cats = true, falcon = true, raven = true, horse = true }
local function beast(u) return BEASTS[u.race] or D.mounted[u.type] or false end
local CTX   -- attack -> attack end of one fight
local LASTATT = {}   -- content C1: the last attack's attacker and moves spent (die can come after attack end)

-- Include surface decorations without granting progress on bridges or in villages.
local DROWN_TERRAIN = "W*,S*,W*^Ewl,W*^Ewf,W*^Ewsh,W*^Es,W*^Em,W*^Emf,W*^Edt,W*^Edb,W*^Efm,W*^Esa,S*^Ewl,S*^Ewf,S*^Ewsh,S*^Es,S*^Em,S*^Emf,S*^Edt,S*^Edb,S*^Efm,S*^Esa"
local function drowned(dead)
  return dead.race ~= "merman" and dead.race ~= "naga" and dead:matches { T.filter_location { terrain = DROWN_TERRAIN } }
end

function bfw.hb_kill(k, dead)
  if not countable(k) then return end
  if not wesnoth.sides.is_enemy(k.side, dead.side) then return end
  if dead.race == "mechanical" or dead.level == 0 or #dead.attacks == 0 or charmed(dead) then return end
  if dead.canrecruit then inc(k, "bfw_hb_leaders") end
  if D.mounted[dead.type] then inc(k, "bfw_hb_mounted") end
  if bfw.base_level(dead) > bfw.base_level(k) then inc(k, "bfw_hb_bigkills") end   -- Д1: type levels (items raise u.level)
  local lb = lawful_bonus(k.x, k.y)
  if lb < 0 then inc(k, "bfw_hb_nightk") elseif lb > 0 then inc(k, "bfw_hb_dayk") end
  if flier(dead) then inc(k, "bfw_hb_fliers") end
  if beast(dead) then inc(k, "bfw_hb_beasts") end
  -- charge: the killer attacked after spending >= 5 movement points this turn
  if LASTATT.aid == k.id and LASTATT.turn == wesnoth.current.turn and LASTATT.side == wesnoth.current.side
      and (LASTATT.spent or 0) >= 5 then inc(k, "bfw_hb_charge") end
  if has_special(dead, "magical") then inc(k, "bfw_hb_mages") end
  if has_attack_type(dead, "fire") then inc(k, "bfw_hb_burners") end
  if drowned(dead) then
    inc(k, "bfw_hb_drown")
  end
  if dead:matches { T.filter_location { terrain = FORT_OR_VILLAGE } } then inc(k, "bfw_hb_siegek") end
end

-- ===================================================================
-- balance r11: participation credit. A fighter that dealt at least half the victim's max HP in this scenario (all its
-- fights against that victim) counts the victim's flier / mage / mounted / drowned counters even without the killing
-- blow. Damage ledger: wml.variables.bfw_hb_dmg = [{ v = victim id, p = fighter id, d = damage }], bfw_hb_dmg_scn =
-- the scenario it belongs to (a new scenario starts empty); entries of a dead victim are dropped at its death.
-- ===================================================================
local ASSIST = { "bfw_hb_fliers", "bfw_hb_mages", "bfw_hb_mounted", "bfw_hb_drown", "bfw_hb_beasts" }
local function ledger()
  if wml.variables.bfw_hb_dmg_scn ~= wesnoth.scenario.id then
    wml.variables.bfw_hb_dmg = nil
    wml.variables.bfw_hb_dmg_scn = wesnoth.scenario.id
    return {}
  end
  return wml.array_access.get("bfw_hb_dmg") or {}
end
function bfw.hb_dmg_add(p, victim, dmg)
  if not p or not victim or not dmg or dmg <= 0 then return end
  local list = ledger()
  for _, e in ipairs(list) do
    if e.v == victim.id and e.p == p.id then
      e.d = (tonumber(e.d) or 0) + dmg
      wml.array_access.set("bfw_hb_dmg", list)
      return
    end
  end
  list[#list + 1] = { v = victim.id, p = p.id, d = dmg }
  wml.array_access.set("bfw_hb_dmg", list)
end
-- the kill counters an assist gives (subset of bfw.hb_kill: what the victim was, not how the fighter fought)
local function assist_keys(dead)
  local out = {}
  if flier(dead) then out[#out + 1] = "bfw_hb_fliers" end
  if beast(dead) then out[#out + 1] = "bfw_hb_beasts" end
  if has_special(dead, "magical") then out[#out + 1] = "bfw_hb_mages" end
  if D.mounted[dead.type] then out[#out + 1] = "bfw_hb_mounted" end
  if drowned(dead) then
    out[#out + 1] = "bfw_hb_drown"
  end
  return out
end
bfw.HB_ASSIST = ASSIST
function bfw.hb_assist(dead, killer_id)
  if wml.variables.bfw_hb_dmg_scn ~= wesnoth.scenario.id then return end
  local list = ledger()
  local keep, credit = {}, {}
  for _, e in ipairs(list) do
    if e.v == dead.id then
      if e.p ~= killer_id and (tonumber(e.d) or 0) * 2 >= dead.max_hitpoints then credit[#credit + 1] = e.p end
    else
      keep[#keep + 1] = e
    end
  end
  if #keep ~= #list then
    if #keep > 0 then wml.array_access.set("bfw_hb_dmg", keep) else wml.variables.bfw_hb_dmg = nil end
  end
  if #credit == 0 then return end
  if dead.race == "mechanical" or dead.level == 0 or #dead.attacks == 0 or charmed(dead) then return end
  local keys = assist_keys(dead)
  if #keys == 0 then return end
  for _, pid in ipairs(credit) do
    local p = wesnoth.units.get(pid)
    if p and p.valid == "map" and countable(p) and wesnoth.sides.is_enemy(p.side, dead.side) then
      for _, k in ipairs(keys) do inc(p, k) end
      pcall(bfw.hb_tease, p)
    end
  end
end

local _die = bfw.on_die
function bfw.on_die()
  local c = wesnoth.current.event_context
  local dead = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local k = c.x2 and wesnoth.units.get(c.x2, c.y2)
  if k and dead and k.id == dead.id then k = nil end
  if _die then _die() end   -- the existing kill counters (bfw_race_*), titles, trophies …
  if k and dead and k.valid then
    local ok, err = pcall(bfw.hb_kill, k, dead)
    if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
    if k.valid then pcall(bfw.hb_tease, k) end
  end
  if dead then
    local ok, err = pcall(bfw.hb_assist, dead, k and k.id)
    if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
  end
end

-- ===================================================================
-- counters: fights (attack end)
-- ===================================================================
CTX = nil   -- attack -> attack end of one fight (same synced action: never saved in between)
local function inert(u) return u.race == "mechanical" or u.level == 0 or #u.attacks == 0 end

local _att = bfw.on_attack
function bfw.on_attack()
  if _att then _att() end
  CTX = nil
  local c = wesnoth.current.event_context
  local a = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local d = c.x2 and wesnoth.units.get(c.x2, c.y2)
  if not (a and d) then return end
  local w = wml.get_child(c, "weapon")
  LASTATT = { aid = a.id, spent = a.max_moves - a.moves, turn = wesnoth.current.turn, side = wesnoth.current.side }
  CTX = { aid = a.id, did = d.id, as = a.side, ds = d.side, ahp = a.hitpoints, dhp = d.hitpoints,
    ainert = inert(a), dinert = inert(d), strikes = tonumber(w and w.number) or 0,
    enemy = wesnoth.sides.is_enemy(a.side, d.side),
    -- content C1: moves spent before the attack (charge), the attacker's kind (defmount / defflier / defmagic),
    -- the weapon's range (flank), a wounded ally or the leader next to the defender (guard)
    spent = a.max_moves - a.moves, amount = D.mounted[a.type] or false, aflier = flier(a),
    amagic = w and w.name and (function()
      for _, at in ipairs(a.attacks) do
        if at.name == w.name then
          local ok, sp = pcall(function() return at.specials end)
          if ok and type(sp) == "table" then for _, s in ipairs(sp) do if type(s) == "table" and type(s[2]) == "table" and s[2].id == "magical" then return true end end end
        end
      end
      return false end)() or false,
    melee = tostring(w and w.range or "") == "melee",
    dguard = (function()
      for _, n in ipairs(wesnoth.units.find_on_map { side = d.side, T.filter_adjacent { id = d.id } }) do
        if n.id ~= d.id and (n.canrecruit or n.hitpoints * 2 <= n.max_hitpoints) then return true end
      end
      return false end)(),
    aflank = #wesnoth.units.find_on_map { side = a.side, T.filter_adjacent { id = d.id }, T["not"] { id = a.id } } > 0 }
end

-- the once-per-enemy-side-turn marks (bfw_hb_{hold,guard,defmount,defflier,defmagic,flank}_at; «Пояс скалолаза» wakes on
-- bfw_hb_hold): until patch 0088 the stamp was "turn/side" only, so turn 3 of side 2 in the NEXT scenario (or a replayed
-- map) matched the old mark and the first held assault there was not counted. Now the scenario id and a run number
-- (bfw_scn_run, +1 at every prestart; a reload mid-turn keeps it) come first. Earned progress is untouched; an old
-- "turn/side" mark never matches the new form.
function bfw.hb_stamp(side)
  return tostring(wesnoth.scenario.id) .. "#" .. tostring(wml.variables.bfw_scn_run or 0) .. "/" .. wesnoth.current.turn .. "/" .. tostring(side)
end
local _preHB = bfw.on_prestart
function bfw.on_prestart()
  wml.variables.bfw_scn_run = (tonumber(wml.variables.bfw_scn_run) or 0) + 1
  if _preHB then return _preHB() end
end

function bfw.hb_fight(c, ctx)
  if not ctx or not ctx.enemy then return end
  local a = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local d = c.x2 and wesnoth.units.get(c.x2, c.y2)
  if a and (a.id ~= ctx.aid or a.side ~= ctx.as) then a = nil end
  if d and (d.id ~= ctx.did or d.side ~= ctx.ds) then d = nil end
  local out = {}
  -- balance r11: the participation ledger (damage of the army's fighters to living enemies)
  if a and d then
    if countable(a) and d.hitpoints < ctx.dhp then bfw.hb_dmg_add(a, d, ctx.dhp - d.hitpoints) end
    if countable(d) and a.hitpoints < ctx.ahp then bfw.hb_dmg_add(d, a, ctx.ahp - a.hitpoints) end
  end
  -- low HP survival: either side, lost HP in this fight and ended at ≤ 25%
  if a and not ctx.dinert and countable(a) and a.hitpoints < ctx.ahp and a.hitpoints * 4 <= a.max_hitpoints then
    inc(a, "bfw_hb_lowhp") out[a.id] = a
  end
  if d and not ctx.ainert and countable(d) then
    if d.hitpoints < ctx.dhp and d.hitpoints * 4 <= d.max_hitpoints then inc(d, "bfw_hb_lowhp") out[d.id] = d end
    -- evade: the attacker swung 2+ strikes and not one drew blood
    if ctx.strikes >= 2 and d.hitpoints >= ctx.dhp then inc(d, "bfw_hb_evade") out[d.id] = d end
    -- content C1: guard (defended next to a badly wounded ally or the leader, once per enemy side turn) and the
    -- defensive kinds: the attacker was a rider / a flier / used a magical weapon (each once per enemy side turn)
    local stamp1 = bfw.hb_stamp(ctx.as)
    if ctx.dguard and d.variables.bfw_hb_guard_at ~= stamp1 then
      d.variables.bfw_hb_guard_at = stamp1
      inc(d, "bfw_hb_guard") out[d.id] = d
    end
    for key, on in pairs({ bfw_hb_defmount = ctx.amount, bfw_hb_defflier = ctx.aflier, bfw_hb_defmagic = ctx.amagic }) do
      if on and d.variables[key .. "_at"] ~= stamp1 then
        d.variables[key .. "_at"] = stamp1
        inc(d, key) out[d.id] = d
      end
    end
    -- hold: defended a village or a castle and is still standing; at most once per enemy side turn (r10: a swarm of
    -- weak attacks in one turn is one held assault)
    if d:matches { T.filter_location { terrain = FORT_OR_VILLAGE } } then
      local stamp = bfw.hb_stamp(ctx.as)
      if d.variables.bfw_hb_hold_at ~= stamp then
        d.variables.bfw_hb_hold_at = stamp
        inc(d, "bfw_hb_hold") out[d.id] = d
      end
    end
  end
  -- content C1: flank — attacked in melee an enemy that had another of the army next to it (once per own turn)
  if a and ctx.melee and ctx.aflank and not ctx.dinert and countable(a) then
    local stamp2 = bfw.hb_stamp(ctx.as)
    if a.variables.bfw_hb_flank_at ~= stamp2 then
      a.variables.bfw_hb_flank_at = stamp2
      inc(a, "bfw_hb_flank") out[a.id] = a
    end
  end
  for _, u in pairs(out) do pcall(bfw.hb_tease, u) end
end

local _ae = bfw.on_attack_end
function bfw.on_attack_end()
  local c = wesnoth.current.event_context
  local ctx = CTX
  CTX = nil
  if _ae then _ae() end
  local ok, err = pcall(bfw.hb_fight, c, ctx)
  if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
end

-- ===================================================================
-- counters: heals (side turn snapshot -> turn refresh, after the engine's healing)
-- ===================================================================
-- wml.variables.bfw_hb_heal = "turn/side|hx,hy:px,py=hp[p];…|…" (r10: only badly wounded patients — at most a third
-- of their health left before healing; a poisoned one among them also counts when cured)
function bfw.hb_heal_snap()
  local side = wesnoth.current.side
  wml.variables.bfw_hb_heal = nil
  if not player_side(side) then return end
  local rec = {}
  for _, h in ipairs(wesnoth.units.find_on_map { side = side, ability_type = "heals" }) do
    if countable(h) then
      local list = {}
      for _, a in ipairs(wesnoth.units.find_on_map { side = side, T.filter_adjacent { id = h.id } }) do
        if a.id ~= h.id and a.hitpoints * 3 <= a.max_hitpoints then
          list[#list + 1] = a.x .. "," .. a.y .. "=" .. a.hitpoints .. (a.status.poisoned and "p" or "")
        end
      end
      if #list > 0 then rec[#rec + 1] = h.x .. "," .. h.y .. ":" .. table.concat(list, ";") end
    end
  end
  if #rec > 0 then
    wml.variables.bfw_hb_heal = wesnoth.current.turn .. "/" .. side .. "|" .. table.concat(rec, "|")
  end
end

function bfw.hb_heal_count()
  local s = wml.variables.bfw_hb_heal
  wml.variables.bfw_hb_heal = nil
  if not s or s == "" then return end
  local side = wesnoth.current.side
  local stamp, body = tostring(s):match("^([^|]*)|(.*)$")
  if stamp ~= wesnoth.current.turn .. "/" .. side then return end   -- stale snapshot (reload in between): drop it
  for rec in body:gmatch("[^|]+") do
    local hx, hy, plist = rec:match("^(%d+),(%d+):(.*)$")
    local h = hx and wesnoth.units.get(tonumber(hx), tonumber(hy))
    if h and h.side == side and countable(h) then
      local n = 0
      for px, py, hp, p in plist:gmatch("(%d+),(%d+)=(%d+)(p?)") do
        local a = wesnoth.units.get(tonumber(px), tonumber(py))
        if a and a.side == side and not outsider(a)
            and not a:matches { T.filter_location { terrain = "*^V*" } } and not a:matches { ability_type = "regenerate" } then
          local cured = p == "p" and not a.status.poisoned
          if a.hitpoints - tonumber(hp) > 2 or cured then
            -- only the healer who really healed / cured this patient (bfw.heal_owner, lua/bfw.lua)
            -- a cure is credited only to a real curer next to the patient (patch 0100: nobody found = nobody credited)
            local o = bfw.heal_owner and bfw.heal_owner(a, cured)
            if (cured and o and o.id == h.id) or (not cured and (not o or o.id == h.id)) then n = n + 1 end
          end
        end
      end
      if n > 0 then
        inc(h, "bfw_hb_heals", math.min(n, 3))
        pcall(bfw.hb_tease, h)
      end
    end
  end
end

local _hpre = bfw.healers_pre
function bfw.healers_pre()
  if _hpre then _hpre() end
  local ok, err = pcall(bfw.hb_heal_snap)
  if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
end
local _heal = bfw.healers
function bfw.healers()
  if _heal then _heal() end
  local ok, err = pcall(bfw.hb_heal_count)
  if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
end

-- ===================================================================
-- counters: villages (capture)
-- ===================================================================
-- Counted only while the fighter's type is a point that needs it (the village counter's users are level-1 points):
-- the count makes the move irreversible, so every other capture stays undoable. r10: only villages taken from an
-- enemy (the previous owner was an enemy side of the fighter). Balance r11: a neutral village counts half
-- (bfw_hb_vneutral, see hb_val); villages of allies still do not count.
local function wants(u, key)
  for _, e in ipairs(P[u.type] or {}) do if e.c == key then return true end end
  -- content C1: a relic that wakes by this counter
  local r = u.variables.bfw_relic and bfw.RELIC_BY_ID and bfw.RELIC_BY_ID[u.variables.bfw_relic]
  if r and r.wake and r.wake.c == key then return true end
  return false
end
function bfw.hb_capture(u, owner)
  if not u or not countable(u) or not wants(u, "bfw_hb_villages") then return end
  if owner <= 0 then
    inc(u, "bfw_hb_vneutral")
  elseif owner == u.side or not wesnoth.sides.is_enemy(u.side, owner) then
    return
  else
    inc(u, "bfw_hb_villages")
  end
  no_undo()
  bfw.hb_tease(u)
end
local _cap = bfw.on_capture
function bfw.on_capture()
  local c = wesnoth.current.event_context
  local owner = tonumber(wml.variables.owner_side) or 0
  if _cap then _cap() end
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local ok, err = pcall(bfw.hb_capture, u, owner)
  if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
end

-- ===================================================================
-- the offer (pre advance) and the new class (post advance)
-- ===================================================================
function bfw.hb_offer(u)
  local list = P[u.type]
  if not list or not bfw.hb_eligible(u) then return end
  bfw.offer_clear(u, "bfw_hb_offer")
  local have, add = {}, {}
  for _, t in ipairs(u.advances_to) do have[t] = true end
  for _, e in ipairs(list) do
    if not have[e.t] and entry_ok(e, u) and hb_val(u, e.c) >= (need_of(e)) then
      add[#add + 1] = e.t
      have[e.t] = true
    end
  end
  if #add > 0 and #u.advances_to > 0 then bfw.offer_once(u, "bfw_hb_offer", table.concat(add, ",")) end
end

local _pre = bfw.on_pre_advance
function bfw.on_pre_advance()
  if _pre then _pre() end
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and player_side(u.side) then
    local ok, err = pcall(bfw.hb_offer, u)
    if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
  end
end

function bfw.hb_post(u)
  local v = u.variables
  if D.types[u.type] and v.bfw_hb_got ~= u.type and player_side(u.side) then
    local crown = (v.bfw_hb_got or "") ~= ""   -- HBL3: a second hidden class in one life = the hidden path's crown
    v.bfw_hb_got = u.type
    local t = wesnoth.unit_types[u.type]
    local tn = esc(t and tostring(t.name) or u.type)
    label(u, "скрытый путь!", "#c080ff")
    sfx("bfw/gift.ogg")
    if bfw.chron_v then bfw.chron_v(crown and "hidden_crown" or "hidden", u, { x = tn }) else bfw.chron(uname(u) .. " открывает скрытый путь: «" .. tn .. "».") end
    if bfw.say then bfw.say(uname(u) .. " открывает скрытый путь: «" .. tn .. "».", "#c080ff") end
    hint_once("bfw_hint_hidden", u)
  end
  bfw.hb_tease(u)   -- the new type is a point whose condition the fighter already meets (or half meets)
end
local _post = bfw.on_post_advance
function bfw.on_post_advance()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if _post then _post() end
  if u and u.valid then
    local ok, err = pcall(bfw.hb_post, u)
    if not ok then pcall(wesnoth.log, "error", "BforW hidden: " .. tostring(err), true) end
  end
end

-- ===================================================================
-- «Боец»: a sign (page «Снаряжение», slot «Знаки») and a line (page «Характеристики», «Основное»)
-- ===================================================================
-- sub: the «Знаки» card's second line on the «Снаряжение» page (the line itself is the card's detail title; the doll
-- shows ONE card per stage: the «Характеристики» line card with the same title is dropped there, see bfw.doll_wml)
local TXT = {
  { line = "В бойце что-то пробуждается…", sub = "Что-то пробуждается — сражайтесь в том же духе",
    text = "Этот боец сражается по-особенному. Если продолжит в том же духе, при повышении уровня ему может открыться иной путь." },
  { line = "Путь пробудился!", sub = "Путь пробудился — откроется при повышении",
    text = "При следующем повышении уровня этому бойцу откроется особый путь. Выбирать его или нет — решать вам." },
}
local ICON = "misc/bfw/icons/hidden.png"
function bfw.hb_doll(u)
  local st = stage(u)
  if st == 0 then return nil end
  local x = TXT[st]
  return { line = "<span color='#c080ff'><b>" .. x.line .. "</b></span>", title = x.line, text = x.text }
end
function bfw.hb_doll_item(u)
  local st = stage(u)
  if st == 0 then return nil end
  local x = TXT[st]
  -- vq3 В14: the 128 px «Знаки» icon in the card (the 40 px ICON stays for the [message])
  return { id = "bfw_hb_sign", icon = "misc/bfw/ui/icons/slot_hidden.png", name = x.line, sub = x.sub, text = x.text, count = 1 }
end
