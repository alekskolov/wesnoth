-- BforW: veteran traits, titles and trophies
local T = wml.tag
bfw = {}

local RACE = {
  orc = "орков", undead = "нежити", human = "людей", elf = "эльфов", dwarf = "гномов",
  troll = "троллей", merman = "водяных", naga = "наг", lizard = "ящеров", drake = "драконидов",
  goblin = "гоблинов", wolf = "волков", monster = "чудовищ", bats = "летучих мышей",
  gryphon = "грифонов", wose = "энтов", mechanical = "механизмов",
}

local function player_side(side)
  local s = wesnoth.sides[side]
  return s and s.controller ~= "ai" and s.controller ~= "null"
end

local function has_range(u, rng)
  for _, a in ipairs(u.attacks) do
    if a.range == rng then return true end
  end
  return false
end

local function label(u, text, color)
  wesnoth.interface.float_label(u.x, u.y, string.format("<span color='%s'>%s</span>", color or "#ffd700", text))
end

local function hint_once(var, msg)
  if not wml.variables[var] then
    wml.variables[var] = true
    wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", message = msg }
  end
end

local function overlay(img) return T.effect { apply_to = "overlay", add = img } end

local function esc(x) return (tostring(x):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

function bfw_uname(u)
  if u.name and tostring(u.name) ~= "" then return esc(u.name) end
  local t = wesnoth.unit_types[u.type]
  return esc(t and t.name or u.type)
end

local function sfx(name) pcall(wesnoth.audio.play, name) end
-- event handlers that change nothing irreversible keep the action undoable
local function undo_api(name)
  local x = wesnoth.experimental and wesnoth.experimental.game_events
  local f = x and rawget(x, name)
  if f then return f end
  local ok, g = pcall(function() return wesnoth.game_events[name] end)
  return ok and g or nil
end
local function undoable() local f = undo_api("set_undoable") if f then pcall(f, true) end end
local function safe_key(id) return (tostring(id):gsub("[^%w_]", "_")) end

-- chronicle: notable deeds of the player's army, shown after each victory and from the menu
function bfw.chron(text)
  local cur = wml.variables.bfw_chron_scn
  wml.variables.bfw_chron_scn = (cur and cur ~= "" and (cur .. "\n") or "") .. "• " .. text
end

-- short white flash on a unit (its level-in animation)
local function flash(u)
  wesnoth.wml_actions.animate_unit { flag = "levelin", T.filter { id = u.id } }
end

local TRAITS = {
  { id = "bfw_vet_bloodthirsty", name = "кровожадный",
    description = "Вкус победы сделал бойца опасным: +15% к урону в ближнем бою, но −4 к здоровью.",
    ok = function(u) return has_range(u, "melee") end,
    effects = { T.effect { apply_to = "attack", range = "melee", T.set_specials { mode = "append", T.damage { id = "bfw_honor", name = "доблесть", description = "+15% к урону в ближнем бою. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.15 } } },
                T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_vet_careful", name = "осторожный",
    description = "Боец научился беречь себя: +8 к здоровью, но −10% к урону в ближнем бою.",
    ok = function(u) return true end,
    effects = { T.effect { apply_to = "hitpoints", increase_total = 8, increase = 8 },
                T.effect { apply_to = "attack", range = "melee", increase_damage = "-10%" } } },
  { id = "bfw_vet_keen", name = "зоркий",
    description = "Глаз набит: +15% к урону дальних атак.",
    ok = function(u) return has_range(u, "ranged") end,
    effects = { T.effect { apply_to = "attack", range = "ranged", T.set_specials { mode = "append", T.damage { id = "bfw_honor", name = "доблесть", description = "+15% к урону дальних атак. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.15 } } } } },
  { id = "bfw_vet_tireless", name = "неутомимый",
    description = "Походы закалили ноги: +1 к передвижению.",
    ok = function(u) return true end,
    effects = { T.effect { apply_to = "movement", increase = 1 } } },
  { id = "bfw_vet_tough", name = "закалённый",
    description = "Шрамы — лучшая броня: +5 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону.",
    ok = function(u) return true end,
    effects = { T.effect { apply_to = "hitpoints", increase_total = 5, increase = 5 },
                T.effect { apply_to = "resistance", replace = false,
                           T.resistance { blade = -5, pierce = -5, impact = -5 } } } },
}

local TROPHIES = {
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
        description = "Соседние союзники попадают в ближнем бою на 10% чаще.",
        add = 10, cumulative = false, affect_self = false, affect_allies = true,
        T.affect_adjacent {}, T.filter_student { T.filter_weapon { range = "melee" } } } } } } },
}

local function give_trait(u)
  local pool = {}
  for _, t in ipairs(TRAITS) do
    if t.ok(u) then pool[#pool + 1] = t end
  end
  if #pool == 0 then return end
  local t = pool[mathx.random(1, #pool)]
  local cfg = { id = t.id, name = t.name, description = t.description }
  for _, e in ipairs(t.effects) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "trait", cfg)
  u.variables.bfw_vet = t.id
  label(u, "Черта ветерана: " .. t.name)
  hint_once("bfw_hint_trait", "Опытные бойцы получают черты ветерана. Загляните в описание бойца, чтобы узнать, что изменилось.")
end

local function give_title(u, race)
  local word = RACE[race]
  local name = "гроза " .. word
  local cfg = { id = "bfw_title_" .. race, name = name,
    description = "Этот боец сразил немало " .. word .. ": +15% к урону против них.",
    T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.damage { id = "bfw_title_" .. race, name = name,
        description = "+15% к урону против " .. word .. ".", multiply = 1.15,
        T.filter_opponent { race = race } } } },
    overlay("misc/bfw/ov/title.png") }
  wesnoth.units.add_modification(u, "trait", cfg)
  flash(u)
  sfx("fanfare-short.wav")
  bfw.chron(bfw_uname(u) .. " получает титул «" .. name .. "».")
  bfw.glory(1)
  u.variables.bfw_titles = (u.variables.bfw_titles or 0) + 1
  label(u, "Титул: " .. name, "#ff9040")
  hint_once("bfw_hint_title", "Боец, победивший многих врагов одного племени, получает почётный титул.")
end

local function give_trophy(u)
  if u.variables.bfw_temp or u.variables.bfw_trophy then return end
  local taken = wml.variables.bfw_trophies or ""
  local pool = {}
  local has_cry = u:matches { ability = "bfw_warcry" }
  for _, t in ipairs(TROPHIES) do
    if not taken:find(t.id, 1, true) and not (has_cry and t.id == "bfw_trophy_horn") then pool[#pool + 1] = t end
  end
  if #pool == 0 then return end
  local t = pool[mathx.random(1, #pool)]
  wml.variables.bfw_trophies = taken .. "," .. t.id
  u.variables.bfw_trophy = t.id
  local cfg = { id = t.id, name = t.name, description = t.description, image = t.image, duration = "forever" }
  for _, e in ipairs(t.effects) do cfg[#cfg + 1] = e end
  cfg[#cfg + 1] = overlay("misc/bfw/ov/" .. t.id:gsub("^bfw_", "") .. ".png")
  wesnoth.units.add_modification(u, "object", cfg)
  wesnoth.wml_actions.message { speaker = "narrator", image = t.image,
    caption = t.name, message = "Над телом поверженного врага найден трофей.\n\n" .. t.description .. "\n\nЧто есть у бойца, видно по долгому нажатию на него → «Снаряжение и награды»." }
end

function bfw.on_die()
  local c = wesnoth.current.event_context
  if c.x1 then
    local d = wesnoth.units.get(c.x1, c.y1)
    local kk = c.x2 and wesnoth.units.get(c.x2, c.y2)
    if kk and d and kk.id == d.id then kk = nil end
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
  if dead.canrecruit then give_trophy(k) end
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
  if not u or player_side(u.side) then return end
  local extra = MOD_EXTRA[u.type] or {}
  local list = {}
  for _, t in ipairs(u.advances_to) do
    if t:sub(1, 4) == "BFW " or extra[t] then list[#list + 1] = t end
  end
  -- never strip every option, unless the stock type had none (then it falls back to its AMLA)
  local raw = wesnoth.unit_types[u.type] and wesnoth.unit_types[u.type].__cfg.advances_to
  local stock_null = raw == nil or raw == "" or raw == "null"
  if #list > 0 and (#list < #u.advances_to or stock_null) then
    wesnoth.units.add_modification(u, "object", { silent = true,
      T.effect { apply_to = "remove_advancement", types = table.concat(list, ",") } })
  end
end

-- Heir to the Throne: winter power and Knalga's blessing (covers units on the map and on the recall list)
local WINTER_TYPES = { ["BFW Frost Mage"]=true, ["BFW Frost Archmage"]=true, ["BFW Stormcaller"]=true,
  ["BFW Storm Mistress"]=true, ["BFW Tidecaller"]=true, ["BFW Sea Witch"]=true, ["BFW Storm Priestess"]=true }

local function has_object(u, id)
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

local function side1_units()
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
    hint_once("bfw_hint_winter", "Зима усиливает тех, кто повелевает холодом и бурей: в этом сценарии у них на один удар больше в дальнем бою.")
  end
end

-- ===================================================================
-- Intercept: polearm fighters strike an enemy that steps next to them
-- ===================================================================
local POLEARMS = { spear = true, pike = true, halberd = true, halberd2 = true, lance = true,
  trident = true, trident2 = true, glaive = true, javelin = true }

local function polearm_damage(u)
  local best, name = 0, nil
  for _, a in ipairs(u.attacks) do
    if a.range == "melee" and a.type == "pierce" and POLEARMS[a.name] and a.damage > best then best, name = a.damage, a.name end
  end
  return best, name
end

function bfw._icpt_any(mover, x, y)
  local key = wesnoth.current.turn .. ":" .. wesnoth.current.side
  for _, i in ipairs(wesnoth.units.find_on_map { ability = "bfw_intercept", T.filter_adjacent { x = x, y = y } }) do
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
  if not bfw._icpt_any(mover, c.x1, c.y1) then undoable() return end
  local key = wesnoth.current.turn .. ":" .. wesnoth.current.side
  for _, i in ipairs(wesnoth.units.find_on_map { ability = "bfw_intercept", T.filter_adjacent { x = c.x1, y = c.y1 } }) do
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
          mover.hitpoints = math.max(1, mover.hitpoints - dmg)
          label(mover, "перехват −" .. dmg, "#ff4040")
        else
          label(mover, "перехват: промах", "#c0c0c0")
        end
        hint_once("bfw_hint_intercept", "Бойцы с длинным древковым оружием встречают подходящего врага ударом — ещё до того, как он успеет атаковать.")
        if mover.hitpoints <= 1 then return end
      end
    end
  end
end

-- ===================================================================
-- Relics: rare finds in villages; can be handed to a neighbour
-- ===================================================================
local RELICS = {
  { id = "bfw_relic_windcharm", name = "Оберег ветра", image = "items/necklace-stone.png",
    description = "Носитель проскальзывает мимо врагов, не задерживаясь в их зоне контроля. Но оберег тянет силы: −4 к здоровью.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.skirmisher { id = "skirmisher",
        name = "застрельщик", female_name = "застрельщица",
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
    description = "Руны ускоряют руку: +1 удар у атак ближнего боя, но каждый удар чуть слабее (−2 к урону).",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_attacks = 1, increase_damage = -2 } } },
  { id = "bfw_relic_bow", name = "Хрустальный лук", image = "items/bow-crystal.png",
    description = "Дальние атаки носителя попадают на 10% чаще. Хрупкая вещь требует бережного обращения: −4 к здоровью.",
    effects = { T.effect { apply_to = "attack", range = "ranged",
        T.set_specials { mode = "append", T.chance_to_hit { id = "bfw_relic_aim", name = "меткость",
          description = "Эта атака попадает на 10% чаще.", add = 10, cumulative = true } } },
      T.effect { apply_to = "hitpoints", increase_total = -4 } } },
  { id = "bfw_relic_stone", name = "Каменный талисман", image = "items/talisman-stone.png",
    description = "Кожа носителя твердеет: +15% к сопротивлению режущему, колющему и крушащему урону. Но тяжесть даёт о себе знать: −1 к передвижению.",
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -15, pierce = -15, impact = -15 } },
      T.effect { apply_to = "movement", increase = -1 } } },
  { id = "bfw_relic_ring", name = "Кольцо гонца", image = "items/ring-silver.png",
    description = "+2 к передвижению, но в спешке легко подставиться: −10% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "movement", increase = 2 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 10, pierce = 10, impact = 10 } } } },
}
local RELIC_BY_ID = {}
for _, r in ipairs(RELICS) do RELIC_BY_ID[r.id] = r end

local function relic_object(r)
  local cfg = { id = r.id, name = r.name, description = r.description, image = r.image, duration = "forever" }
  for _, e in ipairs(r.effects) do cfg[#cfg + 1] = e end
  local code = r.id:sub(1, 8) == "bfw_heir" and "heirloom" or r.id:gsub("^bfw_", "")
  cfg[#cfg + 1] = overlay("misc/bfw/ov/" .. code .. (r.awake and "_awake" or "") .. ".png")
  return cfg
end

local function give_relic(u, r, keep_moves)
  local full = u.moves == u.max_moves
  local before = u.moves
  wesnoth.units.add_modification(u, "object", relic_object(r))
  if keep_moves then u.moves = math.min(before, u.max_moves)
  elseif full then u.moves = u.max_moves end
  u.variables.bfw_relic = r.id
  u.variables.bfw_has_relic = true
  flash(u)
end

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
  if not u or not player_side(u.side) or u.variables.bfw_has_relic or u.variables.bfw_temp then undoable() return end
  if wml.variables.bfw_relic_scn == wesnoth.scenario.id then undoable() return end
  local h = roll_hash(wesnoth.scenario.id .. ":relic:" .. wesnoth.current.turn)
  if h % 100 >= 12 then undoable() return end
  local taken = wml.variables.bfw_relics_taken or ""
  local pool = {}
  for _, r in ipairs(RELICS) do
    if not taken:find(r.id, 1, true) then pool[#pool + 1] = r end
  end
  if #pool == 0 then undoable() return end
  local r = pool[(h // 100) % #pool + 1]
  wml.variables.bfw_relics_taken = taken .. "," .. r.id
  wml.variables.bfw_relic_scn = wesnoth.scenario.id
  give_relic(u, r)
  sfx("bfw/relic.ogg")
  bfw.chron(bfw_uname(u) .. " находит реликвию «" .. r.name .. "».")
  bfw.glory(1)
  bfw.mark_gear(u)
  wesnoth.wml_actions.message { speaker = "narrator", image = r.image, caption = r.name,
    message = "В деревне нашлась старинная вещь.\n\n" .. r.description .. "\n\nЧто есть у бойца, видно по долгому нажатию на него → «Снаряжение и награды»." }
  hint_once("bfw_hint_relic", "Реликвию можно передать соседнему союзнику: долгое нажатие на её владельца → «Передать реликвию». У бойца может быть только одна реликвия.")
end

function bfw.relic_pass()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u or not u.variables.bfw_has_relic then undoable() return end
  local r = bfw.relic_def(u.variables.bfw_relic)
  if not r then undoable() return end
  local stamp = wesnoth.scenario.id .. ":" .. wesnoth.current.turn
  if wml.variables["bfw_relic_moved_" .. r.id] == stamp then
    wesnoth.wml_actions.message { speaker = "narrator", image = r.image, caption = r.name,
      message = "Эту реликвию уже передавали в этот ход." }
    undoable()
    return
  end
  local cands = {}
  for _, n in ipairs(wesnoth.units.find_on_map { side = u.side, T.filter_adjacent { id = u.id } }) do
    if not n.variables.bfw_has_relic and not n.variables.bfw_temp then cands[#cands + 1] = n end
  end
  if #cands == 0 then
    wesnoth.wml_actions.message { speaker = "narrator", image = r.image, caption = r.name,
      message = "Рядом нет союзника без реликвии, которому её можно передать." }
    undoable()
    return
  end
  local opts = {}
  for _, n in ipairs(cands) do
    opts[#opts + 1] = { image = n.__cfg.image or "", label = esc(tostring(n.name) ~= "" and tostring(n.name) or n.type) }
  end
  opts[#opts + 1] = { label = "Оставить у себя" }
  local i = gui.get_user_choice({ speaker = "narrator", image = r.image, caption = r.name,
    message = "Кому передать реликвию?" }, opts)
  local n = cands[i]
  if not n then undoable() return end
  wml.variables["bfw_relic_moved_" .. r.id] = stamp
  wesnoth.units.remove_modifications(u, { id = r.id })
  u.moves = math.min(u.moves, u.max_moves)
  u.variables.bfw_relic = nil
  u.variables.bfw_has_relic = nil
  give_relic(n, r, true)
  bfw.mark_gear(n)
  bfw.mark_gear(u)
  label(n, r.name, "#80c0ff")
end

-- ===================================================================
-- Pursuit (mounted fighters move again after a kill) and mentors
-- ===================================================================
local function weapon_has_special(wcfg, id)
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
    hint_once("bfw_hint_pursuit", "Всадник, сразивший врага, может сделать ещё шаг.")
  end
end

function bfw.mentors()
  local side = wesnoth.current.side
  if not player_side(side) then return end
  for _, u in ipairs(wesnoth.units.find_on_map { side = side, level = "0-1" }) do
    local mentor = wesnoth.units.find_on_map { side = side, race = u.race, level = "3-99",
      T.filter_adjacent { id = u.id } }[1]
    if mentor and u.experience < u.max_experience - 1 then
      u.experience = u.experience + 1
      hint_once("bfw_hint_mentor", "Новички, которые стоят рядом с опытными бойцами своего народа, учатся у них быстрее.")
    end
  end
end

-- ===================================================================
-- Road decisions: a small choice at the start of some scenarios
-- ===================================================================
local function side_units(side)
  return wesnoth.units.find_on_map { side = side }
end

local BUFF_EFFECTS = {}

local function scenario_buff(side, id, effects)
  BUFF_EFFECTS[id] = effects
  wml.variables.bfw_dec_buff = id
  wml.variables.bfw_dec_buff_scn = wesnoth.scenario.id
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
    u.experience = math.min(u.max_experience - 1, u.experience + n)
  end
end

local function narr(caption, text)
  wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", caption = caption, message = text }
end

local DECISIONS = {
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
        for _, u in ipairs(side_units(side)) do
          u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints / 4))
        end
        scenario_buff(side, "bfw_dec_march", { T.effect { apply_to = "movement", increase = 1 } })
      end
    end },
  { id = "prisoner", caption = "Пленный разведчик",
    text = "Ночью дозорные поймали вражеского разведчика. Он молчит и смотрит в землю.",
    options = { "Допросить его: у врага станет меньше золота", "Отпустить с миром: армия получит немного опыта" },
    apply = function(side, i)
      if i == 1 then
        for _, s in ipairs(wesnoth.sides) do
          if s.controller == "ai" and wesnoth.sides.is_enemy(side, s.side) and s.gold > 0 then
            s.gold = math.floor(s.gold * 0.75)
          end
        end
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
        narr("Дурное знамение", "Смех разнёсся по лагерю, и солдаты выступили бодрее: в этом бою +1 к передвижению.")
      else
        wml.variables.bfw_dec_omen_good = nil
        scenario_buff(side, "bfw_dec_omen", { T.effect { apply_to = "attack", increase_damage = "-10%" } })
        narr("Дурное знамение", "Смех вышел натянутым. В этом бою бойцы наносят на 10% меньше урона.")
      end
    end },
  { id = "wagon", caption = "Брошенный обоз",
    text = "У дороги стоит брошенный обоз. Может, внутри что-то ценное — а может, это ловушка.",
    options = { "Обыскать", "Обойти стороной" },
    apply = function(side, i)
      if i ~= 1 then return end
      if mathx.random(1, 100) <= 60 then
        wesnoth.sides[side].gold = wesnoth.sides[side].gold + 50
        narr("Брошенный обоз", "В обозе нашлось 50 золотых.")
      else
        local us = side_units(side)
        for n = 1, math.min(2, #us) do
          local u = table.remove(us, mathx.random(1, #us))
          u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints * 0.3))
        end
        narr("Брошенный обоз", "Засада! Нападавшие скрылись, но кое-кто из бойцов ранен.")
      end
    end },
}

-- overworld maps and cutscenes end in "victory" without a battle
local function no_battle()
  if wesnoth.scenario.id == "00_The_Great_Continent" then return true end
  return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } } == 0
end

function bfw.on_prestart()
  if not wml.variables.bfw_seed then wml.variables.bfw_seed = mathx.random(1, 999999) end
  wml.variables.bfw_scn_fought = nil
  if not no_battle() then wml.variables.bfw_scn_count = (wml.variables.bfw_scn_count or 0) + 1 end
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
    u.variables.bfw_icpt = nil
    local vars = wml.get_child(u.__cfg, "variables")
    if vars then for k in pairs(vars) do if type(k) == "string" and k:sub(1, 8) == "bfw_pal_" then u.variables[k] = nil end end end
    u.variables.bfw_dmg_s = nil
    u.variables.bfw_sp_ram = nil
    u.variables.bfw_sp_focus = nil
    u.variables.bfw_order_used = nil
  end
end

function bfw.road_decision()
  if no_battle() then return end
  local side = 1
  if not player_side(side) or wesnoth.scenario.type ~= "scenario" then return end
  if wml.variables.bfw_pending_refugees then
    wml.variables.bfw_pending_refugees = nil
    wesnoth.sides[side].gold = wesnoth.sides[side].gold + 70
    narr("Благодарность", "Беженцы, которым вы помогли, добрались до своих. Их родичи прислали 70 золотых.")
  end
  local n = wml.variables.bfw_scn_count or 0
  if n < 2 or wml.variables.bfw_dec_last == n - 1 then return end
  if mathx.random(1, 100) > 35 then return end
  local used = wml.variables.bfw_dec_used or ""
  local gold = wesnoth.sides[side].gold
  local pool = {}
  for _, d in ipairs(DECISIONS) do
    if not used:find(d.id, 1, true) and gold >= (d.need_gold or 0) then pool[#pool + 1] = d end
  end
  if #pool == 0 then
    wml.variables.bfw_dec_used = ""
    return
  end
  local d = pool[mathx.random(1, #pool)]
  wml.variables.bfw_dec_used = used .. "," .. d.id
  wml.variables.bfw_dec_last = n
  local labels, notes = {}, {}
  for _, o in ipairs(d.options) do
    local l, rest = o:match("^(.-):%s*(.+)$")
    if not l then l, rest = o:match("^(.-)%s*%((.+)%)$") end
    labels[#labels + 1] = l or o
    if rest then notes[#notes + 1] = "• <b>" .. (l or o) .. "</b>: " .. rest end
  end
  local msg = d.text .. (#notes > 0 and ("\n\n" .. table.concat(notes, "\n")) or "")
  local i = gui.get_user_choice({ speaker = "narrator", image = "wesnoth-icon.png", caption = d.caption, message = msg }, labels)
  d.apply(side, i)
end

-- ===================================================================
-- Battle brothers, nemesis, scars and laurels
-- ===================================================================
local function uname(u)
  if u.name and tostring(u.name) ~= "" then return tostring(u.name) end
  local t = wesnoth.unit_types[u.type]
  return t and tostring(t.name) or u.type
end

local function find_any(id)
  local u = wesnoth.units.find_on_map { id = id }[1]
  if u then return u end
  return wesnoth.units.find_on_recall { id = id }[1]
end

local function form_bond(a, b)
  for _, pair in ipairs({ { a, b }, { b, a } }) do
    local u, p = pair[1], pair[2]
    u.variables.bfw_bond = p.id
    wesnoth.units.add_modification(u, "object", { id = "bfw_bond", silent = true, take_only_once = false,
      T.effect { apply_to = "new_ability", T.abilities { T.chance_to_hit { id = "bfw_bond",
        name = "побратим", female_name = "побратим",
        description = "Рядом с побратимом (" .. uname(p) .. ") этот боец попадает на 10% чаще.",
        add = 10, cumulative = false, affect_self = true,
        T.filter { T.filter_adjacent { id = p.id } } } } },
      T.effect { apply_to = "overlay", add = "misc/bfw/ov/bond.png" } })
    flash(u)
  end
  sfx("bfw/bond.ogg")
  bfw.chron(bfw_uname(a) .. " и " .. bfw_uname(b) .. " становятся побратимами.")
  bfw.glory(1)
  label(a, "побратимы", "#80ff80")
  label(b, "побратимы", "#80ff80")
  hint_once("bfw_hint_bond", "Бойцы, которые не раз вместе били одного врага, стали побратимами. Рядом друг с другом они сражаются лучше.")
end

local function break_bond(u)
  if u.variables.bfw_bond then
    wesnoth.units.remove_modifications(u, { id = "bfw_bond" })
    u.variables.bfw_bond = nil
  end
end

function bfw.on_any_death(dead, k)
  if player_side(dead.side) then bfw.pers_grief(dead) end
  if player_side(dead.side) and dead.level >= 2 and not dead.variables.bfw_temp then
    wml.variables.bfw_fallen = (wml.variables.bfw_fallen or 0) + 1
    bfw.chron("Пал " .. bfw_uname(dead) .. " (" .. esc(tostring(wesnoth.unit_types[dead.type] and wesnoth.unit_types[dead.type].name or dead.type)) .. ", ур. " .. dead.level .. ").")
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
  if player_side(dead.side) and dead.level >= 2 and not player_side(k.side) and wesnoth.sides.is_enemy(k.side, dead.side)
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
    hint_once("bfw_hint_nemesis", "Враг, сразивший опытного бойца, становится заклятым врагом. Тот, кто отомстит, будет вознаграждён.")
  end
  -- avenging a fallen veteran is rewarded
  if dead.variables.bfw_nemesis and player_side(k.side) and wesnoth.sides.is_enemy(k.side, dead.side) then
    label(k, "отмщение!", "#ffd700")
    sfx("bfw/vengeance.ogg")
    bfw.chron(bfw_uname(k) .. " мстит за павшего: " .. esc(dead.variables.bfw_nemesis) .. ".")
    bfw.glory(2)
    if not k.variables.bfw_vet then
      give_trait(k)
    else
      k.experience = math.min(k.max_experience - 1, k.experience + math.floor(k.max_experience / 3))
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

local function try_scar(u, before, dmg_type)
  if not u or u.hitpoints <= 0 or not player_side(u.side) or u.variables.bfw_scar or not dmg_type then return end
  if u.hitpoints >= before or u.hitpoints > math.floor(u.max_hitpoints * 0.15) then return end
  u.variables.bfw_scar = dmg_type
  local res = {}
  res[dmg_type] = -10
  wesnoth.units.add_modification(u, "trait", { id = "bfw_scar", name = "шрам",
    description = "Боец едва пережил страшный удар и запомнил урок: +10% к сопротивлению этому типу урона, но −2 к здоровью.",
    T.effect { apply_to = "resistance", replace = false, T.resistance(res) },
    T.effect { apply_to = "hitpoints", increase_total = -2 } })
  label(u, "шрам", "#ff9090")
  sfx("bfw/scar.ogg")
  bfw.chron(bfw_uname(u) .. " чудом выживает и получает шрам.")
  flash(u)
  hint_once("bfw_hint_scar", "Тот, кто чудом выжил, получает шрам — и становится крепче против того, что его чуть не убило.")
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
      hint_once("bfw_hint_ram", "Удар щитом можно применять лишь несколько раз за бой — берегите его для нужного момента.")
    elseif w.name == "focus" then
      a.variables.bfw_sp_focus = (a.variables.bfw_sp_focus or 0) + 1
      hint_once("bfw_hint_focus", "Средоточие — всё, что маг способен вложить в одно заклинание. Второй раз в этом бою не выйдет.")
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
  -- battle brothers: allies who keep striking the same enemy together
  if a and d and not inert(d) and player_side(a.side) and not a.variables.bfw_bond then
    for _, ally in ipairs(wesnoth.units.find_on_map { side = a.side, T.filter_adjacent { id = d.id } }) do
      if ally.id ~= a.id and not ally.variables.bfw_bond then
        local key = "bfw_pal_" .. safe_key(ally.id)
        local n = (a.variables[key] or 0) + 1
        a.variables[key] = n
        if n >= 3 then
          a.variables[key] = nil
          form_bond(a, ally)
          break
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
    if v > top and u.id ~= wml.variables.bfw_laurel_last then best, top = u, v end
  end
  if not best or top < 20 then return end
  wml.variables.bfw_laurel_last = best.id
  best.experience = math.min(best.max_experience - 1, best.experience + math.floor(best.max_experience * 0.2))
  bfw.chron("Лавры боя: " .. bfw_uname(best) .. " — больше всех урона (" .. top .. "), награда — опыт за доблесть.")
  bfw.glory(1)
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
  if id == "bfw_dec_march" then u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints / 4)) end
  local cfg = { id = id, duration = "scenario", silent = true, take_only_once = false }
  for _, e in ipairs(eff) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "object", cfg)
end

-- ===================================================================
-- Orders: shield wall (heavy infantry) and healing burst (druids)
-- ===================================================================
local ORDERS = {
  { ability = "bfw_sk_shieldwall", cap = 2, name = "Сомкнуть щиты",
    text = "Боец и его соседи смыкают щиты: +15% к сопротивлению режущему, колющему и крушащему урону до начала вашего следующего хода. Боец больше не сможет ни ходить, ни атаковать в этот ход.",
    apply = function(u)
      wesnoth.units.add_modification(u, "object", { id = "bfw_shieldwall", duration = "turn", silent = true, take_only_once = false,
        T.effect { apply_to = "new_ability", T.abilities { T.resistance { id = "bfw_shieldwall", name = "сомкнутые щиты",
          female_name = "сомкнутые щиты", description = "+15% к сопротивлению режущему, колющему и крушащему урону у бойца и соседних союзников до начала его следующего хода.",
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
}

function bfw.order()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u or not player_side(u.side) or u.side ~= wesnoth.current.side or u.attacks_left < 1 then undoable() return end
  local o
  for _, cand in ipairs(ORDERS) do
    if u:matches { ability = cand.ability } then o = cand break end
  end
  if not o then undoable() return end
  local used = u.variables.bfw_order_used or 0
  if used >= o.cap then
    wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", caption = o.name,
      message = "В этом бою приказ уже отдан." }
    undoable()
    return
  end
  local i = gui.get_user_choice({ speaker = "narrator", image = u.__cfg.image or "wesnoth-icon.png", caption = o.name,
    message = o.text .. "\n\nОсталось: " .. (o.cap - used) }, { "Применить", "Отмена" })
  if i ~= 1 then undoable() return end
  u.variables.bfw_order_used = used + 1
  u.attacks_left = 0
  o.apply(u)
  hint_once("bfw_hint_orders", "Некоторые бойцы умеют отдавать приказы: долгое нажатие на бойца → «Приказ…». Приказы редки — используйте их в решающий момент.")
end

-- ===================================================================
-- Chronicle display, army fate, healer growth, zone-of-control hints
-- ===================================================================
local function show_scenario_chronicle()
  local cur = wml.variables.bfw_chron_scn
  if not cur or cur == "" then return end
  local title = esc(wesnoth.scenario.name or "")
  local _, lines = cur:gsub("\n", "")
  if lines >= 1 then
    wesnoth.wml_actions.message { speaker = "narrator", image = "items/book3.png", caption = "Летопись: " .. title, message = cur }
  end
  local all = wml.variables.bfw_chron_all
  wml.variables.bfw_chron_all = (all and all ~= "" and (all .. "\n\n") or "") .. "<b>" .. title .. "</b>\n" .. cur
  wml.variables.bfw_chron_scn = nil
end

local _victory = bfw.on_victory
function bfw.on_victory()
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if u.variables.bfw_temp then u:erase() end
  end
  for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do
    if u.variables.bfw_temp then u:erase() end
  end
  local fought = wml.variables.bfw_scn_fought
  wml.variables.bfw_scn_fought = nil
  if not fought then
    show_scenario_chronicle()
    return
  end
  _victory()
  if player_side(1) then
    bfw.glory(wml.variables.bfw_short_campaign and 5 or 3)
    if not wml.variables.bfw_glory_told then
      wml.variables.bfw_glory_told = true
      bfw.chron("Победа приносит армии славу. Всего славы: " .. (wml.variables.bfw_glory or 0) .. " (её тратят в штабе — долгое нажатие на лидера).")
    end
  end
  show_scenario_chronicle()
end

function bfw.show_chronicle()
  local all = wml.variables.bfw_chron_all or ""
  local cur = wml.variables.bfw_chron_scn or ""
  local text = all
  if cur ~= "" then text = (text ~= "" and (text .. "\n\n") or "") .. "<b>Этот бой</b>\n" .. cur end
  if text == "" then text = "Пока летописцу нечего записать. Сражайтесь — и о ваших бойцах сложат истории." end
  sfx("bfw/chronicle.ogg")
  wesnoth.wml_actions.message { speaker = "narrator", image = "items/book3.png", caption = "Летопись отряда", message = text }
end

local FATES = {
  { id = "hardened", label = "Закалённые", text = "+15% к здоровью всех бойцов, но −10% к урону.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = "15%", heal_full = true },
                T.effect { apply_to = "attack", increase_damage = "-10%" } } },
  { id = "avengers", label = "Мстители", text = "+10% к урону, но −10% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "attack", increase_damage = "10%" },
                T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 10, pierce = 10, impact = 10 } } } },
  { id = "pathfinders", label = "Следопыты", text = "+1 к передвижению всех бойцов, но −10% к здоровью.",
    effects = { T.effect { apply_to = "movement", increase = 1 },
                T.effect { apply_to = "hitpoints", increase_total = "-10%" } } },
  { id = "treasurers", label = "Казначеи", text = "+30 золотых в начале каждого боя, но бойцам нужно на 10% больше опыта для повышения.",
    effects = { T.effect { apply_to = "max_experience", increase = "10%" } } },
}
local FATE_BY_ID = {}
for _, f in ipairs(FATES) do FATE_BY_ID[f.id] = f end

-- the army fate feature was removed: clean it up from older saves
local function apply_fate(u)
  if u.variables.bfw_fate_gone then return end
  u.variables.bfw_fate_gone = true
  if has_object(u, "bfw_fate") then
    local full = u.moves == u.max_moves
    wesnoth.units.remove_modifications(u, { id = "bfw_fate" })
    if full then u.moves = u.max_moves end
  end
end
local function apply_fate_old(u)
  local f = FATE_BY_ID[wml.variables.bfw_fate or ""]
  if not f or u.side ~= 1 or not player_side(1) or has_object(u, "bfw_fate") then return end
  local full = u.moves == u.max_moves
  local cfg = { id = "bfw_fate", name = "Судьба: " .. f.label, description = f.text, duration = "forever", silent = true, take_only_once = false }
  for _, e in ipairs(f.effects) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "object", cfg)
  if full then u.moves = u.max_moves end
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
end

function bfw.choose_fate()
  wml.variables.bfw_fate = nil
  do return end
  if no_battle() then return end
  if wml.variables.bfw_fate or not player_side(1) or wesnoth.scenario.type ~= "scenario" then return end
  local opts = {}
  for _, f in ipairs(FATES) do opts[#opts + 1] = { label = f.label, description = f.text } end
  local i = gui.get_user_choice({ speaker = "narrator", image = "wesnoth-icon.png", caption = "Судьба армии",
    message = "Каждая армия однажды выбирает, какой ей быть. Этот выбор останется с вами до конца кампании." }, opts)
  local f = FATES[i] or FATES[1]
  wml.variables.bfw_fate = f.id
  sfx("bfw/fate.ogg")
  for _, u in ipairs(side1_units()) do apply_fate(u) end
  bfw.chron("Армия выбирает свою судьбу: " .. f.label .. ".")
end

function bfw.fate_turn1()
  do return end
  if no_battle() then return end
  if wml.variables.bfw_fate == "treasurers" and player_side(1) then
    wesnoth.sides[1].gold = wesnoth.sides[1].gold + 30
    local l = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
    if l then label(l, "+30 золотых", "#ffd700") end
  end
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
      for _, a in ipairs(wesnoth.units.find_on_map { side = side, T.filter_adjacent { id = h.id } }) do
        local hp = before[a.x .. "," .. a.y]
        if hp and a.hitpoints > hp then n = n + 1 end
      end
      if n > 0 and h.experience < h.max_experience - 1 then
        h.experience = math.min(h.max_experience - 1, h.experience + math.min(2, n))
        hint_once("bfw_hint_healers", "Лекари учатся у каждого раненого, которого лечат: за исцелённых союзников они получают опыт.")
      end
    end
  end
  -- first enemy skirmisher in sight
  if not wml.variables.bfw_hint_skirm then
    local sk = wesnoth.units.find_on_map { ability = "skirmisher", T.filter_side { T.enemy_of { side = side } },
      T.filter_vision { side = side, visible = true } }[1]
    if sk then
      wesnoth.interface.float_label(sk.x, sk.y, "<span color='#ffb060'>застрельщик</span>")
      hint_once("bfw_hint_skirm", "Осторожно: этот враг — застрельщик. Он не останавливается в зоне контроля ваших бойцов и может проскользнуть сквозь строй.")
    end
  end
end

-- ===================================================================
-- Glory and the war council (campaign-long upgrade tree)
-- ===================================================================
function bfw.glory(n)
  if not player_side(1) then return end
  wml.variables.bfw_glory = (wml.variables.bfw_glory or 0) + n
  wml.variables.bfw_glory_total = (wml.variables.bfw_glory_total or 0) + n
  local l = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
  if l then label(l, "+" .. n .. " славы", "#ffe080") end
  hint_once("bfw_hint_glory", "Подвиги приносят армии славу. Её тратят в штабе (долгое нажатие на лидера → «Штаб» → «Военный совет»): там открываются доктрины, которые остаются с армией до конца кампании.")
end

local function has_node(id)
  local s = wml.variables.bfw_council or ""
  return s:find("," .. id .. ",", 1, true) ~= nil
end

local NODES = {
  -- Сталь
  { id = "finish", branch = "Сталь", tier = 1, cost = 4, name = "Добить раненого",
    text = "Атаки по врагу, у которого осталось не больше четверти здоровья, наносят +40% урона. Такие бонусы к урону не складываются: действует самый сильный." },
  { id = "onslaught", branch = "Сталь", tier = 2, cost = 7, name = "Натиск",
    text = "Боец, который за этот ход прошёл не меньше трёх клеток, бьёт в ближнем бою на 15% сильнее. Такие бонусы к урону не складываются: действует самый сильный." },
  { id = "reserves", branch = "Сталь", tier = 3, cost = 10, name = "Резервы короны",
    text = "Раз за бой лидер может призвать двух верных бойцов (самый дешёвый тип из вашего найма) — бесплатно и без содержания. После боя резерв уходит." },
  -- Хитрость
  { id = "scouts", branch = "Хитрость", tier = 1, cost = 4, name = "Лазутчики",
    text = "В начале каждого боя лазутчики приоткрывают туман вокруг вражеских лидеров." },
  { id = "paths", branch = "Хитрость", tier = 2, cost = 7, name = "Тайные тропы",
    text = "В первый ход каждого боя ваши бойцы не задерживаются в зоне контроля врагов." },
  { id = "defectors", branch = "Хитрость", tier = 3, cost = 10, name = "Перебежчики",
    text = "На втором ходу каждого боя один простой вражеский боец 1-го уровня переходит на вашу сторону (после боя уходит своей дорогой)." },
  -- Дух
  { id = "laststand", branch = "Дух", tier = 1, cost = 4, name = "Последний рубеж",
    text = "Бойцы, у которых осталось не больше 30% здоровья, наносят на 20% больше урона. Такие бонусы к урону не складываются: действует самый сильный." },
  { id = "memory", branch = "Дух", tier = 2, cost = 7, name = "Память павших",
    text = "Каждый павший ветеран (2-го уровня и выше) навсегда добавляет армии +1% к урону (не больше +15%; учитывается со следующего боя)." },
  { id = "miracle", branch = "Дух", tier = 3, cost = 10, name = "Молитва",
    text = "Раз за бой лидер может вознести молитву: все ваши бойцы восстанавливают 8 здоровья и излечиваются от яда. Лидер теряет атаку в этот ход." },
  { id = "retribution", branch = "Сталь", tier = 4, cost = 14, name = "Удар возмездия",
    text = "Раз за бой каждый боец, сразивший врага, сразу получает ещё одну атаку." },
  { id = "falsecamp", branch = "Хитрость", tier = 4, cost = 14, name = "Ложный лагерь",
    text = "В начале каждого боя враг тратит силы на ложный лагерь: вражеские командиры теряют почти треть золота." },
  { id = "banner", branch = "Дух", tier = 4, cost = 10, name = "Знамя",
    text = "Раз за бой лидер может поднять знамя: бойцы рядом с ним бьют сильнее до вашего следующего хода." },
  { id = "unity", branch = "Общая", tier = 5, cost = 8, name = "Единство", needs = { "onslaught", "paths", "memory" },
    text = "Открывается после двух доктрин второго уровня из разных ветвей. Лидер вдохновляет соседей: союзники рядом с ним восстанавливают 4 здоровья в начале хода." },
}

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
    list[#list + 1] = { id = "bfw_doc_finish", T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.damage { id = "bfw_fury", unique_id = "bfw_finish", name = "добить раненого", description = "+40% к урону по врагу, у которого осталось не больше четверти здоровья (доктрина «Добить раненого»).",
        multiply = 1.4, T.filter_opponent { formula = "hitpoints * 4 <= max_hitpoints" } } } } }
  end
  if has_node("onslaught") then
    list[#list + 1] = { id = "bfw_doc_onslaught", T.effect { apply_to = "attack", range = "melee", T.set_specials { mode = "append",
      T.damage { id = "bfw_fury", unique_id = "bfw_onslaught", name = "натиск", description = "+15% к урону в ближнем бою, если перед атакой боец прошёл не меньше трёх клеток (доктрина «Натиск»).",
        multiply = 1.15, active_on = "offense", T.filter_self { formula = "if(wml_vars.bfw_walked, wml_vars.bfw_walked, 0) >= 3" } } } } }
  end
  if has_node("laststand") then
    list[#list + 1] = { id = "bfw_doc_laststand", T.effect { apply_to = "attack", T.set_specials { mode = "append",
      T.damage { id = "bfw_fury", unique_id = "bfw_laststand", name = "последний рубеж", description = "+20% к урону, пока у бойца не больше 30% здоровья (доктрина «Последний рубеж»).",
        multiply = 1.2, T.filter_self { formula = "hitpoints * 10 <= max_hitpoints * 3" } } } } }
  end
  if has_node("unity") then
    list[#list + 1] = { id = "bfw_doc_unity", leader_only = true, T.effect { apply_to = "new_ability", T.abilities {
      T.heals { id = "bfw_unity", name = "единство", female_name = "единство", value = 4, affect_allies = true, affect_self = false,
        description = "Союзники рядом с лидером восстанавливают 4 здоровья в начале хода.", T.affect_adjacent {} } } } }
  end
  if has_node("memory") then
    local v = math.min(15, wml.variables.bfw_fallen or 0)
    if v > 0 then
      list[#list + 1] = { id = "bfw_doc_memory_" .. v, prefix = "bfw_doc_memory_",
        name = "Память павших", description = "Павшие ветераны не забыты: +" .. v .. "% к урону.",
        T.effect { apply_to = "attack", increase_damage = v .. "%" } }
    end
  end
  return list
end

local function apply_army(u)
  if u.side ~= 1 or not player_side(1) then return end
  local have = {}
  local mods0 = wml.get_child(u.__cfg, "modifications")
  if mods0 then for ob in wml.child_range(mods0, "object") do if ob.id then have[ob.id] = true end end end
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

local function reserves()
  local side = wesnoth.sides[1]
  local leader = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
  if not leader then return end
  local best, cost = nil, 1e9
  local pool = {}
  for _, t in ipairs(side.recruit) do pool[#pool + 1] = t end
  for _, t in ipairs(leader.extra_recruit or {}) do pool[#pool + 1] = t end
  for _, t in ipairs(pool) do
    local ut = wesnoth.unit_types[t]
    if ut and ut.cost < cost then best, cost = t, ut.cost end
  end
  if not best then
    wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", caption = "Резервы короны", message = "В этом бою призывать некого." }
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
  sfx("fanfare-short.wav")
  return true
end

local function prayer()
  local leader = wesnoth.units.find_on_map { side = 1, canrecruit = true }[1]
  if leader then
    wesnoth.wml_actions.animate_unit { flag = "healing", T.filter { id = leader.id } }
    leader.attacks_left = 0
  end
  sfx("magic-holy-2.ogg")
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if not u.status.unhealable then u.hitpoints = math.min(u.max_hitpoints, u.hitpoints + 8) end
    u.status.poisoned = false
  end
  return true
end

function bfw.council()
  if not player_side(1) or wesnoth.current.side ~= 1 then undoable() return end
  local bought = false
  while true do
    local glory = wml.variables.bfw_glory or 0
    local opts, acts = {}, {}
    for _, n in ipairs(NODES) do
      if node_open(n) then
        local ok = glory >= n.cost
        opts[#opts + 1] = { label = (ok and "" or "✗ ") .. n.branch .. ": " .. n.name .. " · " .. n.cost }
        acts[#acts + 1] = { kind = "buy", node = n, ok = ok, text = n.text }
      end
    end
    local used = wml.variables.bfw_council_used_scn == wesnoth.scenario.id and (wml.variables.bfw_council_used or "") or ""
    if has_node("reserves") and not used:find("reserves", 1, true) then
      opts[#opts + 1] = { label = "Приказ: резервы короны" }
      acts[#acts + 1] = { kind = "reserves", text = "Раз за бой: два верных бойца встают рядом с лидером. После боя они уходят." }
    end
    if has_node("banner") and not used:find("banner", 1, true) then
      opts[#opts + 1] = { label = "Приказ: поднять знамя" }
      acts[#acts + 1] = { kind = "banner", text = "Раз за бой: бойцы рядом с лидером (до 2 клеток) бьют на 15% сильнее до вашего следующего хода." }
    end
    if not used:find("medal", 1, true) then
      opts[#opts + 1] = { label = "Наградить орденом · 5" }
      acts[#acts + 1] = { kind = "medal" }
    end
    if has_node("miracle") and not used:find("miracle", 1, true) then
      opts[#opts + 1] = { label = "Приказ: молитва" }
      acts[#acts + 1] = { kind = "miracle", text = "Раз за бой: все ваши бойцы восстанавливают 8 здоровья и излечиваются от яда. Лидер теряет атаку в этот ход." }
    end
    opts[#opts + 1] = { label = "Закрыть" }
    local owned = {}
    for _, n in ipairs(NODES) do if has_node(n.id) then owned[#owned + 1] = n.name end end
    local msg = "Слава армии: " .. glory .. " (всего заработано: " .. (wml.variables.bfw_glory_total or 0) .. ")\n"
      .. "Доктрины: " .. (#owned > 0 and table.concat(owned, ", ") or "пока нет") .. "\n\n"
      .. "Каждая ветвь открывается по порядку: сначала первая доктрина, потом вторая и третья."
    local i = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = "Военный совет", message = msg }, opts)
    local a = acts[i]
    if not a then
      if not bought then undoable() end
      return
    end
    local go = true
    if a.text then
      local yes = a.kind == "buy" and ("Принять за " .. a.node.cost .. " славы") or "Отдать приказ"
      local cap = a.kind == "buy" and a.node.name or opts[i].label
      if a.kind == "buy" and not a.ok then
        gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = cap,
          message = a.text .. "\n\n<i>Пока не хватает славы (есть " .. glory .. ").</i>" }, { "Назад" })
        go = false
      else
        go = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = cap, message = a.text }, { yes, "Назад" }) == 1
      end
    end
    if not go then
      -- back to the council list
    elseif a.kind == "buy" then
      if not a.ok then
        wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", caption = a.node.name, message = "Пока не хватает славы." }
      else
        bought = true
        wml.variables.bfw_glory = glory - a.node.cost
        wml.variables.bfw_council = (wml.variables.bfw_council or ",") .. a.node.id .. ","
        bfw.apply_army_all()
        sfx("fanfare-short.wav")
        bfw.chron("Военный совет принимает доктрину «" .. a.node.name .. "».")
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
  if false then
    local cands = {}
    for _, u in ipairs(wesnoth.units.find_on_map { level = 1, T.filter_side { T.enemy_of { side = 1 } } }) do
      local sd = wesnoth.sides[u.side]
      local recruitable = false
      for _, t in ipairs(sd.recruit) do if t == u.type then recruitable = true end end
      local vars = wml.get_child(u.__cfg, "variables")
      if recruitable and not u.canrecruit and not (u.role and u.role ~= "") and u.id:match("%-%d+$") and sd.controller == "ai"
          and not u.status.petrified and not u.status.unhealable and not u.status.invulnerable and not u.status.guardian
          and not (vars and next(vars) ~= nil)
          and u:matches { T.filter_vision { side = 1, visible = true } } then
        cands[#cands + 1] = u
      end
    end
    if #cands > 0 then
      local u = cands[roll_hash(wesnoth.scenario.id .. ":defect") % #cands + 1]
      u.side = 1
      u.moves = 0
      u.attacks_left = 0
      u.variables.bfw_temp = true
      if not u:matches { trait = "loyal" } then
        wesnoth.units.add_modification(u, "trait", { id = "loyal", name = "верный", female_name = "верная",
          description = "Перебежчик: не требует содержания и уйдёт после боя.", T.effect { apply_to = "loyal" } })
      end
      apply_army(u)
      apply_fate(u)
      u.moves = 0
      flash(u)
      label(u, "перебежчик", "#80ff80")
      bfw.chron(bfw_uname(u) .. " перебегает на нашу сторону.")
    end
  end
end

-- ===================================================================
-- Personalities: small quirks and battle remarks (floating text)
-- ===================================================================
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
      T.chance_to_hit { id = "bfw_p_night", name = "ночные приметы", description = "+10% к попаданию ночью.", add = 10, cumulative = true,
        T.filter_self { T.filter_location { time_of_day = "chaotic" } } },
      T.chance_to_hit { id = "bfw_p_day", name = "дневные приметы", description = "−10% к попаданию днём.", sub = 10, cumulative = true,
        T.filter_self { T.filter_location { time_of_day = "lawful" } } } } } },
    kill = { "Луна на нашей стороне.", "Я же говорил — к удаче!" },
    grief = { "Вороны предупреждали...", "Дурной знак. Очень дурной." },
    levelup = { "Звёзды благоволят мне!" } },
  { id = "cheerful", name = "весельчак", fname = "весельчак",
    description = "Подбадривает товарищей: соседние союзники восстанавливают 2 здоровья в начале хода, и яд на них не действует, пока он рядом.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.heals { id = "bfw_p_cheer", name = "ободрение",
      female_name = "ободрение", description = "Соседние союзники восстанавливают 2 здоровья в начале хода.",
      value = 2, max_value = 2, affect_allies = true, affect_self = false, T.affect_adjacent {} } } } },
    kill = { "Ха! Даже не вспотел!", "Вот это потеха!" },
    grief = { "Не время шутить... Прощай, друг." },
    levelup = { "Праздник! Я угощаю!" } },
}
local PERS_BY_ID = {}
for _, p in ipairs(PERS) do PERS_BY_ID[p.id] = p end

local function say(u, list, force)
  if not list or #list == 0 or not u.x or u.x < 1 then return end
  local key = wesnoth.scenario.id .. ":" .. wesnoth.current.turn
  if u.variables.bfw_said == key and not force then return end
  u.variables.bfw_said = key
  local line = list[roll_hash(u.id .. ":" .. wesnoth.current.turn .. ":" .. #list) % #list + 1]
  wesnoth.interface.float_label(u.x, u.y, "<span color='#ffffff'><i>«" .. line .. "»</i></span>")
end

function bfw.pers_assign(u)
  if u.side ~= 1 or not player_side(1) or u.canrecruit or (u.role and u.role ~= "") then return end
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
  hint_once("bfw_hint_pers", "У некоторых бойцов есть характер — он виден среди черт бойца и иногда проявляется в бою.")
end

function bfw.pers_kill(k)
  local p = PERS_BY_ID[k.variables.bfw_pers or ""]
  if not p then return end
  if p.id == "boastful" then k.experience = math.min(k.max_experience - 1, k.experience + 2) end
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

-- walked distance this turn (for the Onslaught doctrine) and the scouts' fog reset
function bfw.on_moveto()
  local c = wesnoth.current.event_context
  if not (c.x1 and c.x2) then return end
  local u = wesnoth.units.get(c.x1, c.y1)
  if not u or not player_side(u.side) then undoable() return end
  local code = ""
  if not u.variables.bfw_moved then
    u.variables.bfw_moved = 1
    code = "u.variables.bfw_moved = nil "
  end
  if has_node("onslaught") then
    local d = wesnoth.map.distance_between(c.x1, c.y1, c.x2, c.y2)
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

-- ===================================================================
-- Relic awakening, heirlooms of the fallen, medals, banner,
-- enemy champions, defectors (turn 2), retribution
-- ===================================================================
local AWAKE = {
  bfw_relic_windcharm = { "Носитель проскальзывает мимо врагов и стал быстрее: +1 к передвижению.",
    { T.effect { apply_to = "new_ability", T.abilities { T.skirmisher { id = "skirmisher", name = "застрельщик", female_name = "застрельщица",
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
  bfw_relic_flame = { "+25% к урону в ближнем бою. Проклятие снято.",
    { T.effect { apply_to = "attack", range = "melee", increase_damage = "25%" } } },
  bfw_relic_hammer = { "+1 удар у атак ближнего боя, каждый удар чуть слабее (−1 к урону).",
    { T.effect { apply_to = "attack", range = "melee", increase_attacks = 1, increase_damage = -1 } } },
  bfw_relic_bow = { "Дальние атаки попадают на 10% чаще и бьют на 10% сильнее.",
    { T.effect { apply_to = "attack", range = "ranged", increase_damage = "10%",
        T.set_specials { mode = "append", T.chance_to_hit { id = "bfw_relic_aim", name = "меткость",
          description = "Эта атака попадает на 10% чаще.", add = 10, cumulative = true } } } } },
  bfw_relic_stone = { "+15% к сопротивлению режущему, колющему и крушащему урону.",
    { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -15, pierce = -15, impact = -15 } } } },
  bfw_relic_ring = { "+2 к передвижению.",
    { T.effect { apply_to = "movement", increase = 2 } } },
}

local HEIR_RACE = { human = "людей", elf = "эльфов", orc = "орков", troll = "троллей", undead = "нежити", drake = "драконидов",
  lizard = "ящеров", dwarf = "гномов", goblin = "гоблинов", merman = "водяных", naga = "наг", wolf = "волков",
  wose = "энтов", bats = "летучих мышей", gryphon = "грифонов", monster = "чудовищ" }

-- a relic definition by id: base relic (possibly awakened) or an heirloom of a fallen veteran
function bfw.relic_def(id)
  if not id then return nil end
  local base = RELIC_BY_ID[id]
  if base then
    local a = AWAKE[id]
    if a and wml.variables["bfw_awake_" .. id] then
      return { id = id, name = base.name .. " (пробуждён)", image = base.image, description = a[1], effects = a[2], awake = true }
    end
    return base
  end
  local h = wml.variables["bfw_heir_" .. id]
  if not h then return nil end
  local eff
  if h.kind == "race" then
    eff = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_heir_" .. h.arg, name = "память",
      description = "+10% к урону против " .. (HEIR_RACE[h.arg] or h.arg) .. ".", multiply = 1.1, T.filter_opponent { race = h.arg } } } } }
  elseif h.kind == "scar" then
    local res = {}
    res[h.arg] = -10
    eff = { T.effect { apply_to = "resistance", replace = false, T.resistance(res) } }
  else
    eff = { T.effect { apply_to = "hitpoints", increase_total = 6, increase = 6 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } } }
  end
  return { id = id, name = h.name, image = "items/sword.png", description = h.description, effects = eff }
end

local function relic_kill(k)
  local id = k.variables.bfw_relic
  if not id or not AWAKE[id] or wml.variables["bfw_awake_" .. id] then return end
  local key = "bfw_rk_" .. id
  local n = (k.variables[key] or 0) + 1
  k.variables[key] = n
  if n < 8 then return end
  wml.variables["bfw_awake_" .. id] = true
  local full = k.moves == k.max_moves
  wesnoth.units.remove_modifications(k, { id = id })
  local r = bfw.relic_def(id)
  wesnoth.units.add_modification(k, "object", relic_object(r))
  if full then k.moves = k.max_moves end
  flash(k)
  sfx("bfw/relic.ogg")
  label(k, "реликвия пробудилась!", "#80c0ff")
  bfw.chron("Реликвия «" .. RELIC_BY_ID[id].name .. "» пробуждается в руках бойца по имени " .. bfw_uname(k) .. ".")
end

function bfw.kill_extras(k, dead)
  relic_kill(k)
  if dead.variables.bfw_champion then
    bfw.glory(2)
    sfx("bfw/vengeance.ogg")
    label(k, "чемпион повержен!", "#ffd700")
    bfw.chron(bfw_uname(k) .. " сражает вражеского чемпиона.")
    if roll_hash(wesnoth.scenario.id .. ":champ:" .. k.id) % 100 < 35 then give_trophy(k) end
  end
  if has_node("retribution") and player_side(k.side) and wesnoth.current.side == k.side and k.variables.bfw_retrib ~= wesnoth.scenario.id then
    k.variables.bfw_retrib = wesnoth.scenario.id
    k.attacks_left = k.attacks_left + 1
    label(k, "удар возмездия", "#ff9040")
  end
end

-- heirlooms: a fallen veteran leaves a named keepsake to a neighbour
local function heirloom(dead, had_bond)
  if not player_side(dead.side) or dead.side ~= 1 or dead.variables.bfw_temp then return end
  if not (dead.level >= 3 or (dead.level >= 2 and ((dead.variables.bfw_titles or 0) > 0 or had_bond))) then return end
  local n = wml.variables.bfw_heir_count or 0
  if n >= 3 then return end
  local heir
  for _, a in ipairs(wesnoth.units.find_on_map { side = 1, T.filter_adjacent { x = dead.x, y = dead.y } }) do
    if a.id ~= dead.id and not a.variables.bfw_has_relic and not a.variables.bfw_temp then heir = a break end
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
    desc = "Память о бойце по имени " .. esc(nm) .. ": +10% к урону против " .. (HEIR_RACE[arg] or arg) .. "."
  elseif dead.variables.bfw_scar then
    kind, arg = "scar", dead.variables.bfw_scar
    desc = "Память о бойце по имени " .. esc(nm) .. ": +10% к сопротивлению тому, что едва не убило его когда-то."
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
  if not leader then return false end
  local n = 0
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1, T.filter_location { x = leader.x, y = leader.y, radius = 2 } }) do
    wesnoth.units.add_modification(u, "object", { id = "bfw_banner", duration = "turn", silent = true, take_only_once = false,
      T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_banner", name = "знамя",
        description = "+15% к урону до следующего хода армии.", multiply = 1.15 } } } })
    label(u, "знамя!", "#ffd080")
    n = n + 1
  end
  sfx("fanfare-short.wav")
  bfw.chron("Лидер поднимает знамя.")
  return n > 0
end

local MEDALS = {
  { id = "bfw_medal_valor", name = "Орден доблести", text = "+10% к урону (не складывается с другими бонусами доблести).",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.damage { id = "bfw_honor", name = "доблесть", description = "+10% к урону. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.1 } } } } },
  { id = "bfw_medal_iron", name = "Железный орден", text = "+6 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = 6, increase = 6 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } } } },
  { id = "bfw_medal_wind", name = "Орден ветра", text = "+1 к передвижению.",
    effects = { T.effect { apply_to = "movement", increase = 1 } } },
  { id = "bfw_medal_eye", name = "Орден зоркого глаза", text = "Все атаки попадают на 10% чаще.",
    effects = { T.effect { apply_to = "attack", T.set_specials { mode = "append", T.chance_to_hit { id = "bfw_medal_eye",
      name = "зоркость", description = "Эта атака попадает на 10% чаще.", add = 10, cumulative = true } } } } },
}

function bfw.medal()
  local glory = wml.variables.bfw_glory or 0
  if glory < 5 then
    wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", caption = "Орден", message = "Пока не хватает славы." }
    return false
  end
  local cands = {}
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do
    if not u.variables.bfw_medal and not u.variables.bfw_temp then cands[#cands + 1] = u end
  end
  table.sort(cands, function(a, b) return a.level * 1000 + a.experience > b.level * 1000 + b.experience end)
  while #cands > 10 do table.remove(cands) end
  if #cands == 0 then
    wesnoth.wml_actions.message { speaker = "narrator", image = "wesnoth-icon.png", caption = "Орден", message = "Все бойцы на поле уже награждены." }
    return false
  end
  local opts = {}
  for _, u in ipairs(cands) do
    opts[#opts + 1] = { image = u.__cfg.image or "", label = esc(uname(u)) .. ", ур. " .. u.level }
  end
  opts[#opts + 1] = { label = "Отмена" }
  local i = gui.get_user_choice({ speaker = "narrator", image = "wesnoth-icon.png", caption = "Орден", message = "Кого наградить?" }, opts)
  local u = cands[i]
  if not u then return false end
  local h = roll_hash(wesnoth.scenario.id .. ":medal:" .. u.id)
  local a = MEDALS[h % #MEDALS + 1]
  local b = MEDALS[(h // 7 + 1) % #MEDALS + 1]
  if a == b then b = MEDALS[(h % #MEDALS + 1) % #MEDALS + 1] end
  local j = gui.get_user_choice({ speaker = "narrator", image = "wesnoth-icon.png", caption = "Орден",
    message = "Какой орден вручить?\n\n<b>" .. a.name .. "</b>: " .. a.text .. "\n<b>" .. b.name .. "</b>: " .. b.text },
    { { label = a.name }, { label = b.name }, { label = "Отмена" } })
  local m = (j == 1 and a) or (j == 2 and b) or nil
  if not m then return false end
  local cfg = { id = m.id, name = m.name, description = m.text, duration = "forever", take_only_once = false }
  for _, e in ipairs(m.effects) do cfg[#cfg + 1] = e end
  cfg[#cfg + 1] = overlay("misc/bfw/ov/" .. m.id:gsub("^bfw_", "") .. ".png")
  local full = u.moves == u.max_moves
  wesnoth.units.add_modification(u, "object", cfg)
  if full then u.moves = u.max_moves end
  u.variables.bfw_medal = m.id
  bfw.mark_gear(u)
  wml.variables.bfw_glory = glory - 5
  flash(u)
  sfx("bfw/laurels.ogg")
  bfw.chron(bfw_uname(u) .. " награждён: «" .. m.name .. "».")
  return true
end

-- enemy champions and defectors appear once the enemy has recruited (side 1, turn 2)
local CHAMPS = {
  { id = "banner", name = "знаменосец", text = "Чемпион-знаменосец: соседние союзники бьют на 10% сильнее.",
    effects = { T.effect { apply_to = "new_ability", T.abilities { T.damage { id = "bfw_ch_banner", name = "знамя врага",
      female_name = "знамя врага", description = "Соседние союзники наносят на 10% больше урона.", multiply = 1.1,
      affect_self = false, affect_allies = true, T.affect_adjacent {} } } } } },
  { id = "berserk", name = "берсерк", text = "Чемпион-берсерк: +1 удар в ближнем бою, но −10% к сопротивлениям.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_attacks = 1 },
      T.effect { apply_to = "resistance", replace = false, T.resistance { blade = 10, pierce = 10, impact = 10, fire = 10, cold = 10, arcane = 10 } } } },
  { id = "veteran", name = "ветеран", text = "Чемпион-ветеран: +25% к здоровью и +1 к урону.",
    effects = { T.effect { apply_to = "hitpoints", increase_total = "25%", heal_full = true },
      T.effect { apply_to = "attack", increase_damage = 1 } } },
  { id = "ironhide", name = "толстокожий", text = "Чемпион-толстокожий: +15% к сопротивлениям.",
    effects = { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -15, pierce = -15, impact = -15, fire = -15, cold = -15, arcane = -15 } } } },
}

local function pick_champion()
  if wml.variables.bfw_champ_scn == wesnoth.scenario.id then return end
  wml.variables.bfw_champ_scn = wesnoth.scenario.id
  if roll_hash(wesnoth.scenario.id .. ":champion") % 100 >= 30 then return end
  local cands = {}
  for _, u in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } }) do
    local sd = wesnoth.sides[u.side]
    local recruitable = false
    for _, t in ipairs(sd.recruit) do if t == u.type then recruitable = true end end
    if recruitable and not u.status.guardian and sd.controller == "ai" and not u.canrecruit and u.level >= 1 and not (u.role and u.role ~= "")
        and u.id:match("%-%d+$") and #u.attacks > 0 and not u.variables.bfw_nemesis and u.race ~= "mechanical" then
      cands[#cands + 1] = u
    end
  end
  if #cands == 0 then return end
  table.sort(cands, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.id < b.id end)
  local top = cands[1].level
  local best = {}
  for _, u in ipairs(cands) do if u.level == top then best[#best + 1] = u end end
  cands = best
  local h = roll_hash(wesnoth.scenario.id .. ":champ")
  local u = cands[h % #cands + 1]
  local c = CHAMPS[(h // 13) % #CHAMPS + 1]
  local cfg = { id = "bfw_champion", name = "Чемпион: " .. c.name, description = c.text, duration = "forever", take_only_once = false,
    T.effect { apply_to = "overlay", add = "misc/bfw/ov/champion.png" } }
  for _, e in ipairs(c.effects) do cfg[#cfg + 1] = e end
  wesnoth.units.add_modification(u, "object", cfg)
  u.variables.bfw_champion = c.id
  label(u, "чемпион: " .. c.name, "#ff8040")
  bfw.chron("У врага появился чемпион (" .. c.name .. ").")
  hint_once("bfw_hint_champion", "Иногда во вражеском войске появляется чемпион — особый боец со своей сильной стороной. За победу над ним армия получает славу.")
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
  if wesnoth.current.side == 1 and wesnoth.current.turn == 2 and player_side(1) and not no_battle() then
    pick_champion()
    defectors()
  end
end

local _ct1 = bfw.council_turn1
function bfw.council_turn1()
  _ct1()
  if no_battle() or not player_side(1) then return end
  if has_node("falsecamp") then
    for _, sd in ipairs(wesnoth.sides) do
      if sd.controller == "ai" and wesnoth.sides.is_enemy(1, sd.side) and sd.gold > 0 then
        sd.gold = math.floor(sd.gold * 0.7)
      end
    end
  end
end

-- one "headquarters" menu entry for the war council and the chronicle
function bfw.hq()
  local i = gui.get_user_choice({ speaker = "narrator", image = "misc/flag-red.png", caption = "Штаб",
    message = "Слава армии: " .. (wml.variables.bfw_glory or 0) },
    { { image = "misc/flag-red.png~SCALE_INTO(40,40)", label = "Военный совет" },
      { image = "items/book3.png~SCALE_INTO(40,40)", label = "Летопись отряда" },
      { label = "Закрыть" } })
  if i == 1 then
    bfw.council()
  elseif i == 2 then
    bfw.show_chronicle()
    undoable()
  else
    undoable()
  end
end

-- ===================================================================
-- "Снаряжение и награды": what a fighter carries and has earned
-- ===================================================================
local GEAR_PREFIX = { "bfw_relic_", "bfw_heir", "bfw_trophy_", "bfw_medal_", "bfw_champion" }
local function gear_object(id)
  for _, p in ipairs(GEAR_PREFIX) do if id:sub(1, #p) == p then return true end end
  return false
end

function bfw.mark_gear(u, deep)
  if not u or not u.valid then return end
  local v = u.variables
  local has = v.bfw_relic or v.bfw_trophy or v.bfw_medal or v.bfw_vet or (v.bfw_titles or 0) > 0
    or v.bfw_scar or v.bfw_bond or v.bfw_pers
  if not has and deep then
    local mods = wml.get_child(u.__cfg, "modifications")
    if mods then
      for o in wml.child_range(mods, "object") do if o.id and gear_object(o.id) then has = true break end end
    end
  end
  v.bfw_gear = has and true or nil
end

local function gear_icon(id)
  if not id then return nil end
  if id:sub(1, 8) == "bfw_heir" then return "misc/bfw/icons/heirloom.png" end
  if id:sub(1, 10) == "bfw_title_" then return "misc/bfw/icons/title.png" end
  for _, p in ipairs({ "bfw_relic_", "bfw_trophy_", "bfw_medal_" }) do
    if id:sub(1, #p) == p then return "misc/bfw/icons/" .. id:gsub("^bfw_", "") .. ".png" end
  end
  return nil
end

function bfw.gear()
  undoable()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if not u then return end
  local items = {}
  local mods = wml.get_child(u.__cfg, "modifications")
  if mods then
    for t in wml.child_range(mods, "trait") do
      if t.id and t.id:sub(1, 4) == "bfw_" and t.name then
        items[#items + 1] = { icon = gear_icon(t.id) or "icons/amla-default.png", name = tostring(t.name), text = tostring(t.description or "") }
      end
    end
    for o in wml.child_range(mods, "object") do
      if o.id and gear_object(o.id) and o.name then
        local ic = gear_icon(o.id)
        if ic and o.id:sub(1, 10) == "bfw_relic_" and u.variables.bfw_relic == o.id and wml.variables["bfw_awake_" .. o.id] then
          ic = ic .. "~BLIT(misc/bfw/icons/awakened.png~SCALE(18,18),22,0)"
        end
        items[#items + 1] = { icon = ic or "icons/amla-default.png", name = tostring(o.name), text = tostring(o.description or "") }
      end
    end
  end
  local v = u.variables
  if v.bfw_bond then
    local p = wesnoth.units.find_on_map { id = v.bfw_bond }[1] or wesnoth.units.find_on_recall { id = v.bfw_bond }[1]
    items[#items + 1] = { icon = "misc/bfw/icons/bond.png", name = "Побратим: " .. (p and uname(p) or v.bfw_bond),
      text = "Рядом с побратимом боец попадает на 10% чаще." }
  end
  if v.bfw_scar then
    items[#items + 1] = { icon = "icons/amla-default.png", name = "Шрам", text = "Боец едва пережил страшный удар и стал крепче против такого урона." }
  end
  local head = uname(u) .. (v.bfw_kills and v.bfw_kills > 0 and (" · побед: " .. v.bfw_kills) or "")
  if #items == 0 then
    wesnoth.wml_actions.message { speaker = "narrator", image = u.__cfg.image or "wesnoth-icon.png", caption = head, message = "Пока ничего примечательного." }
    return
  end
  while true do
    local opts = {}
    for _, it in ipairs(items) do opts[#opts + 1] = { image = it.icon, label = esc(it.name) } end
    opts[#opts + 1] = { label = "Закрыть" }
    local i = gui.get_user_choice({ speaker = "narrator", image = u.__cfg.image or "wesnoth-icon.png", caption = head,
      message = "Нажмите на вещь, чтобы прочитать, что она даёт." }, opts)
    local it = items[i]
    if not it then return end
    wesnoth.wml_actions.message { speaker = "narrator", image = it.icon, caption = esc(it.name), message = esc(it.text) }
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
  for _, u in ipairs(wesnoth.units.find_on_map { side = 1 }) do bfw.mark_gear(u, true) end
  for _, u in ipairs(wesnoth.units.find_on_recall { side = 1 }) do bfw.mark_gear(u, true) end
end

local _up2 = bfw.on_unit_placed
function bfw.on_unit_placed()
  _up2()
  local c = wesnoth.current.event_context
  local u = c.x1 and wesnoth.units.get(c.x1, c.y1)
  if u and u.side == 1 then bfw.mark_gear(u) end
end
