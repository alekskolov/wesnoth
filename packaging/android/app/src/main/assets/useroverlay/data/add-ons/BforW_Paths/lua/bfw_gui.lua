-- BforW gui2 base (UI redesign, /tmp/ui/UI_REDESIGN.md §3–5): widget definitions of the mod (big buttons, cards,
-- rail tabs, labels in fixed sizes, fixed-size icons), the palette, the icon table and small WML builders.
-- Display only: nothing here changes the game. Windows are local to the player (gui.show_dialog inside
-- wesnoth.sync.evaluate_single, see bfw.gear / bfw.hq); only their one action is synced.
-- Definitions are registered lazily (first window of this Lua kernel) with gui.add_widget_definition; a missing or
-- refused definition falls back to the engine's "default" one (gui2 does that by itself), and a window that fails to
-- show falls back to the old [message] path of its caller.
if not bfw then return end
local T = wml.tag
local G = {}
bfw.gui = G

-- ===================================================================
-- palette (§5.1) and sizes (§5.2, logical px on the phone: canvas 1560×720)
-- ===================================================================
local P = {
  bg = "27, 23, 18, 255", card = "37, 31, 24, 255", sel = "58, 48, 32, 255", border = "92, 76, 48, 255",
  gold = "232, 192, 96, 255", text = "236, 227, 207, 255", note = "156, 146, 126, 255", dim = "95, 87, 71, 255",
  up = "112, 208, 112, 255", down = "255, 107, 91, 255", cobalt = "79, 127, 216, 255", legend = "255, 240, 192, 255",
  link = "142, 200, 255, 255", red = "200, 80, 64, 255", green = "112, 208, 112, 255", primary = "74, 60, 28, 255",
  barbg = "20, 17, 13, 255", hp = "80, 176, 80, 255", xp = "190, 170, 255, 255", mp = "232, 208, 128, 255",
}
-- the same colours as Pango hex (markup inside labels)
G.C = { gold = "#e8c060", text = "#ece3cf", note = "#9c927e", dim = "#5f5747", up = "#70d070", down = "#ff6b5b",
  relic = "#f0c040", cobalt = "#4f7fd8", indigo = "#7b6cf0", teal = "#3fb8a8", legend = "#fff0c0", link = "#8ec8ff",
  steel = "#d07a50", cunning = "#3fb8a8", spirit = "#4f7fd8", red = "#ff8070" }
G.P = P
-- every size of the mod's windows in one place: a correction after the phone screenshots is one line here
G.SIZES = {
  margin = 12,          -- window distance from the screen edge
  btn = 64,             -- big button height (≥ 64)
  square = 64,          -- ◀ ▶ ✕
  row = 56,             -- list row (≥ 52)
  card_w = 330,         -- «Боец» card width (two per row)
  icon = 64, icon_rail = 48, icon_menu = 48, icon_small = 40,
  portrait = 260,       -- «Боец» portrait
  details_w = 400,      -- details panel width («Боец», Совет, Справка, Чертог)
  rail_w = 200,         -- Штаб rail width
  list_w = 300,         -- Летопись / Справка list width
  hero = 150, hero_big = 230,
  bar_w = 150, bar_h = 18,
  font = { h1 = 30, h2 = 20, title = 22, body = 22, note = 18, button = 22, square = 34 },
}
local S = G.SIZES

