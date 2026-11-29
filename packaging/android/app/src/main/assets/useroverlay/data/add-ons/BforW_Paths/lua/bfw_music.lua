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
