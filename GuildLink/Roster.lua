local _, ns = ...

-- Snapshots the in-game guild roster (every member's name, rank, class and
-- level) so the bot can keep Discord roles in line with guild ranks,
-- including for members who demote, leave, or never upload themselves, and
-- show class and level for members who can't run the addon. Saved per guild
-- in GuildLinkDB.guildRosters; the newest snapshot from any member wins.

local function RankNames()
  local ranks = {}
  if GuildControlGetNumRanks and GuildControlGetRankName then
    for i = 1, GuildControlGetNumRanks() do
      -- GuildControlGetRankName is 1-based; roster rank indexes are 0-based.
      ranks[i - 1] = GuildControlGetRankName(i)
    end
  end
  return ranks
end

function ns.ScanGuildRoster()
  if not ns.db or not IsInGuild() or not GetNumGuildMembers or not GetGuildRosterInfo then return end
  local guildName = GetGuildInfo("player")
  local total = GetNumGuildMembers()
  if not guildName or not total or total == 0 then return end

  local members = {}
  for i = 1, total do
    -- name, rank, rankIndex, level, class, zone, note, officerNote, online, status, classFile
    local name, _, rankIndex, level, _, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
    if name and rankIndex then
      members[#members + 1] = {
        name = name,
        rankIndex = rankIndex,
        level = type(level) == "number" and level > 0 and level or nil,
        class = type(classFile) == "string" and classFile ~= "" and classFile or nil,
      }
    end
  end
  -- Only keep a complete roster: a partial one (still loading, or only
  -- online members) would look like everyone else left the guild.
  if #members ~= total then return end

  if type(ns.db.guildRosters) ~= "table" then
    ns.db.guildRosters = {}
  end
  local region
  if GetCurrentRegionName then
    local ok, r = pcall(GetCurrentRegionName)
    if ok and type(r) == "string" and r ~= "" then region = r end
  end
  ns.db.guildRosters[guildName] = {
    guild = guildName,
    region = region,
    scannedAt = time(),
    ranks = RankNames(),
    members = members,
  }
end

-- GUILD_ROSTER_UPDATE fires often; scan once it settles.
local pending = false
local function ScheduleScan()
  if pending then return end
  pending = true
  C_Timer.After(3, function()
    pending = false
    ns.ScanGuildRoster()
  end)
end

ns.RegisterEvent("GUILD_ROSTER_UPDATE", ScheduleScan)
ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
  -- Ask the server for a fresh roster; the update event follows.
  if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
    pcall(C_GuildInfo.GuildRoster)
  end
end)

-- Rosters and bank snapshots are kept per guild, so a guild a character has
-- left would linger and keep being uploaded. At login, drop those of guilds
-- none of this account's characters is in anymore.
function ns.PruneOtherGuilds()
  if not ns.db or type(ns.db.characters) ~= "table" then return end
  local current = {}
  for _, c in pairs(ns.db.characters) do
    if type(c) == "table" and type(c.guild) == "string" then current[c.guild:lower()] = true end
  end
  for _, key in ipairs({ "guildRosters", "guildBanks" }) do
    local byGuild = ns.db[key]
    if type(byGuild) == "table" then
      for guild in pairs(byGuild) do
        if type(guild) ~= "string" or not current[guild:lower()] then byGuild[guild] = nil end
      end
    end
  end
end

ns.RegisterEvent("PLAYER_LOGIN", function() ns.PruneOtherGuilds() end)
