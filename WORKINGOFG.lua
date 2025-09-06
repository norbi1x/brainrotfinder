-- =========================
-- CONFIG
-- =========================
getgenv().switchDelay   = 30   -- seconds to wait before hopping again
getgenv().joinCooldown  = 8    -- seconds to wait after join before first hop
getgenv().maxPages      = 6    -- how many pages of servers to scan (100 per page)
getgenv().minOpenSlots  = 1    -- require at least this many free slots
getgenv().avoidRecentN  = 40   -- remember the last N servers and avoid them (to reduce loops)
getgenv().targetPlaceId = game.PlaceId -- set a specific placeId if you want, else current

-- =========================
-- SERVICES
-- =========================
local HttpService       = game:GetService("HttpService")
local TeleportService   = game:GetService("TeleportService")
local Players           = game:GetService("Players")
local LocalPlayer       = Players.LocalPlayer

-- =========================
-- RECENT SERVER RING BUFFER
-- =========================
local recent = {}
local function remember(jobId)
    if not jobId then return end
    table.insert(recent, jobId)
    if #recent > getgenv().avoidRecentN then
        table.remove(recent, 1)
    end
end
local function isRecent(jobId)
    for _, id in ipairs(recent) do
        if id == jobId then return true end
    end
    return false
end
remember(game.JobId) -- remember current one

-- =========================
-- WORLD READINESS (optional)
-- =========================
local function waitForWorldReady(timeout)
    local deadline = os.clock() + (timeout or getgenv().joinCooldown)
    repeat
        local ok = workspace ~= nil
        if ok then
            local plots = workspace:FindFirstChild("Plots")
            if plots and #plots:GetChildren() > 0 then
                return true
            end
        end
        task.wait(0.25)
    until os.clock() > deadline
    return true -- continue anyway after timeout
end

-- =========================
-- SERVER LIST FETCH (defensive)
-- =========================
local function getServerPage(placeId, cursor)
    local base = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(placeId)
    local url  = cursor and (base .. "&cursor=" .. HttpService:UrlEncode(cursor)) or base

    local okBody, body = pcall(function()
        return game:HttpGet(url)
    end)
    if not okBody or type(body) ~= "string" or body == "" then
        return { jobs = {}, next = nil }
    end

    local okJson, decoded = pcall(function()
        return HttpService:JSONDecode(body)
    end)
    if not okJson or type(decoded) ~= "table" then
        return { jobs = {}, next = nil }
    end

    local list = decoded.data
    if type(list) ~= "table" then list = {} end

    local jobs = {}
    for _, srv in ipairs(list) do
        local id         = srv and srv.id
        local playing    = (srv and tonumber(srv.playing)) or 0
        local maxPlayers = (srv and tonumber(srv.maxPlayers)) or math.huge

        if type(id) == "string"
            and id ~= game.JobId
            and (maxPlayers - playing) >= getgenv().minOpenSlots
            and not isRecent(id)
        then
            table.insert(jobs, id)
        end
    end

    return { jobs = jobs, next = decoded.nextPageCursor }
end

local function collectServers(placeId)
    local all = {}
    local cursor = nil
    local pages = 0
    repeat
        local page = getServerPage(placeId, cursor)
        for _, id in ipairs(page.jobs) do table.insert(all, id) end
        cursor = page.next
        pages += 1
    until cursor == nil or pages >= getgenv().maxPages
    return all
end

-- =========================
-- HOP
-- =========================
local function hopToRandomServer()
    local placeId = getgenv().targetPlaceId
    local choices = collectServers(placeId)

    if #choices == 0 then
        warn("⚠️ No suitable servers found right now; will retry after delay.")
        return
    end

    local targetId = choices[math.random(1, #choices)]
    remember(targetId)

    warn("🔄 Hopping to server:", targetId)
    task.wait(0.75) -- small grace period for UI/cleanup

    local ok, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(placeId, targetId, LocalPlayer)
    end)
    if not ok then
        warn("Teleport failed:", err)
    end
end

-- =========================
-- MAIN LOOP
-- =========================
task.spawn(function()
    -- Allow map/client modules to initialize after a join
    waitForWorldReady(getgenv().joinCooldown)

    while true do
        -- Optional: do anything you want here before hopping (scan, webhook, etc.)
        -- print("Preparing to hop...")

        print(("⌛ Waiting %ds before hopping..."):format(getgenv().switchDelay))
        task.wait(getgenv().switchDelay)
        hopToRandomServer()
        -- If teleport fails, loop continues and tries again after the next delay
    end
end)
