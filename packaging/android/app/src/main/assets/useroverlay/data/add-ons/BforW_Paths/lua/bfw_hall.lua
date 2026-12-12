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
local function type_name(u)
  if bfw.class_name then return bfw.class_name(u) end
  local t = wesnoth.unit_types[u.type]
  return tostring(t and t.name or u.type)
end
local function uname_raw(u)
  if u.name and tostring(u.name) ~= "" then return tostring(u.name) end
  return type_name(u)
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
-- vq2 Ч5: the hero's name as a whole word of a chronicle line («Мир» is not «Мирон» / «Миру»): the bytes around
-- the match are not a letter, digit, «_» or a UTF-8 byte (Cyrillic letters are multi-byte; «—», ««», «»» are
-- punctuation but multi-byte too: those are allowed explicitly)
local PUNCT_MB = { ["«"] = true, ["»"] = true, ["—"] = true, ["–"] = true, ["…"] = true, ["„"] = true, ["“"] = true,
  ["”"] = true, ["\u{A0}"] = true, ["’"] = true }
local function edge_ok(l, i, before)
  if before then
    if i < 1 then return true end
    local c = l:sub(i, i)
    if c:byte() < 128 then return not c:match("[%w_]") end
    local j = i   -- start of the multi-byte character ending at i
    while j > 1 and l:byte(j) >= 128 and l:byte(j) < 192 do j = j - 1 end
    return PUNCT_MB[l:sub(j, i)] or false
  end
  if i > #l then return true end
  local c = l:sub(i, i)
  if c:byte() < 128 then return not c:match("[%w_]") end
  local b = c:byte()
  local n = b >= 240 and 4 or (b >= 224 and 3 or 2)
  return PUNCT_MB[l:sub(i, i + n - 1)] or false
end
function bfw.hall_names_in(line, needle)
  if not needle or needle == "" then return false end
  local from = 1
  while true do
    local a, b = line:find(needle, from, true)
    if not a then return false end
    if edge_ok(line, a - 1, true) and edge_ok(line, b + 1, false) then return true end
    from = a + 1
  end
