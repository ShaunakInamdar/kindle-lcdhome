local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local Draw = require("lcdhome_draw")
local Screen = Device.screen

local DAYS = { "SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT" }
local MONTHS = { "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC" }

-- Central European time with EU daylight saving, computed from UTC so it needs no
-- zoneinfo files and stays correct across the spring/autumn change. Set `utc_offset`
-- (minutes) on the widget to pin it to a fixed zone instead.
local function dow(y, m, d)  -- 0 = Sunday (Sakamoto)
    local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
    if m < 3 then y = y - 1 end
    return (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + t[m] + d) % 7
end

local function eu_offset(t)
    local u = os.date("!*t", t)
    local spring, autumn = 31 - dow(u.year, 3, 31), 31 - dow(u.year, 10, 31)
    local summer
    if u.month < 3 or u.month > 10 then summer = false
    elseif u.month > 3 and u.month < 10 then summer = true
    elseif u.month == 3 then summer = u.day > spring or (u.day == spring and u.hour >= 1)
    else summer = u.day < autumn or (u.day == autumn and u.hour < 1) end
    return summer and 7200 or 3600
end

local Home = InputContainer:extend{
    name = "lcdhome_screen",
    covers_fullscreen = true,
    items = nil,      -- { {label=, state=function, action=function}, ... }
    on_menu = nil,
}

function Home:init()
    local w, h = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = w, h = h }
    -- Laid out for a 600x800 screen, scaled to whatever this is
    local s = math.min(w / 600, h / 800)
    local function px(n) return math.floor(n * s + 0.5) end
    self.px = px
    self.left, self.right = px(38), w - px(38)
    self.head = { y = px(30), h = px(42) }
    self.date = { y = px(80), h = px(62) }
    self.time = { y = px(142), h = px(178) }
    self.list_y = px(332)
    self.row_h = math.floor((h - px(26) - self.list_y) / math.max(#self.items, 6))
    self.time_box = Geom:new{ x = self.left, y = self.head.y, w = self.right - self.left, h = self.list_y - self.head.y }
    self.ges_events = {
        TapHome = { GestureRange:new{ ges = "tap", range = self.dimen } },
        SwipeHome = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.tick = function() self:onTick() end
end

function Home:now()
    local t = os.time()
    return os.date("!*t", t + (self.utc_offset and self.utc_offset * 60 or eu_offset(t)))
end

function Home:paintTo(bb, x, y)
    local px, black = self.px, Blitbuffer.COLOR_BLACK
    local left, width = self.left, self.right - self.left
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    Draw.bezel(bb, px(8), px(8), self.dimen.w - px(16), self.dimen.h - px(16), px(18), px(2), black)
    Draw.bezel(bb, px(15), px(15), self.dimen.w - px(30), self.dimen.h - px(30), px(16), px(4), black)

    -- battery gauge: 40 ticks
    local powerd = Device:getPowerDevice()
    local charge = powerd:getCapacity()
    local small = px(2)
    Draw.text(bb, "0", left, self.head.y + px(10), small, black)
    local gauge_x, pitch = left + px(20), px(7)
    for i = 0, 39 do
        local on = i < math.floor(charge * 0.4 + 0.5)
        if on then
            bb:paintRect(gauge_x + i * pitch, self.head.y + px(4), px(4), px(26), black)
        else  -- an empty tick is just a dot at the foot
            bb:paintRect(gauge_x + i * pitch, self.head.y + px(27), px(4), px(3), black)
        end
    end
    Draw.text(bb, "100", gauge_x + 40 * pitch + px(6), self.head.y + px(10), small, black)
    local status = powerd:isCharging() and "CHARGING" or (NetworkMgr:isWifiOn() and "WIFI" or "")
    Draw.text(bb, status, self.right - Draw.textWidth(status, small), self.head.y + px(10), small, black)
    bb:paintRect(left, self.head.y + self.head.h, width, px(2), black)

    local now = self:now()
    local day = string.format("%s %d %s", DAYS[now.wday], now.day, MONTHS[now.month])
    Draw.text(bb, day, left, self.date.y + px(9), px(6), black)
    bb:paintRect(left, self.date.y + self.date.h - px(6), width, px(2), black)

    self.shown_minute = now.min
    Draw.clock(bb, string.format("%02d:%02d", now.hour, now.min), left, self.time.y + px(6), width, self.time.h - px(16), black)
    bb:paintRect(left, self.list_y - px(4), width, px(3), black)

    local dot = px(6)
    for i, item in ipairs(self.items) do
        local ry = self.list_y + (i - 1) * self.row_h
        Draw.text(bb, item.label, left, ry + math.floor((self.row_h - 7 * dot) / 2), dot, black)
        local state = item.state and item.state() or nil
        if state then
            local d = px(3)
            Draw.text(bb, state, self.right - Draw.textWidth(state, d), ry + math.floor((self.row_h - 7 * d) / 2), d, black)
        end
        if i < #self.items then
            bb:paintRect(left, ry + self.row_h - 1, width, px(1), black)
        end
    end
end

function Home:schedule()
    UIManager:unschedule(self.tick)
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.tick)
end

function Home:onTick()
    -- Only redraw when nothing is open on top, and flash clean once an hour
    if UIManager:getTopmostVisibleWidget() == self and self:now().min ~= self.shown_minute then
        if self:now().min == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui", self.time_box)
        end
    end
    self:schedule()
end

function Home:onShow()
    UIManager:setDirty(self, "full")
    self:schedule()
    return true
end

function Home:onSuspend()
    UIManager:unschedule(self.tick)
end

function Home:onResume()
    UIManager:setDirty(self, "full")
    self:schedule()
end

function Home:onCloseWidget()
    UIManager:unschedule(self.tick)
end

function Home:refresh(full)
    UIManager:setDirty(self, full and "full" or "ui")
end
Home.onNetworkConnected = Home.refresh
Home.onNetworkDisconnected = Home.refresh
Home.onCharging = Home.refresh
Home.onNotCharging = Home.refresh

function Home:onTapHome(_, ges)
    if ges.pos.y < self.list_y then
        self.on_menu()
        return true
    end
    local item = self.items[math.floor((ges.pos.y - self.list_y) / self.row_h) + 1]
    if item then item.action() end
    return true
end

function Home:onSwipeHome(_, ges)
    if ges.direction == "south" then self.on_menu() end
    return true
end

return Home