-- ===================================================================
-- icons: ONE table of paths. Codex bforw-ui-01 section A (misc/bfw/ui/icons, 128 px sources shown at 64 lpx = 128 px
-- on the phone, pixel for pixel; the fixed-size image definitions scale them). A later redraw = a new file name here.
-- ===================================================================
local UI = "misc/bfw/ui/icons/"
G.ICONS = {
  boec = UI .. "boec.png", hq = UI .. "hq.png", order = UI .. "order.png",
  council = UI .. "tab_council.png", orders = UI .. "tab_orders.png", chronicle = UI .. "tab_chronicle.png", hall = UI .. "tab_hall.png",
  help = UI .. "tab_help.png", challenge = UI .. "tab_challenge.png", errors = UI .. "tab_errors.png", saga = UI .. "tab_chronicle.png",
  order_banner = UI .. "doc_banner.png", order_miracle = UI .. "doc_miracle.png", order_reserves = UI .. "doc_reserves.png",
  medal = UI .. "slot_medal.png", road = UI .. "chron_road.png", lesson = UI .. "slot_lesson.png",
  relic = UI .. "slot_relic.png", trophy = UI .. "slot_trophy.png", title = UI .. "slot_title.png",
  scar = UI .. "slot_scar.png", gift = UI .. "slot_gift.png", past = UI .. "slot_past.png",
  mastery = UI .. "slot_mastery.png", bond = UI .. "slot_bond.png", mark = UI .. "slot_mark.png",
  armor = UI .. "slot_armor.png", weapon = UI .. "slot_weapon.png", potion = UI .. "slot_potion.png",
  artifact = UI .. "slot_artifact.png", magic = UI .. "slot_magic.png", talents = UI .. "slot_aptitude.png",
  hidden = UI .. "slot_hidden.png", legend = UI .. "slot_legend.png",
  unknown = "units/unknown-unit.png",
}
for _, k in ipairs({ "hp", "xp", "mp", "lvl", "res_blade", "res_pierce", "res_impact", "res_fire", "res_cold", "res_arcane" }) do
  G.ICONS["stat_" .. k] = UI .. "stat_" .. k .. ".png"
end
for _, k in ipairs({ "finish", "onslaught", "reserves", "scouts", "paths", "defectors", "laststand", "memory", "miracle",
    "retribution", "falsecamp", "banner", "unity" }) do G.ICONS["doc_" .. k] = UI .. "doc_" .. k .. ".png" end
-- the old 40 px item icons (misc/bfw/icons/<name>.png: relic_*, trophy_*, medal_*, bond, oath, …) have 128 px redraws
-- of the same name (A4): windows show those, crisp; the old files stay for [message] images and objects
local HD = {}
for _, n in ipairs({ "relic_bone", "relic_bow", "relic_branch", "relic_dusk", "relic_fang", "relic_flame", "relic_flask",
    "relic_hammer", "relic_orb", "relic_ring", "relic_spear", "relic_staff", "relic_stone", "relic_torch", "relic_windcharm",
    "relic_wraith", "trophy_amulet", "trophy_armor", "trophy_blade", "trophy_cloak", "trophy_horn", "medal_eye", "medal_iron",
    "medal_valor", "medal_wind", "bond", "oath", "gift", "background", "lesson", "mark", "champion", "nemesis", "rescap",
    "title", "heirloom", "awakened" }) do HD[n] = true end
-- content C1 (lua/bfw_more_data.lua): relics II, trophies II with own art, medals II
if BFW_MORE then
  for _, list in ipairs({ BFW_MORE.relics or {}, BFW_MORE.trophies or {} }) do
    for _, r in ipairs(list) do if not r.noart and r.icon then HD[r.icon] = true end end
  end
  for _, m in ipairs(BFW_MORE.medals or {}) do HD[(m.id:gsub("^bfw_", ""))] = true end
end
function G.hd(path)
  if not path then return nil end
  local n, rest = tostring(path):match("^misc/bfw/icons/([%w_]+)%.png(.*)$")
  if n and HD[n] then
    rest = rest:gsub("misc/bfw/icons/awakened%.png~SCALE%(18,18%),22,0", UI .. "awakened.png~SCALE(48,48),80,0")
    return UI .. n .. ".png" .. rest
  end
  return path
end
function G.icon(key) return G.ICONS[key] or key end
-- the picture of a [message] popup (relic, trophy, …): [message] draws its image at natural size, so the old 40 px
-- item icon was a speck at the bottom of the portrait area. The 128 px redraw, shown at 160 lpx; other images as given
G.POPUP_IMG = 160
function bfw.popup_image(path, id)
  -- by the thing's id first (relics keep a core items/ picture as image=; their own art is misc/bfw/icons/<id>.png)
  local own = id and tostring(id):match("^bfw_((%a+)_[%w_]+)$")
  if own then
    local p = "misc/bfw/icons/" .. own .. ".png"
    local hd = G.hd(p)
    if hd ~= p then return hd .. "~SCALE(" .. G.POPUP_IMG .. "," .. G.POPUP_IMG .. ")" end
  end
  if not path or path == "" then return path end
  local hd = G.hd(path)
  if hd ~= path then return hd .. "~SCALE(" .. G.POPUP_IMG .. "," .. G.POPUP_IMG .. ")" end
  return path
end

