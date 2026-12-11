-- «Тест BforW (для разработки)»: the long-press test menu of the dev test campaign. Needs the BforW_Paths modification
-- (global bfw); without it the first turn says so. Never names a hidden class (no spoilers).
local T = wml.tag
local X = {}
BFWTC = X

local NS_TEST = "BforW_Meta_Test"
-- globals of the modification, read without tripping a strict-Lua check when it is not loaded
local function G(n) return rawget(_G, n) end

local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function say(caption, text, image)
  wesnoth.wml_actions.message { speaker = "narrator", image = image or "wesnoth-icon.png", caption = caption, message = text }
end
local function no_undo()
  local x = wesnoth.experimental and wesnoth.experimental.game_events
  local f = x and rawget(x, "set_undoable")
  if not f then
    local ok, ge = pcall(function() return wesnoth.game_events.set_undoable end)
    f = ok and ge or nil
  end
  if f then pcall(f, false) end
end
local function uname(u)
  if G("bfw_uname") then return G("bfw_uname")(u) end
  if u.name and tostring(u.name) ~= "" then return esc(u.name) end
  local t = wesnoth.unit_types[u.type]
  return esc(t and t.name or u.type)
end
local function cur_unit()
  local c = wesnoth.current.event_context
  return c.x1 and wesnoth.units.get(c.x1, c.y1)
end
local function need_bfw()
  if G("bfw") then return true end
  say("Тест BforW", "Модификация «Новые пути развития» не включена: этот пункт ничего не проверит.")
  return false
end

function X.call(name, ...)
  local f = X[name]
  if type(f) ~= "function" or name == "call" then
    -- never silent: a menu item naming no function (e.g. a macro argument left unexpanded) says so
    pcall(wesnoth.log, "error", "BforW test: no function " .. tostring(name), true)
    pcall(say, "Тест BforW: ошибка", "Нет функции проверки «" .. esc(tostring(name)) .. "».")
    return
  end
  local ok, err = pcall(f, ...)
  if not ok then
    pcall(wesnoth.log, "error", "BforW test: " .. tostring(name) .. ": " .. tostring(err), true)
    pcall(say, "Тест BforW: ошибка", esc(tostring(name) .. ": " .. tostring(err)))
  end
end

-- ===================================================================
-- scenario events
-- ===================================================================
function X.prestart()
  wml.variables.bfw_hall_ns = NS_TEST   -- bfw_hall.lua: this campaign's Hall records stay out of the real Hall
end

