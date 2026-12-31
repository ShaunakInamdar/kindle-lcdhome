-- Everything on screen is made of filled rectangles: no fonts to load, and hard edges suit e-ink.
local Draw = {}

-- 5x7 capitals, one number per row, leftmost dot = 16
local GLYPHS = {
    A={14,17,17,31,17,17,17}, B={30,17,17,30,17,17,30}, C={14,17,16,16,16,17,14}, D={30,17,17,17,17,17,30},
    E={31,16,16,30,16,16,31}, F={31,16,16,30,16,16,16}, G={14,17,16,23,17,17,15}, H={17,17,17,31,17,17,17},
    I={14,4,4,4,4,4,14}, J={7,2,2,2,2,18,12}, K={17,18,20,24,20,18,17}, L={16,16,16,16,16,16,31},
    M={17,27,21,21,17,17,17}, N={17,25,21,19,17,17,17}, O={14,17,17,17,17,17,14}, P={30,17,17,30,16,16,16},
    Q={14,17,17,17,21,18,13}, R={30,17,17,30,20,18,17}, S={15,16,16,14,1,1,30}, T={31,4,4,4,4,4,4},
    U={17,17,17,17,17,17,14}, V={17,17,17,17,17,10,4}, W={17,17,17,21,21,27,17}, X={17,17,10,4,10,17,17},
    Y={17,17,10,4,4,4,4}, Z={31,1,2,4,8,16,31},
    ["0"]={14,17,19,21,25,17,14}, ["1"]={4,12,4,4,4,4,14}, ["2"]={14,17,1,6,8,16,31}, ["3"]={14,17,1,6,1,17,14},
    ["4"]={2,6,10,18,31,2,2}, ["5"]={31,16,30,1,1,17,14}, ["6"]={14,16,16,30,17,17,14}, ["7"]={31,1,2,4,4,4,4},
    ["8"]={14,17,17,14,17,17,14}, ["9"]={14,17,17,15,1,1,14}, ["-"]={0,0,0,31,0,0,0}, ["."]={0,0,0,0,0,12,12},
    [":"]={0,12,12,0,12,12,0}, ["%"]={25,26,2,4,8,11,19}, [">"]={8,4,2,1,2,4,8}, [" "]={0,0,0,0,0,0,0},
}

-- `px` is the size of one font dot. Big text shows gaps between dots, like a watch display; on
-- sharper screens each dot also splits into four.
function Draw.textWidth(text, px)
    return math.max(0, #text * 6 * px - px)
end

function Draw.text(bb, text, x, y, px, color)
    text = text:upper()
    for i = 1, #text do
        local glyph = GLYPHS[text:sub(i, i)] or GLYPHS[" "]
        for row = 1, 7 do
            local bits = glyph[row]
            for col = 0, 4 do
                if math.floor(bits / 2 ^ (4 - col)) % 2 == 1 then
                    local dx, dy = x + col * px, y + (row - 1) * px
                    if px >= 10 then
                        local half = math.floor(px / 2)
                        for a = 0, 1 do
                            for b = 0, 1 do
                                bb:paintRect(dx + a * half, dy + b * half, half - 1, half - 1, color)
                            end
                        end
                    elseif px >= 5 then
                        bb:paintRect(dx, dy, px - 1, px - 1, color)
                    else
                        bb:paintRect(dx, dy, px, px, color)
                    end
                end
            end
        end
        x = x + 6 * px
    end
end

--    aaa      Segments are drawn row by row with pointed ends.
--   f   b
--    ggg
--   e   c
--    ddd
local SEGMENTS = {
    ["0"]="abcdef", ["1"]="bc", ["2"]="abged", ["3"]="abgcd", ["4"]="fgbc",
    ["5"]="afgcd", ["6"]="afgedc", ["7"]="abc", ["8"]="abcdefg", ["9"]="abcdfg",
}

local function horizontal(bb, x, y, len, t, color)
    for i = 0, t - 1 do
        local inset = math.floor(math.abs(i - (t - 1) / 2) + 0.5)
        bb:paintRect(x + inset, y + i, len - 2 * inset, 1, color)
    end
end

local function vertical(bb, x, y, len, t, color)
    for i = 0, t - 1 do
        local inset = math.floor(math.abs(i - (t - 1) / 2) + 0.5)
        bb:paintRect(x + i, y + inset, 1, len - 2 * inset, color)
    end
end

function Draw.digit(bb, ch, x, y, w, h, t, color)
    local on = SEGMENTS[ch]
    if not on then return end
    local gap = math.max(1, math.floor(t / 8))
    local half = math.floor(t / 2)
    local mid = y + math.floor((h - t) / 2)
    local hx, hlen = x + half + gap, w - 2 * (half + gap)
    local top, low = y + half + gap, mid + half + gap
    local vlen, vlow = mid - y - 2 * gap, y + h - t - mid - 2 * gap
    if on:find("a") then horizontal(bb, hx, y, hlen, t, color) end
    if on:find("g") then horizontal(bb, hx, mid, hlen, t, color) end
    if on:find("d") then horizontal(bb, hx, y + h - t, hlen, t, color) end
    if on:find("f") then vertical(bb, x, top, vlen, t, color) end
    if on:find("b") then vertical(bb, x + w - t, top, vlen, t, color) end
    if on:find("e") then vertical(bb, x, low, vlow, t, color) end
    if on:find("c") then vertical(bb, x + w - t, low, vlow, t, color) end
end

-- "HH:MM" centred in the box
function Draw.clock(bb, time, x, y, w, h, color)
    local dw = math.floor(w * 0.205)
    local t = math.floor(dw * 0.19)
    local space, colon = math.floor(dw * 0.16), math.floor(dw * 0.42)
    local cx = x + math.floor((w - 4 * dw - 2 * space - colon) / 2)
    for i = 1, #time do
        local ch = time:sub(i, i)
        if ch == ":" then
            cx = cx - space
            local s = math.floor(t * 0.95)
            local mx = cx + math.floor((colon - s) / 2)
            bb:paintRect(mx, y + math.floor(h * 0.31), s, s, color)
            bb:paintRect(mx, y + math.floor(h * 0.62), s, s, color)
            cx = cx + colon
        else
            Draw.digit(bb, ch, cx, y, dw, h, t, color)
            cx = cx + dw + space
        end
    end
end

-- Outline with cut corners
function Draw.bezel(bb, x, y, w, h, cut, t, color)
    bb:paintRect(x + cut, y, w - 2 * cut, t, color)
    bb:paintRect(x + cut, y + h - t, w - 2 * cut, t, color)
    bb:paintRect(x, y + cut, t, h - 2 * cut, color)
    bb:paintRect(x + w - t, y + cut, t, h - 2 * cut, color)
    for i = 0, cut do
        bb:paintRect(x + cut - i, y + i, t, t, color)
        bb:paintRect(x + w - cut + i - t, y + i, t, t, color)
        bb:paintRect(x + cut - i, y + h - i - t, t, t, color)
        bb:paintRect(x + w - cut + i - t, y + h - i - t, t, t, color)
    end
end

return Draw