-- ===================================================================
-- widget definitions (raw WML: no core macros; formulas written out)
-- ===================================================================
local function rrect(fill, border, thick, r, inset)
  inset = inset or 0
  return T.round_rectangle { x = inset, y = inset, w = "(width - " .. (2 * inset) .. ")", h = "(height - " .. (2 * inset) .. ")",
    corner_radius = r or 8, border_thickness = thick or 1, border_color = border, fill_color = fill }
end
-- centred text (buttons): the whole width with centre alignment. A box of w = text_width squeezed the glyphs: the
-- engine measures the label before the bold style is applied and blits the wider bold texture into it (real screenshots:
-- condensed ~14 px button labels, ✕ drawn as a thin X)
local function text_shape(size, bold, color, centred)
  return T.text { x = 0,
    y = centred and "(max((height - text_height) / 2, 0))" or 0,
    w = "(width)", h = "(text_height)", maximum_width = "(width)",
    font_size = size, font_style = bold and "bold" or "", color = color,
    text = "(text)", text_markup = "(text_markup)", text_alignment = centred and "center" or "(text_alignment)" }
end

local function label_def(size, bold, color)
  return { id = "x", description = "BforW label",
    T.resolution { min_width = 0, min_height = 0, default_width = 0, default_height = 0, max_width = 0, max_height = 0,
      text_font_size = size, text_font_style = bold and "bold" or "", link_color = "142, 200, 255",
      T.state_enabled { T.draw { text_shape(size, bold, color) } },
      T.state_disabled { T.draw { text_shape(size, bold, P.dim) } } } }
end

local function button_def(h, minw, size, fill, border, tcolor, pressed, focus_border)
  local function st(f, b, c, t) return T.draw { rrect(f, b, t or 2, 8), text_shape(size, true, c, true) } end
  return { id = "x", description = "BforW button",
    T.resolution { min_width = minw, min_height = h, default_width = minw, default_height = h, max_width = 0, max_height = h,
      text_extra_width = 36, text_extra_height = 12, text_font_size = size, text_font_style = "bold",
      T.state_enabled { st(fill, border, tcolor) },
      T.state_disabled { st(P.bg, P.dim, P.dim, 1) },
      T.state_pressed { st(pressed, P.gold, tcolor) },
      T.state_focused { st(fill, focus_border, tcolor) } } }
end

-- toggle_panel: [state] unselected (enabled/disabled/focused), [state] selected
local function toggle_panel_def(fill, border, sfill, sborder, minh, thick)
  local function d(f, b, t) return T.draw { rrect(f, b, t, 8) } end
  thick = thick or 1
  return { id = "x", description = "BforW card",
    T.resolution { min_width = 20, min_height = minh or 20, default_width = 0, default_height = 0, max_width = 0, max_height = 0,
      T.state { T.enabled { d(fill, border, thick) }, T.disabled { d(P.bg, P.dim, 1) }, T.focused { d(fill, border, thick) } },
      T.state { T.enabled { d(sfill, sborder, 2) }, T.disabled { d(P.bg, P.dim, 1) }, T.focused { d(sfill, sborder, 2) } } } }
end

local function panel_def(fill, border, thick, r)
  return { id = "x", description = "BforW panel",
    T.resolution { T.background { T.draw { rrect(fill, border, thick or 1, r or 8) } }, T.foreground { T.draw {} } } }
end

local function image_def(n)
  return { id = "x", description = "BforW fixed image " .. n,
    T.resolution { min_width = n, min_height = n, default_width = n, default_height = n, max_width = n, max_height = n,
      T.state_enabled { T.draw { T.image { x = 0, y = 0, w = "(width)", h = "(height)", name = "(text)", resize_mode = "scale" } } } } }
end

-- vq2 П3: portraits keep their proportions (8 core portraits are not square: Saurian Skirmisher 400×496, Dragonguard
-- 467×400 …): fitted into the square, centred, standing on the bottom edge (like the 0082 portrait frames)
local function portrait_def(n)
  local W = "(if(image_original_width * height > image_original_height * width, width, image_original_width * height / image_original_height))"
  local H = "(if(image_original_width * height > image_original_height * width, image_original_height * width / image_original_width, height))"
  return { id = "x", description = "BforW portrait " .. n,
    T.resolution { min_width = n, min_height = n, default_width = n, default_height = n, max_width = n, max_height = n,
      T.state_enabled { T.draw { T.image { x = "((width - image_width) / 2)", y = "(height - image_height)", w = W, h = H,
        name = "(text)", resize_mode = "scale" } } } } }