local function army()
  local out = {}
  for _, l in ipairs({ wesnoth.units.find_on_map { side = 1 }, wesnoth.units.find_on_recall { side = 1 } }) do
    for _, u in ipairs(l) do out[#out + 1] = u end
  end
  return out
end
local function snapshot()
  local ids, relics, legends = {}, 0, 0
  for _, u in ipairs(army()) do
    ids[#ids + 1] = tostring(u.id)
    if u.variables.bfw_has_relic then relics = relics + 1 end
    if u.variables.bfw_legend then legends = legends + 1 end
  end
  table.sort(ids)
  return { ids = table.concat(ids, ","), n = #ids, relics = relics, legends = legends }
end

function X.victory()
  wml.variables.bfwtc_before = snapshot()
end

function X.turn1()
  if not G("bfw") then
    say("Тест BforW", "Модификация «Новые пути развития» не включена.\n\nВыйдите, в окне кампании нажмите «Модификации», включите «Новые пути развития» и начните тест заново.")
    return
  end
  if G("BFW_LOAD_ERR") then say("Тест BforW", "Мод загружен не полностью: " .. esc(G("BFW_LOAD_ERR"))) end
  local b = wml.variables.bfwtc_before
  if type(b) ~= "table" then return end
  wml.variables.bfwtc_before = nil
  local now = snapshot()
  local was = {}
  for id in tostring(b.ids or ""):gmatch("[^,]+") do was[id] = true end
  local lost = {}
  for id in tostring(b.ids or ""):gmatch("[^,]+") do
    if not (wesnoth.units.find_on_map { id = id }[1] or wesnoth.units.find_on_recall { id = id }[1]) then lost[#lost + 1] = id end
  end
  local r = type(wml.variables.bfw_asc) == "table" and wml.variables.bfw_asc or {}
  local onmap, recall = #wesnoth.units.find_on_map { side = 1 }, #wesnoth.units.find_on_recall { side = 1 }
  say("Тест: перенос", "Бойцов: было " .. tostring(b.n) .. ", стало " .. now.n .. " (на карте " .. onmap .. ", в списке призыва " .. recall .. ").\n"
    .. "Реликвий: " .. tostring(b.relics) .. " → " .. now.relics .. ". Легенд: " .. tostring(b.legends) .. " → " .. now.legends .. ".\n"
    .. "Вознесений за кампанию: " .. tostring(r.count or 0) .. ", павших легенд: " .. tostring(r.fallen or 0)
    .. ". Следующей легенде нужно мастерства: " .. (bfw.asc_need and bfw.asc_need() or "?") .. ".\n"
    .. "Слава: " .. tostring(wml.variables.bfw_glory or 0) .. ", боёв: " .. tostring(wml.variables.bfw_scn_count or 0) .. ".\n"
    .. (#lost > 0 and ("<span color='#ff8080'>Пропали: " .. esc(table.concat(lost, ", ")) .. "</span>") or "Никто не пропал.")
    .. "\n\nСписок призыва — кнопка «Призыв» на замке.")
end

-- ===================================================================
-- the test menu
-- ===================================================================
local function advance_now(u)
  u.experience = u.max_experience
  wesnoth.units.advance(u, true, true)
end

function X.xp(u)
  u = u or cur_unit()
  if not u then return end
  local i = gui.get_user_choice({ speaker = "narrator", caption = "Тест: опыт", message = uname(u) .. ": опыт "
      .. u.experience .. " из " .. u.max_experience .. "." },
    { { label = "Повысить сейчас" }, { label = "Почти (повысит следующий бой)" }, { label = "Назад" } })
  if i == 1 then
    no_undo()
    advance_now(u)
  elseif i == 2 then
    no_undo()
    u.experience = math.max(u.experience, u.max_experience - 1)
  end
end

local FOES = { "Goblin Spearman", "Vampire Bat", "Walking Corpse", "Wolf Rider", "Orcish Grunt", "Skeleton", "Troll Whelp",
  "Drake Fighter", "Saurian Skirmisher", "Bandit" }
function X.enemy(u)
  u = u or cur_unit()
  if not u then return end
  local i = gui.get_user_choice({ speaker = "narrator", caption = "Тест: враг рядом", message = "Кого поставить рядом?" },
    { { label = "Слабый враг (1 здоровья)" }, { label = "Обычный враг" }, { label = "Вражеский вожак (1 здоровья)" }, { label = "Назад" } })
  if not (i and i <= 3) then return end
  local x, y = wesnoth.paths.find_vacant_hex(u.x, u.y)
  if not x then return say("Тест: враг рядом", "Рядом нет свободной клетки.") end
  local k = (tonumber(wml.variables.bfwtc_foe) or 0) % #FOES + 1
  wml.variables.bfwtc_foe = k
  no_undo()
  wesnoth.wml_actions.unit { side = 2, type = FOES[k], x = x, y = y, generate_name = true, canrecruit = (i == 3) or nil,
    id = "bfwtc_foe_" .. tostring(wesnoth.current.turn) .. "_" .. x .. "_" .. y }
  local e = wesnoth.units.get(x, y)
  if e and i ~= 2 then e.hitpoints = 1 end
end

-- one random hidden branch of this fighter's current class gets its condition met; the class is never named
function X.hidden(u)
  u = u or cur_unit()
  if not (u and need_bfw()) then return end
  local P = G("BFW_HIDDEN")
  if not (P and bfw.hb_eligible) then return say("Тест: скрытый путь", "Скрытые пути в этой сборке мода не загружены.") end
  if not bfw.hb_eligible(u) then
    return say("Тест: скрытый путь", uname(u) .. " не может пробудить скрытый путь (лидер, герой сюжета или временный союзник).")
  end
  local list, open = P[u.type] or {}, {}
  local want = u.gender or "male"
  for _, e in ipairs(list) do
    local ut = wesnoth.unit_types[e.t]
    local gok = false
    for g in tostring(ut and ut.__cfg.gender or "male"):gmatch("[^,%s]+") do if g == want then gok = true end end
    if ut and gok and not (bfw.HB_BLOCK and bfw.HB_BLOCK[e.t]) and (tonumber(u.variables[e.c]) or 0) < e.n then open[#open + 1] = e end
  end
  if #open == 0 then
    local met = bfw.hb_stage and bfw.hb_stage(u) == 2
    return say("Тест: скрытый путь", met and (uname(u) .. ": условие уже выполнено. Повысьте бойца («Опыт до повышения»).")
      or (uname(u) .. ": на этом уровне скрытого пути нет. Попробуйте после повышения или другого бойца."))
  end
  local e = open[mathx.random(#open)]
  no_undo()
  u.variables[e.c] = e.n
  if bfw.hb_tease then pcall(bfw.hb_tease, u) end
  say("Тест: скрытый путь", uname(u) .. ": условие одного скрытого пути выполнено.\nОн появится среди вариантов при следующем повышении («Тест · Опыт до повышения»).")
end

function X.amla(u)
  u = u or cur_unit()
  if not (u and need_bfw()) then return end
  if #u.advances_to > 0 then
    return say("Тест: мастерство", "Мастерство — у бойца без дальнейших повышений (обычно 3-й уровень). Сначала «Тест · Опыт до повышения».")
  end
  local picks = bfw.asc_picks and bfw.asc_picks(u) or 0
  local need = bfw.asc_need and bfw.asc_need() or 3
  local steps = math.max(1, need - picks + 1)
  local legend = u.variables.bfw_legend
  local i = gui.get_user_choice({ speaker = "narrator", caption = "Тест: мастерство",
      message = uname(u) .. ": шагов мастерства " .. picks .. ", для Вознесения нужно " .. need .. "."
        .. (legend and "\nУже легенда армии." or "")
        .. "\nВ каждом окне повышения выбирайте мастерство (обычный бонус «Опыт» шагом не считается)." },
    { { label = "+1 шаг мастерства" }, { label = legend and "—" or ("До предложения Вознесения (" .. steps .. ")") }, { label = "Назад" } })
  local n = (i == 1 and 1) or (i == 2 and not legend and steps) or 0
  if n == 0 then return end
  no_undo()
  for _ = 1, n do
    u = wesnoth.units.get(u.id)
    if not u then break end
    advance_now(u)
  end
end

function X.relic(u)
  u = u or cur_unit()
  if not (u and need_bfw()) then return end
  local relic_pool, give_relic = bfw.relic_pool, bfw.give_relic
  if not (relic_pool and give_relic) then return say("Тест: реликвия", "Реликвии в этой сборке мода не найдены.") end
  if u.variables.bfw_has_relic then return say("Тест: реликвия", uname(u) .. ": реликвия уже есть (у бойца может быть только одна).") end
  local pool = relic_pool()
  if #pool == 0 then return say("Тест: реликвия", "Все реликвии кампании уже розданы.") end
  local r = pool[mathx.random(#pool)]
  no_undo()
  local target, finder = u, nil
  if not bfw.slot_free(u) then
    finder = u
    target = bfw.slot_heir(u, "bfw_has_relic")
    if not target then
      bfw.slot_glory(finder)
      return say("Тест: реликвия", uname(u) .. ": отличий уже " .. bfw.slots_used(u) .. "/" .. bfw.SLOTS
        .. ", рядом нет бойца со свободным местом. Реликвия осталась в деревне, армии +1 к славе (так работает предел).")
    end
  end
  wml.variables.bfw_relics_taken = (wml.variables.bfw_relics_taken or "") .. "," .. r.id
  give_relic(target, r)
  if bfw.mark_gear then pcall(bfw.mark_gear, target) end
  if bfw.chron then pcall(bfw.chron, uname(target) .. " получает реликвию «" .. tostring(r.name) .. "» (тест).") end
  say("Тест: реликвия", (finder and (uname(finder) .. ": отличий уже " .. bfw.SLOTS .. ", реликвия досталась соседу — ") or "")
    .. uname(target) .. ": «" .. tostring(r.name) .. "».\n\n" .. tostring(r.description or ""), bfw.popup_image and bfw.popup_image(r.image, r.id) or r.image)
end

local STAGE = { [0] = "признаков нет", [1] = "что-то пробуждается", [2] = "путь пробудился" }
function X.show(u)
  u = u or cur_unit()
  if not (u and need_bfw()) then return end
  local v = u.variables
  local legends = 0
  for _, x in ipairs(army()) do if x.variables.bfw_legend then legends = legends + 1 end end
  local lines = {
    "<b>" .. uname(u) .. "</b>, уровень " .. u.level .. ", опыт " .. u.experience .. "/" .. u.max_experience,
    "Отличия: " .. (bfw.slots_used and bfw.slots_used(u) or "?") .. " из " .. tostring(bfw.SLOTS or 3)
      .. " · титулов " .. tostring(v.bfw_titles or 0) .. (v.bfw_vet and " · ветеран" or "") .. (v.bfw_scar and " · шрам" or "")
      .. (v.bfw_has_relic and " · реликвия" or "") .. (v.bfw_trophy and " · трофей" or "") .. (v.bfw_medal and " · орден" or ""),
    "Побед: " .. tostring(v.bfw_kills or 0),
  }
  if #u.advances_to == 0 and bfw.asc_picks then
    lines[#lines + 1] = "Мастерство: " .. bfw.asc_picks(u) .. " шаг(ов), для Вознесения нужно " .. bfw.asc_need() .. "."
  end
  lines[#lines + 1] = "Легенд в армии: " .. legends .. (v.bfw_legend and " (этот боец — легенда)" or "")
  if bfw.hb_stage then lines[#lines + 1] = "Скрытый путь: " .. STAGE[bfw.hb_stage(u)] end
  lines[#lines + 1] = "Удача: повышений " .. tostring(v.bfw_ra_n or 0) .. ", промахов " .. tostring((tonumber(v.bfw_ra_mt) or 0) + (tonumber(v.bfw_ra_ma) or 0))
    .. (v.bfw_ra_lucky and " · приём чужой школы уже взят" or "")
  lines[#lines + 1] = "Можно переименовать: " .. (u.renamable and "да" or "нет (герой сюжета)")
  say("Тест: отличия", table.concat(lines, "\n"), u.portrait)
end

-- the next level-up's luck roll succeeds: the luck counter is moved to a lucky number (rolls are hashed, no RNG)
function X.luck(u)
  u = u or cur_unit()
  if not (u and need_bfw()) then return end
  local rh = bfw.ra_hash
  if not rh then return say("Тест удачи", "Удача в этой сборке мода не найдена.") end
  local v = u.variables
  local amla = #u.advances_to == 0
  if not amla and bfw.ra_type_ok and not bfw.ra_type_ok(u) then
    return say("Тест удачи", uname(u) .. ": удача не положена (лидер, герой сюжета или временный союзник).")
  end
  if not amla and not (G("BFW_RA") and G("BFW_RA").cross and G("BFW_RA").cross[u.type]) then
    return say("Тест удачи", uname(u) .. ": у этого класса нет необычных путей, удаче нечего предложить.")
  end
  if amla and v.bfw_ra_lucky then return say("Тест удачи", uname(u) .. ": приём чужой школы уже взят, второй раз удачи нет.") end
  local key = amla and ":ra:a:" or ":ra:t:"
  local n0 = tonumber(v.bfw_ra_n) or 0
  for n = n0, n0 + 5000 do
    if rh(u.id .. key .. n) % 1000 < 100 then
      no_undo()
      v.bfw_ra_n = n
      return say("Тест удачи", uname(u) .. ": следующее повышение принесёт удачу"
        .. (amla and " (приём чужой школы)" or " (необычный путь)") .. ".\nЕсли в нём будет скрытый путь или Вознесение, удача уступит им.\nТеперь «Тест · Опыт до повышения».")
    end
  end
  say("Тест удачи", "Не нашёл удачного броска.")
end

function X.hall()
  if not need_bfw() then return end
  if not (bfw.hall_offer and bfw.hall_page) then return say("Тест: Чертог", "Чертог героев в этой сборке мода не найден.") end
  wml.variables.bfw_hall_ns = NS_TEST
  local before = #bfw.hall_runs()
  local n = bfw.hall_offer()
  local after = #bfw.hall_runs()
  say("Тест: Чертог", (n > 0 and ("Записано героев: " .. n .. ".") or "Никого не записали.")
    .. "\nЗаписей (походов) в тестовом Чертоге: " .. before .. " → " .. after
    .. ". Повторная запись в этом же прохождении заменяет старую, а не добавляет новую.")
  bfw.hall_page()
end

function X.win()
  no_undo()
  wesnoth.wml_actions.endlevel { result = "victory", carryover_percentage = 100, carryover_report = false, bonus = false,
    linger_mode = false }
end


-- ===================================================================
-- «Демо-зал» (scenario 0): new visuals ready to look at. Mainline units + the Iron Lancer only (no spoilers).
-- ===================================================================
local function has_obj(u, id)
  for o in wml.child_range(wml.get_child(u.__cfg, "modifications") or {}, "object") do
    if o.id == id then return true end
  end
  return false
end
local function deep(c)
  if type(c) ~= "table" then return c end
  local o = {}
  for k, v in pairs(c) do o[k] = deep(v) end
  return o
end
-- strings of a WML table (all levels), for the spell test
local function strings(c, out)
  out = out or {}
  for k, v in pairs(c) do
    if type(v) == "table" then strings(v, out) elseif type(v) == "string" then out[#out + 1] = v end
  end
  return out
end
-- the same rule as gen.py vfx_anims: a ranged attack with a spell visual (or an impact layer of its own) keeps it
local SPELL = { "halo/holy", "halo/elven", "halo/undead", "halo/mage", "halo/saurian", "halo/lightning", "halo/merfolk",
  "halo/woses", "projectiles/darkmissile", "projectiles/icemissile", "projectiles/whitemissile", "projectiles/fire",
  "projectiles/magic", "projectiles/water", "lightning" }
local function own_visual(anim, rng)
  if wml.get_child(anim, "impact_frame") then return true end
  if rng ~= "ranged" then return false end
  for _, s in ipairs(strings(anim)) do
    for _, p in ipairs(SPELL) do if s:find(p, 1, true) then return true end end
  end
  return false
end
local function specials_of(a)
  local out = {}
  local ok = pcall(function()
    for _, s in ipairs(a.specials or {}) do
      local tag = type(s) == "table" and s[1]
      if tag == "poison" or tag == "slow" or tag == "drains" then out[tag == "drains" and "drain" or tag] = true end
    end
  end)
  return out
end
local function hit_if(dtype, sp, school)
  local V = G("BFW_VFX")
  local c = { hits = true }
  local h = dtype ~= "fire" and V.hit[dtype]
  if school then
    c.bfw_school_start_time = -20
    c[#c + 1] = { "bfw_school_frame", { halo = V.school[school][3], offset = 1.0, auto_vflip = false } }
  elseif h then
    c.bfw_hit_start_time = -20
    c[#c + 1] = { "bfw_hit_frame", { halo = h, offset = 1.0, auto_vflip = false } }
  end
  local f = (sp.poison and V.fx.poison) or (sp.slow and V.fx.slow)
  if f then
    c.bfw_fx_start_time = 0
    c[#c + 1] = { "bfw_fx_frame", { halo = f, offset = 1.0, auto_vflip = false } }
  end
  if sp.drain then
    c.bfw_drain_start_time = 40
    c[#c + 1] = { "bfw_drain_frame", { duration = 200, halo = V.fx.drain, offset = "1.0~0.0", auto_vflip = false } }
  end
  return (school or h or f or sp.drain) and c or nil
end
-- magic schools (bforw-vfx-02) of mainline spells, by attack name (showroom only; BforW classes: gen specs_vfx2)
local SCHOOL_BY_NAME = { fireball = "fire", lightbeam = "light", ["chill wave"] = "ice", ["chill tempest"] = "ice",
  ["shadow wave"] = "shadow", curse = "shadow", lightning = "storm",
  -- bforw-vfx-03 schools on mainline spells: water spray (Mermaid Initiate), entangle / thorns (Elvish Shaman / Druid)
  ["water spray"] = "water", entangle = "nature", thorns = "nature" }
-- the same layers as gen.py _school_block strips: the spell's projectile / target layers (caster-side ones stay)
local SCH_LAYER = { "^missile$", "^missile_%d$", "^magic_missile$", "^magic_missile_trail_%d$", "^shadow$", "^impact$",
  "^fail$", "^meteor%d$", "^flame_burst_%d$" }
local function sch_layer(name)
  for _, p in ipairs(SCH_LAYER) do if name:match(p) then return true end end
  return false
end
local function strip_spell(c)
  local o = {}
  for k, v in pairs(c) do
    if type(k) ~= "number" then
      local pre = type(k) == "string" and (k:match("^(.-)_start_time$") or k:match("^(.-)_offset$") or k:match("^(.-)_alpha$"))
      if not (pre and sch_layer(pre)) then o[k] = deep(v) end
    end
  end
  for _, ch in ipairs(c) do
    local tag = ch[1]
    local layer = tag:match("^(.-)_frame$")
    if layer and sch_layer(layer) then
      -- dropped
    elseif tag == "if" or tag == "else" then
      local s = strip_spell(ch[2])
      local keep = #s > 0
      for k in pairs(s) do if type(k) ~= "number" and k ~= "hits" and k ~= "direction" then keep = true end end
      if keep then o[#o + 1] = { tag, s } end
    else
      o[#o + 1] = { tag, deep(ch[2]) }
    end
  end
  return o
end
local function school_anim(anim, a, school)
  local V = G("BFW_VFX")
  local c = strip_spell(anim)
  c.missile_start_time = -210
  c[#c + 1] = { "missile_frame", { duration = 210, image = V.school[school][1], image_diagonal = V.school[school][2],
    offset = "0.0~0.95" } }
  return c
end
-- death overlays (gen specs_vfx2.death_kind): undead bones, spirits, flame elementals (cinders), other elementals
-- (ember), drakes, woses (splinters), trolls (rubble), bats (wing shreds), birds (feathers), living (dust, or the large
-- dust of its silhouette; + snow / water / sand / cave by terrain)
local function death_kind(race, mt, tid)
  tid = tostring(tid or ""):lower()
  if race == "mechanical" or mt == "mechanical" then return nil end
  if mt:find("flame") or (race == "elemental" and tid:find("fire")) then return "cinders" end
  if race == "elemental" then return "ember" end
  if (race == "undead" and mt:find("spirit")) or (race .. " " .. mt):find("spirit") or (race .. " " .. mt):find("wraith")
      or (race .. " " .. mt):find("ghost") then return "spirit" end
  if race == "undead" then return "bones" end
  if race == "drake" then return "dragon" end
  if race == "wose" then return "wose" end
  if race == "troll" then return "troll" end
  if race == "bats" then return "bat" end
  if race == "raven" or race == "bird" or race == "falcon" or tid:find("%f[%a]roc%f[%A]") or tid:find("raven") then return "bird" end
  return "living"
end
local function death_anims(u, kind, mt)
  local V = G("BFW_VFX")
  local foot = (G("BFW_FOOT") or {})[u.type] or { 20, 72 }
  local large = foot[2] >= 96
  local art = large and V.death_large or V.death
  local function one(k, terrain)
    local d = { start_time = 0, base_score = 100, terrain_type = terrain, { "frame", { duration = 1 } }, bfw_dust_start_time = 1 }
    if k == "dust" then
      d[#d + 1] = { "bfw_dust_frame", { halo = V.dust, auto_vflip = false } }
    else
      d[#d + 1] = { "bfw_dust_frame", { halo = art[k][1], halo_y = foot[1] - art[k][2], auto_vflip = false } }
    end
    return { "death", d }
  end
  if kind == "living" then
    local base = "dust"
    if large then
      base = (tostring(u.race) == "gryphon" and "dust_gryphon") or ((mt == "mounted" or mt == "dunehorse") and "dust_mounted")
        or "dust_ogre"
    end
    return { one(base), one("snow", V.terrain.snow), one("water", V.terrain.water), one("sand", V.terrain.sand),
      one("cave", V.terrain.cave) }
  end
  return { one(kind) }
end
-- step dust (gen step_dust, bforw-vfx-03): copies of the movement anims (or the engine's default one: the type image,
-- 200 ms a hex) with one terrain branch per surface: a puff per 200 ms hex step on the hex being left
local function step_anims(u, cfg, mt)
  local V = G("BFW_VFX")
  if not (V and V.step) or mt:find("fly") or mt:find("float") or mt:find("spirit") or mt:find("swimmer")
      or mt:find("naga") or mt:find("glide") or tostring(u.race) == "bats" then return {} end
  local foot = (G("BFW_FOOT") or {})[u.type] or { 20, 72 }
  local surf = { { foot[2] >= 96 and "heavy" or "grass-mud", V.step_terrain["grass-mud"] }, { "snow", V.step_terrain.snow },
    { "sand", V.step_terrain.sand }, { "shallow-water", V.step_terrain["shallow-water"] } }
  local src = {}
  for a in wml.child_range(cfg, "movement_anim") do
    if not a.terrain_type and not a.layer then src[#src + 1] = a end
  end
  if #src == 0 then
    src[1] = { start_time = 0, { "frame", { image = tostring(cfg.image) .. ":200" } } }
  end
  local out = {}
  for _, a in ipairs(src) do
    local c = deep(a)
    c.base_score = (tonumber(c.base_score) or 0) + 100
    local st = tonumber(c.start_time) or 0
    local D = 0
    for f in wml.child_range(c, "frame") do
      local d = tonumber(f.duration)
      if not d then
        d = 0
        for ms in tostring(f.image or ""):gmatch(":(%d+)") do d = d + tonumber(ms) end
      end
      D = D + d
    end
    if D >= 150 then
      for i, s in ipairs(surf) do
        local b = { terrain_type = s[2], bfw_step_start_time = st }
        local t = 0
        while D - t >= 100 do
          local d = math.min(200, D - t)
          b[#b + 1] = { "bfw_step_frame", { duration = d, halo = V.step[s[1]][1], halo_y = foot[1] - V.step[s[1]][2],
            offset = 0, auto_vflip = false } }
          t = t + d
        end
        c[#c + 1] = { i == 1 and "if" or "else", b }
      end
      c[#c + 1] = { "else", {} }
      out[#out + 1] = { "movement_anim", c }
    end
  end
  return out
end
-- showroom only: a mainline unit gets the mod's hit / special / magic-school / death layers (in campaigns only BforW's
-- own classes have them, built into their anims by gen.py): copies of its attack anims + the layers, base_score +100
-- dummies that die at one hit (deaths on each terrain, Ратмир's first mastery)
local ONE_HIT = { "sr_d_first", "sr_d_die_snow", "sr_d_die_sand", "sr_d_die_water", "sr_d_undead", "sr_d_corpse",
  "sr_d_drake", "sr_d_spirit", "sr_d_ember", "sr_d_troll", "sr_d_wose", "sr_d_bat", "sr_d_cav", "sr_d_ogre",
  "sr_d_gryph", "sr_d_die_cave" }
function X.fx_dress(u)
  if not (G("BFW_VFX") and bfw.look_type_cfg) or u.type:sub(1, 4) == "BFW " or has_obj(u, "bfwtc_fx") then return end
  local cfg = bfw.look_type_cfg(u)
  if not cfg then return end
  local eff = { apply_to = "new_animation" }
  local done = {}
  for anim in wml.child_range(cfg, "attack_anim") do
    local fa = wml.get_child(anim, "filter_attack")
    local names = fa and tostring(fa.name or "") or ""
    for _, a in ipairs(u.attacks) do
      if (names == "" and (not fa or fa.range == nil or fa.range == a.range)) or ("," .. names .. ","):find("," .. a.name .. ",", 1, true) then
        local school = a.range == "ranged" and SCHOOL_BY_NAME[a.name]
        if school then
          local c = school_anim(anim, a, school)
          c[#c + 1] = { "filter_attack", { name = a.name } }
          c.base_score = (tonumber(c.base_score) or 0) + 100
          c[#c + 1] = { "if", hit_if(a.type, specials_of(a), school) }
          eff[#eff + 1] = { "attack_anim", c }
        elseif not own_visual(anim, a.range) then
          local c = deep(anim)
          c[#c + 1] = { "filter_attack", { name = a.name } }
          c.base_score = (tonumber(c.base_score) or 0) + 100
          local hi = hit_if(a.type, specials_of(a))
          if hi then c[#c + 1] = { "if", hi } eff[#eff + 1] = { "attack_anim", c } end
        end
        done[a.name] = true
      end
    end
  end
  for _, a in ipairs(u.attacks) do
    if not done[a.name] then
      local hi = hit_if(a.type, specials_of(a))
      if hi then
        eff[#eff + 1] = { "attack_anim", { start_time = -150, base_score = 100, offset = a.range == "melee" and "0~0.6:150,0.6~0:150" or nil,
          { "filter_attack", { name = a.name } }, { "frame", { duration = 300 } }, { "if", hi } } }
      end
    end
  end
  local mt = tostring(cfg.movement_type or "")
  local kind = G("BFW_VFX").death and death_kind(tostring(u.race), mt, u.type)
  for _, d in ipairs(kind and death_anims(u, kind, mt) or {}) do eff[#eff + 1] = d end
  for _, m in ipairs(step_anims(u, cfg, mt)) do eff[#eff + 1] = m end
  if #eff > 0 then
    wesnoth.units.add_modification(u, "object", { id = "bfwtc_fx", silent = true, duration = "forever", T.effect(eff) })
  end
end

-- the Iron Lancers are the modification's own type: placed only when it is active (without it the scenario still
-- loads, and turn 1 says to enable the modification)
-- r12: the veteran look comes with level 3 itself, so Ратмир is a level-2 Lancer (mainline, the normal look) whose
-- one way up is the Iron Lancer (the other Lancer paths taken away by a showroom object): his fight ends in the
-- veteran look without an advancement dialog. Святогор and Добрыня are Iron Lancers, both veterans now.
local LANCERS = { { "sr_lancer", "Ратмир", 3, 3, "Lancer" }, { "sr_vet", "Святогор", 2, 10, "BFW Iron Lancer" },
  { "sr_plain", "Добрыня", 3, 10, "BFW Iron Lancer" } }
function X.sr_prestart()
  if wesnoth.unit_types["BFW Iron Lancer"] then
    for _, l in ipairs(LANCERS) do
      if not wesnoth.units.get(l[1]) then
        wesnoth.units.to_map({ type = l[5], side = 1, id = l[1], name = l[2], gender = "male",
          random_traits = false }, l[3], l[4])
      end
    end
    local r = wesnoth.units.get("sr_lancer")
    if r and r.type == "Lancer" and #r.advances_to > 1 then
      local other = {}
      for _, t in ipairs(r.advances_to) do if t ~= "BFW Iron Lancer" then other[#other + 1] = t end end
      wesnoth.units.add_modification(r, "object", { id = "bfwtc_one_path", silent = true,
        T.effect { apply_to = "remove_advancement", types = table.concat(other, ",") } })
    end
  end
  if not G("bfw") then return end
  -- Ратмир: one experience point short of level 3 (the veteran look); the dummy above him dies at one hit
  local r = wesnoth.units.get("sr_lancer")
  if r then r.experience = r.max_experience - 1 end
  -- every dummy as placed (the hint list's «повторить шаг» puts back the ones that died)
  local list = {}
  for _, d in ipairs(wesnoth.units.find_on_map { side = 2 }) do
    if tostring(d.id):sub(1, 5) == "sr_d_" then list[#list + 1] = { id = d.id, type = d.type, x = d.x, y = d.y } end
  end
  wml.array_access.set("bfwtc_dummies", list)
  for _, id in ipairs(ONE_HIT) do
    local d = wesnoth.units.get(id)
    if d then d.hitpoints = 1 end
  end
  -- Святогор: an old veteran (a mastery taken long ago) -> the veteran look
  local v = wesnoth.units.get("sr_vet")
  if v and bfw.look_sync then
    wesnoth.units.add_modification(v, "advancement", { id = "bfw_perk_might", strict_amla = true, max_times = 1,
      description = "Путь силы", T.effect { apply_to = "attack", increase_damage = "15%" } })
    bfw.look_sync(wesnoth.units.get("sr_vet"))
  end
  -- the relic carrier; the marked village gives the next relic to whoever takes it first
  local k = wesnoth.units.get("sr_keeper")
  local pool = bfw.relic_pool and bfw.relic_pool() or {}
  if k and #pool > 0 then
    bfw.give_relic(k, pool[1])
    wml.variables.bfw_relics_taken = (wml.variables.bfw_relics_taken or "") .. "," .. pool[1].id
    wml.variables.bfwtc_keeper_relic = pool[1].id
  end
  wml.variables.bfw_relic_promise = 1
  -- hit / special / death effects on the mainline units of the showroom
  for _, u in ipairs(wesnoth.units.find_on_map {}) do X.fx_dress(u) end
end


-- ===================================================================
-- «Демо-зал»: hints step by step (like the core tutorial). One short hint at a time in a panel at the bottom of the
-- map (and in «Цели»); the step ends on the player's own action (events in utils/showroom.cfg -> X.tut_ev), then
-- «Готово» in the event line and the next hint. Long press: «Подсказка: повторить шаг» (the hint again, and what the
-- step needs is put back: dummy, XP, the marked village, a relic) / «Подсказка: пропустить шаг».
-- State in variables (saved): bfwtc_tut_step, bfwtc_tut_seen (",key," list of what the player did).
-- ===================================================================
local VET = function() return G("BFW_VET_ID") or "bfw_vetlook" end
local HIT_D = { "sr_d_blade", "sr_d_pierce", "sr_d_impact", "sr_d_fire", "sr_d_cold", "sr_d_arcane" }
local SPEC_D = { "sr_d_poison", "sr_d_slow", "sr_d_drain" }
local DIE_D = { "sr_d_die_snow", "sr_d_die_sand", "sr_d_die_water", "sr_d_die_cave", "sr_d_undead", "sr_d_corpse",
  "sr_d_drake", "sr_d_spirit", "sr_d_ember", "sr_d_troll", "sr_d_wose", "sr_d_bat", "sr_d_cav", "sr_d_ogre", "sr_d_gryph" }
local MAGES = { "sr_white", "sr_red", "sr_adept", "sr_mermaid" }
local VILLAGE = { 3, 12 }

local function seen(k) return (wml.variables.bfwtc_tut_seen or ""):find("," .. k .. ",", 1, true) ~= nil end
local function mark(k)
  if not seen(k) then wml.variables.bfwtc_tut_seen = (wml.variables.bfwtc_tut_seen or ",") .. k .. "," end
end
local function any_seen(prefix, ids)
  for _, id in ipairs(ids) do if seen(prefix .. id) then return true end end
  return false
end
local function relic_owners()
  local o = {}
  for _, u in ipairs(army()) do
    if u.variables.bfw_has_relic and u.variables.bfw_relic then o[tostring(u.variables.bfw_relic)] = u.id end
  end
  return o
end
local function relic_of(u) return u and u.variables.bfw_has_relic and u.variables.bfw_relic or nil end

-- give a unit a relic from the pool (the showroom puts a relic back for a repeated step)
local function hand_relic(u)
  if not (u and bfw.relic_pool) or u.variables.bfw_has_relic then return end
  local pool = bfw.relic_pool()
  if #pool == 0 then return end
  wml.variables.bfw_relics_taken = (wml.variables.bfw_relics_taken or "") .. "," .. pool[1].id
  bfw.give_relic(u, pool[1])
end
-- a dummy that died is put back where it stood (one hit again for the one-hit ones)
local function respawn(ids)
  local want = {}
  for _, id in ipairs(ids) do want[id] = true end
  for _, d in ipairs(wml.array_access.get("bfwtc_dummies")) do
    if want[d.id] and not wesnoth.units.get(d.id) and not wesnoth.units.get(d.x, d.y) then
      wesnoth.wml_actions.unit { side = 2, type = d.type, id = d.id, x = d.x, y = d.y, random_traits = false,
        T.modifications { T.object { id = "bfwtc_dummy", silent = true, T.effect { apply_to = "movement", set = 0 } } } }
      local n = wesnoth.units.get(d.id)
      if n then
        X.fx_dress(n)
        for _, o in ipairs(ONE_HIT) do if o == d.id then n.hitpoints = 1 end end
      end
    end
  end
end
-- the army may move and attack again (a showroom, not a battle)
local function refresh()
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    u.moves = u.max_moves
    u.attacks_left = u.max_attacks
  end
end

local STEPS = {
  { key = "vet", title = "Ветеран",
    text = "Ратмиром (слева вверху) атакуйте манекен над ним: он дорастёт до 3-го уровня.",
    look = "Смотрите: вспышка, новый облик и строка вверху экрана.",
    done = function() local r = wesnoth.units.get("sr_lancer") return r ~= nil and r.variation == VET() end,
    again = function()
      local r = wesnoth.units.get("sr_lancer")
      if r and r.variation ~= VET() then
        respawn({ "sr_d_first" })
        r.experience = math.max(r.experience, r.max_experience - 1)
      end
    end },
  { key = "find", title = "Находка реликвии",
    text = "Гонцом (внизу слева) займите соседнюю деревню с золотым кольцом.",
    look = "Смотрите: блеск и кольцо у ног; «Боец» → ячейка «Реликвия».",
    done = function() return seen("find") or relic_of(wesnoth.units.get("sr_rider")) ~= nil end,
    again = function()
      local rd = wesnoth.units.get("sr_rider")
      if relic_of(rd) then return end
      wesnoth.map.set_owner(VILLAGE[1], VILLAGE[2], 0)
      wml.variables.bfw_relic_promise = 1
      wml.variables.bfw_relic_scn = nil
      if rd and rd.x == VILLAGE[1] and rd.y == VILLAGE[2] then
        local x, y = wesnoth.paths.find_vacant_hex(2, 12, rd)
        if x then rd:to_map(x, y) end
      end
    end },
  { key = "pass", title = "Передать реликвию",
    text = "Долгое нажатие на Хранителя → «Боец» → карточка «Реликвия» → «Передать реликвию» — Лучнику рядом.",
    look = "Смотрите: кольцо переходит к Лучнику.",
    enter = function()
      local k = wesnoth.units.get("sr_keeper")
      if k and not relic_of(k) then hand_relic(k) end
      local id = relic_of(wesnoth.units.get("sr_keeper"))
      wml.variables.bfwtc_tut_relic = id
      if id then wml.variables["bfw_relic_moved_" .. id] = nil end
    end,
    done = function()
      local id = wml.variables.bfwtc_tut_relic
      local o = id and relic_owners()[tostring(id)]
      return o ~= nil and o ~= "sr_keeper"
    end },
  { key = "unrelic", title = "Забрать реликвию",
    text = "Долгое нажатие на бойца с кольцом → «Демо · Забрать реликвию».",
    look = "Смотрите: кольцо пропадает.",
    enter = function()
      if next(relic_owners()) == nil then hand_relic(wesnoth.units.get("sr_keeper")) end
    end,
    done = function() return seen("unrelic") end },
  { key = "hits", title = "Попадания",
    text = "Атакуйте манекен: у каждого бойца в верхних рядах свой манекен справа.",
    look = "Смотрите: режущий, колющий, крушащий, огонь, холод, тайный — у каждого своё попадание.",
    done = function() return any_seen("d:", HIT_D) end,
    again = function() respawn(HIT_D) refresh() end },
  { key = "spec", title = "Яд, замедление, иссушение",
    text = "В пещере: выстрелите в ассасина или шаманку, ударьте летучую мышь.",
    look = "Смотрите: эффект ложится на атакующего.",
    done = function() return any_seen("d:", SPEC_D) end,
    again = function() respawn(SPEC_D) refresh() end },
  { key = "die", title = "Гибель",
    text = "Добейте манекен на снегу, песке, в воде или пещере — или справа у края.",
    look = "Смотрите: у каждой местности и расы свой вид гибели.",
    done = function() return any_seen("x:", DIE_D) end,
    again = function() respawn(DIE_D) refresh() end },
  { key = "magic", title = "Школы магии",
    text = "Маги внизу (Светлана, Ярополк, Морана, Ундина): атакуйте латника рядом.",
    look = "Смотрите: у каждой школы свой снаряд и вспышка.",
    done = function() return any_seen("a:", MAGES) end,
    again = function() respawn({ "sr_d_magic", "sr_d_magic2" }) refresh() end },
  { key = "step", title = "Пыль шагов",
    text = "Пройдите любым бойцом по снегу, песку или мелководью.",
    look = "Смотрите: облачко на каждом шаге, у конных — тяжёлое.",
    done = function() return seen("step") end,
    again = function() refresh() end },
  { key = "demo", title = "Демо эффектов",
    text = "Долгое нажатие на любую клетку → «Демо эффектов».",
    look = "Там все эффекты по очереди; бойцы не меняются.",
    done = function() return seen("demo") end },
}
X.TUT_STEPS = STEPS

local function step_no() return tonumber(wml.variables.bfwtc_tut_step) or 0 end
local tut_handle
local function panel_text()
  local n = step_no()
  local s = STEPS[n]
  if not s then
    return "<b>Демо-зал пройден.</b> «Подсказка: повторить шаг» — подсказки с начала."
  end
  return "<b>Шаг " .. n .. "/" .. #STEPS .. " · " .. s.title .. "</b>\n" .. s.text .. "\n<i>" .. s.look .. "</i>"
end
-- the panel: a floating label (not saved: redrawn on load and on select); headless runs draw nothing
function X.tut_show()
  pcall(function()
    if G("BFW_NO_DISPLAY") or not (wesnoth.interface and wesnoth.interface.add_overlay_text) then return end
    if tut_handle then pcall(function() tut_handle:remove() end) tut_handle = nil end
    if step_no() == 0 then return end
    local txt = panel_text()
    local lines = select(2, txt:gsub("\n", "\n")) + 1
    tut_handle = wesnoth.interface.add_overlay_text(txt, {
      duration = "unlimited", size = 16, color = "#f0e6c8", halign = "center", valign = "bottom",
      location = { 0, 14 + (lines - 1) * 24 }, bgcolor = "#000000", bgalpha = 170, border = 8, max_width = "70%" })
  end)
end
-- «Цели»: the list of steps, done ones ticked (silent: no window pops up)
local function objectives()
  local n = step_no()
  local lines = {}
  for i, s in ipairs(STEPS) do
    local mark_ = (i < n or n > #STEPS) and "✓ " or (i == n and "▶ " or "• ")
    lines[#lines + 1] = mark_ .. s.title .. (i == n and (": " .. s.text) or "")
  end
  wesnoth.wml_actions.objectives { side = 1, silent = true, summary = "Демо-зал: новые эффекты по шагам. Манекены не двигаются.",
    T.objective { description = "Долгое нажатие на лидера → «Тест · Победа (следующий бой)»", condition = "win" },
    T.note { description = table.concat(lines, "\n") },
    T.note { description = "Долгое нажатие на любую клетку: «Подсказка: повторить шаг» / «Подсказка: пропустить шаг»." } }
end
local function enter(n)
  wml.variables.bfwtc_tut_step = n
  local s = STEPS[n]
  if s and s.enter then s.enter() end
  objectives()
  X.tut_show()
end
-- the current step done? then «Готово» and the next one (a later step the player already did is passed at once)
local function advance()
  local moved = false
  for _ = 1, #STEPS do
    local s = STEPS[step_no()]
    if not (s and s.done()) then break end
    if bfw.say then bfw.say("Готово: " .. s.title, "#a0e0a0") end
    enter(step_no() + 1)
    moved = true
  end
  if moved then X.tut_show() end
end

function X.tut_start()
  if not G("bfw") then return end
  say("Демо-зал", "Новые эффекты — по шагам. Подсказка внизу экрана, список шагов — в «Целях».\nДолгое нажатие на любую клетку → «Подсказка: повторить шаг» или «пропустить шаг».")
  wml.variables.bfwtc_tut_seen = ","
  enter(1)
  advance()
end

-- events (utils/showroom.cfg): attack (who fought whom), die, moveto; "check" = only look at the state
function X.tut_ev(kind)
  if not G("bfw") or step_no() == 0 then return end
  local c = wesnoth.current.event_context
  if kind == "attack" then
    local a, d = c.x1 and wesnoth.units.get(c.x1, c.y1), c.x2 and wesnoth.units.get(c.x2, c.y2)
    if a then mark("a:" .. a.id) end
    if d then mark("d:" .. d.id) end
    return   -- the step ends at attack end (after the strikes are seen)
  elseif kind == "die" then
    local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
    if u then mark("x:" .. u.id) end
  elseif kind == "moveto" then
    local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
    if u then
      if c.x1 == VILLAGE[1] and c.y1 == VILLAGE[2] then X.sr_village(u) end
      -- found here: the promise is used up (a carrier who only walks over the village keeps it)
      if relic_of(u) and c.x1 == VILLAGE[1] and c.y1 == VILLAGE[2] and not wml.variables.bfw_relic_promise then mark("find") end
      local t = wesnoth.current.map[{ c.x1, c.y1 }]
      if t and (t:find("^A") or t:find("^D") or t:find("^W")) then mark("step") end
    end
  end
  advance()
end

-- the marked village: the promised relic is found by the first fighter without one who steps on it, also when the
-- village is already ours (taken earlier by the relic carrier or another fighter: then no capture event fires)
function X.sr_village(u)
  if relic_of(u) or not wml.variables.bfw_relic_promise or not bfw.on_capture then return end
  if wesnoth.map.get_owner(VILLAGE[1], VILLAGE[2]) ~= u.side then return end
  bfw.call("on_capture")
end

function X.tut_again()
  if not G("bfw") then return end
  no_undo()
  if step_no() > #STEPS or step_no() == 0 then
    wml.variables.bfwtc_tut_seen = ","
    enter(1)
  else
    local s = STEPS[step_no()]
    if s.again then s.again() end
    if s.enter then s.enter() end
  end
  X.tut_show()
  local s = STEPS[step_no()]
  if s then say("Шаг " .. step_no() .. "/" .. #STEPS .. ": " .. s.title, s.text .. "\n" .. s.look) end
  advance()
end

function X.tut_skip()
  if not G("bfw") then return end
  no_undo()
  if step_no() == 0 or step_no() > #STEPS then return X.tut_again() end
  enter(step_no() + 1)
  advance()
end


-- a long press on any hex: the moments and effects, played on that hex only (nobody changes)
local DEMO_HITS = { "blade", "pierce", "impact", "cold", "arcane", "blast" }
local function halo_ms(h)
  local t = 0
  local list = h:match(":%[([%d,]+)%]$")
  local a, b, ms = h:match("%[(%d+)~(%d+)%][^:]*:(%d+)$")
  if list then for d in list:gmatch("%d+") do t = t + tonumber(d) end
  elseif a then t = (tonumber(b) - tonumber(a) + 1) * tonumber(ms)
  else t = 600 end
  return t
end
local DEMO_SCHOOLS = { "ice", "fire", "blood", "light", "shadow", "storm" }
local DEMO_SCHOOLS2 = { "nature", "earth", "water", "poison", "arcane", "sand", "stars" }
local DEMO_DEATHS = { "bones", "spirit", "ember", "dragon", "snow", "water" }
local DEMO_DEATHS2 = { "cinders", "wose", "troll", "bat", "bird", "sand", "cave" }
local DEMO_DEATHS_LARGE = { "dust_ogre", "dust_mounted", "dust_gryphon" }
local DEMO_STEPS = { "grass-mud", "snow", "sand", "shallow-water", "heavy" }
-- a mainline unit (dressed like the showroom's) walks the bottom row across the terrain strip, then leaves
local function walk(utype, y)
  local id = "bfwtc_walker"
  local w = wesnoth.units.get(id)
  if w then wesnoth.units.erase(w) end
  wesnoth.units.to_map({ type = utype, side = 1, id = id, random_traits = false }, 4, y)
  w = wesnoth.units.get(id)
  if not w then return end
  X.fx_dress(w)
  X.walk_real(id, 16, y)
  wesnoth.units.erase(wesnoth.units.get(id))
end
-- walks a unit along its row with ITS OWN movement anims, one hex at a time. [move_unit] draws a fake unit built from
-- the type (move_unit_fake: type, gender, variation), so the anims fx_dress adds to a mainline unit (step dust) never
-- show with it; [animate_unit] flag=movement plays the real unit's anim towards the next hex (offset 0~1 = one step)
function X.walk_real(id, to_x, y)
  local w = wesnoth.units.get(id)
  if not w then return end
  local x = w.x
  local dir = to_x > x and 1 or -1
  while w and x ~= to_x do
    local nx = x + dir
    if wesnoth.units.get(nx, y) then break end
    if not G("BFW_NO_DISPLAY") then
      wesnoth.wml_actions.animate_unit { flag = "movement", T.filter { id = id }, T.facing { x = nx, y = y } }
    end
    w:to_map(nx, y)
    x = nx
    w = wesnoth.units.get(id)
  end
  if w then wesnoth.wml_actions.redraw {} end
end
local function play(x, y, h)
  if not h or G("BFW_NO_DISPLAY") then return end
  local name = "bfwtc_demo"
  wesnoth.wml_actions.item { x = x, y = y, halo = h, name = name }
  wesnoth.interface.delay(halo_ms(h) + 60)
  wesnoth.interface.remove_item(x, y, name)
end
function X.demo(x, y, pick)
  if not need_bfw() then return end
  local c = wesnoth.current.event_context
  x, y = x or c.x1, y or c.y1
  if not x then return end
  local u = wesnoth.units.get(x, y) or { type = "Spearman", race = "human" }
  local items = {
    { "Мастерство (кольца)", function() bfw.moment(u, "mastery", x, y) end },
    { "Титул и трофей (знамя)", function() bfw.moment(u, "title", x, y) end },
    { "Вознесение (столп света; боец не меняется)", function() bfw.moment(u, "legend", x, y) end },
    { "Пробуждение пути (только эффект)", function() bfw.moment(u, "awaken", x, y) end },
    { "Ветеран", function() bfw.moment(u, "veteran", x, y) end },
    { "Удача (клевер)", function() bfw.moment(u, "luck", x, y) end },
    { "Находка реликвии (блеск)", function() bfw.moment(u, "relic", x, y) end },
    { "Попадания: режущий, колющий, крушащий, холод, тайный, взрыв", function()
      for _, k in ipairs(DEMO_HITS) do play(x, y, G("BFW_VFX").hit[k]) wesnoth.interface.delay(250) end
    end },
    { "Яд, замедление, иссушение", function()
      for _, k in ipairs({ "poison", "slow", "drain" }) do play(x, y, G("BFW_VFX").fx[k]) wesnoth.interface.delay(250) end
    end },
    { "Пыль гибели", function() play(x, y, G("BFW_VFX").dust) end },
    { "Школы магии: лёд, огонь, кровь, свет, тень, буря", function()
      for _, k in ipairs(DEMO_SCHOOLS) do play(x, y, G("BFW_VFX").school[k][3]) wesnoth.interface.delay(250) end
    end },
    { "Гибель: кости, дух, угли, драконьи угли, снег, вода", function()
      for _, k in ipairs(DEMO_DEATHS) do play(x, y, G("BFW_VFX").death[k][1]) wesnoth.interface.delay(250) end
    end },
    { "Школы магии II: природа, земля, вода, яд, тайная, песок, звёзды", function()
      for _, k in ipairs(DEMO_SCHOOLS2) do play(x, y, G("BFW_VFX").school[k][3]) wesnoth.interface.delay(250) end
    end },
    { "Гибель II: пламя, щепки, камни, крылья, перья, песок, пещера", function()
      for _, k in ipairs(DEMO_DEATHS2) do play(x, y, G("BFW_VFX").death[k][1]) wesnoth.interface.delay(250) end
    end },
    { "Гибель крупных: огр, всадник, грифон", function()
      for _, k in ipairs(DEMO_DEATHS_LARGE) do play(x, y, G("BFW_VFX").death[k][1]) wesnoth.interface.delay(250) end
    end },
    { "Пыль шагов: трава, снег, песок, мелководье, тяжёлая", function()
      for _, k in ipairs(DEMO_STEPS) do play(x, y, G("BFW_VFX").step[k][1]) wesnoth.interface.delay(250) end
    end },
    { "Прогулка по полосе: копейщик и конник (пыль шагов)", function()
      walk("Spearman", 12)
      walk("Cavalryman", 12)
    end },
    { "Строки вверху экрана (образцы)", function()
      local lines = {
        { "Ратмир — ветеран", "#e8d8a0" },
        { "Хранитель находит реликвию «Кольцо гонца».", "#80c0ff" },
        { "Мечник получает титул «Гроза орков».", "#ff9040" },
        { "Копейщик получает трофей «Рог вожака».", "#ffd080" },
        { "Лучник: удача — необычный путь!", "#e0c060" },
        { "Эльф: путь пробудился!", "#c080ff" },
        { "Вознесение: Добрыня стал легендой армии.", "#ffd700" },
        { "Дурное знамение: Вороны улетели. На душе стало спокойнее.", "#e0d0a0" },
      }
      for _, l in ipairs(lines) do bfw.say(l[1], l[2]) wesnoth.interface.delay(1600) end
    end },
  }
  local opts = {}
  for _, it in ipairs(items) do opts[#opts + 1] = { label = it[1] } end
  opts[#opts + 1] = { label = "Назад" }
  local i = pick or gui.get_user_choice({ speaker = "narrator", caption = "Демо эффектов",
    message = "Эффект на этой клетке (" .. x .. "," .. y .. "). Только показ: бойцы не меняются." }, opts)
  if i and items[i] then
    no_undo()
    items[i][2]()
    if step_no() > 0 then mark("demo") if i == 17 then mark("step") end advance() end
  end
end

-- the showroom: take the relic away (the ring goes with it)
function X.unrelic(u)
  u = u or cur_unit()
  if not (u and need_bfw()) then return end
  local id = u.variables.bfw_relic
  no_undo()
  if id then wesnoth.units.remove_modifications(u, { id = id }) end
  u.variables.bfw_relic = nil
  u.variables.bfw_has_relic = nil
  if bfw.look_sync then bfw.look_sync(u) end
  if id then
    -- the relic goes back to the pool (the showroom can hand it out again)
    wml.variables.bfw_relics_taken = (tostring(wml.variables.bfw_relics_taken or "")):gsub("," .. id:gsub("%p", "%%%0"), "", 1)
    if step_no() > 0 then mark("unrelic") advance() end
  end
end

return X
