-- BforW «Задатки» and «Удача!» (random advancement): every fighter of the player's army gets an own level-3 mastery
-- tree (one of three masteries per branch, rolled from the unit id), and a level-up sometimes brings one extra option
-- (a peer class of the same race at a type change, a mastery of another school at an AMLA). Loaded last by the preload
-- event (after bfw_hidden.lua); data in lua/bfw_random_data.lua (generated from gen/specs_r9.py).
-- Design: /root/tdgw/design/random_advancement.md.
--
--   rolls     roll_hash(u.id .. ":ra:" ..) with the campaign's bfw_seed: no RNG call, a reload rolls the same, the
--             «Боец» preview can be computed anywhere. The luck counter bfw_ra_n only grows at post advance.
--   tree      pre advance (event bfw_ra_pre_advance, priority -25: after the priority-0 handlers and the group-tree
--             events, before bfw_asc_pre_advance at -50): the object bfw_ra_tree swaps the signature mastery of a
--             branch for the rolled one (remove_advancement amlas= + new_advancement). One-advancement offer: in
--             bfw.OFFER_IDS, removed again at post advance / prestart / an aborted advancement.
--   luck      at a type change: bfw_ra_offer (one peer type, narrator note before the dialog); at an AMLA: bfw_ra_luck
--             (one foreign mastery, once per life). Stands aside for a hidden branch or an ascension offer (the miss
--             is not counted then). Pity: +7.5% / +5% per counted miss, counted at post advance only.
--   popups    at most one modal window per level-up (design P1): when the luck note was shown or the unit just
--             ascended, the «Выучка» question of this advancement waits for the unit side's next turn start.
-- Never on AI sides; no unit type WML is changed.
local T = wml.tag
if not bfw or not BFW_RA then return end
local D = BFW_RA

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
local function label(u, text, color)
  if not u or u.valid ~= "map" then return end
  wesnoth.interface.float_label(u.x, u.y, string.format("<span color='%s'>%s</span>", color or "#e0c060", text))
end
local function outsider(u)
  if bfw.outsider then return bfw.outsider(u) end
  return u.variables.bfw_temp or u.status.cse_charmed or u.variables.real_side ~= nil
end
local function cur_unit()
  local c = wesnoth.current.event_context
  return c.x1 and wesnoth.units.get(c.x1, c.y1)
end
local function log_err(err) pcall(wesnoth.log, "error", "BforW random: " .. tostring(err), true) end
-- roll_hash (bfw.lua, djb2) with a final mix: neighbouring keys (":m" / ":e", n / n + 1) must not give neighbouring
-- numbers, the low digits decide the rolls
local function rh(s)
  local h
  if roll_hash then h = roll_hash(s) else
    s = s .. ":" .. tostring(wml.variables.bfw_seed or "")
    h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  end
  for _ = 1, 2 do
    h = (h * 1103515245 + 12345) % 2147483648
    h = (h ~ (h >> 13)) % 2147483648
  end
  return h >> 7
end
bfw.ra_hash = rh
local function mods(u) return wml.get_child(u.__cfg, "modifications") or {} end
local function has_object(u, id)
  for o in wml.child_range(mods(u), "object") do if o.id == id then return true end end
  return false
end
-- taken advancements (ids, with a count)
local function taken(u)
  local out = {}
  for a in wml.child_range(mods(u), "advancement") do
    local id = tostring(a.id or "")
    out[id] = (out[id] or 0) + 1
  end
  return out
end
local function mname(k) local m = D.m[k] return m and m.n or k end