end
G.portrait_def = portrait_def

local DEFS
local function defs()
  if DEFS then return DEFS end
  local F = S.font
  DEFS = {
    { "label", "bfw_h1", label_def(F.h1, true, P.gold) },
    { "label", "bfw_h2", label_def(F.h2, true, P.gold) },
    { "label", "bfw_title", label_def(F.title, true, P.text) },
    { "label", "bfw_body", label_def(F.body, false, P.text) },
    { "label", "bfw_note", label_def(F.note, false, P.note) },
    { "button", "bfw_big", button_def(S.btn, 120, F.button, P.card, P.border, P.text, P.sel, P.gold) },
    { "button", "bfw_primary", button_def(S.btn, 120, F.button, P.primary, P.gold, P.gold, P.sel, P.legend) },
    { "button", "bfw_square", button_def(S.square, S.square, F.square, P.card, P.border, P.text, P.sel, P.gold) },
    { "toggle_panel", "bfw_card", toggle_panel_def(P.card, P.border, P.sel, P.gold, 52) },
    { "toggle_panel", "bfw_card_gold", toggle_panel_def("52, 44, 26, 255", P.gold, "74, 62, 34, 255", P.legend, 52, 2) },
    { "toggle_panel", "bfw_card_green", toggle_panel_def(P.card, P.green, P.sel, P.gold, 52, 2) },
    { "toggle_panel", "bfw_card_dim", toggle_panel_def(P.bg, P.dim, P.sel, P.gold, 52) },
    { "toggle_panel", "bfw_card_cobalt", toggle_panel_def(P.card, P.cobalt, P.sel, P.gold, 52, 2) },
    { "toggle_panel", "bfw_tab", toggle_panel_def(P.card, P.border, P.sel, P.gold, S.btn) },
    { "toggle_panel", "bfw_row", toggle_panel_def(P.bg, P.bg, P.sel, P.gold, S.row) },
    { "toggle_panel", "bfw_chip", toggle_panel_def(P.bg, P.border, P.sel, P.gold, 40) },
    { "panel", "bfw_bg", panel_def(P.bg, P.border, 2, 6) },
    { "panel", "bfw_box", panel_def(P.card, P.border, 1, 8) },
    { "panel", "bfw_chip_gold", panel_def(P.bg, P.gold, 2, 16) },
    { "panel", "bfw_chip_red", panel_def(P.bg, P.red, 2, 16) },
    { "panel", "bfw_frame", panel_def(P.card, P.border, 3, 6) },
    { "panel", "bfw_frame_vet", panel_def(P.card, P.cobalt, 3, 6) },
    { "panel", "bfw_frame_legend", panel_def(P.card, P.legend, 3, 6) },
    { "image", "bfw_icon64", image_def(S.icon) },
    { "image", "bfw_icon48", image_def(S.icon_rail) },
    { "image", "bfw_icon40", image_def(S.icon_small) },
    { "image", "bfw_portrait", portrait_def(S.portrait) },
    { "image", "bfw_hero", portrait_def(S.hero) },
    { "image", "bfw_hero_big", portrait_def(S.hero_big) },
  }
  return DEFS
end
G.defs = defs

-- registered once per Lua kernel (the engine keeps definitions per kernel); returns the number registered now
local done = false
G.registered = {}
function G.register()
  if done then return 0 end
  done = true
  local n = 0
  if not (gui and gui.add_widget_definition) then return 0 end
  for _, d in ipairs(defs()) do
    local cfg = d[3]
    cfg.id = d[2]
    local ok, err = pcall(gui.add_widget_definition, d[1], d[2], cfg)
    if ok then
      G.registered[d[1] .. "/" .. d[2]] = true
      n = n + 1
    else
      pcall(wesnoth.log, "warning", "BforW gui: definition " .. d[1] .. "/" .. d[2] .. ": " .. tostring(err), true)
    end
  end
  return n
end

