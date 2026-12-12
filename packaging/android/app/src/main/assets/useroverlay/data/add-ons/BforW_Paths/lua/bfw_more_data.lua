-- BforW «Больше всего» (content round C1): data only — relics II, trophies II, medals II, road events III,
-- backgrounds II, gifts II, chronicle variants. DRAFT (Phase A, /tmp/content). Design: /tmp/content/DESIGN.md.
--
-- Load order (Phase B): the preload list in gen.py gets "bfw_more_data.lua" right BEFORE "bfw.lua" (like bfw_xlink.lua):
-- bfw.lua / bfw_depth.lua merge these tables into their own at definition time, so the existing code paths
-- (relic_pool, give_relic, relic_def, trophy_cfg, MEDALS, DECISIONS, BG/BG_POOL, GIFTS) see one list.
-- Apply functions of road events run much later (prestart): they reach bfw.lua's helpers through bfw._road
-- (exported by bfw.lua in Phase B), never through upvalues.
--
-- Ids are written into saves (wml.variables.bfw_relics_taken, u.variables.bfw_relic / bfw_trophy / bfw_medal /
-- bfw_bg / bfw_gift, bfw_dec_used): never rename one after release.
-- Text rules: glossary terms as in bfw.lua («сопротивление режущему, колющему и крушащему урону», «зона контроля»,
-- «попадает на 10% чаще (только пока шанс попасть ниже 80%)», «враги не видят его, пока не подойдут вплотную»).
local T = wml.tag
local AIMN = "Не складывается с другой меткостью."
-- Match the unit WML filters. Bare C* and K* exclude even decorative overlays.
local FORT_OR_VILLAGE = "C*,K*,C*^Kov,C*^Cov,C*^Edt,C*^Edb,C*^Es,C*^Esa,C*^Eb,C*^Ebn,C*^Ecf,C*^Efm,C*^Em,C*^Emf,K*^Kov,K*^Cov,K*^Edt,K*^Edb,K*^Es,K*^Esa,K*^Eb,K*^Ebn,K*^Ecf,K*^Efm,K*^Em,K*^Emf,*^V*"
local FOREST = "*^F*,*^Qhhf,*^Qhuf"
local WATER_SWAMP = "Ww*^*,Wo*^*,Wwr*^*,S*^*"
local SAND = "D*^*,Hd*^*"
local CAVE = "U*^*,Q*^*"
local MOUNTAIN = "M*^*"
local function sp(tag, cfg, range)   -- append a weapon special to every attack (or to one range)
  return T.effect { apply_to = "attack", range = range, T.set_specials { mode = "append", T[tag](cfg) } }
end
local function ab(tag, cfg) return T.effect { apply_to = "new_ability", T.abilities { T[tag](cfg) } } end
local function res(t) return T.effect { apply_to = "resistance", replace = false, T.resistance(t) } end
local function hp(n) return T.effect { apply_to = "hitpoints", increase_total = n, increase = n > 0 and n or nil } end

BFW_MORE = {}

