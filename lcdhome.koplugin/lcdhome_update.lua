-- Self-update: fetch the latest plugin files from a public repo over the Kindle's
-- own Wi-Fi and write them in place. KOReader's socket.http handles https (its own
-- OTA updater uses the same stack). A download that fails leaves the current files
-- untouched: everything is fetched to .new first and only swapped in if all succeed.
local _ = require("gettext")

local Update = {}

-- Raw base of the PUBLIC plugin repo (no token needed). Trailing slash required.
Update.BASE = "https://raw.githubusercontent.com/ShaunakInamdar/kindle-lcdhome/main/lcdhome.koplugin/"
Update.FILES = { "_meta.lua", "lcdhome_draw.lua", "lcdhome_screen.lua", "lcdhome_paper.lua", "main.lua", "lcdhome_update.lua", "VERSION" }

local function fetch(url, timeout)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socket = require("socket")
    local socketutil = require("socketutil")
    socketutil:set_timeout(timeout or 20, 60)
    local sink = {}
    local code = socket.skip(1, http.request{ url = url, method = "GET", sink = ltn12.sink.table(sink) })
    socketutil:reset_timeout()
    if code ~= 200 then
        return nil, tostring(code)
    end
    return table.concat(sink)
end

local function read_file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a"); f:close(); return s
end

local function write_file(path, data)
    local f = io.open(path, "w")
    if not f then return false end
    f:write(data); f:close(); return true
end

-- Returns: "updated" | "uptodate" | nil,errormessage
function Update.run(dir)
    local remote_version, err = fetch(Update.BASE .. "VERSION", 15)
    if not remote_version then
        return nil, _("Couldn't reach the update server.") .. " (" .. err .. ")"
    end
    local have = (read_file(dir .. "/VERSION") or ""):gsub("%s+$", "")
    if have ~= "" and have == remote_version:gsub("%s+$", "") then
        return "uptodate"
    end
    -- Fetch everything to .new first.
    local staged = {}
    for _i, name in ipairs(Update.FILES) do
        local body, e = fetch(Update.BASE .. name)
        if not body or #body < 2 then
            return nil, _("Download failed: ") .. name .. " (" .. tostring(e) .. ")"
        end
        staged[name] = body
    end
    -- All good: write them in place.
    for name, body in pairs(staged) do
        if not write_file(dir .. "/" .. name .. ".new", body) then
            return nil, _("Could not write: ") .. name
        end
    end
    for name in pairs(staged) do
        os.rename(dir .. "/" .. name .. ".new", dir .. "/" .. name)
    end
    return "updated"
end

return Update
