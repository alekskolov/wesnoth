-- BforW UI layer (preload): «Штаб → Справка» in sections, «Штаб → Ошибки мода»,
-- and «откуда цифра» in the «Боец» dialog (bfw.ui_why, called from bfw.lua doll_stats).
-- Display only: nothing here changes a unit; the help only keeps its unread list (bfw_hint_unread).
local T = wml.tag
if not bfw then return end
local EXP = bfw._h or {}
local HINT_BY = EXP.HINT_BY or {}
local HINTS = EXP.HINTS or {}

local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

-- ===================================================================
-- «Справка»: six sections, two levels, at most 7 topics each. Pages marked always are shown from the start;
-- the others appear with their hint (wml.variables[id]). New topics (bfw_hint_unread) are marked ●.
-- ===================================================================
local START = "• Долгое нажатие на своего бойца → «Боец»: всё, что у него есть, и откуда взялись его цифры. Там же — «Передать реликвию» и орден.\n"
  .. "• Долгое нажатие на бойца с приказом → «Приказ: …».\n"
  .. "• Долгое нажатие на лидера → «Штаб»: Совет, Приказы, Летопись, Чертог, Справка, Испытание. «Штаб ●» — в Летописи или Чертоге есть новое.\n"
  .. "• Штаб → Справка → «Механики BforW» — короткий рассказ о каждой системе мода.\n"
  .. "• Подвиги приносят армии славу. На военном совете её тратят на доктрины и ордена.\n"
  .. "• У бойца ограничено число отличий (◆ в окне «Боец»): титул, трофей, реликвия и другие.\n"
  .. "• Новые темы справки появляются по ходу похода; непрочитанные помечены ●."

local SLOTS = function() return "У бойца может быть не больше " .. tostring(bfw.SLOTS or 3) .. " отличий.\n\n" .. bfw.slot_words() .. "\n\n"
  .. "Когда места нет, новые отличия не появляются, а трофей или реликвия достаётся соседнему союзнику со свободным местом — или приносит армии +1 к славе. "
  .. "Реликвию можно передать только бойцу со свободным отличием.\n\n"
  .. "В окне «Боец» счёт «отличия 2/3» — в шапке, а ячейки, которые занимают отличие, помечены ◆." end

local GEAR = "Долгое нажатие на своего бойца → «Боец». Две вкладки:\n\n"
  .. "<b>Снаряжение</b> — карточки в трёх группах: «Отличия» (реликвия, трофей, орден, титул, шрамы, выучка, дар), «Путь бойца» (мастерство, прошлое, узы, знаки, задатки) и «Лавка». "
  .. "Пустые ячейки свёрнуты в строку названий: нажмите — узнаете, как их получить. ◆ — занимает отличие.\n\n"
  .. "<b>Характеристики</b> — настоящие значения бойца. Зелёным — лучше, чем у обычного бойца этого типа, красным — хуже. "
  .. "Нажмите на атаку, сопротивление или защиту — справа видно, откуда цифра: у типа → каждая прибавка → итог. "
  .. "★ — прибавка действует, · — только при условии.\n\n"
  .. "◀ ▶ листают армию. Отсюда же можно передать реликвию и вручить орден (карточка «Реликвия», ячейка «Орден»)."

local LEVELUP = "Что бывает при повышении уровня, по порядку:\n\n"
  .. "1. <b>Удача!</b> — если выпала удача, перед выбором появляется короткое окно.\n"
  .. "2. <b>Выбор пути</b> (до шести вариантов). Скрытый путь и путь удачи стоят среди обычных. Скрытый путь ничем не помечен; "
  .. "если выбрать другой, он пропадает. На последнем уровне вместо путей — мастерство, а у опытного ветерана — «Вознесение».\n"
  .. "3. <b>Задатки</b> раскрываются надписью, когда боец доходит до последнего уровня.\n"
  .. "4. <b>Выучка</b> — вопрос о подсмотренном приёме. Если перед этим уже было окно «Удача!» или «Вознесение», вопрос подождёт до начала следующего хода. "
  .. "Отклонённый приём предложат снова, только когда боец заново его подсмотрит.\n\n"
  .. "За одно повышение — не больше одного окна сверх выбора пути."