-- ===================================================================================================================
-- RELICS II (24): 8 themes × 3 (2 common + 1 rare). theme = the village where it can turn up (see THEME_OF below);
-- tier 1 = common (weight 3), 2 = rare (weight 1). g = grammatical gender for «(пробуждён/а/о)».
-- wake = awakening condition: c = counter (u.variables, counted from the moment the carrier got the relic: baseline
-- u.variables.bfw_rwb), n = need; c == "kills" is the old path (bfw_rk_<id>), "victories" is u.variables.bfw_rv.
-- The condition is shown in the relic's description («Пробуждение: …»); what the awakened relic does stays a surprise.
-- lua = id of a small Lua hook (bfw.lua Phase B): "skullcup" (heal on kill), "coin" (gold per victory),
-- "wolftooth" (pursuit on any attack). image = core picture until Codex delivers misc/bfw/icons/<icon>.png.
-- ===================================================================================================================
BFW_MORE.relics = {
  -- ---------------------------------------------------------------- forest (elven villages, villages in forest)
  { id = "bfw_relic_acorn", name = "Желудь древня", g = "m", theme = "forest", tier = 1, icon = "relic_acorn", image = "items/flower2.png",
    lore = "Желудь с дуба, под которым, говорят, спал древень. Он тёплый, как живой, и в лесу будто чуть слышно дышит.",
    wake = { c = "bfw_hb_lowhp", n = 1, text = "однажды выжить, когда здоровья остаётся не больше четверти" },
    description = "В лесу носитель восстанавливает 4 здоровья в начале хода. Но дерево боится огня: −10% к сопротивлению огню.",
    effects = { ab("regenerate", { id = "bfw_relic_acorn", name = "сок древня", female_name = "сок древня", value = 4, affect_self = true,
        description = "В лесу боец восстанавливает 4 здоровья в начале хода.", T.filter { T.filter_location { terrain = FOREST } } }),
      res { fire = 10 } },
    awake = { "В лесу носитель восстанавливает 8 здоровья в начале хода и излечивается от яда.",
      { ab("regenerate", { id = "bfw_relic_acorn", name = "сок древня", female_name = "сок древня", value = 8, poison = "cured", affect_self = true,
          description = "В лесу боец восстанавливает 8 здоровья в начале хода и излечивается от яда.", T.filter { T.filter_location { terrain = FOREST } } }) } } },
  { id = "bfw_relic_leafcloak", name = "Плащ из живых листьев", g = "m", theme = "forest", tier = 1, icon = "relic_leafcloak", image = "items/cloak-green.png",
    lore = "Листья на нём не вянут уже сотню лет. Эльфы говорят, что плащ сам выбирает, кого укрыть.",
    wake = { c = "bfw_hb_evade", n = 3, text = "трижды выйти из-под удара невредимым" },
    description = "В лесу носитель защищается на 10% лучше (не выше 70%). Но листья вспыхивают от искры: −10% к сопротивлению огню.",
    effects = { ab("defense", { id = "bfw_relic_leafcloak", name = "живая листва", female_name = "живая листва", add = 10, max_value = 70, affect_self = true,
        description = "В лесу боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
        T.filter { T.filter_location { terrain = FOREST } } }), res { fire = 10 } },
    awake = { "В лесу и на холмах носитель защищается на 10% лучше (не выше 70%).",
      { ab("defense", { id = "bfw_relic_leafcloak", name = "живая листва", female_name = "живая листва", add = 10, max_value = 70, affect_self = true,
          description = "В лесу и на холмах боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
          T.filter { T.filter_location { terrain = FOREST .. ",H*^*" } } }) } } },
  { id = "bfw_relic_elfhorn", name = "Рог лесного короля", g = "m", theme = "forest", tier = 2, icon = "relic_elfhorn", image = "items/ornate2.png",
    lore = "Последний раз в этот рог трубили, когда эльфы и люди вместе стояли против орды. Звук его помнят деревья.",
    wake = { c = "kills", n = 8, text = "сразить 8 врагов" },
    description = "В лесу дальние атаки соседних союзников попадают на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN .. " Рог тяжёл: −4 к здоровью.",
    effects = { ab("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_relic_elfhorn", name = "рог короля", female_name = "рог короля",
        description = "Соседние союзники, стоящие в лесу, попадают дальними атаками на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN,
        add = 10, cumulative = false, affect_self = false, affect_allies = true, T.filter_base_value { less_than = 80 },
        T.affect_adjacent { T.filter { T.filter_location { terrain = FOREST } } }, T.filter_student { T.filter_weapon { range = "ranged" } } }),
      hp(-4) },
    awake = { "Дальние атаки соседних союзников попадают на 10% чаще где угодно (только пока шанс попасть ниже 80%). " .. AIMN,
      { ab("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_relic_elfhorn", name = "рог короля", female_name = "рог короля",
          description = "Соседние союзники попадают дальними атаками на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN,
          add = 10, cumulative = false, affect_self = false, affect_allies = true, T.filter_base_value { less_than = 80 },
          T.affect_adjacent {}, T.filter_student { T.filter_weapon { range = "ranged" } } }) } } },

  -- ---------------------------------------------------------------- mountains and caves (dwarven / cave / hill-stone villages)
  { id = "bfw_relic_minerlamp", name = "Лампа рудокопа", g = "f", theme = "mountain", tier = 1, icon = "relic_minerlamp", image = "items/brazier.png",
    lore = "Гномья лампа с вечным фитилём. Её хозяин ушёл в забой и не вернулся, а лампа так и не погасла.",
    wake = { c = "bfw_hb_nightk", n = 4, text = "сразить 4 врагов в темноте (ночью или под землёй)" },
    description = "Под землёй носитель попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN .. " Лампа хрупкая: −4 к здоровью.",
    effects = { sp("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_relic_minerlamp", name = "свет лампы",
        description = "Под землёй эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN, add = 10,
        T.filter_base_value { less_than = 80 }, T.filter_self { T.filter_location { terrain = CAVE } } }), hp(-4) },
    awake = { "Под землёй и в горах носитель попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN,
      { sp("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_relic_minerlamp", name = "свет лампы",
          description = "Под землёй и в горах эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN, add = 10,
          T.filter_base_value { less_than = 80 }, T.filter_self { T.filter_location { terrain = CAVE .. "," .. MOUNTAIN } } }) } } },
  { id = "bfw_relic_climbbelt", name = "Пояс скалолаза", g = "m", theme = "mountain", tier = 1, icon = "relic_climbbelt", image = "items/leather-pack.png",
    lore = "Пояс с крючьями и обрывком верёвки. Чьей-то рукой на пряжке выцарапано: «Вверх — не вниз».",
    wake = { c = "bfw_hb_hold", n = 3, text = "трижды выстоять в обороне в деревне или замке" },
    description = "В горах носитель тратит на клетку не больше 2 очков движения. Но снаряжение тянет вниз: −4 к здоровью.",
    effects = { T.effect { apply_to = "movement_costs", replace = true, T.movement_costs { mountains = 2 } }, hp(-4) },
    awake = { "В горах носитель тратит на клетку не больше 2 очков движения и защищается там на 10% лучше (не выше 70%).",
      { T.effect { apply_to = "movement_costs", replace = true, T.movement_costs { mountains = 2 } },
        ab("defense", { id = "bfw_relic_climbbelt", name = "горный шаг", female_name = "горный шаг", add = 10, max_value = 70, affect_self = true,
          description = "В горах боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
          T.filter { T.filter_location { terrain = MOUNTAIN } } }) } } },
  { id = "bfw_relic_runeshard", name = "Осколок рунного камня", g = "m", theme = "mountain", tier = 2, icon = "relic_runeshard", image = "items/stone-tablet.png",
    lore = "Обломок плиты с половиной руны. Вторую половину, говорят, гномы до сих пор ищут — и не скажут зачем.",
    wake = { c = "bfw_hb_mages", n = 2, text = "сразить двух чародеев (врагов с магической атакой)" },
    description = "+15% к сопротивлению огню, холоду и мистическому урону. Но камень тянет силы из тела: −5% к сопротивлению режущему, колющему и крушащему урону.",
    effects = { res { fire = -15, cold = -15, arcane = -15 }, res { blade = 5, pierce = 5, impact = 5 } },
    awake = { "+20% к сопротивлению огню, холоду и мистическому урону.", { res { fire = -20, cold = -20, arcane = -20 } } } },

  -- ---------------------------------------------------------------- water and swamp (merfolk / swamp villages, villages in water)
  { id = "bfw_relic_conch", name = "Раковина прилива", g = "f", theme = "water", tier = 1, icon = "relic_conch", image = "items/ornate1.png",
    lore = "Если поднести её к уху, слышно не море, а чей-то голос. Каждый раз он говорит одно слово — и каждый раз другое.",
    wake = { c = "bfw_hb_drown", n = 2, text = "сразить двух врагов, стоящих в воде или на болоте" },
    description = "В воде и на болоте носитель защищается на 10% лучше (не выше 70%). Но вдали от воды раковина тяжелеет: −4 к здоровью.",
    effects = { ab("defense", { id = "bfw_relic_conch", name = "голос прилива", female_name = "голос прилива", add = 10, max_value = 70, affect_self = true,
        description = "В воде и на болоте боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
        T.filter { T.filter_location { terrain = WATER_SWAMP } } }), hp(-4) },
    awake = { "В воде и на болоте носитель защищается на 15% лучше (не выше 70%).",
      { ab("defense", { id = "bfw_relic_conch", name = "голос прилива", female_name = "голос прилива", add = 15, max_value = 70, affect_self = true,
          description = "В воде и на болоте боец защищается на 15% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
          T.filter { T.filter_location { terrain = WATER_SWAMP } } }) } } },
  { id = "bfw_relic_eelbelt", name = "Угриный пояс", g = "m", theme = "water", tier = 1, icon = "relic_eelbelt", image = "items/leather-pack.png",
    lore = "Пояс из кожи болотного угря. Скользкий даже сухим — удержать того, кто его носит, почти невозможно.",
    wake = { c = "bfw_hb_evade", n = 3, text = "трижды выйти из-под удара невредимым" },
    description = "В воде и на болоте носитель не задерживается в зоне контроля врагов. Но кожа угря холодит: −4 к здоровью.",
    effects = { ab("skirmisher", { id = "bfw_relic_eelbelt", name = "скользкий", female_name = "скользкая", affect_self = true,
        description = "В воде и на болоте этот боец не задерживается в зоне контроля врагов.",
        T.filter { T.filter_location { terrain = WATER_SWAMP } } }), hp(-4) },
    awake = { "В воде, на болоте и в лесу носитель не задерживается в зоне контроля врагов.",
      { ab("skirmisher", { id = "bfw_relic_eelbelt", name = "скользкий", female_name = "скользкая", affect_self = true,
          description = "В воде, на болоте и в лесу этот боец не задерживается в зоне контроля врагов.",
          T.filter { T.filter_location { terrain = WATER_SWAMP .. "," .. FOREST } } }) } } },
  { id = "bfw_relic_drownbell", name = "Колокол утопленников", g = "m", theme = "water", tier = 2, icon = "relic_drownbell", image = "items/ornate1.png",
    lore = "Его сняли с колокольни затонувшей часовни. Говорят, под водой он до сих пор звонит — к тем, кто туда упадёт.",
    wake = { c = "bfw_hb_drown", n = 3, text = "сразить трёх врагов, стоящих в воде или на болоте" },
    description = "Атаки ближнего боя замедляют врага, стоящего в воде или на болоте (до конца его хода). Но колокол тяжёл: −10% к урону в ближнем бою.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = "-10%",
        T.set_specials { mode = "append", T.slow { id = "bfw_relic_drownbell", name = "звон из глубины",
          description = "Попадание замедляет врага, стоящего в воде или на болоте, до конца его хода.",
          T.filter_opponent { T.filter_location { terrain = WATER_SWAMP } } } } } },
    awake = { "Атаки ближнего боя замедляют врага, стоящего в воде или на болоте (до конца его хода), а холод глубин больше не страшен: +10% к сопротивлению холоду.",
      { sp("slow", { id = "bfw_relic_drownbell", name = "звон из глубины",
          description = "Попадание замедляет врага, стоящего в воде или на болоте, до конца его хода.",
          T.filter_opponent { T.filter_location { terrain = WATER_SWAMP } } }, "melee"), res { cold = -10 } } } },
  -- ---------------------------------------------------------------- sand (adobe / desert-tent / drake villages, villages on sand)
  { id = "bfw_relic_sunstone", name = "Солнечный камень", g = "m", theme = "sand", tier = 1, icon = "relic_sunstone", image = "items/ball-magenta.png",
    lore = "Камень, в котором застыл полуденный свет. Ночью он тускнеет и становится холодным, как лёд.",
    wake = { c = "bfw_hb_dayk", n = 4, text = "сразить 4 врагов днём" },
    description = "Днём носитель попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN .. " Но ночью камень тянет силы: −10% к урону.",
    effects = { sp("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_relic_sunstone", name = "полуденный свет",
        description = "Днём эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN, add = 10,
        T.filter_base_value { less_than = 80 }, T.filter_self { T.filter_location { time_of_day = "lawful" } } }),
      sp("damage", { id = "bfw_relic_sunstone_night", name = "ночной холод", description = "−10% к урону ночью.", multiply = 0.9,
        T.filter_self { T.filter_location { time_of_day = "chaotic" } } }) },
    awake = { "Днём носитель попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN .. " Камень греет: +10% к сопротивлению холоду.",
      { sp("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_relic_sunstone", name = "полуденный свет",
          description = "Днём эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN, add = 10,
          T.filter_base_value { less_than = 80 }, T.filter_self { T.filter_location { time_of_day = "lawful" } } }), res { cold = -10 } } } },
  { id = "bfw_relic_veil", name = "Покрывало кочевника", g = "n", theme = "sand", tier = 1, icon = "relic_veil", image = "items/cloak-green.png",
    lore = "Выгоревшее на солнце покрывало песочного цвета. В нём можно лечь на бархан — и исчезнуть.",
    wake = { c = "bfw_hb_villages", n = 3, text = "отбить у врага 3 деревни (нейтральная считается за половину)" },
    description = "На песке и дюнах враги не видят носителя, пока не подойдут вплотную. Но в покрывале жарко: −4 к здоровью.",
    effects = { ab("hides", { id = "bfw_relic_veil", name = "песчаная тень", female_name = "песчаная тень", affect_self = true,
        description = "На песке и дюнах враги не видят этого бойца, пока не подойдут вплотную.", T.filter { T.filter_location { terrain = SAND } } }),
      hp(-4) },
    awake = { "На песке, дюнах и холмах враги не видят носителя, пока не подойдут вплотную.",
      { ab("hides", { id = "bfw_relic_veil", name = "песчаная тень", female_name = "песчаная тень", affect_self = true,
          description = "На песке, дюнах и холмах враги не видят этого бойца, пока не подойдут вплотную.",
          T.filter { T.filter_location { terrain = SAND .. ",H*^*" } } }) } } },
  { id = "bfw_relic_scarab", name = "Скарабей из гробницы", g = "m", theme = "sand", tier = 2, icon = "relic_scarab", image = "items/talisman-ankh.png",
    lore = "Каменный жук из запечатанной гробницы. Чары, брошенные рядом с ним, вязнут, как в песке.",
    wake = { c = "bfw_hb_mages", n = 2, text = "сразить двух чародеев (врагов с магической атакой)" },
    description = "Магические атаки соседних врагов попадают на 10% реже (не реже чем в 20% случаев; с пепельной завесой и спорами не складывается). Но жук пьёт тепло: −10% к сопротивлению холоду.",
    effects = { ab("chance_to_hit", { id = "bfw_ashveil", unique_id = "bfw_relic_scarab", name = "жук-оберег", female_name = "жук-оберег", sub = 10, min_value = 20,
        description = "Магические атаки соседних врагов попадают на 10% реже. Не реже чем в 20% случаев. С пепельной завесой и спорами не складывается: действует самое сильное.",
        affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent {},
        T.filter_base_value { greater_than = 20 }, T.filter_student { T.filter_weapon { special_id = "magical" } } }),
      res { cold = 10 } },
    awake = { "Магические атаки соседних врагов попадают на 15% реже (не реже чем в 20% случаев; с пепельной завесой и спорами не складывается).",
      { ab("chance_to_hit", { id = "bfw_ashveil", unique_id = "bfw_relic_scarab", name = "жук-оберег", female_name = "жук-оберег", sub = 15, min_value = 20,
          description = "Магические атаки соседних врагов попадают на 15% реже. Не реже чем в 20% случаев. С пепельной завесой и спорами не складывается: действует самое сильное.",
          affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent {},
          T.filter_base_value { greater_than = 20 }, T.filter_student { T.filter_weapon { special_id = "magical" } } }) } } },

  -- ---------------------------------------------------------------- snow (snowy villages of every kind, villages on snow)
  { id = "bfw_relic_furmantle", name = "Медвежья накидка", g = "f", theme = "snow", tier = 1, icon = "relic_furmantle", image = "items/armor.png",
    lore = "Шкура белого медведя, которого, по слухам, убили голыми руками. Мех до сих пор пахнет снегом.",
    wake = { c = "kills", n = 8, text = "сразить 8 врагов" },
    description = "+20% к сопротивлению холоду. Но мех вспыхивает от искры: −10% к сопротивлению огню.",
    effects = { res { cold = -20 }, res { fire = 10 } },
    awake = { "+20% к сопротивлению холоду и +10% к сопротивлению режущему урону.", { res { cold = -20, blade = -10 } } } },
  { id = "bfw_relic_frostcharm", name = "Ледяной оберег", g = "m", theme = "snow", tier = 1, icon = "relic_frostcharm", image = "items/ball-blue.png",
    lore = "Сосулька, которая не тает. Тронь её — и пальцы занемеют до вечера.",
    wake = { c = "bfw_hb_burners", n = 2, text = "сразить двух врагов, владеющих огнём" },
    description = "Атаки ближнего боя наносят холод, если цель к нему уязвимее. Но холод сковывает руку: −10% к урону в ближнем бою.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = "-10%",
        T.set_specials { mode = "append", T.damage_type { id = "bfw_relic_frost", name = "ледяное касание", alternative_type = "cold",
          description = "Атака наносит свой урон или холод — к чему цель уязвимее." } } } },
    awake = { "Атаки ближнего боя наносят холод, если цель к нему уязвимее, а сам носитель почти не боится стужи: +10% к сопротивлению холоду.",
      { sp("damage_type", { id = "bfw_relic_frost", name = "ледяное касание", alternative_type = "cold",
          description = "Атака наносит свой урон или холод — к чему цель уязвимее." }, "melee"), res { cold = -10 } } } },
  { id = "bfw_relic_wolftooth", name = "Ожерелье волчьих зубов", g = "n", theme = "snow", tier = 2, icon = "relic_wolftooth", image = "items/necklace-bone.png",
    lore = "Двенадцать зубов, двенадцать зим. Тот, кто носит ожерелье, учится не отпускать добычу.",
    lua = "wolftooth",
    wake = { c = "bfw_hb_bigkills", n = 2, text = "сразить двух врагов уровнем выше себя" },
    description = "Сразив врага в свой ход, носитель сохраняет одно очко движения (преследование). Но волчья ярость не щадит хозяина: −4 к здоровью.",
    effects = { hp(-4) },
    awake = { "Сразив врага в свой ход, носитель сохраняет одно очко движения (преследование), а по раненым бьёт на 5% сильнее.",
      { sp("damage", { id = "bfw_relic_wolfbite", name = "волчья хватка", description = "+5% к урону против раненого врага.", multiply = 1.05,
          T.filter_opponent { formula = "hitpoints < max_hitpoints" } }) } } },
  -- ---------------------------------------------------------------- steppe (orcish villages, tent villages)
  { id = "bfw_relic_warpaint", name = "Горшочек боевой раскраски", g = "m", theme = "steppe", tier = 1, icon = "relic_warpaint", image = "items/potion-red.png",
    lore = "Глина, охра и что-то ещё — лучше не спрашивать. Орки красятся ею перед набегом, чтобы духи видели их храбрость.",
    wake = { c = "kills", n = 8, text = "сразить 8 врагов" },
    description = "В нападении носитель бьёт на 10% сильнее (не складывается с натиском, местью и похожими бонусами ярости). Но в обороне он горячится: −10% к урону при защите.",
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_relic_warpaint", name = "раскраска", active_on = "offense",
        description = "+10% к урону в нападении. Не складывается с натиском, местью и похожими бонусами ярости: действует сильнейший.", multiply = 1.1 }),
      sp("damage", { id = "bfw_relic_warpaint_def", name = "горячность", active_on = "defense", description = "−10% к урону при защите.", multiply = 0.9 }) },
    awake = { "В нападении носитель бьёт на 10% сильнее (не складывается с натиском, местью и похожими бонусами ярости). Духи довольны: +4 к здоровью.",
      { sp("damage", { id = "bfw_fury", unique_id = "bfw_relic_warpaint", name = "раскраска", active_on = "offense",
          description = "+10% к урону в нападении. Не складывается с натиском, местью и похожими бонусами ярости: действует сильнейший.", multiply = 1.1 }),
        hp(4) } } },
  { id = "bfw_relic_skullcup", name = "Чаша-череп", g = "f", theme = "steppe", tier = 1, icon = "relic_skullcup", image = "items/bones.png",
    lore = "Из неё пил вождь, пока не стал черепом сам. Говорят, чаша помнит вкус каждой победы.",
    lua = "skullcup",
    wake = { c = "bfw_hb_bigkills", n = 2, text = "сразить двух врагов уровнем выше себя" },
    description = "Сразив врага, носитель восстанавливает 6 здоровья. Но чаша отпугивает добрых духов: −10% к сопротивлению мистическому урону.",
    effects = { res { arcane = 10 } },
    awake = { "Сразив врага, носитель восстанавливает 10 здоровья.", {} } },
  { id = "bfw_relic_bunchuk", name = "Бунчук степняков", g = "m", theme = "steppe", tier = 2, icon = "relic_bunchuk", image = "items/orcish-flag.png",
    lore = "Конский хвост на древке. Под ним ходили в набег семь поколений — и ни одно не вернулось без добычи.",
    wake = { c = "bfw_hb_villages", n = 3, text = "отбить у врага 3 деревни (нейтральная считается за половину)" },
    description = "Соседние союзники, идущие в атаку, наносят на 10% больше урона (не складывается со знаменем, боевой песнью и другими такими же бонусами). Древко неудобно в бою: −8 к здоровью.",
    effects = { ab("damage", { id = "bfw_aura", unique_id = "bfw_relic_bunchuk", name = "бунчук", female_name = "бунчук", multiply = 1.1,
        description = "Соседние союзники, идущие в атаку, наносят на 10% больше урона. Не складывается со знаменем, боевой песнью и другими такими же бонусами: действует самый сильный.",
        affect_self = false, affect_allies = true, active_on = "offense", T.affect_adjacent {} }), hp(-8) },
    awake = { "Соседние союзники, идущие в атаку, наносят на 10% больше урона (не складывается со знаменем, боевой песнью и другими такими же бонусами), а сам носитель держит удар: +5% к сопротивлению режущему, колющему и крушащему урону.",
      { ab("damage", { id = "bfw_aura", unique_id = "bfw_relic_bunchuk", name = "бунчук", female_name = "бунчук", multiply = 1.1,
          description = "Соседние союзники, идущие в атаку, наносят на 10% больше урона. Не складывается со знаменем, боевой песнью и другими такими же бонусами: действует самый сильный.",
          affect_self = false, affect_allies = true, active_on = "offense", T.affect_adjacent {} }), res { blade = -5, pierce = -5, impact = -5 } } } },
  -- ---------------------------------------------------------------- grave (ruined villages of every kind)
  { id = "bfw_relic_gravecandle", name = "Могильная свеча", g = "f", theme = "grave", tier = 1, icon = "relic_gravecandle", image = "items/torch-bare.png",
    lore = "Восковая свеча из склепа. Её пламя не колышется от ветра — только когда рядом мертвец.",
    wake = { c = "bfw_race_undead", n = 4, text = "сразить 4 врагов из нежити" },
    description = "Против нежити атаки носителя наносят мистический урон, если так больнее. Но склепный холод въедается в кости: −10% к сопротивлению холоду.",
    effects = { sp("damage_type", { id = "bfw_relic_candle", name = "свет свечи", alternative_type = "arcane",
        description = "Против нежити атака наносит свой урон или мистический — к чему цель уязвимее.", T.filter_opponent { race = "undead" } }),
      res { cold = 10 } },
    awake = { "Против нежити атаки носителя наносят мистический урон, если так больнее, и бьют на 5% сильнее.",
      { sp("damage_type", { id = "bfw_relic_candle", name = "свет свечи", alternative_type = "arcane",
          description = "Против нежити атака наносит свой урон или мистический — к чему цель уязвимее.", T.filter_opponent { race = "undead" } }),
        sp("damage", { id = "bfw_relic_candle_dmg", name = "огонёк свечи", description = "+5% к урону против нежити.", multiply = 1.05,
          T.filter_opponent { race = "undead" } }) } } },
  { id = "bfw_relic_shroud", name = "Саван из склепа", g = "m", theme = "grave", tier = 1, icon = "relic_shroud", image = "items/cloak-green.png",
    lore = "Истлевший саван с вышитым гербом. Тот, кого в нём хоронили, не нуждается в нём уже лет триста. Надеемся.",
    wake = { c = "bfw_hb_lowhp", n = 1, text = "однажды выжить, когда здоровья остаётся не больше четверти" },
    description = "+20% к сопротивлению холоду и +10% к сопротивлению мистическому урону. Но ветхая ткань горит, как сухая трава: −10% к сопротивлению огню.",
    effects = { res { cold = -20, arcane = -10 }, res { fire = 10 } },
    awake = { "+20% к сопротивлению холоду, +10% к сопротивлению мистическому и режущему урону.", { res { cold = -20, arcane = -10, blade = -10 } } } },
  { id = "bfw_relic_rustcrown", name = "Ржавая корона", g = "f", theme = "grave", tier = 2, icon = "relic_rustcrown", image = "items/ring-gold.png",
    lore = "Корона безымянного короля из разорённого склепа. На внутреннем ободе — имя, которое никто не может прочесть.",
    wake = { c = "bfw_hb_leaders", n = 1, text = "сразить вражеского полководца" },
    description = "Соседние союзники ниже уровнем наносят на 10% больше урона (не складывается со знаменем, боевой песнью и другими такими же бонусами). Но мёртвый король ревнив: −10% к сопротивлению мистическому урону.",
    effects = { ab("damage", { id = "bfw_aura", unique_id = "bfw_relic_rustcrown", name = "ржавая корона", female_name = "ржавая корона", multiply = 1.1,
        description = "Соседние союзники ниже уровнем наносят на 10% больше урона. Не складывается со знаменем, боевой песнью и другими такими же бонусами: действует самый сильный.",
        affect_self = false, affect_allies = true, T.affect_adjacent { T.filter { formula = "level < other.level" } } }), res { arcane = 10 } },
    awake = { "Король признал наследника: соседние союзники ниже уровнем наносят на 15% больше урона (не складывается со знаменем, боевой песнью и другими такими же бонусами).",
      { ab("damage", { id = "bfw_aura", unique_id = "bfw_relic_rustcrown", name = "корона наследника", female_name = "корона наследника", multiply = 1.15,
          description = "Соседние союзники ниже уровнем наносят на 15% больше урона. Не складывается со знаменем, боевой песнью и другими такими же бонусами: действует самый сильный.",
          affect_self = false, affect_allies = true, T.affect_adjacent { T.filter { formula = "level < other.level" } } }) } } },

  -- ---------------------------------------------------------------- road (cottages, cities, windmills, cabins, huts)
  { id = "bfw_relic_luckycoin", name = "Счастливая монета", g = "f", theme = "road", tier = 1, icon = "relic_luckycoin", image = "items/gold-coins-small.png",
    lore = "Старая монета с дыркой посередине. Кто её носит, тот никогда не остаётся совсем без гроша — так говорят.",
    lua = "coin",
    wake = { c = "victories", n = 4, text = "пронести её через 4 победных боя" },
    description = "После каждого выигранного боя, если носитель жив и сражался, армия получает 4 золотых. Но удача капризна: −4 к здоровью.",
    effects = { hp(-4) },
    awake = { "После каждого выигранного боя, если носитель жив и сражался, армия получает 6 золотых.", {} } },
  { id = "bfw_relic_sealedletter", name = "Письмо с печатью", g = "n", theme = "road", tier = 1, icon = "relic_sealedletter", image = "items/book2.png",
    lore = "Нераспечатанное письмо с печатью давно исчезнувшего дома. Адресат умер лет сто назад. Тот, кто несёт письмо, почему-то всё время учится чему-то новому.",
    wake = { c = "victories", n = 3, text = "пронести его через 3 победных боя" },
    description = "Носителю нужно на 10% меньше опыта для повышения. Но тайна гнетёт: −4 к здоровью.",
    effects = { T.effect { apply_to = "max_experience", increase = "-10%" }, hp(-4) },
    awake = { "Письмо наконец прочитано. Носителю нужно на 15% меньше опыта для повышения.", { T.effect { apply_to = "max_experience", increase = "-15%" } } } },
  { id = "bfw_relic_whetstone", name = "Точило оружейника", g = "n", theme = "road", tier = 2, icon = "relic_whetstone", image = "items/rock.png",
    lore = "Серый брусок с вырезанным клеймом королевской оружейной. Им точили мечи гвардии — пока гвардии не стало.",
    wake = { c = "kills", n = 8, text = "сразить 8 врагов" },
    description = "Режущие и колющие атаки ближнего боя соседних союзников наносят на 10% больше урона (не складывается с заточкой кузнеца). Но точить приходится всё время: −1 к урону собственных атак ближнего боя.",
    effects = { ab("damage", { id = "bfw_whetstone", unique_id = "bfw_relic_whetstone", name = "точило", female_name = "точило", multiply = 1.1,
        description = "Режущие и колющие атаки ближнего боя соседних союзников наносят на 10% больше урона. Не складывается с заточкой кузнеца: действует самая сильная.",
        affect_self = false, affect_allies = true, T.affect_adjacent {}, T.filter_student { T.filter_weapon { range = "melee", type = "blade,pierce" } } }),
      T.effect { apply_to = "attack", range = "melee", increase_damage = -1 } },
    awake = { "Режущие и колющие атаки ближнего боя соседних союзников наносят на 10% больше урона (не складывается с заточкой кузнеца), а свой клинок носитель наточил лучше всех: +5% к урону в ближнем бою.",
      { ab("damage", { id = "bfw_whetstone", unique_id = "bfw_relic_whetstone", name = "точило", female_name = "точило", multiply = 1.1,
          description = "Режущие и колющие атаки ближнего боя соседних союзников наносят на 10% больше урона. Не складывается с заточкой кузнеца: действует самая сильная.",
          affect_self = false, affect_allies = true, T.affect_adjacent {}, T.filter_student { T.filter_weapon { range = "melee", type = "blade,pierce" } } }),
        sp("damage", { id = "bfw_relic_whetstone_own", name = "острый клинок", description = "+5% к урону.", multiply = 1.05 }, "melee") } } },
}

