-- Run by `dev/lnz.py server`. Asks the running game what the mods did and
-- prints "LNZTEST <ok|FAIL|KNOWN|done> <text>" lines for the CLI to read.

local function report(status, text)
    print("LNZTEST " .. status .. " " .. text)
end

local function near(a, b)
    return math.abs(a - b) < 0.0006
end

-- Creates every item and reads its weight back: the table in the mod says what
-- was asked for, only a created item says what a player gets.
local function checkWeights()
    if not LatteNightWeights then
        report("FAIL", "weights: the weights submod is not loaded")
        return
    end
    local total, right, furniture, unnamed, scripted = 0, 0, 0, 0, 0
    local wrong = {}
    for fullType, want in pairs(LatteNightWeights.weights) do
        total = total + 1
        local script = ScriptManager.instance:getItem(fullType)
        local ok, item = pcall(instanceItem, fullType)
        if not script or not ok or not item then
            wrong[#wrong + 1] = fullType .. " (cannot be created)"
        elseif near(item:getActualWeight(), want) then
            right = right + 1
        elseif instanceof(item, "Moveable") then
            furniture = furniture + 1 -- the game takes it from the world sprite
        elseif item:getDisplayName() == fullType then
            unnamed = unnamed + 1 -- worn visuals without a name weigh nothing
        elseif script:getLuaCreate() then
            scripted = scripted + 1 -- e.g. fish: every catch has its own weight
        else
            wrong[#wrong + 1] = string.format("%s want %.3f got %.3f", fullType, want, item:getActualWeight())
        end
    end
    report("ok", string.format("weights: %d of %d items weigh what weights.csv says", right, total))
    report("ok", string.format("weights: %d nameless visuals and %d items with a weight of their own skipped", unnamed, scripted))
    if furniture > 0 then
        report("KNOWN", string.format("weights: %d furniture items ignore the mod, the game takes their weight from the sprite", furniture))
    end
    for i = 1, math.min(#wrong, 10) do
        report("FAIL", "weights: " .. wrong[i])
    end
    if #wrong > 10 then
        report("FAIL", string.format("weights: and %d more", #wrong - 10))
    end
end

Events.OnServerStarted.Add(function()
    local ok, err = pcall(checkWeights)
    if not ok then
        report("FAIL", "the server test itself broke: " .. tostring(err))
    end
    report("done", "server")
end)
