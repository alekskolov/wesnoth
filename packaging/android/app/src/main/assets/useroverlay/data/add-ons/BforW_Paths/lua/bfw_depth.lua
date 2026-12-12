-- BforW depth systems, loaded right after bfw.lua (preload):
--   «Прошлое»  hidden backgrounds of recruits, revealed by a fitting moment in battle
--   «Выучка»   cross-class lessons: fighters pick up a lesser skill from comrades of another kind
--   «Дар»      a rare hidden gift that awakens in a crisis
-- bfw.lua keeps its helpers file-local; this file has its own small equivalents and only
-- wraps global bfw.* functions. If bfw.lua exports bfw._h = { HINTS, HINT_BY, GEAR_PREFIX },
-- the help pages and the gear dialog pick up the new entries directly.
local T = wml.tag
if not bfw then return end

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

local function flash(u)
  if u and u.valid == "map" then
    pcall(wesnoth.wml_actions.animate_unit, { flag = "levelin", T.filter { id = u.id } })
  end
end

local function undo_api(name)
  local x = wesnoth.experimental and wesnoth.experimental.game_events
  local f = x and rawget(x, name)
  if f then return f end
  local ok, g = pcall(function() return wesnoth.game_events[name] end)
  return ok and g or nil
end
-- something irreversible happened inside a handler that an inner function marked undoable
local function no_undo() local f = undo_api("set_undoable") if f then pcall(f, false) end end

local function hash(s)
  if roll_hash then return roll_hash(s) end
  s = s .. ":" .. tostring(wml.variables.bfw_seed or "")
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  return h
end

local function rescap(u) if bfw.rescap then pcall(bfw.rescap, u) end end
local function chron(text) if bfw.chron then bfw.chron(text) end end

local function has_mod(u, kind, id)
  local mods = wml.get_child(u.__cfg, "modifications")
  if not mods then return false end
  for o in wml.child_range(mods, kind) do if o.id == id then return true end end
  return false
end

-- "innate" abilities (patch 0022): the unit type's own ones plus those of permanent modifications
-- that are not BforW items (class masteries bfw_mast_* / bfw_perk_* count; relics, heirlooms,
-- doctrines, lessons, gifts, medals... do not; nor does anything with a temporary duration)
local function bfw_item(id)
  if id:sub(1, 4) ~= "bfw_" then return false end
  return id:sub(1, 9) ~= "bfw_mast_" and id:sub(1, 9) ~= "bfw_perk_"
end

local function idset(u)
  local s = {}
  local ut = wesnoth.unit_types[u.type]
  if ut then for _, id in ipairs(ut.ability_ids or {}) do s[id] = true end end
  local mods = wml.get_child(u.__cfg, "modifications")
  if mods then
    for i = 1, #mods do
      local m = mods[i][2]
      local id = tostring(m.id or "")
      local dur = tostring(m.duration or "")
      if (dur == "" or dur == "forever") and not bfw_item(id) then
        for eff in wml.child_range(m, "effect") do
          if eff.apply_to == "new_ability" then
            local abs = wml.get_child(eff, "abilities")
            if abs then
              for j = 1, #abs do
                local aid = abs[j][2] and abs[j][2].id
                if aid and aid ~= "" then s[aid] = true end
              end
            end
          end
        end
      end
    end
  end
  return s
end

-- a weapon special the unit type itself has on some attack of the given range (items do not count)
local function innate_special(u, rng, sid)
  local ut = wesnoth.unit_types[u.type]
  local cfg = ut and ut.__cfg
  if not cfg then return false end
  for a in wml.child_range(cfg, "attack") do
    if a.range == rng then
      local sp = wml.get_child(a, "specials")
      if sp then
        for j = 1, #sp do if sp[j][2] and sp[j][2].id == sid then return true end end
      end
    end
  end
  return false
end

local function outsider(u)
  if bfw.outsider then return bfw.outsider(u) end
  return u.variables.bfw_temp or u.status.cse_charmed
end

local function has_range(u, rng)
  for _, a in ipairs(u.attacks) do if a.range == rng then return true end end
  return false
end

local function on_terrain(u, terr) return u.valid == "map" and u:matches { T.filter_location { terrain = terr } } end
local function at_night(u) return u.valid == "map" and u:matches { T.filter_location { time_of_day = "chaotic" } } end
local function alone(u) return u:matches { T["not"] { T.filter_adjacent { is_enemy = false } } } end
local function enemies_adjacent(u)
  return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = u.side } }, T.filter_adjacent { id = u.id } }
end

-- add a modification without touching the unit's remaining moves and attacks
local function add_mod(u, kind, cfg)
  local moves, atk = u.moves, u.attacks_left
  wesnoth.units.add_modification(u, kind, cfg)
  u.moves = math.min(moves, u.max_moves)
  u.attacks_left = math.min(atk, u.max_attacks)
end

local function safe(f, ...)
  local ok, err = pcall(f, ...)
  if not ok then pcall(wesnoth.log, "error", "BforW depth: " .. tostring(err), true) end
end

local function cur_unit(which)
  local c = wesnoth.current.event_context
  if which == 2 then return c.x2 and wesnoth.units.get(c.x2, c.y2) end
  return c.x1 and wesnoth.units.get(c.x1, c.y1)
end

-- effect builders
local function sp(tag, cfg, range)
  return T.effect { apply_to = "attack", range = range, T.set_specials { mode = "append", T[tag](cfg) } }