-- ===================================================================
-- builders
-- ===================================================================
-- markup helpers
function G.esc(x) return (tostring(x or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
function G.col(c, s) return "<span color='" .. (G.C[c] or c) .. "'>" .. s .. "</span>" end
function G.b(s) return "<b>" .. s .. "</b>" end
-- keep game markup (WesMart names use <span>), but never let a stray & or < break Pango
function G.mk(s)
  s = tostring(s or "")
  s = s:gsub("&(#?%w*;?)", function(e) if e:match("^#?%w+;$") then return "&" .. e end return "&amp;" .. e end)
  s = s:gsub("<(/?)(%a?)", function(sl, a) if a ~= "" then return "<" .. sl .. a end return "&lt;" .. sl end)
  -- a phone never shows <small>/size='small' text well (§1): drop it
  s = s:gsub("<small>", ""):gsub("</small>", ""):gsub(" size='small'", ""):gsub(' size="small"', "")
  return s
end
-- plain text cut to n characters (… marks the cut; the full text is in the details panel)
function G.cut(s, n)
  s = tostring(s or ""):gsub("<[^>]*>", ""):gsub("%s+", " ")
  local l = utf8.len(s)
  if l and l > n then s = s:sub(1, utf8.offset(s, n) - 1) .. "…" end
  return s
end

-- a column: o = { grow (grow_factor), h (horizontal_grow), v (vertical_grow), align ("left"/"center"/...), valign, border, b }
local function column(w, o)
  o = o or {}
  local c = { border = o.border or "all", border_size = o.b or 0, grow_factor = o.grow or 0 }
  if o.h then c.horizontal_grow = true else c.horizontal_alignment = o.align or "left" end
  if o.v then c.vertical_grow = true else c.vertical_alignment = o.valign or "center" end
  c[1] = w
  return T.column(c)
end
G.column = column
-- a widget or { w = widget, o = column options }
local function cell(x)
  if type(x) == "table" and x.w then return column(x.w, x.o) end
  return column(x)
end
function G.hbox(items, rowgrow)
  local r = { grow_factor = rowgrow or 0 }
  for _, x in ipairs(items) do r[#r + 1] = cell(x) end
  return T.grid { T.row(r) }
end
function G.vbox(items)
  local g = {}
  for _, x in ipairs(items) do
    local gf = (type(x) == "table" and x.w and x.rgrow) or 0
    g[#g + 1] = T.row { grow_factor = gf, cell(x) }
  end
  return T.grid(g)
end
function G.label(id, text, def, o)
  o = o or {}
  return T.label { id = id, definition = def or "bfw_body", use_markup = true, label = text or "", wrap = o.wrap,
    characters_per_line = o.cpl, text_alignment = o.align }
end
function G.btn(id, text, def) return T.button { id = id, definition = def or "bfw_big", label = text } end
function G.image(id, img, def) return T.image { id = id, definition = def or "bfw_icon64", label = img or "" } end
function G.spacer(w, h) return T.spacer { width = w and tostring(w) or nil, height = h and tostring(h) or nil } end
function G.panel(def, inner) return T.panel { definition = def or "bfw_box", inner } end
-- a fixed-size box (size_lock): w / h are formulas or numbers
function G.lock(w, h, inner) return T.size_lock { width = tostring(w), height = tostring(h), T.widget { inner } } end
function G.scroll(id, inner, o)
  o = o or {}
  return T.scrollbar_panel { id = id, definition = "default", vertical_scrollbar_mode = o.v or "auto",
    horizontal_scrollbar_mode = o.hmode or "never",
    T.definition { T.row { T.column { horizontal_grow = true, vertical_alignment = "top", inner } } } }
end
-- a non-tappable chip (Слава 12, Сила врага 3/8, ◆ отличия 1/3)
function G.chip(id, text, def)
  return G.panel(def or "bfw_chip_gold", T.grid { T.row { column(G.label(id, text, "bfw_h2"), { border = "left,right,top,bottom", b = 8 }) } })
end
-- a tappable card: icon (optional), title, optional second line
function G.card(id, icon, title, sub, def, o)
  o = o or {}
  local inner = {}
  if icon then inner[#inner + 1] = { w = G.image(id .. "_img", icon, o.icondef or "bfw_icon64"), o = { b = 6 } } end
  local lines = { { w = G.label(id .. "_t", title, o.titledef or "bfw_title"), o = { border = "left,right,top", b = 6 } } }
  if sub then lines[#lines + 1] = { w = G.label(id .. "_s", sub, "bfw_note", { wrap = o.wrap, cpl = o.cpl }), o = { border = "left,right,bottom", b = 6 } } end
  inner[#inner + 1] = { w = G.vbox(lines), o = { grow = 1, h = true } }
  return T.toggle_panel { id = id, definition = def or "bfw_card", G.hbox(inner) }
end
-- a horizontal bar (drawing: no Lua property needed, drawn from the WML)
function G.bar(pct, color, w, h)
  w, h = w or S.bar_w, h or S.bar_h
  pct = math.max(0, math.min(100, math.floor(pct or 0)))
  return T.drawing { definition = "default", width = tostring(w), height = tostring(h), T.draw {
    T.round_rectangle { x = 0, y = 0, w = "(width)", h = "(height)", corner_radius = 4, border_thickness = 1, border_color = P.border, fill_color = P.barbg },
    T.rectangle { x = 2, y = 2, w = "(max(0, (width - 4) * " .. pct .. " / 100))", h = "(height - 4)", fill_color = color } } }
end
-- a fixed-size window (no jumps when a tab or the fighter changes): screen minus the margin
function G.window(grid)
  local m = S.margin
  return {
    definition = "default", automatic_placement = false,
    x = "(" .. m .. ")", y = "(" .. m .. ")", width = "(screen_width - " .. (2 * m) .. ")", height = "(screen_height - " .. (2 * m) .. ")",
    T.helptip { id = "tooltip_large" }, T.tooltip { id = "tooltip_large" },
    T.grid { T.row { grow_factor = 1, T.column { horizontal_grow = true, vertical_grow = true, G.panel("bfw_bg", grid) } } },
  }
end

-- ===================================================================
-- handlers and tests: every tap goes through G.on, so a test can fire it (G.TEST, engine + mock)
-- ===================================================================
-- ctx: per window { h = { [id] = fn }, dlg = dialog }
function G.on(ctx, id, fn)
  local k = ctx.kind[id]
  if not k then error("bfw gui: no widget " .. tostring(id), 2) end
  ctx.h[id] = fn
  local w = ctx.dlg[id]
  if k == "button" then w.on_button_click = fn else w.on_modified = fn end
end
function G.tap(ctx, id)
  local fn = ctx.h[id]
  if not fn then error("bfw gui: nothing to tap: " .. tostring(id), 2) end
  local w = ctx.dlg[id]
  if w and (ctx.kind[id] == "toggle_panel") then pcall(function() w.selected = true end) end
  fn()
end
-- the widget type of every id in a window WML (G.on needs it: buttons click, panels modify)
local function kinds(w, out)
  out = out or {}
  for i = 1, #w do
    local t = w[i]
    if type(t) == "table" and type(t[1]) == "string" and type(t[2]) == "table" and t[1] ~= "tooltip" and t[1] ~= "helptip" then
      if t[2].id then out[t[2].id] = t[1] end
      kinds(t[2], out)
    end
  end
  return out
end
G.kinds = kinds

local SENTINEL = "bfw_gui_test_close"
-- show a window: preshow(dialog, ctx) builds the handlers; returns ok, err. With G.TEST set (tests: the headless
-- engine cannot show a window), the real window is still built from the WML and the preshow runs on its real
-- widgets; then G.TEST(ctx) taps through it and the window is dropped before it would be shown.
function G.show(wml_, preshow, postshow)
  G.register()
  local ctx = { h = {}, kind = kinds(wml_) }
  G.last_ctx = ctx   -- the mock engine's dialog stub taps through it
  local function pre(d)
    -- every widget looked up once, now: the window finds widgets of a stacked_widget's hidden layers only before the
    -- first layer switch (afterwards `d.id` logs "invalid property"); handlers use these references
    local proxy = {}
    for id in pairs(ctx.kind) do
      local ok, w = pcall(function() return d[id] end)
      if ok and w then proxy[id] = w end
    end
    setmetatable(proxy, { __index = d })
    ctx.win, ctx.dlg = d, proxy
    preshow(proxy, ctx)
    if G.TEST then
      G.TEST(ctx)
      error(SENTINEL, 0)
    end
  end
  local ok, err = pcall(gui.show_dialog, wml_, pre, postshow and function(d) postshow(d, ctx) end or nil)
  if not ok and tostring(err):find(SENTINEL, 1, true) then return true end
  return ok, err
end
function G.close(ctx)
  if G.TEST then return end   -- never shown
  gui.widget.close(ctx.win)
end

-- the window failed: an error line (tests fail on it) and the caller's old [message] path
function G.failed(what, err)
  pcall(wesnoth.log, "error", "BforW «" .. what .. "» dialog: " .. tostring(err), true)
end