end
-- chronicle lines that name the hero (only for a real name: a type name would match strangers), newest last
local function deeds(u)
  if not (u.name and tostring(u.name) ~= "") then return {} end
  local needle = esc(u.name)
  local lines = {}
  local function scan(text)
    for l in tostring(text or ""):gmatch("[^\n]+") do
      if bfw.hall_names_in(l, needle) then lines[#lines + 1] = short((l:gsub("^%s*•%s*", "")), 140) end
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
  local vet = tostring(u.variation or "") == (BFW_VET_ID or "bfw_vetlook") or nil
  return {
    look = vet and "vet" or nil,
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

-- ===================================================================
-- the pick window (gui2, lua/bfw_gui.lua; BforW backlog «окно выбора героев»): a tile per candidate (portrait, name,
-- class, level, ✓ when marked), the tapped one's details (big portrait, class, level, legend, kills, masteries, relic,
-- trophy, order, titles) with «Вписать» / «Убрать», and «Записать (n)» / «Не записывать». The first three are marked
-- at the start, as in the list. Shown locally inside wesnoth.sync.evaluate_single: only the marked candidates'
-- numbers are synced (the candidate list is built synced before). No window (mock MSG_ONLY, a headless engine that
-- never runs the preshow, a layout failure): the [message] list above. Back/Escape reopens the window (the final
-- victory is the only chance to enrol), at most 3 times, then nobody is written.
-- ===================================================================
local PK_COLS = 5
local function cand_portrait(u)
  local p = ""
  pcall(function() p = tostring(u.portrait or "") end)
  if p ~= "" and not p:find("unit_image", 1, true) then return (p:gsub("~RIGHT%(%)", "")) end
  local img = u.__cfg and u.__cfg.image
  if img and tostring(img) ~= "" then return tostring(img) .. "~RC(magenta>red)" end
  return "units/unknown-unit.png"
end
-- the details of a candidate (Pango markup): head (class, level, kills, people), body (legend, masteries, relic, …)
local function cand_details(u, G)
  local C = G.C
  local v = u.variables
  local L = {}
  local function add(s) L[#L + 1] = s end
  local function names(list, n)
    -- the name only (an unnamed AMLA shows the first line of its description: «Путь силы: +15% …» -> «Путь силы»)
    local o, cnt = {}, {}
    for _, it in ipairs(list or {}) do
      local nm = G.cut((tostring(it.name):gsub("<[^>]*>", ""):match("^%s*([^:]+)") or it.name), 32)
      if not cnt[nm] then o[#o + 1] = nm cnt[nm] = 0 end
      cnt[nm] = cnt[nm] + (it.count or 1)
    end
    local out = {}
    for i = 1, math.min(#o, n or 6) do out[i] = esc(o[i]) .. (cnt[o[i]] > 1 and (" ×" .. cnt[o[i]]) or "") end
    if #o > (n or 6) then out[#out + 1] = "…" end
    return table.concat(out, ", ")
  end
  local k = tonumber(v.bfw_kills) or 0
  local head = esc(type_name(u)) .. ", ур.\u{A0}" .. u.level .. "\n" .. G.col("note", "Побед: " .. k
    .. (tostring(u.race or "") ~= "" and (" · " .. esc(race_name(u.race))) or ""))
  local ln = legend_name(u)
  if ln then add(G.col("legend", "★ Легенда армии: " .. esc(ln))) end
  if u.canrecruit then add("Ведёт армию в бой.") end
  local okd, slots = false, nil
  if bfw.doll_items then okd, slots = pcall(bfw.doll_items, u) end
  if okd and type(slots) == "table" then
    local rows = { { "mastery", "Мастерство" }, { "relic", "Реликвия" }, { "trophy", "Трофей" }, { "medal", "Орден" },
      { "title", "Титул" }, { "lesson", "Выучка" } }
    for _, r in ipairs(rows) do
      local t = names(slots[r[1]])
      if t ~= "" then add(G.col("gold", r[2] .. ":") .. " " .. t) end
    end
  else
    local tl = titles(u)
    if #tl > 0 then add(G.col("gold", "Отличия:") .. " " .. esc(table.concat(tl, ", "))) end
  end
  local dl = deeds(u)
  if #dl > 0 then
    add("")
    for _, l in ipairs(dl) do add(G.col("note", "• " .. l)) end   -- chronicle text is already escaped
  end
  if #L == 0 then L[1] = G.col("note", "Ни мастерства, ни реликвий пока нет.") end
  return head, table.concat(L, "\n")
end

function bfw.hall_pick_wml(cands, G)
  local S = G.SIZES
  local tiles = {}
  for i, u in ipairs(cands) do
    local legend = u.variables.bfw_legend ~= nil
    local nm = u.name and tostring(u.name) ~= "" and tostring(u.name) or type_name(u)
    tiles[#tiles + 1] = T.toggle_panel { id = "pk_" .. i, definition = legend and "bfw_card_gold" or "bfw_card", G.vbox {
      { w = G.image(nil, cand_portrait(u), "bfw_hero"), o = { align = "center", b = 6 } },
      { w = G.label(nil, "<b>" .. G.col("gold", esc(G.cut(nm, 13))) .. "</b>", "bfw_body"), o = { border = "left,right", b = 8 } },
      { w = G.label(nil, esc(G.cut(type_name(u), 18)), "bfw_note"), o = { border = "left,right", b = 8 } },
      { w = G.label("pk_" .. i .. "_s", "ур. " .. u.level .. (legend and " ★" or ""), "bfw_title"), o = { border = "left,right,bottom", b = 8 } } } }
  end
  local rows = {}
  for i = 1, #tiles, PK_COLS do
    local r = {}
    for j = i, i + PK_COLS - 1 do r[#r + 1] = G.column(tiles[j] or G.spacer(), { b = 3, valign = "top" }) end
    rows[#rows + 1] = T.row(r)
  end
  local head = G.hbox {
    { w = G.image(nil, G.icon("hall"), "bfw_icon64"), o = { b = 6 } },
    { w = G.vbox { { w = G.label(nil, "Чертог героев", "bfw_h1"), o = { border = "left,right", b = 6 } },
      { w = G.label(nil, "Поход окончен. Кого из героев навсегда запомнит Чертог? Отметьте до трёх: нажмите на героя, затем «Вписать» или «Убрать».",
        "bfw_note", { wrap = true }), o = { h = true, border = "left,right", b = 6 } } }, o = { h = true, grow = 1 } },
    { w = G.chip("pk_count", "0 из " .. MAX_PICK), o = { b = 6 } } }
  local details = G.panel("bfw_frame_vet", G.vbox {
    { w = G.hbox {
      { w = G.image("pk_img", cand_portrait(cands[1]), "bfw_hero"), o = { b = 8, valign = "top" } },
      { w = G.vbox {
        { w = G.label("pk_name", " ", "bfw_h2", { wrap = true }), o = { h = true, border = "right,top", b = 8 } },
        { w = G.label("pk_head", " ", "bfw_body", { wrap = true }), o = { h = true, border = "right,top", b = 8 } } }, o = { h = true, grow = 1, valign = "top" } } },
      o = { h = true } },
    { w = T.scroll_label { id = "pk_text", definition = "default", use_markup = true, wrap = true,
        vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = " " }, o = { h = true, v = true, b = 10 }, rgrow = 1 },
    { w = G.btn("pk_mark", "✓ Вписать"), o = { h = true, b = 8 } },
    { w = G.spacer(S.details_w - 16, 1) } })
  local body = G.hbox {
    { w = G.scroll("pk_scroll", T.grid(rows)), o = { h = true, v = true, grow = 1 } },
    -- fixed width (size_lock, height from the row, as «Боец»): the text never widens it, the tiles never jump
    { w = G.lock(S.details_w, 0, details), o = { v = true, border = "left", b = 8 } } }
  local foot = G.hbox {
    { w = G.btn("pk_skip", "Не записывать"), o = { b = 4 } },
    { w = G.spacer(), o = { grow = 1, h = true } },
    { w = G.btn("pk_write", "Записать", "bfw_primary"), o = { b = 4 } } }
  local w = G.window(G.vbox {
    { w = head, o = { h = true, b = 4 } },
    { w = body, o = { h = true, v = true, b = 4 }, rgrow = 1 },
    { w = foot, o = { h = true, b = 4 } } })
  return w
end

-- preshow: res.marks = { [i] = true }, res.order = { i, ... }, res.act = "write" / "skip"
function bfw.hall_pick_preshow(dialog, ctx, cands, res, G)
  res.shown = true
  local cur
  local function refresh()
    local n = #res.order
    dialog.pk_count.marked_up_text = n .. " из " .. MAX_PICK
    dialog.pk_write.label = n > 0 and ("Записать (" .. n .. ")") or "Записать"
    dialog.pk_write.enabled = n > 0
    for i, u in ipairs(cands) do
      dialog["pk_" .. i .. "_s"].marked_up_text = (res.marks[i] and G.col("up", "✓ ") or "") .. "ур. " .. u.level
        .. (u.variables.bfw_legend and " ★" or "")
    end
    if cur then
      local m = res.marks[cur]
      dialog.pk_mark.label = m and "✕ Убрать" or (n >= MAX_PICK and "Уже трое" or "✓ Вписать")
      dialog.pk_mark.enabled = m or n < MAX_PICK
    end
  end
  local function show(i)
    cur = i
    for j = 1, #cands do dialog["pk_" .. j].selected = (j == i) end
    local u = cands[i]
    dialog.pk_img.label = cand_portrait(u)
    dialog.pk_name.marked_up_text = "<b>" .. esc(uname_raw(u)) .. "</b>"
    local head, body = cand_details(u, G)
    dialog.pk_head.marked_up_text = head
    dialog.pk_text.marked_up_text = body
    refresh()
  end
  for i = 1, #cands do G.on(ctx, "pk_" .. i, function() show(i) end) end
  G.on(ctx, "pk_mark", function()
    if not cur then return end
    if res.marks[cur] then
      res.marks[cur] = nil
      for k = #res.order, 1, -1 do if res.order[k] == cur then table.remove(res.order, k) end end
    elseif #res.order < MAX_PICK then
      res.marks[cur] = true
      res.order[#res.order + 1] = cur
    end
    refresh()
  end)
  G.on(ctx, "pk_write", function() if #res.order > 0 then res.act = "write" G.close(ctx) end end)
  G.on(ctx, "pk_skip", function() res.act = "skip" G.close(ctx) end)
  show(1)
end

-- the window; returns the chosen units, {} (skip), or nil = no window (the caller takes the [message] list)
local function pick_window(cands)
  local G = bfw.gui
  if not (G and G.show) or G.MSG_ONLY or not (gui and gui.show_dialog) then return nil end
  local marks, order = {}, {}
  for i = 1, math.min(MAX_PICK, #cands) do marks[i] = true order[#order + 1] = i end
  for _ = 1, 3 do
    local res = wesnoth.sync.evaluate_single(function()
      local r = { marks = {}, order = {} }
      for i in pairs(marks) do r.marks[i] = true end
      for k, i in ipairs(order) do r.order[k] = i end
      local ok, err = G.show(bfw.hall_pick_wml(cands, G), function(dialog, ctx) bfw.hall_pick_preshow(dialog, ctx, cands, r, G) end)
      if not ok then
        G.failed("Чертог героев", err)
        return { act = "fallback" }
      end
      if not r.shown then return { act = "fallback" } end   -- a headless engine returns without building the window
      local l = {}
      for _, i in ipairs(r.order) do l[#l + 1] = tostring(i) end
      return { act = r.act or "none", picks = table.concat(l, ",") }
    end)
    res = res or { act = "none" }
    if res.act == "fallback" then return nil end
    if res.act == "skip" then return {} end
    -- keep what was marked for a reopened window
    marks, order = {}, {}
    for x in tostring(res.picks or ""):gmatch("%d+") do
      local i = tonumber(x)
      if cands[i] and not marks[i] and #order < MAX_PICK then marks[i] = true order[#order + 1] = i end
    end
    if res.act == "write" then
      local out = {}
      for _, i in ipairs(order) do out[#out + 1] = cands[i] end
      return out
    end
  end
  return {}
end
bfw.hall_pick_window = pick_window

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
    chosen = pick_window(cands)
    if chosen == nil then chosen = pick_dialog(cands) end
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
      message = "Теперь в Чертоге героев: " .. table.concat(names, ", ")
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
-- the class name of a record: a woman's old record (before patch 0092) holds the base (male) name: her own one then
function bfw.hall_tname(h)
  local tn = tostring(h.type_name or "")
  if h.gender == "female" and h.type and bfw.class_name then
    local t = wesnoth.unit_types[tostring(h.type)]
    if t and (tn == "" or tn == tostring(t.name)) then return bfw.class_name(tostring(h.type), "female") end
  end
  return tn
end

local function hero_text(h, run)
  local lines = {}
  local name = esc(h.name or "?")
  lines[#lines + 1] = "<b>" .. name .. "</b>"
  local tn = bfw.hall_tname(h)
  if tn ~= "" and tn ~= tostring(h.name) then
    lines[#lines + 1] = esc(tn) .. ", уровень " .. tostring(h.level or "?")
  else
    lines[#lines + 1] = "Уровень " .. tostring(h.level or "?")
  end
  if tostring(h.race_name or "") ~= "" then lines[#lines + 1] = "Народ: " .. esc(h.race_name) end
  if h.legend_name and tostring(h.legend_name) ~= "" then lines[#lines + 1] = "★ Легенда армии: " .. esc(h.legend_name) end
  if h.leader then lines[#lines + 1] = g(h, "Вёл", "Вела") .. " армию в бой." end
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
  local PER, page = 30, 1   -- vq2 Ч2: pages instead of the old cap of 90 heroes
  local npages = math.max(1, math.ceil(#list / PER))
  for _ = 1, 200 do   -- a runaway auto-answer (tests) must not loop forever
    local opts, idx = {}, {}
    local first = (page - 1) * PER + 1
    for i = first, math.min(#list, page * PER) do
      local x = list[i]
      opts[#opts + 1] = { image = hero_img(x.h), label = esc(short(x.h.name, 24))
        .. (x.h.legend_name and " ★" or "") .. " · ур. " .. tostring(x.h.level or "?") .. " · №" .. x.r.order }
      idx[#opts] = i
    end
    if page > 1 then opts[#opts + 1] = { label = "◀ Новее" } idx[#opts] = "newer" end
    if page < npages then opts[#opts + 1] = { label = "Раньше ▶ (стр. " .. (page + 1) .. " из " .. npages .. ")" } idx[#opts] = "older" end
    opts[#opts + 1] = { label = "Назад" }
    local msg = "Героев: " .. #list .. ", походов: " .. #runs .. ". Нажмите на героя, чтобы прочитать о нём.\n"
    for i = 1, math.min(#runs, 6) do
      local r = runs[i]
      msg = msg .. "\n№" .. r.order .. " — " .. esc(r.cname ~= "" and r.cname or (r.campaign or "?"))
    end
    if #runs > 6 then msg = msg .. "\n…" end
    local i = gui.get_user_choice({ speaker = "narrator", image = "items/altar.png", caption = cap, message = msg }, opts)
    local pick = i and idx[i]
    if pick == "newer" then page = page - 1
    elseif pick == "older" then page = page + 1
    elseif not pick then return
    else
    local x = list[pick]
    wesnoth.wml_actions.message { speaker = "narrator", image = hero_img(x.h):gsub("~SCALE_INTO%(48,48%)", ""),
      caption = cap, message = hero_text(x.h, x.r) }
    end
  end
end

-- ===================================================================
-- for the Штаб window (lua/bfw_hq.lua): hero card data, and «new in the Hall» (the «Штаб ●» marker)
-- ===================================================================
local function hero_portrait(h)
  -- vq2 П1: a hero enrolled in the veteran look keeps it (only the veteran portrait of the record's gender)
  local v = h.look == "vet" and BFW_VET and BFW_VET[tostring(h.type or "")]
  if v then
    local vp
    if h.gender == "female" then vp = v.f and v.fp else vp = v.m and v.mp end
    if vp and vp ~= "" then return vp end
  end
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