local NOSTACK = "Одинаковые прибавки не складываются — действует самая сильная:\n\n"
  .. "• <b>Доблесть</b>: черта ветерана, орден доблести, «кровь древних».\n"
  .. "• <b>Ауры урона</b>: знамя, боевой клич, стая и другие прибавки от соседей.\n"
  .. "• <b>Ярость</b>: «добить раненого», натиск, «последний рубеж», разгон, отвага, месть и похожие.\n"
  .. "• <b>Титулы</b>: титул и память наследия — действует один, самый сильный.\n"
  .. "• <b>Меткость</b>: наводчик, орден зоркого глаза, побратим, метка цели и другие — и только пока шанс попасть ниже 80%.\n"
  .. "• <b>Ослабление защиты врага</b> (путы, терновая чаща, подкоп) — не ниже 20%.\n"
  .. "• <b>Предел стойкости</b>: постоянные прибавки к сопротивлениям — не больше +25% к природной стойкости и не выше 70%. "
  .. "Временные эффекты (приказы, заклинания) и вещи из лавки в предел не входят.\n"
  .. "• <b>Передвижение</b>: личные прибавки (черта, плащ, орден ветра, реликвии) — не больше +2.\n\n"
  .. "Что именно действует у бойца — в окне «Боец» → «Характеристики»."

local ROAD = "Перед некоторыми боями, начиная со второго, армию ждёт событие в пути: беженцы, бродячий оружейник, пленный разведчик… "
  .. "Это одно окно с выбором. Его последствия — надпись над лидером и строка в летописи. Некоторые решения откликаются позже, в начале следующих боёв."

-- what takes an отличие, read from bfw.slots_used (bfw.slot_rule), so the text follows the rules
local SLOT_NAMES = { { "past", "черта ветерана" }, { "title", "титулы" }, { "scar", "шрам" }, { "trophy", "трофей" },
  { "relic", "реликвия или наследие" }, { "medal", "орден" }, { "gift", "дар" }, { "lesson", "выучка" } }