end
local function ab(tag, cfg) return T.effect { apply_to = "new_ability", T.abilities { T[tag](cfg) } } end
local function with_effects(cfg, effects)
  for _, e in ipairs(effects) do cfg[#cfg + 1] = e end
  return cfg
end

local BGAIM_NOTE = "не складывается с ночными приметами суеверного"
local FOREST = "*^F*,*^Qhhf,*^Qhuf"
local SWAMP = "S*^*"
local DEEP = "Wo*^*"
local SHALLOW = "Ww*^*"
local CAVE_MTN = "U*^*,M*^*"
local VILLAGE = "*^V*"

-- ===================================================================
-- hints and help pages («Штаб → Справка»), gear dialog integration
-- ===================================================================
local DEPTH_HINTS = {
  { id = "bfw_hint_bg", title = "Прошлое",
    text = "У каждого новобранца есть прошлое, о котором он помалкивает. Иногда оно само даёт о себе знать — в подходящую минуту боя. Открывшееся прошлое остаётся с бойцом: оно видно среди его особенностей и в окне «Боец» (ячейка «Прошлое»). Прошлое не занимает отличие." },
  { id = "bfw_hint_lesson", title = "Выучка",
    text = "Бойцы присматриваются к товарищам другого рода войск, рядом с которыми стоят в бою, и понемногу перенимают их приёмы — в упрощённом виде.\n\nПодсмотренный приём можно закрепить при повышении уровня. Выученный приём у бойца может быть только один: новый заменяет старый. Выучка занимает отличие.\n\nЕсли отказаться, этот приём предложат снова, только когда боец заново его подсмотрит." },
  { id = "bfw_hint_gift", title = "Дар",
    text = "В некоторых бойцах дремлет дар. Никто не знает, в ком именно, — он просыпается сам, в час суровых испытаний. Пробудившийся дар занимает отличие; если места нет, дар дремлет дальше." },
}

local EXP = bfw._h
if EXP and EXP.HINTS and EXP.HINT_BY then
  for _, h in ipairs(DEPTH_HINTS) do
    if not EXP.HINT_BY[h.id] then
      EXP.HINTS[#EXP.HINTS + 1] = h
      EXP.HINT_BY[h.id] = h
    end
  end
else
  -- fallback while bfw.lua does not export its HINTS: a small extra layer in «Справка»
  local _help = bfw.help
  function bfw.help()
    local seen = {}
    for _, h in ipairs(DEPTH_HINTS) do if wml.variables[h.id] then seen[#seen + 1] = h end end
    if #seen == 0 or not _help then
      if _help then _help() end
      return
    end
    while true do
      local opts = { { label = "Основные темы" } }
      for _, h in ipairs(seen) do opts[#opts + 1] = { label = h.title } end
      opts[#opts + 1] = { label = "Закрыть" }
      local i = gui.get_user_choice({ speaker = "narrator", image = "items/book1.png", caption = "Справка",
        message = "Нажмите на тему, чтобы прочитать." }, opts)
      if i == 1 then _help()
      elseif seen[i - 1] then
        wesnoth.wml_actions.message { speaker = "narrator", image = "items/book1.png", caption = seen[i - 1].title, message = seen[i - 1].text }
      else return end
    end
  end
end
if EXP and EXP.GEAR_PREFIX then
  local have = {}
  for _, p in ipairs(EXP.GEAR_PREFIX) do have[p] = true end
  for _, p in ipairs({ "bfw_skill2", "bfw_gift_" }) do
    if not have[p] then EXP.GEAR_PREFIX[#EXP.GEAR_PREFIX + 1] = p end
  end
end

local HINT_TITLE = {}
for _, h in ipairs(DEPTH_HINTS) do HINT_TITLE[h.id] = h.title end

local function hint_once(var, u)
  -- the shared note (bfw.lua): first hint of a campaign in normal size, unread counter in «Штаб → Справка»
  if bfw.hint_note then return bfw.hint_note(var, u, HINT_TITLE[var]) end
  if wml.variables[var] then return end
  if bfw.quiet and bfw.quiet() then return end   -- campaign layers (bfw_tdg.lua): no hints in quiet scenarios
  wml.variables[var] = true
  local at = u
  if not (at and at.valid == "map") then at = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1] end
  if at and HINT_TITLE[var] then
    wesnoth.interface.float_label(at.x, at.y, "<span color='#a0d0ff'><small>справка: " .. HINT_TITLE[var] .. "</small></span>")
  end
end

-- icons for the «Боец» dialog (used if bfw.lua's gear_icon asks bfw.gear_icon_ext)
function bfw.gear_icon_ext(id)
  if not id then return nil end
  if id:sub(1, 7) == "bfw_bg_" then return "misc/bfw/icons/background.png" end
  if id == "bfw_skill2" then return "misc/bfw/icons/lesson.png" end
  if id:sub(1, 9) == "bfw_gift_" then return "misc/bfw/icons/gift.png" end
  return nil
end

-- keep the gear menu entry for fighters whose only notable thing is from this file
local _mark_gear = bfw.mark_gear
function bfw.mark_gear(u, deep)
  if _mark_gear then _mark_gear(u, deep) end
  if not u or not u.valid then return end
  local v = u.variables
  if v.bfw_bg_on or v.bfw_skill2 or (v.bfw_gift and v.bfw_gift ~= "dormant" and v.bfw_gift ~= "none") then
    v.bfw_gear = true
  end
end

-- ===================================================================
-- «Прошлое»: backgrounds
-- ===================================================================
-- on: "fight" (after a fight the unit took part in, x = fight context), "capture", "ally_fell"
local BG = {
  poacher = { name = "бывший браконьер", fname = "бывшая браконьерка", story = "когда-то промышлял в чужих лесах",
    desc = "Когда-то промышлял в чужих лесах: в лесу и на болоте попадает на 10% чаще.",
    on = "fight", test = function(u, x) return on_terrain(u, FOREST .. "," .. SWAMP) end,
    lines = { "Эти тропы я знаю с детства.", "Тише... зверь не любит шума." },
    effects = { sp("chance_to_hit", { id = "bfw_bgaim", unique_id = "bfw_bg_poacher", name = "лесная сноровка",
      description = "+10% к попаданию, когда боец стоит в лесу или на болоте (только пока шанс попасть ниже 80%; " .. BGAIM_NOTE .. ").", add = 10, T.filter_base_value { less_than = 80 },
      T.filter_self { T.filter_location { terrain = FOREST .. "," .. SWAMP } } }) } },
  deserter = { name = "дезертир", fname = "дезертирка", story = "однажды уже бежал с поля боя",
    desc = "Однажды уже бежал с поля боя и умеет уходить: пока у бойца меньше половины здоровья, он не задерживается в зоне контроля врагов.",
    on = "fight", test = function(u, x) return x.pre * 2 >= u.max_hitpoints and u.hitpoints * 2 < u.max_hitpoints end,
    lines = { "Не в первый раз уношу ноги.", "Живым я полезнее." },
    effects = { ab("skirmisher", { id = "bfw_bg_deserter", name = "старая привычка", female_name = "старая привычка",
      description = "Пока у бойца меньше половины здоровья, он не задерживается в зоне контроля врагов.", affect_self = true,
      T.filter { formula = "hitpoints * 2 < max_hitpoints" } }) } },
  smith = { name = "сын кузнеца", fname = "дочь кузнеца", story = "вырос у кузнечного горна",
    desc = "Вырос у кузнечного горна и к жару привычен: +10% к сопротивлению огню.",
    on = "fight", test = function(u, x) return x.hit and x.oppw and x.oppw.type == "fire" end,
    lines = { "У отцовского горна было жарче.", "Огонь? Я с ним вырос." },
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { fire = -10 } } } },
  novice = { name = "храмовый послушник", fname = "храмовая послушница", story = "в юности служил при храме",
    desc = "В юности служил при храме и не боится мёртвых: +10% к урону против нежити.",
    on = "fight", test = function(u, x) return x.opp_race == "undead" end,
    lines = { "Свет развеет тебя, тварь.", "Я помню слова старого жреца..." },
    effects = { sp("damage", { id = "bfw_bg_novice", name = "молитва послушника",
      description = "+10% к урону против нежити.", multiply = 1.1, T.filter_opponent { race = "undead" } }) } },
  smuggler = { name = "контрабандист", fname = "контрабандистка", story = "водил контрабанду через деревни",
    desc = "Водил контрабанду через деревни и умеет там затаиться: в деревне враги не видят бойца, пока не подойдут вплотную.",
    on = "capture",
    lines = { "Тут у меня когда-то был тайник.", "Местные меня не выдадут." },
    effects = { ab("hides", { id = "bfw_bg_smuggler", name = "свой человек", female_name = "свой человек",
      description = "В деревне враги не видят этого бойца, пока не подойдут вплотную.", affect_self = true,
      T.filter { T.filter_location { terrain = VILLAGE } } }) } },
  convict = { name = "каторжник", fname = "каторжница", story = "прошёл каторгу",
    desc = "Прошёл каторгу, где дрался со всеми сразу: +10% к урону, когда рядом два врага и больше (не складывается с похожими бонусами ярости).",
    on = "fight", test = function(u, x) return enemies_adjacent(u) >= 2 end,
    lines = { "На каторге было теснее.", "Ну, подходите по одному. Или все сразу." },
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_bg_convict", name = "каторжная злость",
      description = "+10% к урону, когда рядом два врага и больше.", multiply = 1.1,
      T.filter_self { T.filter_adjacent { is_enemy = true, count = "2-6" } } }) } },
  exile = { name = "изгнанник", fname = "изгнанница", story = "долгие годы скитался в одиночку",
    desc = "Долгие годы скитался в одиночку: когда рядом нет союзников, попадает на 10% чаще.",
    on = "fight", test = function(u, x) return alone(u) end,
    lines = { "Один я привык.", "Никого рядом. Так даже проще." },
    effects = { sp("chance_to_hit", { id = "bfw_bgaim", unique_id = "bfw_bg_exile", name = "одиночка",
      description = "+10% к попаданию, когда рядом нет союзников (только пока шанс попасть ниже 80%; " .. BGAIM_NOTE .. ").", add = 10, T.filter_base_value { less_than = 80 },
      T.filter_self { T["not"] { T.filter_adjacent { is_enemy = false } } } }) } },
  grove = { name = "дитя рощи", fname = "дитя рощи", story = "вырос среди древних деревьев",
    desc = "Вырос среди древних деревьев: в лесу +10% к сопротивлению режущему и колющему урону (не выше 50%).",
    on = "fight", test = function(u, x) return on_terrain(u, FOREST) end,
    lines = { "Деревья помнят меня.", "Здесь я дома." },
    effects = { ab("resistance", { id = "bfw_bg_grove", name = "защита рощи", female_name = "защита рощи",
      description = "В лесу +10% к сопротивлению режущему и колющему урону (не выше 50%).",
      add = 10, max_value = 50, apply_to = "blade,pierce", affect_self = true,
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_location { terrain = FOREST } } }) } },
  borderer = { name = "сын пограничья", fname = "дочь пограничья", story = "вырос на границе, в вечных стычках с орками",
    desc = "Вырос на границе, в вечных стычках с орками: против орков, гоблинов и троллей попадает на 10% чаще.",
    on = "fight", test = function(u, x) return x.opp_race == "orc" or x.opp_race == "goblin" or x.opp_race == "troll" end,
    lines = { "Старые знакомые.", "Я помню, как горела наша застава." },
    effects = { sp("chance_to_hit", { id = "bfw_bgaim", unique_id = "bfw_bg_borderer", name = "пограничная выучка",
      description = "+10% к попаданию против орков, гоблинов и троллей (только пока шанс попасть ниже 80%; " .. BGAIM_NOTE .. ").", add = 10, T.filter_base_value { less_than = 80 },
      T.filter_opponent { race = "orc,goblin,troll" } }) } },
  nightwatch = { name = "ночной дозорный", fname = "ночная дозорная", story = "годами стоял в ночных дозорах",
    desc = "Годами стоял в ночных дозорах: ночью враги попадают по нему на 10% реже.",
    on = "fight", test = function(u, x) return at_night(u) end,
    lines = { "Ночь — моё время.", "Я вижу тебя, тень." },
    effects = { sp("chance_to_hit", { id = "bfw_bg_nightwatch", name = "ночной глаз",
      description = "Ночью враги попадают по бойцу на 10% реже (но не реже чем в 20% случаев).", sub = 10, apply_to = "opponent",
      min_value = 20, T.filter_base_value { greater_than = 20 },
      T.filter_self { T.filter_location { time_of_day = "chaotic" } } }) } },
  miner = { name = "рудокоп", fname = "рудокопка", story = "полжизни провёл в забоях",
    desc = "Полжизни провёл в забоях: в пещерах и горах +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
    on = "fight", test = function(u, x) return on_terrain(u, CAVE_MTN) end,
    lines = { "Камень — он свой, родной.", "Под землёй я дома." },
    effects = { ab("resistance", { id = "bfw_bg_miner", name = "чутьё рудокопа", female_name = "чутьё рудокопа",
      description = "В пещерах и горах +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
      add = 10, max_value = 50, apply_to = "blade,pierce,impact", affect_self = true,
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_location { terrain = CAVE_MTN } } }) } },
  brewer = { name = "пивовар", fname = "пивоварка", story = "держал пивоварню и пробовал всё, что варил",
    desc = "Держал пивоварню и пробовал всё, что варил: яд на него не действует.",
    on = "fight", test = function(u, x) return u.status.poisoned end,
    lines = { "Тьфу. Моё пиво было горше.", "Яд? Видал я отраву и похуже." },
    effects = { T.effect { apply_to = "status", add = "unpoisonable" } } },
  runes = { name = "ученик рунописца", fname = "ученица рунописца", story = "учился у рунописца",
    desc = "Учился у рунописца и знает защитные знаки: +10% к сопротивлению мистическому урону.",
    on = "fight", test = function(u, x) return x.hit and x.oppw and (x.oppw.type == "arcane" or x.oppw.type == "fire" or x.oppw.type == "cold") end,
    lines = { "Старый мастер учил меня этому знаку.", "Руна держит. Пока держит." },
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { arcane = -10 } } } },
  outcast = { name = "изгнанный из клана", fname = "изгнанная из клана", story = "был изгнан из родного клана",
    desc = "Был изгнан из родного клана и дерётся, будто ему нечего терять: +15% к урону, пока у него меньше половины здоровья (не складывается с похожими бонусами ярости).",
    on = "fight", test = function(u, x) return x.pre * 2 >= u.max_hitpoints and u.hitpoints * 2 < u.max_hitpoints end,
    lines = { "Мне нечего терять.", "Клан отрёкся от меня. Посмотрим, кто прав." },
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_bg_outcast", name = "нечего терять",
      description = "+15% к урону, пока у бойца меньше половины здоровья.", multiply = 1.15,
      T.filter_self { formula = "hitpoints * 2 < max_hitpoints" } }) } },
  pit = { name = "боец ям", fname = "боец ям", story = "дрался в бойцовых ямах",
    desc = "Дрался в бойцовых ямах: в обороне бьёт в ближнем бою на 15% сильнее.",
    on = "fight", test = function(u, x) return x.killed and x.myw and x.myw.range == "melee" end,
    lines = { "В яме за такое платили золотом.", "Следующий!" },
    effects = { sp("damage", { id = "bfw_bg_pit", name = "закалка ям",
      description = "+15% к урону в обороне.", multiply = 1.15, active_on = "defense" }, "melee") } },
  runaway = { name = "беглый раб", fname = "беглая рабыня", story = "бежал из неволи у людей",
    desc = "Бежал из неволи у людей и знает их повадки: против людей попадает на 10% чаще.",
    on = "fight", test = function(u, x) return x.opp_race == "human" end,
    lines = { "Я помню твои цепи, человек.", "Больше никто не наденет на меня ошейник." },
    effects = { sp("chance_to_hit", { id = "bfw_bgaim", unique_id = "bfw_bg_runaway", name = "память неволи",
      description = "+10% к попаданию против людей (только пока шанс попасть ниже 80%; " .. BGAIM_NOTE .. ").", add = 10, T.filter_base_value { less_than = 80 },
      T.filter_opponent { race = "human" } }) } },
  raider = { name = "разоритель", fname = "разорительница", story = "в былые годы грабил деревни",
    desc = "В былые годы грабил деревни: +10% к урону, когда стоит в деревне (не складывается с похожими бонусами ярости).",
    on = "capture",
    lines = { "Ну, что тут у вас припрятано?", "Знакомое дело." },
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_bg_raider", name = "хозяин деревни",
      description = "+10% к урону, когда боец стоит в деревне.", multiply = 1.1,
      T.filter_self { T.filter_location { terrain = VILLAGE } } }) } },
  diver = { name = "ловец жемчуга", fname = "ныряльщица за жемчугом", story = "нырял за жемчугом на глубине",
    desc = "Нырял за жемчугом на глубине: в глубокой воде враги не видят бойца, пока не подойдут вплотную.",
    on = "fight", test = function(u, x) return on_terrain(u, DEEP) end,
    lines = { "Глубина — мой дом.", "Здесь меня не найдут." },
    effects = { ab("hides", { id = "bfw_bg_diver", name = "в глубине", female_name = "в глубине",
      description = "В глубокой воде враги не видят этого бойца, пока не подойдут вплотную.", affect_self = true,
      T.filter { T.filter_location { terrain = DEEP } } }) } },
  coast = { name = "береговой страж", fname = "береговая стражница", story = "нёс службу в береговой страже",
    desc = "Нёс службу в береговой страже: на мелководье, рифах и бродах +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
    on = "fight", test = function(u, x) return on_terrain(u, SHALLOW) end,
    lines = { "Риф держит — и я держу.", "Этот берег я уже защищал." },
    effects = { ab("resistance", { id = "bfw_bg_coast", name = "береговая служба", female_name = "береговая служба",
      description = "На мелководье, рифах и бродах +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
      add = 10, max_value = 50, apply_to = "blade,pierce,impact", affect_self = true,
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_location { terrain = SHALLOW } } }) } },
  memory = { name = "помнящий прошлое", fname = "помнящая прошлое", story = "вспоминает, кем был при жизни",
    desc = "Смутно помнит, кем был при жизни: +10% к урону против людей.",
    on = "fight", test = function(u, x) return x.opp_race == "human" end,
    lines = { "Я... знал таких, как ты.", "Когда-то и я был живым." },
    effects = { sp("damage", { id = "bfw_bg_memory", name = "отголосок жизни",
      description = "+10% к урону против людей.", multiply = 1.1, T.filter_opponent { race = "human" } }) } },
  crypt = { name = "страж склепа", fname = "стражница склепа", story = "веками сторожил склеп",
    desc = "Веками сторожил склеп: ночью при защите +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
    on = "fight", test = function(u, x) return x.role == "defense" and at_night(u) end,
    lines = { "Никто не пройдёт.", "Я стоял так сотню лет." },
    effects = { ab("resistance", { id = "bfw_bg_crypt", name = "ночная стража", female_name = "ночная стража",
      description = "Ночью при защите +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
      add = 10, max_value = 50, apply_to = "blade,pierce,impact", affect_self = true, active_on = "defense",
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_location { time_of_day = "chaotic" } } }) } },
  swamp = { name = "болотный охотник", fname = "болотная охотница", story = "охотился на болотах",
    desc = "Охотился на болотах: на болоте попадает на 10% чаще.",
    on = "fight", test = function(u, x) return on_terrain(u, SWAMP) end,
    lines = { "Трясина — лучший союзник.", "Шаг влево — и ты мой." },
    effects = { sp("chance_to_hit", { id = "bfw_bgaim", unique_id = "bfw_bg_swamp", name = "болотная сноровка",
      description = "+10% к попаданию, когда боец стоит на болоте (только пока шанс попасть ниже 80%; " .. BGAIM_NOTE .. ").", add = 10, T.filter_base_value { less_than = 80 },
      T.filter_self { T.filter_location { terrain = SWAMP } } }) } },
  lastman = { name = "последний из отряда", fname = "последняя из отряда", story = "когда-то уже пережил гибель своего отряда",
    desc = "Когда-то уже пережил гибель своего отряда: когда рядом нет союзников, враги попадают по нему на 10% реже.",
    on = "ally_fell",
    lines = { "Опять... Опять я остаюсь один.", "Я выжил тогда. Выживу и сейчас." },
    effects = { sp("chance_to_hit", { id = "bfw_bg_lastman", name = "выживший",
      description = "Когда рядом нет союзников, враги попадают по бойцу на 10% реже (но не реже чем в 20% случаев).", sub = 10, apply_to = "opponent",
      min_value = 20, T.filter_base_value { greater_than = 20 },
      T.filter_self { T["not"] { T.filter_adjacent { is_enemy = false } } } }) } },
}

