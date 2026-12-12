-- BforW «Штаб»: one window with a rail of tabs (UI redesign §4.2, mock_04..08): Совет (the doctrine tree as a map),
-- Приказы (army orders as cards), Летопись (chronicle + Сага отряда), Чертог (Hall of Heroes), Справка (help tree +
-- page), Испытание (the enemy strength dial), and «Ошибки мода» only when there are errors.
-- The window is local to the player: everything is read before it opens (synced), the window returns one action
-- (buy a doctrine, give an order, a medal) plus read marks / the dial, and those are applied synced after it closes.
-- If the window cannot be shown, the old [message] menu (bfw.hq_fallback) runs instead.
if not (bfw and bfw.gui) then return end
local T = wml.tag
local G = bfw.gui
local S, C = G.SIZES, G.C
local esc, mk = G.esc, G.mk

local TABS = {
  { key = "council", cap = "Совет", icon = "council" },
  { key = "orders", cap = "Приказы", icon = "orders" },
  { key = "chronicle", cap = "Летопись", icon = "chronicle" },
  { key = "hall", cap = "Чертог", icon = "hall" },
  { key = "help", cap = "Справка", icon = "help" },
  { key = "challenge", cap = "Испытание", icon = "challenge" },
  { key = "errors", cap = "Ошибки мода", icon = "errors" },
}
local BRANCHES = { { "Сталь", "steel" }, { "Хитрость", "cunning" }, { "Дух", "spirit" } }
local NODE_DEF = { taken = "bfw_card_gold", ok = "bfw_card_green", poor = "bfw_card", closed = "bfw_card_dim" }
local NODE_MARK = { taken = "✓ ", ok = "→ ", poor = "", closed = "· " }
local ORDER_ICON = { banner = "order_banner", miracle = "order_miracle", reserves = "order_reserves" }
local LAST_TAB   -- the tab the player looked at last (this Lua kernel)
local HALL_PAGE = 1   -- vq2 Ч2: the Чертог page shown (set from the synced window result)
local HALL_PER = 24
local function unesc(s)
  return (tostring(s or ""):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&"))
end
-- the Hall entries of one page: first, last index and the number of pages
local function hall_span(D)
  local n = D.hall and #D.hall or 0
  local pages = math.max(1, math.ceil(n / HALL_PER))
  local p = math.max(1, math.min(D.hall_page or 1, pages))
  return (p - 1) * HALL_PER + 1, math.min(n, p * HALL_PER), pages, p
end

local function plural(n, one, few, many)
  local a, b = n % 10, n % 100
  if a == 1 and b ~= 11 then return one end
  if a >= 2 and a <= 4 and (b < 10 or b >= 20) then return few end
  return many
end

-- ===================================================================
-- everything the window shows, read synced before it opens
-- ===================================================================
function bfw.hq_data()
  local D = {}
  D.glory = tonumber(wml.variables.bfw_glory) or 0
  D.council = bfw.council_view and bfw.council_view() or { nodes = {}, glory = D.glory, total = 0 }
  D.orders = bfw.orders_view and bfw.orders_view() or {}
  D.challenge = bfw.challenge_view and bfw.challenge_view() or nil
  if D.challenge then
    -- patch 0089: «Со следующего боя» for each dial choice (the tier is clamped 0..8, TDG caps it, a survival battle
    -- halves it: the view is computed, not dial + 2), so a tap shows what the choice does before the window closes
    local keep = wml.variables.bfw_threat_dial
    for _, v in ipairs({ -2, 0, 2 }) do
      wml.variables.bfw_threat_dial = v
      local ok, cv = pcall(bfw.challenge_view)
      D.challenge["next_" .. (v < 0 and "m2" or (v > 0 and "p2" or "0"))] = ok and cv and cv.next_t or D.challenge.next_t
    end
    wml.variables.bfw_threat_dial = keep
  end
  D.chron, D.chron_old = {}, 0
  if bfw.chron_view then D.chron, D.chron_old = bfw.chron_view() end
  D.saga = bfw.saga_text and bfw.saga_text(false) or ""
  D.errs = tonumber(wml.variables.bfw_err_n) or 0
  D.err_text = (D.errs > 0 and bfw.err_text) and bfw.err_text() or ""
  D.medal_ok = bfw.medal_ok and bfw.medal_ok() or false
  D.new_chron = wml.variables.bfw_hq_new_chron and true or false
  D.new_hall = wml.variables.bfw_hq_new_hall and true or false
  -- the Hall (global variable: read here, in the synced part)
  D.hall, D.hall_n = nil, 0
  if bfw.hall_runs and bfw.hall_view then
    local ok, runs = pcall(bfw.hall_runs)
    D.hall = {}
    if ok then
      for _, r in ipairs(runs) do
        for _, h in ipairs(r.heroes) do D.hall[#D.hall + 1] = { h = h, r = r } end
      end
    end
    local okn, n = pcall(bfw.hall_n)
    D.hall_n = okn and n or 0
    D.hall_page = HALL_PAGE
  end
  -- the help: sections, their visible pages, unread
  D.help = {}
  local H = bfw.ui_help
  if H and H.pages then
    local un = H.unread()
    local start = H.START or ""
    if bfw.help_note then
      local ok, note = pcall(bfw.help_note)
      if ok and type(note) == "string" then start = start .. note end
    end
    D.help[1] = { title = "С чего начать", pages = { { title = "С чего начать", text = start, ids = {} } } }
    for i, sec in ipairs(H.SECTIONS) do
      local list = {}
      for _, pg in ipairs(H.pages(i)) do
        list[#list + 1] = { title = H.title(pg), text = H.text(pg), ids = pg.ids or {}, new = H.is_new(pg, un) }
      end
      if #list > 0 then D.help[#D.help + 1] = { title = sec.title, pages = list } end
    end
  end
  return D
end

-- ===================================================================
-- the window
-- ===================================================================
local function h2(text, note)
  local it = { { w = G.label(nil, text, "bfw_h2"), o = { border = "right", b = 12 } } }
  if note then it[#it + 1] = { w = G.label(nil, note, "bfw_note"), o = { grow = 1, align = "right" } } end
  return { w = G.hbox(it), o = { h = true, border = "top,bottom", b = 4 } }
end
local function row_panel(id, text, note, def)
  local it = { { w = G.label(id .. "_t", text, "bfw_body"), o = { grow = 1, align = "left", border = "left,top,bottom", b = 10 } } }
  if note then it[#it + 1] = { w = G.label(id .. "_n", note, "bfw_note"), o = { border = "left,right", b = 10 } } end
  return T.toggle_panel { id = id, definition = def or "bfw_row", G.hbox(it) }
end
local function details(prefix, buttons, w)
  local rows = {
    { w = G.label(prefix .. "_title", "<b>Нажмите на плашку</b>,\nчтобы увидеть подробности", "bfw_h2", { wrap = true, cpl = 26 }), o = { h = true, b = 8 } },
    { w = T.scroll_label { id = prefix .. "_text", definition = "default", use_markup = true, wrap = true,
        vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = " " }, o = { h = true, v = true, b = 8 }, rgrow = 1 } }
  for _, b in ipairs(buttons or {}) do rows[#rows + 1] = { w = G.btn(b[1], b[2], b[3]), o = { h = true, b = 5 } } end
  rows[#rows + 1] = { w = G.spacer((w or S.details_w) - 16, 1) }
  return G.panel("bfw_box", G.vbox(rows))
end

local function page_council(D)
  local cv = D.council
  local by = {}
  for _, n in ipairs(cv.nodes) do by[n.branch .. n.tier] = n end
  local function plate(n)
    if not n then return G.spacer() end
    local name = NODE_MARK[n.state] .. n.name
    local sub = n.state == "taken" and "взято" or (n.cost .. " славы")
    local tc = n.state == "ok" and C.up or (n.state == "taken" and C.gold or C.note)   -- vq2 С1: closed text in note #9c927e (dim was 2.5:1)
    return T.toggle_panel { id = "node_" .. n.id, definition = NODE_DEF[n.state], G.vbox {
      { w = G.label("node_" .. n.id .. "_t", n.state == "closed" and G.col("note", "<b>" .. name .. "</b>") or "<b>" .. name .. "</b>", "bfw_body"), o = { border = "left,right,top", b = 8 } },
      { w = G.label(nil, "<span color='" .. tc .. "'>" .. sub .. "</span>", "bfw_note"), o = { border = "left,right,bottom", b = 8 } } } }
  end
  local rows = { T.row((function()
    local r = {}
    for _, br in ipairs(BRANCHES) do
      r[#r + 1] = G.column(G.panel("bfw_box", G.hbox { { w = G.label(nil, G.col(br[2], "<b>" .. br[1] .. "</b>"), "bfw_body"), o = { grow = 1, align = "center", b = 6 } } }),
        { h = true, grow = 1, b = 3 })
    end
    return r
  end)()) }
  for tier = 1, 4 do
    local r = {}
    for _, br in ipairs(BRANCHES) do r[#r + 1] = G.column(plate(by[br[1] .. tier]), { h = true, grow = 1, b = 3 }) end
    rows[#rows + 1] = T.row(r)
  end
  local left = { { w = G.label(nil, "Доктрины действуют до конца кампании. Ветвь — по порядку 1 → 2 → 3 → 4.", "bfw_note"), o = { b = 4 } },
    { w = T.grid(rows), o = { h = true } } }
  for _, n in ipairs(cv.nodes) do
    if n.branch == "Общая" then left[#left + 1] = { w = plate(n), o = { h = true, b = 3 } } end
  end
  left[#left + 1] = { w = G.label(nil, "✓ взято   → можно взять   · закрыто", "bfw_note"), o = { b = 4 } }
  return G.hbox { { w = G.scroll("council_scroll", G.vbox(left)), o = { h = true, v = true, grow = 1 } },
    { w = details("c", { { "c_buy", "Принять", "bfw_primary" }, { "c_medal", "Наградить орденом · 5 славы", "bfw_big" },
      { "c_guide", "Как устроен совет?", "bfw_big" } }), o = { v = true, border = "left", b = 8 } } }
end

local ORDER_W = 380   -- order card width (three fit the page at 1560 px; wider pages share the rest equally)
local function page_orders(D)
  local cards = {}
  for _, o in ipairs(D.orders) do
    local label = ({ ok = "Отдать приказ", used = "Отдан в этом бою", wait = "Только в свой ход, в бою", noatk = "Нужен лидер с атакой" })[o.state]
      or "Нужна доктрина в Совете"   -- the card title is the doctrine's name
    local dim = o.state ~= "ok"
    -- every card the same width (a spacer row; the text wraps inside it), the description from the top of its row,
    -- titles and icons in colour even when the order is not available yet (the button says why): the page never
    -- reads as switched off
    cards[#cards + 1] = { w = G.panel(dim and "bfw_box" or "bfw_frame", G.vbox {
      { w = G.image(nil, G.icon(ORDER_ICON[o.kind]), "bfw_hero"), o = { align = "center", b = 8 } },
      { w = G.label(nil, o.name, "bfw_h1"), o = { border = "left,right", b = 10 } },
      { w = G.label(nil, mk(o.text), "bfw_body", { wrap = true, cpl = 26 }), o = { h = true, valign = "top", border = "left,right,top", b = 10 }, rgrow = 1 },
      { w = G.label(nil, "раз за бой", "bfw_note"), o = { border = "left,right", b = 10 } },
      { w = G.btn("ord_" .. o.kind, label, "bfw_primary"), o = { h = true, b = 10 } },
      { w = G.spacer(ORDER_W, 1) } }), o = { h = true, v = true, grow = 1, b = 4 } }
  end
  return G.vbox { { w = G.label(nil, "Приказы армии — раз за бой, их отдаёт лидер. Нажмите «Отдать приказ».", "bfw_note"), o = { b = 4 } },
    { w = G.scroll("orders_scroll", G.hbox(cards)), o = { h = true, v = true }, rgrow = 1 } }
end

local function page_chronicle(D)
  local rows = { { w = row_panel("ch_saga", "<b>" .. G.col("gold", "Сага отряда — итоги") .. "</b>", nil, "bfw_card_gold"), o = { h = true, b = 3 } } }
  for i = #D.chron, 1, -1 do
    local p = D.chron[i]
    local _, n = tostring(p.text):gsub("\n", "")
    rows[#rows + 1] = { w = row_panel("ch_" .. i, esc(G.cut(unesc(p.title), 26)), tostring(n + 1)), o = { h = true, b = 1 } }
  end
  if #D.chron == 0 then rows[#rows + 1] = { w = G.label(nil, "Пока летописцу нечего записать.", "bfw_note"), o = { b = 8 } }
  else rows[#rows + 1] = { w = G.label(nil, "свежие — сверху; число — записей", "bfw_note"), o = { b = 8 } } end
  if D.chron_old > 0 then
    rows[#rows + 1] = { w = G.label(nil, "Ранние главы (" .. D.chron_old .. ") не хранятся, итоги похода — в «Саге отряда».", "bfw_note", { wrap = true, cpl = 26 }), o = { h = true, b = 8 } }
  end
  rows[#rows + 1] = { w = G.spacer(S.list_w, 1) }
  return G.hbox { { w = G.scroll("ch_list", G.vbox(rows)), o = { v = true } },
    { w = G.panel("bfw_box", G.vbox {
      { w = G.label("ch_title", "<b>Сага отряда</b>", "bfw_h2", { wrap = true, cpl = 40 }), o = { h = true, b = 10 } },
      { w = T.scroll_label { id = "ch_text", definition = "default", use_markup = true, wrap = true,
          vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = " " }, o = { h = true, v = true, b = 10 }, rgrow = 1 } }),
      o = { h = true, v = true, grow = 1, border = "left", b = 8 } } }
end

local function page_hall(D)
  if not D.hall or #D.hall == 0 then
    -- the last row takes the spare height (gui2 splits it between rows that all have grow 0: the two lines stood 250 px apart)
    return G.vbox { { w = G.label(nil, "Чертог пока пуст.", "bfw_h2"), o = { b = 8 } },
      { w = G.label(nil, "После победы в последнем бою кампании сюда можно вписать до трёх героев армии. Они останутся здесь навсегда, во всех кампаниях.",
        "bfw_body", { wrap = true, cpl = 60 }), o = { h = true, b = 8 } },
      { w = G.spacer(1, 1), rgrow = 1 } }
  end
  local tiles = {}
  local first, last, npages, page = hall_span(D)
  for i = first, last do
    local x = D.hall[i]
    local h = x.h
    local legend = h.legend_name and tostring(h.legend_name) ~= ""
    tiles[#tiles + 1] = T.toggle_panel { id = "hero_" .. i, definition = legend and "bfw_card_gold" or "bfw_card", G.vbox {
      { w = G.image(nil, bfw.hall_view.portrait(h), "bfw_hero"), o = { align = "center", b = 6 } },
      { w = G.label(nil, "<b>" .. G.col("gold", esc(G.cut(h.name, 14))) .. "</b>", "bfw_body"), o = { border = "left,right", b = 8 } },
      { w = G.label(nil, "ур. " .. tostring(h.level or "?") .. " · №" .. tostring(x.r.order) .. (legend and " ★" or ""), "bfw_note"), o = { border = "left,right,bottom", b = 8 } } } }
  end
  local rows = {}
  for i = 1, #tiles, 4 do
    local r = {}
    for j = i, i + 3 do r[#r + 1] = G.column(tiles[j] or G.spacer(), { b = 3, valign = "top" }) end
    rows[#rows + 1] = T.row(r)
  end
  local test = bfw.hall_view.ns_test and bfw.hall_view.ns_test()
  local left = { { w = G.label(nil, "Героев всех походов: " .. #D.hall .. ". Нажмите на героя." .. (test and " (тест)" or ""), "bfw_note"), o = { b = 4 } },
    { w = G.scroll("hall_scroll", T.grid(rows)), o = { h = true, v = true }, rgrow = 1 } }
  if npages > 1 then
    left[#left + 1] = { w = G.hbox {
      { w = G.btn("hall_newer", "◀ Новее", "bfw_big"), o = { b = 4 } },
      { w = G.label(nil, "стр. " .. page .. " из " .. npages, "bfw_note"), o = { grow = 1, border = "left,right", b = 10 } },
      { w = G.btn("hall_older", "Раньше ▶", "bfw_big"), o = { b = 4 } } }, o = { h = true, b = 2 } }
  end
  return G.hbox {
    { w = G.vbox(left), o = { h = true, v = true, grow = 1 } },
    { w = G.panel("bfw_frame_vet", G.vbox {
      { w = G.image("hero_img", bfw.hall_view.portrait(D.hall[first].h), "bfw_hero_big"), o = { align = "center", b = 8 } },
      { w = T.scroll_label { id = "hero_text", definition = "default", use_markup = true, wrap = true,
          vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = " " }, o = { h = true, v = true, b = 8 }, rgrow = 1 },
      { w = G.spacer(S.details_w - 16, 1) } }), o = { v = true, border = "left", b = 8 } } }
end

local function page_help(D)
  local rows = {}
  for si, sec in ipairs(D.help) do
    local nnew = 0
    for _, pg in ipairs(sec.pages) do if pg.new then nnew = nnew + 1 end end
    if si == 1 then
      rows[#rows + 1] = { w = row_panel("hp_1_1", "<b>С чего начать</b>"), o = { h = true } }
    else
      rows[#rows + 1] = { w = row_panel("hs_" .. si, "<b>" .. esc(sec.title) .. "</b>", (nnew > 0 and G.col("link", "● " .. nnew) .. "  " or "") .. "▸"), o = { h = true } }
      for pi, pg in ipairs(sec.pages) do
        rows[#rows + 1] = { w = row_panel("hp_" .. si .. "_" .. pi, "    " .. (pg.new and G.col("link", "● ") or "") .. esc(pg.title)), o = { h = true } }
      end
    end
  end
  rows[#rows + 1] = { w = G.spacer(S.list_w + 40, 1) }
  return G.hbox { { w = G.scroll("help_list", G.vbox(rows)), o = { v = true } },
    { w = G.panel("bfw_box", G.vbox {
      { w = G.label("hp_title", "<b>С чего начать</b>", "bfw_h2", { wrap = true, cpl = 40 }), o = { h = true, border = "left,right,top", b = 10 } },
      { w = G.label("hp_sec", " ", "bfw_note"), o = { h = true, border = "left,right", b = 10 } },
      { w = T.scroll_label { id = "hp_text", definition = "default", use_markup = true, wrap = true,
          vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = " " }, o = { h = true, v = true, b = 10 }, rgrow = 1 },
      { w = G.hbox { { w = G.btn("hp_prev", "◀ Назад"), o = { b = 4 } }, { w = G.spacer(), o = { grow = 1, h = true } },
        { w = G.btn("hp_next", "Дальше ▶"), o = { b = 4 } } }, o = { h = true, b = 6 } } }), o = { h = true, v = true, grow = 1, border = "left", b = 8 } } }
end

local DIALS = { { -2, "dial_m2", "Легче (−2)" }, { 0, "dial_0", "Обычно (0)" }, { 2, "dial_p2", "Тяжелее (+2)" } }
local function page_challenge(D)
  local c = D.challenge
  if not c then return G.label(nil, "Нет данных.", "bfw_note") end
  local dials = {}
  for _, d in ipairs(DIALS) do
    -- a toggle_panel takes its height from its content (the definition's min_height is not applied): the spacer
    -- makes these the 64 px touch targets they must be
    dials[#dials + 1] = { w = T.toggle_panel { id = d[2], definition = "bfw_tab", G.hbox { { w = G.spacer(1, S.btn) },
      { w = G.label(d[2] .. "_t", (c.dial == d[1] and "✓ " or "") .. d[3], "bfw_title"), o = { grow = 1, border = "left,right", b = 32, align = "center" } } } }, o = { b = 6 } }
  end
  local parts = "• слава побед и лавров: " .. c.gt .. " (каждые " .. c.div .. " — +1, не больше +5)\n"
    .. "• бойцы 3-го уровня и выше: " .. c.n3 .. " (каждые четверо — +1, не больше +1; герои и лидер не в счёт)\n"
    .. "• испытание: " .. (c.dial > 0 and "+" or (c.dial < 0 and "−" or "")) .. math.abs(c.dial)
  return G.scroll("challenge_scroll", G.vbox {
    { w = G.label(nil, "Сила врага сейчас: " .. c.now .. " из " .. c.max, "bfw_h1"), o = { b = 6 } },
    { w = G.label(nil, c.half and "Бой на выживание: сила вдвое ниже." or " ", "bfw_note"), o = { b = 2 } },
    { w = G.label(nil, mk(c.lines or ""), "bfw_body", { wrap = true, cpl = 80 }), o = { h = true, b = 6 } },
    { w = G.label("ch_next", "Со следующего боя: " .. c.next_t .. ".", "bfw_body"), o = { b = 6 } },
    h2("ИСПЫТАНИЕ", "меняет силу врага на 2, со следующего боя; выбор сохранится при закрытии окна"),
    { w = G.hbox(dials), o = { b = 4 } },
    h2("ИЗ ЧЕГО СКЛАДЫВАЕТСЯ"),
    { w = G.label(nil, parts, "bfw_body", { wrap = true, cpl = 80 }), o = { h = true, b = 6 } } })
end

local function page_errors(D)
  return G.vbox {
    { w = T.scroll_label { id = "err_text", definition = "default", use_markup = true, wrap = true,
        vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = D.err_text }, o = { h = true, v = true, b = 8 }, rgrow = 1 },
    { w = G.btn("err_clear", "Очистить отчёт"), o = { align = "left", b = 8 } } }
end

function bfw.hq_wml(D, tabs)
  local rail = {}
  for _, t in ipairs(tabs) do
    local cap = t.key == "errors" and (t.cap .. ": " .. D.errs) or t.cap
    rail[#rail + 1] = { w = T.toggle_panel { id = "tab_" .. t.key, definition = "bfw_tab", G.hbox {
      { w = G.image(nil, G.icon(t.icon), "bfw_icon48"), o = { b = 6 } },
      { w = G.label("tab_" .. t.key .. "_t", t.key == "errors" and G.col("red", cap) or cap, "bfw_title"), o = { grow = 1, h = true, border = "right", b = 6 } },
      { w = G.label("tab_" .. t.key .. "_dot", t.dot or " ", "bfw_body"), o = { border = "right", b = 10 } } } }, o = { h = true, b = 3 } }
  end
  rail[#rail + 1] = { w = G.spacer(S.rail_w, 1) }
  local PAGES = { council = page_council, orders = page_orders, chronicle = page_chronicle, hall = page_hall, help = page_help,
    challenge = page_challenge, errors = page_errors }
  -- one layer per tab (a stacked_widget: every layer gets the whole page area; see doll_wml)
  local pages = { id = "hq_pages", definition = "default" }
  for _, t in ipairs(tabs) do
    pages[#pages + 1] = T.layer { T.row { grow_factor = 1, G.column(T.panel { id = "pg_" .. t.key, definition = "default",
      G.vbox { { w = PAGES[t.key](D), o = { h = true, v = true }, rgrow = 1 } } }, { h = true, v = true, grow = 1 }) } }
  end
  local c = D.challenge
  local head = G.hbox {
    { w = G.image(nil, G.icon("hq"), "bfw_icon48"), o = { b = 4 } },
    { w = G.label(nil, "Штаб", "bfw_h1"), o = { border = "left,right", b = 10 } },
    { w = G.spacer(), o = { grow = 1, h = true } },
    { w = G.chip("hq_glory", G.col("gold", "Слава " .. D.glory), "bfw_chip_gold"), o = { b = 4 } },
    { w = G.chip("hq_threat", G.col("red", "Сила врага " .. (c and (c.now .. "/" .. c.max) or "?")), "bfw_chip_red"), o = { b = 4 } },
    { w = T.button { id = "hq_close", definition = "bfw_square", label = "✕", return_value = -1 }, o = { b = 4 } } }
  return G.window(T.grid {
    T.row { G.column(head, { h = true, border = "all", b = 6 }) },
    T.row { grow_factor = 1, G.column(T.grid { T.row { grow_factor = 1,
      G.column(G.vbox(rail), { valign = "top", border = "right", b = 8 }),
      G.column(T.stacked_widget(pages), { h = true, v = true, grow = 1 }) } }, { h = true, v = true, border = "left,right,bottom", b = 8 }) } })
end

function bfw.hq_preshow(dialog, ctx, D, tabs, res, cues)
  cues = cues or {}
  local tabkeys = {}
  for _, t in ipairs(tabs) do tabkeys[t.key] = true end
  local function sel(group, id)
    for _, q in ipairs(group) do if q ~= id then pcall(function() dialog[q].selected = false end) end end
    if id then pcall(function() dialog[id].selected = true end) end
  end
  local function settext(prefix, title, text)
    dialog[prefix .. "_title"].marked_up_text = title
    dialog[prefix .. "_text"].marked_up_text = text
  end
  -- tabs
  local tab_ids = {}
  for _, t in ipairs(tabs) do tab_ids[#tab_ids + 1] = "tab_" .. t.key end
  local on_help_open   -- set by the «Справка» page: marks the shown topic read only once the page is really open
  local function open(key)
    -- First explicit switch per HQ visit. Initial display and restored tabs stay silent.
    if key == "chronicle" and res.tab and res.tab ~= key and not cues.chronicle and bfw.moment_sfx then
      cues.chronicle = true
      bfw.moment_sfx("chronicle")
    end
    res.tab = key
    LAST_TAB = key
    if key == "help" and on_help_open then on_help_open() end
    for i, t in ipairs(tabs) do if t.key == key then dialog.hq_pages.selected_index = i end end
    sel(tab_ids, "tab_" .. key)
    if key == "chronicle" and D.new_chron then res.seen_chron = true dialog.tab_chronicle_dot.marked_up_text = " " end
    if key == "hall" and D.new_hall then res.seen_hall = D.hall_n dialog.tab_hall_dot.marked_up_text = " " end
    if key == "errors" then res.err_seen = true end
  end
  for _, t in ipairs(tabs) do G.on(ctx, "tab_" .. t.key, function() open(t.key) end) end

  -- Совет
  local plates = {}
  local cur_node
  for _, n in ipairs(D.council.nodes) do plates[#plates + 1] = "node_" .. n.id end
  local function show_node(n)
    cur_node = n
    sel(plates, "node_" .. n.id)
    local st = ({ taken = "Доктрина уже принята.", ok = "Можно принять сейчас.", poor = "Пока не хватает славы (есть " .. D.glory .. ").",
      closed = n.branch == "Общая" and "Откроется после двух доктрин 2-го уровня из разных ветвей." or "Откроется после предыдущей доктрины этой ветви." })[n.state]
    settext("c", "<b>" .. esc(n.name) .. "</b>\n" .. G.col("note", esc(n.branch) .. (n.branch ~= "Общая" and (", " .. n.tier .. "-й уровень") or ", вершина")),
      mk(n.text) .. "\n\n" .. G.col(n.state == "ok" and "up" or "note", st)
      .. (n.late and ("\n" .. G.col("gold", esc(n.late))) or ""))   -- balance Д11: a start-of-battle doctrine bought too late
    local can = n.state == "ok" and D.council.can_act
    dialog.c_buy.visible = can and "visible" or "hidden"
    if can then dialog.c_buy.label = "Принять за " .. n.cost .. " славы" end   -- the «со следующего боя» note is the card line above (a longer label could widen the window)
  end
  for _, n in ipairs(D.council.nodes) do G.on(ctx, "node_" .. n.id, function() show_node(n) end) end
  dialog.c_buy.visible = "hidden"
  dialog.c_medal.visible = D.medal_ok and "visible" or "hidden"
  G.on(ctx, "c_buy", function()
    if not cur_node then return end
    res.act, res.node = "buy", cur_node.id
    G.close(ctx)
  end)
  G.on(ctx, "c_medal", function() res.act = "medal" G.close(ctx) end)
  G.on(ctx, "c_guide", function()
    sel(plates, nil)
    cur_node = nil
    dialog.c_buy.visible = "hidden"
    settext("c", "<b>Как устроен совет</b>", bfw.council_guide_text and bfw.council_guide_text() or "")
  end)
  settext("c", "<b>Слава армии: " .. D.glory .. "</b>\n" .. G.col("note", "всего за поход: " .. tostring(D.council.total)),
    "Нажмите на доктрину: здесь появится, что она даёт, и кнопка «Принять».")

  -- Приказы
  for _, o in ipairs(D.orders) do
    local id = "ord_" .. o.kind
    dialog[id].enabled = o.state == "ok"
    G.on(ctx, id, function() res.act, res.kind = "order", o.kind G.close(ctx) end)
  end

  -- Летопись
  if tabkeys.chronicle then
    local rows = { "ch_saga" }
    for i = 1, #D.chron do rows[#rows + 1] = "ch_" .. i end
    G.on(ctx, "ch_saga", function()
      -- With no chapters the saga is already selected when the tab opens.
      if #D.chron > 0 and not cues.saga and bfw.moment_sfx then
        cues.saga = true
        bfw.moment_sfx("saga")
      end
      sel(rows, "ch_saga")
      settext("ch", "<b>Сага отряда</b>", D.saga)
    end)
    for i, p in ipairs(D.chron) do
      G.on(ctx, "ch_" .. i, function() sel(rows, "ch_" .. i) settext("ch", "<b>" .. tostring(p.title) .. "</b>", tostring(p.text)) end)
    end
    if #D.chron > 0 then
      local p = D.chron[#D.chron]
      sel(rows, "ch_" .. #D.chron)
      settext("ch", "<b>" .. tostring(p.title) .. "</b>", tostring(p.text))
    else
      sel(rows, "ch_saga")
      settext("ch", "<b>Сага отряда</b>", D.saga)
    end
  end

  -- Чертог
  if tabkeys.hall and D.hall and #D.hall > 0 then
    local tiles = {}
    local first, last, npages, page = hall_span(D)
    for i = first, last do tiles[#tiles + 1] = "hero_" .. i end
    local function hero(i)
      local x = D.hall[i]
      sel(tiles, "hero_" .. i)
      if i ~= res.hero then
        if res.hero then dialog.hero_img.label = bfw.hall_view.portrait(x.h) end
        res.hero = i
      end
      dialog.hero_text.marked_up_text = bfw.hall_view.text(x.h, x.r)
    end
    for i = first, last do G.on(ctx, "hero_" .. i, function() hero(i) end) end
    res.hero = first
    hero(first)
    if npages > 1 then
      dialog.hall_newer.enabled = page > 1
      dialog.hall_older.enabled = page < npages
      G.on(ctx, "hall_newer", function() res.act, res.hall_page = "hall_page", page - 1 G.close(ctx) end)
      G.on(ctx, "hall_older", function() res.act, res.hall_page = "hall_page", page + 1 G.close(ctx) end)
    end
  end

  -- Справка
  if tabkeys.help then
    local flat, rows = {}, {}
    for si, sec in ipairs(D.help) do
      for pi, pg in ipairs(sec.pages) do
        flat[#flat + 1] = { si = si, pi = pi, pg = pg, sec = sec }
        rows[#rows + 1] = "hp_" .. si .. "_" .. pi
      end
    end
    local open_sec = {}
    local function fold(si, on)
      open_sec[si] = on
      for pi = 1, #D.help[si].pages do dialog["hp_" .. si .. "_" .. pi].visible = on end
      dialog["hs_" .. si .. "_n"].marked_up_text = (function()
        local n = 0
        for _, pg in ipairs(D.help[si].pages) do if pg.new then n = n + 1 end end
        return (n > 0 and G.col("link", "● " .. n) .. "  " or "") .. (on and "▾" or "▸")
      end)()
    end
    local cur = 1
    local read = {}
    local help_seen = false   -- patch 0089: preparing the window shows the first new topic but marks nothing read
    local function mark(k)
      local f = flat[k]
      if f.pg.new then
        f.pg.new = false
        for _, id in ipairs(f.pg.ids) do read[#read + 1] = id end
        res.read = table.concat(read, ",")
        dialog["hp_" .. f.si .. "_" .. f.pi .. "_t"].marked_up_text = "    " .. esc(f.pg.title)
        if f.si > 1 then fold(f.si, true) end
      end
    end
    local function topic(k)
      cur = k
      local f = flat[k]
      if f.si > 1 and not open_sec[f.si] then fold(f.si, true) end
      sel(rows, "hp_" .. f.si .. "_" .. f.pi)
      dialog.hp_title.marked_up_text = "<b>" .. esc(f.pg.title) .. "</b>"
      dialog.hp_sec.marked_up_text = f.si > 1 and esc(f.sec.title) or " "
      dialog.hp_text.marked_up_text = mk(f.pg.text)
      if help_seen then mark(k) end
      dialog.hp_prev.enabled = k > 1
      dialog.hp_next.enabled = k < #flat
    end
    on_help_open = function() help_seen = true mark(cur) end
    for k, f in ipairs(flat) do G.on(ctx, "hp_" .. f.si .. "_" .. f.pi, function() topic(k) end) end
    for si = 2, #D.help do G.on(ctx, "hs_" .. si, function() sel({ "hs_" .. si }, nil) fold(si, not open_sec[si]) end) end
    G.on(ctx, "hp_prev", function() if cur > 1 then topic(cur - 1) end end)
    G.on(ctx, "hp_next", function() if cur < #flat then topic(cur + 1) end end)
    -- open: sections with something new, the rest folded; the first topic (or the first new one) shown
    local first = 1
    for si = 2, #D.help do
      local any = false
      for _, pg in ipairs(D.help[si].pages) do if pg.new then any = true end end
      fold(si, any)
    end
    for k, f in ipairs(flat) do if f.pg.new then first = k break end end
    topic(first)
  end

  -- Испытание
  if tabkeys.challenge and D.challenge then
    local ids = {}
    for _, d in ipairs(DIALS) do ids[#ids + 1] = d[2] end
    local function dial(v)
      res.dial = v ~= D.challenge.dial and v or nil
      for _, d in ipairs(DIALS) do dialog[d[2] .. "_t"].marked_up_text = (v == d[1] and "✓ " or "") .. d[3] end
      local id
      for _, d in ipairs(DIALS) do if d[1] == v then id = d[2] end end
      sel(ids, id)
      local c = D.challenge
      local n = c["next_" .. (v < 0 and "m2" or (v > 0 and "p2" or "0"))] or c.next_t
      if dialog.ch_next then
        dialog.ch_next.marked_up_text = "Со следующего боя: " .. (n ~= c.next_t and (c.next_t .. " → " .. n) or tostring(n)) .. "."
      end
    end
    for _, d in ipairs(DIALS) do G.on(ctx, d[2], function() dial(d[1]) end) end
    dial(D.challenge.dial)
    res.dial = nil
  end

  -- Ошибки мода
  if tabkeys.errors then G.on(ctx, "err_clear", function() res.err_clear = true dialog.err_text.marked_up_text = "Отчёт будет очищен." end) end

  local start = res.start_tab
  if not start or not tabkeys[start] then start = "council" end
  open(start)
end

-- apply what the window returned (synced); true if the game changed (not undoable)
function bfw.hq_apply(res)
  local changed = false
  if res.read and res.read ~= "" and bfw.ui_help and bfw.ui_help.mark_read then
    local ids = {}
    for id in tostring(res.read):gmatch("[^,]+") do ids[#ids + 1] = id end
    bfw.ui_help.mark_read(ids)
  end
  if res.seen_chron and bfw.hq_mark then bfw.hq_mark("chron", false) end
  if res.seen_hall then
    if bfw.hall_mark_seen then pcall(bfw.hall_mark_seen, res.seen_hall) end
    if bfw.hq_mark then bfw.hq_mark("hall", false) end
  end
  if res.err_seen and bfw.err_clear then bfw.err_clear(false) end
  if res.err_clear and bfw.err_clear then bfw.err_clear(true) changed = true end
  if res.dial ~= nil and bfw.challenge_set then
    if bfw.challenge_set(res.dial) then changed = true end
  end
  return changed
end

function bfw.hq()
  -- G.MSG_ONLY: the mock engine's older tests drive the [message] menu by option numbers
  if G.MSG_ONLY then bfw.hq_fallback() return end
  local changed = false
  local start
  local cues = {} -- local only, survive reopening after a purchase, never returned via sync
  for _ = 1, 20 do
    -- the window: read synced, shown locally, one result back (replay / undo safe)
    local D = bfw.hq_data()
    local tabs = {}
    for _, t in ipairs(TABS) do
      local ok = true
      if t.key == "hall" then ok = D.hall ~= nil end
      if t.key == "errors" then ok = D.errs > 0 end
      if ok then
        local tt = { key = t.key, cap = t.cap, icon = t.icon }
        if t.key == "help" then
          local n = 0
          for _, sec in ipairs(D.help) do for _, pg in ipairs(sec.pages) do if pg.new then n = n + 1 end end end
          tt.dot = n > 0 and G.col("link", "● " .. n) or nil
        elseif t.key == "orders" then
          for _, o in ipairs(D.orders) do if o.state == "ok" then tt.dot = G.col("link", "●") end end
        elseif t.key == "chronicle" and D.new_chron then tt.dot = G.col("link", "●")
        elseif t.key == "hall" and D.new_hall then tt.dot = G.col("link", "●") end
        tabs[#tabs + 1] = tt
      end
    end
    if not start then
      start = LAST_TAB
      for _, o in ipairs(D.orders) do if o.state == "ok" and not LAST_TAB then start = "orders" end end
    end
    local res = wesnoth.sync.evaluate_single(function()
      local r = { start_tab = start }
      local ok, err = G.show(bfw.hq_wml(D, tabs), function(dialog, ctx) bfw.hq_preshow(dialog, ctx, D, tabs, r, cues) end)
      if not ok then
        G.failed("Штаб", err)
        return { act = "fallback" }
      end
      return { act = r.act or "none", node = r.node, kind = r.kind, read = r.read, seen_chron = r.seen_chron, seen_hall = r.seen_hall,
        err_seen = r.err_seen, err_clear = r.err_clear, dial = r.dial, tab = r.tab, hall_page = r.hall_page }
    end)
    res = res or { act = "none" }
    if res.act == "fallback" then bfw.hq_fallback() return end
    if bfw.hq_apply(res) then changed = true end
    start = res.tab or start
    if res.act == "buy" then
      if bfw.council_buy and bfw.council_buy(res.node) then changed = true end
      -- back to the Совет: the tree shows the new doctrine
    elseif res.act == "hall_page" then
      HALL_PAGE = tonumber(res.hall_page) or 1
      start = "hall"
    elseif res.act == "order" then
      if changed then bfw.no_undo() end
      bfw.council_order(res.kind, true)
      return
    elseif res.act == "medal" then
      if bfw.medal_ok() and bfw.medal() then
        local used = wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
        wml.variables.bfw_council_used_scn = wesnoth.scenario.id
        wml.variables.bfw_council_used = used .. ",medal"
        changed = true
      end
      break
    else
      break
    end
  end
  -- read-only visits stay undoable; a doctrine, a medal, a dial change are real decisions
  if changed then bfw.no_undo() else bfw.undoable() end
end