local HINTS = {
  { id = "bfw_hint_ra_tree", title = "Задатки и удача",
    text = "У каждого бойца свои задатки мастерства: на третьем уровне в каждой ветви ему достаётся своё мастерство — у двух бойцов одного класса оно может различаться. Посмотреть можно в окне «Боец» (долгое нажатие на бойца) уже со второго уровня.\n\nИногда при повышении выпадает удача: необычный путь или приём чужой школы. Он бывает один раз — можно отказаться, но в другой раз его может не быть." },
  { id = "bfw_hint_ra_luck", title = "Удача",
    text = "Удача: при повышении среди вариантов появился необычный путь или приём чужой школы. Выбирать его или нет — решать вам. Приём чужой школы боец может взять только один раз в жизни." },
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

for _, id in ipairs({ "bfw_ra_tree", "bfw_ra_luck", "bfw_ra_offer" }) do
  local have = false
  for _, x in ipairs(bfw.OFFER_IDS) do if x == id then have = true end end
  if not have then table.insert(bfw.OFFER_IDS, id) end
end

-- ===================================================================
-- campaign block list (design 4.6): roots whose advancement tree a campaign checks with type_adv_tree
-- ===================================================================
bfw.RA_BLOCK = bfw.RA_BLOCK or {}
function bfw.ra_block(list)
  for _, t in ipairs(list or {}) do bfw.RA_BLOCK[t] = true end
end
local TREE = {}   -- root -> set of types in its tree (unit_types advances_to, as modified by the campaign/add-on)
local function tree_of(root)
  if TREE[root] then return TREE[root] end
  local out, q = { [root] = true }, { root }
  while #q > 0 do
    local t = table.remove(q)
    local ut = wesnoth.unit_types[t]
    for _, n in ipairs(ut and ut.advances_to or {}) do
      if not out[n] then out[n] = true q[#q + 1] = n end
    end
  end
  TREE[root] = out
  return out
end
-- a lucky move from point p to type t would leave the tree of a blocked root
local function blocked(p, t)
  for root in pairs(bfw.RA_BLOCK) do
    local tr = tree_of(root)
    if tr[p] and not tr[t] then return true end
  end
  return false
end

-- ===================================================================
-- «Задатки»: which tree, the roll, the object
-- ===================================================================
local function amla_ids(u)
  local ids = {}
  local ok, list = pcall(function() return u.advancements end)
  if ok and type(list) == "table" and #list > 0 then
    for _, a in ipairs(list) do
      local id = a.id or (type(a[2]) == "table" and a[2].id)
      if id then ids[tostring(id)] = true end
    end
    return ids
  end
  local ut = wesnoth.unit_types[u.type]
  for a in wml.child_range(ut and ut.__cfg or {}, "advancement") do ids[tostring(a.id)] = true end
  if not next(ids) then ids.amla_default = true end
  return ids
end

-- pool set for a type, nil when the type has no random tree
local function pools_of_type(t)
  local c = D.cls[t]
  if c then return c, c.s end
  local gp = D.gof[t]
  if gp then return D.grp[gp], "g:" .. gp end
  return nil
end
-- the unit's tree key (slug or "g:<group>") if it has the standard tree of its type, else nil (story heroes with a
-- fixed tree, legends, campaign-made AMLA lists)
local function cls_of(u)
  -- bugfix: a mantle legend keeps its type and L3 tree; dropping it reverted the tree to the signature (a second
  -- mastery of a branch on the next AMLA)
  if not u or not u.valid or #u.advances_to > 0 then return nil end
  if u.variables.bfw_legend and not u.variables.bfw_legend_mantle then return nil end
  local p, key = pools_of_type(u.type)
  if not p then return nil end
  local ids = amla_ids(u)
  if key:sub(1, 2) == "g:" then
    local gp = key:sub(3)
    if ids["bfw_gm_" .. gp .. "_a2"] or ids["bfw_gm_" .. gp .. "_a"] or ids.amla_default then return key, p end
    return nil
  end
  if ids.bfw_perk_might and (ids["bfw_mast_" .. p.m[1]] or ids["bfw_mast_" .. p.e[1]]) then return key, p end
  return nil
end

local function pick3(r)
  r = r % 10
  if r < 4 then return 1 elseif r < 7 then return 2 end
  return 3
end
-- pure roll for (unit id, tree key): might and endure keys
local function roll_tree(uid, key, p)
  return p.m[pick3(rh(uid .. ":ra:" .. key .. ":m"))], p.e[pick3(rh(uid .. ":ra:" .. key .. ":e"))]
end
bfw.ra_roll = roll_tree

-- what a group pick's stored description names (a group a2/b2 keeps its id whatever its content)
local function group_taken(u, id, pool)
  for a in wml.child_range(mods(u), "advancement") do
    if a.id == id then
      local d = tostring(a.description or "")
      for _, k in ipairs(pool) do
        if D.m[k] and d:sub(1, #D.m[k].n + 1) == D.m[k].n .. ":" then return k end
      end
      return pool[1]
    end
  end
  return nil
end

-- the unit's tree: stored, locked by an already taken pick, or rolled
-- bugfix: a taken pick wins over the stored roll. An advancement without pre advance events ([unstore_unit]
-- fire_event=no, a failed handler) takes the signature mastery; the stored roll then swapped it out of the list and
-- offered the rolled one too: two masteries of one branch. (LMM's [modify_unit] XP path does fire the events.)
local function rolled(u, key, p)
  local v = u.variables
  local m, e
  if key:sub(1, 2) == "g:" then
    local gp = key:sub(3)
    m = group_taken(u, "bfw_gm_" .. gp .. "_a2", p.m)
    e = group_taken(u, "bfw_gm_" .. gp .. "_b2", p.e)
  else
    local tk = taken(u)
    for _, k in ipairs(p.m) do if tk["bfw_mast_" .. k] and k ~= v.bfw_ra_lucky then m = k break end end
    for _, k in ipairs(p.e) do if tk["bfw_mast_" .. k] and k ~= v.bfw_ra_lucky then e = k break end end
  end
  if v.bfw_ra_cls == key and v.bfw_ra_m and v.bfw_ra_e then return m or v.bfw_ra_m, e or v.bfw_ra_e end
  local rm, re = roll_tree(u.id, key, p)
  return m or rm, e or re
end
local function remember(u, key, m, e)
  local v = u.variables
  v.bfw_ra_cls, v.bfw_ra_m, v.bfw_ra_e = key, m, e
end

-- balance r11: +10% XP per mastery pick (gen/masteries.py AMLA_HEAL_XP), was the core +20%
local AMLA_HEAL = { { "effect", { apply_to = "max_experience", increase = "10%" } },
  { "effect", { apply_to = "hitpoints", heal_full = true } },
  { "effect", { apply_to = "status", remove = "poisoned" } },
  { "effect", { apply_to = "status", remove = "slowed" } } }
local function with_effects(adv, key)
  for _, e in ipairs(D.m[key].e) do adv[#adv + 1] = { "effect", e } end
  for _, e in ipairs(AMLA_HEAL) do adv[#adv + 1] = e end
  return adv
end
-- the advancement window's pictures (gen/masteries.py amla_image: the same icons, the engine's 60 px AMLA size);
-- a mastery with its own picture (BFW_RA.m[key].i, misc/bfw/ui/mastery/mastery_<key>.png) shows that one
local RA_ICON = "misc/bfw/ui/icons/slot_mastery.png~SCALE(60,60)"
local RA_ICON_AFTER = "misc/bfw/ui/icons/stat_hp.png~SCALE(60,60)"
local function mastery_adv(id, key, req, excl, desc)
  local m = D.m[key]
  return with_effects({ id = id, strict_amla = true, max_times = 1, require_amla = req, exclude_amla = excl,
    description = desc or (m.n .. ": " .. m.d), image = m.i and (m.i .. "~SCALE(60,60)") or RA_ICON }, key)
end
local function after_adv(id, req)
  return { id = id, strict_amla = true, max_times = 100, require_amla = req,
    description = "Здоровье +3, опыт до следующего бонуса +10%", image = RA_ICON_AFTER,
    { "effect", { apply_to = "hitpoints", increase_total = 3 } },
    AMLA_HEAL[1], AMLA_HEAL[2], AMLA_HEAL[3], AMLA_HEAL[4] }
end

-- the object for this AMLA (nil when both branches rolled the signature)
local function tree_object(u, key, p, m, e)
  local rem, add = {}, {}
  if key:sub(1, 2) == "g:" then
    local pre = "bfw_gm_" .. key:sub(3) .. "_"
    if m ~= p.m[1] then rem[#rem + 1] = pre .. "a2" add[#add + 1] = mastery_adv(pre .. "a2", m, pre .. "a") end
    if e ~= p.e[1] then rem[#rem + 1] = pre .. "b2" add[#add + 1] = mastery_adv(pre .. "b2", e, pre .. "b") end
  else
    if m ~= p.m[1] then
      rem[#rem + 1] = "bfw_mast_" .. p.m[1] .. ",bfw_perk_after_m"
      add[#add + 1] = mastery_adv("bfw_mast_" .. m, m, "bfw_perk_might", "bfw_perk_mastery")
      add[#add + 1] = after_adv("bfw_perk_after_m", "bfw_mast_" .. m)
    end
    if e ~= p.e[1] then
      rem[#rem + 1] = "bfw_mast_" .. p.e[1] .. ",bfw_perk_after_e"
      add[#add + 1] = mastery_adv("bfw_mast_" .. e, e, "bfw_perk_endure", "bfw_perk_bulwark")
      add[#add + 1] = after_adv("bfw_perk_after_e", "bfw_mast_" .. e)
    end
  end
  if #add == 0 then return nil end
  local eff = { apply_to = "new_advancement" }
  for _, a in ipairs(add) do eff[#eff + 1] = T.advancement(a) end
  return { id = "bfw_ra_tree", silent = true, duration = "scenario", take_only_once = false,
    T.effect { apply_to = "remove_advancement", amlas = table.concat(rem, ",") }, T.effect(eff) }
end

-- ===================================================================
-- «Удача!»
-- ===================================================================
-- balance r12: the odds per level-up do not depend on the campaign's length (real-engine r12, ×2 XP: «Удача!» on 5.7% of
-- TB level-ups, 5.6% in PaP, 8.6% in HttT; the model gives 5–6% everywhere). A short campaign only has more level-ups
-- per battle. RA_PACE_EXP > 0 scales the odds by pace^−exp in short campaigns (bfw.pace, bfw_legend.lua); off.
bfw.RA_PACE_EXP = bfw.RA_PACE_EXP or 0
local function luck_p(base, step, cap, misses)
  local x = math.min(cap, base + step * (tonumber(misses) or 0))
  if bfw.RA_PACE_EXP > 0 and bfw.pace then x = x * bfw.pace() ^ (-bfw.RA_PACE_EXP) end
  return x
end
local function limited(u) return has_object(u, "bfw_advancement_limiter") or has_object(u, "advancement_limiter") end

-- a peer class at a type change: list of candidate types (may be empty)
local function cross_cands(u)
  local list = D.cross[u.type]
  if not list then return {} end
  local have = {}
  for _, t in ipairs(u.advances_to) do have[t] = true end
  local out = {}
  local want = u.gender or "male"
  for _, t in ipairs(list) do
    local ut = wesnoth.unit_types[t]
    -- bugfix: exact gender match ("male" is a substring of "female": a male Dune Falconer was offered the female-only
    -- Dune Sting, a male saurian the Netweaver)
    local ok = false
    for x in tostring(ut and ut.__cfg.gender or "male"):gmatch("[^,%s]+") do if x == want then ok = true end end
    if ut and ok and not have[t] and not blocked(u.type, t) then out[#out + 1] = t end
  end
  return out
end
function bfw.ra_type_ok(u)
  if not player_side(u.side) or outsider(u) or u.variables.bfw_raised then return false end
  if u.canrecruit or not u.renamable then return false end
  if (bfw.HERO_TYPES and bfw.HERO_TYPES[u.type]) or D.hero_ids[u.id] then return false end
  if limited(u) then return false end
  return true
end

local function luck_message(u, t)
  if bfw.quiet and bfw.quiet() then return false end
  if u.valid ~= "map" then return false end
  local ut = wesnoth.unit_types[t]
  local tn = esc(ut and tostring(ut.name) or t)
  wesnoth.wml_actions.message { speaker = "narrator", image = u.portrait or u.__cfg.image or "wesnoth-icon.png",
    caption = "Удача! — " .. uname(u), message = uname(u) .. " " .. g(u, "многому научился", "многому научилась")
      .. " у товарищей. Среди путей — необычный: «" .. tn .. "».\nВыбирать или нет — решать вам: в другой раз его может не быть." }
  return true
end

-- type change: returns the pending marker ("t:<type>" offered, "t-" counted miss, nil nothing)
local function luck_type(u)
  if #u.advances_to == 0 or #u.advances_to >= 6 or not bfw.ra_type_ok(u) then return nil end
  if has_object(u, "bfw_hb_offer") then return nil end   -- the hidden branch is this level-up's surprise
  local cands = cross_cands(u)
  if #cands == 0 then return nil end
  local v = u.variables
  local n = tonumber(v.bfw_ra_n) or 0
  -- balance r11: 150/75/450 -> 100/50/300 (real-engine HttT: 5–8 offers per campaign, target 3–4)
  if rh(u.id .. ":ra:t:" .. n) % 1000 >= luck_p(100, 50, 300, v.bfw_ra_mt) then return "t-" end
  local t = cands[rh(u.id .. ":ra:tc:" .. n) % #cands + 1]
  bfw.offer_once(u, "bfw_ra_offer", t)
  if luck_message(u, t) then v.bfw_ra_popup = true end
  return "t:" .. t
end

-- AMLA: a mastery of another school (one per life)
local function luck_amla(u, key, p, m, e)
  local v = u.variables
  if not player_side(u.side) or outsider(u) or v.bfw_ra_lucky then return nil end
  if bfw.asc_forms and bfw.asc_forms(u) then return nil end   -- the legend offer is this AMLA's surprise
  local tk = taken(u)
  local pool = {}
  for _, k in ipairs(p.l) do
    if D.m[k] and not tk["bfw_mast_" .. k] and k ~= m and k ~= e then pool[#pool + 1] = k end
  end
  if #pool == 0 then return nil end
  local n = tonumber(v.bfw_ra_n) or 0
  if rh(u.id .. ":ra:a:" .. n) % 1000 >= luck_p(100, 50, 300, v.bfw_ra_ma) then return "a-" end
  local k = pool[rh(u.id .. ":ra:ak:" .. n) % #pool + 1]
  local x = D.m[k]
  -- three short lines (phone: the dialog row is one unwrapped label)
  local adv = with_effects({ id = "bfw_mast_" .. k, strict_amla = true, max_times = 1, always_display = true,
    image = "misc/bfw/icons/luck.png",
    description = "★ Удача! «" .. x.n .. "»\n" .. x.d .. "\n(чужая школа — только сейчас)" }, k)
  bfw.offer_once(u, "bfw_ra_luck", { adv })
  return "a:" .. k
end

-- ===================================================================
-- pre advance (priority -25)
-- ===================================================================
function bfw.ra_pre(u)
  local v = u.variables
  v.bfw_ra_pend = nil
  v.bfw_ra_popup = nil
  bfw.offer_clear(u, "bfw_ra_tree")
  bfw.offer_clear(u, "bfw_ra_luck")
  bfw.offer_clear(u, "bfw_ra_offer")
  if u.experience < u.max_experience or not player_side(u.side) then return end
  if #u.advances_to == 0 then
    local key, p = cls_of(u)
    if not key then return end
    local m, e = rolled(u, key, p)
    remember(u, key, m, e)
    local o = tree_object(u, key, p, m, e)
    if o then wesnoth.units.add_modification(u, "object", o) end
    v.bfw_ra_pend = luck_amla(u, key, p, m, e)
  else
    v.bfw_ra_pend = luck_type(u)
  end
end
function bfw.ra_pre_advance()
  local u = cur_unit()
  if not u then return end
  local ok, err = pcall(bfw.ra_pre, u)
  if not ok then log_err(err) end
end

-- ===================================================================
-- post advance: counters, the lucky pick, the reveal
-- ===================================================================
local function tree_line(m, e)
  return "сила — " .. mname(m) .. ", стойкость — " .. mname(e)
end

function bfw.ra_post(u, pend)
  local v = u.variables
  v.bfw_ra_pend = nil
  v.bfw_ra_n = (tonumber(v.bfw_ra_n) or 0) + 1
  pend = pend and tostring(pend) or nil
  if pend == "t-" then
    v.bfw_ra_mt = (tonumber(v.bfw_ra_mt) or 0) + 1
  elseif pend and pend:sub(1, 2) == "t:" then
    v.bfw_ra_mt = 0
    local t = pend:sub(3)
    if u.type == t then
      v.bfw_ra_cross = t
      local ut = wesnoth.unit_types[t]
      bfw.chron(uname(u) .. ": удача — " .. g(u, "выбрал", "выбрала") .. " необычный путь «" .. esc(ut and tostring(ut.name) or t) .. "».")
      if bfw.moment then bfw.moment(u, "luck") end
      -- the event line says it; a floating label over the unit only where that line cannot be drawn
      if not (bfw.say and bfw.say(uname(u) .. ": удача — необычный путь «" .. esc(ut and tostring(ut.name) or t) .. "»!", "#e0c060")) then
        label(u, "удача: новый путь!", "#e0c060")
      end
      hint_once("bfw_hint_ra_luck", u)
    end
  elseif pend == "a-" then
    v.bfw_ra_ma = (tonumber(v.bfw_ra_ma) or 0) + 1
  elseif pend and pend:sub(1, 2) == "a:" then
    v.bfw_ra_ma = 0
    local k = pend:sub(3)
    -- the engine adds the picked AMLA before post advance; the key was not taken at pre advance (pool filter)
    if (taken(u)["bfw_mast_" .. k] or 0) > 0 then
      v.bfw_ra_lucky = k
      bfw.chron(uname(u) .. ": удача — приём чужой школы «" .. mname(k) .. "».")
      if bfw.moment then bfw.moment(u, "luck") end
      if not (bfw.say and bfw.say(uname(u) .. ": удача — приём чужой школы «" .. mname(k) .. "»!", "#e0c060")) then
        label(u, "★ удача: " .. mname(k), "#e0c060")
      end
      hint_once("bfw_hint_ra_luck", u)
    end
  end
  -- reveal: the fighter has just reached its last level (or met the system for the first time there)
  local key, p = cls_of(u)
  if key and v.bfw_ra_shown ~= key then
    local m, e = rolled(u, key, p)
    remember(u, key, m, e)
    v.bfw_ra_shown = key
    -- a row under the moment's event line (veteran, mastery) rather than a label over the unit's flash
    if not (bfw.say and bfw.say(uname(u) .. " — задатки: " .. mname(m) .. " / " .. mname(e), "#e0c060", true)) then
      label(u, "задатки: " .. mname(m) .. " / " .. mname(e), "#e0c060")
    end
    bfw.chron(uname(u) .. " раскрывает задатки: " .. tree_line(m, e) .. ".")
    hint_once("bfw_hint_ra_tree", u)
  end
end

local _post = bfw.on_post_advance
function bfw.on_post_advance()
  local u = cur_unit()
  local pend, popup, legend
  if u then
    local v = u.variables
    pend, popup, legend = v.bfw_ra_pend, v.bfw_ra_popup, v.bfw_legend
  end
  if _post then _post() end
  if u and u.valid then
    local v = u.variables
    -- one modal window per level-up: the luck note was shown, or the ascension speech just played
    if popup or (v.bfw_legend and not legend) then v.bfw_ra_popup = true else v.bfw_ra_popup = nil end
    if player_side(u.side) then
      local ok, err = pcall(bfw.ra_post, u, pend)
      if not ok then log_err(err) end
    end
  end
end

-- an aborted advancement (XP taken away) or any full clear drops the pending luck too: nothing is counted
local _clear = bfw.offer_clear
function bfw.offer_clear(u, only)
  local done = _clear(u, only)
  if not only and u and u.valid then u.variables.bfw_ra_pend = nil end
  return done
end

-- design P1: was a modal window already shown in this level-up? (read once by the «Выучка» question)
function bfw.ra_popup_taken(u)
  if not u or not u.valid then return false end
  local v = u.variables
  if v.bfw_ra_popup then
    v.bfw_ra_popup = nil
    return true
  end
  return false
end

-- ===================================================================
-- «Боец»: a line in «Основное»
-- ===================================================================
local ICON = "misc/bfw/icons/aptitude.png"
function bfw.ra_doll(u)
  if not u or not player_side(u.side) then return nil end
  local v = u.variables
  local key, p = cls_of(u)
  if key then
    local m, e = rolled(u, key, p)
    local tail = v.bfw_ra_lucky and (" · ★ удача: " .. mname(v.bfw_ra_lucky)) or ""
    return { line = "<b>Задатки:</b> " .. mname(m) .. " / " .. mname(e) .. tail, title = "Задатки",
      text = "Задатки мастерства у каждого бойца свои: " .. tree_line(m, e) .. "."
        .. (v.bfw_ra_lucky and ("\n★ Удача: «" .. mname(v.bfw_ra_lucky) .. "» — приём чужой школы.") or "")
        .. "\n\nМастерство открывается на третьем уровне: сначала путь силы или стойкости, затем — мастерство этого пути.",
      icon = ICON }
  end
  -- before the last level: a preview for each level-3 class the fighter can become (hidden classes are not shown)
  local hidden = BFW_HB and BFW_HB.types or {}
  local rows = {}
  for _, t in ipairs(u.advances_to) do
    local pp, k = pools_of_type(t)
    if pp and not hidden[t] then
      local m, e = roll_tree(u.id, k, pp)
      local ut = wesnoth.unit_types[t]
      rows[#rows + 1] = esc(ut and tostring(ut.name) or t) .. " — сила: " .. mname(m) .. " · стойкость: " .. mname(e)
    end
  end
  if #rows == 0 then return nil end
  local n = #rows
  local word = (n == 1) and "пути" or "путей"
  return { line = "<b>Задатки:</b> открыты для " .. n .. " " .. word, title = "Задатки",
    text = "Задатки мастерства у каждого бойца свои. Что достанется на третьем уровне:\n\n" .. table.concat(rows, "\n"), icon = ICON }
end
