-- LatteNightHealthWidget
-- Configurable character stats HUD for the LatteNightZomboidStats submod.
-- Values are collected on a short throttle and only re-laid out when a
-- displayed value or a setting changes.

if LatteNightHealthWidget then
    return LatteNightHealthWidget
end

require "ISUI/ISPanel"
require "LatteNightStatsText"
require "LatteNightStatsConfig"
require "LatteNightStatsProviders"
require "LatteNightStatsTooltip"
require "LatteNightStatsSettingsPanel"

LatteNightHealthWidget = ISPanel:derive("LatteNightHealthWidget")

local UPDATE_INTERVAL_MS = 250
local TREND_DURATION_MS = 4500

-- Room to the right of the HUD: a changed moodle swings up to 16 px sideways.
local MOODLE_GAP = 18
local BOTTOM_MARGIN = 8
local MIN_SCALE = 0.65
-- List rows that stay when there is no room for all of them.
local MIN_LIST_ROWS = 3

local COLOR_TITLE = { r = 0.95, g = 0.82, b = 0.66, a = 1.0 }
local COLOR_DIM = { r = 0.68, g = 0.66, b = 0.62, a = 1.0 }
local COLOR_TEXT = { r = 0.95, g = 0.93, b = 0.90, a = 1.0 }
local COLOR_WOUND = { r = 0.92, g = 0.62, b = 0.52, a = 1.0 }
local COLOR_BAR_BG = { r = 0.12, g = 0.12, b = 0.13, a = 0.90 }
local COLOR_BAR_BORDER = { r = 0.35, g = 0.35, b = 0.38, a = 0.75 }
local COLOR_BUTTON_HOVER = { r = 0.78, g = 0.64, b = 0.42, a = 1.0 }

local function nowMs()
    if getTimestampMs then
        return getTimestampMs()
    end
    return math.floor((getTimestamp() or 0) * 1000)
end

local function clamp(value, minValue, maxValue)
    if value < minValue then return minValue end
    if value > maxValue then return maxValue end
    return value
end

local function clamp01(value)
    return clamp(value, 0, 1)
end

-- Blue / yellow / orange palette avoids red-green reliance for colour-blind
-- players; the regular palette runs green -> yellow -> red.
local function palette(severity, colorBlind)
    severity = clamp01(severity)
    if colorBlind then
        if severity >= 0.8 then
            return 1.00, 0.52, 0.06
        elseif severity >= 0.5 then
            return 1.00, 0.84, 0.22
        end
        return 0.40, 0.76, 0.98
    end
    if severity < 0.5 then
        local t = severity / 0.5
        local r = 0.35 + (0.95 - 0.35) * t
        local g = 0.80 + (0.84 - 0.80) * t
        local b = 0.40 + (0.25 - 0.40) * t
        return r, g, b
    end
    local t = (severity - 0.5) / 0.5
    local r = 0.95 + (0.92 - 0.95) * t
    local g = 0.84 + (0.24 - 0.84) * t
    local b = 0.25 + (0.20 - 0.25) * t
    return r, g, b
end

local function pointInRect(px, py, rect)
    return rect ~= nil and px >= rect.x and px < rect.x + rect.w and py >= rect.y and py < rect.y + rect.h
end

local function getScreenBounds(playerNum)
    local sL = getPlayerScreenLeft and getPlayerScreenLeft(playerNum) or 0
    local sT = getPlayerScreenTop and getPlayerScreenTop(playerNum) or 0
    local sW = getPlayerScreenWidth and getPlayerScreenWidth(playerNum) or 0
    local sH = getPlayerScreenHeight and getPlayerScreenHeight(playerNum) or 0
    if not sW or sW <= 0 then sW = getCore():getScreenWidth() end
    if not sH or sH <= 0 then sH = getCore():getScreenHeight() end
    return sL, sT, sW, sH
end

local function fitWoundTags(tags, maxWidth, font)
    local result = ""
    for i = 1, #tags do
        local candidate = result == "" and tags[i] or (result .. ", " .. tags[i])
        if result ~= "" and getTextManager():MeasureStringX(font, candidate) > maxWidth then
            return result .. ", ..."
        end
        result = candidate
    end
    return result
end

-- Picks list rows to leave out until `excess` pixels are gained: the least
-- important first, the later one of equals, always keeping MIN_LIST_ROWS.
-- Returns { [index] = true }, how many, and the pixels gained.
local function rowsToHide(rows, excess, importance, heightOf)
    local order = {}
    for i = 1, #rows do order[i] = i end
    table.sort(order, function(a, b)
        local ia, ib = importance(rows[a]), importance(rows[b])
        if ia ~= ib then return ia < ib end
        return a > b
    end)
    local hidden, count, gained = {}, 0, 0
    while gained < excess and #rows - count > MIN_LIST_ROWS do
        count = count + 1
        hidden[order[count]] = true
        gained = gained + heightOf(rows[order[count]])
    end
    return hidden, count, gained
end