-- female grammatical forms (story for the chronicle, desc for the trait, lines spoken on reveal)
local BG_F = {
  poacher = { story = "когда-то промышляла в чужих лесах", desc = "Когда-то промышляла в чужих лесах: в лесу и на болоте попадает на 10% чаще." },
  deserter = { story = "однажды уже бежала с поля боя",
    desc = "Однажды уже бежала с поля боя и умеет уходить: пока у неё меньше половины здоровья, она не задерживается в зоне контроля врагов.",
    lines = { "Не в первый раз уношу ноги.", "Живой я полезнее." } },
  smith = { story = "выросла у кузнечного горна", desc = "Выросла у кузнечного горна и к жару привычна: +10% к сопротивлению огню." },
  novice = { story = "в юности служила при храме", desc = "В юности служила при храме и не боится мёртвых: +10% к урону против нежити." },
  smuggler = { story = "водила контрабанду через деревни",
    desc = "Водила контрабанду через деревни и умеет там затаиться: в деревне враги не видят её, пока не подойдут вплотную." },
  convict = { story = "прошла каторгу",
    desc = "Прошла каторгу, где дралась со всеми сразу: +10% к урону, когда рядом два врага и больше (не складывается с похожими бонусами ярости)." },
  exile = { story = "долгие годы скиталась в одиночку", desc = "Долгие годы скиталась в одиночку: когда рядом нет союзников, попадает на 10% чаще.",
    lines = { "Одна я привыкла.", "Никого рядом. Так даже проще." } },
  grove = { story = "выросла среди древних деревьев",
    desc = "Выросла среди древних деревьев: в лесу +10% к сопротивлению режущему и колющему урону (не выше 50%)." },
  borderer = { story = "выросла на границе, в вечных стычках с орками",
    desc = "Выросла на границе, в вечных стычках с орками: против орков, гоблинов и троллей попадает на 10% чаще." },
  nightwatch = { story = "годами стояла в ночных дозорах", desc = "Годами стояла в ночных дозорах: ночью враги попадают по ней на 10% реже." },
  miner = { story = "полжизни провела в забоях",
    desc = "Полжизни провела в забоях: в пещерах и горах +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%)." },
  brewer = { story = "держала пивоварню и пробовала всё, что варила", desc = "Держала пивоварню и пробовала всё, что варила: яд на неё не действует." },
  runes = { story = "училась у рунописца", desc = "Училась у рунописца и знает защитные знаки: +10% к сопротивлению мистическому урону." },
  outcast = { story = "была изгнана из родного клана",
    desc = "Была изгнана из родного клана и дерётся, будто ей нечего терять: +15% к урону, пока у неё меньше половины здоровья (не складывается с похожими бонусами ярости)." },
  pit = { story = "дралась в бойцовых ямах", desc = "Дралась в бойцовых ямах: в обороне бьёт в ближнем бою на 15% сильнее." },
  runaway = { story = "бежала из неволи у людей", desc = "Бежала из неволи у людей и знает их повадки: против людей попадает на 10% чаще." },
  raider = { story = "в былые годы грабила деревни",
    desc = "В былые годы грабила деревни: +10% к урону, когда стоит в деревне (не складывается с похожими бонусами ярости)." },
  diver = { story = "ныряла за жемчугом на глубине",
    desc = "Ныряла за жемчугом на глубине: в глубокой воде враги не видят её, пока не подойдут вплотную." },
  coast = { story = "несла службу в береговой страже",
    desc = "Несла службу в береговой страже: на мелководье, рифах и бродах +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%)." },
  memory = { story = "вспоминает, кем была при жизни", desc = "Смутно помнит, кем была при жизни: +10% к урону против людей.",
    lines = { "Я... знала таких, как ты.", "Когда-то и я была живой." } },
  crypt = { story = "веками сторожила склеп",
    desc = "Веками сторожила склеп: ночью при защите +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
    lines = { "Никто не пройдёт.", "Я стояла так сотню лет." } },
  swamp = { story = "охотилась на болотах", desc = "Охотилась на болотах: на болоте попадает на 10% чаще." },
  lastman = { story = "когда-то уже пережила гибель своего отряда",
    desc = "Когда-то уже пережила гибель своего отряда: когда рядом нет союзников, враги попадают по ней на 10% реже.",
    lines = { "Опять... Опять я остаюсь одна.", "Я выжила тогда. Выживу и сейчас." } },
}
-- the text of a background in the unit's grammatical gender
local function bgt(u, id, key)
  local b = BG[id]
  local f = u and u.gender == "female" and BG_F[id]
  return (f and f[key]) or (b and b[key])
