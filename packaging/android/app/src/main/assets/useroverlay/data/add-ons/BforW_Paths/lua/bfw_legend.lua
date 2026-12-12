-- BforW «Вознесение» (Ascension): a max-level L3 veteran with enough mastery picks may become a level-4 legend of the
-- army. Loaded last by the preload event (after bfw.lua, bfw_depth.lua, bfw_tdg.lua, bfw_music.lua); data in
-- lua/bfw_legend_data.lua (generated from gen/specs_r7.py). Design: /root/tdgw/design/ascension.md.
--
-- How it works in the engine:
--   pre advance (event bfw_asc_pre_advance, priority -50: after bfw_pre_advance and the WML group-tree events, whose
--   new_advancement replace=yes would otherwise wipe the offer) -> bfw.asc_pre_advance: an eligible unit gets the
--   one-advancement object bfw_asc_offer (bfw.offer_once) with one AMLA option per free legend form. The normal AMLA
--   options stay in the same dialog; picking one of them is the "decline", and the offer comes back at the next AMLA.
--     * type path (renamable units): option bfw_asc_<form> has no effects (a marker); its text carries the numbers,
--       because the dialog previews the L3 with the option applied.
--     * mantle path (unrenamable story heroes): option bfw_mantle_<form> holds the mantle itself (exact preview);
--       type and level stay, so campaign type=/id= checks keep matching.
--   post advance (event bfw_offer_post_advance, priority 50) -> bfw.on_post_advance: the offer is removed (bfw.lua),
--   then a fresh bfw_asc_* pick turns the unit into the legend type: the mod-tree picks are removed first (their XP
--   raises and name-bound effects would be re-applied to the new type), then wesnoth.units.transform.
-- Never on AI sides; leaders, outsiders, story-locked heroes and existing legends are skipped.
local T = wml.tag
if not bfw or not BFW_LEGEND then return end
local D = BFW_LEGEND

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
local function g(u, m, f) return (u and u.gender == "female") and f or m end
local function sfx(name) pcall(wesnoth.audio.play, name) end
local function label(u, text, color)
  if not u or u.valid ~= "map" then return end
  wesnoth.interface.float_label(u.x, u.y, string.format("<span color='%s'>%s</span>", color or "#ffd700", text))
end
local function flash(u)
  if u and u.valid == "map" then pcall(wesnoth.wml_actions.animate_unit, { flag = "levelin", T.filter { id = u.id } }) end
end
local function yes(v) return v == true or v == "yes" end

