-- BforW «Чертог героев» (Hall of Heroes), record only: after the final victory of a campaign the player may enrol up
-- to 3 heroes of the army; the records live in a global variable (persist/BforW_Meta.cfg) and outlast the campaign.
-- «Штаб → Чертог героев» (bfw.hall_page) lists every enrolled hero across campaigns. No gameplay effects (yet).
-- Loaded last by the preload event; needs only bfw.lua. Design: /tmp/verdict/final.md (record-only minimum).
--
--   storage   [set_global_variable] namespace BforW_Meta (wml.variables.bfw_hall_ns overrides it: the dev test campaign
--             writes to BforW_Meta_Test), variable "hall" = { n = runs ever enrolled, [run] { key, campaign, cname,
--             order, date, [hero] {...} } }. Read-modify-write; key = campaign id + run seed (bfw_seed), so a reloaded
--             older save of the same run replaces its own record and never adds a second one.
--   record    compact (no unit WML): name, type id, type name, race, level, gender, legend form, titles, kills,
--             a few chronicle lines naming the hero, campaign name, date, order number.
--   safety    every global access is pcall-wrapped: an unreadable/unwritable file means an empty Hall, nothing else.
local T = wml.tag
if not bfw then return end

local NS_DEFAULT = "BforW_Meta"
local GVAR = "hall"
local TMP = "bfw_hall_tmp"
local MAX_PICK = 3
local MAX_CANDS = 12

local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function player_side(side)
  local s = wesnoth.sides[side]
  return s and s.controller ~= "ai" and s.controller ~= "null"
end
local function outsider(u)
  if bfw.outsider then return bfw.outsider(u) end
  return u.variables.bfw_temp or u.status.cse_charmed or u.variables.real_side ~= nil
end
local function sfx(name) pcall(wesnoth.audio.play, name) end
local function log_err(err) pcall(wesnoth.log, "error", "BforW hall: " .. tostring(err), true) end
local function short(s, n)
  s = tostring(s or "")
  if utf8.len(s) and utf8.len(s) > n then s = s:sub(1, utf8.offset(s, n) - 1) .. "…" end
  return s
end

function bfw.hall_ns()
  local v = wml.variables.bfw_hall_ns
  if v and tostring(v) ~= "" then return tostring(v) end
  return NS_DEFAULT
end

local function campaign_cfg()
  local ok, c = pcall(function() return wesnoth.scenario.campaign end)
  return ok and type(c) == "table" and c or nil
end
-- the run key: campaign id (both TDG parts share one) + the run's seed
function bfw.hall_key()
  local c = campaign_cfg()
  local cid = c and c.id and tostring(c.id) or tostring(wesnoth.scenario.id or "?")
  if bfw.is_tdg and bfw.is_tdg() then cid = "TDG" end
  return cid .. ":" .. tostring(wml.variables.bfw_seed or "0")
end

-- ===================================================================
-- storage
-- ===================================================================
-- whole Hall as a WML table ({} when missing or unreadable)
function bfw.hall_read()
  local ok, err = pcall(wesnoth.wml_actions.get_global_variable,
    { namespace = bfw.hall_ns(), from_global = GVAR, to_local = TMP, side = 1 })
  local h = ok and wml.variables[TMP] or nil
  wml.variables[TMP] = nil
  if not ok then log_err(err) end
  return type(h) == "table" and h or {}
end

local function hall_store(h)
  wml.variables[TMP] = h
  local ok, err = pcall(wesnoth.wml_actions.set_global_variable,
    { namespace = bfw.hall_ns(), from_local = TMP, to_global = GVAR, side = 1, immediate = true })
  wml.variables[TMP] = nil
  if not ok then log_err(err) end
  return ok
end

