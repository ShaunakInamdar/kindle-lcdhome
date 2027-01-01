--[[
A digital-watch style home screen for KOReader.

Tap a row to open it. Tap the clock, or swipe down, for KOReader's own menu.
PAPER, ARTICLES, BOOKS and HISTORY open a pop-up list that sits on top of the
clock, so closing the list (the X, or the back gesture) always returns you here.
]]
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local Screen = Device.screen

local HOME = Device:isKindle() and "/mnt/us/documents" or (Device.home_dir or ".")
-- Folders the shortcuts look in; created the first time they're needed.
local PAPERS = HOME .. "/Morning Paper"
local ARTICLES = HOME .. "/Articles"

-- Everything KOReader can open. Anything else in a folder is hidden from the list.
local READABLE = {
    epub = true, pdf = true, mobi = true, azw = true, azw3 = true, cbz = true, cbr = true,
    fb2 = true, djvu = true, txt = true, html = true, htm = true, xhtml = true, rtf = true,
    zip = true, doc = true, docx = true, md = true, prc = true, chm = true,
}

local LCDHome = WidgetContainer:extend{
    name = "lcdhome",
    is_doc_only = false,
}

function LCDHome:init()
    Dispatcher:registerAction("lcdhome_show", {
        category = "none", event = "ShowLCDHome", title = _("LCD home screen"), filemanager = true,
    })
    -- Plugins also load inside an open book; this home screen belongs to the file browser only.
    if self.ui.document then return end
    self.ui.menu:registerToMainMenu(self)
    if G_reader_settings:nilOrTrue("lcdhome_autostart") then
        UIManager:nextTick(function() self:onShowLCDHome() end)
    end
end

function LCDHome:addToMainMenu(menu_items)
    menu_items.lcdhome = {
        text = _("LCD home screen"),
        sorting_hint = "more_tools",
        sub_item_table = {
            { text = _("Show it now"), callback = function() self:onShowLCDHome() end },
            {
                text = _("Show it when KOReader starts and when a book closes"),
                checked_func = function() return G_reader_settings:nilOrTrue("lcdhome_autostart") end,
                callback = function() G_reader_settings:flipNilOrTrue("lcdhome_autostart") end,
            },
        },
    }
end

local function say(text)
    UIManager:show(InfoMessage:new{ text = text })
end

function LCDHome:hide()
    if self.screen then
        UIManager:close(self.screen)
        self.screen = nil
    end
end

-- Open a book: the reader takes over, so the clock and any open list fall away with it.
function LCDHome:open(file)
    if file and lfs.attributes(file, "mode") == "file" then
        self:hide()
        self.ui:openFile(file)
        return true
    end
    return false
end

-- A pop-up list shown ON TOP of the clock. Closing it (X / back) reveals the clock again.
function LCDHome:showList(title, items)
    if #items == 0 then
        items = { { text = _("Nothing here yet."), callback = function() end } }
    end
    UIManager:show(Menu:new{
        title = title,
        item_table = items,
        is_popout = false,
        covers_fullscreen = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
    })
end