local HINTS = {
  { id = "bfw_hint_asc", title = "Вознесение",
    text = "Ветеран третьего уровня, освоивший несколько мастерств, может стать легендой армии (четвёртый уровень). Вознесение предлагается при повышении вместе с обычными бонусами: отказаться — значит выбрать обычный бонус, предложение вернётся при следующем.\n\nЛегендам армии нужно всё больше мастерства: первой — два, следующим двум — три, потом двум — четыре, потом пять… (в коротких кампаниях следующим легендам нужно меньше, но не меньше двух). Легенды появляются не раньше, чем пройдено 40% боёв кампании. В коротких кампаниях и опыта на мастерство нужно меньше: полоска опыта последнего уровня короче. Павшая легенда облегчает путь следующей. Одинаковых легенд в армии не бывает.",
    more = { title = "Легенды",
      text = "Легенда сохраняет отличия (сама легенда отличие не занимает) и сразу получает первый бонус легенды по своему пути: «Славу» или «Плоть». Её содержание — 4 золотых за ход, у верных бойцов — без содержания.\n\nГерои сюжета, которых нельзя переименовать, получают «мантию легенды»: тип, уровень и содержание остаются прежними, а боец становится сильнее (+8 ЗД, +10% к урону и одна способность легенды)." } },
  { id = "bfw_hint_asc_full", title = "Вознесение: путь занят",
    text = "Легенды этого пути, доступные бойцу, уже в армии. Новая станет возможна, когда место освободится." },   -- r9: not «обе» (a female-only form may be the one missing)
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
-- eligibility
-- ===================================================================
local PICK_PREFIX = { "bfw_perk_", "bfw_mast_", "bfw_gm_" }
-- SotBE replaces amla_default with repeatable health and weapon picks.
-- Only its own L3 paths can turn them into a legend's first branch.
local function is_sotbe()
  local campaign = wesnoth.scenario and wesnoth.scenario.campaign
  return campaign and campaign.id == "Son_of_the_Black-Eye"
end
local function sotbe_branch(id)
  if id == "wol_amla_hitpoints" then return "flesh" end
  if tostring(id):match("^sotbe_amla_damage%d+_") then return "glory" end
end
local function is_pick(id, u)
  id = tostring(id or "")
  if id == "amla_default" then return true end
  if sotbe_branch(id) then return D.src[u.type] and is_sotbe() end
  for _, p in ipairs(PICK_PREFIX) do
    if id:sub(1, #p) == p then return true end
  end
  return false
end
-- taken mod-tree picks (repeatable ones once per time taken): { {id=, name=}, ... }
local function pick_mods(u, mods)
  local out = {}
  mods = mods or wml.get_child(u.__cfg, "modifications")
  if not mods then return out end
  for a in wml.child_range(mods, "advancement") do
    if is_pick(a.id, u) then
      local d = tostring(a.description or "")
      -- bugfix: first line only; a lucky pick (bfw_random.lua) reads «★ Удача! «Name»\n…» and has no "Name:" (its
      -- whole three-line text went into «Мастерство, вошедшее в легенду»)
      out[#out + 1] = { id = tostring(a.id), name = d:match("^([^:\n]+):") or d:match("^★[^\n]-«(.-)»")
        or (a.id == "amla_default" and "Опыт" or d) }
    end
  end
  return out
end
function bfw.asc_picks(u, mods) return #pick_mods(u, mods) end

-- r10: which mastery branch the veteran walked: "flesh" (Путь стойкости / a group tree's B side) or "glory" (Путь
-- силы / A side; also on a tie or with plain AMLAs only). Each pick follows its require_amla chain to the tier-1 root.
local function root_branch(id)
  local native = sotbe_branch(id)
  if native then return native end
  if id == "bfw_perk_might" or id:match("^bfw_gm_.+_a$") then return "glory" end
  if id == "bfw_perk_endure" or id:match("^bfw_gm_.+_b$") then return "flesh" end
  return nil
end
function bfw.asc_branch(u)
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return "glory" end
  local req, list = {}, {}
  for a in wml.child_range(mods, "advancement") do
    if is_pick(a.id, u) then
      local id = tostring(a.id)
      req[id] = tostring(a.require_amla or ""):match("^([^,]+)")
      list[#list + 1] = id
    end
  end
  local n = { glory = 0, flesh = 0 }
  for _, id in ipairs(list) do
    local x, b = id, nil
    for _ = 1, 8 do
      b = root_branch(x)
      if b or not req[x] then break end
      x = req[x]
    end
    if not b and not req[id] then
      -- an older save may lack require_amla in the stored copy: by name
      if id:match("_might$") or id:match("_m$") or id == "bfw_perk_mastery" then b = "glory"
      elseif id:match("_endure$") or id:match("_e$") or id == "bfw_perk_bulwark" then b = "flesh" end
    end
    if b then n[b] = n[b] + 1 end
  end
  return n.flesh > n.glory and "flesh" or "glory"
end
local BRANCH_NAME = { glory = "Слава легенды", flesh = "Плоть легенды" }

local function all_units()
  local out = {}
  for _, l in ipairs({ wesnoth.units.find_on_map {}, wesnoth.units.find_on_recall {} }) do
    for _, x in ipairs(l) do out[#out + 1] = x end
  end
  return out
end
-- living legends of the player's army (map + recall list); unit variables are the truth, not the record
local function army_legends()
  local out = {}
  for _, x in ipairs(all_units()) do
    if player_side(x.side) and x.variables.bfw_legend then out[#out + 1] = x end
  end
  return out
end
local function record()
  local r = wml.variables.bfw_asc
  return type(r) == "table" and r or {}
end

-- ===================================================================
-- balance r12: campaign pace. Short campaigns (TB 4 battles, PaP 5, TSG 6, TDG 7) reach the same milestones as long
-- ones: pace = clamp(PACE_REF / bfw_campaign_len, 1, PACE_MAX). Campaigns of PACE_REF battles or more, and campaigns
-- of unknown length (no generated bfw_campaign_len), have pace 1: every rule exactly as in r11.
-- Read by: hidden-branch needs (bfw_hidden.lua need_of), the AMLA bar discount (bfw.pace_xp_sync below), the legend
-- curve (bfw.asc_need), «Удача!» (bfw_random.lua luck_p).
-- Only the campaign's stated length counts (gen.py campaign_len_events), never battles fought, the XP the army got or
-- its size: reloads, retries, fighters carried over (TDG Part II: recomputed at every prestart) and replays of a short
-- campaign gain nothing beyond that campaign.
-- ===================================================================
bfw.PACE_REF = 12
bfw.PACE_MAX = 3
function bfw.pace()
  local len = tonumber(wml.variables.bfw_campaign_len)
  if not len or len <= 0 then return 1 end
  return math.max(1, math.min(bfw.PACE_MAX, bfw.PACE_REF / len))
end

-- mastery picks the next legend needs (balance r11 curve): 2, 3, 3, 4, 4, 5 … = 2 + floor((L + 1) / 2), L = living
-- legends + half the fallen ones (a fallen legend leaves the living count: half a legend stays on the books).
-- (r10 was 3 + floor(L / 2): real-engine HttT runs ended with 0–1 legends.)
-- r12: minus round(pace − 1) (TDG/Liberty/TSG −1, PaP/TB −2), min 2: the first legend always takes two masteries (it
-- comes sooner in a short campaign through the shorter AMLA bars, bfw.pace_xp_sync), the later ones flatten.
-- Replaces r11's bfw_short_campaign −1 (a fixed list of four campaigns that missed TB).
function bfw.asc_need(living)
  if living == nil then living = #army_legends() end
  local fallen = tonumber(record().fallen) or 0
  local l = living + math.floor(fallen / 2)
  local need = 2 + math.floor((l + 1) / 2) - math.floor(bfw.pace() - 1 + 0.5)
  return math.max(need, 2)
end

-- balance r11: no legend before 40% of the campaign's battles. bfw_campaign_len (battles of one playthrough, set at
-- prestart by a generated per-campaign event, gen.py campaign_len_events) against bfw_scn_count (fought victories);
-- unknown campaign length: no time gate. Returns the first battle number a legend may come in (nil: no gate).
bfw.ASC_GATE = 0.4
function bfw.asc_gate()
  local len = tonumber(wml.variables.bfw_campaign_len)
  if not len or len <= 0 then return nil end
  return math.max(1, math.ceil(len * bfw.ASC_GATE))
end
local function asc_early()
  local first = bfw.asc_gate()
  if not first then return false end
  return (tonumber(wml.variables.bfw_scn_count) or 0) + 1 < first
end

-- ===================================================================
-- balance r12: the AMLA bar discount of a paced campaign. A player fighter with nothing left to advance to (level 3,
-- dead-end level 2, legends) carries object bfw_pace_xp: max_experience −pct% (pct = 1 − max(PACE_XP_MIN, pace^−
-- PACE_XP_EXP); TB −42%, PaP −35%, TSG −29%, TDG −24%, pace 1: no object). duration=scenario: the engine drops it at
-- the scenario's end, prestart puts it back from the current campaign's pace, so it never travels between campaigns
-- (TDG Part II, a stored fighter) at the wrong size. Multiplies with the +10% of every mastery pick (engine percent
-- effects are multiplicative), so the whole bar ladder shrinks by the same factor.
-- ===================================================================
bfw.PACE_XP_EXP = 0.5
bfw.PACE_XP_MIN = 0.55
local PACE_XP_ID = "bfw_pace_xp"
function bfw.pace_xp_pct(p)
  p = p or bfw.pace()
  if p <= 1 then return 0 end
  return math.floor(100 * (1 - math.max(bfw.PACE_XP_MIN, p ^ (-bfw.PACE_XP_EXP))) + 0.5)
end
local function pace_xp_obj(u)
  local mods = wml.get_child(u.__cfg, "modifications")
  for o in wml.child_range(mods or {}, "object") do
    if o.id == PACE_XP_ID then return o end
  end
  return nil
end
function bfw.pace_xp_sync(u)
  if not u or not u.valid then return end
  local pct = 0
  -- TDG caps spell mana at max_experience - 1. Match its difficulty
  -- compensation by type, including the mirrors but not polymorph forms.
  local mana = u.type and u.type:match("^Delfador L[1-4]$") and bfw.is_tdg and bfw.is_tdg()
  if not mana and player_side(u.side) and #u.advances_to == 0 and not (bfw.outsider and bfw.outsider(u)) then
    pct = bfw.pace_xp_pct()
  end
  local o = pace_xp_obj(u)
  if (o and tonumber(o.bfw_pct) or 0) == pct then return end
  if o then wesnoth.units.remove_modifications(u, { id = PACE_XP_ID }, "object") end
  if pct > 0 then
    wesnoth.units.add_modification(u, "object", { id = PACE_XP_ID, bfw_pct = pct, duration = "scenario", silent = true,
      T.effect { apply_to = "max_experience", increase = tostring(-pct) .. "%" } })
  end
end
function bfw.pace_xp_all()
  for _, s in ipairs(wesnoth.sides) do
    if player_side(s.side) then
      for _, u in ipairs(wesnoth.units.find_on_map { side = s.side }) do bfw.pace_xp_sync(u) end
      for _, u in ipairs(wesnoth.units.find_on_recall { side = s.side }) do bfw.pace_xp_sync(u) end
    end
  end
end
do
  -- A mid-scenario save from before the fix may still have the discount.
  -- Repair only these units on a synced turn, never mutate saves in preload.
  local _turn = bfw.side_turn_reset
  function bfw.side_turn_reset()
    if _turn then _turn() end
    if wesnoth.current.side == 1 and bfw.is_tdg and bfw.is_tdg() then
      local filter = { type = "Delfador L1,Delfador L2,Delfador L3,Delfador L4" }
      for _, u in ipairs(wesnoth.units.find(filter)) do bfw.pace_xp_sync(u) end
    end
  end
  local _pre = bfw.on_prestart
  function bfw.on_prestart()
    if _pre then _pre() end
    local ok, err = pcall(bfw.pace_xp_all)
    if not ok then pcall(wesnoth.log, "error", "BforW pace: " .. tostring(err), true) end
  end
end

-- free forms for u: list of form slugs, or nil + reason ("full" = both forms of the path are taken)
function bfw.asc_forms(u)
  if not u or not player_side(u.side) then return nil, "side" end
  if bfw.base_level(u) ~= 3 or #u.advances_to > 0 then return nil, "level" end   -- Д1: type level, not item-raised u.level
  local grp = D.src[u.type]
  if not grp then return nil, "type" end
  if u.canrecruit then return nil, "leader" end
  if bfw.outsider and bfw.outsider(u) then return nil, "outsider" end
  if D.deny[u.id] then return nil, "deny" end
  if u.variables.bfw_legend then return nil, "legend" end
  local legends = army_legends()
  if #pick_mods(u) < bfw.asc_need(#legends) then return nil, "picks" end
  if asc_early() then return nil, "early" end
  local taken = {}
  for _, x in ipairs(legends) do taken[x.variables.bfw_legend] = true end
  local allowed = D.src_only[u.type]
  local out, fits = {}, 0
  for _, slug in ipairs(D.groups[grp].forms) do
    local f = D.forms[slug]
    local ok = true
    if allowed then
      ok = false
      for _, a in ipairs(allowed) do if a == slug then ok = true end end
    end
    if f.female_only and u.gender ~= "female" then ok = false end
    if ok then
      fits = fits + 1
      if not taken[slug] then out[#out + 1] = slug end
    end
  end
  if #out == 0 then return nil, fits > 0 and "full" or "gender" end
  return out
end

-- the legend type a unit of this source becomes (variant by body: ogre / wose giants, dunefolk riders, roc / wyvern)
local function target_type(u, slug)
  local f = D.forms[slug]
  local v = D.src_var[u.type]
  if not v and f.var then
    if u.race == "ogre" then v = "ogre" elseif u.race == "wose" then v = "wose" end
  end
  return (v and f.var and f.var[v]) or f.type
end

-- ===================================================================
-- the AMLA options
-- ===================================================================
local function form_name(u, slug)
  local f = D.forms[slug]
  return g(u, f.m, f.f)
end

local function type_line(tid)
  local t = wesnoth.unit_types[tid]
  local cfg = t and t.__cfg
  if not cfg then return "" end
  local at = {}
  for a in wml.child_range(cfg, "attack") do
    at[#at + 1] = tostring(a.description or a.name) .. " " .. tostring(a.damage) .. "-" .. tostring(a.number)
  end
  local ab = {}
  for _, c in ipairs(wml.get_child(cfg, "abilities") or {}) do
    local x = type(c) == "table" and c[2]
    if type(x) == "table" and x.id ~= "bfw_lg_mythic" and x.name and tostring(x.name) ~= "" and #ab < 3 then
      local nm = tostring(x.name):gsub("^навык: ", "")
      ab[#ab + 1] = nm
    end
  end
  -- two parts: «96 ЗД, 4 МП; боевой молот 15-3, удар щитом 17-2» and «стойкий, стена щитов+» (nil: no abilities)
  return tostring(cfg.hitpoints) .. " ЗД, " .. tostring(cfg.movement) .. " МП; " .. table.concat(at, ", "),
    #ab > 0 and table.concat(ab, ", ") or nil
end

-- a loyal fighter keeps its loyalty (the trait is re-applied on the new type): no upkeep then
local function upkeep_text(u)
  local k = u.upkeep
  if k == "loyal" or k == 0 then return "Без содержания (верность)." end
  return "Содержание 4."
end

-- bugfix (r9): the advancement dialog row is one unwrapped label; a one-line text of ~160 characters made the
-- dialog wider than a phone screen. Three short lines instead.
local function type_option(u, slug)
  local tid = target_type(u, slug)
  local f = D.forms[slug]
  local stats, abil = type_line(tid)
  local notice = ""
  if is_sotbe() then
    for _, p in ipairs(pick_mods(u)) do
      if sotbe_branch(p.id) then
        notice = "\nУлучшения кампании заменятся бонусом легенды."
        break
      end
    end
  end
  return { id = "bfw_asc_" .. slug, strict_amla = false, max_times = 1, always_display = true,
    image = (f.image and f.image ~= "") and f.image or "icons/amla-default.png",
    description = "Вознесение: " .. form_name(u, slug) .. ", ур. 4. " .. upkeep_text(u) .. "\n" .. stats
      .. "\n" .. (abil and (abil .. ". ") or "") .. "Предание: «" .. f.sig .. "»."
      .. "\nСразу: «" .. BRANCH_NAME[bfw.asc_branch(u)] .. "»." .. notice,
    T.filter { type = u.type } }   -- Д1 (was level=3: a level-raising item hid the option)
end

-- r10: the mantle is lighter than the type change (the hero keeps the whole L3 tree): +8 HP, +10% damage and ONE
-- ability — the form's first one that is not the «живая легенда» marker (which comes along) — plus the crown
local function mantle_option(u, slug)
  local tid = target_type(u, slug)
  local t = wesnoth.unit_types[tid]
  local abs = t and wml.get_child(t.__cfg, "abilities") or {}
  local one, name, myth = nil, nil, nil
  for _, c in ipairs(abs) do
    local x = c[2]
    if type(x) == "table" and x.id == "bfw_lg_mythic" then myth = c
    elseif not one and type(x) == "table" then
      one = c
      if x.name and tostring(x.name) ~= "" then name = (tostring(x.name):gsub("^навык: ", "")) end
    end
  end
  local f = D.forms[slug]
  local opt = { id = "bfw_mantle_" .. slug, strict_amla = false, max_times = 1, always_display = true,
    image = (f.image and f.image ~= "") and f.image or "icons/amla-default.png",
    description = "Мантия легенды: " .. form_name(u, slug) .. ". Тип и уровень остаются.\n+8 ЗД, +10% к урону всех атак"
      .. (name and (";\nспособность: " .. name) or "") .. ".",   -- short lines (see type_option)
    T.filter { type = u.type },   -- Д1 (was level=3)
    T.effect { apply_to = "hitpoints", increase_total = 8 },
    T.effect { apply_to = "attack", increase_damage = "10%" } }
  -- the «живая легенда» marker (uniqueness note, glory) comes along; it is no combat ability
  local give = {}
  if one then give[#give + 1] = one end
  if myth then give[#give + 1] = myth end
  if #give > 0 then opt[#opt + 1] = T.effect { apply_to = "new_ability", T.abilities(give) } end
  for _, e in ipairs {
    T.effect { apply_to = "overlay", add = "misc/bfw/legend-crown.png" },
    T.effect { apply_to = "status", add = "unplagueable" },
    -- as the mod's mastery picks (gen/masteries.py AMLA_HEAL_XP; balance r11: +10%, was the core +20%)
    T.effect { apply_to = "max_experience", increase = "10%" },
    T.effect { apply_to = "hitpoints", heal_full = true },
    T.effect { apply_to = "status", remove = "poisoned" },
    T.effect { apply_to = "status", remove = "slowed" } } do opt[#opt + 1] = e end
  return opt
end

-- With BforW type promotions available, strict_amla hides all the campaign's
-- L2 upgrades. Offer a copy of each for this choice only. Picking one commits
-- to the original specialist path: its permanent effect closes type upgrades,
-- then the regular strict AMLAs take over. Preserve ids for max_times.
local function offer_specialization(u)
  if u.type ~= "Goblin Pillager" and u.type ~= "Troll Rocklobber" then return end
  if not player_side(u.side) or not is_sotbe() or (bfw.outsider and bfw.outsider(u)) then return end
  bfw.offer_clear(u, "bfw_asc_offer")
  local types = table.concat(u.advances_to, ",")
  if types == "" then return end
  local opts = {}
  for _, a in ipairs(u.advancements) do
    if yes(a.strict_amla) and sotbe_branch(a.id) then
      local opt = {}
      for k, v in pairs(a) do opt[k] = v end
      opt.strict_amla = false
      opt.description = (a.description or a.id) .. "\nОстаться на II уровне навсегда."
      opt[#opt + 1] = T.effect { apply_to = "remove_advancement", types = types, T.filter { type = u.type } }
      opts[#opts + 1] = opt
    end
  end
  if #opts > 0 then bfw.offer_once(u, "bfw_asc_offer", opts) end
end

function bfw.asc_pre_advance()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  -- bugfix (r9): a pre advance handler may take the XP away (XP Bank «deposit all», priority 0). The engine then
  -- aborts the advancement without a post advance event, so the offers made at priority 0 (relink, hidden branch)
  -- would stick until the next scenario (the hidden class showing in the unit's «advances to»). This handler runs
  -- last (priority -50): drop them and make no new one.
  if u.experience < u.max_experience then
    bfw.offer_clear(u)
    return
  end
  offer_specialization(u)
  local forms, why = bfw.asc_forms(u)
  if not forms then
    if why == "full" then hint_once("bfw_hint_asc_full", u) end
    return
  end
  local opts = {}
  for _, slug in ipairs(forms) do
    opts[#opts + 1] = u.renamable and type_option(u, slug) or mantle_option(u, slug)
  end
  bfw.offer_once(u, "bfw_asc_offer", opts)
  hint_once("bfw_hint_asc", u)
end

-- ===================================================================
-- after the pick
-- ===================================================================
local function taken_pick(u)
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return nil end
  for a in wml.child_range(mods, "advancement") do
    local id = tostring(a.id or "")
    if id:sub(1, 8) == "bfw_asc_" then return id:sub(9), false end
    if id:sub(1, 11) == "bfw_mantle_" then return id:sub(12), true end
  end
  return nil
end

local LINES = {
  { "Песни о тебе споют и через сто лет. Сегодня начинается легенда.", "Песни о тебе споют и через сто лет. Сегодня начинается легенда." },
  { "Из старого ветерана рождается легенда. Враги запомнят это имя.", "Из старой воительницы рождается легенда. Враги запомнят это имя." },
  { "Тот, кто пережил столько битв, — уже не просто боец. Встань, %s, — легенда армии!", "Та, что пережила столько битв, — уже не просто боец. Встань, %s, — легенда армии!" },
}

local function announce(u, form)
  -- the sound comes with the legend moment (bfw_look.lua bfw.MOMENT_SFX.legend); off the map: the sound alone
  if u.valid ~= "map" and bfw.moment_sfx then bfw.moment_sfx("legend") end
  local x, y, halo_ok = u.x, u.y, false
  if u.valid == "map" then
    -- Codex legend-ascension pillar (bfw_look.lua bfw.moment), then a beam of light on the hex while the fighter
    -- flashes and speaks (a named item, removed right after)
    if bfw.moment then bfw.moment(u, "legend") end
    halo_ok = pcall(wesnoth.wml_actions.item, { x = x, y = y, halo = "halo/bforw/ascension-[1~5].png:[120*4,80]", name = "bfw_legend_halo" })
    flash(u)
    label(u, "ВОЗНЕСЕНИЕ", "#ffd700")
    if bfw.say then bfw.say("Вознесение: " .. uname(u) .. " " .. g(u, "стал", "стала") .. " легендой армии — " .. esc(form) .. ".", "#ffd700") end
    flash(u)
  end
  local l = LINES[mathx.random(#LINES)]
  local text = string.format(g(u, l[1], l[2]), uname(u))
  if u.valid == "map" then
    wesnoth.wml_actions.message { speaker = u.id, image = u.portrait, caption = esc(form), message = text }
  end
  if halo_ok then pcall(wesnoth.interface.remove_item, x, y, "bfw_legend_halo") end
end

local function add_record(u, slug, mantle)
  local r = record()
  r.count = (tonumber(r.count) or 0) + 1
  r.fallen = tonumber(r.fallen) or 0
  r[#r + 1] = { "list", { slug = slug, id = u.id, name = tostring(u.name or ""), scn = wesnoth.scenario.id,
    alive = true, mantle = mantle or nil } }
  wml.variables.bfw_asc = r
end

function bfw.asc_post(u)
  if not u or u.variables.bfw_legend then return end
  local slug, mantle = taken_pick(u)
  if not slug or not D.forms[slug] then return end
  local form = form_name(u, slug)
  local v = u.variables
  if mantle then
    v.bfw_legend = slug
    v.bfw_legend_mantle = true
    v.bfw_legend_from = u.type
  else
    -- 1. drop counted picks, including SotBE, and the scenario group-tree object: their effects and the
    --    XP raises would be re-applied to the new type; the legend already includes a veteran's edge
    local picks = pick_mods(u)
    local branch = bfw.asc_branch(u)   -- before the picks go
    local names, seen = {}, {}
    for _, p in ipairs(picks) do
      if not seen[p.id] then
        seen[p.id] = true
        wesnoth.units.remove_modifications(u, { id = p.id }, "advancement")
      end
      names[#names + 1] = p.name
    end
    local mods = wml.get_child(u.__cfg, "modifications") or {}
    local gm = {}
    for o in wml.child_range(mods, "object") do
      local id = tostring(o.id or "")
      if id:sub(1, 12) == "bfw_gm_amla_" then gm[#gm + 1] = id end
    end
    for _, id in ipairs(gm) do wesnoth.units.remove_modifications(u, { id = id }) end
    -- 2. the new type (traits, objects, titles, scars, relics, WesMart items and variables stay)
    local from = u.type
    wesnoth.units.transform(u, target_type(u, slug))
    v = u.variables
    v.bfw_legend = slug
    v.bfw_legend_from = from
    v.bfw_legend_picks = table.concat(names, ", ")
    -- 3. r10: the legend tree's tier-1 pick of the veteran's branch comes for free (glory +10% damage / flesh +8 HP
    --    and +5% resistances), without the XP raise of an AMLA. Repeatable SotBE bonuses can exceed this.
    local lg_id = branch == "flesh" and "bfw_lg_flesh" or "bfw_lg_glory"
    local tcfg = wesnoth.unit_types[u.type] and wesnoth.unit_types[u.type].__cfg
    for a in wml.child_range(tcfg or {}, "advancement") do
      if a.id == lg_id then
        local adv = {}
        for k, x in pairs(a) do if type(k) == "string" then adv[k] = x end end
        for _, c in ipairs(a) do
          if not (c[1] == "effect" and type(c[2]) == "table" and c[2].apply_to == "max_experience") then adv[#adv + 1] = c end
        end
        wesnoth.units.add_modification(u, "advancement", adv)
        v = u.variables
        v.bfw_legend_branch = branch
        break
      end
    end
    -- 4. immune to plague (the engine's and bfw.plague_raise), full health as on any advancement
    wesnoth.units.add_modification(u, "object", { id = "bfw_legend", silent = true, duration = "forever",
      take_only_once = false, T.effect { apply_to = "status", add = "unplagueable" } })
    u.hitpoints = u.max_hitpoints
    u.status.poisoned = false
    u.status.slowed = false
    if bfw.rescap then pcall(bfw.rescap, u) end
    if bfw.movecap then pcall(bfw.movecap, u) end
    if bfw.mark_gear then pcall(bfw.mark_gear, u) end
  end
  add_record(u, slug, mantle)
  bfw.chron("Вознесение: " .. uname(u) .. " " .. g(u, "стал", "стала") .. " легендой армии — " .. esc(form) .. ".")
  if bfw.glory then pcall(bfw.glory, 2) end
  announce(u, form)
end

local _post = bfw.on_post_advance
function bfw.on_post_advance()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if _post then _post() end
  if u and u.valid then bfw.asc_post(u) end
  -- r12: a fighter who just reached his last level (or a legend) gets the paced AMLA bar at once
  u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and u.valid then pcall(bfw.pace_xp_sync, u) end
end

-- ===================================================================
-- deaths: fallen legends (refund half a step) and the «живая легенда» glory
-- ===================================================================
local function asc_death(dead, k)
  if dead and dead.variables.bfw_legend and player_side(dead.side) then
    local r = record()
    r.fallen = (tonumber(r.fallen) or 0) + 1
    for i = 1, #r do
      if r[i][1] == "list" and r[i][2].id == dead.id and r[i][2].alive then r[i][2].alive = false end
    end
    wml.variables.bfw_asc = r
    local f = D.forms[dead.variables.bfw_legend]
    bfw.chron(g(dead, "Пал", "Пала") .. " легенда армии: " .. uname(dead) .. (f and (" (" .. esc(g(dead, f.m, f.f)) .. ")") or "") .. ".")
  end
  if k and dead and k.valid and player_side(k.side) and dead.level >= 2 and wesnoth.sides.is_enemy(k.side, dead.side)
      and k:matches { ability = "bfw_lg_mythic" } then
    local key = tostring(wesnoth.scenario.id)
    if wml.variables.bfw_lg_glory_scn ~= key then
      wml.variables.bfw_lg_glory_scn = key
      label(k, "живая легенда: +1 к славе", "#ffd700")
      if bfw.glory then pcall(bfw.glory, 1) end
    end
  end
end
local _death = bfw.on_any_death
function bfw.on_any_death(dead, k)
  if _death then _death(dead, k) end
  local ok, err = pcall(asc_death, dead, k)
  if not ok then pcall(wesnoth.log, "error", "BforW legend: " .. tostring(err), true) end
end

-- ===================================================================
-- saga and «Боец»
-- ===================================================================
function bfw.asc_saga()
  local list = {}
  for _, x in ipairs(army_legends()) do
    local f = D.forms[x.variables.bfw_legend]
    list[#list + 1] = uname(x) .. (f and (" (" .. esc(g(x, f.m, f.f)) .. ")") or "")
  end
  local fallen = tonumber(record().fallen) or 0
  if #list == 0 and fallen == 0 then return nil end
  return "<b>Легенды армии</b>: " .. (#list > 0 and table.concat(list, ", ") or "—")
    .. (fallen > 0 and (" · павших: " .. fallen) or "")
end

function bfw.asc_doll(u)
  local v = u.variables
  local f = v.bfw_legend and D.forms[v.bfw_legend]
  if not f then return nil end
  local from = v.bfw_legend_from and wesnoth.unit_types[v.bfw_legend_from]
  local nm = esc(g(u, f.m, f.f))
  local text = "Легенда армии: " .. nm .. ". Пока " .. g(u, "он жив", "она жива") .. ", второй такой легенды в армии не будет.\n"
  if v.bfw_legend_mantle then
    text = text .. "Мантия легенды: тип и уровень остались прежними, сила выросла."
  else
    text = text .. "Путь: " .. esc(from and tostring(from.name) or tostring(v.bfw_legend_from or "?")) .. " → " .. nm .. "."
    if v.bfw_legend_picks and v.bfw_legend_picks ~= "" then
      text = text .. "\nМастерство, вошедшее в легенду: " .. esc(v.bfw_legend_picks) .. "."
    end
  end
  return { line = "<b>Легенда армии</b>: " .. nm, title = "Легенда армии", text = text }
end
