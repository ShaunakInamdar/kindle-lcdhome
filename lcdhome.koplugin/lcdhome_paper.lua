-- Pull today's paper straight into KOReader over Wi-Fi, so it lands as a real
-- EPUB in the Morning Paper folder (no Send-to-Kindle, no Amazon conversion).
--
-- The paper is private, so it lives on the `paper` branch of the private
-- morning-paper repo and is fetched through the GitHub API with a read-only
-- token. The token is NOT in any repo: it's read from a local file on the
-- device, which you create once (see setup below). Same HTTP stack as the
-- self-updater.
--
-- One-time setup on the device:
--   create a file  koreader/settings/morning_paper_token.txt
--   containing only a GitHub fine-grained token with Contents:Read on the
--   morning-paper repo. Nothing else goes in the file.
local DataStorage = require("datastorage")
local _ = require("gettext")

local Paper = {}

-- GitHub "contents" API, raw media type: returns the file's bytes directly,
-- one host, no redirect, up to 100 MB. ?ref=paper selects the publish branch.
Paper.API = "https://api.github.com/repos/ShaunakInamdar/morning-paper/contents/paper/"
Paper.REF = "?ref=paper"
Paper.TOKEN_FILE = DataStorage:getSettingsDir() .. "/morning_paper_token.txt"

local function read_file(path, mode)
    local f = io.open(path, mode or "r")
    if not f then return nil end
    local s = f:read("*a"); f:close(); return s
end

local function write_file(path, data)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write(data); f:close(); return true
end

local function token()
    local t = read_file(Paper.TOKEN_FILE)
    return t and t:gsub("%s+", "") or nil
end

-- GET a URL with the GitHub headers. Returns body, or nil, errorstring.
local function get(url, tok, accept, timeout)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socket = require("socket")
    local socketutil = require("socketutil")
    socketutil:set_timeout(timeout or 20, 120)
    local sink = {}
    local _, code = socket.skip(0, http.request{
        url = url,
        method = "GET",
        headers = {
            ["Authorization"] = "token " .. tok,
            ["Accept"] = accept,
            ["User-Agent"] = "lcdhome-kindle",
            ["X-GitHub-Api-Version"] = "2022-11-28",
        },
        sink = ltn12.sink.table(sink),
    })
    socketutil:reset_timeout()
    if code ~= 200 then
        return nil, tostring(code)
    end
    return table.concat(sink)
end

-- Fetch today's paper into `folder`. Returns the path to open, or nil, errorstring.
-- If today's issue is already on disk, returns its path without downloading again.
function Paper.fetch(folder)
    local tok = token()
    if not tok then
        return nil, _("No access token yet — see setup.")
    end
    -- Tiny manifest first: which file is current.
    local meta, err = get(Paper.API .. "paper.json" .. Paper.REF, tok, "application/vnd.github.raw", 15)
    if not meta then
        if err == "401" or err == "403" then
            return nil, _("Access token was refused.") .. " (" .. err .. ")"
        end
        return nil, _("Couldn't reach the paper server.") .. " (" .. tostring(err) .. ")"
    end
    local name = meta:match('"file"%s*:%s*"([^"]+)"')
    if not name or name == "" then
        return nil, _("The paper server sent no file name.")
    end
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(folder, "mode") ~= "directory" then
        lfs.mkdir(folder)
    end
    local dest = folder .. "/" .. name
    if lfs.attributes(dest, "mode") == "file" then
        return dest  -- already have today's issue
    end
    -- Download the EPUB itself.
    local body, e = get(Paper.API .. "latest.epub" .. Paper.REF, tok, "application/vnd.github.raw", 60)
    if not body or #body < 1000 then
        return nil, _("Download failed.") .. " (" .. tostring(e) .. ")"
    end
    local tmp = dest .. ".part"
    if not write_file(tmp, body) then
        return nil, _("Could not save the paper.")
    end
    os.rename(tmp, dest)
    return dest
end

return Paper