-- village terrain -> theme (first match wins; checked on the captured hex's full code). The 16 old relics have
-- theme "any": they can turn up everywhere. Pick rule (bfw.relic_pick, Phase B): 60% from the village's theme
-- (weighted by tier), else from the whole pool (weighted by tier); a theme with nothing left falls back to the pool.
BFW_MORE.THEME_OF = {   -- engine terrain codes: at most 4 characters per layer, wildcards included
  { "*^Vha,*^Vhca,*^Vhha,*^Voa,*^Vea,*^Vca,*^Vla,*^Vaa,*^Vka,A*^V*", "snow" },
  { "*^Vhr,*^Vhcr,*^Vhhr,*^Vdr", "grave" },
  { "*^Ve,*^Vht", "forest" },
  { "*^Vu,*^Vud,*^Vhh,U*^V*,M*^V*,H*^V*", "mountain" },
  { "*^Vm,*^Vhs,W*^V*,S*^V*", "water" },
  { "*^Vda,*^Vdt,*^Vd,D*^V*", "sand" },
  { "*^Vo,*^Vct", "steppe" },
  { "*^V*", "road" },   -- ordinary human villages: the whole pool (THEME_SHARE does not apply)
}
BFW_MORE.THEME_SHARE = 60
BFW_MORE.TIER_W = { 3, 1 }
BFW_MORE.CAMPAIGN_W = 2   -- extra weight of the campaign theme's relics
-- the campaign bias: some campaigns lean to one theme even in plain villages (+1 weight for that theme's relics)
BFW_MORE.CAMPAIGN_THEME = {   -- wesnoth.scenario.campaign.id (1.19.29 _main.cfg ids); map scan + story (tools/scan_villages.py)
  The_South_Guard = "grave", ["Heir 2 The Throne"] = "grave", Heir_To_The_Throne_Classic = "forest",
  Northern_Rebirth = "mountain", The_Hammer_of_Thursagan = "mountain", Sceptre_of_Fire = "mountain",
  Pearls_and_Pirates = "water", Dead_Water = "water", Under_the_Burning_Suns = "sand",
  ["Son_of_the_Black-Eye"] = "steppe", Eastern_Invasion = "grave", Descent_into_Darkness = "grave",
  LOW = "forest", The_Rise_of_Wesnoth = "snow", ["The Deceivers Gambit 1"] = "steppe", ["The Deceivers Gambit 2"] = "steppe",
  Winds_of_Fate = "sand", Dusk_of_Dawn = "mountain", ["Secrets of the Ancients"] = "grave",
}

-- ===================================================================================================================
-- TROPHIES II (15): keyed by the kin of the defeated leader or champion (FAMILY below). give_trophy (Phase B) is
-- passed the dead unit: 75% a not-yet-taken trophy of that kin, else the old generic pool, else any left.
-- Awakening: a kin trophy wakes after its carrier slays 4 more of that kin («трофей узнаёт своих»,
-- u.variables.bfw_tfk); the 5 old trophies keep 8 kills. The trophy's description says the condition.
-- ===================================================================================================================
BFW_MORE.FAMILY = {
  orc = "horde", goblin = "horde", undead = "dead", bats = "dead", elf = "sylvan", wose = "sylvan",
  dwarf = "dwarf", gryphon = "dwarf", human = "human", dunefolk = "sand", drake = "drake", lizard = "drake",
  merman = "sea", naga = "sea", troll = "giant", ogre = "giant", monster = "giant", wolf = "giant",
}
BFW_MORE.FAMILY_GEN = {   -- «сразить 4 …» (genitive plural)
  horde = "орков или гоблинов", dead = "нежити", sylvan = "эльфов или древней", dwarf = "гномов или грифонов",
  human = "людей", sand = "воинов народа пустыни", drake = "дрейков или ящеров", sea = "водяных или наг",
  giant = "троллей, огров, волков или чудовищ",
}
BFW_MORE.trophies = {
  -- horde
  { id = "bfw_trophy_chiefcleaver", fam = "horde", name = "Тесак вождя", g = "m", icon = "trophy_chiefcleaver", image = "items/axe.png",
    description = "Тяжёлый орочий тесак: +1 к урону и +5% к сопротивлению крушащему урону.",
    effects = { T.effect { apply_to = "attack", range = "melee", increase_damage = 1 }, res { impact = -5 } },
    awake = { "Тесак узнал своих: +2 к урону атак ближнего боя и +10% к сопротивлению крушащему урону.",
      { T.effect { apply_to = "attack", range = "melee", increase_damage = 2 }, res { impact = -10 } } } },
  { id = "bfw_trophy_wardrum", fam = "horde", name = "Барабан орды", g = "m", icon = "trophy_wardrum", image = "items/barrel.png",
    description = "Ночью соседние союзники, идущие в атаку, наносят на 10% больше урона (не складывается со знаменем, боевой песнью и другими такими же бонусами).",
    effects = { ab("damage", { id = "bfw_aura", unique_id = "bfw_trophy_wardrum", name = "барабан орды", female_name = "барабан орды", multiply = 1.1,
        description = "Ночью соседние союзники, идущие в атаку, наносят на 10% больше урона. Не складывается со знаменем, боевой песнью и другими такими же бонусами: действует самый сильный.",
        affect_self = false, affect_allies = true, active_on = "offense", T.affect_adjacent {},
        T.filter { T.filter_location { time_of_day = "chaotic" } } }) },
    awake = { "Барабан узнал своих: соседние союзники, идущие в атаку, наносят на 10% больше урона и днём, и ночью.",
      { ab("damage", { id = "bfw_aura", unique_id = "bfw_trophy_wardrum", name = "барабан орды", female_name = "барабан орды", multiply = 1.1,
          description = "Соседние союзники, идущие в атаку, наносят на 10% больше урона. Не складывается со знаменем, боевой песнью и другими такими же бонусами: действует самый сильный.",
          affect_self = false, affect_allies = true, active_on = "offense", T.affect_adjacent {} }) } } },
  { id = "bfw_trophy_tuskhelm", fam = "horde", name = "Клыкастый шлем", g = "m", icon = "trophy_tuskhelm", image = "items/armor.png",
    description = "Шлем с кабаньими клыками: +10% к сопротивлению колющему и крушащему урону.",
    effects = { res { pierce = -10, impact = -10 } },
    awake = { "Шлем узнал своих: +15% к сопротивлению колющему и крушащему урону.", { res { pierce = -15, impact = -15 } } } },
  { id = "bfw_trophy_hordetoken", fam = "horde", name = "Знак вождя орды", g = "m", icon = "trophy_hordetoken", image = "items/orcish-flag.png",
    description = "Соседние враги-орки и гоблины наносят на 10% меньше урона: они узнают знак своего вождя (не складывается с устрашением и такими же способностями).",
    effects = { ab("damage", { id = "bfw_fear", unique_id = "bfw_trophy_hordetoken", name = "знак вождя", female_name = "знак вождя", multiply = 0.9,
        description = "Соседние враги-орки и гоблины наносят на 10% меньше урона. Не складывается с устрашением и другими такими же способностями: действует самая сильная.",
        affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent { T.filter { race = "orc,goblin" } } }) },
    awake = { "Знак узнал своих: соседние враги-орки и гоблины наносят на 15% меньше урона.",
      { ab("damage", { id = "bfw_fear", unique_id = "bfw_trophy_hordetoken", name = "знак вождя", female_name = "знак вождя", multiply = 0.9,
          description = "Соседние враги-орки и гоблины наносят на 15% меньше урона. Не складывается с устрашением и другими такими же способностями: действует самая сильная.",
          affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent { T.filter { race = "orc,goblin" } } }),
        -- bal2 Д8: the strong part (×0.85 / 0.9 on top of the group's 0.9; see bfw.bal2_fix in bfw.lua)
        ab("damage", { id = "bfw_fear_x", unique_id = "bfw_trophy_hordetoken_x", multiply = 0.85, divide = 0.9,
          affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent { T.filter { race = "orc,goblin" } } }) } } },
  -- dead
  { id = "bfw_trophy_lichring", fam = "dead", name = "Перстень некроманта", g = "m", icon = "trophy_lichring", image = "items/ring-white.png",
    description = "Холодный перстень с чёрным камнем: +15% к сопротивлению холоду и мистическому урону.",
    effects = { res { cold = -15, arcane = -15 } },
    awake = { "Перстень узнал своих: +20% к сопротивлению холоду и мистическому урону.", { res { cold = -20, arcane = -20 } } } },
  { id = "bfw_trophy_bonecharm", fam = "dead", name = "Костяной оберег", g = "m", icon = "trophy_bonecharm", image = "items/talisman-bone.png",
    description = "Соседние враги-нежить наносят на 10% меньше урона (не складывается с устрашением и другими такими же способностями).",
    effects = { ab("damage", { id = "bfw_fear", unique_id = "bfw_trophy_bonecharm", name = "костяной оберег", female_name = "костяной оберег", multiply = 0.9,
        description = "Соседние враги-нежить наносят на 10% меньше урона. Не складывается с устрашением и другими такими же способностями: действует самая сильная.",
        affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent { T.filter { race = "undead" } } }) },
    awake = { "Оберег узнал своих: соседние враги-нежить наносят на 15% меньше урона.",
      { ab("damage", { id = "bfw_fear", unique_id = "bfw_trophy_bonecharm", name = "костяной оберег", female_name = "костяной оберег", multiply = 0.9,
          description = "Соседние враги-нежить наносят на 15% меньше урона. Не складывается с устрашением и другими такими же способностями: действует самая сильная.",
          affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent { T.filter { race = "undead" } } }),
        -- bal2 Д8: the strong part (×0.85 / 0.9 on top of the group's 0.9; see bfw.bal2_fix in bfw.lua)
        ab("damage", { id = "bfw_fear_x", unique_id = "bfw_trophy_bonecharm_x", multiply = 0.85, divide = 0.9,
          affect_self = false, affect_allies = false, affect_enemies = true, T.affect_adjacent { T.filter { race = "undead" } } }) } } },
  { id = "bfw_trophy_deathmask", fam = "dead", name = "Погребальная маска", g = "f", icon = "trophy_deathmask", image = "items/bones.png",
    description = "Маска с лица древнего мертвеца: ни яд, ни замедление на носителя не действуют.",
    effects = { T.effect { apply_to = "status", add = "unpoisonable,unslowable" } },
    awake = { "Маска узнала своих: ни яд, ни замедление не действуют, а холоду носитель сопротивляется на 10% лучше.",
      { T.effect { apply_to = "status", add = "unpoisonable,unslowable" }, res { cold = -10 } } } },
  -- sylvan
  { id = "bfw_trophy_elvencloak", fam = "sylvan", name = "Эльфийский плащ", g = "m", icon = "trophy_elvencloak", image = "items/cloak-green.png",
    description = "Серо-зелёный плащ: в лесу враги не видят носителя, пока не подойдут вплотную.",
    effects = { ab("hides", { id = "bfw_trophy_elvencloak", name = "эльфийский плащ", female_name = "эльфийский плащ", affect_self = true,
        description = "В лесу враги не видят этого бойца, пока не подойдут вплотную.", T.filter { T.filter_location { terrain = FOREST } } }) },
    awake = { "Плащ узнал своих: в лесу враги не видят носителя, пока не подойдут вплотную, а защищается он там на 5% лучше (не выше 70%).",
      { ab("hides", { id = "bfw_trophy_elvencloak", name = "эльфийский плащ", female_name = "эльфийский плащ", affect_self = true,
          description = "В лесу враги не видят этого бойца, пока не подойдут вплотную.", T.filter { T.filter_location { terrain = FOREST } } }),
        ab("defense", { id = "bfw_trophy_elvencloak_def", name = "лесная тень", female_name = "лесная тень", add = 5, max_value = 70, affect_self = true,
          description = "В лесу боец защищается на 5% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
          T.filter { T.filter_location { terrain = FOREST } } }) } } },
  { id = "bfw_trophy_lordbow", fam = "sylvan", name = "Лук эльфийского лорда", g = "m", icon = "trophy_lordbow", image = "items/bow-elven.png",
    description = "Дальние атаки +1 к урону.",
    effects = { T.effect { apply_to = "attack", range = "ranged", increase_damage = 1 } },
    awake = { "Лук узнал своих: дальние атаки +2 к урону.", { T.effect { apply_to = "attack", range = "ranged", increase_damage = 2 } } } },
  -- dwarf
  { id = "bfw_trophy_runeshield", fam = "dwarf", name = "Рунный щит тана", g = "m", icon = "trophy_runeshield", image = "items/buckler.png",
    description = "+10% к сопротивлению огню, холоду и мистическому урону.",
    effects = { res { fire = -10, cold = -10, arcane = -10 } },
    awake = { "Щит узнал своих: +15% к сопротивлению огню, холоду и мистическому урону.", { res { fire = -15, cold = -15, arcane = -15 } } } },
  { id = "bfw_trophy_beardring", fam = "dwarf", name = "Бородное кольцо", g = "n", icon = "trophy_beardring", image = "items/ring-brown.png",
    description = "Гномье кольцо для бороды — знак рода: +8 к здоровью.",
    effects = { hp(8) },
    awake = { "Кольцо узнало своих: +12 к здоровью и +5% к сопротивлению режущему, колющему и крушащему урону.",
      { hp(12), res { blade = -5, pierce = -5, impact = -5 } } } },
  -- human
  { id = "bfw_trophy_officersash", fam = "human", name = "Офицерский шарф", g = "m", icon = "trophy_officersash", image = "items/ornate2.png",
    description = "Соседние союзники ниже уровнем попадают в ближнем бою на 5% чаще (только пока шанс попасть ниже 80%; с муштрой не складывается).",
    effects = { ab("chance_to_hit", { id = "bfw_drill", unique_id = "bfw_trophy_officersash", name = "офицерский шарф", female_name = "офицерский шарф",
        description = "Соседние союзники ниже уровнем попадают в ближнем бою на 5% чаще. Только пока шанс ниже 80%. С муштрой не складывается: действует сильнейшая.",
        add = 5, cumulative = false, affect_self = false, affect_allies = true, T.filter_base_value { less_than = 80 },
        T.affect_adjacent { T.filter { formula = "level < other.level" } }, T.filter_student { T.filter_weapon { range = "melee" } } }) },
    awake = { "Шарф узнал своих: соседние союзники ниже уровнем попадают в ближнем бою на 10% чаще (только пока шанс попасть ниже 80%; с муштрой не складывается).",
      { ab("chance_to_hit", { id = "bfw_drill", unique_id = "bfw_trophy_officersash", name = "офицерский шарф", female_name = "офицерский шарф",
          description = "Соседние союзники ниже уровнем попадают в ближнем бою на 10% чаще. Только пока шанс ниже 80%. С муштрой не складывается: действует сильнейшая.",
          add = 10, cumulative = false, affect_self = false, affect_allies = true, T.filter_base_value { less_than = 80 },
          T.affect_adjacent { T.filter { formula = "level < other.level" } }, T.filter_student { T.filter_weapon { range = "melee" } } }) } } },
  { id = "bfw_trophy_chiefpurse", fam = "human", name = "Кошель атамана", g = "m", icon = "trophy_chiefpurse", image = "items/gold-coins-medium.png",
    lua = "purse",
    description = "Тяжёлый кошель с чужим золотом: после каждого выигранного боя, если носитель жив и сражался, армия получает 3 золотых.",
    effects = {},
    awake = { "Кошель узнал своих: после каждого выигранного боя армия получает 5 золотых.", {} } },
  { id = "bfw_trophy_knightgauntlet", fam = "human", name = "Рыцарская перчатка", g = "f", icon = "trophy_knightgauntlet", image = "items/armor-golden.png",
    description = "Латная перчатка вражеского командира: атаки ближнего боя попадают на 5% чаще (только пока шанс попасть ниже 80%). " .. AIMN,
    effects = { sp("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_trophy_gauntlet", name = "рыцарская хватка",
        description = "Эта атака попадает на 5% чаще (только пока шанс попасть ниже 80%). " .. AIMN, add = 5, T.filter_base_value { less_than = 80 } }, "melee") },
    awake = { "Перчатка узнала своих: атаки ближнего боя попадают на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN,
      { sp("chance_to_hit", { id = "bfw_aim", unique_id = "bfw_trophy_gauntlet", name = "рыцарская хватка",
          description = "Эта атака попадает на 10% чаще (только пока шанс попасть ниже 80%). " .. AIMN, add = 10, T.filter_base_value { less_than = 80 } }, "melee") } } },
  -- drake
  { id = "bfw_trophy_drakescale", fam = "drake", name = "Чешуя дрейка", g = "f", icon = "trophy_drakescale", image = "items/armor-golden.png",
    description = "Щиток из драконьей чешуи: +15% к сопротивлению огню и +4 к здоровью.",
    effects = { res { fire = -15 }, hp(4) },
    awake = { "Чешуя узнала своих: +20% к сопротивлению огню и +8 к здоровью.", { res { fire = -20 }, hp(8) } } },
  { id = "bfw_trophy_drakefang", fam = "drake", name = "Драконий зуб", g = "m", icon = "trophy_drakefang", image = "items/dagger.png",
    description = "Клинок из драконьего зуба: атаки ближнего боя наносят огонь, если цель к нему уязвимее.",
    effects = { sp("damage_type", { id = "bfw_trophy_drakefang", name = "драконий зуб", alternative_type = "fire",
        description = "Атака наносит свой урон или огонь — к чему цель уязвимее." }, "melee") },
    awake = { "Зуб узнал своих: атаки ближнего боя наносят огонь, если цель к нему уязвимее, и +1 к урону.",
      { sp("damage_type", { id = "bfw_trophy_drakefang", name = "драконий зуб", alternative_type = "fire",
          description = "Атака наносит свой урон или огонь — к чему цель уязвимее." }, "melee"),
        T.effect { apply_to = "attack", range = "melee", increase_damage = 1 } } } },
  -- sea
  { id = "bfw_trophy_pearl", fam = "sea", name = "Жемчужина глубин", g = "f", icon = "trophy_pearl", image = "items/ball-blue.png",
    description = "В воде и на болоте носитель защищается на 10% лучше (не выше 70%).",
    effects = { ab("defense", { id = "bfw_trophy_pearl", name = "жемчужина глубин", female_name = "жемчужина глубин", add = 10, max_value = 70, affect_self = true,
        description = "В воде и на болоте боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
        T.filter { T.filter_location { terrain = WATER_SWAMP } } }) },
    awake = { "Жемчужина узнала своих: в воде и на болоте носитель защищается на 10% лучше, а в начале хода там восстанавливает 4 здоровья.",
      { ab("defense", { id = "bfw_trophy_pearl", name = "жемчужина глубин", female_name = "жемчужина глубин", add = 10, max_value = 70, affect_self = true,
          description = "В воде и на болоте боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
          T.filter { T.filter_location { terrain = WATER_SWAMP } } }),
        ab("regenerate", { id = "bfw_trophy_pearl_regen", name = "дыхание глубин", female_name = "дыхание глубин", value = 4, affect_self = true,
          description = "В воде и на болоте боец восстанавливает 4 здоровья в начале хода.", T.filter { T.filter_location { terrain = WATER_SWAMP } } }) } } },
  -- giant
  { id = "bfw_trophy_trollhide", fam = "giant", name = "Шкура тролля", g = "f", icon = "trophy_trollhide", image = "items/armor.png",
    description = "Грубая шкура, которая будто сама затягивает раны: когда у носителя меньше половины здоровья, в начале хода он восстанавливает 4 здоровья.",
    effects = { ab("regenerate", { id = "bfw_trophy_trollhide", name = "шкура тролля", female_name = "шкура тролля", value = 4, affect_self = true,
        description = "Когда у бойца меньше половины здоровья, в начале хода он восстанавливает 4 здоровья.", T.filter { formula = "hitpoints * 2 < max_hitpoints" } }) },
    awake = { "Шкура узнала своих: когда у носителя меньше половины здоровья, в начале хода он восстанавливает 8 здоровья.",
      { ab("regenerate", { id = "bfw_trophy_trollhide", name = "шкура тролля", female_name = "шкура тролля", value = 8, affect_self = true,
          description = "Когда у бойца меньше половины здоровья, в начале хода он восстанавливает 8 здоровья.", T.filter { formula = "hitpoints * 2 < max_hitpoints" } }) } } },
  -- sand
  { id = "bfw_trophy_sunamulet", fam = "sand", name = "Солнечный амулет", g = "m", icon = "trophy_sunamulet", image = "items/ankh-necklace2.png",
    description = "Амулет вождя пустыни: +10% к сопротивлению огню и холоду, +4 к здоровью.",
    effects = { res { fire = -10, cold = -10 }, hp(4) },
    awake = { "Амулет узнал своих: +15% к сопротивлению огню и холоду, +8 к здоровью.", { res { fire = -15, cold = -15 }, hp(8) } } },
}

-- ===================================================================================================================
-- MEDALS II (4): the council offers two of all eight (hash pick, as now). Each takes an отличие.
-- ===================================================================================================================
BFW_MORE.medals = {
  { id = "bfw_medal_shield", name = "Орден щита", text = "В деревне и в замке боец защищается на 10% лучше (не выше 70%).",
    effects = { ab("defense", { id = "bfw_medal_shield", name = "орден щита", female_name = "орден щита", add = 10, max_value = 70, affect_self = true,
      description = "В деревне и в замке боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
      T.filter { T.filter_location { terrain = FORT_OR_VILLAGE } } }) } },
  { id = "bfw_medal_mercy", name = "Орден милосердия", text = "Соседние союзники восстанавливают 2 здоровья в начале хода (лечение от разных лекарей не складывается).",
    effects = { ab("heals", { id = "bfw_medal_mercy", name = "орден милосердия", female_name = "орден милосердия", value = 2,
      description = "Соседние союзники восстанавливают 2 здоровья в начале хода.", affect_allies = true, affect_self = false, T.affect_adjacent {} }) } },
  { id = "bfw_medal_night", name = "Орден полуночи", text = "Ночью +10% к урону (не складывается с другими бонусами доблести).",
    effects = { sp("damage", { id = "bfw_honor", unique_id = "bfw_medal_night", name = "полночь",
      description = "+10% к урону ночью. Бонусы доблести не складываются: действует самый сильный.", multiply = 1.1,
      T.filter_self { T.filter_location { time_of_day = "chaotic" } } }) } },
  { id = "bfw_medal_ward", name = "Орден стойкости", text = "+10% к сопротивлению огню, холоду и мистическому урону.",
    effects = { res { fire = -10, cold = -10, arcane = -10 } } },
}

-- ===================================================================================================================
-- ROAD EVENTS III (24 new, 35 in all). Same shape as bfw.lua DECISIONS: { id, caption, need_gold, ok(side),
-- text (string or function(side)), options ({ "Метка: что будет" }), apply(side, i) } plus an optional
-- due(side) — called at every road_decision BEFORE the pick (delayed payoffs: orphan, wounded foe, patrol).
-- Helpers come from bfw._road at call time (Phase B export list, DESIGN.md §4.3): narr, scenario_buff, add_xp,
-- gold_cut, side_units, battle_no, roll_hash, form_bond, relic_pool, relic_pick, give_relic_to, temp_unit, uname, esc, g,
-- label, flash, glory, march_cut, bg_reveal, gift_awaken.
-- All randomness: mathx.random inside apply (synced: the choice is a get_user_choice) or roll_hash (no RNG call).
-- ===================================================================================================================
local function RD() return bfw._road end
local function gold(side, d) local s = wesnoth.sides[side]; s.gold = math.max(0, s.gold + d) end
local function fighters(side)   -- the army on the map: no leader, no helper, no statue
  local out = {}
  for _, u in ipairs(wesnoth.units.find_on_map { side = side }) do
    if not u.canrecruit and not u.variables.bfw_temp and not u.status.petrified and #u.attacks > 0 then out[#out + 1] = u end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end
-- bal2 Д6 (patch 0100): the road event comes at turn 1 before the player's turn, so the army on the map is only what the
-- scenario placed (the recalled army comes later). Events that charge gold for (or act only on) the fighters on the
-- map are offered only when there is one (fighters() is NOT widened to the recall list: rewards and wounds would grow).
local function has_fighters(side) return #fighters(side) > 0 end
local function witch_cands(side)   -- a dormant gift and a free «Отличия» slot: someone the spell can really wake
  local out = {}
  for _, u in ipairs(fighters(side)) do
    if u.variables.bfw_gift == "dormant" and (not bfw.slot_free or bfw.slot_free(u)) then out[#out + 1] = u end
  end
  return out
end
local function share(terrain)   -- part of the map (0..1) with this terrain
  local ok, n = pcall(function() return #wesnoth.map.find { terrain = terrain } end)
  local ok2, all = pcall(function() return #wesnoth.map.find { include_borders = false } end)
  if not (ok and ok2) or all == 0 then return 0 end
  return n / all
end
local function enemy_has(races)   -- an enemy of side 1 on the map or in an AI recruit list has one of these races
  local want = {}
  for r in races:gmatch("[^,]+") do want[r] = true end
  for _, u in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } }) do if want[u.race] then return true end end
  for _, s in ipairs(wesnoth.sides) do
    if s.controller == "ai" and wesnoth.sides.is_enemy(1, s.side) then
      for _, t in ipairs(s.recruit) do local ut = wesnoth.unit_types[t]; if ut and want[ut.race] then return true end end
    end
  end
  return false
end
local function army_has(side, races)
  local want = {}
  for r in races:gmatch("[^,]+") do want[r] = true end
  for _, u in ipairs(fighters(side)) do if want[u.race] then return true end end
  return false
end
local function enemy_leader()
  for _, u in ipairs(wesnoth.units.find_on_map { canrecruit = true, T.filter_side { T.enemy_of { side = 1 } } }) do
    if wesnoth.sides[u.side].controller == "ai" then return u end
  end
end
local function pick(list, key) if #list == 0 then return nil end return list[RD().roll_hash(wesnoth.scenario.id .. ":" .. key) % #list + 1] end
local function hp_cut(units, pct)
  for _, u in ipairs(units) do u.hitpoints = math.max(1, u.hitpoints - math.floor(u.max_hitpoints * pct / 100)) end
end
BFW_MORE.decisions = {
  { id = "orphan", need_gold = 10, caption = "Сирота у пепелища",
    text = "На пепелище сгоревшей деревни сидит мальчишка лет двенадцати. Родных у него не осталось. Он просит взять его с собой — «хоть кашеваром».",
    options = { "Взять с собой: через два боя он подрастёт и встанет в строй (крестьянин в резерве, бесплатно)",
      "Отдать в монастырь: 10 золотых на прокорм — и армии зачтётся (+1 к славе)" },
    apply = function(side, i)
      if i == 1 then wml.variables.bfw_pend_orphan = RD().battle_no() + 2
      else gold(side, -10) RD().glory(1) RD().narr("Сирота у пепелища", "Монахи обещали за ним присмотреть.") end
    end,
    due = function(side)
      local p = tonumber(wml.variables.bfw_pend_orphan)
      if not p or RD().battle_no() < p or not wesnoth.unit_types["Peasant"] then return end
      wml.variables.bfw_pend_orphan = nil
      local u = wesnoth.units.create { type = "Peasant", side = side, random_traits = true, gender = "male" }
      u.variables.bfw_bg = "lastman"   -- «последний из …»: he survived his village; revealed the normal way
      u.variables.bfw_depth_rolled = true
      u:to_recall()
      RD().narr("Сирота подрос", RD().uname(u) .. " просит дать ему копьё. Он ждёт в резерве.")
    end },
  { id = "well", need_gold = 20, caption = "Отравленный колодец",
    ok = has_fighters,
    text = "Колодец в деревне пахнет тиной, на воде — радужная плёнка. Другой воды поблизости нет.",
    options = { "Очистить колодец: 20 золотых на уголь и известь", "Пить как есть: может, и обойдётся",
      "Идти дальше без воды: все начнут бой с −10% здоровья" },
    apply = function(side, i)
      if i == 1 then gold(side, -20)
      elseif i == 2 then
        if mathx.random(1, 3) == 1 then
          local us = fighters(side)
          for n = 1, math.min(3, #us) do local u = table.remove(us, mathx.random(1, #us)); u.status.poisoned = true end
          RD().narr("Отравленный колодец", "Не обошлось: трое бойцов отравлены.")
        else RD().narr("Отравленный колодец", "Обошлось — только животы поболели.") end
      else hp_cut(fighters(side), 10) end
    end },
  { id = "deserters", caption = "Перебежчики",
    ok = function() return enemy_has("human,orc,goblin,dunefolk") end,
    text = "Двое вражеских солдат пришли в лагерь с поднятыми руками. Говорят, им не платят уже три месяца, и воевать они больше не хотят.",
    options = { "Расспросить о тропах: в этом бою армия идёт короткой дорогой (+1 к передвижению)",
      "Отпустить по домам: пусть расскажут, что мы милосердны (+1 к славе)", "Прогнать" },
    apply = function(side, i)
      if i == 1 then RD().scenario_buff(side, "bfw_dec_deserters", { T.effect { apply_to = "movement", increase = 1 } })
      elseif i == 2 then RD().glory(1) end
    end },
  { id = "shrine", need_gold = 15, caption = "Придорожное святилище",
    text = "У развилки — старое святилище. На камне лежат монеты, лепёшки и чей-то медный браслет.",
    options = { "Оставить дар: 15 золотых — в этом бою +5% к сопротивлению режущему, колющему и крушащему урону",
      "Забрать подношения: +20 золотых. Кто знает, как отзовётся", "Пройти мимо" },
    apply = function(side, i)
      if i == 1 then
        gold(side, -15)
        RD().scenario_buff(side, "bfw_dec_shrine", { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } } })
      elseif i == 2 then
        gold(side, 20)
        if mathx.random(1, 2) == 1 then
          RD().scenario_buff(side, "bfw_dec_shrine", { T.effect { apply_to = "attack", increase_damage = "-10%" } })
          RD().narr("Придорожное святилище", "Отозвалось: в этом бою −10% к урону.")
        else RD().narr("Придорожное святилище", "Ничего не случилось. Пока.") end
      end
    end },
  { id = "ferry", caption = "Переправа",
    ok = function() return share("W*^*,S*^*") >= 0.12 end,
    text = function(side)
      local t = "Дорогу перерезает река. Паромщик просит 20 золотых, брод ниже по течению — бесплатный, но вода ледяная."
      if army_has(side, "merman,naga") then t = t .. "\n\nВодяные в отряде говорят, что переправят всех и сами." end
      return t
    end,
    options = { "Заплатить паромщику: 20 золотых", "Вброд: все начнут бой с −10% здоровья, зато каждый получит 2 опыта",
      "Довериться водяным: бесплатно, если в отряде есть водяные или наги (они получат по 4 опыта)" },
    apply = function(side, i)
      if i == 1 then gold(side, -20)
      elseif i == 2 then local us = fighters(side) hp_cut(us, 10) RD().add_xp(us, 2)
      else
        local ws = {}
        for _, u in ipairs(fighters(side)) do if u.race == "merman" or u.race == "naga" then ws[#ws + 1] = u end end
        if #ws == 0 then local us = fighters(side) hp_cut(us, 10) RD().narr("Переправа", "Водяных в отряде нет — пришлось вброд.") return end
        RD().add_xp(ws, 4)
      end
    end },
  { id = "fire", caption = "Пожар в деревне",
    text = "Над деревней у дороги — столб дыма. Горит амбар, огонь вот-вот перекинется на дома. Крестьяне бегают с вёдрами.",
    options = { "Помочь тушить: в этом бою −1 к передвижению (люди вымотались), +1 к славе, а к следующему бою деревня пришлёт 20 золотых",
      "Идти дальше: война не ждёт" },
    apply = function(side, i)
      if i ~= 1 then return end
      RD().scenario_buff(side, "bfw_dec_fire", { T.effect { apply_to = "movement", increase = -1 } })
      RD().glory(1)
      wml.variables.bfw_pend_fire = RD().battle_no() + 1
    end,
    due = function(side)
      local p = tonumber(wml.variables.bfw_pend_fire)
      if not p or RD().battle_no() < p then return end
      wml.variables.bfw_pend_fire = nil
      gold(side, 20)
      RD().narr("Благодарность", "Деревня, которую спасли от пожара, прислала 20 золотых.")
    end },
  { id = "cart", caption = "Сломанная телега",
    text = "Купец ругается над телегой со сломанной осью. Товар — сукно, соль и бочонок вина.",
    options = { "Помочь: бойцы задержатся (в этом бою −1 к передвижению), купец отблагодарит 25 золотыми",
      "Отнять товар: +40 золотых, но слух об этом дойдёт до людей (−2 к славе)", "Проехать мимо" },
    apply = function(side, i)
      if i == 1 then gold(side, 25) RD().scenario_buff(side, "bfw_dec_cart", { T.effect { apply_to = "movement", increase = -1 } })
      elseif i == 2 then gold(side, 40) RD().glory(-2) end
    end },
  { id = "ruins", caption = "Древние руины",
    ok = has_fighters,
    text = "Среди холмов — руины старой крепости. Ворота завалены, но в стене есть пролом.",
    options = { "Обыскать руины: может, там что-то есть, а может — кто-то", "Не тратить время" },
    apply = function(side, i)
      if i ~= 1 then return end
      local r = mathx.random(1, 10)
      if r <= 4 then
        if #RD().relic_pool() > 0 then
          wml.variables.bfw_relic_promise = RD().battle_no()
          RD().narr("Древние руины", "Нашлась старая карта с пометкой. В этом бою первая деревня, захваченная бойцом без реликвии, принесёт реликвию.")
        else gold(side, 20) RD().narr("Древние руины", "В тайнике нашлось 20 золотых.") end
      elseif r <= 7 then
        local u = pick(fighters(side), "ruins")
        if u then RD().add_xp({ u }, 8) RD().narr("Древние руины", RD().uname(u) .. " изучил старые фрески и кое-чему научился (+8 опыта).") end
      else
        local us = fighters(side)
        local hurt = {}
        for n = 1, math.min(2, #us) do hurt[#hurt + 1] = table.remove(us, mathx.random(1, #us)) end
        hp_cut(hurt, 30)
        RD().narr("Древние руины", "В руинах кто-то жил. Нападавшие скрылись, двое бойцов ранены.")
      end
    end },
  { id = "herbwife", need_gold = 25, caption = "Травница",
    ok = has_fighters,
    text = "В лесной избушке живёт травница. Мази у неё пахнут мёдом и полынью, а говорит она без умолку.",
    options = { "Купить мази: 25 золотых — все бойцы в строю восстановят 8 здоровья", "Поговорить о травах: лекари армии получат по 6 опыта", "Не надо" },
    apply = function(side, i)
      if i == 1 then
        local hurt = {}
        for _, u in ipairs(fighters(side)) do if u.hitpoints < u.max_hitpoints then hurt[#hurt + 1] = u end end
        if #hurt == 0 then RD().narr("Травница", "Раненых в строю нет. Травница денег не взяла и пожелала удачи.") return end
        gold(side, -25)
        for _, u in ipairs(hurt) do u.hitpoints = math.min(u.max_hitpoints, u.hitpoints + 8) end
      elseif i == 2 then
        local hs = {}
        for _, u in ipairs(wesnoth.units.find_on_map { side = side, ability_type = "heals" }) do if not u.canrecruit then hs[#hs + 1] = u end end
        for _, u in ipairs(wesnoth.units.find_on_recall { side = side, ability_type = "heals" }) do hs[#hs + 1] = u end
        if #hs == 0 then RD().narr("Травница", "Лекарей в армии нет. Травница вздохнула и дала мешочек сушёной мяты.") return end
        RD().add_xp(hs, 6)
      end
    end },
  { id = "spy", caption = "Лазутчик",
    ok = function() return enemy_leader() ~= nil end,
    text = "Ночью в лагерь пробрался человек и просит провести его к командиру. Говорит, что знает, где у врага казна.",
    options = { "Поверить: если он не лжёт, у врага станет на 10% меньше золота", "Выгнать: не верю лазутчикам" },
    apply = function(side, i)
      if i ~= 1 then return end
      if mathx.random(1, 10) <= 7 then
        if RD().gold_cut(10) == 0 then RD().narr("Лазутчик", "Он не солгал, но врагу и так уже спутали расчёты.") end
      else
        wml.variables.bfw_champ_force = wesnoth.scenario.id
        RD().narr("Лазутчик", "Ловушка! Враг знает, что мы идём, — у него появится чемпион.")
      end
    end },
  { id = "feast", need_gold = 20, caption = "Праздник урожая",
    ok = function(side) return RD().battle_no() >= 3 and has_fighters(side) end,
    text = "Деревня празднует урожай. Старейшина зовёт армию к столу — если армия поставит вино.",
    options = { "Отпраздновать: 20 золотых — все бойцы получат по 2 опыта, кто-то, может, подружится", "Никакого вина до победы" },
    apply = function(side, i)
      if i ~= 1 then return end
      gold(side, -20)
      local us = fighters(side)
      RD().add_xp(us, 2)
      local free = {}
      for _, u in ipairs(us) do if not u.variables.bfw_bond then free[#free + 1] = u end end
      if #free >= 2 and mathx.random(1, 2) == 1 then
        local a = table.remove(free, mathx.random(1, #free))
        local b = free[mathx.random(1, #free)]
        RD().form_bond(a, b)
      end
    end },
  { id = "woundedfoe", need_gold = 10, caption = "Раненый враг",
    text = "У обочины лежит раненый вражеский солдат. Он не просит пощады — просто смотрит.",
    options = { "Перевязать и отпустить: добро иногда возвращается (через бой)", "Взять в плен: 10 золотых на охрану, зато в следующем бою у врага станет на 10% меньше золота (с «Ложным лагерем» не складывается: тогда деньги вернутся)",
      "Оставить как есть" },
    apply = function(side, i)
      if i == 1 then wml.variables.bfw_pend_foe = (RD().battle_no() + 2) .. ":free"
      elseif i == 2 then gold(side, -10) wml.variables.bfw_pend_foe = (RD().battle_no() + 1) .. ":jail" end
    end,
    due = function(side)
      local s = wml.variables.bfw_pend_foe
      local n, how = tostring(s or ""):match("^(%d+):(%a+)$")
      if not n or RD().battle_no() < tonumber(n) then return end
      wml.variables.bfw_pend_foe = nil
      if how == "jail" then
        -- bal2 Д7: the cuts do not stack (the larger one, at most 20%); with «Ложный лагерь» (15%) the prisoner adds
        -- nothing, so the text says so and the 10 gold for the guard come back (as the scout's «Ничего нового»)
        if RD().gold_cut(10) == 0 then
          gold(side, 10)
          RD().narr("Пленный", "Пленный рассказал о вражеских обозах, но ложный лагерь уже спутал врагу расчёты. Деньги на охрану вернулись в казну (+10 золотых).")
        else RD().narr("Пленный", "Пленный рассказал о вражеских обозах: у врага меньше золота.") end
      elseif mathx.random(1, 2) == 1 then
        RD().add_xp(wesnoth.units.find_on_recall { side = side }, 4)
        RD().narr("Добро возвращается", "Отпущенный когда-то солдат передал записку о повадках своих командиров. Бойцы в резерве получают по 4 опыта.")
      end
    end },
  { id = "hunt", caption = "Охота",
    ok = function() return share("*^F*") >= 0.10 end,
    text = "В лесу полно дичи. Стрелки уже проверяют тетиву.",
    options = { "Устроить охоту: стрелки получат по 3 опыта, а все бойцы к ужину восстановят 4 здоровья", "Не отвлекаться" },
    apply = function(side, i)
      if i ~= 1 then return end
      local us, rs = fighters(side), {}
      for _, u in ipairs(us) do
        u.hitpoints = math.min(u.max_hitpoints, u.hitpoints + 4)
        for _, a in ipairs(u.attacks) do if a.range == "ranged" then rs[#rs + 1] = u break end end
      end
      RD().add_xp(rs, 3)
      if #rs > 0 and mathx.random(1, 5) == 1 then
        local u = rs[mathx.random(1, #rs)]
        hp_cut({ u }, 25)
        RD().narr("Охота", "Кабан оказался злее охотника: " .. RD().uname(u) .. " ранен.")
      end
    end },
  { id = "forge", need_gold = 40, caption = "Гномья кузня",
    ok = function(side) return army_has(side, "dwarf") or share("M*^*,U*^*") >= 0.10 end,
    text = "В скале — гномья кузня. Мастер оглядывает доспехи армии и цокает языком.",
    options = { "Подогнать броню: 40 золотых — в этом бою +5% к сопротивлению режущему, колющему и крушащему урону",
      "Попросить совета: гномы армии получат по 5 опыта (мастер любит учить своих)", "Не задерживаться" },
    apply = function(side, i)
      if i == 1 then
        gold(side, -40)
        RD().scenario_buff(side, "bfw_dec_forge", { T.effect { apply_to = "resistance", replace = false, T.resistance { blade = -5, pierce = -5, impact = -5 } } })
      elseif i == 2 then
        local ds = {}
        for _, u in ipairs(fighters(side)) do if u.race == "dwarf" then ds[#ds + 1] = u end end
        for _, u in ipairs(wesnoth.units.find_on_recall { side = side, race = "dwarf" }) do ds[#ds + 1] = u end
        RD().add_xp(ds, 5)
      end
    end },
  { id = "dice", need_gold = 20, caption = "Игроки в кости",
    text = "У костра солдаты режутся в кости с бродячими игроками. Те предлагают сыграть и командиру.",
    options = { "Поставить 20 золотых: вдвое больше или ничего", "Поставить 50 золотых: втрое больше — или ничего (если в казне есть 50; везёт редко)", "Разогнать игроков" },
    apply = function(side, i)
      if i == 1 then
        if mathx.random(1, 2) == 1 then gold(side, 20) RD().narr("Игроки в кости", "Выигрыш: +20 золотых.") else gold(side, -20) RD().narr("Игроки в кости", "Проигрыш: −20 золотых.") end
      elseif i == 2 then
        if wesnoth.sides[side].gold < 50 then RD().narr("Игроки в кости", "В казне нет пятидесяти. Игроки посмеялись.") return end
        if mathx.random(1, 100) <= 30 then gold(side, 100) RD().narr("Игроки в кости", "Крупный выигрыш: +100 золотых.") else gold(side, -50) RD().narr("Игроки в кости", "Проигрыш: −50 золотых.") end
      end
    end },
  { id = "grave", caption = "Могила павшего",
    ok = function() local f = wml.variables.bfw_fallen_names return f ~= nil and f ~= "" end,
    text = function(side)
      local names = {}
      for s in tostring(wml.variables.bfw_fallen_names):gmatch("[^,]+%(ур%. %d+%)") do names[#names + 1] = (s:gsub("^%s+", ""):gsub("%s*%(ур%. %d+%)$", "")) end
      local nm = names[#names] or "павший"
      return "Дорога идёт мимо места, где когда-то похоронили бойца по имени " .. RD().esc(nm) .. ". Холм зарос травой, а камень покосился."
    end,
    options = { "Почтить память: +1 к славе, бойцы 2-го уровня и выше получат по 3 опыта", "Идти дальше" },
    apply = function(side, i)
      if i ~= 1 then return end
      RD().glory(1)
      local vs = {}
      for _, u in ipairs(fighters(side)) do if u.level >= 2 then vs[#vs + 1] = u end end
      RD().add_xp(vs, 3)
    end },
  { id = "patrol", caption = "Заблудившийся дозор",
    text = "Двое дозорных из соседнего гарнизона сбились с дороги. Они голодны и не знают, где свои.",
    options = { "Накормить и показать дорогу: их командир отблагодарит (15 золотых к следующему бою)", "Не отвлекаться" },
    apply = function(side, i)
      if i == 1 then wml.variables.bfw_pend_patrol = RD().battle_no() + 1 end
    end,
    due = function(side)
      local p = tonumber(wml.variables.bfw_pend_patrol)
      if not p or RD().battle_no() < p then return end
      wml.variables.bfw_pend_patrol = nil
      gold(side, 15)
      RD().narr("Благодарность гарнизона", "Командир дозора прислал 15 золотых.")
    end },
  { id = "witch", need_gold = 30, caption = "Болотная ведьма",
    ok = function(side) return (share("S*^*,*^Vhs") > 0 or share("W*^*") >= 0.12) and #witch_cands(side) > 0 end,
    text = "На кочке посреди болота сидит старуха и смотрит прямо на вас. «Кто-то из твоих спит наяву, — говорит она. — Разбудить?»",
    options = { "Попросить заговор: 30 золотых — у кого-то в армии, может быть, проснётся дар", "Прогнать её: она проклянёт — или не проклянёт" },
    apply = function(side, i)
      if i == 1 then
        local cands = witch_cands(side)
        if #cands == 0 then RD().narr("Болотная ведьма", "«Спящих у тебя нет», — сказала ведьма и денег не взяла.") return end
        gold(side, -30)
        local u = cands[mathx.random(1, #cands)]
        if not (u and RD().gift_awaken(u, "witch")) then
          local f = fighters(side)
          local x = f[1] and f[mathx.random(1, #f)]
          if x then RD().add_xp({ x }, 8) RD().narr("Болотная ведьма", "Ведьма пошептала над бойцом по имени " .. RD().uname(x) .. " (+8 опыта). Дара в нём не нашлось.") end
        end
      elseif mathx.random(1, 2) == 1 then
        RD().scenario_buff(side, "bfw_dec_witch", { T.effect { apply_to = "attack", increase_damage = "-10%" } })
        RD().narr("Болотная ведьма", "Прокляла: в этом бою −10% к урону.")
      end
    end },
  { id = "tracks", caption = "Следы чудовища",
    ok = function() return enemy_has("troll,monster,wolf,ogre") end,
    text = "На обочине — следы когтей шириной в ладонь. Кто-то большой прошёл здесь ночью.",
    options = { "Выследить: лучший боец получит 10 опыта, но может пострадать", "Обойти стороной" },
    apply = function(side, i)
      if i ~= 1 then return end
      local best
      for _, u in ipairs(fighters(side)) do if not best or u.level > best.level or (u.level == best.level and u.experience > best.experience) then best = u end end
      if not best then return end
      RD().add_xp({ best }, 10)
      if mathx.random(1, 10) <= 3 then hp_cut({ best }, 30) RD().narr("Следы чудовища", RD().uname(best) .. " выследил зверя, но и сам ранен.")
      else RD().narr("Следы чудовища", RD().uname(best) .. " выследил зверя и вернулся с трофейным клыком.") end
    end },
  { id = "oldbanner", caption = "Старое знамя",
    text = "В канаве лежит изорванное знамя полка, которого больше нет. Ткань выцвела, но герб ещё виден.",
    options = { "Поднять знамя: в этом бою армия наносит на 5% больше урона", "Похоронить с почестями: +1 к славе" },
    apply = function(side, i)
      if i == 1 then
        RD().scenario_buff(side, "bfw_dec_oldbanner", { T.effect { apply_to = "attack", T.set_specials { mode = "append",
          T.damage { id = "bfw_dec_oldbanner", name = "старое знамя", description = "+5% к урону в этом бою.", multiply = 1.05 } } } })
      else RD().glory(1) end
    end },
  { id = "curio", caption = "Торговец редкостями",
    ok = function(side) return #RD().relic_pool() > 0 and wesnoth.sides[side].gold >= 60 end,
    text = "Торговец в лиловом кафтане раскладывает на ковре «древности». Почти всё — подделки. Почти.",
    options = { "Купить реликвию: 80 золотых (если в казне есть 80)", "Поторговаться: может, отдаст за 50, а может, обидится", "Отказаться" },
    apply = function(side, i)
      local price
      if i == 1 then price = 80
      elseif i == 2 then
        if mathx.random(1, 2) == 1 then price = 50 else RD().narr("Торговец редкостями", "Торговец обиделся и свернул ковёр.") return end
      else return end
      if wesnoth.sides[side].gold < price then RD().narr("Торговец редкостями", "Денег не хватило. Торговец пожал плечами.") return end
      local r = RD().relic_pick("road")
      if r and RD().give_relic_to(side, r, "Торговец не обманул: вещь настоящая.") then gold(side, -price)
      else RD().narr("Торговец редкостями", "Взять вещь некому: у всех уже по три отличия. Сделка не состоялась.") end
    end },
  { id = "dawnraid", caption = "Вылазка до рассвета",
    ok = function() return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } }, canrecruit = false } >= 3 end,
    text = "Разведчики нашли вражеский лагерь. Если выступить затемно, можно ударить по спящим — но и самим не выспаться.",
    options = { "Ударить затемно: враги на поле начнут бой с −10% здоровья, наши бойцы — тоже", "Ждать рассвета" },
    apply = function(side, i)
      if i ~= 1 then return end
      local es = {}
      for _, u in ipairs(wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = 1 } } }) do
        if not u.canrecruit and not u.status.petrified and not (u.role and u.role ~= "") then es[#es + 1] = u end
      end
      hp_cut(es, 10)
      hp_cut(fighters(side), 10)
    end },
  { id = "scouts", caption = "Донесение разведки",
    ok = function(side)
      local s = wesnoth.sides[side]
      if not (s.fog or s.shroud) then return false end
      for _, u in ipairs(fighters(side)) do if u.max_moves >= 7 then return true end end
      return false
    end,
    text = "Разведчики вызываются пройти вперёд и посмотреть, где стоит вражеский командир.",
    options = { "Послать разведчиков: на первом ходу будет видно, что вокруг вражеского командира; самый быстрый боец получит 4 опыта", "Не рисковать" },
    apply = function(side, i)
      if i ~= 1 then return end
      local fast
      for _, u in ipairs(fighters(side)) do if not fast or u.max_moves > fast.max_moves then fast = u end end
      if fast then RD().add_xp({ fast }, 4) end
      for _, l in ipairs(wesnoth.units.find_on_map { canrecruit = true, T.filter_side { T.enemy_of { side = 1 } } }) do
        pcall(wesnoth.wml_actions.lift_fog, { T.filter_side { side = side }, x = l.x, y = l.y, radius = 4, multiturn = false })
      end
    end },
  { id = "oldfriend", caption = "Старый знакомый",
    ok = function(side) for _, u in ipairs(fighters(side)) do if u.variables.bfw_bg and not u.variables.bfw_bg_on then return true end end return false end,
    text = function(side)
      local c = {}
      for _, u in ipairs(fighters(side)) do if u.variables.bfw_bg and not u.variables.bfw_bg_on then c[#c + 1] = u end end
      local u = pick(c, "oldfriend")
      wml.variables.bfw_dec_friend = u and u.id or nil
      if not u then return "В трактире кто-то окликает одного из бойцов — но тот делает вид, что не слышит." end
      return "В трактире кто-то окликает бойца по имени " .. RD().esc(RD().uname(u)) .. ": «Я тебя помню! Ты же…» — и называет то, о чём боец предпочитал молчать."
    end,
    options = { "Пусть поговорят: прошлое бойца откроется, а сам он получит 3 опыта", "Увести бойца: прошлое подождёт" },
    apply = function(side, i)
      local id = wml.variables.bfw_dec_friend
      wml.variables.bfw_dec_friend = nil
      if i ~= 1 or not id then return end
      local u = wesnoth.units.get(id)
      if u and RD().bg_reveal(u) then RD().add_xp({ u }, 3) end
    end },
}

-- ===================================================================================================================
-- «Прошлое» II: 21 new backgrounds. Same shape as bfw_depth.lua BG (name, fname, story, desc, on, test, lines,
-- effects) + female texts in bg_f. Pools: bg_pool_add[race] is appended to BG_POOL[race]; dunefolk and naga get their
-- own pools (were: human's / merman's). Every race ends with 6–9 backgrounds (was 3–6).
-- Phase B: bfw_depth.lua's fight context x gets two more fields: x.opp_lvl, x.opp_lead (opponent level / canrecruit).
-- Stacking groups as in BG: to-hit = bfw_bgaim (not with other background aims), rage-like damage = bfw_fury.
-- ===================================================================================================================
local BGAIM_NOTE = "не складывается с ночными приметами суеверного"
local function on(u, terr) return u.valid == "map" and u:matches { T.filter_location { terrain = terr } } end
local function night(u) return u.valid == "map" and u:matches { T.filter_location { time_of_day = "chaotic" } } end
local function day(u) return u.valid == "map" and u:matches { T.filter_location { time_of_day = "lawful" } } end
local function bgaim(uid, name, desc_tail, filt)
  return sp("chance_to_hit", { id = "bfw_bgaim", unique_id = uid, name = name,
    description = "+10% к попаданию " .. desc_tail .. " (только пока шанс попасть ниже 80%; " .. BGAIM_NOTE .. ").", add = 10,
    T.filter_base_value { less_than = 80 }, filt })
end
local function bgdef(uid, name, desc, terr)
  return ab("defense", { id = uid, name = name, female_name = name, add = 10, max_value = 70, affect_self = true, description = desc,
    T.filter_base_value { less_than = 70 }, T.filter { T.filter_location { terrain = terr } } })
end
local BEASTS = "wolf,monster,bats,gryphon,cats,falcon,raven,horse"

BFW_MORE.bg = {
  -- humans
  watchman = { name = "городской стражник", fname = "городская стражница", story = "десять лет стоял в городской страже",
    desc = "Десять лет стоял в городской страже: в замке и в деревне при защите +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
    on = "fight", test = function(u, x) return x.role == "defense" and on(u, FORT_OR_VILLAGE) end,
    lines = { "Стой! Кто идёт?", "На стене было и похуже." },
    effects = { ab("resistance", { id = "bfw_bg_watchman", name = "служба на стене", female_name = "служба на стене",
      description = "В замке и в деревне при защите +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%).",
      add = 10, max_value = 50, apply_to = "blade,pierce,impact", affect_self = true, active_on = "defense",
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_location { terrain = FORT_OR_VILLAGE } } }) } },
  ferryman = { name = "паромщик", fname = "паромщица", story = "держал паром на большой реке",
    desc = "Держал паром на большой реке: на мелководье и бродах защищается на 10% лучше (не выше 70%).",
    on = "fight", test = function(u, x) return on(u, "Ww*^*,Wwf*^*") end,
    lines = { "Вода по колено — это не вода.", "Знаю я эту реку." },
    effects = { bgdef("bfw_bg_ferryman", "речная сноровка", "На мелководье и бродах боец защищается на 10% лучше (не выше 70%).", "Ww*^*,Wwf*^*") } },
  bounty = { name = "охотник за головами", fname = "охотница за головами", story = "охотился за головами разбойничьих атаманов",
    desc = "Охотился за головами разбойничьих атаманов: против вражеских полководцев и бойцов 3-го уровня и выше +10% к урону.",
    on = "fight", test = function(u, x) return x.opp_lead or (x.opp_lvl or 0) >= 3 end,
    lines = { "За твою голову хорошо заплатят.", "Я узнаю атамана по походке." },
    effects = { sp("damage", { id = "bfw_bg_bounty", name = "чутьё на главаря",
      description = "+10% к урону против вражеских полководцев и бойцов 3-го уровня и выше.", multiply = 1.1,
      T.filter_opponent { canrecruit = true, T["or"] { formula = "level >= 3" } } }) } },
  shepherd = { name = "пастух", fname = "пастушка", story = "пас овец в волчьих краях",
    desc = "Пас овец в волчьих краях: против зверей и всадников попадает на 10% чаще.",
    on = "fight", test = function(u, x) return x.opp_race ~= nil and (BEASTS .. ","):find(x.opp_race .. ",", 1, true) ~= nil end,
    lines = { "Волков я гонял ещё мальчишкой.", "Ну-ка, серый, иди сюда." },
    effects = { bgaim("bfw_bg_shepherd", "пастушья сноровка", "против зверей", T.filter_opponent { race = BEASTS }) } },
  scribe = { name = "бывший переписчик", fname = "бывшая переписчица", story = "переписывал книги в монастыре",
    desc = "Переписывал книги в монастыре и учится быстрее других: ему нужно на 10% меньше опыта для повышения.",
    on = "fight", test = function(u, x) return x.killed end,
    lines = { "Я читал об этом. В книге было страшнее.", "Запишу это вечером." },
    effects = { T.effect { apply_to = "max_experience", increase = "-10%" } } },
  -- elves
  tracker = { name = "пограничный следопыт", fname = "пограничная разведчица", story = "годами выслеживал чужаков на лесной границе",
    desc = "Годами выслеживал конных чужаков на лесной границе: против всадников +10% к урону.",
    on = "fight", test = function(u, x) return x.opp_race ~= nil and (BEASTS .. ",goblin,"):find(x.opp_race .. ",", 1, true) ~= nil end,
    lines = { "Я видел твой след ещё вчера.", "Конь тебя не спасёт." },
    effects = { sp("damage", { id = "bfw_bg_tracker", name = "охота на всадников", description = "+10% к урону против всадников.", multiply = 1.1,
      T.filter_opponent { type = "Wolf Rider,Goblin Knight,Goblin Pillager,Direwolf Rider,Horseman,Knight,Lancer,Grand Knight,Paladin,Cavalryman,Dragoon,Cavalier,Elvish Scout,Elvish Rider,Elvish Outrider,Dune Rider,Dune Raider,Dune Marauder,Dune Horse Archer,Dune Windbolt,Dune Cataphract,Skeleton Rider,Bone Knight,Chocobone" } }) } },
  moonsworn = { name = "давший лунный обет", fname = "давшая лунный обет", story = "дал обет луне и сражается ради неё",
    desc = "Дал обет луне: ночью +10% к урону (не складывается с похожими бонусами ярости).",
    on = "fight", test = function(u, x) return night(u) end,
    lines = { "Луна смотрит.", "Ради тебя, серебряная." },
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_bg_moonsworn", name = "лунный обет",
      description = "+10% к урону ночью. Не складывается с похожими бонусами ярости: действует сильнейший.", multiply = 1.1,
      T.filter_self { T.filter_location { time_of_day = "chaotic" } } }) } },
  firegrove = { name = "уцелевший в пожаре рощи", fname = "уцелевшая в пожаре рощи", story = "уцелел, когда его родная роща сгорела",
    desc = "Уцелел, когда его родная роща сгорела: +10% к сопротивлению огню.",
    on = "fight", test = function(u, x) return x.hit and x.oppw and x.oppw.type == "fire" end,
    lines = { "Я помню этот запах.", "Огонь уже забрал у меня всё. Тебе — не отдам." },
    effects = { res { fire = -10 } } },
  -- dwarves
  caravan = { name = "караванщик", fname = "караванщица", story = "водил караваны по равнинам",
    desc = "Водил караваны по равнинам: на равнине и дорогах защищается на 10% лучше (не выше 70%).",
    on = "fight", test = function(u, x) return on(u, "G*^*,R*^*,Re*^*") end,
    lines = { "Равнина — та же дорога, только шире.", "Здесь меня уже грабили. Один раз." },
    effects = { bgdef("bfw_bg_caravan", "дорожная выучка", "На равнине и дорогах боец защищается на 10% лучше (не выше 70%).", "G*^*,R*^*,Re*^*") } },
  tunnelwar = { name = "ветеран подземных войн", fname = "ветеран подземных войн", story = "воевал в подземных войнах с гоблинами и троллями",
    desc = "Воевал в подземных войнах: под землёй +10% к урону (не складывается с похожими бонусами ярости).",
    on = "fight", test = function(u, x) return on(u, CAVE) end,
    lines = { "Тоннель — мой окоп.", "В темноте я как дома." },
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_bg_tunnelwar", name = "тоннельная война",
      description = "+10% к урону под землёй. Не складывается с похожими бонусами ярости: действует сильнейший.", multiply = 1.1,
      T.filter_self { T.filter_location { terrain = CAVE } } }) } },
  oathbreaker = { name = "нарушивший клятву", fname = "нарушившая клятву", story = "когда-то нарушил клятву и с тех пор ищет смерти",
    desc = "Когда-то нарушил клятву и ищет смерти в бою: пока у бойца меньше половины здоровья, он попадает на 10% чаще.",
    on = "fight", test = function(u, x) return x.pre * 2 >= u.max_hitpoints and u.hitpoints * 2 < u.max_hitpoints end,
    lines = { "Может, сегодня я искуплю.", "Предки ещё не зовут." },
    effects = { bgaim("bfw_bg_oathbreaker", "искупление", "пока у бойца меньше половины здоровья",
      T.filter_self { formula = "hitpoints * 2 < max_hitpoints" }) } },
  -- orcs
  wolfnursed = { name = "вскормленный волчицей", fname = "вскормленная волчицей", story = "в детстве потерялся и вырос в волчьей стае",
    desc = "Вырос в волчьей стае и загнанным дерётся злее: когда рядом два врага и больше, попадает на 10% чаще.",
    on = "fight", test = function(u, x) return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = u.side } }, T.filter_adjacent { id = u.id } } >= 2 end,
    lines = { "Стая со мной.", "Я чую твой страх." },
    effects = { bgaim("bfw_bg_wolfnursed", "загнанный волк", "когда рядом два врага и больше", T.filter_self { T.filter_adjacent { is_enemy = true, count = "2-6" } }) } },
  shamanchild = { name = "сын шамана", fname = "дочь шамана", story = "рос в шатре шамана среди духов",
    desc = "Рос в шатре шамана: +10% к сопротивлению мистическому урону и холоду.",
    on = "fight", test = function(u, x) return x.hit and x.oppw and (x.oppw.type == "arcane" or x.oppw.type == "cold") end,
    lines = { "Духи отца со мной.", "Твоё колдовство — детская сказка." },
    effects = { res { arcane = -10, cold = -10 } } },
  drummer = { name = "барабанщик орды", fname = "барабанщица орды", story = "бил в барабан перед набегами",
    desc = "Бил в барабан перед набегами и знает, когда бить: в нападении, если рядом есть союзник, +10% к урону (не складывается с похожими бонусами ярости).",
    on = "fight", test = function(u, x) return x.role == "offense" and u:matches { T.filter_adjacent { is_enemy = false } } end,
    lines = { "Бум! Бум! Вперёд!", "Ритм в крови." },
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_bg_drummer", name = "ритм набега", active_on = "offense",
      description = "+10% к урону в нападении, если рядом есть союзник. Не складывается с похожими бонусами ярости: действует сильнейший.", multiply = 1.1,
      T.filter_self { T.filter_adjacent { is_enemy = false } } }) } },
  -- goblins
  sneak = { name = "пролаза", fname = "пролаза", story = "пролезал туда, куда не пролезет никто",
    desc = "Пролезал туда, куда не пролезет никто: когда рядом два врага и больше, защищается на 10% лучше (не выше 70%).",
    on = "fight", test = function(u, x) return #wesnoth.units.find_on_map { T.filter_side { T.enemy_of { side = u.side } }, T.filter_adjacent { id = u.id } } >= 2 end,
    lines = { "Хи-хи, не поймаешь!", "Я маленький, я юркий." },
    effects = { ab("defense", { id = "bfw_bg_sneak", name = "юркость", female_name = "юркость", add = 10, max_value = 70, affect_self = true,
      description = "Когда рядом два врага и больше, боец защищается на 10% лучше (не выше 70%).", T.filter_base_value { less_than = 70 },
      T.filter { T.filter_adjacent { is_enemy = true, count = "2-6" } } }) } },
  ratcatcher = { name = "крысолов", fname = "крысоловка", story = "ловил крыс и змей в пещерах",
    desc = "Ловил крыс и змей в пещерах: против зверей и чудовищ попадает на 10% чаще.",
    on = "fight", test = function(u, x) return x.opp_race ~= nil and (BEASTS .. ","):find(x.opp_race .. ",", 1, true) ~= nil end,
    lines = { "Крыса побольше. Ничего.", "Иди сюда, иди..." },
    effects = { bgaim("bfw_bg_ratcatcher", "крысиная сноровка", "против зверей и чудовищ", T.filter_opponent { race = BEASTS }) } },
  -- merfolk
  stormborn = { name = "переживший шторм", fname = "пережившая шторм", story = "трое суток держался на обломке мачты в шторм",
    desc = "Трое суток держался на обломке мачты в шторм: +10% к сопротивлению холоду, замедление на него не действует.",
    on = "fight", test = function(u, x) return x.hit and x.oppw and x.oppw.type == "cold" end,
    lines = { "Шторм был холоднее.", "Меня не утопишь." },
    effects = { res { cold = -10 }, T.effect { apply_to = "status", add = "unslowable" } } },
  captive = { name = "бывший пленник", fname = "бывшая пленница", story = "годы провёл в плену у людей — в бочке с водой, на потеху ярмарочной толпе",
    desc = "Годы провёл в плену у людей, на потеху ярмарочной толпе: против людей +10% к урону.",
    on = "fight", test = function(u, x) return x.opp_race == "human" end,
    lines = { "Помнишь мою бочку?", "Теперь твоя очередь." },
    effects = { sp("damage", { id = "bfw_bg_captive", name = "старый счёт", description = "+10% к урону против людей.", multiply = 1.1,
      T.filter_opponent { race = "human" } }) } },
  -- undead
  onceknight = { name = "бывший рыцарь", fname = "бывшая воительница", story = "при жизни был рыцарем",
    desc = "При жизни был рыцарем: в обороне бьёт в ближнем бою на 10% сильнее.",
    on = "fight", test = function(u, x) return x.role == "defense" and x.myw and x.myw.range == "melee" end,
    lines = { "Я держал этот строй… когда-то.", "Честь пережила плоть." },
    effects = { sp("damage", { id = "bfw_bg_onceknight", name = "рыцарская выучка", description = "+10% к урону в обороне.", multiply = 1.1,
      active_on = "defense" }, "melee") } },
  drowned = { name = "утопленник", fname = "утопленница", story = "утонул в болоте и встал оттуда",
    desc = "Утонул в болоте и встал оттуда: на болоте и в воде враги не видят его, пока не подойдут вплотную.",
    on = "fight", test = function(u, x) return on(u, WATER_SWAMP) end,
    lines = { "Здесь я лежал. Долго.", "Вода помнит меня." },
    effects = { ab("hides", { id = "bfw_bg_drowned", name = "из трясины", female_name = "из трясины", affect_self = true,
      description = "На болоте и в воде враги не видят этого бойца, пока не подойдут вплотную.", T.filter { T.filter_location { terrain = WATER_SWAMP } } }) } },
  -- saurians
  sunbather = { name = "согретый солнцем", fname = "согретая солнцем", story = "вырос на горячих камнях под солнцем",
    desc = "Вырос на горячих камнях: днём +10% к сопротивлению режущему и колющему урону (не выше 50%).",
    on = "fight", test = function(u, x) return day(u) end,
    lines = { "Тепло… хорошо…", "Солнце со мной, теплокровный." },
    effects = { ab("resistance", { id = "bfw_bg_sunbather", name = "тёплая чешуя", female_name = "тёплая чешуя",
      description = "Днём +10% к сопротивлению режущему и колющему урону (не выше 50%).", add = 10, max_value = 50, apply_to = "blade,pierce", affect_self = true,
      T.filter_base_value { less_than = 50 }, T.filter { T.filter_location { time_of_day = "lawful" } } }) } },
  eggthief = { name = "похититель яиц", fname = "похитительница яиц", story = "таскал яйца из драконьих гнёзд",
    desc = "Таскал яйца из драконьих гнёзд: против дрейков +10% к урону.",
    on = "fight", test = function(u, x) return x.opp_race == "drake" end,
    lines = { "Твоя мама меня не поймала. И ты не поймаешь.", "Большой, медленный." },
    effects = { sp("damage", { id = "bfw_bg_eggthief", name = "гнездовая наука", description = "+10% к урону против дрейков.", multiply = 1.1,
      T.filter_opponent { race = "drake" } }) } },
  -- dunefolk
  sandborn = { name = "дитя бурь", fname = "дитя бурь", story = "родился в песчаную бурю",
    desc = "Родился в песчаную бурю: на песке и дюнах попадает на 10% чаще.",
    on = "fight", test = function(u, x) return on(u, SAND) end,
    lines = { "Песок мне не мешает.", "Буря — моя колыбель." },
    effects = { bgaim("bfw_bg_sandborn", "песчаная сноровка", "на песке и дюнах", T.filter_self { T.filter_location { terrain = SAND } } ) } },
  waterbearer = { name = "водонос", fname = "водоноска", story = "носил воду между колодцами пустыни",
    desc = "Носил воду между колодцами пустыни и вынослив: +6 к здоровью.",
    on = "fight", test = function(u, x) return x.pre * 2 >= u.max_hitpoints and u.hitpoints * 2 < u.max_hitpoints end,
    lines = { "До колодца ещё далеко. Дойду.", "Пустыня научила терпеть." },
    effects = { hp(6) } },
}
BFW_MORE.bg_f = {
  watchman = { story = "десять лет стояла в городской страже",
    desc = "Десять лет стояла в городской страже: в замке и в деревне при защите +10% к сопротивлению режущему, колющему и крушащему урону (не выше 50%)." },
  ferryman = { story = "держала паром на большой реке", desc = "Держала паром на большой реке: на мелководье и бродах защищается на 10% лучше (не выше 70%)." },
  bounty = { story = "охотилась за головами разбойничьих атаманов",
    desc = "Охотилась за головами разбойничьих атаманов: против вражеских полководцев и бойцов 3-го уровня и выше +10% к урону." },
  shepherd = { story = "пасла овец в волчьих краях", desc = "Пасла овец в волчьих краях: против зверей и всадников попадает на 10% чаще.",
    lines = { "Волков я гоняла ещё девчонкой.", "Ну-ка, серый, иди сюда." } },
  scribe = { story = "переписывала книги в монастыре", desc = "Переписывала книги в монастыре и учится быстрее других: ей нужно на 10% меньше опыта для повышения." },
  tracker = { story = "годами выслеживала чужаков на лесной границе", desc = "Годами выслеживала конных чужаков на лесной границе: против всадников +10% к урону." },
  moonsworn = { story = "дала обет луне и сражается ради неё", desc = "Дала обет луне: ночью +10% к урону (не складывается с похожими бонусами ярости)." },
  firegrove = { story = "уцелела, когда её родная роща сгорела", desc = "Уцелела, когда её родная роща сгорела: +10% к сопротивлению огню." },
  caravan = { story = "водила караваны по равнинам", desc = "Водила караваны по равнинам: на равнине и дорогах защищается на 10% лучше (не выше 70%)." },
  tunnelwar = { story = "воевала в подземных войнах с гоблинами и троллями", desc = "Воевала в подземных войнах: под землёй +10% к урону (не складывается с похожими бонусами ярости)." },
  oathbreaker = { story = "когда-то нарушила клятву и с тех пор ищет смерти",
    desc = "Когда-то нарушила клятву и ищет смерти в бою: пока у неё меньше половины здоровья, она попадает на 10% чаще." },
  wolfnursed = { story = "в детстве потерялась и выросла в волчьей стае", desc = "Выросла в волчьей стае и загнанной дерётся злее: когда рядом два врага и больше, попадает на 10% чаще." },
  shamanchild = { story = "росла в шатре шамана среди духов", desc = "Росла в шатре шамана: +10% к сопротивлению мистическому урону и холоду." },
  drummer = { story = "била в барабан перед набегами",
    desc = "Била в барабан перед набегами и знает, когда бить: в нападении, если рядом есть союзник, +10% к урону (не складывается с похожими бонусами ярости)." },
  sneak = { story = "пролезала туда, куда не пролезет никто",
    desc = "Пролезала туда, куда не пролезет никто: когда рядом два врага и больше, защищается на 10% лучше (не выше 70%).",
    lines = { "Хи-хи, не поймаешь!", "Я маленькая, я юркая." } },
  ratcatcher = { story = "ловила крыс и змей в пещерах", desc = "Ловила крыс и змей в пещерах: против зверей и чудовищ попадает на 10% чаще." },
  stormborn = { story = "трое суток держалась на обломке мачты в шторм",
    desc = "Трое суток держалась на обломке мачты в шторм: +10% к сопротивлению холоду, замедление на неё не действует." },
  captive = { story = "годы провела в плену у людей — в бочке с водой, на потеху ярмарочной толпе", desc = "Годы провела в плену у людей, на потеху ярмарочной толпе: против людей +10% к урону." },
  onceknight = { story = "при жизни была рыцарем", desc = "При жизни была рыцарем: в обороне бьёт в ближнем бою на 10% сильнее." },
  drowned = { story = "утонула в болоте и встала оттуда", desc = "Утонула в болоте и встала оттуда: на болоте и в воде враги не видят её, пока не подойдут вплотную." },
  sunbather = { story = "выросла на горячих камнях под солнцем", desc = "Выросла на горячих камнях: днём +10% к сопротивлению режущему и колющему урону (не выше 50%)." },
  eggthief = { story = "таскала яйца из драконьих гнёзд", desc = "Таскала яйца из драконьих гнёзд: против дрейков +10% к урону.",
    lines = { "Твоя мама меня не поймала. И ты не поймаешь.", "Большой, медленный." } },
  sandborn = { story = "родилась в песчаную бурю", desc = "Родилась в песчаную бурю: на песке и дюнах попадает на 10% чаще." },
  waterbearer = { story = "носила воду между колодцами пустыни", desc = "Носила воду между колодцами пустыни и вынослива: +6 к здоровью." },
}
-- appended to the old pools (bfw_depth.lua BG_POOL); dunefolk / naga: replaced by own lists
BFW_MORE.bg_pool_add = {
  human = { "watchman", "ferryman", "bounty", "shepherd", "scribe" },        -- 6 -> 11
  elf = { "tracker", "moonsworn", "firegrove", "scribe" },                    -- 4 -> 8
  dwarf = { "caravan", "tunnelwar", "oathbreaker", "watchman" },              -- 4 -> 8
  orc = { "wolfnursed", "shamanchild", "drummer" },                           -- 4 -> 7
  goblin = { "sneak", "ratcatcher", "wolfnursed" },                           -- 4 -> 7
  merman = { "stormborn", "captive", "ferryman" },                            -- 4 -> 7
  undead = { "onceknight", "drowned", "deserter", "exile" },                  -- 3 -> 7
  lizard = { "sunbather", "eggthief", "sneak" },                              -- 4 -> 7
  other = { "shepherd", "stormborn" },                                        -- 4 -> 6
}
BFW_MORE.bg_pool_own = {
  dunefolk = { "smith", "smuggler", "convict", "deserter", "caravan", "sandborn", "waterbearer", "bounty" },
  naga = { "diver", "coast", "smuggler", "lastman", "stormborn", "captive", "sandborn" },
}

-- ===================================================================================================================
-- «Дар» II: 6 new gifts (8 -> 14). Same shape as bfw_depth.lua GIFTS: { id, name, desc, ok(u, ids), effects }.
-- The «mage leans to the ward» rule stays. ids = idset(u) of bfw_depth (abilities/specials the unit has).
-- ===================================================================================================================
BFW_MORE.gifts = {
  { id = "iron_skin", name = "железная кожа",
    desc = "Пока у бойца не больше половины здоровья, его сопротивление режущему, колющему и крушащему урону выше на 10% (не выше 60%).",
    ok = function(u, ids) return u.race ~= "mechanical" end,
    effects = { ab("resistance", { id = "bfw_gift_iron_skin", name = "железная кожа", female_name = "железная кожа",
      description = "Пока у бойца не больше половины здоровья, его сопротивление режущему, колющему и крушащему урону выше на 10% (не выше 60%).",
      add = 10, max_value = 60, apply_to = "blade,pierce,impact", affect_self = true, T.filter_base_value { less_than = 60 },
      T.filter { formula = "hitpoints * 2 <= max_hitpoints" } }) } },
  { id = "quick_hands", name = "быстрые руки",
    desc = "При защите атаки ближнего боя наносят на один удар больше, пока у бойца больше половины здоровья.",
    ok = function(u, ids)
      if u:matches { T.has_attack { special_id = "bfw_riposte" } } then return false end
      for _, a in ipairs(u.attacks) do if a.range == "melee" then return true end end
      return false
    end,
    effects = { sp("attacks", { id = "bfw_riposte", unique_id = "bfw_gift_quick_hands", name = "быстрые руки", add = 1, active_on = "defense",
      description = "При защите, пока у бойца больше половины здоровья, эта атака наносит на один удар больше. С отпором не складывается.",
      T.filter_self { formula = "hitpoints * 2 > max_hitpoints" } }, "melee") } },
  { id = "lucky", name = "везение",
    desc = "Пока у бойца полное здоровье, враги попадают по нему на 10% реже (не реже чем в 20% случаев).",
    ok = function(u, ids) return true end,
    effects = { sp("chance_to_hit", { id = "bfw_gift_lucky", name = "везение", sub = 10, apply_to = "opponent", min_value = 20,
      description = "Пока у бойца полное здоровье, враги попадают по нему на 10% реже (но не реже чем в 20% случаев).",
      T.filter_base_value { greater_than = 20 }, T.filter_self { formula = "hitpoints = max_hitpoints" } }) } },
  { id = "frost_blood", name = "холодная кровь",
    desc = "+15% к сопротивлению холоду; замедление на бойца не действует.",
    ok = function(u, ids) return u.race ~= "undead" and u.race ~= "mechanical" end,
    effects = { res { cold = -15 }, T.effect { apply_to = "status", add = "unslowable" } } },
  { id = "death_rage", name = "предсмертная ярость",
    desc = "Когда у бойца остаётся не больше четверти здоровья, он бьёт на 20% сильнее (не складывается с похожими бонусами ярости).",
    ok = function(u, ids) return true end,
    effects = { sp("damage", { id = "bfw_fury", unique_id = "bfw_gift_death_rage", name = "предсмертная ярость", multiply = 1.2,
      description = "+20% к урону, когда у бойца не больше четверти здоровья. Не складывается с похожими бонусами ярости: действует сильнейший.",
      T.filter_self { formula = "hitpoints * 4 <= max_hitpoints" } }) } },
  { id = "mentor", name = "дар наставника",
    desc = "Соседние союзники 0–1 уровня попадают в ближнем бою на 10% чаще (только пока шанс попасть ниже 80%; с муштрой не складывается).",
    ok = function(u, ids) return u.level >= 1 end,
    effects = { ab("chance_to_hit", { id = "bfw_drill", unique_id = "bfw_gift_mentor", name = "дар наставника", female_name = "дар наставника",
      description = "Соседние союзники 0–1 уровня попадают в ближнем бою на 10% чаще. Только пока шанс ниже 80%. С муштрой не складывается: действует сильнейшая.",
      add = 10, cumulative = false, affect_self = false, affect_allies = true, T.filter_base_value { less_than = 80 },
      T.affect_adjacent { T.filter { level = "0-1" } }, T.filter_student { T.filter_weapon { range = "melee" } } }) } },
}
-- the chronicle reason of the witch's gift (bfw_depth.lua WHY)
BFW_MORE.gift_why = { witch = "по слову болотной ведьмы" }

-- ===================================================================================================================
-- CHRONICLE variants: bfw.chron_v(kind, seed, vars) picks one line by hash(seed) (no RNG), fills {u} {x} {y} {n},
-- and {g:муж|жен} by the unit's gender. Same facts, different words — the old line stays as variant 1.
-- Every kind has 4–6 lines; the Hall («Чертог») reads the chronicle as is.
-- ===================================================================================================================
BFW_MORE.chron = {
  relic = { "{u} находит реликвию «{x}».", "В деревенском погребе {u} {g:отыскал|отыскала} реликвию «{x}».",
    "Староста отдаёт бойцу по имени {u} старую вещь: «{x}». «Нам она счастья не принесла».",
    "Под половицей заброшенного дома {u} {g:нашёл|нашла} «{x}».", "{u} теперь носит «{x}» — находку из деревни." },
  relic_awake = { "Реликвия «{x}» пробуждается в руках бойца по имени {u}.", "«{x}» отзывается на руку бойца по имени {u} — вещь пробудилась.",
    "В бою вокруг бойца по имени {u} что-то изменилось: «{x}» пробудилась.", "{u} {g:почувствовал|почувствовала}, как «{x}» оживает." },
  trophy = { "{u} получает трофей «{x}».", "{u} забирает у поверженного вожака «{x}».", "Над телом вражеского вожака {u} {g:поднял|подняла} «{x}».",
    "«{x}» — теперь трофей бойца по имени {u}." },
  trophy_awake = { "Трофей «{x}» пробуждается в руках бойца по имени {u}.", "Трофей «{x}» признаёт нового хозяина: {u}.", "Трофей бойца по имени {u} пробудился: «{x}»." },
  title = { "{u} получает титул «{x}».", "Армия зовёт бойца по имени {u} новым именем: «{x}».", "Слух идёт впереди армии: «{x}» — так теперь зовут бойца по имени {u}.",
    "{u} {g:заслужил|заслужила} титул «{x}»." },
  bond = { "{u} и {y} становятся побратимами.", "{u} и {y} теперь прикрывают друг друга.", "После этого боя {u} и {y} делят один котелок.",
    "{u} и {y} не раз били одного врага — и сдружились." },
  oath = { "{u} и {y} приносят клятву побратимов.", "У костра {u} и {y} клянутся стоять друг за друга до конца.", "{u} и {y} смешали кровь: клятва дана." },
  fallen = { "{g:Пал|Пала} {u} ({x}, ур. {n}).", "Армия хоронит бойца по имени {u} ({x}, ур. {n}).", "{u} ({x}, ур. {n}) больше не встанет в строй.",
    "Не стало бойца по имени {u} ({x}, ур. {n})." },
  vengeance = { "{u} мстит за павшего: {x}.", "{u} {g:отомстил|отомстила} за бойца по имени {x}.", "Долг крови уплачен: {u} — за {x}.", "Павший отомщён: {x}. Это сделал{g:|а} {u}." },
  scar = { "{u} чудом выживает и получает шрам: +10% к сопротивлению {x}.", "{u} на волосок от смерти — останется шрам (+10% к сопротивлению {x}).",
    "Лекари долго шили бойца по имени {u}. Шрам останется навсегда: +10% к сопротивлению {x}.",
    "{u} {g:выжил|выжила}, хотя не должен был{g:|а}. На память — шрам: +10% к сопротивлению {x}." },
  champion = { "{u} сражает вражеского чемпиона.", "Вражеский чемпион пал от руки бойца по имени {u}.", "{u} {g:одолел|одолела} вражеского чемпиона — армия ликует.",
    "Чемпион врага переоценил себя: {u} оказал{g:ся|ась} сильнее." },
  medal = { "{u} {g:награждён|награждена}: «{x}».", "Перед строем {u} {g:награждён|награждена} орденом: «{x}».", "Совет решил: {u} {g:награждён|награждена} — «{x}»." },
  hidden = { "{u} открывает скрытый путь: «{x}».", "{u} больше не {g:такой|такая}, как все: «{x}».", "Путь, о котором никто не знал: {u} — «{x}»." },
  hidden_crown = { "{u} {g:прошёл|прошла} скрытый путь до конца: «{x}».", "Скрытый путь бойца по имени {u} увенчан: «{x}».",
    "О таком не пишут в наставлениях: {u} — «{x}».", "{u} — «{x}». Второй раз армия не верит своим глазам." },
  bg = { "{u}: открывается прошлое — {x} ({y}).", "Оказывается, {u} {x} ({y}).", "{u} наконец рассказывает о себе: {x} ({y}).",
    "Старое прошлое догнало бойца по имени {u}: {x} ({y})." },
}

-- an option line is «label: what happens». On the phone the option list shows ~55 characters: an event whose option
-- lines are longer gets its details as bullets in the text (as DECISIONS2) and short labels in the list.
do
  local function split(o)
    local l, rest = o:match("^(.-):%s*(.+)$")
    if not l then l, rest = o:match("^(.-)%s*%((.+)%)$") end
    return l or o, rest
  end
  for _, d in ipairs(BFW_MORE.decisions) do
    local long = false
    for _, o in ipairs(d.options) do if utf8.len(o) > 55 then long = true end end
    if long then
      local bullets, labels = {}, {}
      for _, o in ipairs(d.options) do
        local l, rest = split(o)
        labels[#labels + 1] = l
        local r = rest and (rest:gsub("%.$", "")) or nil
        bullets[#bullets + 1] = "• <b>" .. l .. "</b>" .. (r and (": " .. r) or "") .. "."
      end
      local base = d.text
      d.text = function(side)
        local t = type(base) == "function" and base(side) or base
        return t .. "\n\n" .. table.concat(bullets, "\n")
      end
      d.options = labels
    end
  end
end
