-- bfw_look.lua: how events and fighters LOOK (no rules here; loaded last, after bfw_hall.lua)
--   bfw.say(text, color)     one line at the top of the map for an important event (wesnoth.interface.add_overlay_text,
--                            4 s + 0.8 s fade, larger font; a new line replaces the previous one). Never errors: no
--                            display (headless runs, replays being skipped) = no line.
--   bfw.moment(u, kind)      a one-shot Codex effect on the unit's hex (MOMENTS: mastery, title, legend, awaken,
--                            veteran, luck, glow); kind names are the single place to swap art (redraws drop in here).
--   veteran look             a level-3 fighter (r12: no mastery needed any more) whose type has veteran art for
--                            its gender (BFW_VET, gen.py vet_variation) wears the [variation] variation_id=bfw_vetlook:
--                            unit:transform(type, variation) -- no events, HP/XP/moves/states kept by the engine
--                            (advance_to's stats_storage_resetter), traits/objects/AMLAs re-applied. A type change
--                            to a type without the variation (legend ascension) drops it (unit_type::get_variation).
--   relic ring               a unit carrying a relic object (id bfw_relic_*) gets an object bfw_look_ring with
--                            [effect] apply_to=new_animation: copies of its effective standing/idle anims (type ->
--                            [female] -> [variation], merged like the engine's config::merge_with) plus a gold ring
--                            frame UNDER the sprite (frame layer 15: above the ellipse back half, below the body at
--                            40) at the feet (BFW_FOOT), base_score +100 so the copies win. Halos cannot do this:
--                            they are drawn after (over) everything. Rebuilt when type/gender/variation change.
--   bfw.look_sync(u, show)   both of the above for one unit; called at post advance, after relic objects change
--                            (add_modification/remove_modifications wrappers below), legend ascension, recall,
--                            prestart and side-1 turn starts (old saves, transforms done elsewhere).
local T = wml.tag
local VET_ID = BFW_VET_ID or "bfw_vetlook"
local VET = BFW_VET or {}
local FOOT = BFW_FOOT or {}
local RING_ID = "bfw_look_ring"
local RING_LAYER = 15

local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function uname(u)
  if bfw_uname then return bfw_uname(u) end
  if u.name and tostring(u.name) ~= "" then return esc(u.name) end
  local t = wesnoth.unit_types[u.type]
  return esc(t and t.name or u.type)
end
local function skipping()
  local ok, s = pcall(function() return wesnoth.interface.is_skipping_messages() end)
  return ok and s
end
-- headless runs (--nogui unit tests, simulations) have no game display to draw on: BFW_NO_DISPLAY (set by the
-- test harness) or a failing call just means no line / no effect
local function has_display()
  -- rawget: the engine's strict globals make a plain read of an unset BFW_NO_DISPLAY an error, and inside the
  -- callers' pcall that error meant «no display» in every real game (no event line, no moment effect: found with the
  -- screenshot pipeline, 11.12.2026)
  return not rawget(_G, "BFW_NO_DISPLAY") and wesnoth.interface ~= nil and wesnoth.interface.add_overlay_text ~= nil
end

-- ===================================================================
-- 1. the event line
-- ===================================================================
local say_handle, say_last, say_at, say_color
local function now_ms()
  local ok, t = pcall(function() return wesnoth.ms_since_init() end)
  return ok and t or nil
end
-- add = true: a second fact of the same moment (e.g. «задатки» right after the veteran line) joins the line still on
-- screen as a second row instead of replacing it. Returns true when a line was drawn (the caller may then skip a
-- floating label over the unit)
function bfw.say(text, color, add)
  if not text or text == "" then return false end
  local drawn = false
  pcall(function()
    if skipping() or not has_display() then return end
    local t = now_ms()
    if add and say_handle and say_last and t and say_at and t - say_at < 3500 then
      text = say_last .. "\n" .. tostring(text)
      color = say_color
    end
    -- remove(0): the old line goes at once (remove() faded it for 800 ms under the new one)
    if say_handle then pcall(function() say_handle:remove(0) end) say_handle = nil end
    say_handle = wesnoth.interface.add_overlay_text(tostring(text), {
      duration = 4000, fade_time = 800, size = 20, color = color or "#ffd700",
      halign = "center", valign = "top", location = { 0, 56 },
      bgcolor = "#000000", bgalpha = 150, border = 6, max_width = "80%" })
    say_last, say_at, say_color = tostring(text), t, color or "#ffd700"
    drawn = true   -- vq3 В10: only after the line was really added (a failing call keeps the caller's fallback)
  end)
  return drawn
end

-- the help note (bfw.hint_note): its own line under the event line, so a moment's line and the note never replace
-- each other and nothing is drawn over the unit. Returns true when it was drawn (no display: the caller's fallback)
-- vq3 В9: a second hint within 5 s joins the one on screen («● Новое в справке: A, B · Штаб → Справка»; the way to
-- the help stays if any of them had it) instead of covering it; the old line is removed at once (remove(0))
local hint_handle, hint_at, hint_titles, hint_first
local function plural_topics(n)
  local m10, m100 = n % 10, n % 100
  if m10 >= 2 and m10 <= 4 and (m100 < 12 or m100 > 14) then return n .. " новые темы" end
  return n .. " новых тем"
end
function bfw.hint_text(titles, first)
  local what = #titles >= 3 and plural_topics(#titles) or table.concat(titles, ", ")
  if first then return "● Новое в справке: " .. what .. "  ·  Штаб → Справка" end
  return "● В справке: " .. what
end
function bfw.hint_line(text, opts)
  if not text or text == "" then return false end
  local okd, disp = pcall(has_display)   -- strict globals: BFW_NO_DISPLAY may be undeclared (pcall, as bfw.say)
  if not (okd and disp) then return false end
  if skipping() then return true end
  local t = now_ms()
  if opts and opts.title then
    if hint_handle and hint_titles and t and hint_at and t - hint_at < 5000 then
      hint_titles[#hint_titles + 1] = tostring(opts.title)
      hint_first = hint_first or opts.first or false
    else
      hint_titles, hint_first = { tostring(opts.title) }, opts.first or false
    end
    text = bfw.hint_text(hint_titles, hint_first)
  else
    hint_titles, hint_first = nil, nil
  end
  local ok = pcall(function()
    if hint_handle then pcall(function() hint_handle:remove(0) end) hint_handle = nil end
    hint_at = t
    hint_handle = wesnoth.interface.add_overlay_text(tostring(text), {
      duration = 5000, fade_time = 800, size = 20, color = "#a0d0ff",
      halign = "center", valign = "top", location = { 0, 104 },
      bgcolor = "#000000", bgalpha = 150, border = 6, max_width = "80%" })
  end)
  return ok
end

-- ===================================================================
-- 2. one-shot effects (Codex bforw-vfx-01 sys-*, bforw-vfx-02/02b moments)
-- ===================================================================
-- canvas / feet anchor (y px in the canvas) / frames / ms; "large" for big units (ring size 96+)
local MOMENT_ART = {
  mastery = { "halo/bforw/moments/mastery/mastery", 9, "80,90,95,100,115,115,115,115,120", 120, 90, large = "mastery-large" },
  title = { "halo/bforw/moments/title-trophy/title-trophy", 9, "80,90,95,100,115,115,115,115,120", 120, 90, large = "title-trophy-large" },
  legend = { "halo/bforw/moments/legend-ascension/legend-ascension", 9, "80,90,95,100,115,115,115,115,120", 120, 90, large = "legend-ascension-large" },
  awaken = { "halo/bforw/moments/hidden-awakening/hidden-awakening", 9, "80,90,95,100,115,115,115,115,120", 120, 90, large = "hidden-awakening-large" },
  veteran = { "halo/bforw/moments/veteran/veteran", 5, "175,165,180,205,220", 120, 90, large = "veteran-large" },
  luck = { "halo/bforw/sys/sys-luck", 5, "60,60,70,80,120", 72, 54 },
  glow = { "halo/bforw/sys/sys-glow", 5, "60,60,70,90,140", 72, 54 },
}
-- the effect each moment plays: change a name here to swap art (e.g. a later redraw)
bfw.MOMENTS = { mastery = "mastery", title = "title", trophy = "title", legend = "legend", awaken = "awaken",
  veteran = "veteran", luck = "luck", relic = "glow" }

-- feet offset + ring size of a type (BFW_FOOT, generated); types gen.py did not see (other add-ons) by category
local function foot(u)
  local f = FOOT[u.type]
  if f then return f[1], f[2] end
  local race, mt = tostring(u.race or ""), tostring(wesnoth.unit_types[u.type] and wesnoth.unit_types[u.type].__cfg.movement_type or "")
  if race == "drake" or u.type:find("Wyvern") or u.type == "Roc" then return 24, 144 end
  if mt == "mounted" or mt == "largefoot" or race == "ogre" or race == "troll" or race == "gryphon" then return 24, 96 end
  return 20, 72
end
bfw.look_foot = foot

-- halo string of a moment for unit u: the item halo sits on the hex centre, the art's feet anchor is moved onto the
-- unit's feet by padding the opposite edge without cutting off artwork
function bfw.moment_halo(u, kind)
  local a = MOMENT_ART[bfw.MOMENTS[kind] or kind]
  if not a then return nil, 0 end
  local dy, size = foot(u)
  local path, c, ay = a[1], a[4], a[5]
  if a.large and size >= 96 then
    path = "halo/bforw/moments/" .. a.large .. "/" .. a.large
    c, ay = 144, 108
  end
  local s = math.max(-24, math.min(24, dy - (ay - c // 2)))
  local crop = ""
  if s ~= 0 then
    crop = string.format("~CROP(0,%d,%d,%d)", -2 * math.max(s, 0), c, c + 2 * math.abs(s))
  end
  local total = 0
  for d in a[3]:gmatch("%d+") do total = total + tonumber(d) end
  return string.format("%s-[1~%d].png%s:[%s]", path, a[2], crop, a[3]), total
end

-- moment sounds (gap analysis #8): ONE table, the sound of every moment. Codex bforw-sfx-moments-01 (levels set by
-- the coordinator: peaks ≈ −10.5 dBFS, road / chronicle ≈ −14 as they are frequent) in sounds/bforw/moments/: two
-- variants as a comma list (the engine picks one). council / banner / reserves / legend: the mod's own sounds
-- (no stock fanfare-short any more). A sound of this add-on that is missing: silence.
local MS = "bforw/moments/moment-"
local function pair(n) return MS .. n .. "-1.ogg," .. MS .. n .. "-2.ogg" end
bfw.MOMENT_SFX = {
  veteran = pair("veteran"), mastery = pair("mastery"), luck = pair("luck"), trophy = pair("trophy"),
  title = pair("title"), relic = pair("relic"), relic_awake = pair("relic-awake"), awaken = pair("hidden"),
  road = pair("road"), chronicle = pair("chronicle"), saga = "bfw/saga.ogg",
  legend = "bfw/legend.ogg", council = "bfw/council.ogg", banner = "bfw/banner.ogg",
  reserves = "bfw/reserves.ogg",
}
local SFX_HAVE = {}
local function mod_sound(p)
  if SFX_HAVE[p] == nil then
    local ok, have = pcall(function() return filesystem.have_file("~add-ons/BforW_Paths/sounds/" .. p) end)
    SFX_HAVE[p] = (ok and have) and true or false
  end
  return SFX_HAVE[p]
end
-- what a moment plays (nil: silence): the table entry, if its first file of this add-on is present
function bfw.moment_sfx_file(name)
  local p = bfw.MOMENT_SFX[name]
  if not p then return nil end
  local first = p:match("^[^,]+")
  if (first:sub(1, 4) == "bfw/" or first:sub(1, 6) == "bforw/") and not mod_sound(first) then return nil end
  return p
end
function bfw.moment_sfx(name)
  if skipping() then return end
  local p = bfw.moment_sfx_file(name)
  if p then pcall(wesnoth.audio.play, p) end
end

local moment_n = 0
-- Inside an advancement (post advance: the engine fires it between the levelout and the levelin animation) the unit
-- is hidden while its moment plays: the fighter dissolves (levelout), the moment flares on its hex, the new fighter
-- fades in (levelin). Otherwise the new unit popped in at full colour for the moment's second and then faded in
-- again, and after a mastery pick (an AMLA: the engine clones the unit with its finished levelout animation) it
-- flickered white the whole time.
local adv_depth = 0
function bfw.moment(u, kind, x, y)
  local hid = nil
  pcall(function()
    if not u or (u.valid ~= "map" and not x) or skipping() then return end
    bfw.moment_sfx(kind)
    if not has_display() then return end
    local h, ms = bfw.moment_halo(u, kind)
    if not h then return end
    x, y = x or u.x, y or u.y
    moment_n = moment_n + 1
    local name = "bfw_moment_" .. moment_n
    if adv_depth > 0 and u.valid == "map" and not u.hidden then
      u.hidden = true   -- unit::set_hidden invalidates nothing: redraw, or the cached map keeps drawing it
      hid = u
      pcall(wesnoth.wml_actions.redraw, {})
    end
    wesnoth.wml_actions.item { x = x, y = y, halo = h, name = name }
    wesnoth.interface.delay(ms)
    wesnoth.interface.remove_item(x, y, name)
  end)
  if hid then pcall(function() if hid.valid then hid.hidden = false wesnoth.wml_actions.redraw {} end end) end
end

-- ===================================================================
-- 3. veteran look
-- ===================================================================
local function modifications(u)
  return wml.get_child(u.__cfg, "modifications") or {}
end

local function picks(u, mods)
  if bfw.asc_picks then
    local ok, n = pcall(bfw.asc_picks, u, mods)
    if ok then return n end
  end
  local n = 0
  for _ in wml.child_range(mods or modifications(u), "advancement") do n = n + 1 end
  return n
end

function bfw.vet_art(u)
  local v = VET[u.type]
  if not v then return false end
  if u.gender == "female" then return v.f == true end
  return v.m == true
end

-- r12 (user decision): the look comes with level 3 itself, no mastery needed (was: level 3 + at least one mastery)
function bfw.vet_wanted(u)
  return u.level >= 3 and bfw.vet_art(u)
end

-- the unit config without the variation: the engine rebuilds it from type + modifications (as on load)
local function drop_variation(u)
  local cfg = u.__cfg
  cfg.variation = ""
  -- the veteran portrait is the variation's: a profile saved from it would stay as a custom one (unit::init)
  for _, k in ipairs({ "profile", "small_profile" }) do
    if cfg[k] and tostring(cfg[k]):find("+vet", 1, true) then cfg[k] = nil end
  end
  if u.valid == "map" then
    wesnoth.units.to_map(cfg, u.x, u.y)
  elseif u.valid == "recall" then
    wesnoth.units.erase(u)
    wesnoth.units.to_recall(cfg)
  end
end

-- ===================================================================
-- 4. relic ring
-- ===================================================================
local function deep(c)
  if type(c) ~= "table" then return c end
  local o = {}
  for k, v in pairs(c) do o[k] = deep(v) end
  return o
end
-- config::merge_with on Lua WML tables: attributes of b overwrite, children merged index-wise per tag, rest appended
local function merge(a, b)
  local o = deep(a)
  for k, v in pairs(b) do if type(k) == "string" then o[k] = v end end
  local seen, pos = {}, {}
  for i, c in ipairs(o) do
    local t = c[1]
    seen[t] = (seen[t] or 0) + 1
    pos[t] = pos[t] or {}
    pos[t][seen[t]] = i
  end
  local used = {}
  for _, c in ipairs(b) do
    local t = c[1]
    used[t] = (used[t] or 0) + 1
    local i = pos[t] and pos[t][used[t]]
    if i then
      if c[2].__remove then o[i] = false else o[i] = { t, merge(o[i][2], c[2]) } end
    else
      o[#o + 1] = { t, deep(c[2]) }
    end
  end
  local out = {}
  for k, v in pairs(o) do if type(k) == "string" then out[k] = v end end
  for _, c in ipairs(o) do if c then out[#out + 1] = c end end
  return out
end
bfw.look_merge = merge

-- the unit's effective type config (gender block, then variation), as unit_type builds it
function bfw.look_type_cfg(u)
  local ut = wesnoth.unit_types[u.type]
  if not ut then return nil end
  local cfg = ut.__cfg
  local g = wml.get_child(cfg, u.gender == "female" and "female" or "male")
  if g then cfg = merge(cfg, g) end
  local var = u.variation or ""
  if var ~= "" then
    for vc in wml.child_range(cfg, "variation") do
      if vc.variation_id == var then
        cfg = (vc.inherit == true or vc.inherit == "yes") and merge(cfg, vc) or vc
        break
      end
    end
  end
  return cfg
end

local function has_relic(u, mods)
  for o in wml.child_range(mods or modifications(u), "object") do
    if tostring(o.id or ""):sub(1, 10) == "bfw_relic_" then return true end
  end
  return false
end
bfw.look_has_relic = has_relic

local function ring_frame(u)
  local dy, size = foot(u)
  local img
  if size >= 144 then img = "misc/bfw/relic/halo-96-[1~4].png~SCALE(144,144):160"
  elseif size >= 96 then img = "misc/bfw/relic/halo-96-[1~4].png:160"
  else img = "misc/bfw/relic/halo-72-[1~4].png:160" end
  return { image = img, layer = RING_LAYER, y = dy, auto_vflip = false, auto_hflip = false, primary = false }
end

function bfw.ring_anims(u)
  local cfg = bfw.look_type_cfg(u)
  if not cfg then return nil end
  local rf = ring_frame(u)
  local eff = { apply_to = "new_animation" }
  local n = 0
  for _, tag in ipairs({ "standing_anim", "idle_anim" }) do
    for a in wml.child_range(cfg, tag) do
      local c = deep(a)
      c.base_score = (tonumber(c.base_score) or 0) + 100
      c.bfw_ring_start_time = tonumber(c.start_time) or 0
      c[#c + 1] = { "bfw_ring_frame", deep(rf) }
      eff[#eff + 1] = { tag, c }
      n = n + 1
    end
  end
  if n == 0 then
    -- a type without a standing anim: the body frame without image= shows the unit's own image
    eff[#eff + 1] = { "standing_anim", { start_time = 0, base_score = 100, bfw_ring_start_time = 0,
      { "frame", { duration = 640 } }, { "bfw_ring_frame", rf } } }
  end
  return eff
end

local function ring_sig(u)
  local dy, size = foot(u)
  return table.concat({ u.type, u.gender, tostring(u.variation or ""), dy, size }, "|")
end

local function has_ring(mods)
  for o in wml.child_range(mods, "object") do
    if o.id == RING_ID then return true end
  end
  return false
end

local busy = false
local _add_mod = wesnoth.units.add_modification
local _rm_mods = wesnoth.units.remove_modifications

local function ring_sync(u, mods)
  local want = has_relic(u, mods)
  local have = has_ring(mods)
  if want and have and u.variables.bfw_ring_sig == ring_sig(u) then return false end
  if not want and not have then return false end
  if have then _rm_mods(u, { id = RING_ID }, "object") end
  if want then
    local eff = bfw.ring_anims(u)
    if eff then
      _add_mod(u, "object", { id = RING_ID, silent = true, duration = "forever", take_only_once = false, T.effect(eff) })
      u.variables.bfw_ring_sig = ring_sig(u)
    end
  else
    u.variables.bfw_ring_sig = nil
  end
  return true
end

-- ===================================================================
-- 5. sync
-- ===================================================================
-- show: play the veteran moment + line when the look switches on now
-- Return false only for a completed check that changed nothing. Skipped or
-- failed checks return nil so that recall remains conservative about undo.
function bfw.look_sync(u, show)
  if busy or not u or not u.valid then return end
  busy = true
  local changed = false
  local ok, e = pcall(function()
    local want = bfw.vet_wanted(u)
    local has = (u.variation or "") == VET_ID
    if want and not has then
      -- the engine (unit::advance_to) applies a variation passed to transform from the base type, so a woman would
      -- get the base [variation] (the man's veteran art and portrait). A second transform to the type itself
      -- re-resolves gender, then the variation the unit now carries: her [female] [variation].
      changed = true
      wesnoth.units.transform(u, u.type, VET_ID)
      wesnoth.units.transform(u, u.type)
      if show then
        bfw.moment(u, "veteran")
        bfw.say(uname(u) .. " — ветеран", "#e8d8a0")
      end
    elseif has and not want and wesnoth.unit_types[u.type] and wesnoth.unit_types[u.type].variations then
      -- qualifies no more (only reachable by a type change into a type that has the look, which needs the rule)
      local id = u.id
      changed = true
      drop_variation(u)
      u = wesnoth.units.get(id) or wesnoth.units.find_on_recall { id = id }[1]
    end
    if u then
      -- Read after transforming. A changed ring can rebuild the unit and invalidate mods.
      local mods = modifications(u)
      if ring_sync(u, mods) then
        mods = nil
        changed = true
      end
      local n = picks(u, mods)
      if u.variables.bfw_look_picks ~= n then
        u.variables.bfw_look_picks = n
        changed = true
      end
    end
  end)
  busy = false
  if ok then return changed end
  if bfw.report then pcall(bfw.report, "look_sync: " .. tostring(e)) end
end

function bfw.look_sync_all()
  for _, u in ipairs(wesnoth.units.find_on_map {}) do bfw.look_sync(u) end
  for _, u in ipairs(wesnoth.units.find_on_recall {}) do bfw.look_sync(u) end
end

-- a relic object given or taken anywhere (finds, transfers, champions, heirs of the slot system, gear rebuilds)
wesnoth.units.add_modification = function(u, kind, cfg, ...)
  local r = _add_mod(u, kind, cfg, ...)
  if not busy and kind == "object" and type(cfg) == "table" and tostring(cfg.id or ""):sub(1, 10) == "bfw_relic_" then
    bfw.look_sync(u)
  end
  return r
end
wesnoth.units.remove_modifications = function(u, filter, kind, ...)
  local r = _rm_mods(u, filter, kind, ...)
  if not busy and type(filter) == "table" and tostring(filter.id or ""):sub(1, 10) == "bfw_relic_" then
    bfw.look_sync(u)
  end
  return r
end

-- advance (event bfw_lvl_advance, right before the engine builds the advanced unit): remember the type. The level-up
-- transformation (gen.py levelup_fx, Codex bforw-vfx-levelup-01) [levelin_anim] plays only if the type changed
-- ([filter] formula wml_vars.bfw_lvfrom != type), so an AMLA / mastery pick keeps the engine's plain fade.
function bfw.lvl_advance()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u then
    u.variables.bfw_lvfrom = u.type
    u.variables.advance_portrait = nil   -- the advancement window has been answered (bfw.adv_portrait)
  end
end

-- pre advance (event bfw_adv_portrait, priority -100: after every handler that adds options, incl. the hidden L3 of
-- bfw_hb_offer and the legend offer): the portrait each option will really wear, for the engine's advancement window.
-- Android fork, src/gui/dialogs/unit_advance.cpp: the window shows each option's own portrait (gender, custom
-- portrait); an option that would show its type's portrait takes [advance_portrait] type= image= from the unit's
-- variables instead. Here: the veteran portrait of a level-3 option the veteran look will switch on for
-- (bfw.vet_wanted after the level-up; a woman without her own veteran portrait keeps her normal one). Display only.
function bfw.adv_portrait()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  local list = {}
  for _, t in ipairs(u.advances_to) do
    local v, ut = VET[t], wesnoth.unit_types[t]
    if v and ut and ut.level >= 3 then
      local p
      if u.gender == "female" then p = v.f and v.fp else p = v.m and v.mp end
      if p and p ~= "" then list[#list + 1] = { type = t, image = p } end
    end
  end
  u.variables.advance_portrait = nil
  -- one [advance_portrait] child per option (a unit variable takes a WML table or a scalar, not an array: by index)
  for i, x in ipairs(list) do u.variables["advance_portrait[" .. (i - 1) .. "]"] = x end
end

-- post advance (level-up, mastery, hidden branch, «Задатки»): the moment for a mastery, then the look.
-- The picks count of the last sync is read BEFORE the earlier post-advance handlers run: one of them (bfw_legend.lua
-- bfw.on_post_advance -> bfw.asc_post, wrapped below) used to sync the look silently first, so neither the veteran
-- moment nor the mastery moment ever played (found with the screenshot pipeline, 11.12.2026: catalogue 14_veteran_moment).
local _post = bfw.on_post_advance
local function post_advance()
  local c = wesnoth.current.event_context
  local u0 = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local before = u0 and tonumber(u0.variables.bfw_look_picks)
  if _post then _post() end
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  local now = picks(u)
  if before and now > before and not u.variables.bfw_legend then bfw.moment(u, "mastery") end
  bfw.look_sync(u, true)
end
function bfw.on_post_advance()
  adv_depth = adv_depth + 1   -- every moment of this post advance (luck, legend, mastery, veteran) hides the unit
  local ok, e = pcall(post_advance)
  adv_depth = adv_depth - 1
  if not ok then error(e, 0) end
end

-- legend ascension changes the type (wesnoth.units.transform): the look follows the legend's own art, silently (the
-- legend has its own moment). Only when this call made the legend: asc_post runs on every post advance, and a silent
-- sync there swallowed the veteran / mastery moments of bfw.on_post_advance above.
local _asc = bfw.asc_post
if _asc then
  function bfw.asc_post(u)
    local was = u and u.valid and u.variables.bfw_legend
    _asc(u)
    if u and u.valid and not was and u.variables.bfw_legend then bfw.look_sync(u) end
  end
end

function bfw.look_prestart() bfw.look_sync_all() end
function bfw.look_recall()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  -- This is a separate recall handler. Other handlers and fog still veto undo.
  if u and bfw.look_sync(u) == false then bfw.undoable() end
end
function bfw.look_turn()
  for _, u in ipairs(wesnoth.units.find_on_map { side = wesnoth.current.side }) do bfw.look_sync(u) end
end