-- list of runs { key, campaign, cname, order, date, heroes = { {...}, ... } }, newest first
function bfw.hall_runs()
  local out = {}
  for r in wml.child_range(bfw.hall_read(), "run") do
    local x = { key = r.key, campaign = r.campaign, cname = r.cname, order = tonumber(r.order) or 0, date = r.date, heroes = {} }
    for hh in wml.child_range(r, "hero") do x.heroes[#x.heroes + 1] = hh end
    out[#out + 1] = x
  end
  table.sort(out, function(a, b) return a.order > b.order end)
  return out
end

-- write (or replace) the run `key` with hero records; returns true on success
function bfw.hall_write(key, heroes, meta)
  meta = meta or {}
  local h = bfw.hall_read()
  local n = tonumber(h.n) or 0
  local new = { n = n, version = 1 }
  local order
  for r in wml.child_range(h, "run") do
    if r.key == key then order = tonumber(r.order) else new[#new + 1] = { "run", r } end
  end
  if not order then n = n + 1 order = n new.n = n end
  local run = { key = key, campaign = meta.campaign or "", cname = meta.cname or "", order = order, date = meta.date or "" }
  for _, hero in ipairs(heroes) do run[#run + 1] = { "hero", hero } end
  new[#new + 1] = { "run", run }
  return hall_store(new)
end

-- ===================================================================
-- the record of one unit
-- ===================================================================
local function uname_raw(u)
  if u.name and tostring(u.name) ~= "" then return tostring(u.name) end
  local t = wesnoth.unit_types[u.type]
  return tostring(t and t.name or u.type)
end
local function type_name(u)
  local t = wesnoth.unit_types[u.type]
  return tostring(t and t.name or u.type)
end
local function race_name(r)
  local ok, n = pcall(function() return wesnoth.races[r].name end)
  return ok and n and tostring(n) or tostring(r or "")
end
local function legend_name(u)
  local slug = u.variables.bfw_legend
  if not slug then return nil end
  local f = BFW_LEGEND and BFW_LEGEND.forms and BFW_LEGEND.forms[slug]
  if not f then return tostring(slug) end
  return tostring(u.gender == "female" and f.f or f.m)
end
-- personal distinctions with a name: the mod's traits (veteran trait, titles…) and the relic
local function titles(u)
  local out = {}
  local mods = wml.get_child(u.__cfg, "modifications") or {}
  for t in wml.child_range(mods, "trait") do
    local id = tostring(t.id or "")
    if id:sub(1, 4) == "bfw_" and t.name and tostring(t.name) ~= "" then out[#out + 1] = tostring(t.name) end
  end
  local r = u.variables.bfw_relic and bfw.relic_def and bfw.relic_def(u.variables.bfw_relic)
  if r and r.name then out[#out + 1] = tostring(r.name) end
  while #out > 6 do table.remove(out) end
  return out
end
-- chronicle lines that name the hero (only for a real name: a type name would match strangers), newest last
local function deeds(u)
  if not (u.name and tostring(u.name) ~= "") then return {} end
  local needle = esc(u.name)
  local lines = {}
  local function scan(text)
    for l in tostring(text or ""):gmatch("[^\n]+") do
      if l:find(needle, 1, true) then lines[#lines + 1] = short((l:gsub("^%s*•%s*", "")), 140) end
    end
  end
  local ok, arr = pcall(wml.array_access.get, "bfw_chron_list")
  if ok and type(arr) == "table" then for _, p in ipairs(arr) do scan(p.text) end end
  scan(wml.variables.bfw_chron_scn)
  while #lines > 3 do table.remove(lines, 1) end
  return lines
end

function bfw.hall_record(u)
  local tl = titles(u)
  local dl = deeds(u)
  return {
    name = uname_raw(u), id = tostring(u.id), type = tostring(u.type), type_name = type_name(u),
    race = tostring(u.race or ""), race_name = race_name(u.race), level = u.level, gender = u.gender or "male",
    legend = u.variables.bfw_legend, legend_name = legend_name(u),
    titles = table.concat(tl, ", "), kills = tonumber(u.variables.bfw_kills) or 0,
    deeds = table.concat(dl, "\n"), leader = u.canrecruit or nil,
  }
end

-- ===================================================================
-- who may be enrolled
-- ===================================================================
local function score(u)
  local v = u.variables
  local s = u.level * 100 + (tonumber(v.bfw_kills) or 0) * 3 + #titles(u) * 20
  if v.bfw_legend then s = s + 1000 end
  if u.canrecruit then s = s + 50 end
  return s
end
local function notable(u)
  local v = u.variables
  return v.bfw_legend or u.level >= 3 or (tonumber(v.bfw_kills) or 0) >= 3 or (tonumber(v.bfw_titles) or 0) > 0
    or v.bfw_has_relic or u.canrecruit
end

-- the army's notable fighters (map + recall list), best first; when nobody is notable, the best few anyway
function bfw.hall_candidates()
  local all = {}
  for _, l in ipairs({ wesnoth.units.find_on_map { side = 1 }, wesnoth.units.find_on_recall { side = 1 } }) do
    for _, u in ipairs(l) do
      if not outsider(u) and u.level >= 1 and not u.variables.bfw_raised then all[#all + 1] = { u = u, s = score(u) } end
    end
  end
  table.sort(all, function(a, b) if a.s ~= b.s then return a.s > b.s end return tostring(a.u.id) < tostring(b.u.id) end)
  local out = {}
  for _, x in ipairs(all) do if #out < MAX_CANDS and notable(x.u) then out[#out + 1] = x.u end end
  if #out == 0 then for i = 1, math.min(MAX_PICK, #all) do out[i] = all[i].u end end
  return out
end

local function cand_line(u)
  local v = u.variables
  local s = esc(uname_raw(u))
  if u.name and tostring(u.name) ~= "" then s = s .. " — " .. esc(type_name(u)) end
  s = s .. ", ур. " .. u.level
  local k = tonumber(v.bfw_kills) or 0
  if k > 0 then s = s .. ", побед " .. k end
  if v.bfw_legend then s = s .. " ★" end
  return s
end
local function unit_img(u)
  local img = u.__cfg and u.__cfg.image
  if not img or tostring(img) == "" then return nil end
  return tostring(img) .. "~RC(magenta>red)~SCALE_INTO(48,48)"
end

-- ===================================================================
-- enrolment (final victory, or the dev menu)
-- ===================================================================
local function meta_now()
  local c = campaign_cfg()
  local d = ""
  pcall(function() d = os.date("%d.%m.%Y") end)
  local cname = c and c.name and tostring(c.name) or tostring(wesnoth.scenario.name or "")
  if bfw.is_tdg and bfw.is_tdg() then cname = cname:gsub("%s*[%-—:]?%s*[Чч]асть.*$", "") end
  return { campaign = c and c.id and tostring(c.id) or "", cname = cname, date = d }
end

-- the pick dialog; returns the chosen units (may be empty = skip)
local function pick_dialog(cands)
  local sel, order = {}, {}
  for i = 1, math.min(MAX_PICK, #cands) do sel[cands[i].id] = true order[#order + 1] = cands[i].id end
  local note = ""
  for _ = 1, 60 do   -- a runaway auto-answer (tests, replays) must not loop forever
    local opts = {}
    for _, u in ipairs(cands) do
      opts[#opts + 1] = { image = unit_img(u), label = (sel[u.id] and "✓ " or "    ") .. cand_line(u) }
    end
    local n = #order
    opts[#opts + 1] = { image = "items/altar.png~SCALE_INTO(40,40)", label = n > 0 and ("Записать (" .. n .. ")") or "Записать" }
    opts[#opts + 1] = { label = "Не записывать" }
    local i = gui.get_user_choice({ speaker = "narrator", image = "items/altar.png", caption = "Чертог героев",
      message = "Поход окончен. Кого из героев навсегда запомнит Чертог? Отметьте до трёх: нажатие ставит или снимает ✓."
        .. note }, opts)
    note = ""
    if i and i <= #cands then
      local id = cands[i].id
      if sel[id] then
        sel[id] = nil
        for k = #order, 1, -1 do if order[k] == id then table.remove(order, k) end end
      elseif #order >= MAX_PICK then
        note = "\n<i>Уже трое. Сначала снимите отметку.</i>"
      else
        sel[id] = true
        order[#order + 1] = id
      end
    elseif i == #cands + 1 then
      if #order == 0 then return {} end
      local out = {}
      for _, id in ipairs(order) do
        for _, u in ipairs(cands) do if u.id == id then out[#out + 1] = u end end
      end
      return out
    else
      return {}
    end
  end
  return {}
end

-- opts.pick = list of unit ids (no dialog: tests); returns number of heroes written (0: skipped or failed)
function bfw.hall_offer(opts)
  opts = opts or {}
  local cands = bfw.hall_candidates()
  if #cands == 0 then return 0 end
  local chosen
  if opts.pick then
    chosen = {}
    for _, id in ipairs(opts.pick) do
      local u = wesnoth.units.find_on_map { id = id }[1] or wesnoth.units.find_on_recall { id = id }[1]
      if u and #chosen < MAX_PICK then chosen[#chosen + 1] = u end
    end
  else
    chosen = pick_dialog(cands)
  end
  if #chosen == 0 then return 0 end
  local heroes = {}
  for _, u in ipairs(chosen) do heroes[#heroes + 1] = bfw.hall_record(u) end
  local key = opts.key or bfw.hall_key()
  if not bfw.hall_write(key, heroes, meta_now()) then return 0 end
  wml.variables.bfw_hall_done = key
  local names = {}
  for _, h in ipairs(heroes) do names[#names + 1] = esc(h.name) end
  if bfw.chron and not opts.quiet then pcall(bfw.chron, "Чертог героев принимает: " .. table.concat(names, ", ") .. ".") end
  if not opts.pick then
    sfx("bfw/saga.ogg")
    wesnoth.wml_actions.message { speaker = "narrator", image = "items/altar.png", caption = "Чертог героев",
      message = "В Чертог героев " .. (#heroes == 1 and "вписан" or "вписаны") .. ": " .. table.concat(names, ", ")
        .. ".\nИх можно увидеть в любой кампании: долгое нажатие на лидера → «Штаб» → «Чертог»." }
  end
  return #heroes
end

-- final victory of a campaign (same test as the final saga in bfw.lua: bfw.is_last_battle); TDG Part I is not the end
function bfw.hall_is_final()
  if not player_side(1) then return false end
  local okt, typ = pcall(function() return wesnoth.scenario.type end)
  if okt and typ and typ ~= "scenario" then return false end
  if not (bfw.is_last_battle and bfw.is_last_battle()) then return false end   -- r12: also before a side-less epilogue
  if bfw.is_tdg and bfw.is_tdg() and wesnoth.scenario.id == "06_Ring_of_Swords" then return false end
  return wml.variables.bfw_hall_done ~= bfw.hall_key()
end

local _vic = bfw.on_victory
function bfw.on_victory()
  local final = false
  local okf, f = pcall(bfw.hall_is_final)
  if okf then final = f else log_err(f) end
  local ok, err = true, nil
  if _vic then ok, err = pcall(_vic) end
  if final then
    local okh, e2 = pcall(bfw.hall_offer)
    if not okh then log_err(e2) end
  end
  if not ok then error(err, 0) end
end

-- ===================================================================
-- «Штаб → Чертог героев»
-- ===================================================================
local function hero_img(h)
  local t = h.type and wesnoth.unit_types[tostring(h.type)]
  local img = t and t.__cfg and t.__cfg.image
  if img and tostring(img) ~= "" then return tostring(img) .. "~RC(magenta>red)~SCALE_INTO(48,48)" end
  return "units/unknown-unit.png~SCALE_INTO(48,48)"
end
local function g(h, m, f) return h.gender == "female" and f or m end

local function hero_text(h, run)
  local lines = {}
  local name = esc(h.name or "?")
  lines[#lines + 1] = "<b>" .. name .. "</b>"
  if tostring(h.type_name or "") ~= "" and tostring(h.type_name) ~= tostring(h.name) then
    lines[#lines + 1] = esc(h.type_name) .. ", уровень " .. tostring(h.level or "?")
  else
    lines[#lines + 1] = "Уровень " .. tostring(h.level or "?")
  end
  if tostring(h.race_name or "") ~= "" then lines[#lines + 1] = "Народ: " .. esc(h.race_name) end
  if h.legend_name and tostring(h.legend_name) ~= "" then lines[#lines + 1] = "★ Легенда армии: " .. esc(h.legend_name) end
  if h.leader then lines[#lines + 1] = "Вёл армию в бой." end
  if tostring(h.titles or "") ~= "" then lines[#lines + 1] = "Отличия: " .. esc(h.titles) end
  if (tonumber(h.kills) or 0) > 0 then lines[#lines + 1] = "Побед: " .. tostring(h.kills) end
  if tostring(h.deeds or "") ~= "" then
    lines[#lines + 1] = ""
    for l in tostring(h.deeds):gmatch("[^\n]+") do lines[#lines + 1] = "• " .. l end   -- already escaped chronicle text
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "<i>Поход №" .. tostring(run.order) .. ": " .. esc(run.cname ~= "" and run.cname or (run.campaign or "?"))
    .. ((run.date and run.date ~= "") and (", " .. esc(run.date)) or "") .. ". " .. g(h, "Вписан", "Вписана") .. " в Чертог.</i>"
  return table.concat(lines, "\n")
end

function bfw.hall_page()
  local runs = bfw.hall_runs()
  local list = {}
  for _, r in ipairs(runs) do
    for _, h in ipairs(r.heroes) do list[#list + 1] = { h = h, r = r } end
  end
  local test = bfw.hall_ns() ~= NS_DEFAULT
  local cap = "Чертог героев" .. (test and " (тест)" or "")
  if #list == 0 then
    wesnoth.wml_actions.message { speaker = "narrator", image = "items/altar.png", caption = cap,
      message = "Чертог пока пуст.\nПосле победы в последнем бою кампании сюда можно вписать до трёх героев армии. Они останутся здесь навсегда, во всех кампаниях." }
    return
  end
  for _ = 1, 200 do   -- a runaway auto-answer (tests) must not loop forever
    local opts = {}
    for i = 1, math.min(#list, 90) do
      local x = list[i]
      opts[#opts + 1] = { image = hero_img(x.h), label = esc(short(x.h.name, 24))
        .. (x.h.legend_name and " ★" or "") .. " · ур. " .. tostring(x.h.level or "?") .. " · №" .. x.r.order }
    end
    opts[#opts + 1] = { label = "Назад" }
    local msg = "Героев: " .. #list .. ", походов: " .. #runs .. ". Нажмите на героя, чтобы прочитать о нём.\n"
    for i = 1, math.min(#runs, 6) do
      local r = runs[i]
      msg = msg .. "\n№" .. r.order .. " — " .. esc(r.cname ~= "" and r.cname or (r.campaign or "?"))
    end
    if #runs > 6 then msg = msg .. "\n…" end
    local i = gui.get_user_choice({ speaker = "narrator", image = "items/altar.png", caption = cap, message = msg }, opts)
    local x = i and list[i]
    if not x or i > 90 then return end
    wesnoth.wml_actions.message { speaker = "narrator", image = hero_img(x.h):gsub("~SCALE_INTO%(48,48%)", ""),
      caption = cap, message = hero_text(x.h, x.r) }
  end
end

-- ===================================================================
-- for the Штаб window (lua/bfw_hq.lua): hero card data, and «new in the Hall» (the «Штаб ●» marker)
-- ===================================================================
local function hero_portrait(h)
  local t = h.type and wesnoth.unit_types[tostring(h.type)]
  local c = t and t.__cfg
  local p = c and c.profile and tostring(c.profile) or ""
  if h.gender == "female" and c then
    local f = wml.get_child(c, "female")
    if f and f.profile and tostring(f.profile) ~= "" then p = tostring(f.profile) end
  end
  if p ~= "" and not p:find("unit_image", 1, true) then return (p:gsub("~RIGHT%(%)", "")) end
  local img = c and c.image and tostring(c.image) or ""
  if img ~= "" then return img .. "~RC(magenta>red)" end
  return "units/unknown-unit.png"
end
bfw.hall_view = { text = hero_text, portrait = hero_portrait, ns_test = function() return bfw.hall_ns() ~= NS_DEFAULT end }

-- the number of runs ever enrolled (the Hall's own counter) and the number the player has seen (a second global
-- variable in the same namespace): more runs than seen = new heroes since the player last opened the Чертог
local SEEN = "hall_seen"
function bfw.hall_n()
  return tonumber(bfw.hall_read().n) or 0
end
function bfw.hall_seen()
  local ok = pcall(wesnoth.wml_actions.get_global_variable, { namespace = bfw.hall_ns(), from_global = SEEN, to_local = TMP, side = 1 })
  local v = ok and tonumber(wml.variables[TMP]) or 0
  wml.variables[TMP] = nil
  return v or 0
end
function bfw.hall_mark_seen(n)
  if (tonumber(n) or 0) <= bfw.hall_seen() then return end
  wml.variables[TMP] = tonumber(n)
  local ok, err = pcall(wesnoth.wml_actions.set_global_variable,
    { namespace = bfw.hall_ns(), from_local = TMP, to_global = SEEN, side = 1, immediate = true })
  wml.variables[TMP] = nil
  if not ok then log_err(err) end
end
local _pre = bfw.on_prestart
function bfw.on_prestart()
  if _pre then _pre() end
  -- r12 save protection: the mod version this campaign started with and the one now running (BFW_VERSION, generated
  -- in bfw_xlink.lua; the same string as _info.cfg); a later migration can compare them
  if BFW_VERSION then
    if wml.variables.bfw_mod_version_first == nil then
      wml.variables.bfw_mod_version_first = wml.variables.bfw_mod_version or BFW_VERSION
    end
    wml.variables.bfw_mod_version = BFW_VERSION
  end
  if bfw.hq_mark and player_side(1) then
    local ok, new = pcall(function() return bfw.hall_n() > bfw.hall_seen() end)
    if ok then bfw.hq_mark("hall", new) end
  end
end

-- ===================================================================
-- content C1: light memory between campaigns (road events, trophies, relics). Global variable "memory" in the same
-- namespace: { key = run key of the writer, road / trophy / relic = this run's id lists, prev_* = the run before }.
-- Read once per run into wml.variables.bfw_meta_last (no global read in every prestart); written at every won battle.
-- ===================================================================
local MVAR, MTMP = "memory", "bfw_meta_tmp"
local MEM_KINDS = { road = "bfw_dec_used", trophy = "bfw_trophies", relic = "bfw_relics_taken" }
local function mem_read()
  local ok, err = pcall(wesnoth.wml_actions.get_global_variable,
    { namespace = bfw.hall_ns(), from_global = MVAR, to_local = MTMP, side = 1 })
  local m = ok and wml.variables[MTMP] or nil
  wml.variables[MTMP] = nil
  if not ok then log_err(err) end
  return type(m) == "table" and m or {}
end
-- the previous campaign's list of a kind ("" when none)
function bfw.meta_last(kind)
  local c = wml.variables.bfw_meta_last
  if not c then
    local m = mem_read()
    local key = bfw.hall_key()
    local src = (m.key == key) and "prev_" or ""
    c = { key = key }
    for k in pairs(MEM_KINDS) do c[k] = tostring(m[src .. k] or "") end
    wml.variables.bfw_meta_last = c
  end
  return tostring(c[kind] or "")
end
function bfw.meta_note()
  if not player_side(1) then return end
  if not (bfw.hall_is_final and bfw.hall_is_final()) then return end   -- the campaign's last battle only
  local m = mem_read()
  local key = bfw.hall_key()
  local new = { key = key }
  for k, var in pairs(MEM_KINDS) do
    new[k] = tostring(wml.variables[var] or "")
    if m.key == key then new["prev_" .. k] = m["prev_" .. k] or "" else new["prev_" .. k] = m[k] or "" end
  end
  wml.variables[MTMP] = new
  local ok, err = pcall(wesnoth.wml_actions.set_global_variable,
    { namespace = bfw.hall_ns(), from_local = MTMP, to_global = MVAR, side = 1, immediate = true })
  wml.variables[MTMP] = nil
  if not ok then log_err(err) end
end
-- prime the memory cache in prestart (synced, never inside an undoable move: relic finds read only the cache)
do
  local _preM = bfw.on_prestart
  function bfw.on_prestart()
    if _preM then _preM() end
    if player_side(1) and not wml.variables.bfw_meta_last then pcall(bfw.meta_last, "road") end
  end
end

-- ===================================================================
-- r12: help memory between campaigns. The help topics a player has seen (campaign variables bfw_hint_* = true, set by
-- bfw.hint_note and the layers' hint_once) live in global variable "help" of the same namespace (",id,id,"), so
-- «Штаб → Справка» keeps them and their notes do not come again in the next campaign. Per-campaign stays per campaign:
-- bfw_hint_told (the campaign's first big note), bfw_hint_unread (● marks of this campaign).
-- Read once per campaign at prestart (synced); written at a won battle when something new was seen.
-- ===================================================================
local HVAR, HTMP = "help", "bfw_help_tmp"
local HELP_SKIP = { bfw_hint_told = true, bfw_hint_unread = true }
local function help_read()
  local ok, err = pcall(wesnoth.wml_actions.get_global_variable,
    { namespace = bfw.hall_ns(), from_global = HVAR, to_local = HTMP, side = 1 })
  local v = ok and wml.variables[HTMP] or nil
  wml.variables[HTMP] = nil
  if not ok then log_err(err) end
  return type(v) == "string" and v or ","
end
local function seen_now()
  local out = {}
  local okv, all = pcall(function() return wml.all_variables end)
  if not okv or type(all) ~= "table" then return out end
  for k, v in pairs(all) do
    if type(k) == "string" and k:sub(1, 9) == "bfw_hint_" and not HELP_SKIP[k] and (v == true or v == "yes") then out[#out + 1] = k end
  end
  table.sort(out)
  return out
end
function bfw.help_meta_load()
  if not player_side(1) or wml.variables.bfw_help_meta then return end
  local g = help_read()
  wml.variables.bfw_help_meta = g
  for id in g:gmatch("[^,]+") do
    if id:sub(1, 9) == "bfw_hint_" and not HELP_SKIP[id] and not wml.variables[id] then wml.variables[id] = true end
  end
end
function bfw.help_meta_save()
  if not player_side(1) then return end
  local g = tostring(wml.variables.bfw_help_meta or ",")
  local add = false
  for _, id in ipairs(seen_now()) do
    if not g:find("," .. id .. ",", 1, true) then g = g .. id .. "," add = true end
  end
  if not add then return end
  local cur = help_read()   -- another campaign may have added topics meanwhile
  for id in cur:gmatch("[^,]+") do if not g:find("," .. id .. ",", 1, true) then g = g .. id .. "," end end
  wml.variables[HTMP] = g
  local ok, err = pcall(wesnoth.wml_actions.set_global_variable,
    { namespace = bfw.hall_ns(), from_local = HTMP, to_global = HVAR, side = 1, immediate = true })
  wml.variables[HTMP] = nil
  if not ok then log_err(err) return end
  wml.variables.bfw_help_meta = g
end
do
  local _preH = bfw.on_prestart
  function bfw.on_prestart()
    if _preH then _preH() end
    local ok, err = pcall(bfw.help_meta_load)
    if not ok then log_err(err) end
  end
  local _vicH = bfw.on_victory
  function bfw.on_victory()
    local ok, err = true, nil
    if _vicH then ok, err = pcall(_vicH) end
    local okh, e2 = pcall(bfw.help_meta_save)
    if not okh then log_err(e2) end
    if not ok then error(err, 0) end
  end
end
