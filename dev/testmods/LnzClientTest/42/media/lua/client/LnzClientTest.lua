-- Run by `dev/lnz.py client`. Starts a world through the game's own debug
-- scenarios (no menu clicks), puts the stats HUD through its states, checks
-- what it draws and takes screenshots. Output format: see LnzServerTest.lua.

local function report(status, text)
    print("LNZTEST " .. status .. " " .. text)
end

local function check(condition, text, detail)
    report(condition and "ok" or "FAIL", text .. ((not condition and detail) and (": " .. detail) or ""))
end

getDebugOptions():setBoolean("DebugScenario.ForceLaunch", true)
debugScenarios = debugScenarios or {}
debugScenarios.LnzClientTest = {
    name = "LNZ client test",
    forceLaunch = true,
    startLoc = { x = 10645, y = 10437, z = 0 },
    setSandbox = function() SandboxVars.Zombies = 6 end,
    onStart = function() end,
}

local function widget()
    return LatteNightStats and LatteNightStats.widgets and LatteNightStats.widgets[0]
end

local function setOption(key, value)
    widget().config[key] = value
    widget():onConfigChanged()
end

local function shot(name)
    getCore():TakeFullScreenshot("lnz-" .. name .. ".png")
end

-- Every text the HUD draws passes through here.
local drawn, badText, wideText = 0, {}, {}

local function inspect(panel, text, x, font, alignedRight)
    drawn = drawn + 1
    text = tostring(text)
    local bad = string.find(text, "UI_LNS_", 1, true) or string.find(text, "IGUI_", 1, true)
        or string.find(text, "%%%d") or string.find(text, "$s", 1, true) or text == ""
    for i = 1, #text do
        if string.byte(text, i) == 65533 then bad = true end
    end
    if bad then badText[text] = true end
    local width = getTextManager():MeasureStringX(font or UIFont.Small, text)
    local left = alignedRight and (x - width) or x
    if left < 0 or left + width > panel:getWidth() + 1 then wideText[text] = true end
end

local function watch(panel)
    if not panel or panel.lnzWatched then return end
    panel.lnzWatched = true
    local text, textRight = panel.drawText, panel.drawTextRight
    panel.drawText = function(self, str, x, y, r, g, b, a, font)
        inspect(self, str, x, font, false)
        return text(self, str, x, y, r, g, b, a, font)
    end
    panel.drawTextRight = function(self, str, x, y, r, g, b, a, font)
        inspect(self, str, x, font, true)
        return textRight(self, str, x, y, r, g, b, a, font)
    end
end

local function keys(set)
    local list = {}
    for key in pairs(set) do list[#list + 1] = "'" .. key .. "'" end
    return table.concat(list, ", ")
end

local function checkOnScreen(state)
    local w = widget()
    local bottom, screen = w:getY() + w:getHeight(), getCore():getScreenHeight()
    if bottom <= screen then
        report("ok", "HUD fits the screen, " .. state)
    else
        report("KNOWN", string.format("HUD is %d px taller than a %d px screen, %s", bottom - screen, screen, state))
    end
end

local function hurt(parts)
    local player = getPlayer()
    local stats, body = player:getStats(), player:getBodyDamage():getBodyParts()
    stats:set(CharacterStat.HUNGER, 0.6)
    stats:set(CharacterStat.THIRST, 0.85)
    stats:set(CharacterStat.ENDURANCE, 0.2)
    stats:set(CharacterStat.PANIC, 70)
    for i = 0, math.min(parts, body:size()) - 1 do
        body:get(i):setScratched(true, true)
        body:get(i):setBleedingTime(5)
    end
end

local inventory, loot

-- { milliseconds to wait first, what to do }
local STEPS = {
    { 5000, function()
        check(widget() ~= nil, "HUD exists")
        watch(widget())
        local info = getPlayerInfoPanel(0)
        if info then info:setVisible(false) end
        inventory, loot = getPlayerInventory(0), getPlayerLoot(0)
    end },
    { 1000, function() checkOnScreen("healthy"); shot("1-healthy"); hurt(4) end },
    { 1500, function() checkOnScreen("4 injuries"); shot("2-hurt"); setOption("compact", true) end },
    { 1000, function() checkOnScreen("compact"); shot("3-compact"); setOption("compact", false); widget():toggleSettings() end },
    { 300, function()
        local panel = widget().settingsPanel
        watch(panel)
        local offX = math.abs(panel:getX() + panel:getWidth() / 2 - getCore():getScreenWidth() / 2)
        local offY = math.abs(panel:getY() + panel:getHeight() / 2 - getCore():getScreenHeight() / 2)
        check(offX < 3 and offY < 3, "settings window opens in the centre", "opened at " .. panel:getX() .. "," .. panel:getY())
    end },
    { 1000, function() shot("4-settings"); widget():toggleSettings(); setOption("colorBlind", true) end },
    { 1000, function() shot("5-colorblind"); setOption("colorBlind", false); setOption("hideWithWindows", true) end },
    { 1000, function()
        check(inventory.isCollapsed and loot.isCollapsed, "inventory starts collapsed")
        check(widget():isVisible(), "'hide with windows' keeps the HUD while no window is open")
        inventory.isCollapsed = false
        inventory.pin = true
    end },
    { 1000, function()
        check(not widget():isVisible(), "'hide with windows' hides the HUD behind an open inventory")
        inventory.isCollapsed = true
        inventory.pin = false
    end },
    { 1000, function()
        check(widget():isVisible(), "'hide with windows' brings the HUD back")
        setOption("hideWithWindows", false)
        hurt(99)
    end },
    { 1500, function() checkOnScreen("every body part injured"); shot("6-all-injured") end },
    { 500, function()
        check(drawn > 0, "HUD text was inspected (" .. drawn .. " draws)")
        check(keys(badText) == "", "HUD draws no broken text", keys(badText))
        check(keys(wideText) == "", "HUD text stays inside its window", keys(wideText))
        report("done", "client")
    end },
    { 1000, function() getCore():quitToDesktop() end },
}

local step, due = 1, nil
Events.OnTickEvenPaused.Add(function()
    if not getPlayer() or not STEPS[step] then return end
    if isGamePaused() then
        local guide = SurvivalGuideManager and SurvivalGuideManager.instance and SurvivalGuideManager.instance.panel
        if guide then guide:setVisible(false) end
        setGameSpeed(1)
    end
    local now = getTimestampMs()
    due = due or now + STEPS[1][1]
    if now < due then return end
    local ok, err = pcall(STEPS[step][2])
    if not ok then report("FAIL", "step " .. step .. " broke: " .. tostring(err)) end
    step = step + 1
    if STEPS[step] then due = now + STEPS[step][1] end
end)
