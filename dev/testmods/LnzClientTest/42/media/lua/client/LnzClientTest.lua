-- Run by `dev/lnz.py client`. Starts a world through the game's own debug
-- scenarios (no menu clicks), puts the stats HUD through its states, checks
-- what it draws and takes screenshots. Output format: see LnzServerTest.lua.
-- "LNZTEST mouse <xdotool arguments>" asks the CLI for a real mouse action; it
-- looks at the log once a second, so give it 2.5 seconds.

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
    local right, bottom = w:getX() + w:getWidth(), w:getY() + w:getHeight()
    local fits = w:getX() >= 0 and w:getY() >= 0
        and right <= getCore():getScreenWidth() and bottom <= getCore():getScreenHeight()
    check(fits, "HUD fits the screen, " .. state,
        string.format("%d,%d to %d,%d", w:getX(), w:getY(), right, bottom))
end

-- The moodles swing up to 15.6 px to each side when they change.
local function checkPlace(state)
    local w, moodles, clock = widget(), UIManager.getMoodleUI(0), UIManager.getClock()
    local right = w:getX() + w:getWidth()
    check(right + 16 <= moodles:getX(), "HUD leaves the moodles free, " .. state,
        string.format("HUD ends at %d, moodles start at %d", right, moodles:getX()))
    check(w:getY() >= clock:getY() + clock:getHeight() or right <= clock:getX(), "HUD leaves the clock free, " .. state)
end

-- A list that does not fit names the worst rows and counts the rest.
local function checkInjuryList()
    local w = widget()
    local parts, shown, worst, worstShown = w.snapshot.damagedParts, 0, 101, false
    for i = 1, #parts do worst = math.min(worst, parts[i].health) end
    for _, entry in ipairs(w.bodyEntries) do
        if entry.kind == "part" then
            shown = shown + 1
            if parts[entry.index].health == worst then worstShown = true end
        end
    end
    check(#parts == 17 and worst < 90, "every body part is injured, one badly", #parts .. " parts, worst " .. worst)
    check(worstShown, "the worst injury is listed")
    local counted = shown == #parts
    for _, entry in ipairs(w.bodyEntries) do
        if entry.text == LatteNightStatsText.get("MoreRows", tostring(#parts - shown)) then counted = true end
    end
    check(counted, shown .. " injuries listed, the rest are counted")
end

local function mouse(actions)
    report("mouse", actions)
end

local function clickAt(x, y)
    mouse(string.format("mousemove %d %d sleep 0.2 mousedown 1 sleep 0.2 mouseup 1 sleep 0.2 mousemove 5 5", x, y))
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
local before = {}

-- { milliseconds to wait first, what to do }
local STEPS = {
    { 5000, function()
        check(widget() ~= nil, "HUD exists")
        watch(widget())
        local info = getPlayerInfoPanel(0)
        if info then info:setVisible(false) end
        inventory, loot = getPlayerInventory(0), getPlayerLoot(0)
    end },
    { 1000, function() checkOnScreen("healthy"); checkPlace("healthy"); shot("1-healthy"); hurt(4) end },
    { 1500, function()
        checkOnScreen("4 injuries"); checkPlace("4 injuries"); shot("2-hurt")
        local moodles = UIManager.getMoodleUI(0)
        mouse(string.format("mousemove %d %d", moodles:getX() + 16, moodles:getY() + 16))
    end },
    { 2500, function()
        local all = UIManager.getUI()
        check(all:indexOf(UIManager.getMoodleUI(0)) > all:indexOf(widget().javaObject), "moodle descriptions open over the HUD")
        shot("2-moodle-text")
        setOption("compact", true)
    end },
    { 1000, function()
        checkOnScreen("compact"); checkPlace("compact"); shot("3-compact"); setOption("compact", false)
        local w = widget()
        clickAt(w:getX() + w.gearRect.x + w.gearRect.w / 2, w:getY() + w.gearRect.y + w.gearRect.h / 2)
    end },
    { 2500, function()
        local panel = widget().settingsPanel
        check(panel and panel:isVisible(), "a click on the gear opens the settings window")
        if not panel or not panel:isVisible() then
            widget():toggleSettings()
            panel = widget().settingsPanel
        end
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
        inventory:clearMaxDrawHeight()
    end },
    { 1000, function()
        check(not widget():isVisible(), "'hide with windows' hides the HUD behind an open inventory")
        inventory.isCollapsed = true
        inventory.pin = false
        inventory:setMaxDrawHeight(inventory:titleBarHeight())
    end },
    { 1000, function()
        check(widget():isVisible(), "'hide with windows' brings the HUD back")
        setOption("hideWithWindows", false)
        hurt(99)
        getPlayer():getBodyDamage():getBodyParts():get(16):SetHealth(60)
    end },
    { 1500, function()
        checkOnScreen("every body part injured"); checkPlace("every body part injured"); checkInjuryList()
        shot("6-all-injured")
        setOption("scaleMode", "1.6")
    end },
    { 1000, function()
        checkOnScreen("the same at 160%"); checkPlace("the same at 160%"); checkInjuryList()
        shot("7-large")
        setOption("scaleMode", "auto")
        local x, y = widget():getX(), widget():getY()
        before = { x = x, y = y }
        mouse(string.format("mousemove %d %d sleep 0.2 mousedown 1 sleep 0.2 mousemove %d %d sleep 0.2 mouseup 1 sleep 0.2 mousemove 5 5",
            x + 40, y + 10, x - 260, y + 60))
    end },
    { 3000, function()
        local w = widget()
        check(math.abs(w:getX() - before.x + 300) < 3, "the HUD can be dragged",
            string.format("from %d,%d to %d,%d", before.x, before.y, w:getX(), w:getY()))
        check(w.config.positions[0] ~= nil, "the new place is remembered")
        checkOnScreen("dragged")
        shot("8-dragged")
        w:resetPosition()
        check(w:getX() == before.x and w:getY() == before.y, "'reset position' brings it back")
    end },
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
