-- BforW: optional background music from the "UMC Music Book 01..13" resource add-ons (add-on server ids
-- UMC_Music_Book_01 .. UMC_Music_Book_13, tracks in <id>/music/*.ogg). Loaded after bfw_tdg.lua (preload).
--   * at turn 1 of a real battle a few book tracks are APPENDED to the scenario's own playlist
--     ([music] append=yes, never immediate, the playlist is never replaced)
--   * a later non-append [music] of the campaign (boss, cutscene, story moment) clears the playlist,
--     and the book tracks go with it
--   * the choice is a pure hash of campaign + scenario id: no synced random, no WML variables,
--     nothing that touches the game state, so books installed on one machine only cannot cause OOS
-- The tracks are named by their path from the user data dir ("data/add-ons/<id>/music/x.ogg"): the engine's
-- binary path lookup falls back to the user data dir itself, so no [binary_path] for the books is needed,
-- and book files can never shadow mainline tracks of the same name.
if not bfw then return end

-- how many book tracks are appended per battle (the player's cap is 10)
local TRACKS = 10

local BOOKS = 13
local cache            -- per Lua session: { { id = ..., tracks = { "data/add-ons/...", ... } }, ... }

local function log_err(msg) pcall(wesnoth.log, "error", "BforW music: " .. tostring(msg), true) end

local function fs() return rawget(_G, "filesystem") end

-- names in a directory: dirs (first t.ndirs entries) and files
local function list_dir(path)
  local f = fs()
  if not (f and f.have_file and f.read_file) or not f.have_file(path) then return {}, {} end
  local ok, t = pcall(f.read_file, path)
  if not ok or type(t) ~= "table" then return {}, {} end
  local nd = tonumber(t.ndirs) or 0
  local dirs, files = {}, {}
  for i, n in ipairs(t) do
    if i <= nd then dirs[#dirs + 1] = n else files[#files + 1] = n end
  end
  table.sort(dirs) table.sort(files)
  return dirs, files
end

local function scan()
  if cache then return cache end
  cache = {}
  for i = 1, BOOKS do
    local id = string.format("UMC_Music_Book_%02d", i)
    local base = "~add-ons/" .. id .. "/music"
    local tracks = {}
    local function add(sub, names)
      for _, n in ipairs(names) do
        if n:lower():sub(-4) == ".ogg" then
          tracks[#tracks + 1] = "data/add-ons/" .. id .. "/music/" .. sub .. n
        end
      end
    end
    local dirs, files = list_dir(base)
    add("", files)
    for _, d in ipairs(dirs) do                       -- one level of sub-folders, if a book has them
      local _, sf = list_dir(base .. "/" .. d)
      add(d .. "/", sf)
    end
    if #tracks > 0 then cache[#cache + 1] = { id = id, tracks = tracks } end
  end
  return cache
end

local function track_total(books)
  local n = 0
  for _, b in ipairs(books) do n = n + #b.tracks end
  return n
end

-- 31-bit string hash and LCG: same numbers on every machine
local function hash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483648 end
  return h
end
local function lcg(x) return (x * 1103515245 + 12345) % 2147483648 end

local function no_battle()
  if wesnoth.scenario.id == "00_The_Great_Continent" then return true end
  return #wesnoth.units.find_on_map { wml.tag.filter_side { wml.tag.enemy_of { side = 1 } } } == 0
end

local function campaign_id()
  local ok, c = pcall(function() return wesnoth.scenario.campaign end)
  return (ok and type(c) == "table" and c.id) and tostring(c.id) or ""
end

-- the deterministic pick: books in a hash-shuffled order, then round-robin over them,
-- one hash-chosen track per book per round, so the tracks come from as many books as possible
function bfw.music_pick(seed_text, books, count)
  local x = hash(seed_text)
  local order = {}
  for i = 1, #books do order[i] = books[i] end
  for i = #order, 2, -1 do
    x = lcg(x)
    local j = x % i + 1
    order[i], order[j] = order[j], order[i]
  end
  local picked, used = {}, {}
  local total = track_total(books)
  count = math.min(count, total)
  local round = 0
  while #picked < count and round < total do
    round = round + 1
    for _, b in ipairs(order) do
      if #picked >= count then break end
      local left = {}
      for _, t in ipairs(b.tracks) do if not used[t] then left[#left + 1] = t end end
      if #left > 0 then
        x = lcg(x)
        local t = left[x % #left + 1]
        used[t] = true
        picked[#picked + 1] = t
      end
    end
  end
  return picked
end

function bfw.music_turn1()
  local books = scan()
  if #books == 0 then return end
  local st = wesnoth.scenario.type
  if st ~= "scenario" and st ~= "multiplayer" then return end
  if no_battle() then return end
  local ml = wesnoth.audio and wesnoth.audio.music_list
  if not ml then return end
  local all = ml.all or {}
  if #all == 0 then return end                       -- the scenario wants no music at all
  local have = {}
  for _, m in ipairs(all) do
    local n = tostring(m.name or "")
    if n:find("silence", 1, true) then return end    -- explicit silence is a story choice
    have[n] = true
  end
  local f = fs()
  local seed = campaign_id() .. "/" .. tostring(wesnoth.scenario.id) .. "#turn1"
  local added = 0
  for _, name in ipairs(bfw.music_pick(seed, books, TRACKS)) do
    if not have[name] and (not (f and f.have_asset) or f.have_asset("music", name)) then
      local ok, e = pcall(wesnoth.wml_actions.music, { name = name, append = true })
      if ok then added = added + 1 else log_err(e) end
    end
  end
  bfw._music_added = added
end

-- one line for «Штаб → Справка» (the same menu items on every machine: only the intro text changes)
function bfw.help_note()
  local books = scan()
  if #books == 0 then return "" end
  return "\n\n<span size='small'>Музыка: сборники UMC Music Book — " .. #books .. " из " .. BOOKS
    .. ", мелодий в них: " .. track_total(books) .. ". В каждом бою к музыке кампании добавляется до " .. TRACKS
    .. " из них; особая музыка сюжета их сменяет.</span>"
end

-- ---- step sounds for every unit on the map (patch 0087) -------------------------------------------------------------
-- One step sound per real step for EVERY unit on the map: mainline, campaign and the mod's own types. Until 0087 gen
-- step_sound put a sound layer only into the mod types' [movement_anim]s, so a campaign army (Spearman, Elvish Fighter,
-- Horseman ...) never made a sound, and the anim layer doubled in real moves (the anim runs on while the engine fires
-- the hex events between steps: 9 sounds for 5 hexes). Now gen adds no layer (STEP_SND_ANIM = False) and the engine's
-- «exit hex» event (fired for every step of a real move, right before the step is animated) plays one variant of
-- bforw/move/move-<gait>[-<surface>]-1..3.ogg. Gait: gen step_gait; surface: the step dust's terrain branches, of the
-- hex being left (grass/mud, snow, sand, shallow water, else stone). A type whose movement anim has a frame sound of
-- its own is left to it. It runs as the global game_events.on_event callback, not as an event handler: no handler
-- fires, nothing is written (undo stays possible, no WML variable, no synced random: the engine's pick_one draws the
-- variant from its unsynced generator), so replays and MP stay in sync. Silent when the move is not shown: skipped
-- replays, «skip AI moves», both hexes fogged for the viewing side, an enemy the viewer cannot see, teleports.
-- Scripted [move_unit] (move_unit_fake) fires no hex events: cutscene walks are silent, as in mainline.
do
  local DIR = "bforw/move/"
  local SURF = {
    { "stone", "*^B*" },   -- vq2 Д2: a bridge is a dry road step (no splash, no plash), whatever runs under it
    { "grass", "G*,G*^*,Hh,Hh^*,Re,Re^*,Rb,Rb^*,Rd,Rd^*,Tb,Tb^*,Sm,Sm^*" },
    { "snow", "A*,A*^*,Ha*,Ha*^*,Ms*,Ms*^*" },
    { "sand", "D*,D*^*,Hd*,Hd*^*" },
    { "water", "Ww,Ww^*,Wwt,Wwt^*,Wwg,Wwg^*,Wwr,Wwr^*,Wwf,Wwf^*,Ss,Ss^*" },
  }
  local WATER = "!,*^B*,!,W*,W*^*,S*,S*^*"   -- swimmers on a bridge take their land gait
  local tinfo, surf_cache, swim_cache = {}, {}, {}

  -- (gait, land gait for swimmers or nil): gen.py step_gait
  local function gait_of(tid, race, mt)
    local low = tid:lower()
    if mt:find("fly", 1, true) or mt:find("glide", 1, true) or race == "bats" or race == "raven" or race == "gryphon" then
      return (race == "drake" or race == "gryphon" or race == "monster") and "wing-big" or "wing"
    end
    if mt:find("float", 1, true) or mt:find("spirit", 1, true) then return "ghost" end
    if mt == "ship" then return "swim" end
    if mt == "swimmer" or mt == "naga" or mt == "deepsea" then return "swim", (mt ~= "deepsea") and "slither" or nil end
    if race == "undead" and mt == "undeadfoot" then return low:find("rider", 1, true) and "hoof" or "bone" end
    if mt == "mounted" or mt == "dunehorse" or mt == "dunearmoredhorse" or race == "horse" then return "hoof" end
    if race == "wolf" or mt == "beastfoot" then return "paw" end
    if race == "troll" or race == "ogre" or race == "wose" or race == "drake" or mt == "largefoot" or mt == "treefolk"
        or low:find("golem", 1, true) then return "heavy" end
    if race == "dwarf" or mt:find("armored", 1, true) then return "armor" end
    if race == "lizard" or race == "naga" then return "slither" end
    return "foot"
  end

  -- a frame sound anywhere in an anim (the mod's bfw_snd layer, a core flapping sound ...)
  local function anim_sound(cfg)
    for k, v in pairs(cfg) do
      if type(k) == "string" then
        if k:sub(-5) == "sound" and tostring(v) ~= "" then return true end
      elseif type(v) == "table" and type(v[2]) == "table" and anim_sound(v[2]) then
        return true
      end
    end
    return false
  end

  -- per type: false (has its own movement sounds / unknown) or { gait, land }
  local function type_info(tid)
    local i = tinfo[tid]
    if i ~= nil then return i end
    i = false
    local ut = wesnoth.unit_types[tid]
    if ut then
      local c = ut.__cfg
      local own = false
      for _, a in ipairs(wml.child_array(c, "movement_anim")) do own = own or anim_sound(a) end
      for _, a in ipairs(wml.child_array(c, "animation")) do
        if tostring(a.apply_to or ""):find("movement", 1, true) then own = own or anim_sound(a) end
      end
      if not own then
        local g, land = gait_of(tostring(tid), tostring(c.race or ""), tostring(c.movement_type or ""))
        i = { gait = g, land = land }
      end
    end
    tinfo[tid] = i
    return i
  end

  local function surface(loc)
    local code = wesnoth.current.map[loc]
    local s = surf_cache[code]
    if s == nil then
      s = "stone"
      for _, p in ipairs(SURF) do
        if wesnoth.map.matches(loc, { terrain = p[2] }) then s = p[1] break end
      end
      surf_cache[code] = s
    end
    return s
  end

  local function is_water(loc)
    local code = wesnoth.current.map[loc]
    local w = swim_cache[code]
    if w == nil then w = wesnoth.map.matches(loc, { terrain = WATER }) swim_cache[code] = w end
    return w
  end

  local function shown(u, a, b)
    if wesnoth.interface.is_skipping_messages() then return false end
    -- The game Lua kernel has no wesnoth.preferences table. Follow the engine animation policy.
    local skipping = wesnoth.interface.is_skipping_actions
    if skipping and skipping() then return false end
    local vs = wesnoth.interface.get_viewing_side()
    if vs and vs > 0 and vs <= #wesnoth.sides then
      if wesnoth.sides.is_fogged(vs, a) and wesnoth.sides.is_fogged(vs, b) then return false end
      if wesnoth.sides.is_enemy(u.side, vs) and not u:matches { wml.tag.filter_vision { side = vs } } then return false end
    end
    return true
  end

  function bfw.step_sound_for(u, a)
    local i = type_info(u.type)
    if not i then return nil end
    local g = i.gait
    if g == "swim" and i.land and not is_water(a) then g = i.land end
    local n = (g == "swim" or g == "wing" or g == "wing-big" or g == "ghost") and ("move-" .. g)
      or ("move-" .. g .. "-" .. surface(a))
    return DIR .. n .. "-1.ogg," .. DIR .. n .. "-2.ogg," .. DIR .. n .. "-3.ogg"
  end

  local function on_exit_hex()
    local ec = wesnoth.current.event_context
    if not (ec and ec.x1 and ec.x2) then return end
    local a, b = { ec.x1, ec.y1 }, { ec.x2, ec.y2 }
    if wesnoth.map.distance_between(a, b) ~= 1 then return end     -- teleport: no step
    -- The path can cross an ally. Keep the actual mover for gait and the path hex for terrain.
    local u = wesnoth.units.get(ec.unit_x or a[1], ec.unit_y or a[2])
    if not u then return end
    local snd = bfw.step_sound_for(u, a)
    if snd and shown(u, a, b) then wesnoth.audio.play(snd) end
  end

  -- the engine's game_events table answers a missing callback with a no-op (the mock engine errors): read it guarded
  local okp, prev = pcall(function() return wesnoth.game_events.on_event end)
  if not okp then prev = nil end
  if not rawget(_G, "BFW_STEP_SND_HOOK") then
    BFW_STEP_SND_HOOK = true
    wesnoth.game_events.on_event = function(name)
      if prev then prev(name) end
      if name == "exit hex" or name == "exit_hex" then
        local ok, e = pcall(on_exit_hex)
        if not ok then log_err("step sound: " .. tostring(e)) end
      end
    end
  end
end