local SLOT_FREE = { "легенда", "скрытый путь", "мастерство", "задатки и удача", "прошлое", "характер", "побратим и клятва" }
function bfw.slot_words()
  local yes, no = {}, {}
  for _, x in ipairs(SLOT_NAMES) do
    if bfw.slot_rule and bfw.slot_rule(x[1]) then yes[#yes + 1] = x[2] else no[#no + 1] = x[2] end
  end
  for _, x in ipairs(SLOT_FREE) do no[#no + 1] = x end
  return "Занимают отличие: " .. table.concat(yes, ", ") .. ". Не занимают: " .. table.concat(no, ", ") .. ". "
end
local function nslots() return tostring(bfw.SLOTS or 3) end

-- the curve of «Вознесение» as the rules give it now (bfw.asc_need, lua/bfw_legend.lua)
local function asc_curve()
  if not bfw.asc_need then return "" end
  local out = {}
  for l = 0, 5 do
    local ok, n = pcall(bfw.asc_need, l)
    if not ok or not tonumber(n) then return "" end
    out[#out + 1] = tostring(n)
  end
  return "Мастерств нужно (1-й, 2-й, 3-й… легенде в армии): " .. table.concat(out, ", ") .. "."
end

-- «Механики BforW»: one short page per system, always available (no spoilers: no class names, no conditions)
local MECH = {
  { title = "Прокачка и ветки", text = "Мод добавляет новые классы и ветки повышения. На каждом уровне в окне выбора — до шести путей.\n"
    .. "Кроме обычных бывают необычные пути (удача) и скрытые.\nПосле последнего уровня боец берёт мастерство вместо нового класса.\n"
    .. "Что откроется дальше, видно в окне «Боец» → «Характеристики»." },
  { title = "Мастерства и «Задатки»", text = "После последнего уровня боец выбирает мастерство: сначала путь силы или стойкости, потом — мастерство этого пути.\n"
    .. "«Задатки» решают, какое мастерство достанется в каждой ветви: у двух бойцов одного класса они могут различаться.\n"
    .. "Задатки видны в «Бойце» уже со второго уровня, а раскрываются на последнем." },
  { title = "«Удача!»", text = "Иногда при повышении выпадает удача: необычный путь или приём чужой школы.\n"
    .. "Перед окном выбора появится короткое окно «Удача!». Брать или нет — решать вам: в другой раз её может не быть.\n"
    .. "Приём чужой школы боец может взять только раз в жизни. Чем дольше удачи не было, тем она вероятнее." },
  { title = "Скрытые пути", text = "Боец, который сражается по-особенному, может пробудить в себе иной путь.\n"
    .. "Сначала над ним появится надпись «что-то пробуждается…», затем «путь пробудился!» — признак виден и в «Бойце» (ячейка «Знаки»).\n"
    .. "При следующем повышении путь стоит среди обычных и ничем не помечен. Выберете другой — он пропадёт: у нового класса свои скрытые пути.\n"
    .. "Скрытый путь может вести и дальше: тому, кто уже на нём, следующее повышение обычно приносит ещё один особый путь — уже без всяких признаков." },
  { title = "Вознесение", text = function()
      return "Ветеран последнего уровня с несколькими мастерствами может стать легендой армии.\n"
        .. "Предложение приходит при повышении; отказ — значит взять обычный бонус, предложение вернётся.\n"
        .. asc_curve() .. " Павшая легенда облегчает путь следующей; одинаковых легенд не бывает.\n"
        .. "Легенды появляются не раньше, чем пройдено 40% боёв кампании.\n"
        .. "Легенда сохраняет отличия и не занимает отличие сама.\n"
        .. "Герои сюжета, которых нельзя переименовать, вместо нового типа получают «мантию легенды»: сильнее, но тип и уровень прежние."
    end },
  { title = "Отличия и лимит", text = function()
      return "У бойца не больше " .. nslots() .. " отличий.\n" .. bfw.slot_words() .. "\n"
        .. "Нет места — новое не появляется: трофей или реликвия уходят соседу со свободным местом или становятся +1 славы.\n"
        .. "Счёт и ◆ — в окне «Боец»."
    end },
  { title = "Реликвии и пробуждение", text = "Реликвии изредка находят в деревнях; их немного на весь поход, иногда их носит вражеский чемпион.\n"
    .. "У бойца — одна реликвия. Её можно передать соседу со свободным отличием: «Боец» → «Передать реликвию».\n"
    .. "Вещь пробуждается и становится немного сильнее: обычно когда владелец сразит 8 врагов, но у многих вещей своё условие — оно написано в описании («Пробуждение: …»). Так же пробуждаются трофеи (трофей, снятый с вожака определённого народа, — после 4 убитых того же народа) и наследие.\n"
    .. "Что за вещь найдётся, зависит от деревни: в эльфийских, гномьих, водяных, пустынных, орочьих, снежных и разрушенных деревнях чаще попадаются вещи их края, в обычных — любые." },
  { title = "Титулы, трофеи, наследие, ордена, шрамы", text = "• Титул — за пятерых сражённых врагов одного народа: прибавка к урону против них.\n"
    .. "• Трофей — с поверженного вражеского лидера, изредка с чемпиона.\n"
    .. "• Наследие — вещь павшего ветерана, достаётся соседу.\n"
    .. "• Орден — вручают за славу на военном совете или в «Бойце».\n"
    .. "• Шрам — тому, кто чудом выжил: стойкость к тому, что его чуть не убило.\nКаждое из них — отличие." },
  { title = "Слава, совет, доктрины, приказы", text = "Слава — за победы, лавры, титулы, реликвии, месть, чемпионов, легенд.\n"
    .. "Штаб → Совет: доктрины (три ветви по порядку и общая вершина) и ордена.\n"
    .. "Приказы армии (Знамя, Молитва, Резервы короны) — раз за бой: Штаб → Приказы.\n"
    .. "Личные приказы бойцов — «Приказ: …» в их меню, пока есть атака." },
  { title = "Побратимы, клятвы, характеры, соперники", text = "Бойцы, не раз вместе бившие одного врага (трижды за бой оба атаковали одну цель в один ход), становятся побратимами: рядом попадают чаще.\n"
    .. "Через три боя вместе (выигранных, оба на поле, не в резерве) — клятва: рядом ещё и бьют сильнее.\n"
    .. "Характер — черта нрава: реплики, иногда маленькая прибавка.\n"
    .. "Два хвастуна рядом спорят, кто сразит больше; победитель получает опыт.\nНичто из этого не занимает отличие." },
  { title = "«Выучка», «Прошлое», «Дар»", text = "• Выучка: стоя рядом с бойцами другого рода, боец подсматривает их приёмы и закрепляет один при повышении. Отказ — приём предложат снова, когда подсмотрит заново.\n"
    .. "• Прошлое: у новобранца есть тайное прошлое; в подходящую минуту оно раскрывается и даёт прибавку.\n"
    .. "• Дар: в редком бойце дремлет дар и просыпается в час испытаний (если есть свободное отличие)." },
  { title = "Сила врага и чемпионы", text = "Чем сильнее армия и больше её слава, тем серьёзнее враг: бывалые бойцы, чемпионы, военный совет врага, богаче казна.\n"
    .. "Текущая сила и из чего она складывается — Штаб → Испытание. Там же поход делают легче или тяжелее.\n"
    .. "Чемпион — особый вражеский боец; за победу над ним — слава, иногда реликвия." },
  { title = "Чертог героев", text = "В конце похода можно занести в Чертог героев до трёх лучших бойцов.\n"
    .. "Их имена и подвиги остаются между походами; посмотреть Чертог можно в Штабе." },
  { title = "Что не складывается", text = function() return NOSTACK end },
}
local MECH_PAGES = {}
for _, m in ipairs(MECH) do MECH_PAGES[#MECH_PAGES + 1] = { title = m.title, always = true, text = m.text } end

-- a page: { title, ids (hint ids: shown if any was seen), always, text (string or function) or fn (opens its own window) }
local SECTIONS = {
  { title = "Механики BforW", pages = MECH_PAGES, mech = true },
  { title = "Боец и отличия", pages = {
    { title = "Отличия", always = true, text = SLOTS, ids = { "bfw_hint_slots" } },
    { title = "Окно «Боец»", always = true, text = GEAR },
    { ids = { "bfw_hint_trait" } }, { ids = { "bfw_hint_title" } }, { ids = { "bfw_hint_scar" } },
    { ids = { "bfw_hint_bg" } }, { ids = { "bfw_hint_gift" } } } },
  { title = "Повышение", pages = {
    { title = "Что бывает при повышении", always = true, text = LEVELUP },
    { ids = { "bfw_hint_hidden" } }, { ids = { "bfw_hint_ra_tree" } }, { ids = { "bfw_hint_ra_luck" } },
    { ids = { "bfw_hint_lesson" } }, { title = "Вознесение", ids = { "bfw_hint_asc", "bfw_hint_asc_full" } },
    { title = "Легенды", ids = { "bfw_hint_asc" }, more = true } } },
  { title = "Бой", pages = {
    { title = "Что не складывается", always = true, text = NOSTACK, ids = { "bfw_hint_rescap" } },
    { ids = { "bfw_hint_intercept" } }, { ids = { "bfw_hint_pursuit" } }, { ids = { "bfw_hint_mark" } },
    { ids = { "bfw_hint_skirm" } }, { title = "Удар щитом и средоточие", ids = { "bfw_hint_ram", "bfw_hint_focus" } },
    { ids = { "bfw_hint_winter" } } } },
  { title = "Армия", pages = {
    { ids = { "bfw_hint_glory" } },
    { title = "Военный совет", always = true, text = function() return bfw.council_guide_text and bfw.council_guide_text() or "" end },
    { title = "Древо доктрин", always = true, text = function() return bfw.council_tree_text and bfw.council_tree_text() or "" end },
    { ids = { "bfw_hint_orders" } }, { ids = { "bfw_hint_threat" } }, { ids = { "bfw_hint_mentor" } }, { ids = { "bfw_hint_healers" } } } },
  { title = "Поход", pages = {
    { title = "Реликвии и трофеи", ids = { "bfw_hint_relic" } }, { ids = { "bfw_hint_awaken" } }, { ids = { "bfw_hint_champion" } },
    { title = "Побратимы и клятва", ids = { "bfw_hint_bond", "bfw_hint_oath" } },
    { title = "Характер и соперники", ids = { "bfw_hint_pers", "bfw_hint_rivals" } },
    { ids = { "bfw_hint_nemesis" } },
    { title = "События в пути", text = ROAD, shown = function() return wml.variables.bfw_dec_last ~= nil end } } },
}
-- hint topics no section names (another layer added them) go to the last section
do
  local named = {}
  for _, sec in ipairs(SECTIONS) do
    for _, pg in ipairs(sec.pages) do for _, id in ipairs(pg.ids or {}) do named[id] = true end end
  end
  bfw.ui_help_extra = function()
    local out = {}
    for _, h in ipairs(HINTS) do if not named[h.id] then out[#out + 1] = { ids = { h.id } } end end
    return out
  end
end

local function unread_set()
  local s = {}
  for id in tostring(wml.variables.bfw_hint_unread or ""):gmatch("[^,]+") do s[id] = true end
  return s
end
local function mark_read(ids)
  local cur = tostring(wml.variables.bfw_hint_unread or "")
  if cur == "" then return end
  local out = ","
  for id in cur:gmatch("[^,]+") do
    local drop = false
    for _, x in ipairs(ids or {}) do if x == id then drop = true end end
    if not drop then out = out .. id .. "," end
  end
  wml.variables.bfw_hint_unread = out ~= "," and out or nil
end

local function seen_ids(pg)
  local out = {}
  for _, id in ipairs(pg.ids or {}) do if wml.variables[id] and HINT_BY[id] then out[#out + 1] = id end end
  return out
end
local function page_visible(pg)
  if pg.shown then return pg.shown() end
  if pg.always then return true end
  if pg.more then local h = HINT_BY.bfw_hint_asc return wml.variables.bfw_hint_asc and h and h.more ~= nil end
  return #seen_ids(pg) > 0
end
local function page_title(pg)
  if pg.title then return pg.title end
  local h = HINT_BY[(pg.ids or {})[1] or ""]
  return h and h.title or "?"
end
local function page_new(pg, un)
  if pg.more then return false end
  for _, id in ipairs(seen_ids(pg)) do if un[id] then return true end end
  return false
end
local function page_text(pg)
  if type(pg.text) == "function" then return pg.text() end
  if pg.text then return pg.text end
  if pg.more then local h = HINT_BY.bfw_hint_asc return h and h.more and h.more.text or "" end
  local ids = seen_ids(pg)
  if #ids == 1 and not pg.title then return HINT_BY[ids[1]].text end
  local parts = {}
  for _, id in ipairs(ids) do
    local h = HINT_BY[id]
    parts[#parts + 1] = (#ids > 1 and ("<b>" .. h.title .. "</b>\n") or "") .. h.text
  end
  return table.concat(parts, "\n\n")
end
local function open_page(pg)
  mark_read(pg.ids)
  if pg.fn then pg.fn() return end
  wesnoth.wml_actions.message { speaker = "narrator", image = "items/book1.png", caption = page_title(pg), message = page_text(pg) }
end

local function section_pages(sec, i)
  local out = {}
  for _, pg in ipairs(sec.pages) do if page_visible(pg) then out[#out + 1] = pg end end
  if i == #SECTIONS then for _, pg in ipairs(bfw.ui_help_extra()) do if page_visible(pg) then out[#out + 1] = pg end end end
  return out
end

local function open_section(sec, i)
  while true do
    local pages = section_pages(sec, i)
    local un = unread_set()
    local opts = {}
    for _, pg in ipairs(pages) do opts[#opts + 1] = { label = (page_new(pg, un) and "● " or "") .. page_title(pg) } end
    opts[#opts + 1] = { label = "Назад" }
    local k = gui.get_user_choice({ speaker = "narrator", image = "items/book1.png", caption = "Справка: " .. sec.title,
      message = "Нажмите на тему, чтобы прочитать." }, opts)
    local pg = pages[k]
    if not pg then return end
    open_page(pg)
  end
end

function bfw.help()
  while true do
    local un = unread_set()
    local opts, acts = { { label = "С чего начать" } }, { "start" }
    for i, sec in ipairs(SECTIONS) do
      local pages = section_pages(sec, i)
      if #pages > 0 then
        local n = 0
        for _, pg in ipairs(pages) do if page_new(pg, un) then n = n + 1 end end
        opts[#opts + 1] = { label = sec.title .. (n > 0 and ("  ● " .. n) or "") }
        acts[#acts + 1] = i
      end
    end
    opts[#opts + 1] = { label = "Закрыть" }
    local msg = "Разделы справки. Новые темы появляются по ходу похода, непрочитанные помечены ●."
    if bfw.help_note then   -- bfw_music.lua: a local note only, the menu items stay the same on every machine
      local ok, note = pcall(bfw.help_note)
      if ok and type(note) == "string" then msg = msg .. note end
    end
    local k = gui.get_user_choice({ speaker = "narrator", image = "items/book1.png", caption = "Справка", message = msg }, opts)
    local a = acts[k]
    if not a then return end
    if a == "start" then
      wesnoth.wml_actions.message { speaker = "narrator", image = "items/book1.png", caption = "С чего начать", message = START }
    else
      open_section(SECTIONS[a], a)
    end
  end
end
bfw.ui_help = { SECTIONS = SECTIONS, visible = page_visible, text = page_text, title = page_title, START = START,
  pages = function(i) return section_pages(SECTIONS[i], i) end, unread = unread_set, is_new = page_new, mark_read = mark_read }

-- ===================================================================
-- «Штаб → Ошибки мода» (bfw.report in bfw.lua keeps the counter and the last lines in the save); bfw.err_text for the
-- Штаб window, bfw.err_page for its [message] fallback
-- ===================================================================
function bfw.err_text()
  local n = tonumber(wml.variables.bfw_err_n) or 0
  local log = tostring(wml.variables.bfw_err_log or "")
  local lines = {}
  for l in log:gmatch("[^\n]+") do lines[#lines + 1] = "• " .. esc(l) end
  return "Ошибок в моде за поход: " .. n .. ".\n\n"
    .. (#lines > 0 and ("Последние:\n" .. table.concat(lines, "\n") .. "\n\n") or "")
    .. (BFW_LOAD_ERR and ("Не загрузились файлы: " .. esc(BFW_LOAD_ERR) .. ".\n\n") or "")
    .. "Игра продолжается: ошибка задевает только одну механику. Сделайте снимок экрана и перешлите его автору мода."
end
function bfw.err_clear(all)
  wml.variables.bfw_err_seen = tonumber(wml.variables.bfw_err_n) or 0
  if all then
    wml.variables.bfw_err_n = nil
    wml.variables.bfw_err_log = nil
    wml.variables.bfw_err_seen = nil
  end
end
function bfw.err_page()
  local n = tonumber(wml.variables.bfw_err_n) or 0
  local log = tostring(wml.variables.bfw_err_log or "")
  local lines = {}
  for l in log:gmatch("[^\n]+") do lines[#lines + 1] = "• " .. esc(l) end
  local msg = "Ошибок в моде за поход: " .. n .. ".\n\n"
    .. (#lines > 0 and ("Последние:\n" .. table.concat(lines, "\n") .. "\n\n") or "")
    .. (BFW_LOAD_ERR and ("Не загрузились файлы: " .. esc(BFW_LOAD_ERR) .. ".\n\n") or "")
    .. "Игра продолжается: ошибка задевает только одну механику. Сделайте снимок экрана и перешлите его автору мода."
  wml.variables.bfw_err_seen = n
  local i = gui.get_user_choice({ speaker = "narrator", image = "misc/red-x.png", caption = "Ошибки мода", message = msg },
    { { label = "Назад" }, { label = "Очистить отчёт" } })
  if i == 2 then
    wml.variables.bfw_err_n = nil
    wml.variables.bfw_err_log = nil
    wml.variables.bfw_err_seen = nil
  end
end

-- ===================================================================
-- «Боец»: откуда цифра (attack / resistance / defense). Sources are the unit's own modifications that a bare unit
-- of its type does not have, named by id prefix; conditional bonuses are the weapon's BforW specials.
-- The totals are the engine's own values (never recomputed here).
-- ===================================================================
local MAX_LINES = 12
local SRC = {
  { "bfw_title_", "титул" }, { "bfw_relic_", "реликвия" }, { "bfw_heir", "наследие" }, { "bfw_trophy_", "трофей" },
  { "bfw_medal_", "орден" }, { "bfw_doc_", "доктрина" }, { "bfw_scar", "шрам" }, { "bfw_skill2", "выучка" },
  { "bfw_gift_", "дар" }, { "bfw_vet_", "черта ветерана" }, { "bfw_bg_", "прошлое" }, { "bfw_pers_", "характер" },
  { "bfw_rescap", "предел" }, { "bfw_movecap", "предел" }, { "bfw_dec_", "решение в пути" }, { "bfw_mast_", "мастерство" },
  { "bfw_perk_", "мастерство" }, { "bfw_gm_", "мастерство" }, { "bfw_m_", "мастерство" }, { "bfw_lg_", "легенда" },
  { "bfw_asc", "легенда" }, { "bfw_bond", "побратим" }, { "bfw_champion", "чемпион" }, { "bfw_ls_", "выучка" },
  { "bfw_honor", "доблесть" }, { "bfw_banner", "знамя" }, { "bfw_shieldwall", "приказ" }, { "bfw_finish", "доктрина" },
  { "bfw_onslaught", "доктрина" }, { "bfw_laststand", "доктрина" },
}
local function src_of(kind, id, m)
  id = tostring(id or "")
  for _, p in ipairs(SRC) do if id:sub(1, #p[1]) == p[1] then return p[2] end end
  if kind == "advancement" then return "мастерство" end
  if kind == "trait" then return "особенность" end
  if id:match("^cs[%a]*_") or (m and tostring(m.cs_type or "") ~= "") then return "лавка" end
  return nil
end
local function plain(s, max)
  s = tostring(s or ""):gsub("<[^>]*>", ""):gsub("%s+", " ")
  max = max or 28
  local n = utf8.len(s)
  if n and n > max then s = s:sub(1, utf8.offset(s, max + 1) - 1) .. "…" end
  return s
end
local function mod_name(kind, m, female)
  local n = tostring((female and m.female_name) or m.name or m.male_name or "")
  if n == "" then n = tostring(m.name or m.male_name or "") end
  if n == "" then n = tostring(m.description or ""):match("^([^.]+)") or "" end
  if n == "" then n = tostring(m.id or kind) end
  return plain(n)
end
local function sgn(v)
  if v > 0 then return "+" .. v end
  if v < 0 then return "−" .. (-v) end
  return "±0"
end
local function num_of(x)
  local s = tostring(x or "")
  local pct = s:find("%%") ~= nil
  return tonumber((s:gsub("%%", ""))), pct
end

-- the unit's modifications that its bare type does not have (kind|id), in order
local function own_mods(u, b)
  local have = {}
  local bm = b and wml.get_child(b.__cfg, "modifications")
  if bm then for i = 1, #bm do have[bm[i][1] .. "|" .. tostring(bm[i][2].id or "")] = true end end
  local out = {}
  local mods = wml.get_child(u.__cfg, "modifications")
  if mods then
    for i = 1, #mods do
      local kind, m = mods[i][1], mods[i][2]
      if not have[kind .. "|" .. tostring(m.id or "")] or tostring(m.id or "") == "" then out[#out + 1] = { kind = kind, m = m } end
    end
  end
  return out
end
local function list_has(list, v)
  if list == nil or tostring(list) == "" then return true end
  for x in tostring(list):gmatch("[^,%s]+") do if x == v then return true end end
  return false
end
local function effect_hits_attack(e, a)
  return list_has(e.name, a.name) and list_has(e.type, a.type) and list_has(e.range, a.range)
end
local function cut(lines)
  if #lines <= MAX_LINES then return table.concat(lines, "\n") end
  local out = {}
  for i = 1, MAX_LINES - 1 do out[i] = lines[i] end
  out[#out + 1] = "…ещё " .. (#lines - MAX_LINES + 1)
  return table.concat(out, "\n")
end

-- which modification added a weapon special (id|name) — for the source label of a conditional bonus
local function special_sources(u, female)
  local map = {}
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return map end
  for i = 1, #mods do
    local kind, m = mods[i][1], mods[i][2]
    for e in wml.child_range(m, "effect") do
      local ss = wml.get_child(e, "set_specials")
      if ss then
        for j = 1, #ss do
          local c = ss[j][2]
          if type(c) == "table" then
            local k = tostring(c.id or "") .. "|" .. tostring(c.name or "") .. "|" .. tostring(c.multiply or c.add or "")
            map[k] = map[k] or {}
            table.insert(map[k], src_of(kind, m.id, m) or mod_name(kind, m, female))
          end
        end
      end
    end
  end
  return map
end

local function why_attack(u, b, a, ba)
  local female = u.gender == "female"
  local L = {}
  L[#L + 1] = "<b>" .. esc(plain(a.description or a.name, 20)) .. " — " .. a.damage .. "×" .. a.number .. "</b>"
  if ba then
    L[#L + 1] = "у типа " .. ba.damage .. "×" .. ba.number
  elseif b and ba == nil then
    L[#L + 1] = "у типа этой атаки нет"
  end
  local any = false
  for _, x in ipairs(own_mods(u, b)) do
    for e in wml.child_range(x.m, "effect") do
      if e.apply_to == "attack" and effect_hits_attack(e, a) then
        local src = src_of(x.kind, x.m.id, x.m)
        local tail = " " .. mod_name(x.kind, x.m, female) .. (src and (" (" .. src .. ")") or "")
        local d, dp = num_of(e.increase_damage)
        if d and d ~= 0 then L[#L + 1] = sgn(d) .. (dp and "%" or "") .. tail any = true end
        local n = num_of(e.increase_attacks)
        if n and n ~= 0 then L[#L + 1] = sgn(n) .. " удар" .. tail any = true end
      end
    end
  end
  if ba and (any or ba.damage ~= a.damage or ba.number ~= a.number) then L[#L + 1] = "= " .. a.damage .. "×" .. a.number end
  -- conditional bonuses: the weapon's BforW damage / to-hit specials, grouped by their shared id
  local srcmap = special_sources(u, female)
  local groups, order = {}, {}
  local ok, sp = pcall(function() return a.specials end)
  if ok and type(sp) == "table" then
    for i = 1, #sp do
      local tag, c = sp[i] and sp[i][1], sp[i] and sp[i][2]
      if type(c) == "table" and (tag == "damage" or tag == "chance_to_hit") then
        local id = tostring(c.id or "")
        local uid = tostring(c.unique_id or "")
        if id:sub(1, 4) == "bfw_" or uid:sub(1, 4) == "bfw_" then
          local v, what
          if tag == "damage" and tonumber(c.multiply) then
            v = math.floor((tonumber(c.multiply) - 1) * 100 + 0.5) what = "%"
          elseif tonumber(c.add) then
            v = tonumber(c.add) what = (tag == "chance_to_hit") and "% к попаданию" or ""
          end
          if v and v ~= 0 then
            local cond = c.active_on ~= nil
            for j = 1, #c do if c[j][1] ~= "filter_base_value" then cond = true end end
            local key = tag .. "|" .. id
            if not groups[key] then groups[key] = {} order[#order + 1] = key end
            local q = srcmap[id .. "|" .. tostring(c.name or "") .. "|" .. tostring(c.multiply or c.add or "")]
            local src = (q and (#q > 1 and table.remove(q, 1) or q[1])) or src_of("object", uid ~= "" and uid or id)
            table.insert(groups[key], { name = plain(c.name or id, 18), v = v, what = what, cond = cond, src = src })
          end
        end
      end
    end
  end
  if #order > 0 then
    L[#L + 1] = "В бою, если условие выполнено:"
    for _, key in ipairs(order) do
      local g = groups[key]
      table.sort(g, function(x, y) if x.cond ~= y.cond then return not x.cond end return x.v > y.v end)
      local best
      for _, it in ipairs(g) do
        local val = sgn(it.v) .. it.what
        local src = it.src and (" (" .. it.src .. ")") or ""
        if not it.cond and not best then
          best = it
          L[#L + 1] = "★ " .. it.name .. " " .. val .. src
        elseif best and it.v <= best.v then
          L[#L + 1] = "  " .. it.name .. " " .. val .. src .. " — не складывается, берётся " .. sgn(best.v) .. best.what
        else
          L[#L + 1] = "· " .. it.name .. " " .. val .. src .. " — при условии" .. ((#g > 1) and ", сильнейшая из группы" or "")
        end
      end
    end
  end
  -- nothing changed against the type: the plain text of «Характеристики» says it all
  if not any and #order == 0 and ba and ba.damage == a.damage and ba.number == a.number then return nil end
  return cut(L)
end

-- the game's own names (as in «Характеристики»): режущий, колющий, крушащий, огонь, холод, мистический
local DT_CAP = { blade = "Режущий", pierce = "Колющий", impact = "Крушащий", fire = "Огонь", cold = "Холод", arcane = "Мистический" }
local TEMP = { turn = true, ["turn end"] = true, scenario = true }
local function why_resistance(u, b, dt, cur, base)
  if not base then return nil end
  local female = u.gender == "female"
  local L = { "<b>" .. (DT_CAP[dt] or dt) .. ": " .. cur .. "% (у типа " .. base .. "%)</b>" }
  local perm, temp, sum = {}, {}, 0
  local cap = 0
  for _, x in ipairs(own_mods(u, b)) do
    for e in wml.child_range(x.m, "effect") do
      if e.apply_to == "resistance" then
        local r = wml.get_child(e, "resistance")
        local v = r and tonumber(r[dt])
        if v and v ~= 0 then
          local d = (e.replace == true or e.replace == "yes") and (100 - v - base) or -v
          local id = tostring(x.m.id or "")
          local src = src_of(x.kind, id, x.m)
          local line = sgn(d) .. " " .. mod_name(x.kind, x.m, female) .. ((src and src ~= "предел") and (" (" .. src .. ")") or "")
          if id == "bfw_rescap" then
            cap = d
          elseif TEMP[tostring(x.m.duration or "")] or src == "лавка" then
            temp[#temp + 1] = line .. (TEMP[tostring(x.m.duration or "")] and " (временно)" or "")
          else
            perm[#perm + 1] = line
          end
          sum = sum + d
        end
      end
    end
  end
  for _, l in ipairs(perm) do L[#L + 1] = l end
  if cap ~= 0 then L[#L + 1] = sgn(cap) .. " предел стойкости (+25, не выше 70%)" end
  if #temp > 0 then
    L[#L + 1] = "Не входят в предел:"
    for _, l in ipairs(temp) do L[#L + 1] = l end
  end
  local rest = (cur - base) - sum
  if rest ~= 0 then L[#L + 1] = sgn(rest) .. " способности (свои и соседей)" end
  if #L > 1 then L[#L + 1] = "= " .. sgn(cur - base) .. " к типу" end
  if #L == 1 then return nil end
  return cut(L)
end

-- terrain code (bfw.lua DOLL_TERRAINS) -> movetype key of [defense]
local TERR_KEY = { Gt = "flat", ["Gg^Vh"] = "village", Ch = "castle", ["Gs^Fp"] = "forest", Hh = "hills", Mm = "mountains",
  Dd = "sand", Ss = "swamp_water", Ww = "shallow_water", Uu = "cave", Ai = "frozen", Wwr = "reef", Wo = "deep_water" }
local function why_defense(u, b, code, def, bdef)
  local key = TERR_KEY[code]
  if not key then return nil end
  local female = u.gender == "female"
  local L = {}
  local sum = 0
  for _, x in ipairs(own_mods(u, b)) do
    for e in wml.child_range(x.m, "effect") do
      if e.apply_to == "defense" then
        local d = wml.get_child(e, "defense")
        local v = d and tonumber(d[key])
        if v and v ~= 0 then
          local add = (e.replace == true or e.replace == "yes") and ((100 - math.abs(v)) - bdef) or -v
          local src = src_of(x.kind, x.m.id, x.m)
          L[#L + 1] = sgn(add) .. " " .. mod_name(x.kind, x.m, female) .. (src and (" (" .. src .. ")") or "")
          sum = sum + add
        end
      end
    end
  end
  local rest = (def - bdef) - sum
  if rest ~= 0 then L[#L + 1] = sgn(rest) .. " способности и прочее" end
  if #L == 0 then return nil end
  table.insert(L, 1, "Откуда разница:")
  return cut(L)
end

function bfw.ui_why(kind, u, b, ...)
  if kind == "attack" then return why_attack(u, b, ...) end
  if kind == "resistance" then return why_resistance(u, b, ...) end
  if kind == "defense" then return why_defense(u, b, ...) end
  return nil
end