end

local BG_POOL = {
  human = { "poacher", "deserter", "smith", "novice", "smuggler", "convict" },
  elf = { "exile", "grove", "borderer", "nightwatch" },
  dwarf = { "miner", "brewer", "runes", "outcast" },
  orc = { "pit", "runaway", "raider", "deserter" },
  goblin = { "pit", "runaway", "raider", "convict" },
  merman = { "diver", "coast", "smuggler", "lastman" },
  undead = { "memory", "crypt", "lastman" },
  lizard = { "swamp", "exile", "raider", "lastman" },
  other = { "deserter", "convict", "exile", "lastman" },
}
BG_POOL.dunefolk = BG_POOL.human
BG_POOL.naga = BG_POOL.merman
-- content C1: backgrounds II (lua/bfw_more_data.lua). Assigned backgrounds live in u.variables.bfw_bg, so fighters of
-- older saves keep theirs; new recruits roll from the longer lists.
if BFW_MORE and BFW_MORE.bg then
  for id, b in pairs(BFW_MORE.bg) do if not BG[id] then BG[id] = b end end
  for id, f in pairs(BFW_MORE.bg_f or {}) do if not BG_F[id] then BG_F[id] = f end end
  for race, list in pairs(BFW_MORE.bg_pool_add or {}) do
    local base = BG_POOL[race]
    if base then
      local copy = {}
      for _, x in ipairs(base) do copy[#copy + 1] = x end
      for _, x in ipairs(list) do if BG[x] then copy[#copy + 1] = x end end
      BG_POOL[race] = copy
    end
  end
  for race, list in pairs(BFW_MORE.bg_pool_own or {}) do
    local own = {}
    for _, x in ipairs(list) do if BG[x] then own[#own + 1] = x end end
    BG_POOL[race] = own
  end
end

local function bg_reveal(u)
  local v = u.variables
  local id = v.bfw_bg
  local b = id and BG[id]
  if not b or v.bfw_bg_on then return false end
  v.bfw_bg_on = true
  if has_mod(u, "trait", "bfw_bg_" .. id) then return false end
  add_mod(u, "trait", with_effects({ id = "bfw_bg_" .. id, name = b.name, female_name = b.fname, description = bgt(u, id, "desc") }, b.effects))
  rescap(u)
  local fem = u.gender == "female"
  local nm = fem and b.fname or b.name
  local lines = bgt(u, id, "lines")
  local line = lines[hash(u.id .. ":bgline") % #lines + 1]
  if u.valid == "map" then
    wesnoth.interface.float_label(u.x, u.y, "<span color='#e8c890'>прошлое: " .. nm .. "</span>\n<span color='#ffffff'><i>«" .. line .. "»</i></span>")
  end
  if bfw.chron_v then bfw.chron_v("bg", u, { x = bgt(u, id, "story"), y = nm })
  else chron(uname(u) .. ": открывается прошлое — " .. bgt(u, id, "story") .. " (" .. nm .. ").") end
  hint_once("bfw_hint_bg", u)
  v.bfw_gear = true
  return true
end

-- content C1 (road event «Старый знакомый»): open a fighter's background now
function bfw.depth_bg_reveal(u)
  if not u or not u.valid or not u.variables.bfw_bg or u.variables.bfw_bg_on then return false end
  return bg_reveal(u)
end

local function bg_check(u, on, x)
  if not u or not u.valid or u.side ~= 1 then return false end
  local v = u.variables
  if v.bfw_bg_on or not v.bfw_bg then return false end
  local b = BG[v.bfw_bg]
  if not b or b.on ~= on then return false end
  if b.test and not b.test(u, x or {}) then return false end
  return bg_reveal(u)
end

-- ===================================================================
-- «Дар»: hidden gifts
-- ===================================================================
local GIFTS = {
  { id = "second_wind", name = "второе дыхание",
    desc = "Когда у бойца меньше половины здоровья, в начале хода он восстанавливает 6 здоровья.",
    ok = function(u, ids) return u.race ~= "undead" and u.race ~= "mechanical" end,
    effects = { ab("regenerate", { id = "bfw_gift_second_wind", name = "второе дыхание", female_name = "второе дыхание",
      description = "Когда у бойца меньше половины здоровья, в начале хода он восстанавливает 6 здоровья.",
      value = 6, affect_self = true, T.filter { formula = "hitpoints * 2 < max_hitpoints" } }) } },
  { id = "elusive", name = "неуловимость",
    desc = "Пока рядом с бойцом не больше одного врага, он не задерживается в зоне контроля врагов.",
    ok = function(u, ids) return not ids.skirmisher end,
    effects = { ab("skirmisher", { id = "bfw_gift_elusive", name = "неуловимый", female_name = "неуловимая",
      description = "Пока рядом с бойцом не больше одного врага, он не задерживается в зоне контроля врагов.", affect_self = true,
      T.filter { T.filter_adjacent { is_enemy = true, count = "0-1" } } }) } },
  { id = "blood", name = "кровь древних",
    desc = "Пока у бойца полное здоровье, его атаки ближнего боя наносят на 15% больше урона (не складывается с другими бонусами доблести).",
    ok = function(u, ids) return has_range(u, "melee") end,
    effects = { sp("damage", { id = "bfw_honor", unique_id = "bfw_gift_blood", name = "кровь древних",
      description = "+15% к урону, пока у бойца полное здоровье. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.15,
      T.filter_self { formula = "hitpoints = max_hitpoints" } }, "melee") } },
  { id = "seer", name = "провидец",
    desc = "Боец чувствует ход времени: неблагоприятное время суток не ослабляет его.",
    ok = function(u, ids) return (u.alignment == "lawful" or u.alignment == "chaotic") and not u:matches { trait = "fearless" } end,
    effects = { T.effect { apply_to = "fearless", set = true } } },
  { id = "iron_will", name = "железная воля",
    desc = "Ни яд, ни замедление не действуют на бойца.",
    ok = function(u, ids) return u.race ~= "undead" and u.race ~= "mechanical" end,
    effects = { T.effect { apply_to = "status", add = "unslowable,unpoisonable" } } },
  { id = "ward", name = "оберег",
    desc = "Боец и соседние союзники получают +10% ко всем сопротивлениям (не выше 50%).",
    ok = function(u, ids) return u:matches { T.has_attack { special_id = "magical" } } end,
    mage = true,
    effects = { ab("resistance", { id = "bfw_gift_ward", name = "оберег", female_name = "оберег",
      description = "Боец и соседние союзники получают +10% ко всем сопротивлениям (не выше 50%).",
      add = 10, max_value = 50, affect_self = true, affect_allies = true,
      T.filter_base_value { less_than = 50 }, T.affect_adjacent {} }) } },
  { id = "cold_blood", name = "хладнокровие",
    desc = "Если рядом нет других врагов, кроме цели, дальние атаки бойца в нападении попадают не реже чем в 60% случаев.",
    ok = function(u, ids) return has_range(u, "ranged") and not u:matches { T.has_attack { range = "ranged", special_id = "marksman" } } end,
    effects = { sp("chance_to_hit", { id = "bfw_gift_cold_blood", name = "хладнокровие",
      description = "Если рядом нет других врагов, кроме цели, в нападении эта атака попадает не реже чем в 60% случаев.",
      value = 60, cumulative = true, active_on = "offense",
      -- the target is always adjacent: count = "2-6" (until patch 0088 the filter had none and never matched)
      T.filter_self { T["not"] { T.filter_adjacent { is_enemy = true, count = "2-6" } } } }, "ranged") } },
  { id = "thirst", name = "жажда жизни",
    desc = "Пока у бойца меньше половины здоровья, его удары в ближнем бою вытягивают жизнь из врага.",
    ok = function(u, ids) return has_range(u, "melee") and u.race ~= "undead" and u.race ~= "mechanical" end,
    effects = { sp("drains", { id = "bfw_gift_thirst", name = "жажда жизни",
      description = "Пока у бойца меньше половины здоровья, он восстанавливает половину нанесённого урона.", value = 50,
      T.filter_self { formula = "hitpoints * 2 < max_hitpoints" } }, "melee") } },
}

-- content C1: gifts II
if BFW_MORE and BFW_MORE.gifts then for _, g in ipairs(BFW_MORE.gifts) do GIFTS[#GIFTS + 1] = g end end
local GIFT_BY = {}
for _, g in ipairs(GIFTS) do GIFT_BY[g.id] = g end

local WHY = {
  scar = "на краю гибели",
  champion = "сразив вражеского чемпиона",
  brink = "выстояв на последнем издыхании",
}
for k, v in pairs(BFW_MORE and BFW_MORE.gift_why or {}) do WHY[k] = v end

local function gift_awaken(u, why)
  if not u or not u.valid or u.side ~= 1 or u.variables.bfw_gift ~= "dormant" then return false end
  if bfw.slot_free and not bfw.slot_free(u) then return false end   -- «Отличия» full: the gift stays dormant
  local ids = idset(u)
  local pool, mage = {}, nil
  for _, g in ipairs(GIFTS) do
    if g.ok(u, ids) then
      pool[#pool + 1] = g
      if g.mage then mage = g end
    end
  end
  if #pool == 0 then u.variables.bfw_gift = "none" return false end
  local h = hash(u.id .. ":giftkind")
  -- mages lean towards the ward
  local g = (mage and h % 2 == 0) and mage or pool[(h // 2) % #pool + 1]
  u.variables.bfw_gift = g.id
  add_mod(u, "object", with_effects({ id = "bfw_gift_" .. g.id, name = "Дар: " .. g.name, description = g.desc,
    duration = "forever", take_only_once = false }, g.effects))
  rescap(u)
  flash(u)
  sfx("bfw/gift.ogg")
  label(u, "пробуждается дар: " .. g.name, "#d0a0ff")
  chron(uname(u) .. ", " .. (WHY[why] or "в час испытаний") .. ", открывает в себе дар — «" .. g.name .. "».")
  hint_once("bfw_hint_gift", u)
  u.variables.bfw_gear = true
  return true
end

bfw.depth_gift_awaken = function(u, why) return gift_awaken(u, why) end   -- content C1 (road event «Болотная ведьма»)

-- ===================================================================
-- secret assignment (recruit, recall, placement, prestart for old saves)
-- ===================================================================
local function depth_assign(u)
  if not u or not u.valid or u.side ~= 1 or not player_side(1) then return end
  local v = u.variables
  if v.bfw_depth_rolled then return end
  if u.canrecruit or (u.role and u.role ~= "") or outsider(u) or u.race == "mechanical" or #u.attacks == 0 then return end
  if not tostring(u.id):match("%-%d+$") then return end   -- named heroes have their own story
  if not wml.variables.bfw_seed then return end           -- set at prestart; try again later
  v.bfw_depth_rolled = true
  local pool = BG_POOL[u.race] or BG_POOL.other
  v.bfw_bg = pool[hash(u.id .. ":bg") % #pool + 1]
  if hash(u.id .. ":gift") % 8 == 0 then v.bfw_gift = "dormant" end
end

-- ===================================================================
-- «Выучка»: lessons
-- ===================================================================
local LESSON_NEED, LESSON_CAP_SCN = 6, 3

local function teaches_healing(n, ids)
  if not ids.healing then return false end
  local a = wml.get_child(n.__cfg, "abilities")
  if not a then return false end
  for i = 1, #a do
    local tag = a[i]
    if tag[1] == "heals" and tag[2].id == "healing" and (tonumber(tag[2].value) or 99) <= 4 then return true end
  end
  return false
end

local function hide_lesson(id, name, where, terrain_or_tod, teach_ids)
  local filt = { formula = "self.resting" }
  if terrain_or_tod == "night" then filt[1] = T.filter_location { time_of_day = "chaotic" }
  else filt[1] = T.filter_location { terrain = terrain_or_tod } end
  return { id = id, name = name,
    desc = "Если боец не двигался весь прошлый ход, " .. where .. " враги не видят его, пока не подойдут вплотную.",
    teach = function(n, ids) for _, t in ipairs(teach_ids) do if ids[t] then return true end end return false end,
    has = function(u, ids) for _, t in ipairs(teach_ids) do if ids[t] then return true end end return false end,
    can = function(u, ids) return true end,
    effects = { ab("hides", { id = "bfw_ls_" .. id, name = name, female_name = name,
      description = "Если боец не двигался весь прошлый ход, " .. where .. " враги не видят его, пока не подойдут вплотную.",
      affect_self = true, T.filter(filt) }) } }
end

local LESSONS = {
  { id = "step", name = "лёгкий шаг",
    desc = "Пока рядом с бойцом не больше одного врага, он не задерживается в зоне контроля врагов.",
    teach = function(n, ids) return ids.skirmisher end,
    has = function(u, ids) return ids.skirmisher end,
    can = function(u, ids) return true end,
    effects = { ab("skirmisher", { id = "bfw_ls_step", name = "лёгкий шаг", female_name = "лёгкий шаг",
      description = "Пока рядом с бойцом не больше одного врага, он не задерживается в зоне контроля врагов.",
      affect_self = true, T.filter { T.filter_adjacent { is_enemy = true, count = "0-1" } } }) } },
  hide_lesson("forest", "лесной схрон", "в лесу", FOREST, { "ambush" }),
  hide_lesson("night", "ночная тень", "ночью", "night", { "nightstalk" }),
  hide_lesson("village", "свой среди своих", "в деревне", VILLAGE, { "concealment" }),
  hide_lesson("water", "тихая заводь", "в глубокой воде и на болоте", DEEP .. "," .. SWAMP, { "submerge", "swamp_lurk" }),
  { id = "steady", name = "выдержка",
    desc = "При защите сопротивления бойца выше на 10% (не выше 40%). Уязвимости не меняются.",
    teach = function(n, ids) return ids.steadfast end,
    has = function(u, ids) return ids.steadfast end,
    can = function(u, ids) return true end,
    effects = { ab("resistance", { id = "bfw_ls_steady", name = "выдержка", female_name = "выдержка",
      description = "При защите сопротивления бойца выше на 10% (не выше 40%). Уязвимости не меняются.",
      add = 10, max_value = 40, affect_self = true, active_on = "defense",
      T.filter_base_value { greater_than = 0, less_than = 40 } }) } },
  { id = "shield", name = "щит товарища",
    desc = "При защите, если рядом есть союзник: +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
    teach = function(n, ids) return ids.bfw_shield_wall end,
    has = function(u, ids) return ids.bfw_shield_wall end,
    can = function(u, ids) return true end,
    effects = { ab("resistance", { id = "bfw_ls_shield", name = "щит товарища", female_name = "щит товарища",
      description = "При защите, если рядом есть союзник: +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
      add = 10, max_value = 50, apply_to = "blade,pierce,impact", affect_self = true, active_on = "defense",
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_adjacent { is_enemy = false } } }) } },
  { id = "first", name = "встречный удар",
    desc = "Пока у бойца не меньше половины здоровья, его атаки ближнего боя бьют первыми, даже в защите.",
    teach = function(n, ids) return innate_special(n, "melee", "firststrike") end,
    has = function(u, ids) return innate_special(u, "melee", "firststrike") end,
    can = function(u, ids) return has_range(u, "melee") end,
    effects = { sp("firststrike", { id = "bfw_ls_first", name = "встречный удар",
      description = "Пока у бойца не меньше половины здоровья, эта атака бьёт первой, даже в защите.",
      T.filter_self { formula = "hitpoints * 2 >= max_hitpoints" } }, "melee") } },
  { id = "bandage", name = "перевязка",
    desc = "Соседние союзники восстанавливают 2 здоровья в начале хода (лечение от разных лекарей не складывается).",
    teach = teaches_healing,
    has = function(u, ids) return ids.healing or ids.curing end,
    can = function(u, ids) return true end,
    effects = { ab("heals", { id = "bfw_ls_bandage", name = "перевязка", female_name = "перевязка",
      description = "Соседние союзники восстанавливают 2 здоровья в начале хода.",
      value = 2, affect_allies = true, affect_self = false, T.affect_adjacent {} }) } },
  { id = "aim", name = "твёрдая рука",
    desc = "В нападении дальние атаки бойца попадают не реже чем в 50% случаев.",
    teach = function(n, ids) return innate_special(n, "ranged", "marksman") end,
    has = function(u, ids) return innate_special(u, "ranged", "marksman") end,
    can = function(u, ids) return has_range(u, "ranged") end,
    effects = { sp("chance_to_hit", { id = "bfw_ls_aim", name = "твёрдая рука",
      description = "В нападении эта атака попадает не реже чем в 50% случаев.", value = 50, cumulative = true,
      active_on = "offense" }, "ranged") } },
}
local LESSON_BY = {}
for i, l in ipairs(LESSONS) do l.order = i LESSON_BY[l.id] = l end

-- older saves (patch 0022): revealed backgrounds and awakened gifts whose effects changed are rebuilt once
-- (r6 = 23: female backgrounds get their female text; the runes background says «мистическому урону»)
-- (24 = design review: the gift «кровь древних» joins the valour group bfw_honor; only that gift is rebuilt)
local DEPTH_V = 25   -- 25 (patch 0089): the gift «хладнокровие» gets its working filter (count=2-6)
local BG_REDO = { poacher = true, exile = true, borderer = true, runaway = true, swamp = true, nightwatch = true, lastman = true }
local GIFT_REDO = { elusive = true, blood = true, ward = true }
local function depth_refresh(u)
  local v = u.variables
  local old = tonumber(v.bfw_depth_v) or 0
  if old >= DEPTH_V then return end
  v.bfw_depth_v = DEPTH_V
  local moves, hp, changed = u.moves, u.hitpoints, false
  local bid = v.bfw_bg_on and v.bfw_bg
  local b = bid and BG[bid]
  if old < 23 and b and (BG_REDO[bid] or bid == "runes" or u.gender == "female") and has_mod(u, "trait", "bfw_bg_" .. bid) then
    wesnoth.units.remove_modifications(u, { id = "bfw_bg_" .. bid }, "trait")
    wesnoth.units.add_modification(u, "trait", with_effects({ id = "bfw_bg_" .. bid, name = b.name, female_name = b.fname, description = bgt(u, bid, "desc") }, b.effects))
    changed = true
  end
  local g = GIFT_BY[v.bfw_gift or ""]
  if g and ((old < 23 and GIFT_REDO[g.id]) or (old < 25 and g.id == "cold_blood") or g.id == "blood") and has_mod(u, "object", "bfw_gift_" .. g.id) then
    wesnoth.units.remove_modifications(u, { id = "bfw_gift_" .. g.id })
    wesnoth.units.add_modification(u, "object", with_effects({ id = "bfw_gift_" .. g.id, name = "Дар: " .. g.name, description = g.desc,
      duration = "forever", take_only_once = false }, g.effects))
    changed = true
  end
  if old < 23 and v.bfw_skill2 == "step" and LESSON_BY.step and has_mod(u, "object", "bfw_skill2") then
    local l = LESSON_BY.step
    wesnoth.units.remove_modifications(u, { id = "bfw_skill2" })
    wesnoth.units.add_modification(u, "object", with_effects({ id = "bfw_skill2", name = "Выучка: " .. l.name, description = l.desc,
      duration = "forever", take_only_once = false }, l.effects))
    changed = true
  end
  if changed then
    u.moves = math.min(moves, u.max_moves)
    u.hitpoints = math.max(1, math.min(hp, u.max_hitpoints))
    rescap(u)
  end
end


-- side 1 turn start (= positions held through the last turn): neighbours of another kind teach
local function lessons_accrue()
  local scn = wesnoth.scenario.id
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    local v = u.variables
    if u.level >= 1 and not outsider(u) and not u.status.petrified and (v.bfw_skill2 or not bfw.slot_free or bfw.slot_free(u)) then
      local got, any = {}, false
      for _, n in ipairs(wesnoth.units.find_on_map { T.filter_adjacent { id = u.id } }) do
        if n.type ~= u.type and not wesnoth.sides.is_enemy(u.side, n.side) and not n.status.petrified and not outsider(n) then
          local ids = idset(n)
          for _, l in ipairs(LESSONS) do
            if not got[l.id] and l.teach(n, ids) then got[l.id] = true any = true end
          end
        end
      end
      if any then
        if v.bfw_lscn ~= scn then
          for _, l in ipairs(LESSONS) do v["bfw_ln_" .. l.id] = nil end
          v.bfw_lscn = scn
        end
        local uids = idset(u)
        for _, l in ipairs(LESSONS) do
          if got[l.id] and v.bfw_skill2 ~= l.id and l.can(u, uids) and not l.has(u, uids) then
            local n = v["bfw_ln_" .. l.id] or 0
            if n < LESSON_CAP_SCN then
              v["bfw_ln_" .. l.id] = n + 1
              local p = (v["bfw_lp_" .. l.id] or 0) + 1
              v["bfw_lp_" .. l.id] = p
              if p == LESSON_NEED then
                label(u, u.gender == "female" and "кое-чему научилась" or "кое-чему научился", "#a0e0a0")
                hint_once("bfw_hint_lesson", u)
              end
            end
          end
        end
      end
    end
  end
end

-- «Боец» card, slot «Выучка»: what the fighter is watching and how far (patch 0089). { name, p, need } for every lesson
-- with points that he can still take (not his current one, not an ability he has), most points first.
function bfw.lesson_progress(u)
  local out = {}
  if not u or not u.valid then return out, LESSON_NEED end
  local v = u.variables
  local ids = idset(u)
  for _, l in ipairs(LESSONS) do
    local p = tonumber(v["bfw_lp_" .. l.id]) or 0
    if p > 0 and l.id ~= v.bfw_skill2 and l.can(u, ids) and not l.has(u, ids) then
      out[#out + 1] = { name = l.name, p = math.min(p, LESSON_NEED), need = LESSON_NEED, order = l.order }
    end
  end
  table.sort(out, function(a, b) if a.p ~= b.p then return a.p > b.p end return a.order < b.order end)
  return out, LESSON_NEED
end

-- bal2 (04 §3): giving a fighter his LAST free «Отличие» (medal, relic pass) closes «Выучка»: a lesson he is still
-- watching can then never be learned (no new lesson without a free slot). Short note for the choice lists ("" = none):
-- the lesson with the most points, as the «Боец» card sorts them.
function bfw.last_slot_lesson(u)
  if not u or not u.valid or u.variables.bfw_skill2 or not bfw.slots_used then return nil end
  if bfw.slots_used(u) ~= bfw.SLOTS - 1 then return nil end
  local lp = bfw.lesson_progress(u)
  return lp[1]
end
function bfw.last_slot_note(u, long)
  local l = bfw.last_slot_lesson(u)
  if not l then return "" end
  if long then
    return "\n\nЭто последнее свободное отличие бойца: приём «" .. l.name .. "» (" .. l.p .. "/" .. l.need
      .. ") он уже не сможет перенять — для выучки нужно свободное отличие."
  end
  return " · последнее отличие: приём «" .. l.name .. "» не поместится"
end

local function learn(u, l, old)
  local v = u.variables
  if old then
    wesnoth.units.remove_modifications(u, { id = "bfw_skill2" })
    v["bfw_lp_" .. old.id] = 0
  end
  v.bfw_skill2 = l.id
  v["bfw_lp_" .. l.id] = 0
  add_mod(u, "object", with_effects({ id = "bfw_skill2", name = "Выучка: " .. l.name, description = l.desc,
    duration = "forever", take_only_once = false }, l.effects))
  rescap(u)
  label(u, "выучка: " .. l.name, "#a0e0a0")
  chron(uname(u) .. " перенимает у товарищей приём «" .. l.name .. "»" .. (old and (" вместо «" .. old.name .. "»") or "") .. ".")
  hint_once("bfw_hint_lesson", u)
  v.bfw_gear = true
end

local function lessons_levelup(u)
  if not u or not u.valid or u.side ~= 1 or not player_side(1) or outsider(u) then return end
  local v = u.variables
  local ids = idset(u)
  local cur = v.bfw_skill2 and LESSON_BY[v.bfw_skill2]
  if not v.bfw_skill2 and bfw.slot_free and not bfw.slot_free(u) then return end   -- «Отличия» full: no new lesson
  -- the new type already has the full ability (or lost the weapon it needed): the lesser one goes
  if v.bfw_skill2 and (not cur or cur.has(u, ids) or not cur.can(u, ids)) then
    wesnoth.units.remove_modifications(u, { id = "bfw_skill2" })
    v.bfw_skill2 = nil
    cur = nil
  end
  local cands = {}
  for _, l in ipairs(LESSONS) do
    if l.id ~= v.bfw_skill2 and (v["bfw_lp_" .. l.id] or 0) >= LESSON_NEED and l.can(u, ids) and not l.has(u, ids) then
      cands[#cands + 1] = l
    end
  end
  if #cands == 0 then return end
  table.sort(cands, function(a, b)
    local pa, pb = v["bfw_lp_" .. a.id] or 0, v["bfw_lp_" .. b.id] or 0
    if pa ~= pb then return pa > pb end
    return a.order < b.order
  end)
  while #cands > 3 do table.remove(cands) end
  if not cur and #cands == 1 then
    learn(u, cands[1], nil)
    return
  end
  -- UI redesign §4.4 (mock_09): portrait, «Выучка — имя», 1–2 lines; what a lesson does is the option's second line
  local msg = uname(u) .. (u.gender == "female" and " присматривалась" or " присматривался") .. " к товарищам и может перенять один приём"
    .. (cur and (" (прежний, «" .. cur.name .. "», заменится).") or ".")
  local opts = {}
  for _, l in ipairs(cands) do opts[#opts + 1] = { image = bfw.gui and (bfw.gui.icon("lesson") .. "~SCALE_INTO(64,64)") or "misc/bfw/icons/lesson.png", label = "Перенять: " .. l.name, description = l.desc } end
  opts[#opts + 1] = { label = "Оставить как есть", description = "приём предложат снова, когда боец подсмотрит его заново" }
  local i = gui.get_user_choice({ speaker = "narrator", image = u.portrait or u.__cfg.image or "wesnoth-icon.png",
    caption = "Выучка — " .. uname(u), message = msg, side_for = 1 }, opts)
  local pick = cands[i]
  if pick then learn(u, pick, cur) return end
  -- declined (UX pass): the offered lessons are not asked again at the next level-up / AMLA; each comes back only
  -- once the fighter has watched it LESSON_NEED more times (its points restart; bfw_lesson_no lists the declined)
  local no = v.bfw_lesson_no or ","
  for _, l in ipairs(cands) do
    v["bfw_lp_" .. l.id] = 0
    if not no:find("," .. l.id .. ",", 1, true) then no = no .. l.id .. "," end
  end
  v.bfw_lesson_no = no
end

-- ===================================================================
-- hooks (wrapping bfw.lua's global entry points)
-- ===================================================================
local LAST = {}
-- patch 0100 (bal2 Д3): the engine fires «attack end» BEFORE the slain unit's «die» and removal, so at attack end the
-- target is still on the map (0 HP) and «killed» was always false: «бывший переписчик» / «боец ям» never opened from a
-- kill. The fight is recorded at attack end (KILL_PEND: killer, target, the killer's weapon) and the kill is confirmed in
-- the target's «die» (bfw.on_any_death: same target and killer ids); a target saved in «last breath» never dies, so it
-- does not count. Cleared at the next attack.
local KILL_PEND

local _attack = bfw.on_attack
function bfw.on_attack()
  if _attack then _attack() end
  LAST = {}
  KILL_PEND = nil
  safe(function()
    local a, d = cur_unit(1), cur_unit(2)
    LAST = {
      a_id = a and a.id, d_id = d and d.id,
      a_race = a and a.race, d_race = d and d.race,
      a_hp = a and a.hitpoints, d_hp = d and d.hitpoints,
      a_lvl = a and a.level, d_lvl = d and d.level, a_lead = a and a.canrecruit, d_lead = d and d.canrecruit,
      a_side = a and a.side, d_side = d and d.side,
      a_scar = a and a.variables.bfw_scar and true or false,
      d_scar = d and d.variables.bfw_scar and true or false,
    }
  end)
end

local function fight_after(u, x, had_scar)
  if not u or not u.valid or u.side ~= 1 or not player_side(1) then return end
  bg_check(u, "fight", x)
  if not had_scar and u.variables.bfw_scar then gift_awaken(u, "scar") end
end

local _attack_end = bfw.on_attack_end
function bfw.on_attack_end()
  local L = LAST
  LAST = {}
  if _attack_end then _attack_end() end
  safe(function()
    if not L.a_id then return end
    local c = wesnoth.current.event_context
    local wa, wd = wml.get_child(c, "weapon"), wml.get_child(c, "second_weapon")
    local a = wesnoth.units.find_on_map { id = L.a_id }[1]
    local d = L.d_id and wesnoth.units.find_on_map { id = L.d_id }[1]
    if a and a.side ~= L.a_side then a = nil end
    if d and d.side ~= L.d_side then d = nil end
    -- a target still on the map with 0 HP is about to die: confirmed by its «die» (KILL_PEND); one already gone counts
    local d_down = d and d.hitpoints <= 0
    local a_down = a and a.hitpoints <= 0
    if a then
      local x = { role = "offense", pre = L.a_hp or a.hitpoints, hit = a.hitpoints < (L.a_hp or 0),
        opp_race = L.d_race, opp_lvl = L.d_lvl, opp_lead = L.d_lead, killed = L.d_id ~= nil and not d, myw = wa, oppw = wd }
      fight_after(a, x, L.a_scar)
      if d_down and not a_down then KILL_PEND = { killer = a.id, target = d.id, x = x } end
    end
    if d then
      local x = { role = "defense", pre = L.d_hp or d.hitpoints, hit = d.hitpoints < (L.d_hp or 0),
        opp_race = L.a_race, opp_lvl = L.a_lvl, opp_lead = L.a_lead, killed = L.a_id ~= nil and not a, myw = wd, oppw = wa }
      fight_after(d, x, L.d_scar)
      if a_down and not d_down then KILL_PEND = { killer = d.id, target = a.id, x = x } end
    end
  end)
end

local _any_death = bfw.on_any_death
function bfw.on_any_death(dead, k)
  if _any_death then _any_death(dead, k) end
  safe(function()
    if not dead or not player_side(1) then return end
    local p = KILL_PEND
    if p and dead.id == p.target then
      KILL_PEND = nil
      if k and k.valid and k.id == p.killer then
        local x = {}
        for key, val in pairs(p.x) do x[key] = val end
        x.killed = true
        bg_check(k, "fight", x)
      end
    end
    if k and k.valid and k.side == 1 and dead.variables.bfw_champion then gift_awaken(k, "champion") end
    if dead.side == 1 and dead.valid == "map" and not outsider(dead) then
      for _, n in ipairs(wesnoth.units.find_on_map { side = 1, T.filter_adjacent { id = dead.id } }) do
        if n.id ~= dead.id then bg_check(n, "ally_fell") end
      end
    end
  end)
end

local _capture = bfw.on_capture
function bfw.on_capture()
  if _capture then _capture() end
  safe(function()
    local u = cur_unit(1)
    if u and u.side == 1 and player_side(1) and bg_check(u, "capture") then no_undo() end
  end)
end

local _recruit = bfw.on_recruit
function bfw.on_recruit()
  if _recruit then _recruit() end
  safe(function() depth_assign(cur_unit(1)) end)
end

local _placed = bfw.on_unit_placed
function bfw.on_unit_placed()
  if _placed then _placed() end
  safe(function() depth_assign(cur_unit(1)) end)
end

local _marks = bfw.prestart_marks
function bfw.prestart_marks()
  if _marks then _marks() end
  safe(function()
    if not player_side(1) then return end
    for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do depth_assign(u) depth_refresh(u) end
    for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do depth_assign(u) depth_refresh(u) end
  end)
end

local _turn = bfw.side_turn_reset
function bfw.side_turn_reset()
  if _turn then _turn() end
  if wesnoth.current.side ~= 1 or not player_side(1) then return end
  safe(function()
    -- survived the enemy turn on the brink (before healing)
    for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
      if u.variables.bfw_gift == "dormant" and u.hitpoints > 0 and u.hitpoints * 100 <= u.max_hitpoints * 15 then
        gift_awaken(u, "brink")
      end
    end
    if wesnoth.current.turn >= 2 then lessons_accrue() end
    -- deferred «Выучка» questions (see bfw.pers_levelup)
    for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
      if u.variables.bfw_lesson_due then
        u.variables.bfw_lesson_due = nil
        lessons_levelup(u)
      end
    end
  end)
end

local _levelup = bfw.pers_levelup
function bfw.pers_levelup()
  if _levelup then _levelup() end
  safe(function()
    local u = cur_unit(1)
    -- one modal window per level-up (lua/bfw_random.lua): after the luck note or an ascension, the «Выучка»
    -- question waits for the start of the unit side's next turn
    if u and bfw.ra_popup_taken and bfw.ra_popup_taken(u) then
      u.variables.bfw_lesson_due = true
      return
    end
    -- bugfix: a later level-up of the same chain asks now; the deferred copy would ask the same question again
    if u then u.variables.bfw_lesson_due = nil end
    lessons_levelup(u)
  end)
end

bfw.depth = { BG = BG, BG_POOL = BG_POOL, GIFTS = GIFTS, LESSONS = LESSONS, assign = depth_assign,
  reveal = bg_reveal, awaken = gift_awaken, learn = learn }