local function configSignature(config)
    local parts = {
        tostring(config.compact),
        tostring(config.autoHide),
        tostring(config.warnings),
        tostring(config.colorBlind),
        tostring(config.icons),
        tostring(config.hideWithWindows),
        tostring(config.tooltips),
        tostring(config.trends),
        tostring(config.collapsed),
        tostring(config.scaleMode),
    }
    for i = 1, #LatteNightStatsConfig.SECTIONS do
        local key = LatteNightStatsConfig.SECTIONS[i]
        parts[#parts + 1] = key .. "=" .. tostring(config.sections[key])
    end
    return table.concat(parts, "|")
end

function LatteNightHealthWidget:new(x, y, width, player, config)
    local o = ISPanel:new(x or 0, y or 0, width or 260, 80)
    setmetatable(o, self)
    self.__index = self

    o.player = player
    o.playerNum = player and player:getPlayerNum() or 0
    o.config = config or LatteNightStatsConfig.load()
    o.moveWithMouse = true
    o.keepOnScreen = false
    o.backgroundColor = { r = 0.06, g = 0.06, b = 0.07, a = 0.82 }
    o.borderColor = { r = 0.60, g = 0.48, b = 0.36, a = 0.9 }

    o.snapshot = nil
    o.snapshotSignature = nil
    o.configSignature = nil
    o.lastUpdateMs = nil
    o.forceRefresh = true
    o.layoutDirty = true
    o.resolutionDirty = false
    o.autoHideSuppressed = false
    o.autoHidden = false
    o.windowHidden = false
    o.trends = {}
    o.textureCache = {}
    o.tooltipRects = {}
    o.bodyEntries = {}
    o.compactItems = {}
    o.gearRect = nil
    o.chevronRect = nil
    o.pressedButton = nil
    o.settingsPanel = nil
    o.tooltip = nil

    o.scale = 1
    o.pad = 8
    o.headerH = 24
    o.lineH = 15
    o.iconSize = 16
    o.barH = 8
    o.font = UIFont.Small

    local pn = o.playerNum
    local saved = o.config.positions and o.config.positions[pn]
    o.hasSavedPosition = saved ~= nil and saved.x ~= nil and saved.y ~= nil
    o.initialX = x
    o.initialY = y

    return o
end

function LatteNightHealthWidget:initialise()
    ISPanel.initialise(self)
    self:refreshNow(nowMs())
    self:ensureTooltip()
end

function LatteNightHealthWidget:resolvePlayer()
    if getSpecificPlayer then
        local current = getSpecificPlayer(self.playerNum)
        if current then
            self.player = current
            return current
        end
    end
    return self.player
end

function LatteNightHealthWidget:getTextureCached(path)
    if not path then return nil end
    local cached = self.textureCache[path]
    if cached == nil then
        cached = getTexture(path) or false
        self.textureCache[path] = cached
    end
    if cached == false then
        return nil
    end
    return cached
end

function LatteNightHealthWidget:ensureTooltip()
    if not self.tooltip then
        self.tooltip = LatteNightStatsTooltip:new()
        self.tooltip:initialise()
        self.tooltip:addToUIManager()
        self.tooltip:setVisible(false)
    end
    return self.tooltip
end

function LatteNightHealthWidget:hideTooltip()
    if self.tooltip and self.tooltip:isVisible() then
        self.tooltip:setVisible(false)
    end
end

function LatteNightHealthWidget:getMarker(entry)
    if not self.config.warnings or not entry or not entry.warn then
        return ""
    end
    if entry.crit then
        return " !!"
    end
    return " !"
end

function LatteNightHealthWidget:getValueText(entry)
    if not entry then return "" end
    return entry.text .. self:getMarker(entry)
end

function LatteNightHealthWidget:isBodyVisible()
    return not self.config.collapsed and not self.autoHidden
end

function LatteNightHealthWidget:updateTrends(snapshot, now)
    local old = self.snapshot
    if not old or not old.alive or not snapshot.alive then
        return
    end
    for i = 1, #snapshot.order do
        local id = snapshot.order[i]
        local newEntry = snapshot.scalars[id]
        local oldEntry = old.scalars[id]
        if newEntry and oldEntry then
            local delta = newEntry.metric - oldEntry.metric
            local def = newEntry.def
            local threshold = (def and def.kind == "temperature") and 0.001 or 0.004
            if delta <= -threshold or delta >= threshold then
                local improved
                if def and def.kind == "temperature" then
                    local oldDist = math.abs(oldEntry.raw - 37)
                    local newDist = math.abs(newEntry.raw - 37)
                    improved = newDist <= oldDist
                else
                    improved = ((def and def.invert) and delta < 0) or (((not def) or (not def.invert)) and delta > 0)
                end
                self.trends[id] = {
                    dir = delta >= 0 and 1 or -1,
                    improve = improved,
                    time = now,
                }
            end
        end
    end
end

function LatteNightHealthWidget:applySnapshot(snapshot, now)
    self:updateTrends(snapshot, now)
    if self.autoHideSuppressed and snapshot.alive and
        LatteNightStatsProviders.hasEnabledAlert(snapshot, self.config) then
        self.autoHideSuppressed = false
    end
    self.snapshot = snapshot
    self.snapshotSignature = snapshot.signature
end

function LatteNightHealthWidget:hasOpenWindows()
    local playerNum = self.playerNum
    local checks = {
        getPlayerInventory, getPlayerLoot, getPlayerInfoPanel,
        getPlayerVehicleDashboard, getPlayerSleepingUI,
    }
    for i = 1, #checks do
        local fn = checks[i]
        if fn then
            local ok, win = pcall(fn, playerNum)
            -- The inventory and loot bars stay on screen while collapsed.
            if ok and win and not win.isCollapsed then
                local visible = false
                if win.isReallyVisible then
                    local okV, result = pcall(win.isReallyVisible, win)
                    if okV then visible = result and true or false end
                elseif win.getIsVisible then
                    local okV, result = pcall(win.getIsVisible, win)
                    if okV then visible = result and true or false end
                end
                if visible then
                    return true
                end
            end
        end
    end

    local function mapVisible(map)
        if not map then return false end
        if map.isReallyVisible then
            local ok, result = pcall(map.isReallyVisible, map)
            return ok and result and true or false
        end
        return false
    end
    if ISWorldMap_instance and mapVisible(ISWorldMap_instance) then
        return true
    end
    if ISWorldMap and ISWorldMap.instance and mapVisible(ISWorldMap.instance) then
        return true
    end
    return false
end

function LatteNightHealthWidget:updateWindowVisibility()
    local hide = self.config.hideWithWindows and self:hasOpenWindows()
    local changed = hide ~= self.windowHidden
    self.windowHidden = hide and true or false
    if hide then
        self:hideTooltip()
    end
    if changed then
        self:setVisible(not hide)
    end
    return changed
end

function LatteNightHealthWidget:refreshNow(now)
    now = now or nowMs()
    local snapshot = LatteNightStatsProviders.collect(self:resolvePlayer())
    if snapshot.signature ~= self.snapshotSignature then
        self:applySnapshot(snapshot, now)
    end
    self.configSignature = configSignature(self.config)
    self.lastUpdateMs = now
    self.forceRefresh = false
    self:updateWindowVisibility()
    self:rebuildLayout()
end

function LatteNightHealthWidget:onConfigChanged()
    self.autoHideSuppressed = false
    self:layoutChanged()
    self:refreshNow(nowMs())
end

function LatteNightHealthWidget:onResolutionChange()
    self.resolutionDirty = true
    self.forceRefresh = true
    self:update()
end

function LatteNightHealthWidget:layoutChanged()
    self.layoutDirty = true
    self.forceRefresh = true
    self:hideTooltip()
end

function LatteNightHealthWidget:update()
    local now = nowMs()
    if not self.forceRefresh and self.lastUpdateMs and (now - self.lastUpdateMs) < UPDATE_INTERVAL_MS then
        return
    end
    self.forceRefresh = false
    self.lastUpdateMs = now

    local snapshot = LatteNightStatsProviders.collect(self:resolvePlayer())
    local snapshotChanged = snapshot.signature ~= self.snapshotSignature
    local configChanged = configSignature(self.config) ~= self.configSignature
    if snapshotChanged then
        self:applySnapshot(snapshot, now)
    end
    if configChanged then
        self.configSignature = configSignature(self.config)
    end
    local visibilityChanged = self:updateWindowVisibility()

    if snapshotChanged or configChanged or visibilityChanged or self.layoutDirty or self.resolutionDirty
        or self:isDefaultPositionStale() then
        self:rebuildLayout()
    end
end

-- To the left of the vanilla moodles and level with the first one, which also
-- keeps the HUD clear of the clock above them.
function LatteNightHealthWidget:getDefaultPosition()
    local sL, sT, sW = getScreenBounds(self.playerNum)
    local right, top = sL + sW - 42, sT + 120
    local moodles = UIManager.getMoodleUI(self.playerNum)
    if moodles then
        right, top = moodles:getX(), moodles:getY()
    end
    return right - MOODLE_GAP - self:getWidth(), top
end

-- The game moves the moodles after the HUD is created and when their size or
-- the split screen changes.
function LatteNightHealthWidget:isDefaultPositionStale()
    if self.hasSavedPosition or self.moving then return false end
    local x, y = self:getDefaultPosition()
    return x ~= self.defaultX or y ~= self.defaultY
end

-- The tallest the HUD may be without running off the screen.
function LatteNightHealthWidget:getMaxHeight()
    local _, sT, _, sH = getScreenBounds(self.playerNum)
    local top = sT
    if not self.hasSavedPosition then
        _, top = self:getDefaultPosition()
    end
    return sT + sH - BOTTOM_MARGIN - top
end

function LatteNightHealthWidget:clampPositionToScreen()
    local sL, sT, sW, sH = getScreenBounds(self.playerNum)
    local x = self:getX()
    local y = self:getY()
    local maxX = sL + sW - self:getWidth()
    local maxY = sT + sH - self:getHeight()
    if maxX < sL then maxX = sL end
    if maxY < sT then maxY = sT end
    if x < sL then x = sL end
    if x > maxX then x = maxX end
    if y < sT then y = sT end
    if y > maxY then y = maxY end
    if x ~= self:getX() then self:setX(x) end
    if y ~= self:getY() then self:setY(y) end
end

function LatteNightHealthWidget:applyPosition()
    if self.moving then return end
    local sL, sT, sW, sH = getScreenBounds(self.playerNum)
    if self.hasSavedPosition then
        local pos = self.config.positions and self.config.positions[self.playerNum]
        if pos and pos.x and pos.y then
            self:setX(pos.x)
            self:setY(pos.y)
        end
    else
        local x, y = self:getDefaultPosition()
        self.defaultX, self.defaultY = x, y
        if x < sL + 4 then x = sL + 4 end
        if y < sT + 4 then y = sT + 4 end
        self:setX(x)
        self:setY(y)
    end
    self:clampPositionToScreen()
end

function LatteNightHealthWidget:savePosition()
    self.config.positions = self.config.positions or {}
    self.config.positions[self.playerNum] = {
        x = self:getX(),
        y = self:getY(),
    }
    self.hasSavedPosition = true
    LatteNightStatsConfig.save(self.config)
end

function LatteNightHealthWidget:resetPosition()
    if self.config.positions then
        self.config.positions[self.playerNum] = nil
    end
    self.hasSavedPosition = false
    self:rebuildLayout()
    LatteNightStatsConfig.save(self.config)
end

-- Lays the HUD out at the configured scale. When it is too tall even with
-- shortened lists, tries smaller scales, then leaves out the section headings,
-- and as a last resort falls back to the compact row.
function LatteNightHealthWidget:rebuildLayout()
    local wanted = LatteNightStatsConfig.getScale(self.config, self.playerNum)
    local scale = wanted
    local mode = self.config.compact and "compact" or "full"
    while not self:layoutAt(scale, mode) do
        if scale > MIN_SCALE then
            scale = math.max(MIN_SCALE, scale - 0.1)
        elseif mode == "full" then
            mode = "dense"
        else
            scale, mode = wanted, "compact"
        end
    end
    self:applyPosition()
    self.layoutDirty = false
    self.resolutionDirty = false
end

-- mode: "full", "dense" (no section headings) or "compact" (a single row).
-- Returns false when the vertical layout is too tall for the screen.
function LatteNightHealthWidget:layoutAt(scale, mode)
    local config = self.config
    local compact = mode == "compact"
    local snapshot = self.snapshot or LatteNightStatsProviders.collect(self:resolvePlayer())
    if not self.snapshot then
        self.snapshot = snapshot
        self.snapshotSignature = snapshot.signature
    end

    local font = scale >= 1.35 and UIFont.Medium or UIFont.Small
    local tm = getTextManager()
    local lineH = tm:getFontHeight(font)
    local pad = math.max(5, math.floor(8 * scale + 0.5))
    local iconSize = math.max(10, math.min(28, math.floor(16 * scale + 0.5)))
    local buttonSize = math.max(14, math.min(28, math.floor(18 * scale + 0.5)))
    local barH = math.max(4, math.min(14, math.floor(9 * scale + 0.5)))
    local rowGap = math.max(2, math.floor(3 * scale + 0.5))
    local sectionGap = math.max(3, math.floor(6 * scale + 0.5))
    local headingH = lineH + math.max(2, math.floor(3 * scale + 0.5))
    local iconGap = math.max(3, math.floor(4 * scale + 0.5))
    local showIcons = config.icons and true or false
    local labelH = showIcons and math.max(lineH, iconSize) or lineH
    local statRowH = labelH + 1 + barH
    local headerH = math.max(lineH + 8, buttonSize + 8)
    local maxW = math.max(150, select(3, getScreenBounds(self.playerNum)) - 16)
    local baseWidth = math.max(180, math.min(420, math.floor(260 * scale + 0.5)))

    -- Auto-hide folds the widget down to its header strip while every
    -- enabled section is normal. The header stays clickable so the user can
    -- still reach the settings button.
    local autoHidden = false
    if config.autoHide and snapshot.alive and not self.autoHideSuppressed then
        autoHidden = not LatteNightStatsProviders.hasEnabledAlert(snapshot, config)
    end
    self.autoHidden = autoHidden

    self.scale = scale
    self.font = font
    self.lineH = lineH
    self.pad = pad
    self.iconSize = iconSize
    self.buttonSize = buttonSize
    self.barH = barH
    self.rowGap = rowGap
    self.sectionGap = sectionGap
    self.headingH = headingH
    self.iconGap = iconGap
    self.labelH = labelH
    self.statRowH = statRowH
    self.headerH = headerH
    self.showIcons = showIcons

    local bodyVisible = not config.collapsed and not self.autoHidden
    local width = baseWidth
    local height = headerH
    local entries = {}
    local compactItems = {}
    local compactRowY = 0
    local compactRowH = 0
    local compactFont = font
    local fits = true

    if bodyVisible and compact then
        -- Build the single-row strip first so its natural width is known.
        compactFont = UIFont.Small
        local cLineH = tm:getFontHeight(compactFont)
        compactRowH = math.max(showIcons and iconSize or 0, cLineH)
        local itemPad = math.max(2, math.floor(4 * scale + 0.5))
        local itemGap = math.max(3, math.floor(5 * scale + 0.5))
        local itemTextGap = math.max(2, math.floor(3 * scale + 0.5))

        local compactArrowSize = math.max(5, math.floor(7 * scale + 0.5))
        local compactArrowGap = math.max(3, math.floor(4 * scale + 0.5))

        local function addCompactItem(item)
            local textW = tm:MeasureStringX(compactFont, item.text)
            local iconW = (showIcons and item.icon) and (iconSize + itemTextGap) or 0
            local arrowReserve = 0
            if item.kind == "scalar" and config.trends then
                arrowReserve = compactArrowSize + compactArrowGap
            end
            item.arrowSize = compactArrowSize
            item.arrowGap = compactArrowGap
            item.arrowReserve = arrowReserve
            item.w = itemPad * 2 + iconW + textW + arrowReserve
            compactItems[#compactItems + 1] = item
        end

        for i = 1, #LatteNightStatsProviders.SECTION_ORDER do
            local section = LatteNightStatsProviders.SECTION_ORDER[i]
            if config.sections[section] then
                if section == "injuries" then
                    if #snapshot.damagedParts > 0 then
                        local alert = snapshot.sectionAlert.injuries
                        addCompactItem({
                            kind = "injuries",
                            icon = "media/ui/Moodles/32/Status_InjuredMinor.png",
                            text = tostring(#snapshot.damagedParts) .. (alert and config.warnings and " !" or ""),
                            warn = alert,
                            crit = snapshot.sectionCritical.injuries,
                            tooltipTitle = LatteNightStatsText.get("SectionInjuries"),
                            tooltipDesc = LatteNightStatsText.get("TooltipInjuries"),
                        })
                    end
                elseif section == "effects" then
                    if #snapshot.effects > 0 then
                        local alert = snapshot.sectionAlert.effects
                        addCompactItem({
                            kind = "effects",
                            icon = "media/ui/Moodles/32/Status_Bleeding.png",
                            text = tostring(#snapshot.effects) .. (alert and config.warnings and " !" or ""),
                            warn = alert,
                            crit = snapshot.sectionCritical.effects,
                            tooltipTitle = LatteNightStatsText.get("SectionEffects"),
                            tooltipDesc = LatteNightStatsText.get("TooltipEffects"),
                        })
                    end
                else
                    local ids = snapshot.sectionScalars[section] or {}
                    for j = 1, #ids do
                        local id = ids[j]
                        local entry = snapshot.scalars[id]
                        if entry then
                            addCompactItem({
                                kind = "scalar",
                                id = id,
                                icon = entry.icon,
                                text = self:getValueText(entry),
                                severity = entry.severity,
                                warn = entry.warn,
                                crit = entry.crit,
                                tooltipTitle = LatteNightStatsText.get(entry.def.label),
                                tooltipDesc = LatteNightStatsText.get(entry.def.tooltip),
                            })
                        end
                    end
                end
            end
        end

        if #compactItems == 0 then
            compactItems[#compactItems + 1] = {
                kind = "text",
                x = pad,
                w = tm:MeasureStringX(compactFont, LatteNightStatsText.get("NoSections")),
                text = LatteNightStatsText.get("NoSections"),
                icon = nil,
                tooltipTitle = nil,
                tooltipDesc = nil,
            }
            width = math.max(math.floor(120 * scale), compactItems[1].w + pad * 2)
            width = math.min(maxW, width)
        else
            local function compactTotal()
                local total = 0
                for i = 1, #compactItems do
                    total = total + compactItems[i].w
                    if i < #compactItems then total = total + itemGap end
                end
                return total
            end
            local totalW = compactTotal()
            if totalW + pad * 2 > maxW then
                -- If the row cannot fit on screen, drop the reserved trend
                -- arrow space so more values remain visible.
                for i = 1, #compactItems do
                    local item = compactItems[i]
                    if item.arrowReserve and item.arrowReserve > 0 then
                        item.w = item.w - item.arrowReserve
                        item.arrowReserve = 0
                    end
                end
                totalW = compactTotal()
            end
            local cursor = pad
            for i = 1, #compactItems do
                local item = compactItems[i]
                item.x = cursor
                cursor = cursor + item.w + itemGap
            end
            width = math.max(math.floor(140 * scale), totalW + pad * 2)
            width = math.min(maxW, width)
        end
        compactRowY = headerH + pad
        height = compactRowY + compactRowH + pad
        self.layoutCompact = true
    else
        self.layoutCompact = false
        width = math.min(maxW, baseWidth)
    end

    self:setWidth(width)

    local contentW = width - pad * 2
    local tooltipRects = {}

    -- Header interactive rects and their hover tooltips.
    local gearRect = {
        x = width - pad - buttonSize,
        y = math.floor((headerH - buttonSize) / 2),
        w = buttonSize,
        h = buttonSize,
    }
    local chevronRect = {
        x = gearRect.x - buttonSize - math.max(2, math.floor(3 * scale)),
        y = gearRect.y,
        w = buttonSize,
        h = buttonSize,
    }
    self.gearRect = gearRect
    self.chevronRect = chevronRect
    tooltipRects[#tooltipRects + 1] = {
        x = gearRect.x, y = gearRect.y, w = gearRect.w, h = gearRect.h,
        title = LatteNightStatsText.get("SettingsButton"),
        desc = "",
    }
    tooltipRects[#tooltipRects + 1] = {
        x = chevronRect.x, y = chevronRect.y, w = chevronRect.w, h = chevronRect.h,
        title = LatteNightStatsText.get(bodyVisible and "Collapse" or "Expand"),
        desc = "",
    }

    if bodyVisible and not compact then
        local headerRects = #tooltipRects
        local rowsGap = math.max(1, math.floor(2 * scale))
        -- List rows left out for lack of room: section -> { rows, count }.
        local hidden = {}

        local function layoutRows()
            entries = {}
            for i = #tooltipRects, headerRects + 1, -1 do
                tooltipRects[i] = nil
            end
            local y = headerH + math.floor(pad * 0.5)
            local enabledCount = 0
            local firstSection = true

            local function addEntry(entry)
                entries[#entries + 1] = entry
                return entry
            end

            -- "and N more" under a shortened list; its tooltip names them.
            local function addMoreRow(left, titleKey, rows, nameKey, rowY)
                if not left or left.count == 0 then return rowY end
                local names = {}
                for i = 1, #rows do
                    if left.rows[i] then names[#names + 1] = rows[i][nameKey] end
                end
                addEntry({
                    kind = "text",
                    text = LatteNightStatsText.get("MoreRows", tostring(left.count)),
                    dim = true,
                    y = rowY,
                    h = lineH,
                })
                tooltipRects[#tooltipRects + 1] = {
                    x = pad, y = rowY, w = contentW, h = lineH,
                    title = LatteNightStatsText.get(titleKey),
                    desc = table.concat(names, ", "),
                }
                return rowY + lineH + rowsGap
            end

            for s = 1, #LatteNightStatsProviders.SECTION_ORDER do
                local section = LatteNightStatsProviders.SECTION_ORDER[s]
                if config.sections[section] then
                    enabledCount = enabledCount + 1
                    if not firstSection then
                        y = y + sectionGap
                    end
                    firstSection = false

                    if mode ~= "dense" then
                        addEntry({
                            kind = "heading",
                            textKey = LatteNightStatsProviders.SECTION_TITLE[section],
                            y = y,
                            h = headingH,
                        })
                        y = y + headingH + math.max(1, math.floor(scale))
                    end

                    if section == "health" then
                        addEntry({ kind = "stat", id = "health", y = y, h = statRowH })
                        tooltipRects[#tooltipRects + 1] = {
                            x = pad, y = y, w = contentW, h = statRowH,
                            title = LatteNightStatsText.get("StatHealth"),
                            desc = LatteNightStatsText.get("TooltipHealth"),
                        }
                        y = y + statRowH + math.max(1, math.floor(2 * scale))
                        addEntry({ kind = "status", y = y, h = lineH })
                        y = y + lineH
                    elseif section == "injuries" then
                        local parts = snapshot.damagedParts
                        if #parts == 0 then
                            addEntry({
                                kind = "text",
                                text = LatteNightStatsText.get("NoInjuries"),
                                dim = true,
                                y = y,
                                h = lineH,
                            })
                            y = y + lineH
                        else
                            local left = hidden.injuries and hidden.injuries.rows or {}
                            for i = 1, #parts do
                                if not left[i] then
                                    local part = parts[i]
                                    local tagsText = fitWoundTags(part.tags, contentW - math.floor(4 * scale), font)
                                    local totalH = lineH + (tagsText ~= "" and lineH or 0)
                                    addEntry({
                                        kind = "part",
                                        index = i,
                                        y = y,
                                        h = totalH,
                                        tagsText = tagsText,
                                    })
                                    tooltipRects[#tooltipRects + 1] = {
                                        x = pad, y = y, w = contentW, h = totalH,
                                        title = part.name,
                                        desc = string.format("%d%%", math.floor(part.health + 0.5)) .. (tagsText ~= "" and (" - " .. tagsText) or ""),
                                    }
                                    y = y + totalH + rowsGap
                                end
                            end
                            y = addMoreRow(hidden.injuries, "SectionInjuries", parts, "name", y) - rowsGap
                        end
                    elseif section == "effects" then
                        local effects = snapshot.effects
                        if #effects == 0 then
                            addEntry({
                                kind = "text",
                                text = LatteNightStatsText.get("NoEffects"),
                                dim = true,
                                y = y,
                                h = lineH,
                            })
                            y = y + lineH
                        else
                            local left = hidden.effects and hidden.effects.rows or {}
                            for i = 1, #effects do
                                if not left[i] then
                                    addEntry({ kind = "effect", index = i, y = y, h = lineH })
                                    tooltipRects[#tooltipRects + 1] = {
                                        x = pad, y = y, w = contentW, h = lineH,
                                        title = effects[i].label,
                                        desc = LatteNightStatsText.get("TooltipEffects"),
                                    }
                                    y = y + lineH + rowsGap
                                end
                            end
                            y = addMoreRow(hidden.effects, "SectionEffects", effects, "label", y) - rowsGap
                        end
                    else
                        local ids = snapshot.sectionScalars[section] or {}
                        for i = 1, #ids do
                            local id = ids[i]
                            local entry = snapshot.scalars[id]
                            if entry then
                                addEntry({ kind = "stat", id = id, y = y, h = statRowH })
                                tooltipRects[#tooltipRects + 1] = {
                                    x = pad, y = y, w = contentW, h = statRowH,
                                    title = LatteNightStatsText.get(entry.def.label),
                                    desc = LatteNightStatsText.get(entry.def.tooltip),
                                }
                                y = y + statRowH
                                if i < #ids then
                                    y = y + rowGap
                                end
                            end
                        end
                    end
                end
            end

            if enabledCount == 0 then
                y = headerH + pad
                addEntry({
                    kind = "text",
                    text = LatteNightStatsText.get("NoSections"),
                    dim = true,
                    y = y,
                    h = lineH,
                })
                y = y + lineH
            end

            height = math.max(headerH + pad, y + pad)
        end

        layoutRows()
        local excess = height - self:getMaxHeight()

        local function shorten(section, rows, importance, heightOf)
            if excess <= 0 or not config.sections[section] or #rows <= MIN_LIST_ROWS + 1 then return end
            local moreH = lineH + rowsGap
            local out, count, gained = rowsToHide(rows, excess + moreH, importance, heightOf)
            hidden[section] = { rows = out, count = count }
            excess = excess - gained + moreH
        end

        if excess > 0 then
            shorten("injuries", snapshot.damagedParts,
                function(part) return 100 - part.health end,
                function(part) return (#part.tags > 0 and lineH * 2 or lineH) + rowsGap end)
            shorten("effects", snapshot.effects,
                function(effect) return effect.severity end,
                function() return lineH + rowsGap end)
            layoutRows()
            fits = height <= self:getMaxHeight()
        end
    elseif bodyVisible and compact then
        for i = 1, #compactItems do
            local item = compactItems[i]
            if item.tooltipTitle then
                tooltipRects[#tooltipRects + 1] = {
                    x = item.x, y = compactRowY, w = item.w, h = compactRowH,
                    title = item.tooltipTitle,
                    desc = item.tooltipDesc,
                }
            end
        end
    end

    self.bodyEntries = entries
    self.compactItems = compactItems
    self.compactRowY = compactRowY
    self.compactRowH = compactRowH
    self.compactFont = compactFont
    self.tooltipRects = tooltipRects

    self:setHeight(math.max(headerH, height))
    return fits
end

local function drawTrendArrow(widget, x, y, size, up, r, g, b)
    local h = math.max(4, math.floor(size * 0.75 + 0.5))
    local w = math.max(5, size)
    for row = 0, h - 1 do
        local frac = (row + 1) / h
        if not up then
            frac = (h - row) / h
        end
        local rowW = math.max(1, math.floor(w * frac + 0.5))
        local offset = math.floor((w - rowW) / 2)
        widget:drawRect(x + offset, y + row, rowW, 1, 1, r, g, b)
    end
end

function LatteNightHealthWidget:drawIcon(iconPath, x, y, size, alpha)
    if not self.showIcons then return false end
    local tex = self:getTextureCached(iconPath)
    if not tex then return false end
    self:drawTextureScaled(tex, x, y, size, size, alpha or 1, 1, 1, 1)
    return true
end

function LatteNightHealthWidget:renderHeader()
    local scale = self.scale
    local pad = self.pad
    local font = self.font
    local lineH = self.lineH
    local config = self.config
    local snapshot = self.snapshot

    local hasAlert = snapshot and LatteNightStatsProviders.hasEnabledAlert(snapshot, config)
    local hasCrit = snapshot and LatteNightStatsProviders.hasEnabledCritical(snapshot, config)
    local tr, tg, tb = COLOR_TITLE.r, COLOR_TITLE.g, COLOR_TITLE.b
    if config.warnings and hasAlert then
        tr, tg, tb = palette(0.9, config.colorBlind)
    end

    local title = LatteNightStatsText.get("Title")
    local titleY = math.floor((self.headerH - lineH) / 2)
    self:drawText(title, pad, titleY, tr, tg, tb, 1, font)

    if self.autoHidden and snapshot and snapshot.alive then
        local okText = getText("IGUI_health_ok")
        if okText and okText ~= "" then
            local titleW = getTextManager():MeasureStringX(font, title)
            local okW = getTextManager():MeasureStringX(font, okText)
            local okX = pad + titleW + math.floor(6 * scale)
            if okX + okW < self.chevronRect.x - 4 then
                self:drawText(okText, okX, titleY, COLOR_DIM.r, COLOR_DIM.g, COLOR_DIM.b, 1, font)
            end
        end
    end

    local mx, my = self:getMouseX(), self:getMouseY()
    local function drawHeaderButton(rect, texturePath)
        local hovered = pointInRect(mx, my, rect)
        if hovered then
            self:drawRect(rect.x, rect.y, rect.w, rect.h, 0.28, COLOR_BUTTON_HOVER.r, COLOR_BUTTON_HOVER.g, COLOR_BUTTON_HOVER.b)
        end
        local tex = self:getTextureCached(texturePath)
        if tex then
            self:drawTextureScaled(tex, rect.x, rect.y, rect.w, rect.h, hovered and 1 or 0.9, 1, 1, 1)
        end
    end

    local bodyVisible = self:isBodyVisible()
    drawHeaderButton(self.chevronRect, bodyVisible and "media/ui/Moodle_chevron_up.png" or "media/ui/Moodle_chevron_down.png")
    drawHeaderButton(self.gearRect, "media/ui/inventoryPanes/Button_Gear.png")

    local separatorY = self.headerH - 1
    if bodyVisible then
        self:drawRect(pad, separatorY, self.width - pad * 2, 1, 0.30, 0.78, 0.64, 0.42)
    end
end

function LatteNightHealthWidget:renderCompact()
    local snapshot = self.snapshot
    local config = self.config
    local font = self.compactFont
    local lineH = getTextManager():getFontHeight(font)
    local iconSize = self.iconSize
    local rowH = self.compactRowH
    local rowY = self.compactRowY
    local pad = self.pad
    local itemPad = math.max(2, math.floor(4 * self.scale + 0.5))
    local now = nowMs()

    for i = 1, #self.compactItems do
        local item = self.compactItems[i]
        local x = item.x
        if item.kind == "text" then
            self:drawText(item.text, x, rowY + math.floor((rowH - lineH) / 2), COLOR_DIM.r, COLOR_DIM.g, COLOR_DIM.b, 1, font)
        else
            local alert = config.warnings and item.warn
            local bgA = alert and 0.28 or 0.16
            self:drawRect(x, rowY, item.w, rowH, bgA, 0.10, 0.10, 0.12)
            if alert then
                local br, bg, bb = palette(item.crit and 0.9 or 0.6, config.colorBlind)
                self:drawRectBorder(x, rowY, item.w, rowH, 0.75, br, bg, bb)
            end
            local textX = x + itemPad
            if self.showIcons and item.icon then
                local iconY = rowY + math.floor((rowH - iconSize) / 2)
                if self:drawIcon(item.icon, textX, iconY, iconSize, 1) then
                    textX = textX + iconSize + math.max(2, math.floor(3 * self.scale + 0.5))
                end
            end
            local r, g, b = COLOR_TEXT.r, COLOR_TEXT.g, COLOR_TEXT.b
            if item.kind == "scalar" then
                local entry = snapshot.scalars[item.id]
                if entry then
                    r, g, b = palette(entry.severity, config.colorBlind)
                end
            else
                r, g, b = palette(item.crit and 0.9 or 0.6, config.colorBlind)
            end
            local textY = rowY + math.floor((rowH - lineH) / 2)
            self:drawText(item.text, textX, textY, r, g, b, 1, font)

            if item.kind == "scalar" and config.trends and item.arrowReserve and item.arrowReserve > 0 then
                local trend = self.trends[item.id]
                if trend and (now - trend.time) <= TREND_DURATION_MS then
                    local improve = trend.improve
                    if improve == nil then
                        local def = snapshot.scalars[item.id] and snapshot.scalars[item.id].def
                        improve = (def and def.invert and trend.dir < 0) or ((not def or not def.invert) and trend.dir > 0)
                    end
                    local ar, ag, ab = palette(improve and 0.15 or 0.9, config.colorBlind)
                    local arrowX = x + item.w - itemPad - item.arrowSize
                    local arrowH = math.max(4, math.floor(item.arrowSize * 0.75 + 0.5))
                    local arrowY = rowY + math.floor((rowH - arrowH) / 2)
                    drawTrendArrow(self, arrowX, arrowY, item.arrowSize, trend.dir > 0, ar, ag, ab)
                end
            end
        end
    end
end

function LatteNightHealthWidget:renderVertical()
    local snapshot = self.snapshot
    local config = self.config
    local font = self.font
    local pad = self.pad
    local contentW = self.width - pad * 2
    local lineH = self.lineH
    local iconSize = self.iconSize
    local iconGap = self.iconGap
    local labelH = self.labelH
    local barH = self.barH
    local scale = self.scale
    local now = nowMs()
    local colorBlind = config.colorBlind

    for i = 1, #self.bodyEntries do
        local e = self.bodyEntries[i]
        local y = e.y
        if e.kind == "heading" then
            self:drawText(LatteNightStatsText.get(e.textKey), pad, y, COLOR_TITLE.r, COLOR_TITLE.g, COLOR_TITLE.b, 0.95, font)
        elseif e.kind == "text" then
            self:drawText(e.text, pad, y, COLOR_DIM.r, COLOR_DIM.g, COLOR_DIM.b, 1, font)
        elseif e.kind == "stat" then
            local entry = snapshot.scalars[e.id]
            if entry then
                local r, g, b = palette(entry.severity, colorBlind)
                local textY = y + math.floor((labelH - lineH) / 2)
                local textX = pad
                if self.showIcons and entry.icon then
                    local iconY = y + math.floor((labelH - iconSize) / 2)
                    if self:drawIcon(entry.icon, pad, iconY, iconSize, 1) then
                        textX = pad + iconSize + iconGap
                    end
                end
                local label = LatteNightStatsText.get(entry.def.label)
                local valueText = self:getValueText(entry)
                self:drawText(label, textX, textY, COLOR_TEXT.r, COLOR_TEXT.g, COLOR_TEXT.b, 1, font)
                self:drawTextRight(valueText, self.width - pad, textY, r, g, b, 1, font)

                if config.trends then
                    local trend = self.trends[e.id]
                    if trend and (now - trend.time) <= TREND_DURATION_MS then
                        local valueW = getTextManager():MeasureStringX(font, valueText)
                        local arrowSize = math.max(5, math.floor(7 * scale + 0.5))
                        local arrowX = self.width - pad - valueW - arrowSize - math.max(3, math.floor(4 * scale))
                        local improve = trend.improve
                        if improve == nil then
                            improve = (entry.def.invert and trend.dir < 0) or ((not entry.def.invert) and trend.dir > 0)
                        end
                        local ar, ag, ab = palette(improve and 0.15 or 0.9, colorBlind)
                        local arrowY = textY + math.max(0, math.floor((lineH - math.floor(arrowSize * 0.75 + 0.5)) / 2))
                        drawTrendArrow(self, arrowX, arrowY, arrowSize, trend.dir > 0, ar, ag, ab)
                    end
                end

                local barY = y + labelH + 1
                self:drawRect(pad, barY, contentW, barH, COLOR_BAR_BG.a, COLOR_BAR_BG.r, COLOR_BAR_BG.g, COLOR_BAR_BG.b)
                local fill = clamp01(entry.bar)
                if fill > 0 then
                    local fillW = math.max(1, math.floor(contentW * fill + 0.5))
                    self:drawRect(pad, barY, fillW, barH, 1, r, g, b)
                end
                self:drawRectBorder(pad, barY, contentW, barH, COLOR_BAR_BORDER.a, COLOR_BAR_BORDER.r, COLOR_BAR_BORDER.g, COLOR_BAR_BORDER.b)
            end
        elseif e.kind == "status" then
            local health = snapshot.scalars.health
            if health then
                local r, g, b = palette(health.severity, colorBlind)
                local statusText = getText(snapshot.healthStatusKey)
                self:drawText(statusText, pad, y, r, g, b, 1, font)
            end
        elseif e.kind == "part" then
            local part = snapshot.damagedParts[e.index]
            if part then
                local severity = 1 - clamp01(part.health / 100)
                local r, g, b = palette(severity, colorBlind)
                self:drawText(part.name, pad, y, COLOR_TEXT.r, COLOR_TEXT.g, COLOR_TEXT.b, 1, font)
                self:drawTextRight(string.format("%d%%", math.floor(part.health + 0.5)), self.width - pad, y, r, g, b, 1, font)
                if e.tagsText and e.tagsText ~= "" then
                    self:drawText(e.tagsText, pad + math.floor(4 * scale), y + lineH, COLOR_WOUND.r, COLOR_WOUND.g, COLOR_WOUND.b, 1, font)
                end
            end
        elseif e.kind == "effect" then
            local effect = snapshot.effects[e.index]
            if effect then
                local r, g, b = palette(effect.severity >= 2 and 0.9 or 0.6, colorBlind)
                self:drawText("- " .. effect.label, pad, y, r, g, b, 1, font)
            end
        end
    end
end

function LatteNightHealthWidget:updateTooltip()
    local config = self.config
    if not config.tooltips or (self.settingsPanel and self.settingsPanel:isVisible()) then
        self:hideTooltip()
        return
    end
    local mx, my = self:getMouseX(), self:getMouseY()
    local rect = nil
    for i = 1, #self.tooltipRects do
        local r = self.tooltipRects[i]
        if pointInRect(mx, my, r) then
            rect = r
            break
        end
    end
    if not rect then
        self:hideTooltip()
        return
    end
    local tooltip = self:ensureTooltip()
    tooltip:show(rect.title, rect.desc, self.scale)
    local sL, sT, sW, sH = getScreenBounds(self.playerNum)
    tooltip:place(getMouseX(), getMouseY(), sL, sT, sW, sH)
end

function LatteNightHealthWidget:render()
    ISPanel.render(self)
    if not self.snapshot then return end

    self:renderHeader()
    if self:isBodyVisible() then
        if self.layoutCompact then
            self:renderCompact()
        else
            self:renderVertical()
        end
    end
    if not self.windowHidden then
        self:updateTooltip()
    end
end

function LatteNightHealthWidget:toggleExpanded()
    if self.autoHidden then
        self.autoHideSuppressed = true
        self.config.collapsed = false
    else
        self.config.collapsed = not self.config.collapsed
    end
    LatteNightStatsConfig.save(self.config)
    self:layoutChanged()
    self:update()
end

function LatteNightHealthWidget:toggleSettings()
    if self.settingsPanel and self.settingsPanel:isVisible() then
        self.settingsPanel:closePanel()
        return
    end
    self:hideTooltip()
    if not self.settingsPanel then
        self.settingsPanel = LatteNightStatsSettingsPanel:new(self.config, self)
        self.settingsPanel:initialise()
        self.settingsPanel:addToUIManager()
        -- A new panel starts out visible, and open() centres only a hidden one.
        self.settingsPanel:setVisible(false)
    end
    self.settingsPanel:open()
end

function LatteNightHealthWidget:onMouseDown(x, y)
    local mx, my = self:getMouseX(), self:getMouseY()
    if pointInRect(mx, my, self.chevronRect) then
        self.pressedButton = "chevron"
        return
    end
    if pointInRect(mx, my, self.gearRect) then
        self.pressedButton = "gear"
        return
    end
    self.dragStartX = self:getX()
    self.dragStartY = self:getY()
    ISPanel.onMouseDown(self, x, y)
end

function LatteNightHealthWidget:onMouseUp(x, y)
    local pressedButton = self.pressedButton
    self.pressedButton = nil
    if pressedButton then
        local mx, my = self:getMouseX(), self:getMouseY()
        if pressedButton == "chevron" and pointInRect(mx, my, self.chevronRect) then
            self:toggleExpanded()
        elseif pressedButton == "gear" and pointInRect(mx, my, self.gearRect) then
            self:toggleSettings()
        end
        self.moving = false
        return
    end
    local wasMoving = self.moving
    ISPanel.onMouseUp(self, x, y)
    if wasMoving then
        self:clampPositionToScreen()
        if self.dragStartX ~= self:getX() or self.dragStartY ~= self:getY() then
            self:savePosition()
        end
    end
end

function LatteNightHealthWidget:onMouseUpOutside(x, y)
    self.pressedButton = nil
    local wasMoving = self.moving
    ISPanel.onMouseUpOutside(self, x, y)
    if wasMoving then
        self:clampPositionToScreen()
        if self.dragStartX ~= self:getX() or self.dragStartY ~= self:getY() then
            self:savePosition()
        end
    end
end

function LatteNightHealthWidget:destroy()
    self:hideTooltip()
    if self.tooltip then
        self.tooltip:destroy()
        self.tooltip = nil
    end
    if self.settingsPanel then
        self.settingsPanel:destroy()
        self.settingsPanel = nil
    end
    self:removeFromUIManager()
    self.javaObject = nil
end

return LatteNightHealthWidget
