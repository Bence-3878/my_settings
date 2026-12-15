VERSION = "1.0.1"

local micro = import("micro")
local config = import("micro/config")
local buffer = import("micro/buffer")
local util = import("micro/util")

local colMode = false
local anchor = nil   -- kijelölés rögzített kezdősarka {x, y}
local current = nil  -- kijelölés mozgó sarka {x, y}

local function clamp(val, minVal, maxVal)
    if val < minVal then return minVal end
    if val > maxVal then return maxVal end
    return val
end

local function lineLen(buf, y)
    return util.CharacterCountInString(buf:Line(y))
end

local function applyRectSelection(bp)
    local buf = bp.Buf
    local startY = math.min(anchor.y, current.y)
    local endY = math.max(anchor.y, current.y)
    local minX = math.min(anchor.x, current.x)
    local maxX = math.max(anchor.x, current.x)

    buf:ClearCursors()

    -- Kiinduló kurzor a blokk legfelső sorának elejére (X=0 üres soron is létezik)
    local c0 = buf:GetActiveCursor()
    c0:ResetSelection()
    c0:GotoLoc(buffer.Loc(0, startY))

    -- Annyi plusz kurzor létrehozása lefelé, ahány sort lefed a blokk
    for _ = startY + 1, endY do
        bp:SpawnMultiCursorDown()
    end

    -- Minden kurzor pontos oszloppozíciójának és kijelölésének beállítása
    local num = buf:NumCursors()
    for i = 0, num - 1 do
        buf:SetCurCursor(i)
        local c = buf:GetActiveCursor()
        local y = startY + i
        local len = lineLen(buf, y)
        local x1 = clamp(minX, 0, len)
        local x2 = clamp(maxX, 0, len)

        local selStart = buffer.Loc(x1, y)
        local selEnd = buffer.Loc(x2, y)
        local cursorLoc = (current.x >= anchor.x) and selEnd or selStart

        c:GotoLoc(cursorLoc)
        if x1 ~= x2 then
            c:SetSelectionStart(selStart)
            c:SetSelectionEnd(selEnd)
        else
            c:ResetSelection()
        end
    end

    buf:SetCurCursor(0)
    buf:UpdateCursors()
end

local function moveRect(bp, dx, dy)
    if not colMode then
        return true
    end
    if bp.Cursor.Num ~= 0 then
        return false
    end

    local buf = bp.Buf
    if anchor == nil or current == nil then
        local loc = bp.Cursor.Loc
        anchor = { x = loc.X, y = loc.Y }
        current = { x = loc.X, y = loc.Y }
    end

    local maxY = buf:LinesNum() - 1
    current.y = clamp(current.y + dy, 0, maxY)
    current.x = math.max(0, current.x + dx)

    applyRectSelection(bp)
    return false
end

local function clearAnchor(bp)
    if colMode and bp.Cursor.Num == 0 then
        anchor = nil
        current = nil
    end
    return true
end

function toggleColSelect(bp)
    colMode = not colMode
    anchor = nil
    current = nil
    if colMode then
        micro.InfoBar():Message("Column Selection: ON (Shift+nyilak: blokk kijelölés)")
    else
        bp.Buf:ClearCursors()
        bp.Cursor:ResetSelection()
        micro.InfoBar():Message("Column Selection: OFF")
    end
end

function preSelectUp(bp)    return moveRect(bp, 0, -1) end
function preSelectDown(bp)  return moveRect(bp, 0, 1)  end
function preSelectLeft(bp)  return moveRect(bp, -1, 0) end
function preSelectRight(bp) return moveRect(bp, 1, 0)  end

function preCursorUp(bp)    return clearAnchor(bp) end
function preCursorDown(bp)  return clearAnchor(bp) end
function preCursorLeft(bp)  return clearAnchor(bp) end
function preCursorRight(bp) return clearAnchor(bp) end
function preBackspace(bp)   return clearAnchor(bp) end
function preDelete(bp)      return clearAnchor(bp) end

function preEscape(bp)
    if colMode then
        anchor = nil
        current = nil
        if bp.Buf:NumCursors() > 1 then
            bp.Buf:ClearCursors()
        end
    end
    return true
end

function init()
    config.MakeCommand("colselect", toggleColSelect, config.NoComplete)
end