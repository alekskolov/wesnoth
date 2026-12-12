-- BforW: veteran traits, titles and trophies
local T = wml.tag
bfw = {}
-- functions run at a fought victory after laurels/glory, before the battle's chronicle page is stored (bfw.on_victory)
bfw.victory_before_page = {}

local RACE = {
  orc = "орков", undead = "нежити", human = "людей", elf = "эльфов", dwarf = "гномов",
  troll = "троллей", merman = "водяных", naga = "наг", lizard = "ящеров", drake = "дрейков",
  goblin = "гоблинов", wolf = "волков", monster = "чудовищ", bats = "летучих мышей",
  gryphon = "грифонов", wose = "древней", mechanical = "механизмов",
  -- 1.19 core races (units.cfg): Dunefolk, ogres and the beasts
  dunefolk = "народа пустыни", ogre = "огров", cats = "котов", falcon = "соколов", horse = "коней", raven = "воронов",
}

local function player_side(side)
  local s = wesnoth.sides[side]
  return s and s.controller ~= "ai" and s.controller ~= "null"
end

-- units that are not really part of the army: temporary helpers (reserves, bandits, defectors)
-- and enemies dominated by WesMart items (status cse_charmed, real side kept in variables.real_side)
local function charmed(u)
  return u.status.cse_charmed or u.variables.real_side ~= nil
end
local function outsider(u)
  return u.variables.bfw_temp or charmed(u)
end
bfw.outsider = outsider

-- «Отличия»: a fighter keeps at most bfw.SLOTS lasting personal bonuses (titles, scar, trophy, relic or heirloom,
-- medal, gift, lesson). Counted from the unit's own variables (no save migration):
-- what an older save already has stays; the cap only blocks new ones. Personality, bond, background are flavour.
-- Balance r11: the veteran trait (bfw_vet) no longer takes a slot (and needs none).
bfw.SLOTS = 3
function bfw.slots_used(u)
  local v = u.variables
  local n = math.min(tonumber(v.bfw_titles) or 0, 2)
  if v.bfw_scar then n = n + 1 end
  if v.bfw_trophy then n = n + 1 end
  if v.bfw_has_relic then n = n + 1 end
  if v.bfw_medal then n = n + 1 end
  if v.bfw_skill2 then n = n + 1 end
  local gf = v.bfw_gift
  if gf and gf ~= "dormant" and gf ~= "none" then n = n + 1 end
  return n
end
-- The legend identity («Вознесение», lua/bfw_legend.lua: variables.bfw_legend) is not an отличие and uses no slot.
function bfw.slot_free(u) return bfw.slots_used(u) < bfw.SLOTS end

-- overworld maps and cutscenes end in "victory" without a battle
local function no_battle()
  if wesnoth.scenario.id == "00_The_Great_Continent" then return true end
  return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } } == 0
end

-- r12: is this the campaign's last battle? No next scenario, or the next one is a side-less final story page
-- (BFW_FINAL_EPILOGUES, generated: PaP 06_Epilogue, WoF 12_Epilogue — no victory event fires there, so the saga,
-- the Чертог and the memory would never come)
function bfw.is_last_battle()
  local ok, nxt = pcall(function() return tostring(wesnoth.scenario.next or "") end)
  if not ok then return false end
  if nxt == "" or nxt == "null" then return true end
  return (BFW_FINAL_EPILOGUES or {})[nxt] == true
end
-- bal2 Д5 (patch 0100): no battle follows this one: the last battle, or the next scenario is a final story page WITH
-- sides that ends in its prestart (BFW_STORY_FINALS, generated: TB 05_Epilogue, HttT Classic 25, LoW 24, Liberty 08,
-- SotA 22, SotBE 19 …). Used for start-of-battle doctrines bought late and road events paying out in a later battle;
-- is_last_battle keeps its meaning (the saga and the Чертог come at such an epilogue's victory).
function bfw.no_battle_ahead()
  if bfw.is_last_battle() then return true end
  local ok, nxt = pcall(function() return tostring(wesnoth.scenario.next or "") end)
  return ok and (BFW_STORY_FINALS or {})[nxt] == true or false
end

-- balance r12 (campaign pace, bfw.pace in bfw_legend.lua; loaded later, read at call time):
-- glory per won battle: 5 in a paced campaign (pace >= 1.5: TB, DoD, PaP, TSG, Liberty, TDG), 3 otherwise
-- (r11: a fixed list of four campaigns that missed TB and DoD)
function bfw.victory_glory()
  return (bfw.pace and bfw.pace() >= 1.5) and 5 or 3
end
-- a per-carrier threshold (relic / trophy / heirloom awakening) in this campaign: round(n / pace^0.5), min 1, the same
-- scaling as the hidden-branch needs (bfw_hidden.lua need_of)
function bfw.pace_need(n)
  local p = bfw.pace and bfw.pace() or 1
  if p <= 1 then return n end
  return math.max(1, math.floor(n / p ^ (bfw.HB_PACE_EXP or 0.5) + 0.5))
end

-- awakening texts with this campaign's threshold (bfw.pace_need) instead of the base number (until patch 0088 every
-- card and popup said the base: «4 победных боя» where 2 were enough). The stored texts (defs, the objects in saves)
-- keep the base number; these run where a text is shown. One count per condition: a digit or a word (однажды /
-- дважды / трижды, двух / трёх / четырёх); a count of 1 puts the counted words in the singular.
local PACE_ADV = { "однажды", "дважды", "трижды" }
local PACE_ADV_N = { ["однажды"] = 1, ["дважды"] = 2, ["трижды"] = 3 }
local PACE_GEN = { [2] = "двух", [3] = "трёх", [4] = "четырёх" }
local PACE_GEN_N = { ["двух"] = 2, ["трёх"] = 3, ["четырёх"] = 4 }
local PACE_ONE = { ["врагов"] = "врага", ["чародеев"] = "чародея", ["стоящих"] = "стоящего", ["владеющих"] = "владеющего",
  ["победных"] = "победный", ["боя"] = "бой", ["деревни"] = "деревню" }
local function pace_one(rest)
  return (rest:gsub("[^%s%(%),.;:]+", function(w) return PACE_ONE[w] or w end))
end
function bfw.pace_cond(cond)
  cond = tostring(cond or "")
  local p = bfw.pace and bfw.pace() or 1
  if p <= 1 then return cond end
  for _, w in ipairs(PACE_ADV) do   -- «трижды выстоять …»
    local a, b = cond:find(w, 1, true)
    if a then
      local m = bfw.pace_need(PACE_ADV_N[w])
      return cond:sub(1, a - 1) .. (PACE_ADV[m] or (m .. " раза")) .. cond:sub(b + 1)
    end
  end
  for w, n in pairs(PACE_GEN_N) do   -- «сразить двух чародеев …»
    local a, b = cond:find("%f[%S]" .. w .. "%s")
    if a and (a == 1 or cond:sub(a - 1, a - 1) == " ") then
      local m = bfw.pace_need(n)
      if m == n then return cond end
      if m == 1 then return cond:sub(1, a - 1) .. "одного " .. pace_one(cond:sub(b + 1)) end
      return cond:sub(1, a - 1) .. (PACE_GEN[m] or tostring(m)) .. " " .. cond:sub(b + 1)
    end
  end
  local a, b, d = cond:find("(%d+)")   -- «сразить 8 врагов», «через 4 победных боя», «3 деревни»
  if a then
    local n = tonumber(d)
    local m = bfw.pace_need(n)
    if m == n then return cond end
    if m == 1 then return cond:sub(1, a - 1) .. "1" .. pace_one(cond:sub(b + 1)) end
    return cond:sub(1, a - 1) .. m .. cond:sub(b + 1)
  end
  return cond
end
-- a gear description: the «Пробуждение: …» part with this campaign's number (the base text's «(в коротких кампаниях
-- меньше)» goes when the number changed)
function bfw.pace_text(desc)
  desc = tostring(desc or "")
  local a, b = desc:find("Пробуждение: ", 1, true)
  if not a then return desc end
  local tail = desc:sub(b + 1)
  local new = bfw.pace_cond(tail)
  if new ~= tail then new = new:gsub(" %(в коротких кампаниях меньше%)", "") end
  return desc:sub(1, b) .. new
end
-- every digit count of a rule text (the «Трофей» slot help: 8 kills, 4 of the kin)
function bfw.pace_digits(s)
  return (tostring(s or ""):gsub("(%d+)( врагов)", function(d, w) return tostring(bfw.pace_need(tonumber(d))) .. w end))
end

-- number of the current battle: battles won so far + 1 (bfw_scn_count is raised at a fought victory)
local function battle_no()
  return (tonumber(wml.variables.bfw_scn_count) or 0) + 1
end

local function has_range(u, rng)
  for _, a in ipairs(u.attacks) do
    if a.range == rng then return true end
  end
  return false
end

-- a popup's item picture in its 128 px redraw (bfw_gui.lua; loaded later, so looked up at call time)
local function popup_image(path, id)
  if bfw.popup_image then
    local ok, p = pcall(bfw.popup_image, path, id)
    if ok and p then return p end
  end
  return path
end

local function label(u, text, color)
  if not u or u.valid ~= "map" then return end
  wesnoth.interface.float_label(u.x, u.y, string.format("<span color='%s'>%s</span>", color or "#ffd700", text))
end

-- hints: no modal popups; a short floating note, the text goes to "Штаб → Справка"
local HINTS = {
  { id = "bfw_hint_trait", title = "Черты ветерана",
    text = "Боец, сразивший четырёх врагов, получает черту ветерана. Что она даёт — в окне «Боец» (ячейка «Прошлое»). Черта ветерана не занимает отличие." },
  { id = "bfw_hint_title", title = "Титулы",
    text = "Боец, сразивший пятерых врагов одного народа, получает титул: +15% к урону против них. Титулов — не больше двух, и каждый занимает отличие." },
  { id = "bfw_hint_winter", title = "Зима",
    text = "Зима усиливает тех, кто повелевает холодом и бурей: в этом сценарии у них на один удар больше в дальнем бою." },
  { id = "bfw_hint_intercept", title = "Перехват",
    text = "Бойцы с длинным древковым оружием встречают подходящего врага ударом — ещё до того, как он успеет атаковать." },
  { id = "bfw_hint_relic", title = "Реликвии",
    text = "Реликвию можно передать соседнему союзнику: долгое нажатие на её владельца → «Боец» → «Передать реликвию». У бойца может быть только одна реликвия, и получателю нужно свободное отличие." },
  { id = "bfw_hint_slots", title = "Отличия",
    text = "У бойца может быть не больше трёх отличий (что их занимает — «Справка → Механики BforW → Отличия и лимит»). Когда места нет, новые отличия не появляются, а трофей или реликвия достаётся соседнему союзнику со свободным местом — или приносит армии +1 к славе.\n\nСколько отличий у бойца, видно в шапке окна «Боец», а ячейки, которые занимают отличие, помечены ◆." },
  { id = "bfw_hint_pursuit", title = "Преследование",
    text = "Всадник, сразивший врага, может сделать ещё шаг." },
  { id = "bfw_hint_mentor", title = "Наставники",
    text = "Новички, которые стоят рядом с опытными бойцами своего народа, учатся у них быстрее." },
  { id = "bfw_hint_bond", title = "Побратимы",
    text = "Бойцы, которые не раз вместе били одного врага, стали побратимами. Рядом друг с другом они сражаются лучше." },
  { id = "bfw_hint_nemesis", title = "Заклятые враги",
    text = "Враг, сразивший опытного бойца, становится заклятым врагом. Тот, кто отомстит, будет вознаграждён." },
  { id = "bfw_hint_scar", title = "Шрамы",
    text = "Тот, кто чудом выжил, получает шрам — и становится крепче против того, что его чуть не убило." },
  { id = "bfw_hint_ram", title = "Удар щитом",
    text = "Удар щитом — только нападая и лишь несколько раз за бой (обычно дважды). Берегите его для нужного момента." },
  { id = "bfw_hint_focus", title = "Средоточие",
    text = "Средоточие — всё, что маг способен вложить в одно заклинание: только нападая и раз за бой." },
  { id = "bfw_hint_orders", title = "Приказы",
    text = "Некоторые бойцы умеют отдавать приказы: долгое нажатие на бойца → «Приказ: …». Пункт виден, пока у бойца есть атака и приказ ещё не отдан в этом бою. Приказы редки — берегите их для решающего момента.\n\nПриказы армии (Знамя, Молитва, Резервы короны) открывает военный совет; их отдают в Штабе: долгое нажатие на лидера → «Штаб» → «Приказы»." },
  { id = "bfw_hint_healers", title = "Лекари",
    text = "Лекари учатся у каждого раненого, которого лечат: за исцелённых союзников они получают опыт." },
  { id = "bfw_hint_skirm", title = "Неуловимые",
    text = "Осторожно: этот враг неуловим. Он не останавливается в зоне контроля ваших бойцов и может проскользнуть сквозь строй." },
  { id = "bfw_hint_glory", title = "Слава и штаб",
    text = "Подвиги приносят армии славу. Её тратят в штабе (долгое нажатие на лидера → «Штаб» → «Совет»): там открываются доктрины, которые остаются с армией до конца кампании, и вручают ордена." },
  { id = "bfw_hint_pers", title = "Характер",
    text = "У некоторых бойцов есть характер — он виден среди особенностей бойца и иногда проявляется в бою. Характер не занимает отличие." },
  { id = "bfw_hint_champion", title = "Чемпионы врага",
    text = "Иногда во вражеском войске появляется чемпион — особый боец со своей сильной стороной. За победу над ним армия получает славу. Когда враг силён, чемпион может нести реликвию — она достанется тому, кто его сразит." },
  { id = "bfw_hint_oath", title = "Клятва",
    text = "Побратимы, прошедшие вместе три боя, приносят клятву: рядом друг с другом они бьют на 10% сильнее. Побратим и клятва не занимают отличие." },
  { id = "bfw_hint_rivals", title = "Соперники",
    text = "Два хвастуна рядом затевают спор, кто сразит больше врагов в этом бою. Победитель спора получает опыт." },
  { id = "bfw_hint_mark", title = "Метка цели",
    text = "Стрелки и разведчики с «меткой охотника» помечают врага, по которому попали в свой ход: до конца хода союзники попадают по нему на 10% чаще." },
  { id = "bfw_hint_rescap", title = "Предел стойкости",
    text = "Прибавки к сопротивлениям от черт, наград, вещей, шрамов и путей развития складываются, но не больше чем на +25% к природной стойкости бойца и не выше 70%. Лишнее не действует. Что срезано, видно в окне «Боец» → «Характеристики» → строка сопротивления.\n\nВременные эффекты (заклинания, приказы и прочее до конца хода или боя) и вещи из лавки WesMart в этот предел не входят." },
  { id = "bfw_hint_awaken", title = "Пробуждение вещей",
    text = "Реликвия, трофей или наследие пробуждается и становится немного сильнее. Обычно для этого владельцу нужно сразить 8 врагов, но у многих вещей своё условие: оно написано в описании вещи («Пробуждение: …»). В коротких кампаниях условия мягче." },
  { id = "bfw_hint_threat", title = "Сила врага",
    text = "Чем больше славы принесли армии победы и лавры и чем больше у вас бойцов 3-го уровня, тем серьёзнее враг: у него появляются бывалые бойцы, чаще выходят чемпионы, командиры держат военный совет, а казна чуть богаче.\n\nТекущая сила врага (0–8) и что она даёт — в «Штаб → Испытание». Там же можно сделать походы легче или тяжелее." },
}
local HINT_BY = {}
for _, h in ipairs(HINTS) do HINT_BY[h.id] = h end

-- one note for every hint layer (bfw_depth / legend / hidden / random call it too): the campaign's first hint in
-- normal size with the way to the help; later ones small. Each new topic is unread (●) in «Штаб → Справка».
function bfw.hint_note(var, u, title)
  if wml.variables[var] then return end
  if bfw.quiet and bfw.quiet() then return end   -- campaign layers (bfw_tdg.lua): no hints in quiet scenarios
  wml.variables[var] = true
  local un = wml.variables.bfw_hint_unread or ","
  if not un:find("," .. var .. ",", 1, true) then wml.variables.bfw_hint_unread = un .. var .. "," end
  local at = u
  if not (at and at.valid == "map") then at = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1] end
  if not at or not title then return end
  -- not on the unit: a floating label there covered the sprite and the moment's own labels (real screenshots: relic
  -- find, veteran flash). A line of its own under the event line (bfw_look.lua bfw.hint_line); the map label only
  -- where that line cannot be drawn
  local first = not wml.variables.bfw_hint_told
  wml.variables.bfw_hint_told = true
  local text = first and ("● Новое в справке: " .. title .. "  ·  Штаб → Справка") or ("● В справке: " .. title)
  if not (bfw.hint_line and bfw.hint_line(text, { title = title, first = first })) then
    wesnoth.interface.float_label(at.x, at.y, "<span color='#a0d0ff'>" .. text .. "</span>")
  end
end
local function hint_once(var, u)
  local h = HINT_BY[var]
  bfw.hint_note(var, u, h and h.title)
end

-- the «→ Боец» pointer in reward windows: only the first time in a campaign
function bfw.gear_tail()
  if wml.variables.bfw_told_gear then return "" end
  wml.variables.bfw_told_gear = true
  return "\n\nЧто есть у бойца, видно по долгому нажатию на него → «Боец»."
end

-- a full fighter's trophy or relic goes to a side-1 neighbour with a free slot (and without such a thing: var)
function bfw.slot_heir(u, var)
  if not u or u.valid ~= "map" then return nil end
  for _, n in ipairs(wesnoth.units.find_on_map { side = 1, T.filter_adjacent { id = u.id } }) do
    if n.id ~= u.id and not n.variables[var] and not outsider(n) and bfw.slot_free(n) then return n end
  end
  return nil
end
-- ... or, with nobody to take it, it turns into glory
function bfw.slot_glory(u)
  label(u, "отличий уже три: +1 к славе", "#ffe080")
  hint_once("bfw_hint_slots", u)
  bfw.glory(1)
end

local function overlay(img) return T.effect { apply_to = "overlay", add = img } end

local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

-- grammatical gender of a unit: g(u, "Пал", "Пала")
local function g(u, m, f) return (u and u.gender == "female") and f or m end
bfw.g = g

-- vq2 П2: the class name in the unit's grammatical gender (94 classes have a [female] name=; the engine's
-- unit_types[t].name is always the base, male one).  bfw.class_name(u) or bfw.class_name(type_id, gender)
function bfw.class_name(u, gender)
  local ty, gen = u, gender
  if type(u) ~= "string" then ty, gen = u and u.type, u and u.gender end
  local t = ty and wesnoth.unit_types[ty]
  if not t then return tostring(ty or "") end
  if gen == "female" then
    local ok, n = pcall(function() local v = t.variations.female return v and v.name end)
    if ok and n and tostring(n) ~= "" then return tostring(n) end
  end
  return tostring(t.name or ty)
end

function bfw_uname(u)
  if u.name and tostring(u.name) ~= "" then return esc(u.name) end
  return esc(bfw.class_name(u))
end

local function sfx(name) pcall(wesnoth.audio.play, name) end
-- a moment's sound without its effect (bfw_look.lua bfw.MOMENT_SFX: the one table)
local function msfx(name) if bfw.moment_sfx then bfw.moment_sfx(name) end end
-- event handlers that change nothing irreversible keep the action undoable
local function undo_api(name)
  local x = wesnoth.experimental and wesnoth.experimental.game_events
  local f = x and rawget(x, name)
  if f then return f end
  local ok, g = pcall(function() return wesnoth.game_events[name] end)
  return ok and g or nil
end
local function undoable() local f = undo_api("set_undoable") if f then pcall(f, true) end end
local function no_undo() local f = undo_api("set_undoable") if f then pcall(f, false) end end
bfw.undoable, bfw.no_undo, bfw.sfx, bfw.esc = undoable, no_undo, sfx, esc

-- entry point for the [lua] calls in _main.cfg: one failing layer does not stop the others;
-- each distinct error is logged once per session
local CALL_SEEN = {}
function bfw.call(name, ...)
  local f = bfw[name]
  if type(f) ~= "function" then
    pcall(bfw.report, "нет функции bfw." .. tostring(name))
    return
  end
  local ok, err = pcall(f, ...)
  if not ok then pcall(bfw.report, tostring(name) .. ": " .. tostring(err)) end
end

-- in-game error report (no spam): the log gets each distinct error once per session; the save keeps a counter
-- (bfw_err_n) and the last 5 distinct lines (bfw_err_log); bfw.err_notice tells the player at most once a scenario
local ERR_KEEP = 5
function bfw.report(msg)
  msg = tostring(msg)
  local full = "BforW " .. msg
  local first = not CALL_SEEN[full]
  if first then
    CALL_SEEN[full] = true
    pcall(wesnoth.log, "error", full, true)
  end
  local n = (tonumber(wml.variables.bfw_err_n) or 0) + 1
  wml.variables.bfw_err_n = n
  local short = msg:gsub("%s+", " ")
  if utf8.len(short) and utf8.len(short) > 240 then short = short:sub(1, utf8.offset(short, 241) - 1) .. "…" end
  local old = tostring(wml.variables.bfw_err_log or "")
  if old:find(short, 1, true) then return end   -- the same error again: counted, not listed twice
  local lines = {}
  for l in old:gmatch("[^\n]+") do lines[#lines + 1] = l end
  local turn = 0
  pcall(function() turn = wesnoth.current.turn end)
  lines[#lines + 1] = tostring(wesnoth.scenario.id or "?") .. ", ход " .. turn .. ": " .. short
  while #lines > ERR_KEEP do table.remove(lines, 1) end
  wml.variables.bfw_err_log = table.concat(lines, "\n")
end

-- side 1 turn start (side turn event, its own bfw.call): one message per scenario if something went wrong;
-- a preload file that failed (BFW_LOAD_ERR, set by the preload [lua] in _main.cfg) is reported once per load
function bfw.err_notice()
  if wesnoth.current.side ~= 1 or not player_side(1) then return end
  if BFW_LOAD_ERR and not bfw.load_err_told then
    bfw.load_err_told = true
    bfw.report("мод загружен не полностью: " .. tostring(BFW_LOAD_ERR))
  end
  local n = tonumber(wml.variables.bfw_err_n) or 0
  if n <= (tonumber(wml.variables.bfw_err_seen) or 0) then return end
  if wml.variables.bfw_err_told_scn == wesnoth.scenario.id then return end
  wml.variables.bfw_err_told_scn = wesnoth.scenario.id
  wesnoth.wml_actions.message { speaker = "narrator", image = "misc/red-x.png", caption = "Ошибка в моде",
    message = "В моде произошла ошибка" .. (BFW_LOAD_ERR and " (мод загружен не полностью)" or "")
      .. ". Игра продолжается. Подробности: Штаб → «Ошибки мода»." }
end
local function safe_key(id) return (tostring(id):gsub("[^%w_]", "_")) end

-- chronicle: notable deeds of the player's army, shown after each victory and from the menu
function bfw.chron(text)
  local cur = wml.variables.bfw_chron_scn
  wml.variables.bfw_chron_scn = (cur and cur ~= "" and (cur .. "\n") or "") .. "• " .. text
  if player_side(1) then bfw.hq_mark("chron", true) end
end

-- «Штаб ●» in the long-press menu: the menu label is "Штаб$bfw_hq_mark" (the engine fills in the variable each time
-- it draws the menu), so the marker costs one variable and survives save/load. Kinds: new chronicle lines
-- (bfw_hq_new_chron), new heroes in the Hall (bfw_hq_new_hall); opening that tab of the Штаб clears it.
function bfw.hq_mark(kind, on)
  local var = "bfw_hq_new_" .. kind
  if on then wml.variables[var] = true else wml.variables[var] = nil end
  local m = (wml.variables.bfw_hq_new_chron or wml.variables.bfw_hq_new_hall) and " ●" or nil
  if wml.variables.bfw_hq_mark ~= m then wml.variables.bfw_hq_mark = m end
end

-- short white flash on a unit (its level-in animation)
local function flash(u)
  wesnoth.wml_actions.animate_unit { flag = "levelin", T.filter { id = u.id } }
end

-- ===================================================================
-- Resistance cap: permanent bonuses (vet traits, personality, medals, relics, trophies,
-- scars, heirlooms, AMLA paths) add up, but at most +25 points over the fighter's own
-- resistance and never past 70%. The excess is taken back by one corrective object,
-- recomputed whenever something permanent changes (no save migration needed).
-- ===================================================================
-- to-hit bonuses sharing id bfw_aim: only the strongest applies (no max_value: the engine would clamp
-- every chance_to_hit in the fight to the lowest max_value, including 100% items of other add-ons)
local AIM_NOTE, rescap, rescap_cheap, TRAITS, TROPHIES, give_trait, give_trophy, has_object, side1_units   -- used after the scope below
do   -- scope: Resistance cap: permanent bonuses (vet traits, personality,  (keeps the main chunk under Lua's 200-locals limit)
AIM_NOTE = "Прибавки меткости (наводчик, хрустальный лук, орден зоркого глаза, пристрелка, побратим, метка цели) не складываются: действует самая сильная."

local RES_TYPES = { "blade", "pierce", "impact", "fire", "cold", "arcane" }
local RES_BONUS_CAP, RES_MIN_TAKEN = 25, 30
local PRISTINE = {}

local function pristine_res(u)
  local var = u.variation or ""
  local key = u.type .. "|" .. var .. "|" .. (u.gender or "")
  if PRISTINE[key] then return PRISTINE[key] end
  -- a bare copy of the type: no name, no random traits, fixed gender (no RNG involved).
  -- Lua has no access to movetype resistances, so a throwaway unit is still needed; a fixed id and
  -- underlying_id keep it from consuming the scenario's unit id counter (no id drift, undo/replay safe).
  -- It is never placed, so the duplicate underlying_id is harmless.
  local ok, p = pcall(wesnoth.units.create, { type = u.type, gender = u.gender, variation = var ~= "" and var or nil,
    id = "bfw_pristine", underlying_id = 999999937,
    random_traits = false, random_gender = false, generate_name = false, name = "-" })
  if not ok or not p then return nil end
  local r = wml.get_child(p.__cfg, "resistance") or {}
  local t = {}
  for _, k in ipairs(RES_TYPES) do t[k] = tonumber(r[k]) or 100 end
  PRISTINE[key] = t
  return t
end

-- patch 0022: temporary effects (duration turn / turn end / scenario: spells, potions, orders,
-- road decisions) are not part of the cap. The cap is computed on a copy of the unit without them.
local TEMP_DURATIONS = { "turn", "turn end", "scenario" }

-- WesMart shop items are not BforW sources either: their objects have ids cs*_ (cs_armor..., cs_artifact_...,
-- csar_..., csws_..., cswo_...) or, for the armor's resistance part, no id and the key cs_type=armor.
local function wesmart_mod(m)
  local id = tostring(m.id or "")
  return id:match("^cs[%a]*_") ~= nil or tostring(m.cs_type or "") ~= ""
end

local function permanent_res(u)
  local ok, c = pcall(function()
    local cl = u:clone()
    for _, d in ipairs(TEMP_DURATIONS) do wesnoth.units.remove_modifications(cl, { duration = d }) end
    -- drop WesMart objects by exact keys (one rebuild per distinct id / cs_type value)
    local mods = wml.get_child(cl.__cfg, "modifications")
    local ids, types = {}, {}
    if mods then
      for i = 1, #mods do
        local kind, m = mods[i][1], mods[i][2]
        if kind == "object" and wesmart_mod(m) then
          local id, ct = tostring(m.id or ""), tostring(m.cs_type or "")
          if id ~= "" then ids[#ids + 1] = id else types[#types + 1] = ct end
        end
      end
    end
    local done = {}
    for _, id in ipairs(ids) do
      if not done["i" .. id] then done["i" .. id] = true wesnoth.units.remove_modifications(cl, { id = id }) end
    end
    for _, ct in ipairs(types) do
      if not done["t" .. ct] then done["t" .. ct] = true wesnoth.units.remove_modifications(cl, { cs_type = ct }) end
    end
    return cl
  end)
  if ok and c then return wml.get_child(c.__cfg, "resistance") or {} end
  return wml.get_child(u.__cfg, "resistance") or {}
end

-- cheap signature of the permanent modifications (count + id lengths) and the type
local function perm_signature(u)
  local mods = wml.get_child(u.__cfg, "modifications")
  local n, h = 0, 0
  if mods then
    for i = 1, #mods do
      local m = mods[i][2]
      local d = tostring(m.duration or "")
      if d == "" or d == "forever" then
        n = n + 1
        local id = tostring(m.id or mods[i][1])
        h = (h * 31 + #id + (id:byte(1) or 0) + (id:byte(-1) or 0)) % 1000003
      end
    end
  end
  -- "w": the cap ignores WesMart objects (older saves carry a signature without it and get recomputed once)
  return "w|" .. u.type .. "|" .. tostring(u.variation or "") .. "|" .. n .. "|" .. h
end

function bfw.rescap(u, cheap)
  if not u or not u.valid or u.side ~= 1 or not player_side(1) or charmed(u) then return end
  if cheap and u.variables.bfw_rescap_sig == perm_signature(u) then return end
  local base = pristine_res(u)
  if not base then return end
  local cur = permanent_res(u)
  local old = u.variables.bfw_rescap or {}
  local fix, any, same = {}, false, true
  for _, k in ipairs(RES_TYPES) do
    local prev = tonumber(old[k]) or 0
    local bonus = base[k] - ((tonumber(cur[k]) or 100) - prev)   -- bonus without the old correction
    local allowed = math.min(RES_BONUS_CAP, math.max(0, base[k] - RES_MIN_TAKEN))
    local f = bonus > allowed and (bonus - allowed) or 0
    if f > 0 then fix[k] = f any = true end
    if f ~= prev then same = false end
  end
  if same then
    u.variables.bfw_rescap_sig = perm_signature(u)
    return
  end
  local moves, atk = u.moves, u.attacks_left
  wesnoth.units.remove_modifications(u, { id = "bfw_rescap" })
  u.variables.bfw_rescap = nil
  if any then
    wesnoth.units.add_modification(u, "object", { id = "bfw_rescap", name = "Предел стойкости", duration = "forever", take_only_once = false,
      description = "Прибавки к сопротивлениям от наград и даров похода складываются не больше чем до +25% к природной стойкости бойца и не выше 70%. Лишнее не действует. Вещи из лавки в этот предел не входят.",
      T.effect { apply_to = "resistance", replace = false, T.resistance(fix) } })
    u.variables.bfw_rescap = fix
    hint_once("bfw_hint_rescap", u)
  end
  u.moves = moves
  u.attacks_left = atk
  u.variables.bfw_rescap_sig = perm_signature(u)
end
-- movement cap (design review): personal movement bonuses (veteran trait, cloak trophy, wind medal, relics)
-- add up to at most +2; the excess is taken back by one corrective object, recomputed with the resistance cap
-- (only when the permanent modifications changed). Army-wide doctrines and fates are not personal and not counted.
local MOVE_CAP = 2
local MOVE_SRC = { bfw_vet_tireless = true, bfw_trophy_cloak = true, bfw_medal_wind = true,
  bfw_relic_ring = true, bfw_relic_windcharm = true, bfw_relic_stone = true }
function bfw.movecap(u)
  if not u or not u.valid or u.side ~= 1 or not player_side(1) or charmed(u) then return end
  local mods = wml.get_child(u.__cfg, "modifications")
  local sum = 0
  if mods then
    for i = 1, #mods do
      local m = mods[i][2]
      if MOVE_SRC[tostring(m.id or "")] then
        for e in wml.child_range(m, "effect") do
          if e.apply_to == "movement" then sum = sum + (tonumber(e.increase) or 0) end
        end
      end
    end
  end
  local fix = sum > MOVE_CAP and (sum - MOVE_CAP) or 0
  if fix == (tonumber(u.variables.bfw_movecap) or 0) then return end
  local moves, atk = u.moves, u.attacks_left
  wesnoth.units.remove_modifications(u, { id = "bfw_movecap" })
  u.variables.bfw_movecap = nil
  if fix > 0 then
    wesnoth.units.add_modification(u, "object", { id = "bfw_movecap", name = "Предел скорости", duration = "forever", take_only_once = false,
      description = "Прибавки к передвижению от черт, наград и вещей бойца складываются не больше чем до +2. Лишнее не действует.",
      T.effect { apply_to = "movement", increase = -fix } })
    u.variables.bfw_movecap = fix
  end
  u.moves = math.min(moves, u.max_moves)
  u.attacks_left = atk
  u.variables.bfw_rescap_sig = perm_signature(u)
end
local _rescap0 = bfw.rescap
function bfw.rescap(u, cheap)
  local sig0 = u and u.valid and u.variables.bfw_rescap_sig
  _rescap0(u, cheap)
  if u and u.valid and (not cheap or u.variables.bfw_rescap_sig ~= sig0) then bfw.movecap(u) end
end

function rescap(u) pcall(bfw.rescap, u) end
function rescap_cheap(u) pcall(bfw.rescap, u, true) end

TRAITS = {
  { id = "bfw_vet_bloodthirsty", name = "кровожадный", female_name = "кровожадная",
    description = "Вкус победы сделал бойца опасным: +15% к урону в ближнем бою, но −4 к здоровью.",
    ok = function(u) return has_range(u, "melee") end,
    effects = { T.effect { apply_to = "attack", range = "melee", T.set_specials { mode = "append", T.damage { id = "bfw_honor", name = "доблесть", description = "+15% к урону в ближнем бою. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.15 } } },
                T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_vet_careful", name = "осторожный", female_name = "осторожная",
    description = "Боец научился беречь себя: +8 к здоровью, но −10% к урону в ближнем бою.",
    ok = function(u) return true end,
    effects = { T.effect { apply_to = "hitpoints", increase_total = 8, increase = 8 },
                T.effect { apply_to = "attack", range = "melee", increase_damage = "-10%" } } },
  { id = "bfw_vet_keen", name = "зоркий", female_name = "зоркая",
    description = "Глаз набит: +15% к урону дальних атак.",
    ok = function(u) return has_range(u, "ranged") end,
    effects = { T.effect { apply_to = "attack", range = "ranged", T.set_specials { mode = "append", T.damage { id = "bfw_honor", name = "доблесть", description = "+15% к урону дальних атак. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.15 } } } } },
  { id = "bfw_vet_tireless", name = "неутомимый", female_name = "неутомимая",
    description = "Походы закалили ноги: +1 к передвижению.",
    ok = function(u) return true end,
    effects = { T.effect { apply_to = "movement", increase = 1 } } },
  { id = "bfw_vet_tough", name = "закалённый", female_name = "закалённая",
    description = "Шрамы — лучшая броня: +5 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону.",
    ok = function(u) return true end,
    effects = { T.effect { apply_to = "hitpoints", increase_total = 5, increase = 5 },
                T.effect { apply_to = "resistance", replace = false,
                           T.resistance { blade = -5, pierce = -5, impact = -5 } } } },
}

TROPHIES = {
  { id = "bfw_trophy_blade", name = "Клинок вожака", image = "items/sword-holy.png",
    description = "Оружие поверженного вожака: +2 к урону атак ближнего боя.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = 2 } } },
  { id = "bfw_trophy_amulet", name = "Амулет вожака", image = "items/ankh-necklace.png",
    description = "Старый оберег: +10 к здоровью.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = 10, increase = 10 } } },
  { id = "bfw_trophy_cloak", name = "Плащ гонца", image = "items/cloak-green.png",
    description = "Лёгкий дорожный плащ: +1 к передвижению.",
    effects = { T.effect { apply_to = "movement", increase = 1 } } },
  { id = "bfw_trophy_armor", name = "Доспех вожака", image = "items/armor.png",
    description = "Добротная броня: +10% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "resistance", replace = false,
                           T.resistance { blade = -10, pierce = -10, impact = -10 } } } },
  { id = "bfw_trophy_horn", name = "Боевой рог", image = "items/ornate1.png",
    description = "Звук этого рога поднимает дух: соседние союзники попадают в ближнем бою на 10% чаще.",
    effects = { T.effect { apply_to = "new_ability", T.abilities {
      T.chance_to_hit { id = "bfw_warcry", name = "боевой клич", female_name = "боевой клич",
        description = "Соседние союзники попадают в ближнем бою на 10% чаще (только пока шанс попасть ниже 80%).",
        add = 10, cumulative = false, affect_self = false, affect_allies = true,
        T.filter_base_value { less_than = 80 },
        T.affect_adjacent {}, T.filter_student { T.filter_weapon { range = "melee" } } } } } } },
}

-- content C1: trophies II (lua/bfw_more_data.lua): kin trophies (fam), awakening after 4 kills of that kin
for _, t in ipairs(TROPHIES) do t.description = t.description .. "\n\nПробуждение: сразить 8 врагов (в коротких кампаниях меньше)." end
if BFW_MORE and BFW_MORE.trophies then
  for _, t in ipairs(BFW_MORE.trophies) do
    local x = {}
    for k, v in pairs(t) do x[k] = v end
    x.awake, x.awake_def = nil, t.awake
    if not t.noart then x.image = "misc/bfw/icons/" .. t.icon .. ".png" end
    x.description = t.description .. "\n\nПробуждение: сразить 4 " .. (BFW_MORE.FAMILY_GEN[t.fam] or "врагов") .. "."
    TROPHIES[#TROPHIES + 1] = x
  end
end
bfw.TROPHIES = TROPHIES
-- the map overlay of a trophy (no own art yet: the generic gear marker)
function bfw.trophy_ov(t)
  return t.noart and "misc/bfw/relic.png" or ("misc/bfw/ov/" .. t.id:gsub("^bfw_", "") .. ".png")
end
-- weighted pick: weight 3, or 1 for things the army found in its previous campaign (BforW_Meta memory, bfw_hall.lua)
function bfw.c1_wpick(list, last)
  last = last or ""
  if last == "" then return list[mathx.random(1, #list)] end   -- no memory: the old uniform pick (same RNG use)
  local w, total = {}, 0
  for i, x in ipairs(list) do
    w[i] = last:find(x.id, 1, true) and 1 or 3
    total = total + w[i]
  end
  if total == 0 then return nil end
  local r = mathx.random(1, total)
  for i, x in ipairs(list) do r = r - w[i] if r <= 0 then return x end end
  return list[#list]
end

function give_trait(u)
  if outsider(u) then return end   -- balance r11: the veteran trait takes no «отличие» slot
  local pool = {}
  for _, t in ipairs(TRAITS) do
    if t.ok(u) then pool[#pool + 1] = t end
  end
  if #pool == 0 then return end
  local t = pool[mathx.random(1, #pool)]
  local cfg = { id = t.id, name = t.name, female_name = t.female_name, description = t.description }
  for _, e in ipairs(t.effects) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "trait", cfg)
  u.variables.bfw_vet = t.id
  rescap(u)
  label(u, "Черта ветерана: " .. g(u, t.name, t.female_name or t.name))
  hint_once("bfw_hint_trait", u)
end

-- the title trait (id bfw_title_<race>); balance r11: its damage special has the one id bfw_title for every race
-- (titles and heirloom «память» never stack: the strongest applies). Older saves: rebuilt once (bfw_bal_v, refresh_gear).
function bfw.title_trait(race)
  local word = RACE[race]
  local name = "гроза " .. word
  return { id = "bfw_title_" .. race, name = name,
    description = "Этот боец сразил немало " .. word .. ": +15% к урону против них.",
    T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.damage { id = "bfw_title", unique_id = "bfw_title_" .. race, name = name,
        description = "+15% к урону против " .. word .. ". Не складывается с другим титулом и памятью наследия: действует больший бонус.", multiply = 1.15,
        T.filter_opponent { race = race } } } },
    overlay("misc/bfw/ov/title.png") }, name
end

local function give_title(u, race)
  if outsider(u) then return end
  if not bfw.slot_free(u) then bfw.slot_glory(u) return end   -- «Отличия»: no room for a title -> glory
  local cfg, name = bfw.title_trait(race)
  wesnoth.units.add_modification(u, "trait", cfg)
  flash(u)
  bfw.chron_v("title", u, { x = name })
  bfw.glory(1)
  u.variables.bfw_titles = (u.variables.bfw_titles or 0) + 1
  label(u, "Титул: " .. name, "#ff9040")
  if bfw.moment then bfw.moment(u, "title") end
  if bfw.say then bfw.say(bfw_uname(u) .. " получает титул «" .. name .. "».", "#ff9040") end
  hint_once("bfw_hint_title", u)
end

function give_trophy(u, dead)
  if outsider(u) or u.variables.bfw_trophy or u.side ~= 1 then return end
  -- «Отличия»: a full winner leaves the trophy to a neighbour with a free slot, else it becomes glory
  local winner
  if not bfw.slot_free(u) then
    winner = u
    u = bfw.slot_heir(u, "bfw_trophy")
    if not u then bfw.slot_glory(winner) return end
  end
  local taken = wml.variables.bfw_trophies or ""
  local kin, gen = {}, {}
  local has_cry = u:matches { ability = "bfw_warcry" }
  local fam = dead and BFW_MORE and BFW_MORE.FAMILY and BFW_MORE.FAMILY[dead.race]
  for _, t in ipairs(TROPHIES) do
    if not taken:find(t.id, 1, true) and not (has_cry and t.id == "bfw_trophy_horn") then
      if t.fam and t.fam == fam then kin[#kin + 1] = t elseif not t.fam then gen[#gen + 1] = t end
    end
  end
  -- content C1: 75% a trophy of the fallen leader's kin, else the generic five, else any left
  local pool = gen
  if #kin > 0 and (#gen == 0 or roll_hash(wesnoth.scenario.id .. ":trophyfam:" .. tostring(dead and dead.id)) % 100 < 75) then pool = kin end
  if #pool == 0 then
    for _, t in ipairs(TROPHIES) do if not taken:find(t.id, 1, true) and not (has_cry and t.id == "bfw_trophy_horn") then pool[#pool + 1] = t end end
  end
  if #pool == 0 then return end
  local t = bfw.c1_wpick(pool, bfw.meta_last and bfw.meta_last("trophy"))
  wml.variables.bfw_trophies = taken .. "," .. t.id
  u.variables.bfw_trophy = t.id
  -- r6 awakening: the kill that brought the trophy does not count. Until patch 0088 the counters started at -1, which
  -- only the killer's own count of that kill made up: a neighbour heir (full winner) or a kin trophy from the fallback
  -- pool (another kin than the fallen leader's) needed one kill more. Now 0, and gear_awaken_kill skips that one kill
  -- for the killer (bfw.trophy_fresh). Holders from older saves keep their stored counters.
  u.variables.bfw_tk = 0
  u.variables.bfw_tfk = t.fam and 0 or nil
  bfw.trophy_fresh = { unit = u.id, dead = dead and dead.id }
  local cfg = { id = t.id, name = t.name, description = t.description, image = t.image, duration = "forever" }
  for _, e in ipairs(t.effects) do cfg[#cfg + 1] = e end
  cfg[#cfg + 1] = overlay(bfw.trophy_ov(t))
  wesnoth.units.add_modification(u, "object", cfg)
  rescap(u)
  if bfw.chron_v then bfw.chron_v("trophy", u, { x = t.name }) end
  if bfw.moment then bfw.moment(u, "trophy") end
  if bfw.say then bfw.say(bfw_uname(u) .. " получает трофей «" .. t.name .. "».", "#ffd080") end
  wesnoth.wml_actions.message { speaker = "narrator", image = popup_image(t.image, t.id),
    caption = "Трофей — " .. t.name, message = "Над телом поверженного врага найден трофей."
      .. (winner and (" У победителя уже три отличия, и трофей достаётся бойцу по имени " .. bfw_uname(u) .. ".") or "")
      .. "\n\n" .. bfw.pace_text(t.description) .. bfw.gear_tail() }
end

function bfw.on_die()
  local c = wesnoth.current.event_context
  if c.x1 then
    local d = wesnoth.units.get(c.x1, c.y1)
    local kk = c.x2 and wesnoth.units.get(c.x2, c.y2)
    if kk and d and kk.id == d.id then kk = nil end
    -- balance Д5: an enemy fighter's death makes this a fought battle even without an attack event (spells, the
    -- leader killed by magic on turn 1); walls and other harmless objects do not count
    if d and wesnoth.sides.is_enemy(1, d.side) and d.race ~= "mechanical" and d.level > 0 and #d.attacks > 0 then
      wml.variables.bfw_scn_fought = true
    end
    if d then bfw.on_any_death(d, kk) end
  end
  if not (c.x1 and c.x2) then return end
  local dead = wesnoth.units.get(c.x1, c.y1)
  local k = wesnoth.units.get(c.x2, c.y2)
  if k and dead and k.id == dead.id then k = nil end
  if not dead or not k then return end
  if not player_side(k.side) or not wesnoth.sides.is_enemy(k.side, dead.side) then return end
  -- walls, quintains, wagons and other harmless objects do not count as kills
  if dead.race == "mechanical" or dead.level == 0 or #dead.attacks == 0 then return end
  -- temporary helpers and dominated enemies earn no kills, traits, titles, trophies or glory
  if outsider(k) or charmed(dead) then
    bfw.kill_extras(k, dead)   -- a champion's relic still drops (to a neighbour); no glory, no trophy
    bfw.pursuit(k, c)
    return
  end
  local v = k.variables
  local n = (v.bfw_kills or 0) + 1
  v.bfw_kills = n
  if n == 4 and not v.bfw_vet then give_trait(k) end
  local r = dead.race
  if RACE[r] and r ~= k.race then
    local key = "bfw_race_" .. r
    local rn = (v[key] or 0) + 1
    v[key] = rn
    if rn == 5 and (v.bfw_titles or 0) < 2 then give_title(k, r) end
  end
  if dead.canrecruit then give_trophy(k, dead) end
  bfw.kill_extras(k, dead)
  bfw.pers_kill(k)
  bfw.pursuit(k, c)
end

-- mainline advancements the mod switches on; AI sides should keep their stock rosters
local function set(...) local s = {} for _, v in ipairs({...}) do s[v] = true end return s end
MOD_EXTRA = {
  ["Javelineer"] = set("Halberdier", "Royal Guard"), ["Dwarvish Miner"] = set("Dwarvish Thunderer"),
  ["Merman Brawler"] = set("Merman Warrior"), ["Dune Blademaster"] = set("Dune Paragon"),
  ["Inferno Drake"] = set("Armageddon Drake"), ["Dwarvish Runemaster"] = set("Dwarvish Arcanister"),
  ["Dwarvish Fighter"] = set("Dwarvish Runesmith"), ["Wolf"] = set("Great Wolf"), ["Great Wolf"] = set("Direwolf"),
  ["Troll Whelp"] = set("Troll Shaman"), ["Lich"] = set("Ancient Lich"), ["Skeleton"] = set("Death Squire"),
  ["Revenant"] = set("Death Knight"), ["Wose"] = set("Wose Shaman"), ["Saurian Skirmisher"] = set("Saurian Spearthrower"),
}

-- AI / non-player sides never take BforW branches (keeps them a surprise and keeps campaigns' enemy rosters intact)
function bfw.on_pre_advance()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  if player_side(u.side) then bfw.strip_foreign_hero_types(u) bfw.relink(u) return end
  bfw.strip_mod_options(u)
end

-- mod options a campaign may clobber with its own [modify_unit_type] set_advances_to (whichever modification applies
-- last would win): Eastern Invasion sets Ogre -> Great Ogre. A player's unit gets the missing options back right
-- before it advances, so the choice no longer depends on the order the add-on and the campaign are applied in.
bfw.RELINK = { ["Ogre"] = { "BFW Ogre Maneater", "BFW Ogre Warden" } }
function bfw.relink(u)
  local want = bfw.RELINK[u.type]
  if not want then return end
  bfw.offer_clear(u, "bfw_relink_offer")
  local have, add = {}, {}
  for _, t in ipairs(u.advances_to) do have[t] = true end
  for _, t in ipairs(want) do
    if not have[t] and wesnoth.unit_types[t] then add[#add + 1] = t end
  end
  if #add > 0 then bfw.offer_once(u, "bfw_relink_offer", table.concat(add, ",")) end
end

-- One-advancement offers. An [object] with a stable id whose new_advancement adds unit types or AMLA options for the
-- coming advancement only. The engine re-applies every object on a type change (unit::advance_to), so an offer left
-- on the unit would follow it into its new type (an Ogre that became a Maneater kept Maneater/Warden as advances_to
-- and lost its masteries for the rest of the scenario). bfw.on_post_advance removes every offer right after the
-- advancement, the prestart sweep (end of this file) on every unit, and bfw.offer_once replaces an older copy.
-- Users: bfw.relink (bfw_relink_offer), lua/bfw_legend.lua (bfw_asc_offer), hidden branches (bfw_hb_offer).
bfw.OFFER_IDS = { "bfw_relink_offer", "bfw_asc_offer", "bfw_hb_offer" }
local function has_offer(u, id)
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return false end
  for o in wml.child_range(mods, "object") do
    if o.id == id then return true end
  end
  return false
end
-- remove the offer object `only` (or every known offer); true if something was removed
function bfw.offer_clear(u, only)
  local done = false
  for _, id in ipairs(only and { only } or bfw.OFFER_IDS) do
    if has_offer(u, id) then
      wesnoth.units.remove_modifications(u, { id = id })
      done = true
    end
  end
  return done
end
-- what: "Type A,Type B" (new advances_to entries) or a list of [advancement] tables (AMLA options)
function bfw.offer_once(u, id, what)
  bfw.offer_clear(u, id)
  local eff = { apply_to = "new_advancement" }
  if type(what) == "string" then
    eff.types = what
  else
    for _, a in ipairs(what) do eff[#eff + 1] = T.advancement(a) end
  end
  wesnoth.units.add_modification(u, "object", { id = id, silent = true, duration = "scenario", take_only_once = false,
    T.effect(eff) })
end
-- post advance (event bfw_offer_post_advance, priority 50: before the other post advance handlers)
function bfw.on_post_advance()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u then bfw.offer_clear(u) end
end

-- hero types: only the named hero may take them (e.g. Kapou'e's Great Khan, wired for Orcish Ruler under SotBE)
bfw.HERO_TYPES = { ["BFW Kapoue Great Khan"] = "Kapou'e" }
function bfw.strip_foreign_hero_types(u)
  local list = {}
  for _, t in ipairs(u.advances_to) do
    if bfw.HERO_TYPES[t] and bfw.HERO_TYPES[t] ~= u.id then list[#list + 1] = t end
  end
  -- never strip every option (the unit would fall back to its AMLA)
  if #list > 0 and #list < #u.advances_to then
    wesnoth.units.add_modification(u, "object", { silent = true, duration = "scenario",
      T.effect { apply_to = "remove_advancement", types = table.concat(list, ",") } })
  end
end

-- remove every "BFW " option and every mod-enabled mainline option (MOD_EXTRA, incl. the bfw_xlink.lua
-- cross-links) from the unit's next advancement; used for AI sides and for story-locked heroes (bfw.hero_lock)
function bfw.strip_mod_options(u)
  local extra = MOD_EXTRA[u.type] or {}
  local list = {}
  for _, t in ipairs(u.advances_to) do
    if t:sub(1, 4) == "BFW " or extra[t] then list[#list + 1] = t end
  end
  -- never strip every option, unless the stock type had none (then it falls back to its AMLA)
  local raw = wesnoth.unit_types[u.type] and wesnoth.unit_types[u.type].__cfg.advances_to
  local stock_null = raw == nil or raw == "" or raw == "null"
  if #list > 0 and (#list < #u.advances_to or stock_null) then
    wesnoth.units.add_modification(u, "object", { silent = true, duration = "scenario",
      T.effect { apply_to = "remove_advancement", types = table.concat(list, ",") } })
  end
end

-- Heir to the Throne: winter power and Knalga's blessing (covers units on the map and on the recall list)
local WINTER_TYPES = { ["BFW Frost Mage"]=true, ["BFW Frost Archmage"]=true, ["BFW Stormcaller"]=true,
  ["BFW Storm Mistress"]=true, ["BFW Tidecaller"]=true, ["BFW Sea Witch"]=true, ["BFW Storm Priestess"]=true,
  ["BFW Ice Warden"]=true }   -- L3P: the ice-armoured frost mage (specs_l3paths.WINTER_ADD)

function has_object(u, id)
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return false end
  for o in wml.child_range(mods, "object") do if o.id == id then return true end end
  return false
end

local function winter_power(u)
  if WINTER_TYPES[u.type] and not has_object(u, "bfw_winter_power") then
    wesnoth.units.add_modification(u, "object", { id = "bfw_winter_power", duration = "scenario", silent = true,
      T.effect { apply_to = "attack", range = "ranged", increase_attacks = 1 } })
    return true
  end
  return false
end

-- called on post advance / unit placed in HttT: late arrivals and fresh frost/storm adepts get the winter bonus too
function bfw.h2tt_unit()
  undoable()
  if wml.variables.bfw_winter_now ~= wesnoth.scenario.id then return end
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and u.side == 1 then winter_power(u) end
end

function side1_units()
  local list = wesnoth.units.find_on_map { side = 1 }
  for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do list[#list + 1] = u end
  return list
end

function bfw.h2tt_prestart()
  local tod = wml.variables["bm_tod.id"] or ""
  local winter = tostring(tod):find("winter", 1, true) ~= nil
  local kr = wml.variables.bm_knalgans_resurged
  local knalga = (kr == true or kr == "yes") and not wml.variables.bfw_knalga_bonus
  wml.variables.bfw_winter_now = winter and wesnoth.scenario.id or nil
  if not winter and not knalga then return end
  local shown = false
  for _, u in ipairs(side1_units()) do
    if winter and winter_power(u) then shown = true end
    if knalga and u.race == "dwarf" then
      wesnoth.units.add_modification(u, "object", { id = "bfw_knalga_blessing", silent = true,
        T.effect { apply_to = "hitpoints", increase_total = 4, heal_full = true } })
    end
  end
  if knalga then wml.variables.bfw_knalga_bonus = true end
  if winter and shown then
    hint_once("bfw_hint_winter")
  end
end
end   -- scope: Resistance cap: permanent bonuses (vet traits, personality, 

-- ===================================================================
-- Intercept: polearm fighters strike an enemy that steps next to them
-- ===================================================================
do   -- scope: Intercept: polearm fighters strike an enemy that steps next  (keeps the main chunk under Lua's 200-locals limit)
local POLEARMS = { spear = true, pike = true, halberd = true, halberd2 = true, lance = true,
  trident = true, trident2 = true, glaive = true, javelin = true }

local function polearm_damage(u)
  local best, name = 0, nil
  for _, a in ipairs(u.attacks) do
    if a.range == "melee" and a.type == "pierce" and POLEARMS[a.name] and a.damage > best then best, name = a.damage, a.name end
  end
  return best, name
end

local function interceptors(x, y)
  return wesnoth.units.find_on_map { ability = "bfw_intercept", T.filter_adjacent { x = x, y = y } }
end

function bfw._icpt_any(mover, x, y, candidates)
  local key = wesnoth.current.turn .. ":" .. wesnoth.current.side
  for _, i in ipairs(candidates or interceptors(x, y)) do
    if player_side(i.side) and wesnoth.sides.is_enemy(i.side, mover.side) and i.variables.bfw_icpt ~= key
        and not i.status.petrified and mover.hitpoints > 1 and polearm_damage(i) > 0 then return true end
  end
  return false
end

function bfw.on_enter_hex()
  local c = wesnoth.current.event_context
  -- the mover may not have entered the hex (e.g. passing through an ally): check where it really is
  if not c.unit_x or c.unit_x ~= c.x1 or c.unit_y ~= c.y1 then undoable() return end
  local mover = wesnoth.units.get(c.unit_x, c.unit_y)
  if not mover or mover.canrecruit or (mover.role and mover.role ~= "") then undoable() return end
  -- Keep engine order for synced rolls. Only the candidate list is shared within this step.
  local candidates = interceptors(c.x1, c.y1)
  if not bfw._icpt_any(mover, c.x1, c.y1, candidates) then undoable() return end
  local key = wesnoth.current.turn .. ":" .. wesnoth.current.side
  for _, i in ipairs(candidates) do
    if player_side(i.side) and wesnoth.sides.is_enemy(i.side, mover.side) and i.variables.bfw_icpt ~= key
        and not i.status.petrified and mover.hitpoints > 1 then
      local base, wname = polearm_damage(i)
      if base > 0 then
        i.variables.bfw_icpt = key
        sfx("bfw/intercept.ogg")
        local hit = 100 - wesnoth.units.defense_on(mover, { c.x1, c.y1 })
        local hits = mathx.random(1, 100) <= hit
        wesnoth.wml_actions.animate_unit { flag = "attack", hits = hits, with_bars = true,
          T.filter { id = i.id }, T.primary_attack { name = wname }, T.facing { x = c.x1, y = c.y1 },
          T.animate { flag = "defend", hits = hits, with_bars = true,
            T.filter { id = mover.id }, T.facing { x = i.x, y = i.y } } }
        if hits then
          local res = wesnoth.units.resistance_against(mover, "pierce")
          local dmg = math.max(1, math.floor(base * 0.5 * (100 - res) / 100 + 0.5))
          local before = mover.hitpoints
          mover.hitpoints = math.max(1, mover.hitpoints - dmg)
          -- the label shows the health really lost (never kills: the mover keeps 1 HP), not the computed damage
          label(mover, "перехват −" .. (before - mover.hitpoints), "#ff4040")
        else
          label(mover, "перехват: промах", "#c0c0c0")
        end
        hint_once("bfw_hint_intercept", mover)
        if mover.hitpoints <= 1 then return end
      end
    end
  end
end
end   -- scope: Intercept: polearm fighters strike an enemy that steps next 

-- ===================================================================
-- Relics: rare finds in villages; can be handed to a neighbour
-- ===================================================================
local RELIC_BY_ID, relic_reserved, relic_pool, relic_object, give_relic   -- used after the scope below
do   -- scope: Relics: rare finds in villages; can be handed to a neighbour (keeps the main chunk under Lua's 200-locals limit)
local RELICS = {
  { id = "bfw_relic_windcharm", name = "Оберег ветра", image = "items/necklace-stone.png",
    description = "Носитель проскальзывает мимо врагов, не задерживаясь в их зоне контроля. Но оберег тянет силы: −4 к здоровью.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.skirmisher { id = "skirmisher",
        name = "неуловимый", female_name = "неуловимая",
        description = "Этот боец не задерживается в зоне контроля врагов.", affect_self = true } } },
      T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_relic_branch", name = "Ветвь друида", image = "items/branch.png",
    description = "В лесу носитель становится невидим для врагов, пока не окажется рядом с ними. Зато на открытом месте он уязвимее: −5% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.hides { id = "ambush", name = "засада",
        female_name = "засада", description = "В лесу этого бойца не видно врагам, пока они не подойдут вплотную.",
        affect_self = true, T.filter_self { T.filter_location { terrain = "*^F*" } } } } },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 5, pierce = 5, impact = 5 } } } },
  { id = "bfw_relic_flask", name = "Фляга травника", image = "items/holy-water.png",
    description = "Носитель понемногу залечивает раны сам (+4 здоровья в начале хода) и излечивается от яда. Но настой притупляет руку: −10% к урону.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.regenerate { id = "bfw_relic_regen", poison = "cured",
        name = "самоисцеление", female_name = "самоисцеление",
        description = "В начале хода восстанавливает 4 здоровья и излечивается от яда.", value = 4, affect_self = true } } },
      T.effect { apply_to = "attack", increase_damage = "-10%" } } },
  { id = "bfw_relic_wraith", name = "Призрачный клинок", image = "items/sword-wraith.png",
    description = "Удары носителя в ближнем бою вытягивают жизнь из врага. Клинок холоден и лёгок: −10% к урону в ближнем бою.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = "-10%",
        T.set_specials { mode = "append", T.drains { id = "drains", name = "вытягивание", female_name = "вытягивание",
          description = "Атакующий восстанавливает половину нанесённого урона.", value = 50 } } } } },
  { id = "bfw_relic_flame", name = "Пламенный меч", image = "items/flame-sword.png",
    description = "Проклятая сталь: +25% к урону в ближнем бою, но носитель забывает об осторожности: −10% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = "25%" },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 10, pierce = 10, impact = 10 } } } },
  { id = "bfw_relic_hammer", name = "Рунный молот", image = "items/hammer-runic.png",
    description = "Руны ускоряют руку: +1 удар у атак ближнего боя, но каждый удар слабее (−20% к урону).",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_attacks = 1, increase_damage = "-20%" } } },
  { id = "bfw_relic_bow", name = "Хрустальный лук", image = "items/bow-crystal.png",
    description = "Дальние атаки носителя попадают на 10% чаще (не складывается с другими прибавками меткости). Хрупкая вещь требует бережного обращения: −4 к здоровью.",
    effects = { T.effect { apply_to = "attack", range = "ranged",
        T.set_specials { mode = "append", T.chance_to_hit { id = "bfw_aim", unique_id = "bfw_relic_aim", name = "меткость",
          description = "Эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIM_NOTE,
          add = 10, T.filter_base_value { less_than = 80 } } } },
      T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_relic_stone", name = "Каменный талисман", image = "items/talisman-stone.png",
    description = "Кожа носителя твердеет: +15% к сопротивлению режущему, колющему и крушащему урону. Но тяжесть даёт о себе знать: −1 к передвижению.",
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -15, pierce = -15, impact = -15 } },
      T.effect { apply_to = "movement", increase = -1 } } },
  { id = "bfw_relic_ring", name = "Кольцо гонца", image = "items/ring-silver.png",
    description = "+2 к передвижению (вместе с другими прибавками от черт, наград и вещей — не больше +2), но в спешке легко подставиться: −10% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "movement", increase = 2 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 10, pierce = 10, impact = 10 } } } },
  -- second wave (noart: no own overlay/icon yet -> generic overlay and the item picture)
  { id = "bfw_relic_bone", name = "Костяное ожерелье", image = "items/necklace-bone.png",
    description = "Соседние враги наносят на 10% меньше урона (не складывается с другими такими же устрашениями). Но от ожерелья веет холодом: −4 к здоровью.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.damage { id = "bfw_fear", name = "устрашение", female_name = "устрашение",
        description = "Соседние враги наносят на 10% меньше урона.", multiply = 0.9,
        affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent {} } } },
      T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_relic_dusk", name = "Перстень сумерек", image = "items/ring-red.png",
    description = "Ночью носитель невидим для врагов, пока они не подойдут вплотную. Но днём он скован: −10% к урону.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.hides { id = "bfw_relic_dusk", name = "сумерки", female_name = "сумерки",
        description = "Ночью этого бойца не видно врагам, пока они не подойдут вплотную.", affect_self = true,
        T.filter { T.filter_location { time_of_day = "chaotic" } } } } },
      T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_relic_dusk_day", name = "дневная скованность",
        description = "−10% к урону днём.", multiply = 0.9, T.filter_self { T.filter_location { time_of_day = "lawful" } } } } } } },
  { id = "bfw_relic_spear", name = "Копьё дозорного", image = "items/spear-fancy.png",
    description = "Атаки ближнего боя всегда бьют первыми, даже в защите. Но копьё тяжёлое: −1 к урону в ближнем бою.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = -1,
        T.set_specials { mode = "append", T.firststrike { id = "firststrike", name = "бьёт первым",
          description = "Эта атака всегда наносит удар первой, даже в защите." } } } } },
  { id = "bfw_relic_staff", name = "Посох странника", image = "items/staff-plain.png",
    description = "По лесу и холмам носитель идёт, как по дороге (1 очко движения за клетку). Но путь отнимает силы: −4 к здоровью.",
    effects = { T.effect { apply_to = "movement_costs", replace = true, T.movement_costs { forest = 1, hills = 1 } },
      T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_relic_orb", name = "Око провидца", image = "items/ball-blue.png",
    description = "Дальние атаки носителя в нападении попадают не реже чем в 60% случаев. Но взгляд прикован к дали: −10% к урону в ближнем бою.",
    effects = { T.effect { apply_to = "attack", range = "ranged", T.set_specials { mode = "append", T.chance_to_hit { id = "marksman",
        name = "меткий", description = "В нападении эта атака попадает не реже чем в 60% случаев.", value = 60, cumulative = true, active_on = "offense" } } },
      T.effect { apply_to = "attack", range = "melee", increase_damage = "-10%" } } },
  { id = "bfw_relic_fang", name = "Ядовитый клык", image = "items/dagger-poison.png",
    description = "Атаки ближнего боя отравляют врага. Но яд разъедает клинок: −15% к урону в ближнем бою.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = "-15%",
        T.set_specials { mode = "append", T.poison { id = "poison", name = "яд",
          description = "Отравленный враг теряет 8 здоровья в начале каждого своего хода, пока его не вылечат." } } } } },
  { id = "bfw_relic_torch", name = "Негасимый факел", image = "items/torch.png",
    description = "Носитель освещает всё вокруг: рядом с ним бьются как при более светлом времени суток. Но дым ест глаза: −10% к урону дальних атак.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.illuminates { id = "illumination", value = 25, max_value = 25, cumulative = false,
        name = "освещение", female_name = "освещение", affect_self = true,
        description = "Боец освещает всё вокруг: соседние бойцы сражаются как при более светлом времени суток." } } },
      T.effect { apply_to = "attack", range = "ranged", increase_damage = "-10%" } } },
}
-- content C1: relics II (lua/bfw_more_data.lua): themes, tiers, awakening conditions; the old 16 are theme "any"
if BFW_MORE and BFW_MORE.relics then
  for _, r in ipairs(BFW_MORE.relics) do
    local x = {}
    for k, v in pairs(r) do x[k] = v end
    x.awake, x.awake_def = nil, r.awake   -- relic_object reads .awake as «this definition is the awakened one»
    if not r.noart then x.image = "misc/bfw/icons/" .. r.icon .. ".png" end
    x.description = r.description .. "\n\nПробуждение: " .. r.wake.text .. "."
    RELICS[#RELICS + 1] = x
  end
end
RELIC_BY_ID = {}
for _, r in ipairs(RELICS) do RELIC_BY_ID[r.id] = r end
bfw.RELIC_BY_ID = RELIC_BY_ID

-- a relic carried by an enemy champion in this scenario is kept out of the village pool
function relic_reserved()
  local r = wml.variables.bfw_relic_res
  if r and r.scn == wesnoth.scenario.id then return r.id end
  return nil
end

-- relics nobody has found yet (and not carried by a champion right now)
function relic_pool()
  local taken = wml.variables.bfw_relics_taken or ""
  local res = relic_reserved()
  local pool = {}
  for _, r in ipairs(RELICS) do
    if not taken:find(r.id, 1, true) and r.id ~= res then pool[#pool + 1] = r end
  end
  return pool
end

-- the theme of the village at x,y (lua/bfw_more_data.lua THEME_OF; first match)
function bfw.relic_theme_at(x, y)
  local M = BFW_MORE
  if not (M and M.THEME_OF and x and y) then return nil end
  for _, row in ipairs(M.THEME_OF) do
    local ok, n = pcall(function() return #wesnoth.map.find { x = x, y = y, terrain = row[1] } end)
    if ok and n > 0 then return row[2] end
  end
  return nil
end
-- content C1: which relic of the pool a find gives. Special villages (not "road"): THEME_SHARE% from their theme;
-- weights: tier (common 3, rare 1), + CAMPAIGN_W for the campaign's theme, things found in the previous campaign
-- (BforW_Meta memory) a third. h = the find's roll_hash: no RNG call (the capture stays undoable).
function bfw.relic_pick(pool, h, x, y, theme)
  local M = BFW_MORE or {}
  theme = theme or bfw.relic_theme_at(x, y)
  local ok, c = pcall(function() return wesnoth.scenario.campaign end)
  local camp = M.CAMPAIGN_THEME and ok and type(c) == "table" and c.id and M.CAMPAIGN_THEME[tostring(c.id)]
  local last = bfw.meta_last and bfw.meta_last("relic") or ""
  local sub = pool
  -- the theme roll has its own hash: a village find already needs h % 100 < 5, so the same remainder against 60 made
  -- every special-village find (until patch 0088) a local-theme relic while any was left
  if theme and theme ~= "road" and roll_hash(tostring(h) .. ":theme") % 100 < (M.THEME_SHARE or 60) then
    local tl = {}
    for _, r in ipairs(pool) do if r.theme == theme then tl[#tl + 1] = r end end
    if #tl > 0 then sub = tl end
  end
  local tw = M.TIER_W or { 3, 1 }
  local w, total = {}, 0
  for i, r in ipairs(sub) do
    local x1 = tw[r.tier or 1] or 3
    if camp and r.theme == camp then x1 = x1 + (M.CAMPAIGN_W or 2) end
    if last:find(r.id, 1, true) then x1 = math.max(1, x1 // 3) end
    w[i] = x1
    total = total + x1
  end
  if total <= 0 then return sub[(h // 100) % #sub + 1] end
  local roll = (h // 100) % total
  for i, r in ipairs(sub) do
    roll = roll - w[i]
    if roll < 0 then return r end
  end
  return sub[#sub]
end

function relic_object(r)
  local cfg = { id = r.id, name = r.name, description = r.description, image = r.image, duration = "forever" }
  for _, e in ipairs(r.effects) do cfg[#cfg + 1] = e end
  local code = r.id:sub(1, 8) == "bfw_heir" and "heirloom" or r.id:gsub("^bfw_", "")
  local base = RELIC_BY_ID[r.id]
  if base and base.noart then
    cfg[#cfg + 1] = overlay("misc/bfw/relic.png")
  else
    cfg[#cfg + 1] = overlay("misc/bfw/ov/" .. code .. ((r.awake and code ~= "heirloom") and "_awake" or "") .. ".png")
  end
  return cfg
end

function give_relic(u, r, keep_moves)
  local full = u.moves == u.max_moves
  local before = u.moves
  wesnoth.units.add_modification(u, "object", relic_object(r))
  if keep_moves then u.moves = math.min(before, u.max_moves)
  elseif full then u.moves = u.max_moves end
  u.variables.bfw_relic = r.id
  u.variables.bfw_has_relic = true
  -- content C1: an awakening condition counts from now (a new carrier starts again)
  local base = RELIC_BY_ID[r.id]
  local wk = base and base.wake
  u.variables.bfw_rwb, u.variables.bfw_rv = nil, nil
  if wk and wk.c ~= "kills" and wk.c ~= "victories" then
    u.variables.bfw_rwb = bfw.hb_val and bfw.hb_val(u, wk.c) or (tonumber(u.variables[wk.c]) or 0)
  end
  rescap(u)
  flash(u)
end
bfw.give_relic, bfw.relic_pool, bfw.relic_object = give_relic, relic_pool, relic_object   -- the dev test campaign («Тест BforW → Выдать реликвию»)

-- deterministic pseudo-random number (no RNG call: the capture stays undoable)
function roll_hash(str)
  str = str .. ":" .. tostring(wml.variables.bfw_seed or "")
  local h = 5381
  for i = 1, #str do h = (h * 33 + str:byte(i)) % 2147483647 end
  return h
end

function bfw.on_capture()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  -- relics belong to the campaign army (side 1): a hotseat/temporary ally side (Liberty S06) would lose them
  if not u or u.side ~= 1 or not player_side(u.side) or u.variables.bfw_has_relic or outsider(u) or no_battle() then undoable() return end
  local promise = wml.variables.bfw_relic_promise
  local promised = promise and battle_no() >= promise
  if not promised and wml.variables.bfw_relic_scn == wesnoth.scenario.id then undoable() return end
  -- one roll per village and turn (no unit id: swapping who captures does not re-roll)
  local h = roll_hash(wesnoth.scenario.id .. ":relic:" .. wesnoth.current.turn .. ":" .. c.x1 .. "," .. c.y1)
  -- balance r11: 12% -> 5% per village (real-engine runs: 12–16 relics per 25-battle campaign)
  if not promised and h % 100 >= 5 then undoable() return end
  local taken = wml.variables.bfw_relics_taken or ""
  local pool = relic_pool()
  if #pool == 0 then
    wml.variables.bfw_relic_promise = nil
    undoable()
    return
  end
  -- patch 0100 (bal2 Д4): a promised find (cartographer, ruins) waits for a fighter who can take it — a free slot or a
  -- neighbour with one — before the promise and the scenario's find are spent (a full finder with nobody beside him
  -- turned the paid guarantee into 1 glory); a regular find no longer erases a promise for a later battle
  if promised and not bfw.slot_free(u) and not bfw.slot_heir(u, "bfw_has_relic") then
    label(u, "отличий уже три: обещанную реликвию возьмёт другой боец", "#c0c0c0")
    undoable()
    return
  end
  if promised then wml.variables.bfw_relic_promise = nil end
  local r = bfw.relic_pick(pool, h, c.x1, c.y1)
  wml.variables.bfw_relic_scn = wesnoth.scenario.id
  -- «Отличия»: a full finder hands it to a neighbour with a free slot; with nobody, it stays in the pool as glory
  local finder
  if not bfw.slot_free(u) then
    finder = u
    u = bfw.slot_heir(u, "bfw_has_relic")
    if not u then bfw.slot_glory(finder) return end
  end
  wml.variables.bfw_relics_taken = taken .. "," .. r.id
  give_relic(u, r)
  if bfw.chron_v then bfw.chron_v("relic", u, { x = r.name }) else bfw.chron(bfw_uname(u) .. " находит реликвию «" .. r.name .. "».") end
  if bfw.moment then bfw.moment(u, "relic") end
  if bfw.say then bfw.say(bfw_uname(u) .. " находит реликвию «" .. r.name .. "».", "#80c0ff") end
  bfw.glory(1)
  bfw.mark_gear(u)
  wesnoth.wml_actions.message { speaker = "narrator", image = popup_image(r.image, r.id), caption = "Реликвия — " .. r.name,
    message = (promised and "Обещанная находка: в этой деревне отряд ждала реликвия." or "В деревне нашлась старинная вещь.")
      .. (finder and (" У нашедшего уже три отличия, и реликвия достаётся бойцу по имени " .. bfw_uname(u) .. ".") or "")
      .. "\n\n" .. bfw.pace_text(r.description) .. bfw.gear_tail() }
  hint_once("bfw_hint_relic", u)
end

function bfw.relic_pass(u0)
  local c = wesnoth.current.event_context
  local u = u0 or (c.x1 and wesnoth.units.get(c.x1, c.y1))
  -- only on the owner's own turn (the «Боец» dialog can be opened by another local side in hotseat)
  if not u or not u.variables.bfw_has_relic or u.side ~= wesnoth.current.side then undoable() return end
  local r = bfw.relic_def(u.variables.bfw_relic)
  if not r then undoable() return end
  local stamp = wesnoth.scenario.id .. ":" .. wesnoth.current.turn
  if wml.variables["bfw_relic_moved_" .. r.id] == stamp then
    label(u, "реликвию уже передавали в этот ход", "#c0c0c0")
    undoable()
    return
  end
  local cands = {}
  for _, n in ipairs(wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } }) do
    if not n.variables.bfw_has_relic and not outsider(n) and bfw.slot_free(n) then cands[#cands + 1] = n end
  end
  if #cands == 0 then
    label(u, "рядом нет союзника без реликвии и со свободным отличием", "#c0c0c0")
    undoable()
    return
  end
  -- patch 0089: what a pass does to the awakening (the count is the carrier's own: bfw.relic_progress)
  local pr = bfw.relic_progress and { pcall(bfw.relic_progress, u, r.id) }
  local have, need, cond, awake
  if pr and pr[1] then have, need, cond, awake = pr[2], pr[3], pr[4], pr[5] end
  local note = ""
  if awake then
    note = "\n\nРеликвия уже пробуждена и останется пробуждённой у нового владельца."
  elseif need then
    note = "\n\nПробуждение (" .. cond .. "): у бойца по имени " .. bfw_uname(u) .. " — " .. have .. " из " .. need .. ". "
      .. "Счёт у каждого владельца свой и с вещью не переходит: новый начнёт с нуля"
      .. ((RELIC_BY_ID[r.id] and RELIC_BY_ID[r.id].wake and RELIC_BY_ID[r.id].wake.c ~= "kills") and "."
        or " (а если уже носил её, продолжит свой прежний счёт).")
  end
  local opts = {}
  for _, n in ipairs(cands) do
    local ut = wesnoth.unit_types[n.type]
    local np = ""
    if need and not awake then
      local ok, h2 = pcall(bfw.relic_progress, n, r.id)
      if ok and h2 then np = " · пробуждение " .. h2 .. "/" .. need end
    end
    opts[#opts + 1] = { image = n.__cfg.image or "", label = esc(tostring(n.name) ~= "" and tostring(n.name) or n.type),
      description = esc(bfw.class_name(n)) .. " · ур. " .. n.level .. " · отличия " .. bfw.slots_used(n) .. "/" .. bfw.SLOTS .. np
        .. (bfw.last_slot_note and esc(bfw.last_slot_note(n)) or "") }
  end
  opts[#opts + 1] = { label = "Отмена", description = "реликвия остаётся у бойца по имени " .. bfw_uname(u) }
  local i = gui.get_user_choice({ speaker = "narrator", image = r.image, caption = "Реликвия — " .. r.name,
    message = "Кому передать? Получателю нужно свободное отличие." .. note }, opts)
  local n = cands[i]
  if not n then undoable() return end
  wml.variables["bfw_relic_moved_" .. r.id] = stamp
  wesnoth.units.remove_modifications(u, { id = r.id })
  u.moves = math.min(u.moves, u.max_moves)
  u.variables.bfw_relic = nil
  u.variables.bfw_has_relic = nil
  rescap(u)
  give_relic(n, r, true)
  bfw.mark_gear(n)
  bfw.mark_gear(u)
  label(n, r.name, "#80c0ff")
end
end   -- scope: Relics: rare finds in villages; can be handed to a neighbour

-- ===================================================================
-- Pursuit (mounted fighters move again after a kill) and mentors
-- ===================================================================
local weapon_has_special   -- used after the scope below
do   -- scope: Pursuit (mounted fighters move again after a kill) and mento (keeps the main chunk under Lua's 200-locals limit)
function weapon_has_special(wcfg, id)
  local sp = wcfg and wml.get_child(wcfg, "specials")
  if not sp then return false end
  for i = 1, #sp do
    local tag = sp[i]
    if tag[2] and tag[2].id == id then return true end
  end
  return false
end

function bfw.pursuit(k, c)
  if wesnoth.current.side ~= k.side then return end
  if not weapon_has_special(wml.get_child(c, "second_weapon"), "bfw_pursuit") then return end
  if k.moves < 1 then
    k.moves = 1
    label(k, "преследование", "#ffd700")
    hint_once("bfw_hint_pursuit", k)
  end
end

-- WML splits lists, trims spaces and expands variables before comparing IDs.
local function plain_id(s)
  return not (s:find("[,$]") or s:find("^%s") or s:find("%s$"))
end

local function has_mentor(u, side, map, id_count)
  local id, race = u.id, u.race
  -- [filter_adjacent] tests IDs, even for clones. Keep WML semantics for ambiguous filters.
  if id_count[id] ~= 1 or id == "" or not plain_id(id) or not plain_id(race) or not (map and wesnoth.map and wesnoth.map.iter_adjacent) then
    for _, m in ipairs(wesnoth.units.find_on_map { side = side, race = race, level = "3-99",
        T.filter_adjacent { id = id } }) do
      if not m.status.petrified then return true end
    end
    return false
  end
  -- Only existence matters. A blank race attribute imposes no restriction.
  for x, y in wesnoth.map.iter_adjacent(map, u.x, u.y) do
    local m = wesnoth.units.get(x, y)
    if m and m.side == side then
      local level = m.level
      if level >= 3 and level <= 99 and (race == "" or m.race == race) and not m.status.petrified then return true end
    end
  end
  return false
end

function bfw.mentors()
  local side = wesnoth.current.side
  if not player_side(side) then return end
  -- One pass over all sides detects duplicate IDs without another search per student.
  local students, id_count = {}, {}
  for _, u in ipairs(wesnoth.units.find_on_map {}) do
    local id = u.id
    id_count[id] = (id_count[id] or 0) + 1
    if u.side == side then
      local level = u.level
      if level == 0 or level == 1 then students[#students + 1] = u end
    end
  end
  local map = wesnoth.current.map
  for _, u in ipairs(students) do
    if not u.status.petrified and u.experience < u.max_experience - 1 and has_mentor(u, side, map, id_count) then
      u.experience = u.experience + 1
      hint_once("bfw_hint_mentor", u)
    end
  end
end
end   -- scope: Pursuit (mounted fighters move again after a kill) and mento

-- ===================================================================
-- Road decisions: a small choice at the start of some scenarios
-- ===================================================================
local BUFF_EFFECTS, march_tire, narr, ai_enemy_sides, gold_cut, DECISIONS   -- used after the scope below
do   -- scope: Road decisions: a small choice at the start of some scenario (keeps the main chunk under Lua's 200-locals limit)
local function side_units(side)
  return wesnoth.units.find_on_map { side = side }
end

BUFF_EFFECTS = {}

-- the forced march's fatigue (−25% HP) hits each fighter once per scenario
function march_tire(u)
  local scn = wesnoth.scenario.id
  if u.variables.bfw_march_scn == scn then return end
  u.variables.bfw_march_scn = scn
  u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints / 4))
end

local function scenario_buff(side, id, effects)
  BUFF_EFFECTS[id] = effects
  wml.variables.bfw_dec_buff = id
  wml.variables.bfw_dec_buff_scn = wesnoth.scenario.id
  -- the exact effects chosen (a shrine id can be a blessing or a curse) are saved with the game: BUFF_EFFECTS is Lua
  -- memory only, so after a reload (until patch 0088) recruits got nothing for most road decisions (bfw.on_recruit)
  wml.variables.bfw_dec_buff_fx = effects
  for _, u in ipairs(wesnoth.units.find_on_recall { side = side }) do
    local cfg = { id = id, duration = "scenario", silent = true, take_only_once = false }
    for _, e in ipairs(effects) do cfg[#cfg + 1] = e end
    wesnoth.units.add_modification(u, "object", cfg)
  end
  for _, u in ipairs(side_units(side)) do
    local full = u.moves == u.max_moves
    local cfg = { id = id, duration = "scenario", silent = true, take_only_once = false }
    for _, e in ipairs(effects) do cfg[#cfg + 1] = e end
    wesnoth.units.add_modification(u, "object", cfg)
    if full then u.moves = u.max_moves end
  end
end

local function add_xp(units, n)
  for _, u in ipairs(units) do
    -- never lowers XP (a recall-list unit can sit above max_experience - 1, e.g. after a max XP object changed)
    u.experience = math.max(u.experience, math.min(u.max_experience - 1, u.experience + n))
  end
end

-- an outcome without a choice: a floating note over the leader and a line in the chronicle (no window)
-- vq3 В10: the event line at the top; the label over the leader only where that line cannot be drawn
-- (bfw_more_data.lua reaches it through bfw._road)
function narr(caption, text)
  bfw.chron(caption .. ": " .. text)
  if bfw.say and bfw.say(caption .. ": " .. text, "#e0d0a0") then return end
  local at = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1] or wesnoth.units.find_on_map { side = 1 }[1]
  if at then label(at, caption .. "\n<small>" .. text .. "</small>", "#e0d0a0") end
end

-- AI enemy sides of side 1 (the ones the army fights)
function ai_enemy_sides()
  local out = {}
  for _, s in ipairs(wesnoth.sides) do
    if s.controller == "ai" and wesnoth.sides.is_enemy(1, s.side) then out[#out + 1] = s end
  end
  return out
end

-- enemy gold cuts (Prisoner decision, False Camp doctrine) do not stack: the larger single cut
-- applies, at most 20% per scenario. Returns the extra percentage actually taken now.
local GOLD_CUT_MAX = 20
function gold_cut(pct)
  local scn = wesnoth.scenario.id
  local g = wml.variables.bfw_goldcut
  local cur = (g and g.scn == scn) and (tonumber(g.pct) or 0) or 0
  local want = math.min(GOLD_CUT_MAX, math.max(cur, pct))
  if want <= cur then return 0 end
  for _, s in ipairs(ai_enemy_sides()) do
    if s.gold > 0 then s.gold = math.floor(s.gold * (100 - want) / (100 - cur)) end
  end
  wml.variables.bfw_goldcut = { scn = scn, pct = want }
  return want - cur
end

bfw._c1_sbuff, bfw._c1_add_xp = scenario_buff, add_xp   -- content C1: bfw._road (below, another scope)
-- road events that pay out (or ask a price for something) in a later battle: not offered with no battle ahead (bal2 Д5)
ROAD_LATER = { refugees = true, debt = true, bandits = true, orphan = true, fire = true, woundedfoe = true, patrol = true }
bfw.ROAD_LATER = ROAD_LATER
DECISIONS = {
  { id = "refugees", need_gold = 30, caption = "Беженцы у дороги",
    text = "У обочины сидят измождённые беженцы. Старейшина просит хоть немного золота на хлеб.",
    options = { "Дать 30 золотых (добро не забывается)", "Пройти мимо" },
    apply = function(side, i)
      if i == 1 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold - 30
        wml.variables.bfw_pending_refugees = true
      end
    end },
  { id = "smith", need_gold = 40, caption = "Бродячий оружейник",
    text = "Бродячий оружейник предлагает за 40 золотых наточить клинки и наконечники всей армии.",
    options = { "Заплатить 40 золотых: +1 к урону ближнего боя в этом бою", "Отказаться" },
    apply = function(side, i)
      if i == 1 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold - 40
        scenario_buff(side, "bfw_dec_smith", { T.effect { apply_to = "attack", range = "melee", increase_damage = 1 } })
      end
    end },
  { id = "march", caption = "Форсированный марш",
    text = "Разведчики докладывают: враг ещё не готов. Если идти без отдыха, можно застать его врасплох — но люди вымотаются.",
    options = { "Идти без отдыха: +1 к передвижению в этом бою, но все начинают уставшими (−25% здоровья)", "Идти как обычно" },
    apply = function(side, i)
      if i == 1 then
        for _, u in ipairs(side_units(side)) do march_tire(u) end
        for _, u in ipairs(wesnoth.units.find_on_recall { side = side }) do march_tire(u) end
        scenario_buff(side, "bfw_dec_march", { T.effect { apply_to = "movement", increase = 1 } })
      end
    end },
  { id = "prisoner", caption = "Пленный разведчик",
    text = "Ночью дозорные поймали вражеского разведчика. Он молчит и смотрит в землю.",
    options = { "Допросить его: у врага станет на 10% меньше золота (с «Ложным лагерем» не складывается)", "Отпустить с миром: армия получит немного опыта" },
    apply = function(side, i)
      if i == 1 then
        if gold_cut(10) == 0 then narr("Пленный разведчик", "Ничего нового: ложный лагерь уже спутал врагу расчёты.") end
      else
        add_xp(side_units(side), 3)
        add_xp(wesnoth.units.find_on_recall { side = side }, 3)
      end
    end },
  { id = "mentor", need_gold = 25, caption = "Старый наставник",
    text = "В лагерь пришёл отставной ветеран. За 25 золотых он берётся поучить бойцов, что ждут в резерве.",
    options = { "Нанять наставника: бойцы в резерве получат опыт", "Отказаться" },
    apply = function(side, i)
      if i == 1 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold - 25
        add_xp(wesnoth.units.find_on_recall { side = side }, 8)
      end
    end },
  { id = "omen", caption = "Дурное знамение",
    text = "Над лагерем кружит стая воронов. Старые солдаты шепчутся, что это не к добру.",
    options = { "Принести жертву (15 золотых)", "Посмеяться над суевериями" },
    apply = function(side, i)
      if i == 1 then
        wesnoth.sides[side].gold = math.max(0, wesnoth.sides[side].gold - 15)
        narr("Дурное знамение", "Вороны улетели. На душе стало спокойнее.")
      elseif mathx.random(1, 2) == 1 then
        wml.variables.bfw_dec_omen_good = true
        scenario_buff(side, "bfw_dec_omen", { T.effect { apply_to = "movement", increase = 1 } })
        narr("Дурное знамение", "Солдаты выступили бодрее: в этом бою +1 к передвижению.")
      else
        wml.variables.bfw_dec_omen_good = nil
        scenario_buff(side, "bfw_dec_omen", { T.effect { apply_to = "attack", increase_damage = "-10%" } })
        narr("Дурное знамение", "Смех вышел натянутым: в этом бою −10% к урону.")
      end
    end },
  { id = "wagon", caption = "Брошенный обоз",
    text = "У дороги стоит брошенный обоз. Может, внутри что-то ценное — а может, это ловушка.",
    options = { "Обыскать", "Обойти стороной" },
    apply = function(side, i)
      if i ~= 1 then return end
      if mathx.random(1, 100) <= 50 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold + 40
        narr("Брошенный обоз", "В обозе нашлось 40 золотых.")
      else
        local us = side_units(side)
        for n = 1, math.min(2, #us) do
          local u = table.remove(us, mathx.random(1, #us))
          u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints * 0.3))
        end
        narr("Брошенный обоз", "Засада! Нападавшие скрылись, двое бойцов ранены.")
      end
    end },
}

function bfw.on_prestart()
  if not wml.variables.bfw_seed then wml.variables.bfw_seed = mathx.random(1, 999999) end
  wml.variables.bfw_scn_fought = nil
  -- patch 0022: bfw_scn_count is raised at a fought victory (bfw.on_victory), not here
  wml.variables.bfw_scn_counted = nil
  -- per-scenario damage tally for the laurels
  local all = {}
  for _, sd in ipairs(wesnoth.sides) do
    if player_side(sd.side) then
      for _, u in ipairs(wesnoth.units.find_on_map { side = sd.side }) do all[#all + 1] = u end
      for _, u in ipairs(wesnoth.units.find_on_recall { side = sd.side }) do all[#all + 1] = u end
    end
  end
  wml.variables.bfw_scout_spots = nil
  for _, u in ipairs(all) do
    -- Side-turn resets only visit the map. A survivor waiting on the recall list
    -- must not bring last scenario's movement into its first counterattack.
    u.variables.bfw_moved = nil
    u.variables.bfw_walked = nil
    u.variables.bfw_hold = nil
    u.variables.bfw_icpt = nil
    local vars = wml.get_child(u.__cfg, "variables")
    if vars then for k in pairs(vars) do if type(k) == "string" and k:sub(1, 8) == "bfw_pal_" then u.variables[k] = nil end end end
    u.variables.bfw_dmg_s = nil
    u.variables.bfw_sp_ram = nil
    u.variables.bfw_sp_focus = nil
    u.variables.bfw_order_used = nil
    u.variables.bfw_order_spent = nil
  end
end

function bfw.road_decision()
  if no_battle() then return end
  local side = 1
  if not player_side(side) or wesnoth.scenario.type ~= "scenario" then return end
  if wml.variables.bfw_pending_refugees then
    wml.variables.bfw_pending_refugees = nil
    wesnoth.sides[side].gold = wesnoth.sides[side].gold + 70
    narr("Благодарность", "Родичи спасённых беженцев прислали 70 золотых.")
  end
  local n = battle_no()
  if n < 2 or wml.variables.bfw_dec_last == n - 1 then return end
  if mathx.random(1, 100) > 35 then return end
  local used = wml.variables.bfw_dec_used or ""
  local gold = wesnoth.sides[side].gold
  local pool = {}
  -- bal2 Д5: no battle ahead -> no event whose payoff comes in a later battle
  local last = bfw.no_battle_ahead()
  for _, d in ipairs(DECISIONS) do
    if not used:find(d.id, 1, true) and gold >= (d.need_gold or 0) and (not d.ok or d.ok(side)) and not (last and ROAD_LATER[d.id]) then
      pool[#pool + 1] = d
    end
  end
  if #pool == 0 then
    wml.variables.bfw_dec_used = ""
    return
  end
  -- content C1: weight 3, events of the previous campaign 1 (BforW_Meta memory, bfw_hall.lua)
  local d = bfw.c1_wpick(pool, bfw.meta_last and bfw.meta_last("road"))
  wml.variables.bfw_dec_used = used .. "," .. d.id
  wml.variables.bfw_dec_last = n
  -- UI redesign §4.4: what each choice does is the option's second line (description), not a list in the text
  local labels = {}
  for _, o in ipairs(d.options) do
    local l, rest = o:match("^(.-):%s*(.+)$")
    if not l then l, rest = o:match("^(.-)%s*%((.+)%)$") end
    labels[#labels + 1] = { label = l or o, description = rest }
  end
  local text = type(d.text) == "function" and d.text(side) or d.text
  msfx("road")
  local i = gui.get_user_choice({ speaker = "narrator", image = bfw.gui and bfw.gui.icon("road") or "items/flower4.png",
    caption = "В пути — " .. d.caption, message = text }, labels)
  d.apply(side, i)
end
end   -- scope: Road decisions: a small choice at the start of some scenario

-- ===================================================================
-- Battle brothers, nemesis, scars and laurels
-- ===================================================================
local uname, find_any, bond_object, form_bond, break_bond   -- used after the scope below
do   -- scope: Battle brothers, nemesis, scars and laurels (keeps the main chunk under Lua's 200-locals limit)
function uname(u)
  if u.name and tostring(u.name) ~= "" then return tostring(u.name) end
  local t = wesnoth.unit_types[u.type]
  return t and tostring(t.name) or u.type
end

function find_any(id)
  local u = wesnoth.units.find_on_map { id = id }[1]
  if u then return u end
  return wesnoth.units.find_on_recall { id = id }[1]
end

-- the bond object; an oath (bond that lasted three battles) adds +10% damage next to the partner
function bond_object(u, p, oath)
  local eff = { T.effect { apply_to = "new_ability", T.abilities { T.chance_to_hit { id = "bfw_aim", unique_id = "bfw_bond",
      name = "побратим", female_name = "побратим",
      description = "Рядом с побратимом (" .. uname(p) .. ") этот боец попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIM_NOTE,
      add = 10, cumulative = false, affect_self = true,
      T.filter_base_value { less_than = 80 },
      T.filter { T.filter_adjacent { id = p.id } } } } } }
  if oath then
    -- shares the "bfw_aura" group with battle song, banner, call shot and "forward!": the strongest one applies
    eff[#eff + 1] = T.effect { apply_to = "new_ability", T.abilities { T.damage { id = "bfw_aura", unique_id = "bfw_oath",
      name = "клятва", female_name = "клятва",
      description = "Клятва побратимов: рядом с побратимом (" .. uname(p) .. ") этот боец бьёт на 10% сильнее. Не складывается с другими такими же бонусами: действует самый сильный.",
      multiply = 1.1, affect_self = true,
      T.filter { T.filter_adjacent { id = p.id } } } } }
  end
  eff[#eff + 1] = T.effect { apply_to = "overlay", add = oath and "misc/bfw/ov/oath.png" or "misc/bfw/ov/bond.png" }
  local cfg = { id = "bfw_bond", silent = true, take_only_once = false }
  for _, e in ipairs(eff) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "object", cfg)
end

function form_bond(a, b)
  for _, pair in ipairs({ { a, b }, { b, a } }) do
    local u, p = pair[1], pair[2]
    u.variables.bfw_bond = p.id
    u.variables.bfw_bond_since = battle_no()
    u.variables.bfw_bond_n = 0   -- battles won with both on the field (bfw.bond_battles)
    u.variables.bfw_bond_last = nil
    u.variables.bfw_oath = nil
    bond_object(u, p, false)
    if u.valid == "map" then flash(u) end
  end
  sfx("bfw/bond.ogg")
  bfw.chron_v("bond", a, { y = bfw_uname(b) })
  bfw.glory(1)
  label(a, "побратимы", "#80ff80")
  label(b, "побратимы", "#80ff80")
  hint_once("bfw_hint_bond", a)
end

function break_bond(u)
  if u.variables.bfw_bond then
    wesnoth.units.remove_modifications(u, { id = "bfw_bond" })
    u.variables.bfw_bond = nil
  end
  u.variables.bfw_bond_since = nil
  u.variables.bfw_bond_n = nil
  u.variables.bfw_bond_last = nil
  u.variables.bfw_oath = nil
  u.variables.bfw_oath2 = nil
end

-- the oath needs «три боя вместе» (help text, Saga «боёв вместе»): bfw_bond_n counts the fought victories with BOTH
-- partners on the map (alive at the victory; a battle in the reserve does not count). Until patch 0088 the oath came
-- three army battles after the bond, reserve time included. A bond from an older save without the counter starts from
-- the old count (battles since the bond), so no earned progress is lost; given oaths are never touched.
-- done = battles already completed (the counter of the old rule up to now)
local function bond_n(v, done)
  local n = tonumber(v.bfw_bond_n)
  if n then return n end
  return math.max(0, done - (tonumber(v.bfw_bond_since) or (done + 1)) + 1)
end
bfw.bond_n = bond_n
function bfw.bond_battles()
  if not player_side(1) then return end
  local c = tonumber(wml.variables.bfw_scn_count) or 0   -- already counts this battle (bfw.on_victory)
  for _, u in ipairs(side1_units()) do
    local v = u.variables
    if v.bfw_bond and v.bfw_bond_last ~= c then
      v.bfw_bond_n = bond_n(v, c - 1)   -- an older save's bond: freeze the old count before this battle
      local p = u.valid == "map" and not outsider(u) and wesnoth.units.find_on_map { id = v.bfw_bond, side = 1 }[1]
      if p and p.id ~= u.id and p.variables.bfw_bond == u.id and not outsider(p) then
        v.bfw_bond_n = v.bfw_bond_n + 1
        v.bfw_bond_last = c
      end
    end
  end
end
bfw.victory_before_page[#bfw.victory_before_page + 1] = function() return bfw.bond_battles() end

-- prestart: bonds that have lasted three battles become oaths
function bfw.oaths()
  if not player_side(1) then return end
  local n = battle_no()
  local all = side1_units()
  for _, u in ipairs(all) do
    if u.variables.bfw_bond then
      local p = find_any(u.variables.bfw_bond)
      if p and p.variables.bfw_temp then
        local moves = u.moves
        break_bond(u)
        u.moves = moves
      end
    end
    if u.variables.bfw_bond and not u.variables.bfw_bond_since then u.variables.bfw_bond_since = n end
    if u.variables.bfw_bond and not u.variables.bfw_bond_n then u.variables.bfw_bond_n = bond_n(u.variables, n - 1) end
    -- older saves: the oath bonus used its own id and stacked with other damage auras
    if u.variables.bfw_bond and u.variables.bfw_oath and not u.variables.bfw_oath2 then
      local p = find_any(u.variables.bfw_bond)
      if p and p.id ~= u.id then
        local moves = u.moves
        wesnoth.units.remove_modifications(u, { id = "bfw_bond" })
        bond_object(u, p, true)
        u.moves = moves
      end
      u.variables.bfw_oath2 = true
    end
  end
  for _, u in ipairs(all) do
    local v = u.variables
    if v.bfw_bond and not v.bfw_oath and bond_n(v, n - 1) >= 3 then
      local p = find_any(v.bfw_bond)
      if p and p.id ~= u.id and p.variables.bfw_bond == u.id and u.id < p.id and bond_n(p.variables, n - 1) >= 3 then
        for _, pair in ipairs({ { u, p }, { p, u } }) do
          local x, y = pair[1], pair[2]
          local moves = x.moves
          wesnoth.units.remove_modifications(x, { id = "bfw_bond" })
          bond_object(x, y, true)
          x.moves = moves
          x.variables.bfw_oath = true
          x.variables.bfw_oath2 = true
        end
        sfx("bfw/oath.ogg")
        bfw.chron_v("oath", u, { y = bfw_uname(p) })
        bfw.glory(1)
        label(u, "клятва", "#80ff80")
        label(p, "клятва", "#80ff80")
        hint_once("bfw_hint_oath", u)
      end
    end
  end
end
end   -- scope: Battle brothers, nemesis, scars and laurels

-- ===================================================================
-- Road decisions v2: unit-targeted and chained ones (delayed payoff)
-- ===================================================================
local SCAR_RES, refresh_scar   -- used after the scope below
do   -- scope: Road decisions v2: unit-targeted and chained ones (delayed p (keeps the main chunk under Lua's 200-locals limit)
local function duel_pick()
  local best, bk
  for _, u in ipairs(side1_units()) do
    if u.level >= 2 and not u.canrecruit and not outsider(u) then
      local k = (u.variables.bfw_kills or 0) * 10 + u.level
      if not bk or k > bk or (k == bk and u.id < best.id) then best, bk = u, k end
    end
  end
  return best
end

-- the duel's rival: a plain enemy fighter (no leader, story unit, guardian or statue)
-- (bfw fields, not locals: the main chunk is at Lua's 200-locals limit)
function bfw.duel_foe_ok(u)
  local sd = wesnoth.sides[u.side]
  return sd and sd.controller == "ai" and wesnoth.sides.is_enemy(1, u.side) and not u.canrecruit
    and not (u.role and u.role ~= "") and not u.status.guardian and not u.status.petrified and not u.status.invulnerable
    and u.level >= 1 and #u.attacks > 0 and u.race ~= "mechanical" and not charmed(u)
end

-- offered only if a rival can exist: a suitable enemy on the map, or an AI leader able to recruit one
function bfw.duel_foe_possible()
  for _, u in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } }) do
    if bfw.duel_foe_ok(u) then return true end
    local sd = wesnoth.sides[u.side]
    if u.canrecruit and sd.controller == "ai" then
      for _, t in ipairs(sd.recruit) do
        local ut = wesnoth.unit_types[t]
        if ut and ut.level >= 1 and ut.cost <= sd.gold then return true end
      end
    end
  end
  return false
end

local function quarrel_pick()
  local list = {}
  for _, u in ipairs(side1_units()) do
    if u.level >= 1 and not u.canrecruit and not outsider(u) and not u.variables.bfw_bond then list[#list + 1] = u end
  end
  if #list < 2 then return nil end
  table.sort(list, function(a, b) return a.id < b.id end)
  local h = roll_hash(wesnoth.scenario.id .. ":quarrel")
  local a = table.remove(list, h % #list + 1)
  return a, list[(h // 7) % #list + 1]
end

local function relics_left()
  return #relic_pool() > 0
end

local function bandits_return(side)
  local leader = wesnoth.units.find_on_map { side = side, canrecruit = true }[1]
  if not leader then return false end
  local n = 0
  for _, t in ipairs({ "Thug", "Footpad" }) do
    if wesnoth.unit_types[t] then
      local u = wesnoth.units.create { type = t, side = side, random_traits = true, random_gender = true }
      local x, y = wesnoth.paths.find_vacant_hex(leader.x, leader.y, u)
      if x then
        if not u:matches { trait = "loyal" } then
          wesnoth.units.add_modification(u, "trait", { id = "loyal", name = "верный", female_name = "верная",
            description = "Бывший разбойник: не требует содержания и уйдёт после боя.", T.effect { apply_to = "loyal" } })
        end
        u.variables.bfw_temp = true
        u:to_map(x, y)
        flash(u)
        n = n + 1
      end
    end
  end
  return n > 0
end

local DCTX = {}
local DECISIONS2 = {
  { id = "duel", caption = "Вызов на поединок",
    ok = function() return duel_pick() ~= nil and bfw.duel_foe_possible() end,
    text = function(side)
      local u = duel_pick()
      DCTX.duel = u
      local nm = esc(uname(u))
      return "Вражеский поединщик прослышал о бойце по имени " .. nm .. " и вызывает " .. g(u, "его", "её") .. " на бой.\n\n"
        .. "• <b>Принять</b>: на 2-м ходу у врага появится поединщик (он будет отмечен). Если " .. nm .. " " .. g(u, "сам", "сама")
        .. " сразит его — армия получит 2 славы, а " .. g(u, "он", "она") .. " — опыт. Чужая победа не в счёт.\n"
        .. "• <b>Отказаться</b>: всё останется как есть."
    end,
    options = { "Принять вызов", "Отказаться" },
    apply = function(side, i)
      local u = DCTX.duel
      if i == 1 and u then
        wml.variables.bfw_duel = { scn = wesnoth.scenario.id, id = u.id, name = uname(u) }
        wml.variables.bfw_champ_force = wesnoth.scenario.id
        bfw.chron(bfw_uname(u) .. " принимает вызов на поединок.")
      end
    end },
  { id = "debt", need_gold = 40, caption = "Должник картографа",
    ok = function() return relics_left() end,
    text = "Старый картограф просит 40 золотых в долг. Вернуть деньгами не обещает — говорит, что расплатится «находкой».\n\n"
      .. "• <b>Дать в долг</b>: −40 золотых сейчас. В следующем бою первая деревня, захваченная бойцом без реликвии, точно принесёт реликвию.\n"
      .. "• <b>Отказать</b>: ничего не случится.",
    options = { "Дать в долг", "Отказать" },
    apply = function(side, i)
      if i == 1 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold - 40
        wml.variables.bfw_relic_promise = battle_no() + 1
      end
    end },
  { id = "bandits", caption = "Пойманные разбойники",
    text = "Дозор схватил шайку разбойников, грабивших обозы. Они клянутся, что завяжут.\n\n"
      .. "• <b>Сдать властям</b>: награда 25 золотых.\n"
      .. "• <b>Отпустить</b>: кто знает, как они отплатят.",
    options = { "Сдать властям", "Отпустить" },
    apply = function(side, i)
      if i == 1 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold + 25
      else
        wml.variables.bfw_pending_bandits = battle_no() + 2
      end
    end },
  { id = "quarrel", need_gold = 20, caption = "Ссора в лагере",
    ok = function() return quarrel_pick() ~= nil end,
    text = function(side)
      local a, b = quarrel_pick()
      DCTX.qa, DCTX.qb = a, b
      return esc(uname(a)) .. " и " .. esc(uname(b)) .. " повздорили у костра, и дело идёт к драке.\n\n"
        .. "• <b>Помирить</b>: 20 золотых на вино. Может, они даже сдружатся.\n"
        .. "• <b>Пусть дерутся</b>: оба получат немного опыта, но начнут бой с синяками (−20% здоровья)."
    end,
    options = { "Помирить", "Пусть дерутся" },
    apply = function(side, i)
      local a, b = DCTX.qa, DCTX.qb
      if not a or not b then return end
      if i == 1 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold - 20
        if roll_hash(wesnoth.scenario.id .. ":wine:" .. a.id) % 100 < 60 and not a.variables.bfw_bond and not b.variables.bfw_bond then
          form_bond(a, b)
          narr("Ссора в лагере", "К утру " .. esc(uname(a)) .. " и " .. esc(uname(b)) .. " — побратимы.")
        else
          narr("Ссора в лагере", "Помирились — и на том спасибо.")
        end
      else
        for _, u in ipairs({ a, b }) do
          u.experience = math.max(u.experience, math.min(u.max_experience - 1, u.experience + 5))
          u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints / 5))
        end
      end
    end },
}
for _, d in ipairs(DECISIONS2) do DECISIONS[#DECISIONS + 1] = d end
-- content C1: road events III (lua/bfw_more_data.lua); their apply / due functions use bfw._road
if BFW_MORE and BFW_MORE.decisions then for _, d in ipairs(BFW_MORE.decisions) do DECISIONS[#DECISIONS + 1] = d end end
bfw.DECISIONS = DECISIONS
bfw._road = {
  narr = narr, scenario_buff = bfw._c1_sbuff, add_xp = bfw._c1_add_xp, gold_cut = gold_cut, battle_no = battle_no, roll_hash = roll_hash,
  form_bond = form_bond, relic_pool = relic_pool, uname = bfw_uname, esc = esc, g = g, label = label, flash = flash,
  glory = function(n)
    if n >= 0 then bfw.glory(n) return end
    wml.variables.bfw_glory = math.max(0, (tonumber(wml.variables.bfw_glory) or 0) + n)
    local l = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
    if l then label(l, n .. " славы", "#c0a080") end
  end,
  relic_pick = function(theme)
    local pool = relic_pool()
    if #pool == 0 then return nil end
    return bfw.relic_pick(pool, roll_hash(wesnoth.scenario.id .. ":relicbuy"), nil, nil, theme)
  end,
  -- a bought / found relic to the leader's neighbour (or the most experienced fighter) with a free отличие
  give_relic_to = function(side, r, msg)
    local l = wesnoth.units.find_on_map { side = side, canrecruit = true }[1]
    local best, bk
    for _, u in ipairs(wesnoth.units.find_on_map { side = side }) do
      if not u.variables.bfw_has_relic and not outsider(u) and bfw.slot_free(u) then
        local k = u.level * 1000 + u.experience + ((l and wesnoth.map.distance_between(u.x, u.y, l.x, l.y) <= 1) and 100000 or 0)
        if not bk or k > bk then best, bk = u, k end
      end
    end
    if not best then return false end
    wml.variables.bfw_relics_taken = (wml.variables.bfw_relics_taken or "") .. "," .. r.id
    give_relic(best, r)
    bfw.mark_gear(best)
    msfx("relic")
    if bfw.chron_v then bfw.chron_v("relic", best, { x = r.name }) end
    wesnoth.wml_actions.message { speaker = "narrator", image = popup_image(r.image, r.id), caption = "Реликвия — " .. r.name,
      message = (msg or "") .. " Её получает боец по имени " .. bfw_uname(best) .. ".\n\n" .. bfw.pace_text(r.description) .. bfw.gear_tail() }
    return true
  end,
  bg_reveal = function(u) return bfw.depth_bg_reveal and bfw.depth_bg_reveal(u) or false end,
  gift_awaken = function(u, why) return bfw.depth_gift_awaken and bfw.depth_gift_awaken(u, why) or false end,
}

local _road = bfw.road_decision
function bfw.road_decision()
  if not no_battle() and player_side(1) and wesnoth.scenario.type == "scenario" then
    -- content C1: delayed payoffs of road events (every scenario, before the pick)
    for _, d in ipairs(DECISIONS) do
      if d.due then
        local ok, err = pcall(d.due, 1)
        if not ok then pcall(wesnoth.log, "error", "BforW road due " .. tostring(d.id) .. ": " .. tostring(err), true) end
      end
    end
    local pb = wml.variables.bfw_pending_bandits
    if pb and battle_no() >= pb and bandits_return(1) then
      wml.variables.bfw_pending_bandits = nil
      msfx("road")
      narr("Старые знакомые", "Отпущенные когда-то разбойники вернулись помочь. После боя они уйдут.")
    end
  end
  _road()
end

function bfw.on_any_death(dead, k)
  if player_side(dead.side) then bfw.pers_grief(dead) end
  if player_side(dead.side) and dead.level >= 2 and not outsider(dead) then
    wml.variables.bfw_fallen = (wml.variables.bfw_fallen or 0) + 1
    local fn = wml.variables.bfw_fallen_names
    local names = {}
    if fn and fn ~= "" then for s in tostring(fn):gmatch("[^,]+%(ур%. %d+%)") do names[#names + 1] = (s:gsub("^%s+", "")) end end
    names[#names + 1] = uname(dead):gsub(",", " ") .. " (ур. " .. dead.level .. ")"
    while #names > 30 do table.remove(names, 1) end
    wml.variables.bfw_fallen_names = table.concat(names, ", ")
    bfw.chron_v("fallen", dead, { x = esc(bfw.class_name(dead)), n = dead.level })
    -- balance Д9: «Память павших» reaches its next step (3rd / 7th fallen veteran)
    local f = wml.variables.bfw_fallen
    if tostring(wml.variables.bfw_council or ""):find(",memory,", 1, true) and bfw.memory_bonus(f) > bfw.memory_bonus(f - 1) then
      bfw.chron("Память павших крепнет: со следующего боя все атаки армии наносят на " .. bfw.memory_bonus(f) .. " урона больше.")
    end
  end
  -- a fallen battle brother leaves his partner grieving (and seeking revenge)
  if player_side(dead.side) and dead.variables.bfw_bond then
    local p = find_any(dead.variables.bfw_bond)
    if p and p.id ~= dead.id then
      break_bond(p)
      if p.valid == "map" then
        local eff = { T.effect { apply_to = "movement", increase = -1 } }
        if k and wesnoth.sides.is_enemy(k.side, p.side) then
          eff[#eff + 1] = T.effect { apply_to = "attack", T.set_specials { mode = "append",
            T.damage { id = "bfw_grief", name = "скорбь", description = "+20% к урону против того, кто убил побратима.",
              multiply = 1.2, T.filter_opponent { id = k.id } } } }
        end
        local cfg = { id = "bfw_grief", name = "Скорбь", duration = "scenario", take_only_once = false,
          description = "Побратим пал. До конца боя: −1 к передвижению, но +20% к урону против его убийцы." }
        for _, e in ipairs(eff) do cfg[#cfg + 1] = e end
        wesnoth.units.add_modification(p, "object", cfg)
        label(p, "скорбь", "#a0a0ff")
      end
    end
    break_bond(dead)
  end
  if not k then return end
  -- an ordinary enemy that slays a veteran becomes a nemesis
  if player_side(dead.side) and dead.level >= 2 and not outsider(dead) and not player_side(k.side) and wesnoth.sides.is_enemy(k.side, dead.side)
      and not k.canrecruit and not (k.role and k.role ~= "") and k.id:match("%-%d+$")
      and not k.variables.bfw_nemesis and #k.attacks > 0 then
    k.variables.bfw_nemesis = uname(dead)
    wesnoth.units.add_modification(k, "object", { id = "bfw_nemesis", name = "Заклятый враг",
      description = "Этот враг сразил бойца по имени " .. uname(dead) .. ". Победа придала ему сил: +8 к здоровью и +15% к урону.",
      T.effect { apply_to = "hitpoints", increase_total = 8 },
      T.effect { apply_to = "attack", increase_damage = "15%" },
      T.effect { apply_to = "overlay", add = "misc/bfw/ov/nemesis.png" },
      T.effect { apply_to = "image_mod", add = "~CS(25,-10,-10)" } })
    flash(k)
    sfx("bfw/nemesis.ogg")
    bfw.chron("Враг (" .. bfw_uname(k) .. ") сражает бойца по имени " .. bfw_uname(dead) .. " и становится заклятым врагом.")
    label(k, "заклятый враг", "#ff3030")
    hint_once("bfw_hint_nemesis", k)
  end
  -- avenging a fallen veteran is rewarded
  if dead.variables.bfw_nemesis and player_side(k.side) and wesnoth.sides.is_enemy(k.side, dead.side) and not outsider(k) then
    label(k, "отмщение!", "#ffd700")
    sfx("bfw/vengeance.ogg")
    bfw.chron_v("vengeance", k, { x = esc(dead.variables.bfw_nemesis) })
    bfw.glory(2)
    if not k.variables.bfw_vet then
      give_trait(k)
    else
      k.experience = math.max(k.experience, math.min(k.max_experience - 1, k.experience + math.floor(k.max_experience / 3)))   -- bugfix: never lowers XP
    end
  end
end

-- remember hit points before a fight (for scars and the laurels tally)
function bfw.on_attack()
  wml.variables.bfw_scn_fought = true
  local c = wesnoth.current.event_context
  local a = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local d = c.x2 and wesnoth.units.get(c.x2, c.y2)
  wml.variables.bfw_pre_a = a and a.hitpoints or 0
  wml.variables.bfw_pre_d = d and d.hitpoints or 0
  wml.variables.bfw_pre_as = a and a.side or 0
  wml.variables.bfw_pre_ds = d and d.side or 0
  local w = wml.get_child(c, "weapon")
  local sp = w and wml.get_child(w, "specials")
  if sp and player_side(wml.variables.bfw_pre_as) then
    for _, ch in ipairs(sp) do
      if type(ch[2]) == "table" and tostring(ch[2].id or ""):find("bfw_focus", 1, true) then sfx("bfw/focus.ogg") break end
    end
  end
end

local function weapon_type(c, which)
  local w = wml.get_child(c, which)
  return w and w.type
end

-- scars name the damage type concretely: "шрам (клинок)", "+10% к сопротивлению режущему урону"
SCAR_RES = { blade = "режущему урону", pierce = "колющему урону", impact = "крушащему урону",
  fire = "огню", cold = "холоду", arcane = "мистическому урону" }
local SCAR_WORD = { blade = "клинок", pierce = "остриё", impact = "удар", fire = "огонь", cold = "холод", arcane = "мистический" }

local function scar_trait(dmg_type)
  local res = {}
  res[dmg_type] = -10
  local what = SCAR_RES[dmg_type] or dmg_type
  return { id = "bfw_scar", name = "шрам (" .. (SCAR_WORD[dmg_type] or dmg_type) .. ")",
    description = "Шрам: +10% к сопротивлению " .. what .. ", −2 к здоровью. Боец едва пережил такой удар и запомнил урок.",
    T.effect { apply_to = "resistance", replace = false, T.resistance(res) },
    T.effect { apply_to = "hitpoints", increase_total = -2 } }
end

-- older saves: scars with the vague text get the concrete one (same effects)
function refresh_scar(u)
  local dt = u.variables.bfw_scar
  if not dt or not SCAR_RES[dt] then return end
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return end
  for tr in wml.child_range(mods, "trait") do
    -- "шрам (чары)" / "шрам (мистика)": the arcane scar before the game's term «мистический» (patch r6, UX pass)
    local nm = tostring(tr.name or "")
    if tr.id == "bfw_scar" and (nm == "шрам" or nm == "шрам (чары)" or nm == "шрам (мистика)") then
      local moves, hp = u.moves, u.hitpoints
      wesnoth.units.remove_modifications(u, { id = "bfw_scar" }, "trait")
      wesnoth.units.add_modification(u, "trait", scar_trait(dt))
      u.moves = moves
      u.hitpoints = math.min(hp, u.max_hitpoints)
      return
    end
  end
end

local function try_scar(u, before, dmg_type)
  if not u or u.hitpoints <= 0 or not player_side(u.side) or u.variables.bfw_scar or not dmg_type then return end
  if not bfw.slot_free(u) then return end   -- «Отличия»
  if u.hitpoints >= before or u.hitpoints > math.floor(u.max_hitpoints * 0.15) then return end
  if not SCAR_RES[dmg_type] then return end
  u.variables.bfw_scar = dmg_type
  wesnoth.units.add_modification(u, "trait", scar_trait(dmg_type))
  rescap(u)
  label(u, "шрам (" .. SCAR_WORD[dmg_type] .. ")", "#ff9090")
  sfx("bfw/scar.ogg")
  bfw.chron_v("scar", u, { x = SCAR_RES[dmg_type] })
  flash(u)
  hint_once("bfw_hint_scar", u)
end

local function tally(u, dmg)
  if u and player_side(u.side) and dmg > 0 then
    u.variables.bfw_dmg_s = (u.variables.bfw_dmg_s or 0) + dmg
  end
end

function bfw.on_attack_end()
  local c = wesnoth.current.event_context
  local a = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local d = c.x2 and wesnoth.units.get(c.x2, c.y2)
  -- charged weapons (shield ram, focused spell)
  local w = wml.get_child(c, "weapon")
  if a and w and player_side(a.side) then
    if w.name == "shield ram" then
      a.variables.bfw_sp_ram = (a.variables.bfw_sp_ram or 0) + 1
      hint_once("bfw_hint_ram", a)
    elseif w.name == "focus" then
      a.variables.bfw_sp_focus = (a.variables.bfw_sp_focus or 0) + 1
      hint_once("bfw_hint_focus", a)
    end
  end
  local pre_a, pre_d = wml.variables.bfw_pre_a, wml.variables.bfw_pre_d
  wml.variables.bfw_pre_a = nil
  wml.variables.bfw_pre_d = nil
  if not pre_a or not pre_d then return end
  -- a unit that rose from plague on a fighter's hex is not that fighter
  local pas, pds = wml.variables.bfw_pre_as, wml.variables.bfw_pre_ds
  wml.variables.bfw_pre_as = nil
  wml.variables.bfw_pre_ds = nil
  if a and pas and a.side ~= pas then a = nil end
  if d and pds and d.side ~= pds then d = nil end
  try_scar(a, pre_a, weapon_type(c, "second_weapon"))
  try_scar(d, pre_d, weapon_type(c, "weapon"))
  local inert = function(x) return x and (x.race == "mechanical" or x.level == 0) end
  if not inert(d) then tally(a, pre_d - (d and d.hitpoints or 0)) end
  if not inert(a) then tally(d, pre_a - (a and a.hitpoints or 0)) end
  -- battle brothers: allies who keep striking the same enemy together («не раз вместе бившие одного врага»). Since
  -- patch 0089 a pair counts only when BOTH attacked that enemy in this side turn (the enemy keeps the list of this
  -- turn's attackers, bfw_hitby), once per pair, enemy and turn; the count is shared by the pair (the same value under
  -- each one's bfw_pal_<other>, cleared at prestart). Before, A's three swings (even misses) next to an idle B made a
  -- bond, and A,B,A gave two separate counts. Bonds already formed stay.
  local function bondable(x) return not outsider(x) and not (x.role and x.role ~= "") end
  if a and d and not inert(d) and player_side(a.side) and bondable(a) then
    local stamp = tostring(wesnoth.scenario.id) .. "/" .. wesnoth.current.turn .. "/" .. wesnoth.current.side .. "|"
    local hit = tostring(d.variables.bfw_hitby or "")
    if hit:sub(1, #stamp) ~= stamp then hit = stamp .. "," end
    local mark = "," .. safe_key(a.id) .. ","
    local first = not hit:find(mark, 1, true)
    if first then d.variables.bfw_hitby = hit .. safe_key(a.id) .. "," end
    if first and not a.variables.bfw_bond then
      for _, ally in ipairs(wesnoth.units.find_on_map { side = a.side, T.filter_adjacent { id = d.id } }) do
        if ally.id ~= a.id and not ally.variables.bfw_bond and bondable(ally) and hit:find("," .. safe_key(ally.id) .. ",", 1, true) then
          local ka, kb = "bfw_pal_" .. safe_key(ally.id), "bfw_pal_" .. safe_key(a.id)
          local n = math.max(tonumber(a.variables[ka]) or 0, tonumber(ally.variables[kb]) or 0) + 1
          if n >= 3 then
            a.variables[ka], ally.variables[kb] = nil, nil
            form_bond(a, ally)
            break
          end
          a.variables[ka], ally.variables[kb] = n, n
        end
      end
    end
  end
end

-- laurels: the scenario's most effective fighter is honoured
function bfw.on_victory()
  if not player_side(1) then return end
  local best, top = nil, 0
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    local v = u.variables.bfw_dmg_s or 0
    if v > top and u.id ~= wml.variables.bfw_laurel_last and not outsider(u)
        and not (bfw.laurel_skip and bfw.laurel_skip(u)) then best, top = u, v end
  end
  if not best or top < 20 then return end
  wml.variables.bfw_laurel_last = best.id
  best.experience = math.max(best.experience, math.min(best.max_experience - 1, best.experience + math.floor(best.max_experience * 0.2)))   -- bugfix: never lowers XP
  bfw.chron("Лавры боя: " .. bfw_uname(best) .. " — больше всех урона (" .. top .. "), награда — опыт за доблесть.")
  bfw.glory(1, true)
  sfx("bfw/laurels.ogg")
  flash(best)
  label(best, "лавры", "#ffd700")
end

-- recruits and recalls join the scenario's road-decision buff (smith, march, omen)
local BUFF_BY_ID = {
  bfw_dec_smith = { T.effect { apply_to = "attack", range = "melee", increase_damage = 1 } },
  bfw_dec_march = { T.effect { apply_to = "movement", increase = 1 } },
}
function bfw.on_recruit()
  undoable()
  if wml.variables.bfw_dec_buff_scn ~= wesnoth.scenario.id then return end
  local id = wml.variables.bfw_dec_buff
  local eff = BUFF_BY_ID[id] or BUFF_EFFECTS[id]
  if not eff then   -- after a reload: the saved variant (bfw_dec_buff_fx), else (older saves) a fighter's own copy
    local fx = wml.variables.bfw_dec_buff_fx
    if type(fx) == "table" and #fx > 0 then eff = fx end
  end
  if not eff and id then
    for _, x in ipairs(side1_units()) do
      local mods = wml.get_child(x.__cfg, "modifications")
      for k = 1, mods and #mods or 0 do
        local o = mods[k][1] == "object" and mods[k][2]
        if o and o.id == id and o.duration == "scenario" then
          local list = {}
          for i = 1, #o do if o[i][1] == "effect" then list[#list + 1] = o[i] end end
          if #list > 0 then eff = list break end
        end
      end
      if eff then break end
    end
  end
  if not eff then
    if id == "bfw_dec_omen" then
      eff = (wml.variables.bfw_dec_omen_good and BUFF_BY_ID.bfw_dec_march)
        or { T.effect { apply_to = "attack", increase_damage = "-10%" } }
    else
      return
    end
  end
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u or not player_side(u.side) or has_object(u, id) then return end
  -- fatigue only for fresh recruits (undoing a recruit removes the unit). Recall-list fighters were
  -- tired at the decision itself, so a recall (which can be undone and redone) changes no HP.
  if id == "bfw_dec_march" and c.name == "recruit" then march_tire(u) end
  local cfg = { id = id, duration = "scenario", silent = true, take_only_once = false }
  for _, e in ipairs(eff) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "object", cfg)
end
end   -- scope: Road decisions v2: unit-targeted and chained ones (delayed p

-- ===================================================================
-- Orders: shield wall (heavy infantry) and healing burst (druids)
-- ===================================================================
do   -- scope: Orders: shield wall (heavy infantry) and healing burst (drui (keeps the main chunk under Lua's 200-locals limit)
local ORDERS = {
  { ability = "bfw_sk_shieldwall", cap = 2, name = "Сомкнуть щиты",
    text = "Боец и его соседи смыкают щиты: +15% к сопротивлению режущему, колющему и крушащему урону (не выше 60%) до начала вашего следующего хода. Боец больше не сможет ни ходить, ни атаковать в этот ход.",
    apply = function(u)
      wesnoth.units.add_modification(u, "object", { id = "bfw_shieldwall", duration = "turn", silent = true, take_only_once = false,
        T.effect { apply_to = "new_ability", T.abilities { T.resistance { id = "bfw_shieldwall", name = "сомкнутые щиты",
          female_name = "сомкнутые щиты", description = "+15% к сопротивлению режущему, колющему и крушащему урону (не выше 60%) у бойца и соседних союзников до начала его следующего хода.",
          add = 15, max_value = 60, apply_to = "blade,pierce,impact", active_on = "defense", affect_self = true, affect_allies = true,
          T.filter_base_value { less_than = 60 },
          T.affect_adjacent {} } } } })
      u.moves = 0
      wesnoth.wml_actions.animate_unit { flag = "defend", hits = false, T.filter { id = u.id } }
      u.variables.bfw_hold = 1
      sfx("bfw/shieldwall.ogg")
      label(u, "щиты сомкнуты", "#c0d8ff")
    end },
  { ability = "bfw_sk_healburst", cap = 1, name = "Целительный всплеск",
    text = "Соседние союзники сразу восстанавливают 8 здоровья и излечиваются от яда. Боец больше не сможет атаковать в этот ход.",
    -- r7 legend «Святой»: the same order slot, ability key bfw_view=miracle (see order_view)
    views = { miracle = { name = "Чудо",
      text = "Боец и соседние союзники сразу восстанавливают 12 здоровья и излечиваются от яда и замедления. Боец больше не сможет атаковать в этот ход.",
      apply = function(u)
        wesnoth.wml_actions.animate_unit { flag = "healing", T.filter { id = u.id } }
        sfx("heal.wav")
        local list = wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } }
        list[#list + 1] = u
        for _, n in ipairs(list) do
          local before = n.hitpoints
          if not n.status.unhealable then n.hitpoints = math.min(n.max_hitpoints, n.hitpoints + 12) end
          n.status.poisoned = false
          n.status.slowed = false
          if n.hitpoints > before then label(n, "+" .. (n.hitpoints - before), "#ffffa0") end
        end
      end } },
    apply = function(u)
      wesnoth.wml_actions.animate_unit { flag = "healing", T.filter { id = u.id } }
      sfx("heal.wav")
      for _, n in ipairs(wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } }) do
        local before = n.hitpoints
        if not n.status.unhealable then n.hitpoints = math.min(n.max_hitpoints, n.hitpoints + 8) end
        n.status.poisoned = false
        if n.hitpoints > before then label(n, "+" .. (n.hitpoints - before), "#60ff60") end
      end
    end },
  -- tricksters / nightblades: smoke screen (the fighter may still move afterwards)
  { ability = "bfw_sk_smoke", cap = 1, name = "Дымовая завеса",
    text = "Боец и соседние союзники невидимы для врагов, пока те не подойдут вплотную, — до начала вашего следующего хода. Боец теряет атаку, но может ещё двигаться.",
    apply = function(u)
      sfx("bfw/smoke.ogg")
      local list = wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } }
      list[#list + 1] = u
      for _, n in ipairs(list) do
        wesnoth.units.add_modification(n, "object", { id = "bfw_smoke", duration = "turn", silent = true, take_only_once = false,
          T.effect { apply_to = "new_ability", T.abilities { T.hides { id = "bfw_smoke", name = "в дыму", female_name = "в дыму",
            description = "Скрыт дымовой завесой до начала следующего хода армии: враги не видят бойца, пока не подойдут вплотную.",
            affect_self = true } } } })
        label(n, "в дыму", "#b0b0b0")
      end
    end },
  -- harpooners / whalers: pull an enemy two hexes away next to the fighter (keeps the attack)
  { ability = "bfw_sk_harpoon", cap = 1, name = "Гарпун",
    keep_attack = true,
    text = "Боец подтягивает врага, стоящего через одну клетку, вплотную к себе. Не действует на лидеров, героев сценария и бойцов выше уровнем. После этого боец не может ходить, но атаковать может.",
    none = "некого подтянуть: нужен враг через клетку",
    targets = function(u)
      local out = {}
      for _, e in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = u.side } },
          T.filter_location { x = u.x, y = u.y, radius = 2 } }) do
        if wesnoth.map.distance_between(u.x, u.y, e.x, e.y) == 2 and not e.canrecruit and not e.status.petrified
            and not (e.role and e.role ~= "") and e.level <= u.level and e:matches { T.filter_vision { side = u.side, visible = true } } then
          local best, bd
          for _, h in ipairs({ wesnoth.map.get_adjacent_hexes({ u.x, u.y }) }) do
            local hx, hy = h[1] or h.x, h[2] or h.y
            if wesnoth.current.map:on_board(hx, hy) and wesnoth.map.distance_between(hx, hy, e.x, e.y) == 1
                and not wesnoth.units.get(hx, hy) and e:movement_on({ hx, hy }) < 20 then
              local d = wesnoth.units.defense_on(e, { hx, hy })
              if not bd or d < bd then best, bd = { hx, hy }, d end
            end
          end
          if best then out[#out + 1] = { unit = e, x = best[1], y = best[2] } end
        end
      end
      return out
    end,
    apply = function(u, t)
      local e = t.unit
      sfx("bfw/harpoon.ogg")
      wesnoth.wml_actions.animate_unit { flag = "attack", hits = true, T.filter { id = u.id },
        T.primary_attack { range = "ranged" }, T.facing { x = e.x, y = e.y } }
      wesnoth.wml_actions.move_unit { id = e.id, to_x = t.x, to_y = t.y, fire_event = false, check_passability = false }
      u.moves = 0
      label(e, "подтянут", "#80c0ff")
    end },
  -- grove wardens: roots slow every adjacent enemy until the end of its next turn
  -- (troll seers carry the same order as «Гул земли»: ability key bfw_view=quake, see order_view below)
  { ability = "bfw_sk_roots", cap = 1, name = "Хватка корней",
    text = "Корни опутывают всех соседних врагов: они замедлены (урон и передвижение вдвое меньше) до конца своего следующего хода. Боец теряет атаку в этот ход.",
    none = "рядом нет врагов",
    views = { quake = { name = "Гул земли", sound = "bfw/quake.ogg", mark = "сбит с ног", color = "#e0b070",
      text = "Земля уходит из-под ног у всех соседних врагов: они замедлены (урон и передвижение вдвое меньше) до конца своего следующего хода. Боец теряет атаку в этот ход." } },
    targets_any = function(u)
      return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = u.side } }, T.filter_adjacent { id = u.id } } > 0
    end,
    apply = function(u, _, o)
      sfx(o and o.sound or "bfw/roots.ogg")
      for _, e in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = u.side } }, T.filter_adjacent { id = u.id } }) do
        if not e.status.petrified and not e.status.unslowable then
          e.status.slowed = true
          label(e, o and o.mark or "опутан", o and o.color or "#80ff80")
        end
      end
    end },
  -- warlords: war cry, adjacent allies get one more move right now
  { ability = "bfw_sk_warcry", cap = 1, name = "Клич атамана",
    text = "Соседние союзники сразу получают +1 к передвижению на этот ход. Сам атаман теряет атаку.",
    none = "рядом нет союзников",
    targets_any = function(u)
      return #wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } } > 0
    end,
    apply = function(u)
      sfx("bfw/warcry.ogg")
      wesnoth.wml_actions.animate_unit { flag = "levelin", T.filter { id = u.id } }
      for _, n in ipairs(wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } }) do
        n.moves = n.moves + 1
        label(n, "+1 шаг", "#ffd080")
      end
    end },
}

-- the order's look for this unit: the bfw_view key of its order ability (e.g. "quake"), or nil
local function order_view(u, id)
  for _, ab in ipairs(wml.get_child(u.__cfg, "abilities") or {}) do
    if type(ab[2]) == "table" and ab[2].id == id and ab[2].bfw_view then return ab[2].bfw_view end
  end
end

-- patch 0089: charges and the reason an order is not on the long-press menu («Боец» card, «Приказ: … — недоступен»)
-- left, cap, why (nil = can be given now) of the fighter's order with this ability
function bfw.order_left(u, ability)
  local o
  for _, cand in ipairs(ORDERS) do if cand.ability == ability then o = cand end end
  if not o or not u:matches { ability = ability } then return nil end
  local used = tonumber(u.variables.bfw_order_used) or 0
  local left = math.max(0, o.cap - used)
  local why
  if left == 0 or u.variables.bfw_order_spent then why = "в этом бою приказ уже отдан"
  elseif u.attacks_left < 1 then why = "нет атаки: приказ отдают вместо атаки"
  elseif ability == "bfw_sk_roots" and #wesnoth.units.find_on_map { T.filter_adjacent { id = u.id }, T.filter_side { T.enemy_of { side = u.side } } } == 0 then
    why = "рядом нет врагов"
  elseif ability == "bfw_sk_warcry" and #wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } } == 0 then
    why = "рядом нет союзников"
  end
  return left, o.cap, why
end
-- the menu's «недоступен» item: a floating note with the reason, nothing changes
function bfw.order_why(ability)
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  undoable()
  if not u then return end
  local left, cap, why = bfw.order_left(u, ability)
  if left then label(u, (why or "приказ доступен") .. " (осталось " .. left .. " из " .. cap .. ")", "#c0c0c0") end
end

-- ability: the order of the menu item («Приказ: …», one item per order); without it, the fighter's first order
function bfw.order(ability)
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u or not player_side(u.side) or u.side ~= wesnoth.current.side or u.attacks_left < 1 then undoable() return end
  local o
  for _, cand in ipairs(ORDERS) do
    if (not ability or cand.ability == ability) and u:matches { ability = cand.ability } then o = cand break end
  end
  if not o then undoable() return end
  local view = o.views and o.views[order_view(u, o.ability)]
  if view then
    local merged = {}
    for k, v in pairs(o) do merged[k] = v end
    for k, v in pairs(view) do merged[k] = v end
    o = merged
  end
  local used = u.variables.bfw_order_used or 0
  local img = u.__cfg.image or "wesnoth-icon.png"
  -- the menu hides a spent order; what it cannot see (no target) is a floating note, not a window
  local function say_no(text)
    label(u, text, "#c0c0c0")
    undoable()
  end
  if used >= o.cap then
    u.variables.bfw_order_spent = true
    return say_no("в этом бою приказ уже отдан")
  end
  local msg = o.text .. "\n\nОсталось: " .. (o.cap - used)
  local target
  if o.targets then
    local ts = o.targets(u)
    if #ts == 0 then return say_no(o.none) end
    local opts = {}
    for _, t in ipairs(ts) do
      opts[#opts + 1] = { image = t.unit.__cfg.image or "", label = esc(uname(t.unit)) .. " · " .. t.unit.hitpoints .. "/" .. t.unit.max_hitpoints }
    end
    opts[#opts + 1] = { label = "Отмена" }
    target = ts[gui.get_user_choice({ speaker = "narrator", image = img, caption = o.name, message = msg .. "\n\nКого подтянуть?" }, opts)]
    if not target then undoable() return end
  else
    if o.targets_any and not o.targets_any(u) then return say_no(o.none) end
    if gui.get_user_choice({ speaker = "narrator", image = img, caption = o.name, message = msg }, { { label = "Применить" }, { label = "Отмена" } }) ~= 1 then
      undoable()
      return
    end
  end
  u.variables.bfw_order_used = used + 1
  if used + 1 >= o.cap then u.variables.bfw_order_spent = true end
  if not o.keep_attack then u.attacks_left = 0 end
  o.apply(u, target, o)
  hint_once("bfw_hint_orders", u)
end
end   -- scope: Orders: shield wall (heavy infantry) and healing burst (drui

-- ===================================================================
-- Chronicle display, army fate clean-up, healer growth, zone-of-control hints
-- ===================================================================
-- the campaign chronicle keeps the last CHRON_KEEP scenarios as pages (bfw_chron_list[]);
-- older pages are dropped and only counted (bfw_chron_old)
local apply_fate   -- used after the scope below
do   -- scope: Chronicle display, army fate, healer growth, zone-of-control (keeps the main chunk under Lua's 200-locals limit)
local CHRON_KEEP = 12

-- older saves: one long string, entries "<b>title</b>\ntext" separated by blank lines
local function chron_parse_old(all, list)
  if type(all) ~= "string" or all == "" then return list end
  local s = "\n\n" .. all
  local starts = {}
  local i = 1
  while true do
    local a = s:find("\n\n<b>", i, true)
    if not a then break end
    starts[#starts + 1] = a
    i = a + 1
  end
  for k, a in ipairs(starts) do
    local chunk = s:sub(a + 2, (starts[k + 1] or (#s + 1)) - 1)
    local title, text = chunk:match("^<b>(.-)</b>\n(.*)$")
    if title then list[#list + 1] = { title = title, text = text } end
  end
  if #starts == 0 then list[#list + 1] = { title = "Раньше", text = all } end
  return list
end

local function chron_pages()
  local list = chron_parse_old(wml.variables.bfw_chron_all, {})
  for _, p in ipairs(wml.array_access.get("bfw_chron_list")) do list[#list + 1] = p end
  wml.variables.bfw_chron_all = nil
  return list
end

local function chron_store(list)
  local old = tonumber(wml.variables.bfw_chron_old) or 0
  while #list > CHRON_KEEP do
    table.remove(list, 1)
    old = old + 1
  end
  wml.variables.bfw_chron_old = old > 0 and old or nil
  wml.array_access.set("bfw_chron_list", list)
end

local function show_scenario_chronicle()
  local cur = wml.variables.bfw_chron_scn
  if not cur or cur == "" then return end
  local title = esc(wesnoth.scenario.name or "")
  local _, lines = cur:gsub("\n", "")
  if lines >= 1 then
    if bfw.chron_hold then
      bfw.chron_held = { title = title, text = cur }   -- the final saga shows it (bfw.on_victory below)
    else
      wesnoth.wml_actions.message { speaker = "narrator", image = "items/book3.png", caption = "Летопись: " .. title, message = cur }
    end
  end
  local list = chron_pages()
  list[#list + 1] = { title = title, text = cur }
  chron_store(list)
  wml.variables.bfw_chron_scn = nil
end

local _victory = bfw.on_victory
function bfw.on_victory()
  local leaving = {}
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if u.variables.bfw_temp then leaving[#leaving + 1] = u end
  end
  for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do
    if u.variables.bfw_temp then leaving[#leaving + 1] = u end
  end
  for _, u in ipairs(leaving) do
    if u.variables.bfw_bond then
      local p = find_any(u.variables.bfw_bond)
      if p and p.id ~= u.id and p.variables.bfw_bond == u.id then break_bond(p) end
    end
    u:erase()
  end
  local fought = wml.variables.bfw_scn_fought
  wml.variables.bfw_scn_fought = nil
  if not fought then
    show_scenario_chronicle()
    return
  end
  if wml.variables.bfw_scn_counted ~= wesnoth.scenario.id then
    wml.variables.bfw_scn_counted = wesnoth.scenario.id
    wml.variables.bfw_scn_count = (tonumber(wml.variables.bfw_scn_count) or 0) + 1
  end
  _victory()
  if player_side(1) then
    bfw.glory(bfw.victory_glory(), true)
    if not wml.variables.bfw_glory_told then
      wml.variables.bfw_glory_told = true
      bfw.chron("Победа приносит армии славу. Всего славы: " .. (wml.variables.bfw_glory or 0) .. " (её тратят в штабе — долгое нажатие на лидера → «Штаб»).")
    end
  end
  -- victory rewards that write chronicle lines (coin / purse gold, relic awakening: bfw.c1_victory) belong to THIS page
  for _, f in ipairs(bfw.victory_before_page) do
    local ok, err = pcall(f)
    if not ok then pcall(wesnoth.log, "error", "BforW victory: " .. tostring(err), true) end
  end
  show_scenario_chronicle()
end

-- the chronicle for the Штаб «Летопись» tab: pages oldest first ({ title, text }), and how many old ones were dropped
function bfw.chron_view()
  local pages = chron_parse_old(wml.variables.bfw_chron_all, {})
  for _, p in ipairs(wml.array_access.get("bfw_chron_list")) do pages[#pages + 1] = { title = tostring(p.title), text = tostring(p.text) } end
  local cur = wml.variables.bfw_chron_scn or ""
  if cur ~= "" then pages[#pages + 1] = { title = "Этот бой", text = cur, now = true } end
  return pages, tonumber(wml.variables.bfw_chron_old) or 0
end

-- read-only: an older save's long string is shown as pages but converted only at the next victory
-- with_saga (Штаб → «Летопись и сага»): the saga is the first line of the list
function bfw.show_chronicle(with_saga)
  local pages = chron_parse_old(wml.variables.bfw_chron_all, {})
  for _, p in ipairs(wml.array_access.get("bfw_chron_list")) do pages[#pages + 1] = { title = p.title, text = p.text } end
  local cur = wml.variables.bfw_chron_scn or ""
  if cur ~= "" then pages[#pages + 1] = { title = "Этот бой", text = cur } end
  msfx("chronicle")
  if #pages == 0 and not with_saga then
    wesnoth.wml_actions.message { speaker = "narrator", image = "items/book3.png", caption = "Летопись отряда",
      message = "Пока летописцу нечего записать. Сражайтесь — и о ваших бойцах сложат истории." }
    return
  end
  local old = tonumber(wml.variables.bfw_chron_old) or 0
  local top = with_saga and 1 or 0
  while true do
    local opts = {}
    if with_saga then opts[1] = { image = "items/book5.png~SCALE_INTO(40,40)", label = "Сага отряда — итоги похода" } end
    for i = #pages, 1, -1 do
      local _, n = tostring(pages[i].text):gsub("\n", "")
      opts[#opts + 1] = { label = tostring(pages[i].title) .. " · " .. (n + 1) }
    end
    opts[#opts + 1] = { label = "Закрыть" }
    local msg = (#pages > 0 and "Выберите бой, чтобы прочитать запись (свежие — сверху)." or "Пока летописцу нечего записать о боях.")
      .. (old > 0 and ("\nЗаписи о " .. old .. " самых ранних боях уже не поместились в летопись — итоги похода хранит «Сага отряда».") or "")
    local i = gui.get_user_choice({ speaker = "narrator", image = "items/book3.png", caption = with_saga and "Летопись и сага" or "Летопись отряда", message = msg }, opts)
    if with_saga and i == 1 then
      bfw.saga(false)
    else
      if not i or i <= top or i > #pages + top then return end
      local p = pages[#pages + 1 - (i - top)]
      wesnoth.wml_actions.message { speaker = "narrator", image = "items/book3.png", caption = "Летопись: " .. tostring(p.title), message = tostring(p.text) }
    end
  end
end

-- the army fate feature was removed: clean it up from older saves
function apply_fate(u)
  if u.variables.bfw_fate_gone then return end
  u.variables.bfw_fate_gone = true
  if has_object(u, "bfw_fate") then
    local full = u.moves == u.max_moves
    wesnoth.units.remove_modifications(u, { id = "bfw_fate" })
    if full then u.moves = u.max_moves end
  end
end
local function mark_no_zoc(u)
  if u.zoc then
    if u.variables.bfw_nozoc then
      u.variables.bfw_nozoc = nil
      wesnoth.units.remove_modifications(u, { id = "bfw_nozoc" })
    end
    return
  end
  if #u.attacks == 0 or u.variables.bfw_nozoc then return end
  u.variables.bfw_nozoc = true
  wesnoth.units.add_modification(u, "object", { id = "bfw_nozoc", silent = true, take_only_once = false,
    T.effect { apply_to = "new_ability", T.abilities { T.dummy { id = "bfw_nozoc", name = "без зоны контроля",
      female_name = "без зоны контроля",
      description = "У этого бойца нет зоны контроля (так у всех бойцов 0-го уровня): враги могут свободно проходить мимо него." } } } })
end

function bfw.on_unit_placed()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  mark_no_zoc(u)
  if player_side(u.side) then apply_fate(u) end
end

function bfw.prestart_marks()
  for _, u in ipairs(wesnoth.units.find_on_map {}) do mark_no_zoc(u) end
  for _, u in ipairs(side1_units()) do apply_fate(u) end
  wml.variables.bfw_fate = nil   -- the removed «Судьба армии» (older saves)
end

-- healers learn from every wounded ally they actually tend
-- 'side turn' (before healing): remember wounded neighbours; 'turn refresh' (after healing): reward
function bfw.healers_pre()
  local side = wesnoth.current.side
  if not player_side(side) or wesnoth.current.turn <= 1 then return end
  for _, h in ipairs(wesnoth.units.find_on_map { side = side, ability = "healing,curing" }) do
    local list = {}
    for _, a in ipairs(wesnoth.units.find_on_map { side = side, T.filter_adjacent { id = h.id } }) do
      if a.hitpoints < a.max_hitpoints then list[#list + 1] = a.x .. "," .. a.y .. ":" .. a.hitpoints end
    end
    h.variables.bfw_patients = (#list > 0) and table.concat(list, ",") or nil
  end
end

-- who really healed a patient: the engine heals a unit once, by the strongest adjacent healer ([heals] value; a
-- poisoned one is cured by a curer instead and gets no healing that turn), so only that healer earns the healer XP and
-- the hidden-path count (bfw_hb_heals). Until patch 0088 every healer next to the patient was credited (two healers by
-- one patient: both). Equal strength: the one longest in the army (lowest underlying_id). No text promises shared
-- credit («Лекари учатся у каждого раненого, которого лечат», «спас тяжелораненых»).
local function heal_value(h)
  local best = 0
  local cfg = h.__cfg
  local ab = cfg and wml.get_child(cfg, "abilities")
  if ab then
    for i = 1, #ab do
      local tag, cfg = ab[i][1], ab[i][2]
      if tag == "heals" then best = math.max(best, tonumber(cfg.value) or 0) end
    end
  end
  return best
end
-- cured: only a real curer of neighbours (core «curing», the mastery «Противоядие»). Patch 0100: was ability_type=cures,
-- which matches nothing (curing is [heals] poison=cured), so every [heals] neighbour was credited with the cure.
local CURERS = "curing,bfw_m_antidote"
bfw.CURERS = CURERS
function bfw.heal_owner(a, cured)
  local best, bv, bu
  local f = { side = a.side, T.filter_adjacent { id = a.id } }
  if cured then f.ability = CURERS else f.ability_type = "heals" end
  for _, h in ipairs(wesnoth.units.find_on_map(f)) do
    if h.id ~= a.id then
      local v = cured and 1 or heal_value(h)
      local hc = h.__cfg
      local uid = tonumber(hc and hc.underlying_id) or 0
      if not best or v > bv or (v == bv and uid < bu) then best, bv, bu = h, v, uid end
    end
  end
  return best
end

function bfw.healers()
  local side = wesnoth.current.side
  if not player_side(side) then return end
  for _, h in ipairs(wesnoth.units.find_on_map { side = side, ability = "healing,curing" }) do
    local rec = h.variables.bfw_patients
    h.variables.bfw_patients = nil
    if rec then
      local before = {}
      for xy, hp in rec:gmatch("(%d+,%d+):(%d+)") do before[xy] = tonumber(hp) end
      local n = 0
      -- only healing the healer gave: not on a village, not self-regenerating, more than rest healing (+2)
      for _, a in ipairs(wesnoth.units.find_on_map { side = side, T.filter_adjacent { id = h.id },
          T["not"] { T.filter_location { terrain = "*^V*" } }, T["not"] { ability_type = "regenerate" } }) do
        local hp = before[a.x .. "," .. a.y]
        if hp and a.hitpoints - hp > 2 and not outsider(a) then
          local o = bfw.heal_owner(a, false)
          if not o or o.id == h.id then n = n + 1 end
        end
      end
      if n > 0 and h.experience < h.max_experience - 1 then
        h.experience = math.max(h.experience, math.min(h.max_experience - 1, h.experience + math.min(2, n)))   -- bugfix: never lowers XP
        hint_once("bfw_hint_healers", h)
      end
    end
  end
  -- first enemy skirmisher in sight
  if not wml.variables.bfw_hint_skirm then
    local sk = wesnoth.units.find_on_map { ability = "skirmisher", T.filter_side { T.enemy_of { side = side } },
      T.filter_vision { side = side, visible = true } }[1]
    if sk then
      wesnoth.interface.float_label(sk.x, sk.y, "<span color='#ffb060'>неуловимый</span>")
      hint_once("bfw_hint_skirm", sk)
    end
  end
end
end   -- scope: Chronicle display, army fate, healer growth, zone-of-control

-- ===================================================================
-- Glory and the war council (campaign-long upgrade tree)
-- ===================================================================
local has_node, NODES, apply_army, reserves, prayer   -- used after the scope below
do   -- scope: Glory and the war council (campaign-long upgrade tree) (keeps the main chunk under Lua's 200-locals limit)
function bfw.glory(n, threat)
  if not player_side(1) then return end
  wml.variables.bfw_glory = (wml.variables.bfw_glory or 0) + n
  wml.variables.bfw_glory_total = (wml.variables.bfw_glory_total or 0) + n
  if threat then wml.variables.bfw_threat_glory = (tonumber(wml.variables.bfw_threat_glory) or 0) + n end
  local l = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
  if l then label(l, "+" .. n .. " славы", "#ffe080") end
  hint_once("bfw_hint_glory")
end

function has_node(id)
  local s = wml.variables.bfw_council or ""
  return s:find("," .. id .. ",", 1, true) ~= nil
end

NODES = {
  -- Сталь
  { id = "finish", short = "+30% урона по врагу, у кого ≤¼ здоровья", branch = "Сталь", tier = 1, cost = 4, name = "Добить раненого",
    text = "Атаки по врагу, у которого осталось не больше четверти здоровья, наносят +30% урона. Такие бонусы к урону не складываются: действует самый сильный." },
  { id = "onslaught", short = "+15% в ближнем бою после 3+ клеток пути", branch = "Сталь", tier = 2, cost = 7, name = "Натиск",
    text = "Боец, который за этот ход прошёл не меньше трёх клеток, бьёт в ближнем бою на 15% сильнее. Такие бонусы к урону не складываются: действует самый сильный." },
  { id = "reserves", short = "приказ: 2 верных бойца на один бой", branch = "Сталь", tier = 3, cost = 10, name = "Резервы короны",
    text = "Раз за бой лидер может призвать двух верных бойцов (самый дешёвый тип из вашего найма) — бесплатно и без содержания. После боя резерв уходит." },
  -- Хитрость
  { id = "scouts", short = "видно окрестности вражеских лидеров", branch = "Хитрость", tier = 1, cost = 4, name = "Лазутчики",
    text = "В начале каждого боя лазутчики приоткрывают туман вокруг вражеских лидеров." },
  { id = "paths", short = "1-й ход: без зоны контроля врага", branch = "Хитрость", tier = 2, cost = 7, name = "Тайные тропы",
    text = "В первый ход каждого боя ваши бойцы не задерживаются в зоне контроля врагов." },
  { id = "defectors", short = "на 2-м ходу враг перебегает к вам", branch = "Хитрость", tier = 3, cost = 10, name = "Перебежчики",
    text = "В начале вашего второго хода в каждом бою на вашу сторону может перейти один видимый вражеский новобранец 1-го уровня (обычный боец из найма врага, не лидер и не сюжетный герой). Если такого на виду нет, никто не перейдёт. После боя перебежчик уходит своей дорогой." },
  -- Дух
  { id = "laststand", short = "+20% урона, когда ≤30% здоровья", branch = "Дух", tier = 1, cost = 4, name = "Последний рубеж",
    text = "Бойцы, у которых осталось не больше 30% здоровья, наносят на 20% больше урона. Не складывается с «Добить раненого», натиском, отвагой и местью: действует самый сильный бонус." },
  { id = "memory", short = "+1 к урону после 3 павших ветеранов, +2 после 7", branch = "Дух", tier = 2, cost = 7, name = "Память павших",
    text = "Павшие ветераны (2-го уровня и выше) не забыты: после трёх павших все атаки армии наносят на 1 урона больше, после семи — на 2 больше (учитывается со следующего боя)." },
  { id = "miracle", short = "приказ: всем +8 здоровья, яд снят", branch = "Дух", tier = 3, cost = 10, name = "Молитва",
    text = "Раз за бой лидер может вознести молитву: все ваши бойцы восстанавливают 8 здоровья и излечиваются от яда. Лидер теряет атаку в этот ход." },
  { id = "retribution", short = "сразил врага — ещё атака (раз за бой)", branch = "Сталь", tier = 4, cost = 14, name = "Удар возмездия",
    text = "Раз за бой каждый боец, сразивший врага, сразу получает ещё одну атаку." },
  { id = "falsecamp", short = "враг теряет 15% золота", branch = "Хитрость", tier = 4, cost = 14, name = "Ложный лагерь",
    text = "В начале каждого боя враг тратит силы на ложный лагерь: вражеские командиры теряют 15% золота. С допросом пленного не складывается: действует больший урон казне, не больше 20% за бой." },
  { id = "banner", short = "приказ: +15% урона соседям лидера", branch = "Дух", tier = 4, cost = 12, name = "Знамя",
    text = "Раз за бой лидер может поднять знамя: он и соседние с ним бойцы бьют на 15% сильнее до вашего следующего хода. Не складывается с другими такими же бонусами: действует самый сильный." },
  { id = "unity", short = "соседи лидера: +4 здоровья в ход", branch = "Общая", tier = 5, cost = 8, name = "Единство", needs = { "onslaught", "paths", "memory" },
    text = "Открывается после двух доктрин второго уровня из разных ветвей. Лидер вдохновляет соседей: союзники рядом с ним восстанавливают 4 здоровья в начале хода." },
}

-- balance Д11: doctrines that act once at the start of a battle (turn 1: Лазутчики, Тайные тропы, Ложный лагерь;
-- side 1 turn 2: Перебежчики). Bought after that moment they act from the next battle on; in the campaign's last
-- battle never. nil = acts in this battle (or no battle here), "next" | "last"
local LATE_NODES = { scouts = 1, paths = 1, falsecamp = 1, defectors = 2 }
function bfw.node_late(id)
  local t = LATE_NODES[id]
  if not t or no_battle() then return nil end
  if wesnoth.current.turn < t then return nil end
  return bfw.no_battle_ahead() and "last" or "next"
end
function bfw.node_late_text(id)
  local l = bfw.node_late(id)
  if l == "next" then return "Вступит со следующего боя: в этом бою её момент уже прошёл." end
  if l == "last" then return "Это последний бой похода: доктрина срабатывает в начале боя и в этом походе уже не подействует." end
  return nil
end

local function node_open(n)
  if has_node(n.id) then return false end
  if n.needs then
    local c = 0
    for _, id in ipairs(n.needs) do if has_node(id) then c = c + 1 end end
    return c >= 2
  end
  if n.tier == 1 then return true end
  for _, m in ipairs(NODES) do
    if m.branch == n.branch and m.tier == n.tier - 1 then return has_node(m.id) end
  end
  return false
end

-- army-wide objects granted by doctrines
local function army_objects()
  local list = {}
  if has_node("finish") then
    -- v2 (design review): +40% -> +30%; the prefix replaces the older object in existing saves
    list[#list + 1] = { id = "bfw_doc_finish_v2", prefix = "bfw_doc_finish", T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.damage { id = "bfw_fury", unique_id = "bfw_finish", name = "добить раненого", description = "+30% к урону по врагу, у которого осталось не больше четверти здоровья (доктрина «Добить раненого»).",
        multiply = 1.3, T.filter_opponent { formula = "hitpoints * 4 <= max_hitpoints" } } } } }
  end
  if has_node("onslaught") then
    list[#list + 1] = { id = "bfw_doc_onslaught", T.effect { apply_to = "attack", range = "melee", T.set_specials { mode = "append",
      T.damage { id = "bfw_fury", unique_id = "bfw_onslaught", name = "натиск", description = "+15% к урону в ближнем бою, если перед атакой боец прошёл не меньше трёх клеток (доктрина «Натиск»).",
        multiply = 1.15, active_on = "offense", T.filter_self { formula = "if(wml_vars.bfw_walked, wml_vars.bfw_walked, 0) >= 3" } } } } }
  end
  if has_node("laststand") then
    -- v3 (balance r11): the fury group (finish, onslaught, brave, vengeful), was bfw_rage in v2 (patch 0020);
    -- the prefix replaces the older object in existing saves
    list[#list + 1] = { id = "bfw_doc_laststand_v3", prefix = "bfw_doc_laststand", T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.damage { id = "bfw_fury", unique_id = "bfw_laststand", name = "последний рубеж", description = "+20% к урону, пока у бойца не больше 30% здоровья (доктрина «Последний рубеж»). Не складывается с «Добить раненого», натиском, отвагой и местью: действует сильнейший бонус.",
        multiply = 1.2, T.filter_self { formula = "hitpoints * 10 <= max_hitpoints * 3" } } } } }
  end
  if has_node("unity") then
    list[#list + 1] = { id = "bfw_doc_unity", leader_only = true, T.effect { apply_to = "new_ability", T.abilities {
      T.heals { id = "bfw_unity", name = "единство", female_name = "единство", value = 4, affect_allies = true, affect_self = false,
        description = "Союзники рядом с лидером восстанавливают 4 здоровья в начале хода.", T.affect_adjacent {} } } } }
  end
  if has_node("memory") then
    -- balance Д9: flat +1 after 3 fallen veterans, +2 after 7 (was +1% per fallen up to 10%, which the engine rounded
    -- away on most attacks). v2 ids; the prefix replaces the old bfw_doc_memory_<n> objects of existing saves
    local v = bfw.memory_bonus()
    if v > 0 then
      list[#list + 1] = { id = "bfw_doc_memory_v2_" .. v, prefix = "bfw_doc_memory_",
        name = "Память павших", description = "Павшие ветераны не забыты: +" .. v .. " к урону всех атак.",
        T.effect { apply_to = "attack", increase_damage = v } }
    end
  end
  return list
end

-- «Память павших»: the flat damage bonus for the stored count of fallen veterans (0 / 1 / 2)
local MEMORY_STEPS = { 3, 7 }
function bfw.memory_bonus(fallen)
  fallen = fallen or wml.variables.bfw_fallen or 0
  local v = 0
  for i, n in ipairs(MEMORY_STEPS) do if fallen >= n then v = i end end
  return v
end
function bfw.memory_state_text()
  local f = wml.variables.bfw_fallen or 0
  local v = bfw.memory_bonus(f)
  local nxt = MEMORY_STEPS[v + 1]
  return "Павших ветеранов: " .. f .. (v > 0 and (" — сейчас +" .. v .. " к урону") or " — бонуса пока нет")
    .. (nxt and (", +" .. (v + 1) .. " с " .. nxt .. "-го павшего") or "") .. "."
end

function apply_army(u)
  if u.side ~= 1 or not player_side(1) or charmed(u) then return end
  local have = {}
  local mods0 = wml.get_child(u.__cfg, "modifications")
  if mods0 then for ob in wml.child_range(mods0, "object") do if ob.id then have[ob.id] = true end end end
  if has_node("memory") and bfw.memory_bonus() == 0 then
    -- balance Д9: an old +1%/+2% object (fewer than 3 fallen) carries no bonus now
    for id in pairs(have) do
      if id:sub(1, 15) == "bfw_doc_memory_" then wesnoth.units.remove_modifications(u, { id = id }) end
    end
  end
  for _, o in ipairs(army_objects()) do
    if not have[o.id] and not (o.leader_only and not u.canrecruit) then
      if o.prefix then
        -- replace an older value of the same doctrine
        local mods = wml.get_child(u.__cfg, "modifications")
        if mods then
          for obj in wml.child_range(mods, "object") do
            if obj.id and obj.id:sub(1, #o.prefix) == o.prefix then wesnoth.units.remove_modifications(u, { id = obj.id }) end
          end
        end
      end
      local cfg = { id = o.id, name = o.name, description = o.description, duration = "forever", silent = o.name == nil, take_only_once = false }
      for _, e in ipairs(o) do cfg[#cfg + 1] = e end
      wesnoth.units.add_modification(u, "object", cfg)
    end
  end
end

function bfw.apply_army_all()
  if not player_side(1) then return end
  for _, u in ipairs(side1_units()) do apply_army(u) end
end

function reserves()
  local side = wesnoth.sides[1]
  local leader = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
  if not leader then
    -- the order is on the leader's menu; without a leader nothing happens and the order stays unused
    return false
  end
  local best, cost = nil, 1e9
  local pool = {}
  for _, t in ipairs(side.recruit) do pool[#pool + 1] = t end
  for _, t in ipairs(leader.extra_recruit or {}) do pool[#pool + 1] = t end
  for _, t in ipairs(pool) do
    local ut = wesnoth.unit_types[t]
    if ut and ut.cost < cost then best, cost = t, ut.cost end
  end
  if not best then
    label(leader, "в этом бою призывать некого", "#c0c0c0")
    return false
  end
  local placed = 0
  for i = 1, 2 do
    local u = wesnoth.units.create { type = best, side = 1, random_traits = true, random_gender = true }
    local x, y = wesnoth.paths.find_vacant_hex(leader.x, leader.y, u)
    if x then
      if not u:matches { trait = "loyal" } then
        wesnoth.units.add_modification(u, "trait", { id = "loyal", name = "верный", female_name = "верная",
          description = "Не требует содержания. Резерв уйдёт после боя.", T.effect { apply_to = "loyal" } })
      end
      u.variables.bfw_temp = true
      u.moves = 0
      u.attacks_left = 0
      u:to_map(x, y)
      apply_fate(u)
      apply_army(u)
      u.moves = 0
      flash(u)
      placed = placed + 1
    end
  end
  if placed == 0 then return false end
  msfx("reserves")
  return true
end

-- «Молитва» costs the leader's attack this turn: the payer is the first side-1 leader on the map with an attack left
-- (several leaders: the first one the engine lists that can still attack). Until patch 0088 the order also worked after
-- the leader had attacked, or with no leader at all (nothing was paid).
function bfw.prayer_payer()
  for _, l in ipairs(wesnoth.units.find_on_map { side = 1, canrecruit = true }) do
    if (tonumber(l.attacks_left) or 0) > 0 then return l end
  end
end

function prayer()
  local leader = bfw.prayer_payer()
  if not leader then return false end   -- not spent: the caller keeps the order for later
  wesnoth.wml_actions.animate_unit { flag = "healing", T.filter { id = leader.id } }
  leader.attacks_left = 0
  sfx("magic-holy-2.ogg")
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if not u.status.unhealable then u.hitpoints = math.min(u.max_hitpoints, u.hitpoints + 8) end
    u.status.poisoned = false
  end
  return true
end

-- shared help: shown from the war council and from "Штаб → Справка"
local COUNCIL_GUIDE = "<b>Слава</b> — награда армии за подвиги: победы, лавры боя, титулы, реликвии, побратимство, месть, победу над чемпионом, победы легенд. "
  .. "Трофей или реликвия, которым не нашлось места («отличий уже три»), тоже становятся славой.\n\n"
  .. "<b>Доктрины</b> покупают за славу. Они действуют до конца кампании.\n\n"
  .. "<b>Сталь</b> — натиск и добивание.\n"
  .. "<b>Хитрость</b> — разведка и обман.\n"
  .. "<b>Дух</b> — стойкость и вера.\n\n"
  .. "В ветви доктрины идут по порядку: 1 → 2 → 3 → 4.\n"
  .. "<b>Единство</b> — общая вершина: нужны две доктрины 2-го уровня из разных ветвей.\n\n"
  .. "<b>Приказы армии</b> (Знамя, Молитва, Резервы короны) — раз за бой, если доктрина взята: Штаб → Приказы.\n"
  .. "<b>Орден</b> — 5 славы, раз за бой: личная награда бойцу, занимает отличие. Вручают в Штабе (Совет) или в окне «Боец»."
function bfw.council_guide_text() return COUNCIL_GUIDE end

function bfw.council_guide()
  wesnoth.wml_actions.message { speaker = "narrator", image = "misc/flag-red.png", caption = "Как устроен военный совет", message = COUNCIL_GUIDE }
end

-- the tree for the Штаб (Совет tab): every doctrine with its state
-- state: "taken" | "ok" (open, enough glory) | "poor" (open, not enough glory) | "closed"
function bfw.council_view()
  local glory = wml.variables.bfw_glory or 0
  local out = { glory = glory, total = wml.variables.bfw_glory_total or 0, nodes = {},
    can_act = player_side(1) and wesnoth.current.side == 1 }
  for _, n in ipairs(NODES) do
    local st = has_node(n.id) and "taken" or (node_open(n) and (glory >= n.cost and "ok" or "poor") or "closed")
    out.nodes[#out.nodes + 1] = { id = n.id, name = n.name, branch = n.branch, tier = n.tier, cost = n.cost,
      text = n.id == "memory" and (n.text .. " " .. bfw.memory_state_text()) or n.text,
      short = n.short, state = st, late = st ~= "taken" and bfw.node_late_text(n.id) or nil,
      late_last = st ~= "taken" and bfw.node_late(n.id) == "last" or nil }
  end
  return out
end
-- buy one doctrine (synced: the Штаб returns {act="buy", node=id}); false if it cannot be bought now
function bfw.council_buy(id)
  if not player_side(1) or wesnoth.current.side ~= 1 then return false end
  local glory = wml.variables.bfw_glory or 0
  for _, n in ipairs(NODES) do
    if n.id == id then
      if not node_open(n) or glory < n.cost then return false end
      wml.variables.bfw_glory = glory - n.cost
      wml.variables.bfw_council = (wml.variables.bfw_council or ",") .. n.id .. ","
      bfw.apply_army_all()
      msfx("council")
      bfw.chron("Военный совет принимает доктрину «" .. n.name .. "»." .. (bfw.node_late(n.id) == "next" and " Вступит со следующего боя." or ""))
      if bfw.ord_sync then bfw.ord_sync() end
      return true
    end
  end
  return false
end

function bfw.council_tree_text()
  local glory = wml.variables.bfw_glory or 0
  local lines = {}
  for _, br in ipairs({ "Сталь", "Хитрость", "Дух", "Общая" }) do
    lines[#lines + 1] = "<b>" .. br .. "</b>"
    for _, n in ipairs(NODES) do
      if n.branch == br then
        local mark = has_node(n.id) and "✓" or (node_open(n) and (glory >= n.cost and "→" or "○") or "·")
        lines[#lines + 1] = mark .. " " .. n.name .. " (" .. n.cost .. ")" .. (n.short and (" — <i>" .. n.short .. "</i>") or "")
      end
    end
  end
  lines[#lines + 1] = "\n✓ взято, → можно взять, ○ не хватает славы, · закрыто"
  return table.concat(lines, "\n")
end

function bfw.council_tree()
  local glory = wml.variables.bfw_glory or 0
  local lines = {}
  for _, br in ipairs({ "Сталь", "Хитрость", "Дух", "Общая" }) do
    lines[#lines + 1] = "<b>" .. br .. "</b>"
    for _, n in ipairs(NODES) do
      if n.branch == br then
        local mark = has_node(n.id) and "✓" or (node_open(n) and (glory >= n.cost and "→" or "○") or "–")
        -- phone: the short note goes on its own line
        lines[#lines + 1] = mark .. " " .. n.name .. " (" .. n.cost .. ")"
        if n.short then lines[#lines + 1] = "    <span size='small'><i>" .. n.short .. "</i></span>" end
      end
    end
  end
  lines[#lines + 1] = "\n✓ взято, → можно взять, ○ не хватает славы, – закрыто"
  wesnoth.wml_actions.message { speaker = "narrator", image = "misc/flag-red.png", caption = "Древо доктрин", message = table.concat(lines, "\n") }
end

function bfw.council()
  if not player_side(1) or wesnoth.current.side ~= 1 then undoable() return end
  local bought = false
  while true do
    local glory = wml.variables.bfw_glory or 0
    -- order (UX pass): doctrines that can be taken now, then the rest of the open ones (✗), the medal, the tree, the guide.
    -- The army orders (Знамя, Молитва, Резервы короны): Штаб → Приказы.
    local opts, acts = {}, {}
    for pass = 1, 2 do
      for _, n in ipairs(NODES) do
        local ok = glory >= n.cost
        if node_open(n) and ok == (pass == 1) then
          opts[#opts + 1] = { label = (ok and "" or "✗ ") .. n.branch .. ": " .. n.name .. " · " .. n.cost }
          local late = bfw.node_late_text(n.id)   -- Д11
          acts[#acts + 1] = { kind = "buy", node = n, ok = ok, text = n.text .. (late and ("\n\n<i>" .. late .. "</i>") or "") }
        end
      end
    end
    local used = wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
    if bfw.medal_ok() then
      opts[#opts + 1] = { label = "Наградить орденом · 5 славы" }
      acts[#acts + 1] = { kind = "medal", text = "Раз за бой: орден бойцу на поле за 5 славы. На выбор один из двух орденов; орден остаётся с бойцом навсегда и занимает отличие.\n\nОрден можно вручить и из окна «Боец» (ячейка «Орден»)." }
    end
    opts[#opts + 1] = { label = "Всё древо доктрин" }
    acts[#acts + 1] = { kind = "tree" }
    opts[#opts + 1] = { label = "Как это устроено?" }
    acts[#acts + 1] = { kind = "guide" }
    opts[#opts + 1] = { label = "Закрыть" }
    local owned = {}
    for _, n in ipairs(NODES) do if has_node(n.id) then owned[#owned + 1] = n.name end end
    local msg = "Слава армии: " .. glory .. " (всего: " .. (wml.variables.bfw_glory_total or 0) .. ")\n"
      .. "Доктрины: " .. (#owned > 0 and table.concat(owned, ", ") or "пока нет") .. "\n\n"
      .. "<b>Нажмите на пункт</b> — откроется, что он даёт; там же его можно взять.\n"
      .. "Число — цена в славе. ✗ — пока не хватает славы."
    local i = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = "Военный совет", message = msg }, opts)
    local a = acts[i]
    if not a then
      if not bought then undoable() end
      return
    end
    local go = true
    if a.kind == "guide" or a.kind == "tree" then
      if a.kind == "guide" then bfw.council_guide() else bfw.council_tree() end
      go = false
    elseif a.text then
      local yes = a.kind == "buy" and ("Принять за " .. a.node.cost .. " славы") or (a.kind == "medal" and "Выбрать бойца") or "Отдать приказ"
      local cap = a.kind == "buy" and a.node.name or opts[i].label
      if a.kind == "buy" and not a.ok then
        gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = cap,
          message = a.text .. "\n\n<i>Пока не хватает славы (есть " .. glory .. ").</i>" }, { { label = "Назад" } })
        go = false
      else
        go = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = cap, message = a.text }, { { label = yes }, { label = "Назад" } }) == 1
      end
    end
    if not go then
      -- back to the council list
    elseif a.kind == "buy" then
      if a.ok then
        bought = true
        wml.variables.bfw_glory = glory - a.node.cost
        wml.variables.bfw_council = (wml.variables.bfw_council or ",") .. a.node.id .. ","
        bfw.apply_army_all()
        msfx("council")
        bfw.chron("Военный совет принимает доктрину «" .. a.node.name .. "»." .. (bfw.node_late(a.node.id) == "next" and " Вступит со следующего боя." or ""))
      end
    else
      local done
      if a.kind == "reserves" then done = reserves()
      elseif a.kind == "banner" then done = bfw.banner()
      elseif a.kind == "medal" then done = bfw.medal()
      else done = prayer() end
      if done ~= false then
        wml.variables.bfw_council_used_scn = wesnoth.scenario.id
        wml.variables.bfw_council_used = used .. "," .. a.kind
      elseif not bought then
        undoable()
      end
      return
    end
  end
end

-- start-of-battle doctrines (turn 1)
function bfw.council_turn1()
  if no_battle() then return end
  if not player_side(1) then return end
  bfw.apply_army_all()
  if has_node("scouts") then
    for _, l in ipairs(wesnoth.units.find_on_map { canrecruit = true, T.filter_side { T.enemy_of { side = 1 } } }) do
      wesnoth.wml_actions.lift_fog { x = l.x, y = l.y, radius = 3, multiturn = true, T.filter_side { side = 1 } }
      wml.variables.bfw_scout_spots = (wml.variables.bfw_scout_spots or "") .. l.x .. "," .. l.y .. ";"
    end
  end
  if has_node("paths") then
    for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
      wesnoth.units.add_modification(u, "object", { id = "bfw_doc_paths", duration = "turn", silent = true, take_only_once = false,
        T.effect { apply_to = "new_ability", T.abilities { T.skirmisher { id = "skirmisher", name = "тайные тропы",
          description = "В первый ход боя не задерживается в зоне контроля врагов.", affect_self = true } } } })
    end
  end
end
end   -- scope: Glory and the war council (campaign-long upgrade tree)

-- ===================================================================
-- Personalities: small quirks and battle remarks (floating text)
-- ===================================================================
local PERS_BY_ID   -- used after the scope below
do   -- scope: Personalities: small quirks and battle remarks (floating tex (keeps the main chunk under Lua's 200-locals limit)
local PERS = {
  { id = "brave", name = "храбрец", fname = "храбрая",
    description = "Лезет в самую гущу: +10% к урону, когда рядом нет ни одного союзника.",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_fury", unique_id = "bfw_p_brave", name = "отвага",
      description = "+10% к урону, если рядом нет союзников.", multiply = 1.1,
      T.filter_self { T["not"] { T.filter_adjacent { is_enemy = false } } } } } } },
    kill = { "Кто следующий?", "Один готов!", "За мной, если не трусите!" },
    grief = { "Я отомщу за тебя!", "Не зря, друг. Не зря." },
    levelup = { "Теперь меня не остановить!" } },
  { id = "cautious", name = "благоразумный", fname = "благоразумная",
    description = "Бережёт себя: +5% к сопротивлению режущему, колющему и крушащему урону, но −5% к урону.",
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } },
      T.effect { apply_to = "attack", increase_damage = "-5%" } },
    kill = { "Аккуратно... и готово.", "Без лишнего риска." },
    grief = { "Говорил же — не лезть вперёд...", "Надо держаться вместе." },
    levelup = { "Опыт — лучшая броня." } },
  { id = "boastful", name = "хвастун", fname = "хвастунья",
    description = "Каждая победа — повод для бахвальства: +2 опыта за каждое убийство и громкие речи после него.",
    effects = {},
    kill = { "Видали?! Это был я!", "Запишите в летопись!", "Ещё один на мой счёт!" },
    grief = { "Эх... а я ему ещё про свои подвиги не дорассказал." },
    levelup = { "Ну что, кто теперь главный герой?" } },
  { id = "vengeful", name = "мстительный", fname = "мстительная",
    description = "Не прощает обид: +15% к урону, если рядом стоит раненый союзник.",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_fury", unique_id = "bfw_p_vengeful", name = "месть",
      description = "+15% к урону, если рядом раненый союзник.", multiply = 1.15,
      T.filter_self { T.filter_adjacent { is_enemy = false, formula = "hitpoints < max_hitpoints" } } } } } },
    kill = { "Это за наших!", "Получи сполна!" },
    grief = { "Кровь за кровь!", "Они за это заплатят!" },
    levelup = { "Теперь я сильнее. Пусть боятся." } },
  { id = "superstitious", name = "суеверный", fname = "суеверная",
    description = "Верит в знаки: ночью попадает на 10% чаще, днём — на 10% реже.",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.chance_to_hit { id = "bfw_bgaim", unique_id = "bfw_p_night", name = "ночные приметы",
        description = "+10% к попаданию ночью (только пока шанс попасть ниже 80%; не складывается с меткостью из прошлого бойца).", add = 10,
        T.filter_base_value { less_than = 80 },
        T.filter_self { T.filter_location { time_of_day = "chaotic" } } },
      T.chance_to_hit { id = "bfw_p_day", name = "дневные приметы", description = "−10% к попаданию днём.", sub = 10, cumulative = true,
        T.filter_self { T.filter_location { time_of_day = "lawful" } } } } } },
    kill = { "Луна на нашей стороне.", "Я же говорил — к удаче!" },
    grief = { "Вороны предупреждали...", "Дурной знак. Очень дурной." },
    levelup = { "Звёзды благоволят мне!" } },
  { id = "cheerful", name = "весельчак", fname = "весельчак",
    description = "Подбадривает товарищей: соседние союзники восстанавливают 2 здоровья в начале хода (лечение от разных лекарей не складывается).",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.heals { id = "bfw_p_cheer", name = "ободрение",
      female_name = "ободрение", description = "Соседние союзники восстанавливают 2 здоровья в начале хода.",
      value = 2, affect_allies = true, affect_self = false, T.affect_adjacent {} } } } },
    kill = { "Ха! Даже не вспотел!", "Вот это потеха!" },
    grief = { "Не время шутить... Прощай, друг." },
    levelup = { "Праздник! Я угощаю!" } },
}
PERS_BY_ID = {}
for _, p in ipairs(PERS) do PERS_BY_ID[p.id] = p end
bfw.PERS_BY_ID = PERS_BY_ID   -- tests (bal2_tests.cfg)

local function say(u, list, force)
  if not list or #list == 0 or not u.x or u.x < 1 then return end
  local key = wesnoth.scenario.id .. ":" .. wesnoth.current.turn
  if u.variables.bfw_said == key and not force then return end
  u.variables.bfw_said = key
  local line = list[roll_hash(u.id .. ":" .. wesnoth.current.turn .. ":" .. #list) % #list + 1]
  wesnoth.interface.float_label(u.x, u.y, "<span color='#ffffff'><i>«" .. line .. "»</i></span>")
end

function bfw.pers_assign(u)
  if u.side ~= 1 or not player_side(1) or u.canrecruit or (u.role and u.role ~= "") or outsider(u) then return end
  if u.variables.bfw_pers_rolled then return end
  if not wml.variables.bfw_seed then wml.variables.bfw_seed = mathx.random(1, 999999) end
  u.variables.bfw_pers_rolled = true
  if not u.id:match("%-%d+$") then return end   -- named heroes keep their own character
  local h = roll_hash(u.id .. ":pers")
  if h % 100 >= 35 then return end
  local p = PERS[(h // 100) % #PERS + 1]
  u.variables.bfw_pers = p.id
  local cfg = { id = "bfw_pers_" .. p.id, name = p.name, female_name = p.fname, description = p.description }
  for _, e in ipairs(p.effects) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "trait", cfg)
  rescap(u)
  hint_once("bfw_hint_pers", u)
end

function bfw.pers_kill(k)
  local p = PERS_BY_ID[k.variables.bfw_pers or ""]
  if not p then return end
  if p.id == "boastful" then k.experience = math.max(k.experience, math.min(k.max_experience - 1, k.experience + 2)) end   -- bugfix: never lowers XP
  say(k, p.kill)
end

function bfw.pers_grief(dead)
  for _, n in ipairs(wesnoth.units.find_on_map { side = dead.side, T.filter_adjacent { id = dead.id } }) do
    local p = PERS_BY_ID[n.variables.bfw_pers or ""]
    if p then say(n, p.grief) return end
  end
end

function bfw.pers_levelup()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  local p = PERS_BY_ID[u.variables.bfw_pers or ""]
  if p then say(u, p.levelup, true) end
end

local _placed = bfw.on_unit_placed
function bfw.on_unit_placed()
  undoable()
  _placed()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and player_side(u.side) then
    apply_army(u)
    bfw.pers_assign(u)
  end
end

local _marks = bfw.prestart_marks
function bfw.prestart_marks()
  _marks()
  if player_side(1) then
    for _, u in ipairs(side1_units()) do bfw.pers_assign(u) end
    bfw.apply_army_all()
  end
end

-- balance Д10: the steps of the move in progress, one per hex really entered (the engine's «enter hex», fired for
-- every step of every move; a tunnel teleport is one step), read and cleared at moveto. «Натиск» counted the
-- distance between the start and the end of each move command: a 4-hex detour around a lake counted 2. In memory
-- only (a move is one action; a reload never splits one); a move without counted steps falls back to the distance.
local WALK = {}
bfw._walk = WALK
function bfw.walk_step()
  local c = wesnoth.current.event_context
  if not (c and c.x1) then return end
  local u = wesnoth.units.get(c.unit_x or c.x1, c.unit_y or c.y1)
  if u and player_side(u.side) then WALK[u.id] = (WALK[u.id] or 0) + 1 end
end
do
  local okp, prev = pcall(function() return wesnoth.game_events.on_event end)
  if not okp then prev = nil end
  if not rawget(_G, "BFW_WALK_HOOK") then
    BFW_WALK_HOOK = true
    wesnoth.game_events.on_event = function(name)
      if prev then prev(name) end
      if name == "enter hex" or name == "enter_hex" then
        local ok, e = pcall(bfw.walk_step)
        if not ok then pcall(wesnoth.log, "error", "BforW walk: " .. tostring(e), true) end
      end
    end
  end
end

-- walked distance this turn (for the Onslaught doctrine) and the scouts' fog reset
function bfw.on_moveto()
  local c = wesnoth.current.event_context
  if not (c.x1 and c.x2) then return end
  local u = wesnoth.units.get(c.x1, c.y1)
  if not u or not player_side(u.side) then undoable() return end
  local steps = WALK[u.id]
  WALK[u.id] = nil
  local code = ""
  if not u.variables.bfw_moved then
    u.variables.bfw_moved = 1
    code = "u.variables.bfw_moved = nil "
  end
  if has_node("onslaught") then
    local d = steps or wesnoth.map.distance_between(c.x1, c.y1, c.x2, c.y2)   -- Д10: the path length
    u.variables.bfw_walked = (u.variables.bfw_walked or 0) + d
    code = code .. string.format("u.variables.bfw_walked = math.max(0, (u.variables.bfw_walked or 0) - %d) ", d)
  end
  if code == "" then undoable() return end
  local add_undo = undo_api("add_undo_actions")
  local ok = add_undo and pcall(add_undo, { T.lua { code = string.format(
    "local u = wesnoth.units.find_on_map { id = %q }[1] if u then %s end", u.id, code) } })
  if ok then undoable() end
end

function bfw.side_turn_reset()
  local side = wesnoth.current.side
  if player_side(side) then
    for _, u in ipairs(wesnoth.units.find_on_map { side = side }) do u.variables.bfw_walked = nil u.variables.bfw_hold = nil u.variables.bfw_moved = nil end
  end
  if side == 1 and wesnoth.current.turn >= 2 and wml.variables.bfw_scout_spots then
    for x, y in wml.variables.bfw_scout_spots:gmatch("(%d+),(%d+);") do
      wesnoth.wml_actions.reset_fog { x = tonumber(x), y = tonumber(y), radius = 3, reset_view = true, T.filter_side { side = 1 } }
    end
    wml.variables.bfw_scout_spots = nil
  end
end
end   -- scope: Personalities: small quirks and battle remarks (floating tex

-- ===================================================================
-- Relic awakening, heirlooms of the fallen, medals, banner,
-- enemy champions, defectors (turn 2), retribution
-- ===================================================================
local awake_word, MEDALS   -- used after the scope below
do   -- scope: Relic awakening, heirlooms of the fallen, medals, banner, (keeps the main chunk under Lua's 200-locals limit)
local AWAKE = {
  bfw_relic_windcharm = { "Носитель проскальзывает мимо врагов и становится быстрее: +1 к передвижению.",
    { T.effect { apply_to = "new_ability", T.abilities { T.skirmisher { id = "skirmisher", name = "неуловимый", female_name = "неуловимая",
        description = "Этот боец не задерживается в зоне контроля врагов.", affect_self = true } } },
      T.effect { apply_to = "movement", increase = 1 } } },
  bfw_relic_branch = { "В лесу носитель невидим для врагов и бьёт оттуда на 15% сильнее.",
    { T.effect { apply_to = "new_ability", T.abilities { T.hides { id = "ambush", name = "засада", female_name = "засада",
        description = "В лесу этого бойца не видно врагам, пока они не подойдут вплотную.", affect_self = true,
        T.filter_self { T.filter_location { terrain = "*^F*" } } } } },
      T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_relic_grove", name = "лесная ярость",
        description = "+15% к урону, когда боец стоит в лесу.", multiply = 1.15,
        T.filter_self { T.filter_location { terrain = "*^F*" } } } } } } },
  bfw_relic_flask = { "Носитель быстро залечивает раны (+6 здоровья в начале хода) и излечивается от яда.",
    { T.effect { apply_to = "new_ability", T.abilities { T.regenerate { id = "bfw_relic_regen", poison = "cured", name = "самоисцеление", female_name = "самоисцеление",
        description = "В начале хода восстанавливает 6 здоровья и излечивается от яда.", value = 6, affect_self = true } } } } },
  bfw_relic_wraith = { "Удары в ближнем бою вытягивают жизнь из врага.",
    { T.effect { apply_to = "attack", range = "melee", T.set_specials { mode = "append", T.drains { id = "drains",
        name = "вытягивание", female_name = "вытягивание", description = "Атакующий восстанавливает половину нанесённого урона.", value = 50 } } } } },
  bfw_relic_flame = { "+20% к урону в ближнем бою. Проклятие ослабло, но не ушло совсем: −5% к сопротивлению режущему, колющему и крушащему урону.",
    { T.effect { apply_to = "attack", range = "melee", increase_damage = "20%" },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 5, pierce = 5, impact = 5 } } } },
  bfw_relic_hammer = { "+1 удар у атак ближнего боя, каждый удар чуть слабее (−10% к урону).",
    { T.effect { apply_to = "attack", range = "melee", increase_attacks = 1, increase_damage = "-10%" } } },
  bfw_relic_bow = { "Дальние атаки попадают на 10% чаще (не складывается с другими прибавками меткости) и бьют на 10% сильнее.",
    { T.effect { apply_to = "attack", range = "ranged", increase_damage = "10%",
        T.set_specials { mode = "append", T.chance_to_hit { id = "bfw_aim", unique_id = "bfw_relic_aim", name = "меткость",
          description = "Эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIM_NOTE,
          add = 10, T.filter_base_value { less_than = 80 } } } } } },
  bfw_relic_stone = { "+15% к сопротивлению режущему, колющему и крушащему урону.",
    { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -15, pierce = -15, impact = -15 } } } },
  bfw_relic_ring = { "+2 к передвижению (вместе с другими прибавками от черт, наград и вещей — не больше +2).",
    { T.effect { apply_to = "movement", increase = 2 } } },
  bfw_relic_bone = { "Соседние враги наносят на 15% меньше урона.",
    { T.effect { apply_to = "new_ability", T.abilities { T.damage { id = "bfw_fear", name = "устрашение", female_name = "устрашение",
        description = "Соседние враги наносят на 15% меньше урона.", multiply = 0.9,
        affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent {} },
      -- bal2 Д8: the strong part (×0.85 / 0.9 on top of the group's 0.9; see bfw.bal2_fix)
      T.damage { id = "bfw_fear_x", multiply = 0.85, divide = 0.9,
        affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent {} } } } } },
  bfw_relic_dusk = { "Ночью носитель невидим для врагов и бьёт на 10% сильнее.",
    { T.effect { apply_to = "new_ability", T.abilities { T.hides { id = "bfw_relic_dusk", name = "сумерки", female_name = "сумерки",
        description = "Ночью этого бойца не видно врагам, пока они не подойдут вплотную.", affect_self = true,
        T.filter { T.filter_location { time_of_day = "chaotic" } } } } },
      T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_relic_dusk_night", name = "ночная охота",
        description = "+10% к урону ночью.", multiply = 1.1, T.filter_self { T.filter_location { time_of_day = "chaotic" } } } } } } },
  bfw_relic_spear = { "Атаки ближнего боя всегда бьют первыми и наносят +1 урона.",
    { T.effect { apply_to = "attack", range = "melee", increase_damage = 1,
        T.set_specials { mode = "append", T.firststrike { id = "firststrike", name = "бьёт первым",
          description = "Эта атака всегда наносит удар первой, даже в защите." } } } } },
  bfw_relic_staff = { "По лесу, холмам и болоту носитель идёт, как по дороге.",
    { T.effect { apply_to = "movement_costs", replace = true, T.movement_costs { forest = 1, hills = 1, swamp_water = 1 } } } },
  bfw_relic_orb = { "Дальние атаки носителя в нападении попадают не реже чем в 60% случаев и бьют на 10% сильнее.",
    { T.effect { apply_to = "attack", range = "ranged", increase_damage = "10%", T.set_specials { mode = "append", T.chance_to_hit { id = "marksman",
        name = "меткий", description = "В нападении эта атака попадает не реже чем в 60% случаев.", value = 60, cumulative = true, active_on = "offense" } } } } },
  bfw_relic_fang = { "Атаки ближнего боя отравляют врага.",
    { T.effect { apply_to = "attack", range = "melee",
        T.set_specials { mode = "append", T.poison { id = "poison", name = "яд",
          description = "Отравленный враг теряет 8 здоровья в начале каждого своего хода, пока его не вылечат." } } } } },
  bfw_relic_torch = { "Носитель освещает всё вокруг, а соседние союзники восстанавливают 4 здоровья в начале хода.",
    { T.effect { apply_to = "new_ability", T.abilities { T.illuminates { id = "illumination", value = 25, max_value = 25, cumulative = false,
        name = "освещение", female_name = "освещение", affect_self = true,
        description = "Боец освещает всё вокруг: соседние бойцы сражаются как при более светлом времени суток." } } },
      T.effect { apply_to = "new_ability", T.abilities { T.heals { id = "bfw_relic_torch_heal", name = "тепло огня", female_name = "тепло огня",
        description = "Соседние союзники восстанавливают 4 здоровья в начале хода.", value = 4,
        affect_allies = true, affect_self = false, T.affect_adjacent {} } } } } },
}

-- content C1: awakened relics II
if BFW_MORE and BFW_MORE.relics then for _, r in ipairs(BFW_MORE.relics) do AWAKE[r.id] = r.awake end end

local HEIR_RACE = { human = "людей", elf = "эльфов", orc = "орков", troll = "троллей", undead = "нежити", drake = "дрейков",
  lizard = "ящеров", dwarf = "гномов", goblin = "гоблинов", merman = "водяных", naga = "наг", wolf = "волков",
  wose = "древней", bats = "летучих мышей", gryphon = "грифонов", monster = "чудовищ",
  dunefolk = "народа пустыни", ogre = "огров", cats = "котов", falcon = "соколов", horse = "коней", raven = "воронов" }

-- «(пробуждён)» agrees with the relic's name: f = feminine, n = neuter (heirlooms: «Наследие» is neuter)
-- awake_word   (forward-declared above)
do
  local AWAKE_WORD = { m = " (пробуждён)", f = " (пробуждена)", n = " (пробуждено)" }
  local RELIC_GENDER = { bfw_relic_branch = "f", bfw_relic_flask = "f", bfw_relic_bone = "n", bfw_relic_spear = "n", bfw_relic_orb = "n" }
  for _, list in ipairs({ BFW_MORE and BFW_MORE.relics or {}, BFW_MORE and BFW_MORE.trophies or {} }) do
    for _, r in ipairs(list) do RELIC_GENDER[r.id] = r.g end
  end
  awake_word = function(id)
    if tostring(id):sub(1, 8) == "bfw_heir" then return AWAKE_WORD.n end
    return AWAKE_WORD[RELIC_GENDER[id] or "m"]
  end
end
bfw.awake_word = awake_word

-- a relic definition by id: base relic (possibly awakened) or an heirloom of a fallen veteran (possibly awakened)
function bfw.relic_def(id)
  if not id then return nil end
  local base = RELIC_BY_ID[id]
  if base then
    local a = AWAKE[id]
    if a and wml.variables["bfw_awake_" .. id] then
      return { id = id, name = base.name .. awake_word(id), image = base.image, description = a[1], effects = a[2], awake = true }
    end
    return base
  end
  local h = wml.variables["bfw_heir_" .. id]
  if not h then return nil end
  -- an awakened heirloom (patch r6): 10% → 15%, +6 → +9 HP
  local up = wml.variables["bfw_awake_" .. id] and true or false
  local eff, desc = nil, h.description
  local mem = "Память о бойце по имени " .. esc((tostring(h.name or ""):gsub("^Наследие: ", ""))) .. " пробудилась: "
  if h.kind == "race" then
    local pct = up and 15 or 10
    -- the title's id (balance r11: one id bfw_title for all titles): memory and a title do not stack (the stronger one applies)
    eff = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_title", unique_id = "bfw_heir_mem", name = "память",
      description = "+" .. pct .. "% к урону против " .. (HEIR_RACE[h.arg] or h.arg) .. ". С титулом против них не складывается: действует больший бонус.", multiply = up and 1.15 or 1.1, T.filter_opponent { race = h.arg } } } } }
    if up then desc = mem .. "+15% к урону против " .. (HEIR_RACE[h.arg] or h.arg) .. "." end
  elseif h.kind == "scar" then
    local res = {}
    res[h.arg] = up and -15 or -10
    eff = { T.effect { apply_to = "resistance", replace = false, T.resistance(res) } }
    if up then desc = mem .. "+15% к сопротивлению " .. (SCAR_RES[h.arg] or h.arg) .. "." end
  else
    local hp = up and 9 or 6
    eff = { T.effect { apply_to = "hitpoints", increase_total = hp, increase = hp },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } } }
    if up then desc = mem .. "+9 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону." end
  end
  return { id = id, name = h.name .. (up and awake_word(id) or ""), image = "items/sword.png", description = desc, effects = eff,
    heir_awake = up }
end

-- the relic in k's hands awakens (all conditions)
function bfw.relic_awaken(k, id)
  if not AWAKE[id] or wml.variables["bfw_awake_" .. id] then return end
  wml.variables["bfw_awake_" .. id] = true
  local full = k.moves == k.max_moves
  wesnoth.units.remove_modifications(k, { id = id })
  local r = bfw.relic_def(id)
  wesnoth.units.add_modification(k, "object", relic_object(r))
  if full then k.moves = k.max_moves end
  rescap(k)
  flash(k)
  msfx("relic_awake")
  label(k, "реликвия пробудилась!", "#80c0ff")
  hint_once("bfw_hint_awaken", k)
  if bfw.chron_v then bfw.chron_v("relic_awake", k, { x = RELIC_BY_ID[id].name })
  else bfw.chron("Реликвия «" .. RELIC_BY_ID[id].name .. "» пробуждается в руках бойца по имени " .. bfw_uname(k) .. ".") end
end
local function relic_kill(k)
  local id = k.variables.bfw_relic
  if not id or not AWAKE[id] or wml.variables["bfw_awake_" .. id] then return end
  local base = RELIC_BY_ID[id]
  if base and base.wake and base.wake.c ~= "kills" then return end
  local key = "bfw_rk_" .. id
  local n = (k.variables[key] or 0) + 1
  k.variables[key] = n
  if n < bfw.pace_need(base and base.wake and base.wake.n or 8) then return end
  bfw.relic_awaken(k, id)
end
-- awakening progress of relic id for unit u (patch 0089, the «Передать реликвию» note): have, need, condition text,
-- awake. A carrier's count is his own: kills stay with him (bfw_rk_<id>, resumed if the relic comes back to him),
-- victories and the other conditions start again for every new carrier (give_relic). nil for gear without a condition.
function bfw.relic_progress(u, id)
  local base = RELIC_BY_ID[id]
  local heir = tostring(id):sub(1, 8) == "bfw_heir"
  if not heir and not (base and AWAKE[id]) then return nil end
  local wk = base and base.wake
  local c = wk and wk.c or "kills"
  local need = bfw.pace_need(wk and wk.n or 8)
  local text = wk and bfw.pace_cond(wk.text) or ("сразить " .. need .. " врагов")
  local awake = wml.variables["bfw_awake_" .. id] and true or false
  local carrying = u.variables.bfw_relic == id
  local have = 0
  if c == "kills" then
    have = tonumber(u.variables["bfw_rk_" .. id]) or 0
  elseif carrying and c == "victories" then
    have = tonumber(u.variables.bfw_rv) or 0
  elseif carrying then
    have = (bfw.hb_val and bfw.hb_val(u, c) or tonumber(u.variables[c]) or 0) - (tonumber(u.variables.bfw_rwb) or 0)
  end
  return math.max(0, math.min(have, need)), need, text, awake
end

-- content C1: the other awakening conditions (counters of lua/bfw_hidden.lua minus the baseline at pickup, or
-- victories carried); called after every counter change (bfw.hb_tease), at kills and at victory
function bfw.relic_wake_check(u)
  if not u or not u.valid then return end
  local id = u.variables.bfw_relic
  local base = id and RELIC_BY_ID[id]
  local wk = base and base.wake
  if not wk or wk.c == "kills" or not AWAKE[id] or wml.variables["bfw_awake_" .. id] then return end
  local v
  if wk.c == "victories" then
    v = tonumber(u.variables.bfw_rv) or 0
  else
    v = (bfw.hb_val and bfw.hb_val(u, wk.c) or tonumber(u.variables[wk.c]) or 0) - (tonumber(u.variables.bfw_rwb) or 0)
  end
  if v >= bfw.pace_need(wk.n) then bfw.relic_awaken(u, id) end
end

-- a relic carried by a slain champion goes to the killer (or a neighbour of his without a relic)
local function champ_relic_drop(k, rid)
  local res = wml.variables.bfw_relic_res
  if res and res.id == rid then wml.variables.bfw_relic_res = nil end
  local taken = wml.variables.bfw_relics_taken or ""
  if not RELIC_BY_ID[rid] or taken:find(rid, 1, true) then return end
  if k.side ~= 1 then return end   -- not carried by a non-campaign side: the relic stays in the village pool
  local r = bfw.relic_def(rid) or RELIC_BY_ID[rid]
  local who
  if not k.variables.bfw_has_relic and not outsider(k) and bfw.slot_free(k) then
    who = k
  else
    for _, n in ipairs(wesnoth.units.find_on_map { side = k.side, T.filter_adjacent { id = k.id } }) do
      if not n.variables.bfw_has_relic and not outsider(n) and bfw.slot_free(n) then who = n break end
    end
  end
  if not who then
    -- nobody near can take it (no free relic hand or «Отличия» full) -> glory; the relic stays in the village pool
    label(k, "реликвия затерялась", "#c0c0c0")
    bfw.chron("Реликвия «" .. r.name .. "» затерялась на поле боя — может, ещё найдётся в деревнях.")
    if not outsider(k) then bfw.glory(1) end
    return
  end
  wml.variables.bfw_relics_taken = taken .. "," .. rid
  give_relic(who, r)
  bfw.mark_gear(who)
  msfx("relic")
  bfw.chron(bfw_uname(who) .. " забирает у павшего чемпиона реликвию «" .. r.name .. "».")
  wesnoth.wml_actions.message { speaker = "narrator", image = popup_image(r.image, r.id), caption = r.name,
    message = "При вражеском чемпионе была реликвия. Теперь она у бойца по имени " .. bfw_uname(who) .. ".\n\n" .. bfw.pace_text(r.description)
      .. bfw.gear_tail() }
  hint_once("bfw_hint_relic", who)
end

function bfw.kill_extras(k, dead)
  relic_kill(k)
  pcall(bfw.relic_wake_check, k)   -- bfw_race_* conditions (counted by bfw.on_die before this)
  if dead.variables.bfw_champ_relic then champ_relic_drop(k, dead.variables.bfw_champ_relic) end
  if dead.variables.bfw_champion and not outsider(k) then
    bfw.glory(2)
    sfx("bfw/vengeance.ogg")
    label(k, "чемпион повержен!", "#ffd700")
    bfw.chron_v("champion", k)
    if roll_hash(wesnoth.scenario.id .. ":champ:" .. k.id) % 100 < 35 then give_trophy(k, dead) end
  end
  if has_node("retribution") and player_side(k.side) and wesnoth.current.side == k.side and k.variables.bfw_retrib ~= wesnoth.scenario.id then
    k.variables.bfw_retrib = wesnoth.scenario.id
    k.attacks_left = k.attacks_left + 1
    label(k, "удар возмездия", "#ff9040")
  end
end

-- heirlooms: a fallen veteran leaves a named keepsake to a neighbour
local function heirloom(dead, had_bond)
  if not player_side(dead.side) or dead.side ~= 1 or outsider(dead) then return end
  if not (dead.level >= 3 or (dead.level >= 2 and ((dead.variables.bfw_titles or 0) > 0 or had_bond))) then return end
  local n = wml.variables.bfw_heir_count or 0
  if n >= 3 then return end
  local heir
  for _, a in ipairs(wesnoth.units.find_on_map { side = 1, T.filter_adjacent { x = dead.x, y = dead.y } }) do
    if a.id ~= dead.id and not a.variables.bfw_has_relic and not outsider(a) and bfw.slot_free(a) then heir = a break end
  end
  if not heir then return end
  local nm = uname(dead)
  local kind, arg, best = "plain", "", 0
  local vars = wml.get_child(dead.__cfg, "variables") or {}
  for key, v in pairs(vars) do
    if type(key) == "string" and key:sub(1, 9) == "bfw_race_" and type(v) == "number" and v >= 5 and v > best then
      kind, arg, best = "race", key:sub(10), v
    end
  end
  local desc
  if kind == "race" then
    desc = "Память о бойце по имени " .. esc(nm) .. ": +10% к урону против " .. (HEIR_RACE[arg] or arg) .. " (с титулом против них не складывается)."
  elseif dead.variables.bfw_scar then
    kind, arg = "scar", dead.variables.bfw_scar
    desc = "Память о бойце по имени " .. esc(nm) .. ": +10% к сопротивлению " .. (SCAR_RES[arg] or arg) .. " — тому, что едва не убило " .. g(dead, "его", "её") .. " когда-то."
  else
    desc = "Память о бойце по имени " .. esc(nm) .. ": +6 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону."
  end
  local id = "bfw_heir" .. (n + 1)
  wml.variables.bfw_heir_count = n + 1
  wml.variables["bfw_heir_" .. id] = { kind = kind, arg = arg, name = "Наследие: " .. nm, description = desc }
  local r = bfw.relic_def(id)
  local full = heir.moves == heir.max_moves
  wesnoth.units.add_modification(heir, "object", relic_object(r))
  if full then heir.moves = heir.max_moves end
  heir.variables.bfw_relic = id
  heir.variables.bfw_has_relic = true
  rescap(heir)
  bfw.mark_gear(heir)
  flash(heir)
  label(heir, "наследие", "#c0a0ff")
  bfw.chron(bfw_uname(heir) .. " хранит наследие бойца по имени " .. esc(nm) .. ".")
end

local _any_death = bfw.on_any_death
function bfw.on_any_death(dead, k)
  local had_bond = dead.variables.bfw_bond
  _any_death(dead, k)
  heirloom(dead, had_bond)
end

-- banner order and medals (war council)
function bfw.banner()
  local leader = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
  if not leader then return false end   -- the order is on the leader's menu
  local n = 0
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1, T.filter_location { x = leader.x, y = leader.y, radius = 1 } }) do
    wesnoth.units.add_modification(u, "object", { id = "bfw_banner", duration = "turn", silent = true, take_only_once = false,
      T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_aura", unique_id = "bfw_banner", name = "знамя",
        description = "+15% к урону до следующего хода армии. Не складывается с другими такими же бонусами: действует самый сильный.", multiply = 1.15 } } } })
    label(u, "знамя!", "#ffd080")
    n = n + 1
  end
  msfx("banner")
  bfw.chron("Лидер поднимает знамя.")
  return n > 0
end

MEDALS = {
  { id = "bfw_medal_valor", name = "Орден доблести", text = "+10% к урону (не складывается с другими бонусами доблести).",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_honor", name = "доблесть", description = "+10% к урону. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.1 } } } } },
  { id = "bfw_medal_iron", name = "Железный орден", text = "+6 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = 6, increase = 6 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } } } },
  { id = "bfw_medal_wind", name = "Орден ветра", text = "+1 к передвижению.",
    effects = { T.effect { apply_to = "movement", increase = 1 } } },
  { id = "bfw_medal_eye", name = "Орден зоркого глаза", text = "Все атаки попадают на 10% чаще (не складывается с хрустальным луком, наводчиком, побратимом и другими прибавками меткости).",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.chance_to_hit { id = "bfw_aim", unique_id = "bfw_medal_eye",
      name = "зоркость", description = "Эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIM_NOTE,
      add = 10, T.filter_base_value { less_than = 80 } } } } } },
}

if BFW_MORE and BFW_MORE.medals then for _, m in ipairs(BFW_MORE.medals) do MEDALS[#MEDALS + 1] = m end end

-- who can get a medal: side 1 on the map, no medal yet, a free отличие
function bfw.medal_can(u)
  return u and u.valid == "map" and u.side == 1 and not u.variables.bfw_medal and not outsider(u) and bfw.slot_free(u)
end
-- the medal is offered (council list, «Боец» button) only when it can be given now: side 1's turn,
-- not given in this battle, 5 glory, somebody to give it to (or that fighter)
function bfw.medal_ok(u)
  if not player_side(1) or wesnoth.current.side ~= 1 or (wml.variables.bfw_glory or 0) < 5 then return false end
  local used = wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
  if used:find("medal", 1, true) then return false end
  if u then return bfw.medal_can(u) and true or false end
  for _, x in ipairs(wesnoth.units.find_on_map { side = 1 }) do if bfw.medal_can(x) then return true end end
  return false
end

-- an option icon of the medal choice: the 128 px redraw at 64 (the [message] list shows images at their own size)
local function medal_icon(m)
  local p = "misc/bfw/icons/" .. m.id:gsub("^bfw_", "") .. ".png"
  return (bfw.gui and bfw.gui.hd(p) or p) .. "~SCALE_INTO(64,64)"
end
function bfw.medal(u0)
  local glory = wml.variables.bfw_glory or 0
  if glory < 5 then return false end
  local u = u0
  if not u then
    local cands = {}
    for _, x in ipairs(wesnoth.units.find_on_map { side = 1 }) do
      if bfw.medal_can(x) then cands[#cands + 1] = x end
    end
    table.sort(cands, function(a, b) return a.level * 1000 + a.experience > b.level * 1000 + b.experience end)
    while #cands > 10 do table.remove(cands) end
    if #cands == 0 then return false end
    local opts = {}
    for _, x in ipairs(cands) do
      local ut = wesnoth.unit_types[x.type]
      opts[#opts + 1] = { image = x.__cfg.image or "", label = esc(uname(x)),
        description = esc(bfw.class_name(x)) .. " · ур. " .. x.level .. " · отличия " .. bfw.slots_used(x) .. "/" .. bfw.SLOTS
          .. (bfw.last_slot_note and esc(bfw.last_slot_note(x)) or "") }
    end
    opts[#opts + 1] = { label = "Отмена" }
    local i = gui.get_user_choice({ speaker = "narrator", image = bfw.gui and bfw.gui.icon("medal") or "icons/ankh_necklace.png",
      caption = "Орден — кого наградить?", message = "Наградить орденом · 5 славы. Орден занимает отличие." }, opts)
    u = cands[i]
  elseif not bfw.medal_can(u) then
    return false
  end
  if not u then return false end
  local h = roll_hash(wesnoth.scenario.id .. ":medal:" .. u.id)
  local a = MEDALS[h % #MEDALS + 1]
  local b = MEDALS[(h // 7 + 1) % #MEDALS + 1]
  if a == b then b = MEDALS[(h % #MEDALS + 1) % #MEDALS + 1] end
  local j = gui.get_user_choice({ speaker = "narrator", image = u.portrait or u.__cfg.image or "icons/ankh_necklace.png",
    caption = "Орден — " .. bfw_uname(u), message = "Какой орден вручить (5 славы)?" .. (bfw.last_slot_note and esc(bfw.last_slot_note(u, true)) or "") },
    { { image = medal_icon(a), label = a.name, description = a.text },
      { image = medal_icon(b), label = b.name, description = b.text }, { label = "Отмена" } })
  local m = (j == 1 and a) or (j == 2 and b) or nil
  if not m then return false end
  local cfg = { id = m.id, name = m.name, description = m.text, duration = "forever", take_only_once = false }
  for _, e in ipairs(m.effects) do cfg[#cfg + 1] = e end
  cfg[#cfg + 1] = overlay("misc/bfw/ov/" .. m.id:gsub("^bfw_", "") .. ".png")
  local full = u.moves == u.max_moves
  wesnoth.units.add_modification(u, "object", cfg)
  if full then u.moves = u.max_moves end
  u.variables.bfw_medal = m.id
  rescap(u)
  bfw.mark_gear(u)
  wml.variables.bfw_glory = glory - 5
  flash(u)
  sfx("bfw/laurels.ogg")
  bfw.chron_v("medal", u, { x = m.name })
  return true
end
end   -- scope: Relic awakening, heirlooms of the fallen, medals, banner,

-- ===================================================================
-- Enemy scaling: "Сила врага" (threat tier 0–8), computed at prestart (patch 0022):
--   min(5, victory glory / 16) + min(1, generated level-3 fighters / 4) + «Испытание» dial (−2/0/+2).
--   (balance r11: divisor 20 -> 16, bfw.THREAT_DIV; lua/bfw_tdg.lua uses the same divisor)
-- Victory glory (bfw_threat_glory) counts only the glory of victories and laurels.
-- It drives enemy veterans, champions, the enemy war council and a small gold bonus.
-- ===================================================================
local THREAT_MAX, threat_base, threat_now, threat_lines, threat_prestart, enemy_veteran, seen_by_p1   -- used after the scope below
do   -- scope: Enemy scaling: "Сила врага" (threat tier 0–8), computed at p (keeps the main chunk under Lua's 200-locals limit)
THREAT_MAX = 8
bfw.THREAT_DIV = 16

-- older saves have no separate victory glory: estimate it from the battles won
local function threat_glory()
  local tg = tonumber(wml.variables.bfw_threat_glory)
  if tg then return math.floor(tg) end
  local per = bfw.victory_glory()
  return math.min(math.floor(tonumber(wml.variables.bfw_glory_total) or 0), (tonumber(wml.variables.bfw_scn_count) or 0) * (per + 1))
end

-- balance Д1: the level of the unit's TYPE. u.level includes apply_to=level effects (WesMart's «Знак наёмника»,
-- «Шкура духа», crowns … raise it by 1-2), which must not close the Ascension or count as veterans for the threat.
function bfw.base_level(u)
  local t = u and u.type and wesnoth.unit_types[u.type]
  return (t and t.level) or (u and u.level) or 0
end

function threat_base()
  local gt = threat_glory()
  local n3 = 0
  for _, u in ipairs(side1_units()) do
    if bfw.base_level(u) >= 3 and not u.canrecruit and not outsider(u) and tostring(u.id):match("%-%d+$") then n3 = n3 + 1 end
  end
  local dial = tonumber(wml.variables.bfw_threat_dial) or 0
  return math.max(0, math.min(THREAT_MAX, math.min(5, gt // bfw.THREAT_DIV) + math.min(1, n3 // 4) + dial)), gt, n3, dial
end

-- the tier in force in the current scenario (0 before prestart ran)
function threat_now()
  if wml.variables.bfw_threat_scn ~= wesnoth.scenario.id then return 0 end
  return tonumber(wml.variables.bfw_threat) or 0
end

local function threat_effects(tier)
  return {
    vet = math.min(40, 6 * tier),                     -- % of enemy recruits that are veterans
    champ = math.min(75, 10 * tier),                  -- champion chance per roll
    -- balance Д3: the second turn-2 champion and the second quirk come at tier 5 (were tier 4 with the 8/14 waves:
    -- expected champions 0.3 / 1.6 / 2.0 at tiers 3/4/5, a cliff at the 4th L3 veteran; now 0.3 / 1.2 / 2.0).
    -- Only the counts changed: the rolls (roll_hash keys) are the same.
    champs = tier >= 5 and 2 or 1,                    -- champions at the turn-2 roll
    later = tier >= 4 and 1 or 0,                     -- champions at the turn-8/14 rolls (tier 4+)
    quirks = tier >= 5 and 2 or 1,
    relic = tier >= 5,                                -- the first champion carries a relic
    council = math.min(2, tier // 3),                 -- war-council auras per enemy leader
    gold = math.min(20, 3 * tier),                    -- % bonus to enemy gold at turn 1
  }
end

function threat_lines(tier)
  local e = threat_effects(tier)
  local l = {}
  l[#l + 1] = "• бывалые бойцы: " .. (e.vet > 0 and (e.vet .. "% вражеских новобранцев (одна особенность, славы за них нет)") or "нет")
  l[#l + 1] = "• чемпионы: " .. (e.champ > 0 and ("шанс " .. e.champ .. "%, до " .. e.champs .. " на 2-м ходу" .. (e.quirks == 2 and ", по две особенности" or "")
    .. (e.relic and ", первый несёт реликвию" or "")
    .. (e.later > 0 and ("; ещё по " .. e.later .. " из свежих новобранцев на 8-м и 14-м ходу") or "")) or "нет")
  l[#l + 1] = "• военный совет врага: " .. (e.council == 0 and "нет" or (e.council == 1 and "1 аура" or (e.council .. " ауры")) .. " у каждого командира")
  l[#l + 1] = "• казна врага: " .. (e.gold > 0 and ("+" .. e.gold .. "%") or "без прибавки")
  return table.concat(l, "\n")
end
bfw.threat_base, bfw.threat_lines = threat_base, threat_lines   -- tests (mock run_bal.lua)

function threat_prestart()
  if tonumber(wml.variables.bfw_threat_glory) == nil and player_side(1) then wml.variables.bfw_threat_glory = threat_glory() end
  local tier = threat_base()
  local prev = tonumber(wml.variables.bfw_threat_base)
  wml.variables.bfw_threat_base = tier
  wml.variables.bfw_threat = tier
  wml.variables.bfw_threat_scn = wesnoth.scenario.id
  wml.variables.bfw_threat_half = nil
  if no_battle() or not player_side(1) then return end
  if (prev and prev ~= tier) or (not prev and tier > 0) then
    bfw.chron("Сила врага: " .. (prev and (prev .. " → ") or "") .. tier .. " из " .. THREAT_MAX .. " (подробности — «Штаб → Испытание»).")
  end
end

-- survival / hold-out scenarios: the tier is halved.
-- balance Д4: mainline scenarios by the generated table (gen.py defense_scenarios -> bfw_xlink.lua BFW_DEFENSE /
-- BFW_SCN_KNOWN); the objectives keyword match (victory part only) stays for scenarios outside it (add-on campaigns),
-- with hold-out words only: «выжи» / «конца ход» hit «Спасите выживших», «X должен выжить», «золота до конца ходов».
local SURVIVE_WORDS = { "родерж", "ыдержите", "держитесь", "сопротивляйт", "Survive", "survive until", "survive for", "Hold out", "hold out", "Resist" }
function bfw.survival_kw(txt)
  txt = tostring(txt or "")
  if txt == "" then return false end
  local cut = #txt + 1
  for _, w in ipairs({ "Поражение", "Defeat" }) do
    local i = txt:find(w, 1, true)
    if i and i < cut then cut = i end
  end
  local win = txt:sub(1, cut - 1)
  for _, w in ipairs(SURVIVE_WORDS) do
    if win:find(w, 1, true) then return true end
  end
  return false
end
local function survival_like()
  local id = tostring(wesnoth.scenario.id or "")
  local d = (BFW_DEFENSE or {})[id]
  if d == true then return true end
  if type(d) == "table" then
    local ok, cid = pcall(function() local c = wesnoth.scenario.campaign return c and c.id end)
    return ok and cid ~= nil and d[cid] == true
  end
  if BFW_SCN_KNOWN and BFW_SCN_KNOWN:find("," .. id .. ",", 1, true) then return false end
  local ok, txt = pcall(function() return tostring(wesnoth.sides[1].objectives or "") end)
  return ok and bfw.survival_kw(txt)
end
bfw.survival_like = survival_like

-- enemy war council (turn 1): auras for AI leaders
local ENEMY_COUNCIL = {
  { id = "banner", name = "знамя", text = "соседние союзники бьют на 10% сильнее",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.damage { id = "bfw_ch_banner", unique_id = "bfw_ec_banner", name = "знамя врага",
      female_name = "знамя врага", description = "Соседние союзники наносят на 10% больше урона (не складывается со знаменем чемпиона).", multiply = 1.1,
      affect_self = false, affect_allies = true, T.affect_adjacent {} } } } } },
  { id = "heal", name = "полевой лекарь", text = "соседние союзники восстанавливают 4 здоровья в начале хода",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.heals { id = "bfw_ec_heal", name = "полевой лекарь",
      female_name = "полевой лекарь", description = "Соседние союзники восстанавливают 4 здоровья в начале хода.", value = 4,
      affect_self = false, affect_allies = true, T.affect_adjacent {} } } } } },
  { id = "wall", name = "укреплённый лагерь", text = "союзники рядом с ним в замке или на донжоне: +10% к сопротивлениям (не выше 60%)",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.resistance { id = "bfw_ec_wall", name = "укреплённый лагерь",
      female_name = "укреплённый лагерь", description = "Соседние союзники, стоящие в замке или на донжоне, получают +10% к сопротивлениям (не выше 60%).",
      add = 10, max_value = 60, affect_self = false, affect_allies = true, T.filter_base_value { less_than = 60 },
      T.affect_adjacent { T.filter { T.filter_location { terrain = "C*,K*,C*^Kov,C*^Cov,C*^Edt,C*^Edb,C*^Es,C*^Esa,C*^Eb,C*^Ebn,C*^Ecf,C*^Efm,C*^Em,C*^Emf,K*^Kov,K*^Cov,K*^Edt,K*^Edb,K*^Es,K*^Esa,K*^Eb,K*^Ebn,K*^Ecf,K*^Efm,K*^Em,K*^Emf" } } } } } } } },
}

local function enemy_turn1()
  local scn = wesnoth.scenario.id
  if wml.variables.bfw_threat_t1 == scn then return end
  wml.variables.bfw_threat_t1 = scn
  local tier = threat_now()
  if tier > 0 and survival_like() then
    tier = tier // 2
    wml.variables.bfw_threat = tier
    wml.variables.bfw_threat_half = true
  end
  if tier <= 0 then return end
  hint_once("bfw_hint_threat")
  local e = threat_effects(tier)
  for _, s in ipairs(ai_enemy_sides()) do
    if s.gold > 0 then s.gold = math.floor(s.gold * (100 + e.gold) / 100) end
  end
  local told = {}
  if e.council > 0 then
    for _, l in ipairs(wesnoth.units.find_on_map { canrecruit = true, T.filter_side { T.enemy_of { side = 1 } } }) do
      local sd = wesnoth.sides[l.side]
      if sd and sd.controller == "ai" and not l.status.petrified and not has_object(l, "bfw_ec") then
        local h = roll_hash(scn .. ":ec:" .. l.id)
        local first = h % #ENEMY_COUNCIL + 1
        local picks = { ENEMY_COUNCIL[first] }
        if e.council >= 2 then picks[2] = ENEMY_COUNCIL[(first + (h // 7) % (#ENEMY_COUNCIL - 1)) % #ENEMY_COUNCIL + 1] end
        local names, texts = {}, {}
        local cfg = { id = "bfw_ec", duration = "scenario", take_only_once = false }
        for _, a in ipairs(picks) do
          names[#names + 1] = a.name
          texts[#texts + 1] = a.name .. ": " .. a.text .. "."
          for _, ef in ipairs(a.effects) do cfg[#cfg + 1] = ef end
        end
        cfg.name = "Военный совет врага: " .. table.concat(names, ", ")
        cfg.description = table.concat(texts, "\n")
        wesnoth.units.add_modification(l, "object", cfg)
        if l:matches { T.filter_vision { side = 1, visible = true } } then label(l, "совет: " .. table.concat(names, ", "), "#ff9060") end
        told[#told + 1] = table.concat(names, ", ")
      end
    end
  end
  bfw.chron("Сила врага " .. tier .. (wml.variables.bfw_threat_half and " (бой на выживание — вдвое ниже)" or "") .. ": казна врага +" .. e.gold .. "%"
    .. (#told > 0 and ("; вражеский совет — " .. table.concat(told, "; ")) or "") .. ".")
end

-- enemy veterans: a fraction of AI recruits come with one quirk (no glory for killing them)
local ENEMY_VETS = {
  { id = "tough", name = "крепкий", text = "+15% к здоровью.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = "15%", heal_full = true } } },
  { id = "seasoned", name = "бывалый", text = "Уже понюхал пороху: начинает с половиной опыта до повышения.", xp = true, effects = {} },
  { id = "armored", name = "в доспехе", text = "+10% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -10, pierce = -10, impact = -10 } } } },
  { id = "fierce", name = "свирепый", text = "+10% к урону.",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_ev", name = "свирепость",
      description = "+10% к урону (бывалый боец врага).", multiply = 1.1 } } } } },
}

function enemy_veteran(u)
  if not u or not u.valid or u.canrecruit or (u.role and u.role ~= "") or not player_side(1) then return end
  local sd = wesnoth.sides[u.side]
  if not sd or sd.controller ~= "ai" or not wesnoth.sides.is_enemy(1, u.side) then return end
  if u.level < 1 or #u.attacks == 0 or u.race == "mechanical" or has_object(u, "bfw_ev") then return end
  local tier = threat_now()
  if tier <= 0 then return end
  local h = roll_hash(u.id .. ":ev")
  if h % 100 >= threat_effects(tier).vet then return end
  local q = ENEMY_VETS[(h // 100) % #ENEMY_VETS + 1]
  local cfg = { id = "bfw_ev", name = "Бывалый боец врага: " .. q.name, description = q.text, duration = "forever", take_only_once = false,
    T.effect { apply_to = "image_mod", add = "~BLIT(misc/dot-white.png~CS(255,-30,-200),31,0)" } }
  for _, ef in ipairs(q.effects) do cfg[#cfg + 1] = ef end
  wesnoth.units.add_modification(u, "object", cfg)
  if q.xp then u.experience = math.max(u.experience, math.floor(u.max_experience / 2)) end
  u.variables.bfw_ev = q.id
  if u:matches { T.filter_vision { side = 1, visible = true } } then label(u, "<small>бывалый: " .. q.name .. "</small>", "#ff9060") end
end

-- enemy champions (side 1 turn 2, plus turns 8 and 14 for fresh recruits)
local CHAMPS = {
  { id = "banner", name = "знаменосец", text = "Чемпион-знаменосец: соседние союзники бьют на 10% сильнее.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.damage { id = "bfw_ch_banner", name = "знамя врага",
      female_name = "знамя врага", description = "Соседние союзники наносят на 10% больше урона.", multiply = 1.1,
      affect_self = false, affect_allies = true, T.affect_adjacent {} } } } } },
  { id = "berserk", name = "берсерк", text = "Чемпион-берсерк: в ближнем бою +1 удар (при 1–2 ударах — +20% урона), но −10% к сопротивлениям.",
    -- +1 strike only for melee attacks with 3+ strikes; 1-2 strike attacks get +20% damage instead
    effects = { T.effect { apply_to = "attack", range = "melee", number = "1-2", increase_damage = "20%" },
      T.effect { apply_to = "attack", range = "melee", number = "3-99", increase_attacks = 1 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 10, pierce = 10, impact = 10, fire = 10, cold = 10, arcane = 10 } } } },
  { id = "veteran", name = "ветеран", text = "Чемпион-ветеран: +25% к здоровью и +1 к урону.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = "25%", heal_full = true },
      T.effect { apply_to = "attack", increase_damage = 1 } } },
  { id = "ironhide", name = "толстокожий", text = "Чемпион-толстокожий: +15% к сопротивлениям.",
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -15, pierce = -15, impact = -15, fire = -15, cold = -15, arcane = -15 } } } },
}

-- under fog/shroud an enemy's floating label or hint would give its position away
function seen_by_p1(u)
  return u and u.valid == "map" and u:matches { T.filter_vision { side = 1, visible = true } }
end

local function make_champion(u, quirks, relic)
  local names, texts = {}, {}
  -- patch 0089: a champion with loot shows ONE emblem (crown + coin): the relic's own overlay, drawn second in the same
  -- upper-right slot, covered ~82% of the crown
  local cfg = { id = "bfw_champion", duration = "forever", take_only_once = false,
    T.effect { apply_to = "overlay", add = relic and "misc/bfw/ov/champion_relic.png" or "misc/bfw/ov/champion.png" } }
  for _, c in ipairs(quirks) do
    names[#names + 1] = c.name
    texts[#texts + 1] = c.text
    for _, e in ipairs(c.effects) do cfg[#cfg + 1] = e end
  end
  if relic then texts[#texts + 1] = "Несёт реликвию «" .. relic.name .. "»: она достанется тому, кто его сразит." end
  cfg.name = "Чемпион: " .. table.concat(names, ", ")
  cfg.description = table.concat(texts, "\n")
  wesnoth.units.add_modification(u, "object", cfg)
  if relic then
    local ro = relic_object(relic)
    for i = #ro, 1, -1 do
      if type(ro[i]) == "table" and ro[i][1] == "effect" and ro[i][2].apply_to == "overlay" then table.remove(ro, i) end
    end
    wesnoth.units.add_modification(u, "object", ro)
    u.variables.bfw_champ_relic = relic.id
  end
  u.variables.bfw_champion = quirks[1].id
  if seen_by_p1(u) then label(u, "чемпион: " .. table.concat(names, ", "), "#ff8040") end
  sfx("bfw/champion.ogg")
  bfw.chron("У врага появился чемпион (" .. table.concat(names, ", ") .. ")"
    .. (relic and (", при нём реликвия «" .. relic.name .. "»") or "") .. ".")
end
bfw.make_champion_t = make_champion   -- tests

local function champ_ok(u)
  local sd = wesnoth.sides[u.side]
  if not sd or sd.controller ~= "ai" then return false end
  local recruitable = false
  for _, t in ipairs(sd.recruit) do if t == u.type then recruitable = true break end end
  return recruitable and not u.status.guardian and not u.canrecruit and u.level >= 1 and not (u.role and u.role ~= "")
    and u.id:match("%-%d+$") ~= nil and #u.attacks > 0 and not u.variables.bfw_nemesis and not u.variables.bfw_champion
    and u.race ~= "mechanical"
end

local function pick_champion(turn)
  local scn = wesnoth.scenario.id
  local key = scn .. ":" .. turn
  if wml.variables.bfw_champ_key == key then return end
  if turn == 2 and wml.variables.bfw_champ_scn == scn then return end   -- rolled already (older save)
  wml.variables.bfw_champ_key = key
  wml.variables.bfw_champ_scn = scn
  -- each roll only looks at recruits that were not around at an earlier roll
  local seen = (wml.variables.bfw_champ_seen_scn == scn) and (wml.variables.bfw_champ_seen or ",") or ","
  local cands = {}
  for _, u in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } }) do
    if champ_ok(u) and not seen:find("," .. u.id .. ",", 1, true) then cands[#cands + 1] = u end
  end
  for _, u in ipairs(cands) do seen = seen .. u.id .. "," end
  wml.variables.bfw_champ_seen = seen
  wml.variables.bfw_champ_seen_scn = scn
  local tier = threat_now()
  local e = threat_effects(tier)
  local forced = turn == 2 and wml.variables.bfw_champ_force == scn
  if not forced and turn ~= 2 and e.later <= 0 then return end
  if not forced and roll_hash(scn .. ":champion:" .. turn) % 100 >= e.champ then return end
  if #cands == 0 then return end
  table.sort(cands, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.id < b.id end)
  local h = roll_hash(scn .. ":champ:" .. turn)
  local top = cands[1].level
  local best = {}
  for _, u in ipairs(cands) do if u.level == top then best[#best + 1] = u end end
  local first = best[h % #best + 1]
  local picked, rest = { first }, {}
  for _, u in ipairs(cands) do if u.id ~= first.id then rest[#rest + 1] = u end end
  local count = math.max(1, turn == 2 and e.champs or e.later)
  while #picked < count and #rest > 0 do
    picked[#picked + 1] = table.remove(rest, (h // (7 * #picked)) % #rest + 1)
  end
  for i, u in ipairs(picked) do
    local hq = roll_hash(scn .. ":cq:" .. u.id)
    local q1 = hq % #CHAMPS + 1
    local quirks = { CHAMPS[q1] }
    if e.quirks >= 2 then
      local q2 = (q1 + (hq // 7) % (#CHAMPS - 1)) % #CHAMPS + 1
      -- a level-2 champion never gets both veteran and thick hide (too tough for its level): take the next quirk
      local function tank(i) return CHAMPS[i].id == "veteran" or CHAMPS[i].id == "ironhide" end
      if u.level == 2 and tank(q1) and tank(q2) then
        repeat q2 = q2 % #CHAMPS + 1 until q2 ~= q1 and not tank(q2)
      end
      quirks[2] = CHAMPS[q2]
    end
    local relic
    if i == 1 and e.relic and not relic_reserved() then
      -- hiding relics would make the champion invisible; the stone talisman would stack with thick hide / veteran HP
      local pool = {}
      local tough = u.variables.bfw_ev ~= nil   -- an enemy veteran (bfw_ev) or a veteran / thick-hided champion
      for _, qq in ipairs(quirks) do if qq.id == "ironhide" or qq.id == "veteran" then tough = true end end
      for _, r in ipairs(relic_pool()) do
        if r.id ~= "bfw_relic_branch" and r.id ~= "bfw_relic_dusk" and not (tough and r.id == "bfw_relic_stone") then pool[#pool + 1] = r end
      end
      if #pool > 0 then
        relic = pool[(hq // 101) % #pool + 1]
        wml.variables.bfw_relic_res = { scn = scn, id = relic.id }
      end
    end
    make_champion(u, quirks, relic)
  end
  hint_once("bfw_hint_champion", seen_by_p1(first) and first or nil)
end

local function defectors()
  if not has_node("defectors") or wml.variables.bfw_defect_scn == wesnoth.scenario.id then return end
  wml.variables.bfw_defect_scn = wesnoth.scenario.id
  local cands = {}
  for _, u in ipairs(wesnoth.units.find_on_map { level = 1, T.filter_side { T.enemy_of { side = 1 } } }) do
    local sd = wesnoth.sides[u.side]
    local recruitable = false
    for _, t in ipairs(sd.recruit) do if t == u.type then recruitable = true end end
    local vars = wml.get_child(u.__cfg, "variables")
    if recruitable and not u.canrecruit and not (u.role and u.role ~= "") and u.id:match("%-%d+$") and sd.controller == "ai"
        and not u.status.petrified and not u.status.invulnerable and not u.status.guardian
        and not (vars and next(vars) ~= nil) and u.race ~= "mechanical" and #u.attacks > 0
        and u:matches { T.filter_vision { side = 1, visible = true } } then
      cands[#cands + 1] = u
    end
  end
  if #cands == 0 then
    bfw.chron("Перебежчиков в этот раз не нашлось.")
    return
  end
  table.sort(cands, function(a, b) return a.id < b.id end)
  local u = cands[roll_hash(wesnoth.scenario.id .. ":defect") % #cands + 1]
  u.side = 1
  u.variables.bfw_temp = true
  if not u:matches { trait = "loyal" } then
    wesnoth.units.add_modification(u, "trait", { id = "loyal", name = "верный", female_name = "верная",
      description = "Перебежчик: не требует содержания и уйдёт после боя.", T.effect { apply_to = "loyal" } })
  end
  apply_army(u)
  flash(u)
  label(u, "перебежчик", "#80ff80")
  bfw.chron(bfw_uname(u) .. " перебегает на нашу сторону.")
end

local _str = bfw.side_turn_reset
function bfw.side_turn_reset()
  _str()
  local turn = wesnoth.current.turn
  if wesnoth.current.side == 1 and (turn == 2 or turn == 8 or turn == 14) and player_side(1) and not no_battle() then
    pick_champion(turn)
    if turn == 2 then defectors() end
  end
end

-- turn 1: enemy scaling first (gold bonus, enemy war council), then the False Camp cut
local _ct1 = bfw.council_turn1
function bfw.council_turn1()
  _ct1()
  if no_battle() or not player_side(1) then return end
  enemy_turn1()
  if has_node("falsecamp") then gold_cut(15) end
end
end   -- scope: Enemy scaling: "Сила врага" (threat tier 0–8), computed at p

-- ===================================================================
-- gear marks (bfw_gear) and icons; the per-unit dialog «Боец» is below
-- ===================================================================
local GEAR_PREFIX, gear_icon   -- used after the scope below
do   -- scope: gear marks (bfw_gear) and icons; the per-unit dialog «Боец»  (keeps the main chunk under Lua's 200-locals limit)
GEAR_PREFIX = { "bfw_relic_", "bfw_heir", "bfw_trophy_", "bfw_medal_", "bfw_champion", "bfw_rescap" }
local function gear_object(id)
  for _, p in ipairs(GEAR_PREFIX) do if id:sub(1, #p) == p then return true end end
  return false
end

function bfw.mark_gear(u, deep)
  if not u or not u.valid then return end
  local v = u.variables
  local has = v.bfw_relic or v.bfw_has_relic or v.bfw_trophy or v.bfw_medal or v.bfw_vet or (v.bfw_titles or 0) > 0
    or v.bfw_scar or v.bfw_bond or v.bfw_pers
  if not has and deep then
    local mods = wml.get_child(u.__cfg, "modifications")
    if mods then
      for o in wml.child_range(mods, "object") do if o.id and gear_object(o.id) then has = true break end end
    end
  end
  v.bfw_gear = has and true or nil
end

function gear_icon(id)
  if not id then return nil end
  if bfw.gear_icon_ext then local ext = bfw.gear_icon_ext(id) if ext then return ext end end
  if id:sub(1, 8) == "bfw_heir" then return "misc/bfw/icons/heirloom.png" end
  if id:sub(1, 10) == "bfw_title_" then return "misc/bfw/icons/title.png" end
  if id == "bfw_rescap" then return "misc/bfw/icons/rescap.png" end
  if id == "bfw_champion" then return "misc/bfw/icons/champion.png" end
  if RELIC_BY_ID[id] and RELIC_BY_ID[id].noart then return RELIC_BY_ID[id].image end
  for _, p in ipairs({ "bfw_relic_", "bfw_trophy_", "bfw_medal_" }) do
    if id:sub(1, #p) == p then return "misc/bfw/icons/" .. id:gsub("^bfw_", "") .. ".png" end
  end
  return nil
end
end   -- scope: gear marks (bfw_gear) and icons; the per-unit dialog «Боец» 

-- ===================================================================
-- «Боец»: one per-unit dialog (long press → «Боец»), for every side-1 fighter.
-- Page 1 «Снаряжение»: a paper doll — the portrait in the centre, item slots around it
-- (relic, trophy, medal, title, WesMart armor/weapons/potions/artifacts, bond, gift,
-- scars, signs, lesson, mastery, past, spells); tapping a slot shows what it does on the right.
-- Page 2 «Характеристики»: the fighter's ACTUAL values (HP/MP/XP, resistances and defense
-- with the difference from the unit type, attacks as modified, traits, abilities).
-- The dialog only reads the unit; its one action (pass the relic) goes through bfw.relic_pass.
-- ===================================================================
do   -- scope: «Боец»: one per-unit dialog (long press → «Боец»), for every (keeps the main chunk under Lua's 200-locals limit)
local DT_ORDER = { "blade", "pierce", "impact", "fire", "cold", "arcane" }
-- names as in the game's ru translation (wesnoth.mo: blade/pierce/impact/fire/cold/arcane, melee/ranged)
local DT_RU = { blade = "режущий", pierce = "колющий", impact = "крушащий", fire = "огонь", cold = "холод", arcane = "мистический" }
local RANGE_RU = { melee = "ближний", ranged = "дальний" }
local DOLL_TERRAINS = { { "Равнина", "Gt" }, { "Деревня", "Gg^Vh" }, { "Замок", "Ch" }, { "Лес", "Gs^Fp" }, { "Холмы", "Hh" },
  { "Горы", "Mm" }, { "Песок", "Dd" }, { "Болото", "Ss" }, { "Отмель", "Ww" }, { "Пещера", "Uu" }, { "Мерзлота", "Ai" },
  { "Риф", "Wwr" }, { "Глубокая вода", "Wo" } }
local C_UP, C_DOWN, C_DIM = "#60e060", "#ff6060", "#a0a0a0"

-- slots: 4 on the left, 4 on the right, 8 under the portrait
local DOLL_SLOTS = {
  { key = "relic", cap = "Реликвия", empty = "icons/jewelry_ring_prismatic.png", side = "L" },
  { key = "trophy", cap = "Трофей", empty = "icons/bag.png", side = "L" },
  { key = "medal", cap = "Орден", empty = "icons/ankh_necklace.png", side = "L" },
  { key = "title", cap = "Титул", empty = "icons/circlet_winged.png", side = "L" },
  { key = "armor", cap = "Броня", empty = "icons/breastplate.png", side = "R" },
  { key = "weapon", cap = "Оружие", empty = "icons/crossed_sword_and_hammer.png", side = "R" },
  { key = "potion", cap = "Зелья", empty = "icons/potion_red_small.png", side = "R" },
  { key = "artifact", cap = "Артефакты", empty = "icons/stone_ring.png", side = "R" },
  { key = "bond", cap = "Узы", empty = "misc/bfw/icons/bond.png", side = "B" },
  { key = "gift", cap = "Дар", empty = "misc/bfw/icons/gift.png", side = "B" },
  { key = "scar", cap = "Шрамы", empty = "attacks/claws-animal.png", side = "B" },
  { key = "mark", cap = "Знаки", empty = "misc/bfw/icons/mark.png", side = "B" },
  { key = "lesson", cap = "Выучка", empty = "misc/bfw/icons/lesson.png", side = "B" },
  { key = "mastery", cap = "Мастерство", empty = "icons/amla-default.png", side = "B" },
  { key = "past", cap = "Прошлое", empty = "misc/bfw/icons/background.png", side = "B" },
  { key = "magic", cap = "Чары", empty = "icons/scroll_red.png", side = "B" },
}
local SLOT_HELP = {
  relic = "Реликвии находят в деревнях и передают по наследству. У бойца может быть только одна.",
  trophy = "Трофей берут с поверженного вражеского вожака, изредка — с чемпиона. Их немного на весь поход. Трофей пробуждается, когда владелец сразит 8 врагов (трофей, снятый с вожака определённого народа, — 4 врагов того же народа).",
  medal = "Ордена вручает военный совет за славу (5 славы, раз за бой).",
  title = "Титулы бойцы получают, когда сразят много врагов одного народа.",
  armor = "Броня и её дополнения из лавки WesMart.",
  weapon = "Оружие из лавки WesMart.",
  potion = "Зелья и эликсиры из лавки WesMart.",
  artifact = "Артефакты и прочие покупки из лавки WesMart.",
  bond = "Побратимы — бойцы, долго сражавшиеся бок о бок.",
  gift = "Скрытый дар бойца, который раскрывается в бою.",
  scar = "Шрамы остаются, когда боец едва переживает удар.",
  mark = "Особые знаки: чемпион, заклятый враг, метка цели, предел стойкости, доктрины армии и благословения.",
  lesson = "Выучка: приём из чужой школы боя.",
  mastery = "Мастерство и дополнительные повышения после последнего уровня.",
  past = "Прошлое, характер и черты ветерана.",
  magic = "Чары и другие действующие эффекты (Leader Magic Mod и пр.).",
}

local function has_prefix(id, p) return id:sub(1, #p) == p end

-- does this doll slot hold an отличие of u (bfw.slots_used)? ◆ on its caption
-- (asks bfw.slots_used with only that variable set, so a rule change there shows up here by itself)
local SLOT_VAR = { relic = { "bfw_has_relic", true }, trophy = { "bfw_trophy", "x" }, medal = { "bfw_medal", "x" },
  title = { "bfw_titles", 1 }, scar = { "bfw_scar", "blade" }, lesson = { "bfw_skill2", "x" }, past = { "bfw_vet", "x" }, gift = { "bfw_gift", "x" } }
function bfw.slot_rule(key)
  local sv = SLOT_VAR[key]
  if not sv then return false end
  local ok, n = pcall(bfw.slots_used, { variables = { [sv[1]] = sv[2] } })
  return ok and (tonumber(n) or 0) > 0
end
local function slot_counts(u, key)
  local v = u.variables
  local sv = SLOT_VAR[key]
  if not sv or not bfw.slot_rule(key) then return false end
  local x = v[sv[1]]
  if key == "title" then return (tonumber(x) or 0) > 0 end
  if key == "gift" then return x ~= nil and x ~= "dormant" and x ~= "none" end
  return x and true or false
end
local SLOT_COUNTS = { relic = true, trophy = true, medal = true, title = true, scar = true, lesson = true, past = true, gift = true }

-- keep game markup (WesMart names use <span>), but never let a stray & or < break Pango
local function mk(s)
  s = tostring(s or "")
  s = s:gsub("&(#?%w*;?)", function(e) if e:match("^#?%w+;$") then return "&" .. e end return "&amp;" .. e end)
  s = s:gsub("<(/?)(%a?)", function(sl, a) if a ~= "" then return "<" .. sl .. a end return "&lt;" .. sl end)
  return s
end

local function signed(d) return (d > 0 and "+" or (d < 0 and "−" or "±")) .. math.abs(d) end
-- coloured difference; better = true when a higher number is good
local function diff_span(d, unit, better_low)
  if not d or d == 0 then return "" end
  local good = (d > 0) ~= (better_low and true or false)
  return " <span color='" .. (good and C_UP or C_DOWN) .. "'>(" .. signed(d) .. (unit or "") .. ")</span>"
end

-- vq2 Ч1: pair a unit's attacks with its type's by name + range (+ damage type when still ambiguous), each base
-- attack at most once.  result[i] = base attack, false = no unambiguous partner (no diff, not «новая»),
-- nil = no base attack of that name at all (an item's / reward's attack)
function bfw.match_attacks(uattacks, battacks)
  local used, res, list = {}, {}, {}
  for _, ba in ipairs(battacks or {}) do list[#list + 1] = ba end
  local function cands(a, by_type)
    local c = {}
    for j, ba in ipairs(list) do
      if not used[j] and ba.name == a.name and ba.range == a.range and (not by_type or ba.type == a.type) then c[#c + 1] = j end
    end
    return c
  end
  local ua = {}
  for i, a in ipairs(uattacks or {}) do ua[i] = a end
  for i, a in ipairs(ua) do
    local c = cands(a, false)
    if #c > 1 then c = cands(a, true) end
    if #c == 1 then used[c[1]] = true; res[i] = list[c[1]]
    else
      res[i] = nil
      for _, ba in ipairs(list) do if ba.name == a.name then res[i] = false break end end
    end
  end
  return res
end

-- «Боец» attack tile: each part of the difference in its own colour (a minus is never green)
function bfw.atk_diff_markup(a, col)
  local t = {}
  if a.ddmg then t[#t + 1] = col(a.ddmg > 0 and "up" or "down", signed(a.ddmg) .. " урон") end
  if a.dnum then t[#t + 1] = col(a.dnum > 0 and "up" or "down", signed(a.dnum) .. " удар") end
  if a.new then t[#t + 1] = col("up", "новая") end
  if #t == 0 and a.diff and a.diff ~= "" and not a.ddmg and not a.dnum and not a.new then t[1] = a.diff end
  return #t > 0 and ("  " .. table.concat(t, " ")) or ""
end

local function slot_of(kind, id)
  if kind == "advancement" then return "mastery" end
  if kind == "trait" then
    if has_prefix(id, "bfw_title_") then return "title" end
    if id == "bfw_scar" then return "scar" end
    if has_prefix(id, "bfw_bg_") or has_prefix(id, "bfw_pers_") or has_prefix(id, "bfw_vet_") then return "past" end
    if has_prefix(id, "bfw_") then return "past" end
    return nil   -- ordinary traits: «Характеристики»
  end
  if has_prefix(id, "bfw_relic_") or has_prefix(id, "bfw_heir") then return "relic" end
  if has_prefix(id, "bfw_trophy_") then return "trophy" end
  if has_prefix(id, "bfw_medal_") then return "medal" end
  if has_prefix(id, "bfw_title_") then return "title" end
  if has_prefix(id, "bfw_gift_") then return "gift" end
  if id == "bfw_skill2" then return "lesson" end
  if has_prefix(id, "bfw_mast_") or has_prefix(id, "bfw_perk_") then return "mastery" end
  if has_prefix(id, "bfw_") then return "mark" end
  -- WesMart: object ids cs_* / csar_ / csaw_ / css_ / csw_ / cswo_
  if has_prefix(id, "cs") then
    if has_prefix(id, "cs_potion_") or id == "cswo_vampirekiss" then return "potion" end
    if has_prefix(id, "cs_armor") then return "armor" end
    if has_prefix(id, "cs_artifact_") or has_prefix(id, "cs_a_") or has_prefix(id, "csar_") or id == "cswo_tarnhelm"
      or has_prefix(id, "css_") or has_prefix(id, "cs_s_") then return "artifact" end
    return "weapon"
  end
  return "magic"
end

local function first_line(s, max)
  s = tostring(s or ""):gsub("<[^>]*>", "")
  s = s:match("^%s*([^\n]+)") or s
  local cut = s:match("^(.-[%.!])%s") or s
  max = max or 90
  local n = utf8.len(cut)
  if n and n > max then cut = cut:sub(1, utf8.offset(cut, max + 1) - 1) .. "…" end
  return cut
end

-- what the fighter carries, grouped by doll slot
local function doll_items(u)
  local slots = {}
  for _, s in ipairs(DOLL_SLOTS) do slots[s.key] = {} end
  local female = u.gender == "female"
  local mods = wml.get_child(u.__cfg, "modifications")
  local seen = {}
  if mods then
    for i = 1, #mods do
      local kind, m = mods[i][1], mods[i][2]
      local id = tostring(m.id or "")
      local name = female and m.female_name or m.name
      if (not name or tostring(name) == "") then name = m.name end
      name = name and tostring(name) or ""
      local desc = tostring(m.description or "")
      if kind == "object" and (has_prefix(id, "bfw_relic_") or has_prefix(id, "bfw_trophy_")) then desc = bfw.pace_text(desc) end
      if kind == "advancement" and name == "" and desc ~= "" then name = first_line(desc, 70) end
      local slot = (kind == "trait" or kind == "object" or kind == "advancement") and slot_of(kind, id)
      if slot and name ~= "" and slots[slot] then
        local key = slot .. "|" .. id .. "|" .. name
        if seen[key] then
          seen[key].count = seen[key].count + 1
        else
          local ic = gear_icon(id) or (m.image and tostring(m.image) ~= "" and tostring(m.image)) or nil
          local awake = (has_prefix(id, "bfw_relic_") or has_prefix(id, "bfw_heir")) and u.variables.bfw_relic == id and wml.variables["bfw_awake_" .. id]
            or (has_prefix(id, "bfw_trophy_") and u.variables.bfw_trophy == id and u.variables.bfw_trophy_awake)
          if ic and awake then
            ic = ic .. "~BLIT(misc/bfw/icons/awakened.png~SCALE(18,18),22,0)"
          end
          local dur = tostring(m.duration or "")
          local it = { id = id, icon = ic, name = name, text = desc, count = 1,
            temp = (dur == "turn" or dur == "turn end" or dur == "scenario") and dur or nil }
          seen[key] = it
          table.insert(slots[slot], it)
        end
      end
    end
  end
  -- vq3 В5: WesMart tavern services (css_* / cs_s_*) stay in the «Артефакты» slot (no new doll cell) but after the
  -- items, so an item is the card's cover; the details list them under «Услуги»
  if slots.artifact and #slots.artifact > 1 then
    local items_, serv = {}, {}
    for _, it in ipairs(slots.artifact) do
      if has_prefix(it.id, "css_") or has_prefix(it.id, "cs_s_") then serv[#serv + 1] = it else items_[#items_ + 1] = it end
    end
    for _, it in ipairs(serv) do items_[#items_ + 1] = it end
    for i, it in ipairs(items_) do slots.artifact[i] = it end
  end
  for _, it in ipairs(slots.artifact or {}) do
    if has_prefix(it.id, "css_") or has_prefix(it.id, "cs_s_") then it.service = true end
  end
  local v = u.variables
  if v.bfw_bond then
    local p = find_any(v.bfw_bond)
    table.insert(slots.bond, { id = "bfw_bond", icon = v.bfw_oath and "misc/bfw/icons/oath.png" or "misc/bfw/icons/bond.png",
      name = (v.bfw_oath and "Клятва: " or "Побратим: ") .. esc(p and uname(p) or tostring(v.bfw_bond)),
      text = "Рядом с побратимом боец попадает на 10% чаще." .. (v.bfw_oath and " Клятва: ещё и бьёт на 10% сильнее." or ""), count = 1 })
  end
  if bfw.hb_doll_item then   -- lua/bfw_hidden.lua: «В бойце что-то пробуждается…» / «Путь пробудился!» (no class named)
    local ok, it = pcall(bfw.hb_doll_item, u)
    if ok and it then table.insert(slots.mark, it) end
  end
  -- patch 0089: an open duel challenge (bfw_duel, this battle): the rival, also marked on the map (misc/bfw/ov/duel.png)
  local d = wml.variables.bfw_duel
  if type(d) == "table" and d.scn == wesnoth.scenario.id and d.id == u.id and not d.done then
    table.insert(slots.mark, { id = "bfw_duel", icon = "misc/bfw/icons/nemesis.png",
      name = d.foe and ("Поединок с: " .. esc(tostring(d.foe_name or d.foe))) or "Вызов на поединок",
      text = d.foe and ("Вражеский поединщик отмечен скрещёнными мечами. Награда — только если боец сразит его " .. g(u, "сам", "сама") .. ".")
        or "Вражеский поединщик ещё не вышел: его отметят скрещёнными мечами.", count = 1 })
  end
  return slots
end
bfw.doll_items = doll_items   -- read-only; engine tests check which doll slot an item shows in

-- a bare copy of the unit's type (same variation and gender): the reference for the differences
local DOLL_BASE = {}
local function base_unit(u)
  local var = tostring(u.variation or "")
  local key = u.type .. "|" .. var .. "|" .. tostring(u.gender or "")
  if DOLL_BASE[key] ~= nil then return DOLL_BASE[key] or nil end
  local ok, p = pcall(wesnoth.units.create, { type = u.type, gender = u.gender, variation = var ~= "" and var or nil,
    id = "bfw_pristine", underlying_id = 999999937, side = u.side,
    random_traits = false, random_gender = false, generate_name = false, name = "-" })
  DOLL_BASE[key] = ok and p or false
  return ok and p or nil
end

local function num(f, ...)
  local ok, r = pcall(f, ...)
  return ok and tonumber(r) or nil
end

-- text of a trait / ability / special for the «Характеристики» page (phone report r6):
-- description, else help_text (core traits keep their text there), else the inactive/female variants,
-- else (traits) a short summary built from the [effect]s
local txt_of, effect_summary, ABIL_TXT, ABIL_TXT_F
do
function txt_of(c, keys)
  for _, k in ipairs(keys) do
    local v = c[k]
    if v ~= nil and tostring(v) ~= "" then return tostring(v) end
  end
  return ""
end

-- where an ability keeps its text: 1.19 [dummy]/[*] description=, then the variants some add-ons use alone
ABIL_TXT = { "description", "description_inactive", "female_description", "female_description_inactive", "special_note", "help_text" }
ABIL_TXT_F = { "female_description", "description", "female_description_inactive", "description_inactive", "special_note", "help_text" }

local DT_GEN = { blade = "режущему", pierce = "колющему", impact = "крушащему", fire = "огню", cold = "холоду", arcane = "мистическому урону" }
local function signed_str(v)
  local s = tostring(v)
  if s:sub(1, 1) ~= "-" and s:sub(1, 1) ~= "+" then s = "+" .. s end
  return (s:gsub("^%-", "−"))
end
function effect_summary(t)
  local out = {}
  for e in wml.child_range(t, "effect") do
    local a = e.apply_to
    local rng = e.range == "melee" and " в ближнем бою" or (e.range == "ranged" and " в дальнем бою" or "")
    if a == "hitpoints" and (e.increase_total or e.increase) then
      out[#out + 1] = signed_str(e.increase_total or e.increase) .. " к здоровью"
    elseif a == "attack" then
      if e.increase_damage then out[#out + 1] = signed_str(e.increase_damage) .. " к урону" .. rng end
      if e.increase_attacks then out[#out + 1] = signed_str(e.increase_attacks) .. " к числу ударов" .. rng end
    elseif a == "movement" and e.increase then
      out[#out + 1] = signed_str(e.increase) .. " к передвижению"
    elseif a == "max_experience" and e.increase then
      out[#out + 1] = signed_str(e.increase) .. " к опыту, нужному для повышения"
    elseif a == "resistance" then
      local r = wml.get_child(e, "resistance")
      if r then
        for _, dt in ipairs({ "blade", "pierce", "impact", "fire", "cold", "arcane" }) do
          local v = tonumber(r[dt])
          if v and v ~= 0 then
            -- replace=no: a negative value is a better resistance
            local d = e.replace and v or -v
            out[#out + 1] = (d > 0 and "+" or "−") .. math.abs(d) .. "% к сопротивлению " .. DT_GEN[dt]
          end
        end
      end
    elseif a == "loyal" then
      out[#out + 1] = "не требует содержания"
    elseif a == "fearless" then
      out[#out + 1] = "неблагоприятное время суток не ослабляет"
    elseif a == "healthy" then
      out[#out + 1] = "всегда восстанавливает здоровье на отдыхе"
    elseif a == "status" and e.add then
      local st = { unpoisonable = "яд не действует", unslowable = "замедление не действует", unplagueable = "чума не действует",
        undrainable = "жизнь не вытянуть", unpetrifiable = "окаменение не действует" }
      for s in tostring(e.add):gmatch("[^,%s]+") do out[#out + 1] = st[s] or s end
    end
  end
  if #out == 0 then return "" end
  return "Действие: " .. table.concat(out, "; ") .. "."
end
end
bfw.effect_summary = effect_summary

local function specials_of(a)
  local out, seen = {}, {}
  local ok, sp = pcall(function() return a.specials end)
  if not ok or type(sp) ~= "table" then return out end
  for i = 1, #sp do
    local c = sp[i] and sp[i][2]
    if type(c) == "table" then
      local n = tostring(c.name or c.name_inactive or "")
      if n ~= "" and not seen[n] then
        seen[n] = true
        out[#out + 1] = { name = n, text = txt_of(c, { "description", "description_inactive", "female_description", "help_text" }) }
      end
    end
  end
  return out
end

-- entries of the «Характеристики» page: { head = "section" } or { line = markup, title = ..., text = ... }
local function doll_stats(u)
  local b = base_unit(u)
  local ut = wesnoth.unit_types[u.type]
  local tname = bfw.class_name(u)
  local e = {}
  local function head(s) e[#e + 1] = { head = s } end
  local function add(line, title, text, extra)
    local x = { line = line, title = title, text = text }
    for k, v in pairs(extra or {}) do x[k] = v end
    e[#e + 1] = x
  end

  head("Основное · отличия " .. bfw.slots_used(u) .. "/" .. bfw.SLOTS)
  local bhp = b and b.max_hitpoints or (ut and ut.max_hitpoints)
  local bmv = b and b.max_moves or (ut and ut.max_moves)
  local xp = u.max_experience and u.max_experience > 0 and (u.experience .. "/" .. u.max_experience) or "—"
  add("<b>ЗД:</b> " .. u.hitpoints .. "/" .. u.max_hitpoints .. diff_span(bhp and (u.max_hitpoints - bhp))
    .. " · <b>ЧХ:</b> " .. u.moves .. "/" .. u.max_moves .. diff_span(bmv and (u.max_moves - bmv))
    .. "\n<b>ОП:</b> " .. xp .. " · <b>Ур.:</b> " .. u.level,
    "Здоровье, ходы, опыт",
    "Здоровье: " .. u.hitpoints .. " из " .. u.max_hitpoints .. (bhp and (" (у типа «" .. tname .. "» — " .. bhp .. ")") or "") .. ".\n"
    .. "Ходы: " .. u.moves .. " из " .. u.max_moves .. (bmv and (" (у типа — " .. bmv .. ")") or "") .. ".\n"
    .. "Опыт: " .. xp .. ". Уровень: " .. u.level .. ". Атак за ход: " .. tostring(u.attacks_left) .. ".\n\n"
    .. "В скобках — разница с обычным бойцом этого типа: её дают особенности, вещи, награды и мастерство.\n\n"
    .. "Отличия: " .. bfw.slots_used(u) .. " из " .. bfw.SLOTS .. " (◆ на вкладке «Снаряжение»). "
    .. (bfw.slot_words and bfw.slot_words() or "") .. "Когда места нет, новые не появляются, а трофей или реликвия достаётся соседу или приносит славу.",
    { main = true })

  if bfw.asc_doll then   -- lua/bfw_legend.lua: «Легенда армии. Путь: …»
    local ok, l = pcall(bfw.asc_doll, u)
    if ok and l then add(l.line, l.title, l.text) end
  end
  if bfw.hb_doll then   -- lua/bfw_hidden.lua: the hidden-branch teaser line
    local ok, l = pcall(bfw.hb_doll, u)
    if ok and l then add(l.line, l.title, l.text) end
  end
  if bfw.ra_doll then   -- lua/bfw_random.lua: «Задатки» (the rolled level-3 mastery tree)
    local ok, l = pcall(bfw.ra_doll, u)
    if ok and l then add(l.line, l.title, l.text) end
  end

  head("Сопротивляемость")
  for _, dt in ipairs(DT_ORDER) do
    local cur = num(wesnoth.units.resistance_against, u, dt) or 0
    local att = num(wesnoth.units.resistance_against, u, dt, true) or cur
    local base = b and num(wesnoth.units.resistance_against, b, dt)
    local line = DT_RU[dt] .. ": <b>" .. cur .. "%</b>" .. (base and diff_span(cur - base, "") or "")
    if att ~= cur then line = line .. " <span color='" .. C_DIM .. "'>(в атаке " .. att .. "%)</span>" end
    local why = ""
    if bfw.ui_why then
      local ok, w = pcall(bfw.ui_why, "resistance", u, b, dt, cur, base)
      if ok and w and w ~= "" then why = w .. "\n\n" end
    end
    add(line, "Сопротивляемость: " .. DT_RU[dt],
      why .. "Сейчас: " .. cur .. "% в защите" .. (att ~= cur and (", " .. att .. "% в атаке") or "") .. ".\n"
      .. (base and ("У типа «" .. tname .. "»: " .. base .. "%. Разница: " .. signed(cur - base) .. ".\n") or "")
      .. "\nПоложительное значение уменьшает получаемый урон, отрицательное — увеличивает. "
      .. "Учтены особенности, вещи, награды, шрамы и действующие способности (в том числе соседей на этой клетке).",
      { res = { name = DT_RU[dt], cur = cur, diff = base and (cur - base) or nil } })
  end

  head("Атаки")
  local amatch = b and bfw.match_attacks(u.attacks, b.attacks) or {}
  local na = 0
  for _, a in ipairs(u.attacks) do
    na = na + 1
    local ba = amatch[na] or nil
    local d = ""
    if ba then
      if a.damage ~= ba.damage then d = d .. diff_span(a.damage - ba.damage, " урон") end
      if a.number ~= ba.number then d = d .. diff_span(a.number - ba.number, " удар") end
    elseif b and amatch[na] == nil then
      d = " <span color='" .. C_UP .. "'>(новая)</span>"
    end
    local sps = specials_of(a)
    local names = {}
    for _, s in ipairs(sps) do names[#names + 1] = s.name end
    local adesc = tostring(a.description or a.name)
    local line = "<b>" .. mk(adesc) .. "</b> — " .. a.damage .. "×" .. a.number .. " " .. (DT_RU[a.type] or a.type) .. ", "
      .. (RANGE_RU[a.range] or a.range) .. d
    if #names > 0 then line = line .. "\n<span color='" .. C_DIM .. "'>" .. mk(table.concat(names, ", ")) .. "</span>" end
    local txt = a.damage .. "×" .. a.number .. ", " .. (DT_RU[a.type] or a.type) .. ", " .. (RANGE_RU[a.range] or a.range) .. " бой.\n"
    local why
    if bfw.ui_why then
      local ok, w = pcall(bfw.ui_why, "attack", u, b, a, amatch[na])
      if ok and w and w ~= "" then why = w end
    end
    if why then txt = why .. "\n"
    elseif ba then txt = txt .. "У типа: " .. ba.damage .. "×" .. ba.number .. ".\n"
    elseif b and amatch[na] == nil then txt = txt .. "Этой атаки у типа нет — её дала вещь или награда.\n" end
    local acc, par = num(function() return a.accuracy end), num(function() return a.parry end)
    if acc and acc ~= 0 then txt = txt .. "Точность: " .. signed(acc) .. "%.\n" end
    if par and par ~= 0 then txt = txt .. "Парирование: " .. signed(par) .. "%.\n" end
    txt = txt .. "Урон без учёта времени суток, лидерства и сопротивления цели.\n"
    for _, s in ipairs(sps) do txt = txt .. "\n<b>" .. mk(s.name) .. "</b>: " .. mk(s.text) .. "\n" end
    -- patch 0089: charged attacks (shield ram, focus): what is left in this battle
    local okc, chg = pcall(function() return a.specials end)
    if not okc or type(chg) ~= "table" then chg = nil end
    for i = 1, chg and #chg or 0 do
      local tag, c = chg[i][1], chg[i][2]
      local var = tag == "disable" and (c.id == "bfw_ram_charges" and "bfw_sp_ram" or (c.id == "bfw_focus_charges" and "bfw_sp_focus"))
      local fs = var and wml.get_child(c, "filter_self")
      local cap = fs and tonumber(tostring(fs.formula or ""):match(">=%s*(%d+)"))
      if cap then
        txt = txt .. "\n<b>Осталось в этом бою: " .. math.max(0, cap - (tonumber(u.variables[var]) or 0)) .. " из " .. cap .. ".</b>\n"
      end
    end
    local dplain, ddmg, dnum, anew = "", nil, nil, nil
    if ba then
      if a.damage ~= ba.damage then ddmg = a.damage - ba.damage; dplain = dplain .. signed(ddmg) .. " урон " end
      if a.number ~= ba.number then dnum = a.number - ba.number; dplain = dplain .. signed(dnum) .. " удар" end
    elseif b and amatch[na] == nil then dplain = "новая"; anew = true end
    add(line, adesc, txt, { atk = { name = adesc, dmg = a.damage, num = a.number, type = DT_RU[a.type] or a.type,
      range = RANGE_RU[a.range] or a.range, specials = names, diff = dplain, ddmg = ddmg, dnum = dnum, new = anew,
      icon = tostring(a.icon or "") } })
  end
  if na == 0 then add("<span color='" .. C_DIM .. "'>нет атак</span>", "Атаки", "У бойца нет атак.") end

  head("Защита и цена хода")
  for _, t in ipairs(DOLL_TERRAINS) do
    local def = num(wesnoth.units.defense_on, u, t[2])
    local mv = num(wesnoth.units.movement_on, u, t[2])
    if def and mv then
      local bdef = b and num(wesnoth.units.defense_on, b, t[2])
      local bmvc = b and num(wesnoth.units.movement_on, b, t[2])
      local mvs = mv >= 99 and "—" or tostring(mv)
      local line = t[1] .. ": <b>" .. def .. "%</b>" .. (bdef and diff_span(def - bdef, "") or "")
        .. " · ход " .. mvs .. ((bmvc and mv < 99 and bmvc < 99) and diff_span(mv - bmvc, "", true) or "")
      local why = ""
      if bfw.ui_why and bdef and bdef ~= def then
        local ok, w = pcall(bfw.ui_why, "defense", u, b, t[2], def, bdef)
        if ok and w and w ~= "" then why = "\n" .. w end
      end
      add(line, "Местность: " .. t[1],
        "Защита: " .. def .. "% (шанс, что враг промахнётся)" .. (bdef and (", у типа — " .. bdef .. "%") or "") .. "." .. why .. "\n"
        .. "Цена хода: " .. (mv >= 99 and "непроходимо" or tostring(mv)) .. (bmvc and (bmvc >= 99 and ", у типа — непроходимо" or (", у типа — " .. bmvc)) or "") .. ".",
        { ter = { name = t[1], def = def, mv = mv, ddef = bdef and (def - bdef) or nil } })
    end
  end

  local female = u.gender == "female"
  local mods = wml.get_child(u.__cfg, "modifications")
  local traits, tseen = {}, {}
  if mods then
    for t in wml.child_range(mods, "trait") do
      -- core traits name themselves male_name / female_name
      local n = tostring((female and t.female_name) or t.name or t.male_name or "")
      if n == "" then n = tostring(t.name or t.male_name or "") end
      if n ~= "" then
        local key = n .. "|" .. tostring(t.id or "")
        if tseen[key] then tseen[key][3] = tseen[key][3] + 1
        else
          local d = txt_of(t, { "description", "help_text" })
          -- core help_text: keep only the first paragraph (the rules), not the strategy notes
          d = d:match("^(.-)\n%s*\n") or d
          if d == "" then d = effect_summary(t) end
          tseen[key] = { n, d, 1 }
          traits[#traits + 1] = tseen[key]
        end
      end
    end
  end
  if #traits > 0 then
    head("Особенности")
    for _, t in ipairs(traits) do
      add(mk(t[1]) .. (t[3] > 1 and (" ×" .. t[3]) or ""), t[1], t[2] ~= "" and mk(t[2]) or "Описания нет.",
        { trait = t[1] .. (t[3] > 1 and (" ×" .. t[3]) or "") })
    end
  end

  local abs, aseen = {}, {}
  local ab = wml.get_child(u.__cfg, "abilities")
  if ab then
    for i = 1, #ab do
      local c = ab[i][2]
      local n = tostring((female and c.female_name) or c.name or "")
      if n == "" then n = tostring(c.name or "") end
      if n ~= "" then
        -- WesMart temporals (e.g. «гамбиты недоступны», CSAB_gambitted) have no id= and may be stacked or carry
        -- their text only in an inactive/female/special-note key: try all of them, and let a later copy of the
        -- same-named ability fill in a text the first copy lacked
        local d = txt_of(c, female and ABIL_TXT_F or ABIL_TXT)
        if not aseen[n] then
          aseen[n] = { n, d, tostring(c.id or ""):match("^bfw_sk_") and tostring(c.id) or nil }
          abs[#abs + 1] = aseen[n]
        elseif aseen[n][2] == "" then
          aseen[n][2] = d
        end
      end
    end
  end
  if #abs > 0 then
    head("Способности")
    for _, a in ipairs(abs) do
      local d = a[2] ~= "" and mk(a[2]) or "Описания нет."
      if a[3] and bfw.order_left then   -- patch 0089: an order's charges in this battle and why it is not on the menu
        local ok, left, cap, why = pcall(bfw.order_left, u, a[3])
        if ok and left then
          d = d .. "\n\n<b>Приказ: осталось " .. left .. " из " .. cap .. " в этом бою.</b>"
            .. (why and ("\n<span color='" .. C_DIM .. "'>Сейчас недоступен: " .. why .. ".</span>") or "")
        end
      end
      add(mk(a[1]), a[1], d, { abil = a[1] })
    end
  end
  return e
end

function bfw.doll_stats_t(u) return doll_stats(u) end   -- tests: the «Характеристики» entries (read-only)
-- slot «Выучка» (patch 0089): the lessons being watched, with their points (bfw_depth.lua bfw.lesson_progress)
local function lesson_note(u)
  if not (u and bfw.lesson_progress) then return "" end
  local ok, list, need = pcall(bfw.lesson_progress, u)
  if not ok or not list then return "" end
  if #list == 0 then
    return "\n\n<span color='" .. C_DIM .. "'>Пока ни к чему не присматривается: приёмы подсматривают у соседей другого рода войск (ход, простоянный рядом, — шаг; не больше 3 за бой).</span>"
  end
  local l = {}
  for i, x in ipairs(list) do
    if i > 4 then break end
    l[#l + 1] = "«" .. mk(x.name) .. "» — " .. x.p .. " из " .. x.need .. (x.p >= x.need and " ✓" or "")
  end
  local tail = list[1].p >= list[1].need and "Готово: приём предложат перенять при следующем повышении."
    or ("Перенять можно при повышении, когда наберётся " .. need .. ".")
  if not u.variables.bfw_skill2 and bfw.slot_free and not bfw.slot_free(u) then
    tail = tail .. " Сейчас все отличия заняты: новый приём не учится."
  end
  return "\n\n<b>Присматривается</b>\n" .. table.concat(l, "\n") .. "\n<span color='" .. C_DIM .. "'>" .. tail .. "</span>"
end

local slot_details_base
local function slot_details(s, items, u)
  local cap, text = slot_details_base(s, items, u)
  if s.key == "lesson" then text = text .. lesson_note(u) end
  return cap, text
end
bfw.slot_details = function(key, u)   -- tests: the details text of one «Боец» slot
  for _, sl in ipairs(DOLL_SLOTS) do if sl.key == key then return slot_details(sl, doll_items(u)[key] or {}, u) end end
end
function slot_details_base(s, items, u)
  if #items == 0 then
    return s.cap, "<span color='" .. C_DIM .. "'>Пусто.</span>\n\n" .. (s.key == "trophy" and bfw.pace_digits(SLOT_HELP.trophy) or SLOT_HELP[s.key] or "")
      .. ((SLOT_COUNTS[s.key] and bfw.slot_rule(s.key)) and "\n\nЗанимает отличие (◆)." or "")
  end
  local parts = {}
  local serv_head = false
  for _, it in ipairs(items) do
    if it.service and not serv_head then
      serv_head = true
      parts[#parts + 1] = "<span color='" .. C_DIM .. "'>Услуги</span>"
    end
    local p = "<b>" .. mk(it.name) .. "</b>" .. (it.count > 1 and (" ×" .. it.count) or "")
    if it.temp then p = p .. " <span color='" .. C_DIM .. "'>(" .. (it.temp == "scenario" and "до конца сражения" or "до конца хода") .. ")</span>" end
    if it.text ~= "" then p = p .. "\n" .. mk(it.text) end
    parts[#parts + 1] = p
  end
  local cap = s.cap
  if u and slot_counts(u, s.key) then
    cap = "◆ " .. cap
    parts[#parts + 1] = "<span color='" .. C_DIM .. "'>◆ Занимает отличие (" .. bfw.slots_used(u) .. " из " .. bfw.SLOTS .. ").</span>"
  end
  return cap, table.concat(parts, "\n\n")
end

-- ===================================================================
-- «Боец» window (UI redesign §4.3, mock_02/03): fixed size; header (◀ name ▶, ◆ chip, tabs, ✕); portrait column
-- (frame colour: bronze / veteran look cobalt / legend white gold, bars, traits); pages «Снаряжение» (grouped cards:
-- Отличия, Путь бойца, Лавка; empty slots collapse to chips) and «Характеристики» (resistance tiles, attack cards,
-- defence tiles); details panel with the action buttons. Two pages are two scroll panels (one invisible), never one
-- stacked_widget: no page sizes the other. No horizontal scrolling. The data is doll_items / doll_stats.
-- ===================================================================
local GROUP_DIST = { "relic", "trophy", "medal", "title", "scar", "lesson", "gift", "past" }
local GROUP_PATH = { "mastery", "past", "bond", "mark" }
local GROUP_SHOP = { "armor", "weapon", "potion", "artifact", "magic" }
local SLOT_BY = {}
for _, s in ipairs(DOLL_SLOTS) do SLOT_BY[s.key] = s end
local MAIN_TERRAIN = { ["Равнина"] = 1, ["Лес"] = 2, ["Холмы"] = 3, ["Деревня"] = 4 }

-- vq3 В13: the «Мастерство» card shows the latest named mastery (own icon in misc/bfw/ui/mastery/), not the first
local function cover_item(k, items)
  if k == "mastery" then
    for i = #items, 1, -1 do
      if tostring(items[i].icon or ""):find("misc/bfw/ui/mastery/", 1, true) then return items[i] end
    end
  end
  return items[1]
end
bfw.doll_cover = cover_item
local function slot_value(items, k)
  local it = cover_item(k, items)
  if not it then return nil end
  local n = 0
  for _, x in ipairs(items) do n = n + x.count end
  local G = bfw.gui
  local v = G.esc(G.cut(it.name, 26))
  if n > 1 then v = v .. (#items > 1 and ("  +" .. (n - 1)) or ("  ×" .. n)) end
  return v
end

-- the page model: what goes where (kept apart from the WML so tests can read it)
function bfw.doll_model(u, slots, stats)
  local m = { dist = {}, dist_free = {}, path = {}, path_free = {}, shop = {}, res = {}, atk = {}, ter = {}, ter_more = {},
    traits = {}, abil = {}, paths = {}, main = nil }
  local placed = {}
  for _, k in ipairs(GROUP_DIST) do
    if bfw.slot_rule(k) then
      placed[k] = true
      if #slots[k] > 0 then m.dist[#m.dist + 1] = k else m.dist_free[#m.dist_free + 1] = k end
    end
  end
  for _, k in ipairs(GROUP_PATH) do
    if not placed[k] then
      if #slots[k] > 0 then m.path[#m.path + 1] = k else m.path_free[#m.path_free + 1] = k end
    end
  end
  for _, k in ipairs(GROUP_SHOP) do if #slots[k] > 0 then m.shop[#m.shop + 1] = k end end
  for i, en in ipairs(stats) do
    en.i = i
    if en.res then m.res[#m.res + 1] = en
    elseif en.atk then m.atk[#m.atk + 1] = en
    elseif en.ter then
      if MAIN_TERRAIN[en.ter.name] then m.ter[#m.ter + 1] = en else m.ter_more[#m.ter_more + 1] = en end
    elseif en.trait then m.traits[#m.traits + 1] = en
    elseif en.abil then m.abil[#m.abil + 1] = en
    elseif en.main then m.main = en
    elseif en.line then m.paths[#m.paths + 1] = en end
  end
  table.sort(m.ter, function(a, b) return MAIN_TERRAIN[a.ter.name] < MAIN_TERRAIN[b.ter.name] end)
  return m
end

-- builds the dialog WML (compact: the smaller variant, tried when the full one does not fit)
function bfw.doll_wml(u, slots, stats, nav, compact)
  local G, T2 = bfw.gui, wml.tag
  local S, C = G.SIZES, G.C
  local m = bfw.doll_model(u, slots, stats)
  local function h2(text, note)
    local it = { { w = G.label(nil, text, "bfw_h2"), o = { border = "right", b = 12 } } }
    if note then it[#it + 1] = { w = G.label(nil, note, "bfw_note"), o = { grow = 1, align = "right" } } end
    return { w = G.hbox(it), o = { h = true, border = "top,bottom", b = 6 } }
  end
  -- cards two per row
  local function card_grid(cards)
    local rows = {}
    for i = 1, #cards, 2 do
      local r = { grow_factor = 0, G.column(cards[i], { h = true, grow = 1, b = 4 }) }
      r[#r + 1] = G.column(cards[i + 1] or G.spacer(), { h = true, grow = 1, b = 4 })
      rows[#rows + 1] = T2.row(r)
    end
    return { w = T2.grid(rows), o = { h = true } }
  end
  local function chip(id, text)
    return T2.toggle_panel { id = id, definition = "bfw_chip",
      G.hbox { { w = G.label(id .. "_t", text, "bfw_body"), o = { border = "left,right,top,bottom", b = 8 } } } }
  end
  local function chips(list, per)
    per = per or 4
    local rows = {}
    per = math.min(per, #list)
    for i = 1, #list, per do
      local r = {}
      -- gui2: every row of a grid has the same number of columns (spacers fill the last one)
      for j = i, i + per - 1 do r[#r + 1] = G.column(list[j] or G.spacer(), { b = 3 }) end
      rows[#rows + 1] = T2.row(r)
    end
    return { w = T2.grid(rows), o = { align = "left" } }
  end
  -- «Путь пробудился!» == «Путь пробудился»: markup, case and the closing !/…/. do not make two texts different
  local function plain(x)
    local t = tostring(x or ""):gsub("<[^>]*>", ""):gsub("&[%a#%d]+;", ""):gsub("^%s+", "")
    repeat
      local n = #t
      t = t:gsub("[%s!.:]+$", ""):gsub("…$", "")
    until #t == n
    return t
  end
  local function slot_card(k, mark)
    local s = SLOT_BY[k]
    local items = slots[k]
    local title = (mark and (G.col("gold", "◆") .. " ") or "") .. s.cap
    -- an item with its own card line (sub: the hidden-path sign) gets it on two lines; never a line equal to the title
    local single = #items == 1 and items[1].count == 1 and items[1].sub
    local sub = single and G.esc(G.cut(items[1].sub, 56)) or slot_value(items, k)
    if sub and plain(sub) == plain(s.cap) then sub = nil end
    local cov = cover_item(k, items)
    return G.card("slot_" .. k, G.hd(cov and cov.icon) or G.icon(k), title, sub,
      (k == "relic" or k == "trophy") and "bfw_card_gold" or "bfw_card", single and { wrap = true, cpl = 30 } or nil)
  end

  -- page 1: Снаряжение
  local p1 = {}
  local used = bfw.slots_used(u)
  p1[#p1 + 1] = h2("ОТЛИЧИЯ", "◆ " .. used .. " из " .. bfw.SLOTS .. " занято")
  if #m.dist > 0 then
    local cards = {}
    for _, k in ipairs(m.dist) do cards[#cards + 1] = slot_card(k, slot_counts(u, k)) end
    p1[#p1 + 1] = card_grid(cards)
  end
  if #m.dist_free > 0 then
    p1[#p1 + 1] = { w = G.label(nil, used >= bfw.SLOTS and "Места нет. Могли бы занять отличие:" or "Ещё могут занять отличие:", "bfw_note"), o = { border = "top", b = 6 } }
    local c = {}
    for _, k in ipairs(m.dist_free) do c[#c + 1] = chip("slot_" .. k, SLOT_BY[k].cap) end
    p1[#p1 + 1] = chips(c)
  end
  p1[#p1 + 1] = h2("ПУТЬ БОЙЦА")
  local cards = {}
  for _, k in ipairs(m.path) do cards[#cards + 1] = slot_card(k, false) end
  -- names already on a slot card of this page (the hidden-path sign «Путь пробудился!» in «Знаки»): a line card with
  -- the same title would only repeat it (phone report 12.2026: «Знаки / Путь пробудился!» + «Путь пробудился! / Путь
  -- пробудился!»)
  local shown = {}
  for _, grp in ipairs({ m.dist, m.path }) do
    for _, k in ipairs(grp) do for _, it in ipairs(slots[k]) do shown[plain(it.name)] = true end end
  end
  for _, en in ipairs(m.paths) do
    -- the line repeats the title («Задатки: A / B»): drop it, and give the rest two lines (no hover on a phone)
    local t = G.cut(en.title or "", 24)
    if not shown[plain(en.title)] then
      local line = G.cut(en.line or "", 200)
      if line:sub(1, #t + 1) == t .. ":" then line = line:sub(#t + 2):gsub("^%s+", "") end
      local sub = G.esc(G.cut(line, 56))
      if plain(line) == plain(en.title) or plain(line) == "" then sub = nil end   -- never title == subtitle
      cards[#cards + 1] = G.card("st_" .. en.i, G.icon(en.title == "Задатки" and "talents" or (en.title == "Легенда армии" and "legend" or "mark")), G.esc(t),
        sub, "bfw_card_cobalt", { wrap = true, cpl = 30 })
    end
  end
  if #cards > 0 then p1[#p1 + 1] = card_grid(cards) end
  if #m.path_free > 0 then
    p1[#p1 + 1] = { w = G.label(nil, "Пока нет:", "bfw_note"), o = { border = "top", b = 6 } }
    local c = {}
    for _, k in ipairs(m.path_free) do c[#c + 1] = chip("slot_" .. k, SLOT_BY[k].cap) end
    p1[#p1 + 1] = chips(c)
  end
  if #m.shop > 0 then
    p1[#p1 + 1] = h2("ЛАВКА")
    local sc = {}
    for _, k in ipairs(m.shop) do sc[#sc + 1] = slot_card(k, false) end
    p1[#p1 + 1] = card_grid(sc)
  end

  p1[#p1 + 1] = { w = G.spacer(1, 24) }

  -- page 2: Характеристики
  local p2 = {}
  p2[#p2 + 1] = h2("СОПРОТИВЛЯЕМОСТЬ", "зелёный — лучше обычного")
  local tiles = {}
  for _, en in ipairs(m.res) do
    local r = en.res
    local d = (r.diff and r.diff ~= 0) and ("  " .. G.col(r.diff > 0 and "up" or "down", signed(r.diff))) or ""
    tiles[#tiles + 1] = T2.toggle_panel { id = "st_" .. en.i, definition = "bfw_card", G.vbox {
      { w = G.label(nil, r.name, "bfw_note"), o = { border = "left,right,top", b = 6 } },
      { w = G.label(nil, "<b>" .. r.cur .. "%</b>" .. d, "bfw_body"), o = { border = "left,right,bottom", b = 6 } } } }
  end
  local rr = {}
  for i = 1, #tiles, 3 do
    local r = {}
    for j = i, i + 2 do r[#r + 1] = G.column(tiles[j] or G.spacer(), { h = true, grow = 1, b = 3 }) end
    rr[#rr + 1] = T2.row(r)
  end
  if #rr > 0 then p2[#p2 + 1] = { w = T2.grid(rr), o = { h = true } } end
  p2[#p2 + 1] = h2("АТАКИ")
  if #m.atk == 0 then p2[#p2 + 1] = G.label(nil, "нет атак", "bfw_note") end
  for _, en in ipairs(m.atk) do
    local a = en.atk
    local title = "<b>" .. G.mk(a.name) .. "</b>  " .. a.dmg .. "×" .. a.num .. " " .. a.type .. ", " .. a.range
      .. bfw.atk_diff_markup(a, function(k, t) return G.col(k, t) end)
    local sub = #a.specials > 0 and G.col("teal", G.mk(table.concat(a.specials, " · "))) or nil
    p2[#p2 + 1] = { w = G.card("st_" .. en.i, a.icon ~= "" and a.icon or nil, title, sub, "bfw_card"), o = { h = true, b = 3 } }
  end
  p2[#p2 + 1] = h2("ЗАЩИТА · ЦЕНА ХОДА")
  local function ter_tile(en)
    local t = en.ter
    local d = (t.ddef and t.ddef ~= 0) and (" " .. G.col(t.ddef > 0 and "up" or "down", signed(t.ddef))) or ""
    return T2.toggle_panel { id = "st_" .. en.i, definition = "bfw_card", G.hbox {
      { w = G.label(nil, t.name, "bfw_body"), o = { grow = 1, align = "left", border = "left,top,bottom", b = 8 } },
      { w = G.label(nil, "<b>" .. t.def .. "%</b>" .. d, "bfw_body"), o = { border = "left,right", b = 8 } },
      { w = G.label(nil, t.mv >= 99 and "—" or ("ход " .. t.mv), "bfw_note"), o = { border = "right", b = 8 } } } }
  end
  local function ter_grid(list)
    local rows = {}
    for i = 1, #list, 2 do
      rows[#rows + 1] = T2.row { G.column(ter_tile(list[i]), { h = true, grow = 1, b = 3 }),
        G.column(list[i + 1] and ter_tile(list[i + 1]) or G.spacer(), { h = true, grow = 1, b = 3 }) }
    end
    return T2.grid(rows)
  end
  if #m.ter > 0 then p2[#p2 + 1] = { w = ter_grid(m.ter), o = { h = true } } end
  if #m.ter_more > 0 then
    p2[#p2 + 1] = { w = G.btn("ter_more", "Все местности ▾", "bfw_big"), o = { align = "left", b = 3 } }
    p2[#p2 + 1] = { w = T2.panel { id = "ter_more_box", definition = "default", ter_grid(m.ter_more) }, o = { h = true } }
  end
  if #m.abil > 0 then
    p2[#p2 + 1] = h2("СПОСОБНОСТИ")
    local c = {}
    for _, en in ipairs(m.abil) do c[#c + 1] = chip("st_" .. en.i, G.mk(G.cut(en.abil, 28))) end
    p2[#p2 + 1] = chips(c, 3)
  end
  p2[#p2 + 1] = { w = G.spacer(1, 24) }

  -- left column: portrait in its frame, bars, traits
  local portrait = tostring(u.portrait or "")
  if portrait == "" then portrait = tostring(u.__cfg.image or "units/unknown-unit.png") .. "~TC(1,magenta)" end
  local frame = u.variables.bfw_legend and "bfw_frame_legend" or ((u.variation and BFW_VET_ID and u.variation == BFW_VET_ID) and "bfw_frame_vet" or "bfw_frame")
  local b = base_unit(u)
  local bhp = b and b.max_hitpoints
  local xpmax = (u.max_experience and u.max_experience > 0) and u.max_experience or 1
  local function barrow(cap, pct, color, val)
    return T2.row { G.column(G.label(nil, cap, "bfw_note"), { border = "right", b = 6 }), G.column(G.bar(pct, color), { b = 2 }),
      G.column(G.label(nil, val, "bfw_body"), { border = "left", b = 6 }) }
  end
  local hpd = (bhp and u.max_hitpoints ~= bhp) and (" " .. G.col(u.max_hitpoints > bhp and "up" or "down", signed(u.max_hitpoints - bhp))) or ""
  local bars = T2.grid {
    barrow("ЗД", 100 * u.hitpoints / math.max(1, u.max_hitpoints), G.P.hp, u.hitpoints .. "/" .. u.max_hitpoints .. hpd),
    barrow("ОП", 100 * u.experience / xpmax, G.P.xp, u.experience .. "/" .. (u.max_experience or 0)),
    barrow("ЧХ", 100 * u.moves / math.max(1, u.max_moves), G.P.mp, u.moves .. "/" .. u.max_moves) }
  local left = { { w = G.panel(frame, G.hbox { { w = G.image("doll_portrait", portrait, compact and "bfw_hero" or "bfw_portrait"), o = { b = 6 } } }), o = { align = "center", b = 4 } },
    { w = bars, o = { b = 4 } } }
  if #m.traits > 0 then
    left[#left + 1] = { w = G.label(nil, "Особенности", "bfw_note"), o = { border = "left,top", b = 4 } }
    local c = {}
    for _, en in ipairs(m.traits) do c[#c + 1] = chip("st_" .. en.i, G.mk(G.cut(en.trait, 16))) end
    left[#left + 1] = chips(c, 2)
  end

  -- header
  local ut = wesnoth.unit_types[u.type]
  local tname = bfw.class_name(u)
  local kills = tonumber(u.variables.bfw_kills) or 0
  local sub = G.mk(tname) .. " · ур. " .. u.level .. (kills > 0 and (" · побед " .. kills) or "") .. (u.valid == "recall" and " · в запасе" or "")
  local head = { }
  if nav then head[#head + 1] = { w = G.btn("doll_prev", "◀", "bfw_square"), o = { b = 4 } } end
  head[#head + 1] = { w = G.vbox { G.label("doll_head", "<b>" .. G.esc(uname(u)) .. "</b>", "bfw_h1"), G.label("doll_sub", sub, "bfw_note") }, o = { border = "left,right", b = 8 } }
  head[#head + 1] = { w = T2.toggle_panel { id = "doll_slots", definition = "bfw_chip", G.hbox { { w = G.label("doll_slots_t",
    G.col("gold", "◆ отличия " .. used .. "/" .. bfw.SLOTS), "bfw_body"), o = { border = "left,right,top,bottom", b = 8 } } } }, o = { b = 4 } }
  if nav then head[#head + 1] = { w = G.btn("doll_next", "▶", "bfw_square"), o = { b = 4 } } end
  head[#head + 1] = { w = G.spacer(), o = { grow = 1, h = true } }
  local function tabbtn(id, text)
    -- 64 px high (a toggle_panel is as high as its content: the spacer sets it)
    return T2.toggle_panel { id = id, definition = "bfw_tab", G.hbox { { w = G.spacer(1, S.btn) },
      { w = G.label(id .. "_t", text, "bfw_title"), o = { border = "left,right", b = 18, align = "center" } } } }
  end
  head[#head + 1] = { w = tabbtn("tab_gear", "Снаряжение"), o = { b = 4 } }
  head[#head + 1] = { w = tabbtn("tab_stats", "Характеристики"), o = { b = 4 } }
  head[#head + 1] = { w = T2.button { id = "doll_close", definition = "bfw_square", label = "✕", return_value = -1 }, o = { b = 4 } }

  -- details panel (text updated in place, no relayout; buttons only switch visible <-> hidden)
  local dw = compact and 320 or S.details_w
  local details = G.panel("bfw_box", G.vbox {
    { w = G.label("det_title", "<b>Нажмите на карточку</b>,\nчтобы увидеть подробности", "bfw_h2", { wrap = true, cpl = 26 }), o = { h = true, b = 8 } },
    { w = T2.scroll_label { id = "det_text", definition = "default", use_markup = true, wrap = true,
        vertical_scrollbar_mode = "auto", horizontal_scrollbar_mode = "never", label = " " }, o = { h = true, v = true, b = 8 }, rgrow = 1 },
    { w = G.btn("det_action", "Передать реликвию", "bfw_primary"), o = { h = true, b = 6 } },
    { w = G.btn("det_medal", "Наградить орденом · 5 славы", "bfw_big"), o = { h = true, b = 6 } },
    { w = G.spacer(dw - 16, 1), o = { b = 0 } } })

  -- the two pages: layers of one stacked_widget in a fixed-size window (gui2 shares extra height by grow factor even
  -- with invisible rows, so two rows with visibility switching would halve the page): every layer gets the whole
  -- middle column, and each page scrolls by itself
  local function layer(w) return T2.layer { T2.row { grow_factor = 1, G.column(w, { h = true, v = true, grow = 1 }) } } end
  local pages = T2.stacked_widget { id = "doll_pages", definition = "default",
    layer(G.scroll("doll_scroll", G.vbox(p1))), layer(G.scroll("stats_scroll", G.vbox(p2))) }
  local body = T2.grid { T2.row { grow_factor = 1,
    G.column(G.vbox(left), { valign = "top", border = "right", b = 8 }),
    G.column(pages, { h = true, v = true, grow = 1, border = "left,right", b = 4 }),
    -- fixed width (size_lock, height from the row): its text never widens it, so paging ◀ ▶ keeps every column in place
    G.column(G.lock(dw, 0, details), { v = true, border = "left", b = 8 }) } }
  return G.window(T2.grid {
    T2.row { G.column(G.hbox(head), { h = true, border = "all", b = 6 }) },
    T2.row { grow_factor = 1, G.column(body, { h = true, v = true, border = "left,right,bottom", b = 8 }) } })
end

-- preshow: taps fill the details panel in place; tabs switch the two page panels
function bfw.doll_preshow(dialog, u, slots, stats, result, ctx)
  local G = bfw.gui
  local panels = {}
  local function select_only(id)
    for _, q in ipairs(panels) do if q ~= id then pcall(function() dialog[q].selected = false end) end end
    pcall(function() dialog[id].selected = true end)
  end
  local function show(title, text, action, medal)
    dialog.det_title.marked_up_text = "<b>" .. G.mk(title) .. "</b>"
    dialog.det_text.marked_up_text = text
    dialog.det_action.visible = action and true or false
    dialog.det_medal.visible = medal and true or false
    result.shown = { title = title, text = text, action = action and true or false, medal = medal and true or false }
  end
  local can_medal = bfw.medal_ok and u.valid == "map" and bfw.medal_ok(u)
  -- vq2 Ч3: the detail picked on each tab comes back when the player returns to that tab
  local handlers, last = {}, {}
  local function on_tile(id, page, f)
    handlers[id] = f
    G.on(ctx, id, function() last[page] = id f() end)
  end
  for _, s in ipairs(DOLL_SLOTS) do
    local id = "slot_" .. s.key
    if ctx.kind[id] then
      panels[#panels + 1] = id
      on_tile(id, 1, function()
        select_only(id)
        local title, text = slot_details(s, slots[s.key], u)
        local can_pass = s.key == "relic" and u.variables.bfw_has_relic and u.valid == "map" and not outsider(u)
          and u.side == wesnoth.current.side
        show(title, text, can_pass, s.key == "medal" and can_medal)
      end)
    end
  end
  for i, en in ipairs(stats) do
    local id = "st_" .. i
    if not en.head and ctx.kind[id] then
      panels[#panels + 1] = id
      on_tile(id, 2, function()
        select_only(id)
        show(en.title or "", en.text or "", false)
      end)
    end
  end
  local main
  for _, en in ipairs(stats) do if en.main then main = en end end
  panels[#panels + 1] = "doll_slots"
  on_tile("doll_slots", 1, function()
    select_only("doll_slots")
    show(main and main.title or "Отличия", main and main.text or "", false, can_medal)
  end)
  G.on(ctx, "det_action", function() result.act = "relic_pass" G.close(ctx) end)
  G.on(ctx, "det_medal", function() result.act = "medal" G.close(ctx) end)
  if result.nav then
    G.on(ctx, "doll_prev", function() result.act = "prev" G.close(ctx) end)
    G.on(ctx, "doll_next", function() result.act = "next" G.close(ctx) end)
  end
  if ctx.kind.ter_more then
    local open = false
    dialog.ter_more_box.visible = false
    G.on(ctx, "ter_more", function()
      open = not open
      dialog.ter_more_box.visible = open
      dialog.ter_more.label = open and "Свернуть ▴" or "Все местности ▾"
    end)
  end
  local function tab(i)
    local same = result.tab == i
    result.tab = i
    dialog.doll_pages.selected_index = i
    dialog.tab_gear.selected = i == 1
    dialog.tab_stats.selected = i == 2
    if same and last[i] then return end   -- a tap on the open tab keeps its detail
    if last[i] and handlers[last[i]] then handlers[last[i]]() return end
    for _, q in ipairs(panels) do pcall(function() dialog[q].selected = false end) end
    show(i == 1 and "Снаряжение" or "Характеристики",
      i == 1 and "Нажмите на карточку или на название ячейки, чтобы увидеть, что она даёт и как её получить. ◆ — занимает отличие."
        or "Нажмите на плитку, атаку или местность: справа видно, откуда цифра. Зелёным — лучше, чем у обычного бойца этого типа, красным — хуже.", false)
  end
  G.on(ctx, "tab_gear", function() tab(1) end)
  G.on(ctx, "tab_stats", function() tab(2) end)
  tab(result.start_tab or 1)
end

-- old message-based view: used only if the gui2 dialog cannot be shown
local function gear_fallback(u, slots, stats)
  local items = {}
  for _, s in ipairs(DOLL_SLOTS) do
    for _, it in ipairs(slots[s.key]) do items[#items + 1] = { icon = it.icon or s.empty, name = it.name, text = it.text } end
  end
  local lines = {}
  for _, en in ipairs(stats) do
    lines[#lines + 1] = en.head and ("\n<b>" .. en.head .. "</b>") or en.line
  end
  local head = esc(uname(u))
  while true do
    local opts = { { image = "icons/book.png", label = "Характеристики" } }
    for _, it in ipairs(items) do opts[#opts + 1] = { image = it.icon, label = mk(it.name) } end
    opts[#opts + 1] = { label = "Закрыть" }
    local i = gui.get_user_choice({ speaker = "narrator", image = u.__cfg.image or "wesnoth-icon.png", caption = head,
      message = "Нажмите на строку, чтобы прочитать подробности." }, opts)
    if i == 1 then
      wesnoth.wml_actions.message { speaker = "narrator", image = u.__cfg.image or "wesnoth-icon.png", caption = head,
        message = table.concat(lines, "\n") }
    else
      local it = items[i - 1]
      if not it then return end
      wesnoth.wml_actions.message { speaker = "narrator", image = popup_image(it.icon), caption = mk(it.name), message = mk(it.text) }
    end
  end
end

-- the fighters ◀ ▶ walk through: side 1 on the map (reading order), then the recall list
function bfw.gear_roster(u)
  local map, rec = {}, {}
  for _, x in ipairs(wesnoth.units.find_on_map { side = u.side }) do map[#map + 1] = x end
  for _, x in ipairs(wesnoth.units.find_on_recall { side = u.side }) do rec[#rec + 1] = x end
  table.sort(map, function(a, b) if a.y ~= b.y then return a.y < b.y end return a.x < b.x end)
  table.sort(rec, function(a, b) if a.level ~= b.level then return a.level > b.level end return tostring(a.id) < tostring(b.id) end)
  for _, x in ipairs(rec) do map[#map + 1] = x end
  return map
end

function bfw.gear()
  undoable()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  -- the dialog is local to the player; only its outcome (action + fighter id) is synced (replay/undo safe)
  local res = wesnoth.sync.evaluate_single(function()
    local roster = bfw.gear_roster(u)
    local idx = 1
    for i, x in ipairs(roster) do if x.id == u.id then idx = i break end end
    if not roster[idx] or roster[idx].id ~= u.id then roster, idx = { u }, 1 end
    local nav = #roster > 1
    local tab = 1
    for _ = 1, 500 do
      local cur = roster[idx]
      local slots = doll_items(cur)
      local stats = doll_stats(cur)
      local result = { nav = nav, start_tab = tab }
      local ok, err = false, "bfw.gui missing"
      -- the full window, then the compact one (smaller portrait and details) if the screen is too small
      for _, compact in ipairs({ false, true }) do
        if bfw.gui then
          ok, err = bfw.gui.show(bfw.doll_wml(cur, slots, stats, nav, compact),
            function(dialog, ctx) bfw.doll_preshow(dialog, cur, slots, stats, result, ctx) end)
        end
        if ok then break end
      end
      if not ok then
        if bfw.gui then bfw.gui.failed("Боец", err) else pcall(wesnoth.log, "error", "BforW «Боец» dialog: " .. tostring(err), true) end
        return { act = "fallback" }
      end
      tab = result.tab or tab
      if result.act == "prev" then idx = (idx - 2) % #roster + 1
      elseif result.act == "next" then idx = idx % #roster + 1
      else return { act = result.act or "none", id = cur.id } end
    end
    return { act = "none" }
  end)
  local act = res and res.act
  if act == "relic_pass" then
    local who = res.id and wesnoth.units.find_on_map { id = res.id }[1]
    if not who then undoable() return end
    no_undo()
    bfw.relic_pass(who)
  elseif act == "medal" then
    local who = res.id and wesnoth.units.find_on_map { id = res.id }[1]
    if not who or not bfw.medal_ok(who) then undoable() return end
    if bfw.medal(who) then
      no_undo()
      local used = wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
      wml.variables.bfw_council_used_scn = wesnoth.scenario.id
      wml.variables.bfw_council_used = used .. ",medal"
    else
      undoable()
    end
  elseif act == "fallback" then
    gear_fallback(u, doll_items(u), doll_stats(u))
  end
end

local _ae = bfw.on_attack_end
function bfw.on_attack_end()
  local c = wesnoth.current.event_context
  _ae()
  if c.x1 then bfw.mark_gear(wesnoth.units.get(c.x1, c.y1)) end
  if c.x2 then bfw.mark_gear(wesnoth.units.get(c.x2, c.y2)) end
end

local _pm2 = bfw.prestart_marks
function bfw.prestart_marks()
  _pm2()
  if player_side(1) then for _, u in ipairs(side1_units()) do rescap(u) end end
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do bfw.mark_gear(u, true) end
  for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do bfw.mark_gear(u, true) end
end

local _up2 = bfw.on_unit_placed
function bfw.on_unit_placed()
  _up2()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and u.side == 1 then
    rescap(u)
    bfw.mark_gear(u)
  end
end
end   -- scope: «Боец»: one per-unit dialog (long press → «Боец»), for every

-- ===================================================================
-- Target mark: a hunter's-mark weapon that hits in its own turn marks the
-- target until the end of the turn; the target's enemies get +10% to hit it
-- ===================================================================
local clear_marks   -- used after the scope below
do   -- scope: Target mark: a hunter's-mark weapon that hits in its own tur (keeps the main chunk under Lua's 200-locals limit)
function clear_marks()
  local s = wml.variables.bfw_marked
  if not s or s == "" then return end
  wml.variables.bfw_marked = nil
  for id in tostring(s):gmatch("[^,]+") do
    local e = wesnoth.units.find_on_map { id = id }[1]
    if e and has_object(e, "bfw_marked") then wesnoth.units.remove_modifications(e, { id = "bfw_marked" }) end
  end
end

local _ae3 = bfw.on_attack_end
function bfw.on_attack_end()
  local c = wesnoth.current.event_context
  local pre_d, pds = wml.variables.bfw_pre_d, wml.variables.bfw_pre_ds
  _ae3()
  local a = c.x1 and wesnoth.units.get(c.x1, c.y1)
  local d = c.x2 and wesnoth.units.get(c.x2, c.y2)
  if not (a and d and pre_d) or d.side ~= pds or d.hitpoints >= pre_d then return end
  if a.side ~= wesnoth.current.side or not player_side(a.side) or not wesnoth.sides.is_enemy(a.side, d.side) then return end
  if not weapon_has_special(wml.get_child(c, "weapon"), "bfw_hunter_mark") or has_object(d, "bfw_marked") then return end
  sfx("bfw/mark.ogg")
  wesnoth.units.add_modification(d, "object", { id = "bfw_marked", duration = "turn", silent = true, take_only_once = false,
    T.effect { apply_to = "new_ability", T.abilities { T.chance_to_hit { id = "bfw_aim", unique_id = "bfw_marked", name = "метка цели", female_name = "метка цели",
      description = "Этот боец помечен: до конца хода враги попадают по нему на 10% чаще (только пока шанс попасть ниже 80%). " .. AIM_NOTE,
      add = 10, affect_self = false, affect_allies = false, affect_enemies = true,
      T.filter_base_value { less_than = 80 },
      T.affect_adjacent {}, T.filter_opponent { id = d.id } } } },
    T.effect { apply_to = "overlay", add = "misc/bfw/ov/mark.png" } })
  local prev = wml.variables.bfw_marked
  wml.variables.bfw_marked = (prev and prev ~= "" and (prev .. ",") or "") .. d.id
  label(d, "метка", "#ff6060")
  hint_once("bfw_hint_mark", a)
end
end   -- scope: Target mark: a hunter's-mark weapon that hits in its own tur

-- ===================================================================
-- Rival boasters and paired banter (floating lines, rate-limited)
-- ===================================================================
local rivals_end   -- used after the scope below
do   -- scope: Rival boasters and paired banter (floating lines, rate-limit (keeps the main chunk under Lua's 200-locals limit)
local function speak(u, line)
  wesnoth.interface.float_label(u.x, u.y, "<span color='#ffffff'><i>«" .. line .. "»</i></span>")
end

local function rivals_start()
  local r = wml.variables.bfw_rival
  if r and r.scn == wesnoth.scenario.id then return end
  local bs = {}
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if u.variables.bfw_pers == "boastful" then bs[#bs + 1] = u end
  end
  for i = 1, #bs do
    for j = i + 1, #bs do
      local a, b = bs[i], bs[j]
      if wesnoth.map.distance_between(a.x, a.y, b.x, b.y) == 1 then
        wml.variables.bfw_rival = { scn = wesnoth.scenario.id, a = a.id, b = b.id, an = uname(a), bn = uname(b), ka = 0, kb = 0 }
        speak(a, "Спорим, сегодня я уложу больше?")
        speak(b, "Считай вслух — и проиграешь!")
        hint_once("bfw_hint_rivals", a)
        return
      end
    end
  end
end

local _pk = bfw.pers_kill
function bfw.pers_kill(k)
  _pk(k)
  local r = wml.variables.bfw_rival
  if not r or r.scn ~= wesnoth.scenario.id then return end
  if k.id == r.a then r.ka = (r.ka or 0) + 1
  elseif k.id == r.b then r.kb = (r.kb or 0) + 1
  else return end
  wml.variables.bfw_rival = r
end

function rivals_end()
  local r = wml.variables.bfw_rival
  wml.variables.bfw_rival = nil
  if not r or r.scn ~= wesnoth.scenario.id then return end
  local ka, kb = r.ka or 0, r.kb or 0
  if ka == kb then
    bfw.chron(esc(r.an) .. " и " .. esc(r.bn) .. " поспорили, кто сразит больше врагов, — и сошлись вничью (" .. ka .. ":" .. kb .. ").")
    return
  end
  local wid, wn, ln = r.a, r.an, r.bn
  if kb > ka then wid, wn, ln = r.b, r.bn, r.an end
  local w = wesnoth.units.find_on_map { id = wid }[1]
  if w then
    w.experience = math.max(w.experience, math.min(w.max_experience - 1, w.experience + math.floor(w.max_experience * 0.2)))   -- bugfix: never lowers XP
    speak(w, "Ну? Кто теперь главный герой?")
  end
  bfw.chron(esc(wn) .. " выигрывает спор у бойца по имени " .. esc(ln) .. " (" .. math.max(ka, kb) .. ":" .. math.min(ka, kb) .. ") и получает опыт.")
end

local BANTER = {
  ["brave|cautious"] = { { "Вперёд! Чего ждём?", "Пока ты не остынешь." }, { "Боишься?", "Берегу тебя, дурака." } },
  ["boastful|cheerful"] = { { "Видал, как я их?", "Видал. Половину — дважды." }, { "Обо мне сложат песню!", "Сложим. Смешную." } },
  ["superstitious|cheerful"] = { { "Ворон слева — к беде.", "А справа — к обеду!" } },
  ["vengeful|cautious"] = { { "Они заплатят.", "Заплатят. Только без глупостей." } },
  ["brave|boastful"] = { { "Кто первый до их строя?", "Конечно я. Как всегда." } },
  ["vengeful|brave"] = { { "Ни шагу назад.", "Ни шагу. Только вперёд." } },
  ["superstitious|cautious"] = { { "Нехорошее место.", "Согласен. Смотри под ноги." } },
  any = { { "Дойдём?", "Дойдём. Куда денемся." }, { "Держись рядом.", "Как всегда." }, { "Устал?", "После боя отдохну." } },
}

local function banter()
  local t = wesnoth.current.turn
  if t < 2 then return end
  local b = wml.variables.bfw_banter or {}
  if b.scn ~= wesnoth.scenario.id then b = { scn = wesnoth.scenario.id, n = 0, turn = -10 } end
  if (b.n or 0) >= 2 or t - (b.turn or -10) < 3 then return end
  local h = roll_hash(wesnoth.scenario.id .. ":banter:" .. t)
  if h % 100 >= 30 then return end
  local ps = {}
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if PERS_BY_ID[u.variables.bfw_pers or ""] then ps[#ps + 1] = u end
  end
  for i = 1, #ps do
    for j = i + 1, #ps do
      local a, c = ps[i], ps[j]
      if wesnoth.map.distance_between(a.x, a.y, c.x, c.y) == 1 then
        local pa, pc = a.variables.bfw_pers, c.variables.bfw_pers
        local lines = BANTER[pa .. "|" .. pc]
        if not lines and BANTER[pc .. "|" .. pa] then lines = BANTER[pc .. "|" .. pa] a, c = c, a end
        lines = lines or BANTER.any
        local l = lines[(h // 100) % #lines + 1]
        speak(a, l[1])
        speak(c, l[2])
        b.n, b.turn = (b.n or 0) + 1, t
        wml.variables.bfw_banter = b
        return
      end
    end
  end
end

local _str2 = bfw.side_turn_reset
function bfw.side_turn_reset()
  clear_marks()
  _str2()
  if wesnoth.current.side == 1 and player_side(1) then
    -- keeps the bfw_gear marks up to date for items gained before an update / in old saves
    for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do bfw.mark_gear(u, true) end
    if not no_battle() then
      rivals_start()
      banter()
    end
  end
end

-- prestart: oaths of long-standing battle brothers
local _pm3 = bfw.prestart_marks
function bfw.prestart_marks()
  _pm3()
  if player_side(1) and not no_battle() then bfw.oaths() end
end
end   -- scope: Rival boasters and paired banter (floating lines, rate-limit

-- ===================================================================
-- "Сага отряда": campaign summary (final victory and Штаб)
-- ===================================================================
do   -- scope: "Сага отряда": campaign summary (final victory and Штаб) (keeps the main chunk under Lua's 200-locals limit)
local function short_list(list, max)
  if #list == 0 then return "—" end
  local out = {}
  for i = 1, math.min(max, #list) do out[i] = list[i] end
  local s = table.concat(out, ", ")
  if #list > max then s = s .. " и ещё " .. (#list - max) end
  return s
end

-- last: the final battle's chronicle page { title, text } (bfw.on_victory), shown at the top of the final saga
function bfw.saga(final, last)
  sfx("bfw/saga.ogg")
  wesnoth.wml_actions.message { speaker = "narrator", image = "items/book5.png", caption = "Сага отряда", message = bfw.saga_text(final, last) }
end
function bfw.saga_text(final, last)
  local top, tk, bond, bsince
  local scars, relics = {}, {}
  for _, u in ipairs(side1_units()) do
    local v = u.variables
    if not outsider(u) then
      local k = v.bfw_kills or 0
      if k > 0 and (not tk or k > tk) then top, tk = u, k end
      if v.bfw_scar then scars[#scars + 1] = esc(uname(u)) end
      if v.bfw_relic then
        local r = bfw.relic_def(v.bfw_relic)
        relics[#relics + 1] = esc(uname(u)) .. " (" .. esc(r and r.name or "?") .. ")"
      end
      if v.bfw_bond and v.bfw_bond_since then
        local p = find_any(v.bfw_bond)
        if p and u.id < p.id and (not bsince or v.bfw_bond_since < bsince) then bond, bsince = { u, p }, v.bfw_bond_since end
      end
    end
  end
  local n = wml.variables.bfw_scn_count or 0
  local docs = 0
  for _, nd in ipairs(NODES) do if has_node(nd.id) then docs = docs + 1 end end
  local fallen = wml.variables.bfw_fallen_names
  local lines = {
    "Битв: " .. n .. " · славы: " .. (wml.variables.bfw_glory_total or 0) .. " · доктрин: " .. docs,
    "",
    "<b>Лучший боец</b>: " .. (top and (esc(uname(top)) .. ", побед: " .. tk) or "—"),
    "<b>Крепчайшее братство</b>: " .. (bond and (esc(uname(bond[1])) .. " и " .. esc(uname(bond[2]))
      .. (bond[1].variables.bfw_oath and " (клятва)" or "") .. ", боёв вместе: "
      .. math.max(1, tonumber(bond[1].variables.bfw_bond_n) or (n - bsince + 1))) or "—"),
    "<b>Шрамы</b>: " .. short_list(scars, 5),
    "<b>Реликвии</b>: " .. short_list(relics, 4),
    "<b>Павшие ветераны</b>: " .. ((fallen and fallen ~= "") and esc(fallen)
      or ((wml.variables.bfw_fallen or 0) > 0 and tostring(wml.variables.bfw_fallen) or "—")),
  }
  if bfw.asc_saga then   -- lua/bfw_legend.lua: the army's legends come first
    local ok, l = pcall(bfw.asc_saga)
    if ok and l then table.insert(lines, 3, l) end
  end
  if final then
    if last then table.insert(lines, 1, "<b>Последний бой: " .. last.title .. "</b>\n" .. last.text .. "\n") end
    table.insert(lines, 1, "<i>Поход окончен. Вот что о нём запомнят.</i>\n")
  end
  return table.concat(lines, "\n")
end

-- victory: duel reward, boasters' bet, then the usual laurels/chronicle; the saga after the last battle
local _vic2 = bfw.on_victory
function bfw.on_victory()
  if player_side(1) and wml.variables.bfw_scn_fought then
    -- the duel (patch r6): the full reward is paid at the kill (bfw.duel_death); a rival who lived
    -- to see the victory leaves the challenger a little experience
    local d = wml.variables.bfw_duel
    if d and d.scn == wesnoth.scenario.id and not d.done then
      local u = wesnoth.units.find_on_map { id = d.id, side = 1 }[1]
      if u then
        u.experience = math.max(u.experience, math.min(u.max_experience - 1, u.experience + math.floor(u.max_experience / 6)))   -- bugfix: never lowers XP
        bfw.chron("Поединок так и не состоялся: соперник уцелел. " .. bfw_uname(u) .. " получает немного опыта.")
      end
    end
    rivals_end()
  end
  wml.variables.bfw_duel = nil
  local last = bfw.is_last_battle() and player_side(1) and not wml.variables.bfw_saga_done
  -- one window at the end of the campaign: the saga, with the last battle's chronicle in it
  bfw.chron_hold, bfw.chron_held = last or nil, nil
  local okv, err = pcall(_vic2)
  local held = bfw.chron_held
  bfw.chron_hold, bfw.chron_held = nil, nil
  if last and (wml.variables.bfw_scn_count or 0) >= 2 then
    wml.variables.bfw_saga_done = true
    bfw.saga(true, held)
  elseif held then
    wesnoth.wml_actions.message { speaker = "narrator", image = "items/book3.png", caption = "Летопись: " .. held.title, message = held.text }
  end
  if not okv then error(err, 0) end
end
end   -- scope: "Сага отряда": campaign summary (final victory and Штаб)

-- ===================================================================
-- "Штаб": the old [message] path (bfw.hq_fallback, used only if the Штаб window cannot be shown; lua/bfw_hq.lua),
-- the help pages are in lua/bfw_ui.lua
-- ===================================================================
-- «Испытание» for the Штаб tab: the numbers, read-only
function bfw.challenge_view()
  local now = threat_now()
  local next_t, gt, n3, dial = threat_base()
  if bfw.threat_preview then
    local ok, v = pcall(bfw.threat_preview, next_t)
    if ok and tonumber(v) then next_t = math.min(next_t, tonumber(v)) end
  end
  local half = wml.variables.bfw_threat_half and wml.variables.bfw_threat_scn == wesnoth.scenario.id
  return { now = now, max = THREAT_MAX, next_t = next_t, gt = gt, n3 = n3, dial = dial, half = half and true or false,
    lines = threat_lines(now), div = bfw.THREAT_DIV }
end
-- the player's dial (synced: the Штаб returns it); true if it changed
function bfw.challenge_set(want)
  want = tonumber(want)
  if want ~= -2 and want ~= 0 and want ~= 2 then return false end
  local _, _, _, dial = threat_base()
  if want == dial then return false end
  wml.variables.bfw_threat_dial = want
  bfw.chron("Армия выбирает испытание: " .. (want < 0 and "легче" or (want > 0 and "тяжелее" or "обычное")) .. " (со следующего боя).")
  return true
end

-- «Испытание»: what the enemy's strength does, and the player's dial (−2 / 0 / +2, from the next battle)
function bfw.challenge()
  while true do
    local now = threat_now()
    local next_t, gt, n3, dial = threat_base()
    -- campaign layers (bfw_tdg.lua) may cap the tier further
    if bfw.threat_preview then
      local ok, v = pcall(bfw.threat_preview, next_t)
      if ok and tonumber(v) then next_t = math.min(next_t, tonumber(v)) end
    end
    local half = wml.variables.bfw_threat_half and wml.variables.bfw_threat_scn == wesnoth.scenario.id
    local msg = "<b>Сила врага в этом бою: " .. now .. " из " .. THREAT_MAX .. "</b>" .. (half and " (бой на выживание — вдвое ниже)" or "") .. "\n"
      .. threat_lines(now) .. "\n\n"
      .. "Из чего складывается: слава побед и лавров " .. gt .. " (каждые " .. bfw.THREAT_DIV .. " — +1, не больше +5), бойцов 3-го уровня и выше " .. n3
      .. " (каждые четверо — +1, не больше +1; герои и лидер не в счёт), испытание " .. (dial > 0 and "+" or "") .. dial .. ".\n"
      .. "Со следующего боя: " .. next_t .. ".\n\n"
      .. "Испытание меняет силу врага на 2 в любую сторону. Выбор вступит в силу со следующего боя."
    local marks = { [-2] = "", [0] = "", [2] = "" }
    marks[dial] = "✓ "
    local i = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = "Испытание", message = msg },
      { { label = marks[-2] .. "Легче (−2)" }, { label = marks[0] .. "Обычно (0)" }, { label = marks[2] .. "Тяжелее (+2)" }, { label = "Назад" } })
    local want = ({ -2, 0, 2 })[i]
    if not want then return false end
    if want ~= dial then
      wml.variables.bfw_threat_dial = want
      bfw.chron("Армия выбирает испытание: " .. (want < 0 and "легче" or (want > 0 and "тяжелее" or "обычное")) .. " (со следующего боя).")
      return true
    end
  end
end

-- unread help topics (bfw.hint_note): ids in bfw_hint_unread that the help still lists
function bfw.help_unread()
  local n = 0
  for id in tostring(wml.variables.bfw_hint_unread or ""):gmatch("[^,]+") do
    if HINT_BY[id] and wml.variables[id] then n = n + 1 end
  end
  return n
end

function bfw.hq_fallback()
  local changed = false
  while true do
    local tier = threat_now()
    local unread = bfw.help_unread()
    local errs = tonumber(wml.variables.bfw_err_n) or 0
    local opts = {
      { image = "misc/flag-red.png~SCALE_INTO(40,40)", label = "Военный совет", act = "council" },
      { image = "items/book3.png~SCALE_INTO(40,40)", label = "Летопись и сага", act = "chronicle" },
      { image = "items/book1.png~SCALE_INTO(40,40)", label = "Справка" .. (unread > 0 and (" · ● " .. unread .. " " .. (unread == 1 and "новая" or (unread < 5 and "новые" or "новых"))) or ""), act = "help" },
      { image = "items/ornate1.png~SCALE_INTO(40,40)", label = "Испытание", act = "challenge" } }
    if errs > 0 and bfw.err_page then
      opts[#opts + 1] = { image = "misc/red-x.png~SCALE_INTO(40,40)", label = "Ошибки мода: " .. errs, act = "errors" }
    end
    if bfw.hall_page then opts[#opts + 1] = { image = "items/altar.png~SCALE_INTO(40,40)", label = "Чертог героев", act = "hall" } end   -- lua/bfw_hall.lua
    if tostring(wml.variables.bfw_ord_ok or ""):find(",%a") then
      opts[#opts + 1] = { image = "flags/flag-1.png~SCALE_INTO(40,40)", label = "Приказы армии", act = "orders" }
    end
    opts[#opts + 1] = { label = "Закрыть" }
    local i = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = "Штаб",
      message = "Слава армии: " .. (wml.variables.bfw_glory or 0) .. "\nСила врага: " .. tier .. " из " .. THREAT_MAX }, opts)
    local act = opts[i] and opts[i].act
    if act == "council" then
      bfw.council()
      -- the council may mark its own visit undoable; a dial change made before it must stay
      if changed then no_undo() end
      return
    elseif act == "orders" then
      bfw.army_orders()
      return
    elseif act == "chronicle" then
      bfw.show_chronicle(true)
    elseif act == "help" then
      bfw.help()
    elseif act == "challenge" then
      if bfw.challenge() then changed = true end
    elseif act == "errors" then
      bfw.err_page()
      changed = true   -- the page marks the errors as seen (a save variable)
    elseif act == "hall" then
      bfw.hall_page()   -- lua/bfw_hall.lua, read-only
    else
      break
    end
  end
  -- read-only visits stay undoable; a changed dial is a real (if delayed) game decision
  if not changed then undoable() end
end
-- the long-press «Штаб»: lua/bfw_hq.lua replaces this with the window; without it, the old menu
function bfw.hq() bfw.hq_fallback() end

-- ===================================================================
-- patch 0020 hooks: enemy veterans on AI recruits, threat tier at prestart,
-- concrete scar texts for older saves
-- ===================================================================
do   -- scope: patch 0020 hooks: enemy veterans on AI recruits, threat tier (keeps the main chunk under Lua's 200-locals limit)
local _rec20 = bfw.on_recruit
function bfw.on_recruit()
  _rec20()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and not player_side(u.side) then pcall(enemy_veteran, u) end
end

local _pre20 = bfw.on_prestart
function bfw.on_prestart()
  _pre20()
  threat_prestart()
end

-- older saves: permanent objects whose balance changed in patch 0020 are rebuilt once per unit
-- (relics incl. awakened ones, the Eye medal, the war horn trophy, the superstitious personality)
-- r6 (23): relics rebuilt once more for the game's terms (бьёт первым, меткий, неуловимый)
-- balance r11 (24): titles and heirloom «память» share the damage id bfw_title (strongest applies)
local GEAR_V = 24
local function refresh_gear(u)
  local v = u.variables
  if (tonumber(v.bfw_gear_v) or 0) >= GEAR_V then return end
  v.bfw_gear_v = GEAR_V
  local moves, hp, changed = u.moves, u.hitpoints, false
  local function redo(kind, id, cfg)
    wesnoth.units.remove_modifications(u, { id = id }, kind)
    wesnoth.units.add_modification(u, kind, cfg)
    changed = true
  end
  local rid = v.bfw_relic
  if rid and RELIC_BY_ID[rid] and has_object(u, rid) then redo("object", rid, relic_object(bfw.relic_def(rid))) end
  -- balance r11: an heirloom of a fallen veteran (its race «память» moved to the bfw_title id)
  if rid and not RELIC_BY_ID[rid] and tostring(rid):sub(1, 8) == "bfw_heir" and has_object(u, rid) then
    local hr = bfw.relic_def(rid)
    if hr then redo("object", rid, relic_object(hr)) end
  end
  -- balance r11: title traits (per-race damage id bfw_title_<race> -> bfw_title)
  if (tonumber(v.bfw_titles) or 0) > 0 then
    local mods = wml.get_child(u.__cfg, "modifications")
    local races = {}
    if mods then
      for tr in wml.child_range(mods, "trait") do
        local r = tr.id and tostring(tr.id):match("^bfw_title_(.+)$")
        if r and RACE[r] then races[#races + 1] = r end
      end
    end
    for _, r in ipairs(races) do redo("trait", "bfw_title_" .. r, (bfw.title_trait(r))) end
  end
  if v.bfw_medal == "bfw_medal_eye" and has_object(u, "bfw_medal_eye") then
    for _, m in ipairs(MEDALS) do
      if m.id == "bfw_medal_eye" then
        local cfg = { id = m.id, name = m.name, description = m.text, duration = "forever", take_only_once = false }
        for _, e in ipairs(m.effects) do cfg[#cfg + 1] = e end
        cfg[#cfg + 1] = overlay("misc/bfw/ov/medal_eye.png")
        redo("object", m.id, cfg)
      end
    end
  end
  if v.bfw_trophy == "bfw_trophy_horn" and has_object(u, "bfw_trophy_horn") and not v.bfw_trophy_awake then
    for _, tr in ipairs(TROPHIES) do
      if tr.id == "bfw_trophy_horn" then
        local cfg = { id = tr.id, name = tr.name, description = tr.description, image = tr.image, duration = "forever" }
        for _, e in ipairs(tr.effects) do cfg[#cfg + 1] = e end
        cfg[#cfg + 1] = overlay("misc/bfw/ov/trophy_horn.png")
        redo("object", tr.id, cfg)
      end
    end
  end
  -- patch 0022: the bond's to-hit bonus joined the bfw_aim group
  if v.bfw_bond then
    local p = find_any(v.bfw_bond)
    if p and p.id ~= u.id and has_object(u, "bfw_bond") then
      wesnoth.units.remove_modifications(u, { id = "bfw_bond" })
      bond_object(u, p, v.bfw_oath and true or false)
      changed = true
    end
  end
  if v.bfw_pers == "superstitious" then
    local p = PERS_BY_ID.superstitious
    local cfg = { id = "bfw_pers_superstitious", name = p.name, female_name = p.fname, description = p.description }
    for _, e in ipairs(p.effects) do cfg[#cfg + 1] = e end
    redo("trait", "bfw_pers_superstitious", cfg)
  end
  if changed then
    u.moves = math.min(moves, u.max_moves)
    u.hitpoints = math.max(1, math.min(hp, u.max_hitpoints))
    rescap(u)
  end
end

-- patch 0100 (bal2), old saves: objects / traits whose stored abilities changed are re-applied once (their stored cfg as
-- it is, with only these abilities rewritten; bfw_bal2_v per unit, at the next prestart):
-- Д1: the engine heals by the strongest [heals] value of the adjacent group but clamps it to the SMALLEST max_value in
--     that group, so a +2 aura with max_value=2 next to a druid cut her +8 to +2. The +2/+4 auras of the mod lost their
--     max_value («весельчак» also gets the corrected text).
-- Д8: one id bfw_fear for every intimidation, and for multiply the engine keeps the LARGEST factor, so a 0.9 aura beat
--     an awakened 0.85 one. A strong one is now bfw_fear 0.9 + bfw_fear_x (multiply 0.85 and divide 0.9 = ×0.944):
--     0.9 from any holder, 0.85 as soon as one strong holder is adjacent (two strong ones: still 0.85).
local HEAL_FIX = { bfw_p_cheer = true, bfw_ls_bandage = true, bfw_medal_mercy = true, bfw_relic_torch_heal = true, bfw_ec_heal = true }
bfw.HEAL_FIX = HEAL_FIX
local BAL2_V = 1
local function bal2_abilities(ab)   -- rewrite one [abilities] in place; true if changed
  local changed, i = false, 1
  while i <= #ab do
    local tag, c = ab[i][1], ab[i][2]
    if tag == "heals" and HEAL_FIX[c.id] and c.max_value ~= nil then
      c.max_value = nil
      changed = true
    elseif tag == "damage" and c.id == "bfw_fear" and math.abs((tonumber(c.multiply) or 0) - 0.85) < 0.001 then
      c.multiply = 0.9
      local x = {}
      for k, val in pairs(c) do x[k] = val end
      x.id, x.name, x.female_name, x.description = "bfw_fear_x", nil, nil, nil
      x.unique_id = c.unique_id and (c.unique_id .. "_x") or nil
      x.multiply, x.divide = 0.85, 0.9
      table.insert(ab, i + 1, { "damage", x })
      i = i + 1
      changed = true
    end
    i = i + 1
  end
  return changed
end
function bfw.bal2_fix(u)
  local v = u.variables
  if (tonumber(v.bfw_bal2_v) or 0) >= BAL2_V then return false end
  v.bfw_bal2_v = BAL2_V
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return false end
  local redo, order = {}, {}
  for i = 1, #mods do
    local kind, m = mods[i][1], mods[i][2]
    local hit = false
    for j = 1, #m do
      local e = m[j]
      if e[1] == "effect" and e[2].apply_to == "new_ability" then
        for k = 1, #e[2] do
          if e[2][k][1] == "abilities" and bal2_abilities(e[2][k][2]) then hit = true end
        end
      end
    end
    if hit and m.id then
      if kind == "trait" and m.id == "bfw_pers_cheerful" and PERS_BY_ID.cheerful then m.description = PERS_BY_ID.cheerful.description end
      local key = kind .. "|" .. m.id
      if not redo[key] then redo[key] = { kind = kind, id = m.id, list = {} } order[#order + 1] = key end
      table.insert(redo[key].list, m)
    end
  end
  if #order == 0 then return false end
  local moves, hp = u.moves, u.hitpoints
  for _, key in ipairs(order) do
    local r = redo[key]
    -- every modification of this id and kind is put back (unchanged ones too: remove_modifications takes them all)
    local all = {}
    for i = 1, #mods do if mods[i][1] == r.kind and mods[i][2].id == r.id then all[#all + 1] = mods[i][2] end end
    wesnoth.units.remove_modifications(u, { id = r.id }, r.kind)
    for _, m in ipairs(all) do wesnoth.units.add_modification(u, r.kind, m) end
  end
  u.moves = math.min(moves, u.max_moves)
  u.hitpoints = math.max(1, math.min(hp, u.max_hitpoints))
  rescap(u)
  return true
end

local _pm20 = bfw.prestart_marks
function bfw.prestart_marks()
  _pm20()
  if player_side(1) then
    for _, u in ipairs(side1_units()) do
      refresh_scar(u)
      refresh_gear(u)
      bfw.bal2_fix(u)
    end
  end
end
end   -- scope: patch 0020 hooks: enemy veterans on AI recruits, threat tier

-- ===================================================================
-- patch 0022 hooks: resistance cap catches permanent items gained mid-scenario
-- (WesMart, Leader Magic Mod) before each fight and at the start of the army's turn
-- ===================================================================
do   -- scope: patch 0022 hooks: resistance cap catches permanent items gai (keeps the main chunk under Lua's 200-locals limit)
local _att22 = bfw.on_attack
function bfw.on_attack()
  local c = wesnoth.current.event_context
  if player_side(1) then
    local a = c.x1 and wesnoth.units.get(c.x1, c.y1)
    local d = c.x2 and wesnoth.units.get(c.x2, c.y2)
    if a and a.side == 1 then rescap_cheap(a) end
    if d and d.side == 1 then rescap_cheap(d) end
  end
  _att22()
end

local _str22 = bfw.side_turn_reset
function bfw.side_turn_reset()
  _str22()
  if wesnoth.current.side == 1 and player_side(1) then
    for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do rescap_cheap(u) end
  end
end

-- shared tables for lua/bfw_depth.lua (help pages, gear dialog)
bfw._h = { HINTS = HINTS, HINT_BY = HINT_BY, GEAR_PREFIX = GEAR_PREFIX }
end   -- scope: patch 0022 hooks: resistance cap catches permanent items gai

-- ===================================================================
-- patch r6: the real duel, trophies / heirlooms that awaken, leader orders
-- in the long-press menu, «Штаб» without a leader, female veteran traits
-- ===================================================================

(function()   -- r6: its own function scope (written when the main chunk was at Lua's 200-locals limit; the sections above are now do...end scopes)
-- (a) trophies awaken like relics: 8 kills by the carrier, modest upgrade of the same item
local TROPHY_BY_ID = {}
for _, t in ipairs(TROPHIES) do TROPHY_BY_ID[t.id] = t end
local AWAKE_TROPHY = {
  bfw_trophy_blade = { "Оружие поверженного вожака пробудилось: +3 к урону атак ближнего боя.",
    { T.effect { apply_to = "attack", range = "melee", increase_damage = 3 } } },
  bfw_trophy_amulet = { "Старый оберег пробудился: +14 к здоровью.",
    { T.effect { apply_to = "hitpoints", increase_total = 14, increase = 14 } } },
  bfw_trophy_cloak = { "Плащ пробудился: +1 к передвижению и +10% к сопротивлению холоду.",
    { T.effect { apply_to = "movement", increase = 1 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { cold = -10 } } } },
  bfw_trophy_armor = { "Броня пробудилась: +10% к сопротивлению режущему, колющему и крушащему урону, +5% к сопротивлению огню и холоду.",
    { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -10, pierce = -10, impact = -10, fire = -5, cold = -5 } } } },
  bfw_trophy_horn = { "Рог пробудился: соседние союзники попадают на 10% чаще и в ближнем, и в дальнем бою.",
    { T.effect { apply_to = "new_ability", T.abilities {
      T.chance_to_hit { id = "bfw_warcry", name = "боевой клич", female_name = "боевой клич",
        description = "Соседние союзники попадают на 10% чаще (только пока шанс попасть ниже 80%).",
        add = 10, cumulative = false, affect_self = false, affect_allies = true,
        T.filter_base_value { less_than = 80 }, T.affect_adjacent {} } } } } },
}

-- content C1: kin trophies awaken their own way
for _, t in ipairs(TROPHIES) do if t.awake_def then AWAKE_TROPHY[t.id] = t.awake_def end end

local function trophy_cfg(t, awake)
  local a = awake and AWAKE_TROPHY[t.id]
  local cfg = { id = t.id, name = t.name .. (a and awake_word(t.id) or ""), description = a and a[1] or t.description,
    image = t.image, duration = "forever" }
  for _, e in ipairs(a and a[2] or t.effects) do cfg[#cfg + 1] = e end
  cfg[#cfg + 1] = overlay(bfw.trophy_ov(t))
  return cfg
end

local AWAKE_KILLS = 8
local function rebuild(u, id, cfg)
  local full = u.moves == u.max_moves
  local moves = u.moves
  wesnoth.units.remove_modifications(u, { id = id })
  wesnoth.units.add_modification(u, "object", cfg)
  u.moves = full and u.max_moves or math.min(moves, u.max_moves)
  rescap(u)
  flash(u)
  msfx("relic_awake")
end

local function gear_awaken_kill(k, dead)
  if not k or k.side ~= 1 or outsider(k) then return end
  local v = k.variables
  local tid = v.bfw_trophy
  local t = tid and TROPHY_BY_ID[tid]
  -- content C1: a kin trophy counts only kills of its kin (bfw_tfk), and wakes at 4
  local kin_ok = true
  if t and t.fam then kin_ok = dead ~= nil and BFW_MORE.FAMILY[dead.race] == t.fam end
  -- the kill that just brought this trophy (give_trophy in the same die event) does not count
  local fresh = bfw.trophy_fresh
  bfw.trophy_fresh = nil
  if fresh and fresh.unit == k.id and dead and fresh.dead == dead.id then kin_ok = false end
  if t and AWAKE_TROPHY[tid] and not v.bfw_trophy_awake and has_object(k, tid) and kin_ok then
    local key = t.fam and "bfw_tfk" or "bfw_tk"
    local n = (tonumber(v[key]) or 0) + 1
    v[key] = n
    if n >= bfw.pace_need(t.fam and 4 or AWAKE_KILLS) then
      v.bfw_trophy_awake = true
      rebuild(k, tid, trophy_cfg(t, true))
      label(k, "трофей пробудился!", "#80c0ff")
      if bfw.chron_v then bfw.chron_v("trophy_awake", k, { x = t.name })
      else bfw.chron("Трофей «" .. t.name .. "» пробуждается в руках бойца по имени " .. bfw_uname(k) .. ".") end
      hint_once("bfw_hint_awaken", k)
    end
  end
  local hid = v.bfw_relic
  if hid and tostring(hid):sub(1, 8) == "bfw_heir" and not wml.variables["bfw_awake_" .. hid] and has_object(k, hid)
      and wml.variables["bfw_heir_" .. hid] then
    local key = "bfw_rk_" .. hid
    local n = (tonumber(v[key]) or 0) + 1
    v[key] = n
    if n >= bfw.pace_need(AWAKE_KILLS) then
      wml.variables["bfw_awake_" .. hid] = true
      local r = bfw.relic_def(hid)
      rebuild(k, hid, relic_object(r))
      label(k, "наследие пробудилось!", "#c0a0ff")
      bfw.chron("Наследие (" .. esc((tostring(wml.variables["bfw_heir_" .. hid].name or ""):gsub("^Наследие: ", ""))) .. ") пробуждается в руках бойца по имени " .. bfw_uname(k) .. ".")
      hint_once("bfw_hint_awaken", k)
    end
  end
end
bfw.trophy_cfg = trophy_cfg

local _ke6 = bfw.kill_extras
function bfw.kill_extras(k, dead)
  _ke6(k, dead)
  if not charmed(dead) then gear_awaken_kill(k, dead) end
end

-- (b) the real duel: the challenger must slay the marked rival personally.
-- bfw_duel = { scn, id, name, foe, foe_name, done = "won" | "lost" | "fallen" | "none" }
local function duel_get()
  local d = wml.variables.bfw_duel
  if type(d) ~= "table" or d.scn ~= wesnoth.scenario.id then return nil end
  return d
end

local function duel_mark()
  local d = duel_get()
  if not d or d.foe or d.done then return end
  local scn = wesnoth.scenario.id
  local foe
  -- the champion the accepted challenge forced (pick_champion runs first), else a plain enemy fighter
  local champs, plain = {}, {}
  for _, u in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } }) do
    if bfw.duel_foe_ok(u) then
      if u.variables.bfw_champion then champs[#champs + 1] = u else plain[#plain + 1] = u end
    end
  end
  local pool = #champs > 0 and champs or plain
  if #pool > 0 then
    table.sort(pool, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.id < b.id end)
    local top = {}
    for _, u in ipairs(pool) do if u.level == pool[1].level then top[#top + 1] = u end end
    foe = top[roll_hash(scn .. ":duelfoe") % #top + 1]
  end
  local me = find_any(d.id)
  if not foe then
    -- no rival yet: the enemy may still recruit; after turn 4 the challenge lapses
    if wesnoth.current.turn >= 4 then
      d.done = "none"
      wml.variables.bfw_duel = d
      bfw.chron("Вражеский поединщик так и не вышел на бой: вызов снят.")
      if me then label(me, "вызов снят", "#c0c0c0") end
    end
    return
  end
  d.foe, d.foe_name = foe.id, uname(foe)
  wml.variables.bfw_duel = d
  local nm = d.name or (me and uname(me)) or "?"
  -- patch 0089: the rival is marked on the map (lower overlay slot: free on enemies; bond / oath / gift sit there on ours)
  wesnoth.units.add_modification(foe, "object", { id = "bfw_duel_foe", name = "Поединщик", duration = "scenario", take_only_once = false,
    description = "Вызвал на поединок бойца по имени " .. nm .. ". Армия получит награду, только если " .. nm .. " сразит его " .. (me and g(me, "сам", "сама") or "сам") .. ".",
    T.effect { apply_to = "overlay", add = "misc/bfw/ov/duel.png" } })
  foe.variables.bfw_duel_foe = d.id
  if seen_by_p1(foe) then label(foe, "поединщик", "#ff8040") end
  if me and me.valid == "map" then label(me, "соперник: " .. esc(uname(foe)), "#ffd700") end
  bfw.chron("Поединщик врага (" .. bfw_uname(foe) .. ") ждёт бойца по имени " .. esc(nm) .. ".")
end
bfw.duel_mark = duel_mark

function bfw.duel_death(dead, k)
  local d = duel_get()
  if not d or not d.foe or d.done then return end
  if dead.id == d.foe then
    if k and k.id == d.id and k.side == 1 then
      d.done = "won"
      wml.variables.bfw_duel = d
      k.experience = math.max(k.experience, math.min(k.max_experience - 1, k.experience + math.floor(k.max_experience / 3)))   -- bugfix: never lowers XP
      bfw.glory(2)
      sfx("bfw/vengeance.ogg")
      label(k, "поединок выигран!", "#ffd700")
      bfw.chron(bfw_uname(k) .. g(k, " сам", " сама") .. " сражает вражеского поединщика и с честью выдерживает вызов.")
    else
      d.done = "lost"
      wml.variables.bfw_duel = d
      bfw.chron("Вражеский поединщик пал не от руки бойца по имени " .. esc(d.name or "?") .. ": поединок не состоялся.")
    end
  elseif dead.id == d.id and dead.side == 1 then
    d.done = "fallen"
    wml.variables.bfw_duel = d
  end
end

local _death6 = bfw.on_any_death
function bfw.on_any_death(dead, k)
  _death6(dead, k)
  local ok, err = pcall(bfw.duel_death, dead, k)
  if not ok then pcall(wesnoth.log, "error", "BforW duel: " .. tostring(err), true) end
end

-- (c) leader orders (banner, prayer, reserves) straight from the leader's long-press menu.
-- bfw_ord_ok = ",banner,miracle,reserves," lists the orders unlocked and still unused in this battle;
-- the menu items' [show_if] read it (WML cannot call has_node).
local ORDER_INFO = {
  reserves = { node = "reserves", caption = "Резервы короны",
    text = "Раз за бой: два верных бойца встают рядом с лидером. После боя они уходят." },
  banner = { node = "banner", caption = "Знамя",
    text = "Раз за бой: лидер и соседние с ним бойцы бьют на 15% сильнее до вашего следующего хода (не складывается с другими боевыми аурами урона)." },
  miracle = { node = "miracle", caption = "Молитва",
    text = "Раз за бой: все ваши бойцы восстанавливают 8 здоровья и излечиваются от яда. Лидер теряет атаку в этот ход." },
}
local ORDER_KINDS = { "reserves", "banner", "miracle" }

-- the Штаб «Приказы» tab: every army order with its state
-- state: "ok" | "used" (given in this battle) | "locked" (doctrine not taken) | "wait" (not now: no battle / not your turn)
function bfw.orders_view()
  local used = wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
  local now = player_side(1) and wesnoth.current.side == 1 and not no_battle()
  local out = {}
  for _, kind in ipairs({ "banner", "miracle", "reserves" }) do
    local o = ORDER_INFO[kind]
    local st = not has_node(o.node) and "locked" or (used:find(kind, 1, true) and "used" or (now and "ok" or "wait"))
    if st == "ok" and kind == "miracle" and not bfw.prayer_payer() then st = "noatk" end   -- the leader pays with his attack
    -- "Раз за бой: лидер и …" -> "Лидер и …" (the card says «раз за бой» on its own line); Cyrillic upper case by hand
    local t = o.text:gsub("^Раз за бой: ", "")
    local c = utf8.codepoint(t, 1)
    if c >= 0x430 and c <= 0x44F then t = utf8.char(c - 0x20) .. t:sub(utf8.offset(t, 2)) end
    out[#out + 1] = { kind = kind, name = o.caption, text = t, state = st }
  end
  return out
end

local function orders_used()
  return wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
end

local function ord_sync()
  local s = ","
  if player_side(1) and not no_battle() then
    local used = orders_used()
    for _, kind in ipairs(ORDER_KINDS) do
      if has_node(ORDER_INFO[kind].node) and not used:find(kind, 1, true) then s = s .. kind .. "," end
    end
  end
  if s == "," then s = nil end
  if wml.variables.bfw_ord_ok ~= s then wml.variables.bfw_ord_ok = s end
end
bfw.ord_sync = ord_sync

-- confirmed: the caller has already shown what the order does (bfw.army_orders)
function bfw.council_order(kind, confirmed)
  local o = ORDER_INFO[kind or ""]
  local used = orders_used()
  if not o or not player_side(1) or wesnoth.current.side ~= 1 or not has_node(o.node) or used:find(kind, 1, true) then
    ord_sync()
    undoable()
    return
  end
  if not confirmed then
    local go = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = o.caption, message = o.text },
      { { label = "Отдать приказ" }, { label = "Назад" } }) == 1
    if not go then undoable() return end
  end
  local done
  if kind == "reserves" then done = reserves()
  elseif kind == "banner" then done = bfw.banner()
  else done = prayer() end
  if done ~= false then
    wml.variables.bfw_council_used_scn = wesnoth.scenario.id
    wml.variables.bfw_council_used = used .. "," .. kind
    ord_sync()
  else
    undoable()
  end
end

-- «Приказы армии» as one [message] (only the Штаб's fallback path): the orders unlocked and unused in this battle
function bfw.army_orders()
  if not player_side(1) or wesnoth.current.side ~= 1 then undoable() return end
  local used = orders_used()
  local kinds, opts, lines = {}, {}, {}
  for _, kind in ipairs({ "banner", "miracle", "reserves" }) do
    local o = ORDER_INFO[kind]
    if has_node(o.node) and not used:find(kind, 1, true) and (kind ~= "miracle" or bfw.prayer_payer()) then
      kinds[#kinds + 1] = kind
      local nm = o.caption
      opts[#opts + 1] = { label = nm }
      lines[#lines + 1] = "<b>" .. nm .. "</b>: " .. o.text:gsub("^Раз за бой: ", "")
    end
  end
  if #kinds == 0 then ord_sync() undoable() return end
  opts[#opts + 1] = { label = "Назад" }
  local i = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = "Приказы армии",
    message = "Каждый приказ — раз за бой. Нажмите, чтобы отдать.\n\n" .. table.concat(lines, "\n\n") }, opts)
  local kind = kinds[i]
  if not kind then undoable() return end
  bfw.council_order(kind, true)
end

local _council6 = bfw.council
function bfw.council()
  _council6()
  ord_sync()
end

local _pre6 = bfw.on_prestart
function bfw.on_prestart()
  _pre6()
  ord_sync()
end

local _str6 = bfw.side_turn_reset
function bfw.side_turn_reset()
  _str6()
  if wesnoth.current.side == 1 and player_side(1) then
    ord_sync()
    if wesnoth.current.turn >= 2 and not no_battle() then duel_mark() end
  end
end

-- (d) female veteran traits from before r6 lack female_name
local TRAIT_BY_ID = {}
for _, t in ipairs(TRAITS) do TRAIT_BY_ID[t.id] = t end
local function refresh_vet(u)
  local t = TRAIT_BY_ID[u.variables.bfw_vet or ""]
  if not t or u.gender ~= "female" then return end
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return end
  for tr in wml.child_range(mods, "trait") do
    if tr.id == t.id and (tr.female_name == nil or tostring(tr.female_name) == "") then
      local moves, hp = u.moves, u.hitpoints
      local cfg = { id = t.id, name = t.name, female_name = t.female_name, description = t.description }
      for _, e in ipairs(t.effects) do cfg[#cfg + 1] = e end
      wesnoth.units.remove_modifications(u, { id = t.id }, "trait")
      wesnoth.units.add_modification(u, "trait", cfg)
      u.moves = math.min(moves, u.max_moves)
      u.hitpoints = math.max(1, math.min(hp, u.max_hitpoints))
      rescap(u)
      return
    end
  end
end

local _pm6 = bfw.prestart_marks
function bfw.prestart_marks()
  _pm6()
  if player_side(1) then
    for _, u in ipairs(side1_units()) do refresh_vet(u) end
  end
end
end)()   -- r6

-- ===================================================================
-- Round 5 (undead, bats, orcs, wolf riders): mainline cross-links count as mod options, story-locked
-- heroes, and the capped plague of the new ghouls.
-- ===================================================================
do   -- scope: round 5: cross-links, hero locks, capped plague (keeps the main chunk under Lua's 200-locals limit)
-- lua/bfw_xlink.lua (generated by gen.py from specs.ADV, loaded just before this file) lists the mod's
-- advancements to MAINLINE types; they are mod extras like ENABLE_*, so AI sides never take them
for t, l in pairs(BFW_XLINK or {}) do
  MOD_EXTRA[t] = MOD_EXTRA[t] or {}
  for _, x in ipairs(l) do MOD_EXTRA[t][x] = true end
end

-- story-locked heroes (Darken Volk in DiD, Gorlack in WoF): the [event] under the campaign #ifdef filters
-- id + type and calls this at pre advance; the hero keeps only the campaign's own path, on any side
function bfw.hero_lock()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u then bfw.strip_mod_options(u) end
end

-- capped plague (special id bfw_plague, type=null: the engine raises nothing itself). A foe slain by it rises
-- as a Walking Corpse of the killer's side, at most PLAGUE_CAP such corpses per side (map + recall list).
-- Never undead / unplagueable / undead_variation=null, never in a village (as the engine's own plague), and
-- never a leader or an unrenamable hero (their die events in campaigns must still see them die).
-- In SotA the special is id=SotA_plague instead and the campaign's own die event raises its corpses.
local PLAGUE_CAP = 3
bfw.PLAGUE_CAP = PLAGUE_CAP
local function raised_count(side)
  local n = 0
  for _, l in ipairs({ wesnoth.units.find_on_map { side = side }, wesnoth.units.find_on_recall { side = side } }) do
    for _, u in ipairs(l) do if u.variables.bfw_raised then n = n + 1 end end
  end
  return n
end

function bfw.plague_raise(c)
  if not (c.x1 and c.x2) then return end
  if not weapon_has_special(wml.get_child(c, "second_weapon"), "bfw_plague") then return end
  local dead = wesnoth.units.get(c.x1, c.y1)
  local k = wesnoth.units.get(c.x2, c.y2)
  if not dead or not k or k.id == dead.id or dead.hitpoints > 0 then return end
  if dead.race == "undead" or dead.status.unplagueable or dead.undead_variation == "null" then return end
  if dead.canrecruit or not dead.renamable then return end
  if dead:matches { T.filter_location { terrain = "*^V*" } } then return end
  if raised_count(k.side) >= PLAGUE_CAP then
    label(k, "чума: предел", "#a0a0a0")
    return
  end
  local x, y, var = dead.x, dead.y, dead.undead_variation
  wesnoth.units.erase(dead)
  local cfg = { type = "Walking Corpse", side = k.side, moves = 0, attacks_left = 0 }
  if var and var ~= "" then cfg.variation = var end
  wesnoth.units.to_map(cfg, x, y)   -- fires unit placed, as the engine's own plague does
  local z = wesnoth.units.get(x, y)
  if z then
    z.moves, z.attacks_left = 0, 0
    z.variables.bfw_raised = true
    label(z, "встаёт из мёртвых", "#9fd39f")
  end
end

-- called from its own die event (id=bfw_plague_raise, priority=-100), so it runs after every other die
-- handler: the campaign's, other add-ons' and ones created during the scenario still see the dead unit
-- (the engine raises its own plague corpses only after all die handlers, too)
function bfw.on_plague()
  bfw.plague_raise(wesnoth.current.event_context)
end
end   -- scope: round 5: cross-links, hero locks, capped plague

-- ===================================================================
-- one-advancement offers: prestart sweep (see bfw.offer_once). Units carried over or reloaded with a stray offer
-- object (an advancement interrupted by WML, a [transform_unit] after pre advance) lose it before the battle.
-- ===================================================================
do
local _pre_offer = bfw.on_prestart
function bfw.on_prestart()
  if _pre_offer then _pre_offer() end
  for _, l in ipairs({ wesnoth.units.find_on_map {}, wesnoth.units.find_on_recall {} }) do
    for _, u in ipairs(l) do pcall(bfw.offer_clear, u) end
  end
end
end

-- ===================================================================
-- content C1 («Больше всего»): chronicle variants, relic hooks (coin / skull-cup / wolf-tooth), victory counters and the
-- cross-campaign memory note. Data: lua/bfw_more_data.lua (BFW_MORE). Design: /tmp/content/DESIGN.md.
-- ===================================================================
do
-- one line of the kind's variants (BFW_MORE.chron), picked by hash (no RNG: replays and reloads agree). {u} = the
-- unit's name (nominative), {x} {y} {n} = vars, {g:м|ж} by the unit's gender.
function bfw.chron_v(kind, u, vars)
  local list = BFW_MORE and BFW_MORE.chron and BFW_MORE.chron[kind]
  if not list or #list == 0 then return end
  vars = vars or {}
  local seed = kind .. ":" .. tostring(u and u.id or "") .. ":" .. tostring(vars.x or "") .. ":" .. tostring(wesnoth.scenario.id)
  local line = list[roll_hash(seed) % #list + 1]
  local fem = u and u.gender == "female"
  line = line:gsub("{g:([^|}]*)|([^}]*)}", function(m, f) return fem and f or m end)
  line = line:gsub("{(%a)}", function(k)
    if k == "u" then return u and bfw_uname(u) or "" end
    local v = vars[k]
    return v ~= nil and tostring(v) or ""
  end)
  bfw.chron(line)
end

local GOLD_HOOK = { bfw_relic_luckycoin = { 4, 6 }, bfw_trophy_chiefpurse = { 3, 5 } }
-- victory: relics carried through a won battle; the coin / the purse; the memory note
function bfw.c1_victory()
  if not player_side(1) then return end
  local gold = 0
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    local v = u.variables
    if v.bfw_has_relic and v.bfw_relic and not outsider(u) then
      v.bfw_rv = (tonumber(v.bfw_rv) or 0) + 1
      pcall(bfw.relic_wake_check, u)
    end
    local fought = (tonumber(v.bfw_dmg_s) or 0) > 0
    -- each slot on its own: an ipairs over { relic, trophy } stopped at a nil relic, so the purse never paid alone
    for _, slot in ipairs({ "bfw_relic", "bfw_trophy" }) do
      local id = v[slot]
      local hk = id and GOLD_HOOK[id]
      if hk and fought and not outsider(u) then
        local awake = (id == v.bfw_relic and wml.variables["bfw_awake_" .. id]) or (id == v.bfw_trophy and v.bfw_trophy_awake)
        gold = gold + (awake and hk[2] or hk[1])
      end
    end
  end
  -- the lucky coin and the chieftain's purse together pay at most 120 gold per campaign (HttT budget ~150 with road events)
  gold = math.min(gold, math.max(0, 120 - (tonumber(wml.variables.bfw_c1_gold) or 0)))
  if gold > 0 then
    wesnoth.sides[1].gold = wesnoth.sides[1].gold + gold
    wml.variables.bfw_c1_gold = (tonumber(wml.variables.bfw_c1_gold) or 0) + gold   -- BforW_Sim reads it
    bfw.chron("Счастливые вещи принесли армии " .. gold .. " золотых.")
  end
  if bfw.meta_note then pcall(bfw.meta_note) end
end

-- bfw.c1_victory runs inside the chronicle layer of bfw.on_victory (bfw.victory_before_page), before the battle's
-- chronicle page is stored and the final saga is shown: as an outer wrapper (until patch 0088) its gold line and a relic
-- awakened by this victory landed in the NEXT battle's page (and never in the final saga)
bfw.victory_before_page[#bfw.victory_before_page + 1] = function() return bfw.c1_victory() end

-- the skull-cup heals its carrier at a kill (6, awakened 10)
local _keC1 = bfw.kill_extras
function bfw.kill_extras(k, dead)
  _keC1(k, dead)
  if k and k.valid and k.variables.bfw_relic == "bfw_relic_skullcup" and not charmed(dead) then
    local n = wml.variables.bfw_awake_bfw_relic_skullcup and 10 or 6
    local before = k.hitpoints
    k.hitpoints = math.min(k.max_hitpoints, k.hitpoints + n)
    if k.hitpoints > before then label(k, "+" .. (k.hitpoints - before) .. " из чаши", "#80ff80") end
  end
end

-- the wolf-tooth necklace: pursuit with any attack on the carrier's own turn
local _puC1 = bfw.pursuit
function bfw.pursuit(k, c)
  _puC1(k, c)
  if k and k.valid and k.variables.bfw_relic == "bfw_relic_wolftooth" and wesnoth.current.side == k.side and k.moves < 1 then
    k.moves = 1
    label(k, "преследование", "#ffd700")
  end
end
end