-- List a folder's readable files (newest first) and its sub-folders. Folders open
-- another list on top, so the back gesture walks you back out to the clock.
function LCDHome:browse(title, folder)
    if lfs.attributes(folder, "mode") ~= "directory" then
        lfs.mkdir(folder)
    end
    local folders, files = {}, {}
    if lfs.attributes(folder, "mode") == "directory" then
        for name in lfs.dir(folder) do
            if name:sub(1, 1) ~= "." then
                local path = folder .. "/" .. name
                local attr = lfs.attributes(path)
                if attr and attr.mode == "directory" and not name:lower():match("%.sdr$") then
                    folders[#folders + 1] = { name = name, path = path }
                elseif attr and attr.mode == "file" then
                    local ext = name:lower():match("%.([%w]+)$")
                    if ext and READABLE[ext] then
                        files[#files + 1] = { name = name, path = path, time = attr.modification or 0 }
                    end
                end
            end
        end
    end
    table.sort(folders, function(a, b) return a.name:lower() < b.name:lower() end)
    table.sort(files, function(a, b) return a.time > b.time end)
    local items = {}
    for _, f in ipairs(folders) do
        items[#items + 1] = { text = f.name .. "/", callback = function() self:browse(f.name, f.path) end }
    end
    for _, f in ipairs(files) do
        items[#items + 1] = { text = f.name, callback = function() self:open(f.path) end }
    end
    self:showList(title, items)
end

function LCDHome:latestPaper()
    local newest, newest_time
    if lfs.attributes(PAPERS, "mode") == "directory" then
        for name in lfs.dir(PAPERS) do
            if name:lower():match("%.epub$") then
                local path = PAPERS .. "/" .. name
                local time = lfs.attributes(path, "modification")
                if time and (not newest_time or time > newest_time) then
                    newest, newest_time = path, time
                end
            end
        end
    end
    return newest
end

-- Pull today's issue over Wi-Fi (into PAPERS), then open it. If the download
-- can't happen (offline, no token), fall back to the newest copy already on disk.
function LCDHome:openPaper()
    local NetworkMgr = require("ui/network/manager")
    local function fetch_then_open()
        UIManager:show(InfoMessage:new{ text = _("Fetching today's paper…"), timeout = 2 })
        UIManager:nextTick(function()
            local path, err = require("lcdhome_paper").fetch(PAPERS)
            if not self:open(path or self:latestPaper()) then
                self:browse(_("Morning Paper"), PAPERS)
                if err then say(err) end
            end
        end)
    end
    if NetworkMgr:isConnected() then
        fetch_then_open()
    elseif self:latestPaper() then
        -- Offline but an earlier issue is here: open it rather than stalling on Wi-Fi.
        self:open(self:latestPaper())
    else
        -- Nothing local yet: bring Wi-Fi up, then fetch.
        NetworkMgr:runWhenConnected(fetch_then_open)
    end
end

function LCDHome:showHistory()
    local items = {}
    for _, v in ipairs(require("readhistory").hist) do
        if v.file and lfs.attributes(v.file, "mode") == "file" then
            items[#items + 1] = { text = v.file:gsub(".*/", ""), callback = function() self:open(v.file) end }
        end
    end
    self:showList(_("Recently read"), items)
end

function LCDHome:items()
    local ssh = self.ui.SSH
    local items = {
        { label = "PAPER", action = function() self:openPaper() end },
        { label = "ARTICLES", action = function() self:browse(_("Articles"), ARTICLES) end },
        { label = "BOOKS", action = function() self:browse(_("Books"), HOME) end },
        { label = "CONTINUE", action = function()
            local last = require("readhistory").hist[1]
            if not self:open(last and last.file) then say(_("Nothing opened yet.")) end
        end },
        { label = "HISTORY", action = function() self:showHistory() end },
    }
    items[#items + 1] = {
        label = "UPDATE",
        action = function()
            local Update = require("lcdhome_update")
            local InfoMessage = require("ui/widget/infomessage")
            UIManager:show(InfoMessage:new{ text = _("Checking for an update…"), timeout = 1 })
            UIManager:nextTick(function()
                local result, err = Update.run(self.path)
                if result == "updated" then
                    UIManager:show(ConfirmBox:new{
                        text = _("Updated. Restart KOReader now to apply it?"),
                        ok_text = _("Restart"),
                        ok_callback = function() UIManager:broadcastEvent(Event:new("Restart")) end,
                    })
                elseif result == "uptodate" then
                    say(_("Already up to date."))
                else
                    say(err or _("Update failed."))
                end
            end)
        end,
    }
    if ssh then
        items[#items + 1] = {
            label = "SSH",
            state = function() return ssh:isRunning() and "ON" or "OFF" end,
            action = function()
                ssh:onToggleSSHServer()
                if self.screen then self.screen:refresh(true) end
            end,
        }
    else
        items[#items + 1] = { label = "SLEEP", action = function()
            UIManager:broadcastEvent(Event:new("RequestSuspend"))
        end }
    end
    return items
end

function LCDHome:onShowLCDHome()
    if self.closed then return true end
    self:hide()
    local Home = require("lcdhome_screen")
    self.screen = Home:new{
        items = self:items(),
        on_menu = function() self.ui.menu:onShowMenu() end,
    }
    UIManager:show(self.screen)
    return true
end

-- The file browser is tearing down (e.g. a book is opening): drop the clock with it.
function LCDHome:onCloseWidget()
    self.closed = true
    self:hide()
end

return LCDHome
