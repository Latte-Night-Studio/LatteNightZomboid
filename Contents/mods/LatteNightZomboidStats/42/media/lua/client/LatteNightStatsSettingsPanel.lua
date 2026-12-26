-- LatteNightStatsSettingsPanel
-- In-game settings window opened from the stats widget gear button.
-- Client-side only; changes are applied immediately and persisted by
-- LatteNightStatsConfig.

if LatteNightStatsSettingsPanel then
    return LatteNightStatsSettingsPanel
end

require "ISUI/ISPanel"
require "LatteNightStatsText"
require "LatteNightStatsConfig"

LatteNightStatsSettingsPanel = ISPanel:derive("LatteNightStatsSettingsPanel")

local TOGGLE_ROWS_LEFT = {
    { id = "health", label = "OptHealth" },
    { id = "injuries", label = "OptInjuries" },
    { id = "endurance", label = "OptEndurance" },
    { id = "needs", label = "OptNeeds" },
    { id = "condition", label = "OptCondition" },
    { id = "climate", label = "OptClimate" },
    { id = "effects", label = "OptEffects" },
}

local TOGGLE_ROWS_RIGHT = {
    { key = "compact", label = "OptCompact" },
    { key = "autoHide", label = "OptAutoHide" },
    { key = "warnings", label = "OptWarnings" },
    { key = "colorBlind", label = "OptColorBlind" },
    { key = "icons", label = "OptIcons" },
    { key = "hideWithWindows", label = "OptHideWithWindows" },
    { key = "tooltips", label = "OptTooltips" },
    { key = "trends", label = "OptTrends" },
}

local FOOTER_BUTTONS = {
    { id = "resetPos", label = "ResetPosition" },
    { id = "resetSettings", label = "ResetSettings" },
    { id = "close", label = "Close" },
}

local function pointInRect(px, py, rect)
    return px >= rect.x and px < rect.x + rect.w and py >= rect.y and py < rect.y + rect.h
end

function LatteNightStatsSettingsPanel:new(config, ownerWidget)
    local o = ISPanel:new(0, 0, 100, 100)
    setmetatable(o, self)
    self.__index = self
    o.config = config
    o.ownerWidget = ownerWidget
    o.playerNum = ownerWidget and ownerWidget.playerNum or 0
    o.background = true
    o.moveWithMouse = true
    o.keepOnScreen = false
    o.backgroundColor = { r = 0.07, g = 0.07, b = 0.09, a = 0.96 }
    o.borderColor = { r = 0.72, g = 0.58, b = 0.42, a = 0.95 }
    o.rows = {}
    o.rowRects = {}
    o.actionRects = {}
    o.pressed = nil
    o:buildRows()
    o:rebuildLayout()
    return o
end

function LatteNightStatsSettingsPanel:buildRows()
    self.rows = {}
    local config = self.config
    local owner = self.ownerWidget

    local function addRow(row)
        self.rows[#self.rows + 1] = row
        return row
    end

    for i = 1, #TOGGLE_ROWS_LEFT do
        local def = TOGGLE_ROWS_LEFT[i]
        local section = def.id
        addRow({
            kind = "toggle",
            column = 1,
            id = "section:" .. section,
            labelKey = def.label,
            getter = function() return config.sections[section] == true end,
            setter = function()
                config.sections[section] = not config.sections[section]
                LatteNightStatsConfig.save(config)
                if owner and owner.onConfigChanged then owner:onConfigChanged() end
            end,
        })
    end

    for i = 1, #TOGGLE_ROWS_RIGHT do
        local def = TOGGLE_ROWS_RIGHT[i]
        local key = def.key
        addRow({
            kind = "toggle",
            column = 2,
            id = "option:" .. key,
            labelKey = def.label,
            getter = function() return config[key] == true end,
            setter = function()
                config[key] = not config[key]
                LatteNightStatsConfig.save(config)
                if owner and owner.onConfigChanged then owner:onConfigChanged() end
            end,
        })
    end

    addRow({
        kind = "button",
        column = 2,
        id = "scale",
        labelKey = "Scale",
        getLabel = function()
            return LatteNightStatsText.get("Scale", LatteNightStatsConfig.getScaleModeLabel(config))
        end,
        action = function()
            LatteNightStatsConfig.cycleScaleMode(config)
            LatteNightStatsConfig.save(config)
            if owner and owner.onConfigChanged then owner:onConfigChanged() end
        end,
    })
end

function LatteNightStatsSettingsPanel:rebuildLayout()
    local font = UIFont.Small
    local tm = getTextManager()
    local lineH = tm:getFontHeight(font)
    local pad = 10
    local colGap = 18
    local rowH = math.max(20, lineH + 6)
    local headerH = lineH + 18
    local groupH = lineH + 6
    local footerH = math.max(24, lineH + 8)
    local checkboxSize = math.max(10, math.floor(lineH * 0.72))

    local maxLeft = 0
    local maxRight = 0
    local countLeft = 0
    local countRight = 0
    for i = 1, #self.rows do
        local row = self.rows[i]
        local width = 0
        if row.getLabel then
            width = tm:MeasureStringX(font, row.getLabel())
        else
            width = tm:MeasureStringX(font, LatteNightStatsText.get(row.labelKey))
        end
        if row.kind == "toggle" then
            width = width + checkboxSize + 8
        end
        if row.column == 1 then
            if width > maxLeft then maxLeft = width end
            countLeft = countLeft + 1
        else
            if width > maxRight then maxRight = width end
            countRight = countRight + 1
        end
    end

    local function playerBounds()
        local sL = getPlayerScreenLeft and getPlayerScreenLeft(self.playerNum) or 0
        local sT = getPlayerScreenTop and getPlayerScreenTop(self.playerNum) or 0
        local sW = getPlayerScreenWidth and getPlayerScreenWidth(self.playerNum) or 0
        local sH = getPlayerScreenHeight and getPlayerScreenHeight(self.playerNum) or 0
        if not sW or sW <= 0 then sW = getCore():getScreenWidth() end
        if not sH or sH <= 0 then sH = getCore():getScreenHeight() end
        return sL, sT, sW, sH
    end
    local _, _, screenW, screenH = playerBounds()
    local maxPanelW = math.max(300, screenW - 24)
    local colW = math.max(maxLeft, maxRight) + 22
    local minColW = 180
    if colW < minColW then colW = minColW end
    local panelW = pad * 2 + colW * 2 + colGap
    if panelW > maxPanelW then
        local available = maxPanelW - pad * 2 - colGap
        colW = math.max(130, math.floor(available / 2))
        panelW = pad * 2 + colW * 2 + colGap
    end

    local maxRows = math.max(countLeft, countRight)
    local panelH = headerH + pad + groupH + maxRows * rowH + 10 + footerH + pad
    local maxPanelH = math.max(220, screenH - 24)
    if panelH > maxPanelH then
        -- Tighten rows on very small resolutions instead of clipping controls.
        local overflow = panelH - maxPanelH
        local shrink = math.ceil(overflow / math.max(1, maxRows))
        rowH = math.max(math.max(14, lineH - 2), rowH - shrink)
        panelH = headerH + pad + groupH + maxRows * rowH + 10 + footerH + pad
    end

    self:setWidth(math.max(100, math.floor(panelW)))
    self:setHeight(math.max(80, math.floor(panelH)))
    self:publishLayout(pad, colGap, colW, rowH, headerH, groupH, footerH, checkboxSize, lineH, font)
end

function LatteNightStatsSettingsPanel:publishLayout(pad, colGap, colW, rowH, headerH, groupH, footerH, checkboxSize, lineH, font)
    self.pad = pad
    self.colGap = colGap
    self.colW = colW
    self.rowH = rowH
    self.headerH = headerH
    self.groupH = groupH
    self.footerH = footerH
    self.checkboxSize = checkboxSize
    self.lineH = lineH
    self.font = font

    local tm = getTextManager()
    local countLeft = 0
    local countRight = 0
    for i = 1, #self.rows do
        if self.rows[i].column == 1 then
            countLeft = countLeft + 1
        else
            countRight = countRight + 1
        end
    end
    local maxRows = math.max(countLeft, countRight)

    self.rowRects = {}
    local colCounts = { 0, 0 }
    local contentTop = headerH + pad + groupH
    for i = 1, #self.rows do
        local row = self.rows[i]
        local col = row.column
        local colX = pad + (col - 1) * (colW + colGap)
        local y = contentTop + colCounts[col] * rowH
        colCounts[col] = colCounts[col] + 1
        self.rowRects[i] = {
            x = colX,
            y = y,
            w = colW,
            h = rowH,
            row = row,
        }
    end

    self.actionRects = {}
    local closeSize = math.max(16, lineH)
    self.actionRects[#self.actionRects + 1] = {
        id = "close",
        x = self.width - pad - closeSize,
        y = math.floor((headerH - closeSize) / 2),
        w = closeSize,
        h = closeSize,
    }

    local footerY = self.height - pad - footerH
    local buttonX = pad
    local footerGap = 8
    local totalFooterW = 0
    local footerWidths = {}
    for i = 1, #FOOTER_BUTTONS do
        local w = tm:MeasureStringX(font, LatteNightStatsText.get(FOOTER_BUTTONS[i].label)) + 20
        footerWidths[i] = w
        totalFooterW = totalFooterW + w
    end
    totalFooterW = totalFooterW + footerGap * (#FOOTER_BUTTONS - 1)
    if totalFooterW > self.width - pad * 2 then
        local scale = (self.width - pad * 2 - footerGap * (#FOOTER_BUTTONS - 1)) / math.max(1, totalFooterW - footerGap * (#FOOTER_BUTTONS - 1))
        for i = 1, #footerWidths do
            footerWidths[i] = math.max(40, math.floor(footerWidths[i] * scale))
        end
    end
    -- Centre the footer button group.
    local usedW = 0
    for i = 1, #footerWidths do usedW = usedW + footerWidths[i] end
    usedW = usedW + footerGap * (#footerWidths - 1)
    buttonX = math.max(pad, math.floor((self.width - usedW) / 2))
    for i = 1, #FOOTER_BUTTONS do
        self.actionRects[#self.actionRects + 1] = {
            id = FOOTER_BUTTONS[i].id,
            labelKey = FOOTER_BUTTONS[i].label,
            x = buttonX,
            y = footerY,
            w = footerWidths[i],
            h = footerH,
            button = true,
        }
        buttonX = buttonX + footerWidths[i] + footerGap
    end
end

function LatteNightStatsSettingsPanel:findHit(mx, my)
    for i = 1, #self.rowRects do
        local rect = self.rowRects[i]
        if pointInRect(mx, my, rect) then
            return rect
        end
    end
    for i = 1, #self.actionRects do
        local rect = self.actionRects[i]
        if pointInRect(mx, my, rect) then
            return rect
        end
    end
    return nil
end

function LatteNightStatsSettingsPanel:activateHit(hit)
    if hit.row then
        local row = hit.row
        if row.kind == "toggle" then
            row.setter()
        elseif row.action then
            row.action()
        end
    elseif hit.id == "close" then
        self:closePanel()
    elseif hit.id == "resetPos" then
        if self.ownerWidget and self.ownerWidget.resetPosition then
            self.ownerWidget:resetPosition()
        else
            self.config.positions = {}
            LatteNightStatsConfig.save(self.config)
        end
    elseif hit.id == "resetSettings" then
        LatteNightStatsConfig.reset(self.config, false)
        LatteNightStatsConfig.save(self.config)
        if self.ownerWidget and self.ownerWidget.onConfigChanged then
            self.ownerWidget:onConfigChanged()
        end
    end
end

function LatteNightStatsSettingsPanel:onMouseDown(x, y)
    local mx, my = self:getMouseX(), self:getMouseY()
    local hit = self:findHit(mx, my)
    if hit then
        self.pressed = hit
        return
    end
    if my >= 0 and my < self.headerH and mx >= 0 and mx <= self:getWidth() then
        ISPanel.onMouseDown(self, x, y)
    end
end

function LatteNightStatsSettingsPanel:onMouseUp(x, y)
    local hit = self.pressed
    self.pressed = nil
    if hit then
        local mx, my = self:getMouseX(), self:getMouseY()
        if pointInRect(mx, my, hit) then
            self:activateHit(hit)
        end
        return
    end
    ISPanel.onMouseUp(self, x, y)
    self:clampToPlayerScreen()
end

function LatteNightStatsSettingsPanel:onMouseUpOutside(x, y)
    self.pressed = nil
    ISPanel.onMouseUpOutside(self, x, y)
    self:clampToPlayerScreen()
end

function LatteNightStatsSettingsPanel:clampToPlayerScreen()
    local playerNum = self.playerNum or 0
    local sL = getPlayerScreenLeft and getPlayerScreenLeft(playerNum) or 0
    local sT = getPlayerScreenTop and getPlayerScreenTop(playerNum) or 0
    local sW = getPlayerScreenWidth and getPlayerScreenWidth(playerNum) or 0
    local sH = getPlayerScreenHeight and getPlayerScreenHeight(playerNum) or 0
    if not sW or sW <= 0 then sW = getCore():getScreenWidth() end
    if not sH or sH <= 0 then sH = getCore():getScreenHeight() end
    local w, h = self:getWidth(), self:getHeight()
    local maxX = math.max(sL, sL + sW - w)
    local maxY = math.max(sT, sT + sH - h)
    local x = math.max(sL, math.min(self:getX(), maxX))
    local y = math.max(sT, math.min(self:getY(), maxY))
    if x ~= self:getX() then self:setX(x) end
    if y ~= self:getY() then self:setY(y) end
end

function LatteNightStatsSettingsPanel:onMouseMoveOutside(dx, dy)
    if self.moving then
        ISPanel.onMouseMoveOutside(self, dx, dy)
    end
end

function LatteNightStatsSettingsPanel:open()
    if self:isVisible() then
        self:bringToTop()
        return
    end
    self:rebuildLayout()
    local playerNum = self.playerNum or 0
    local sL = getPlayerScreenLeft(playerNum) or 0
    local sT = getPlayerScreenTop(playerNum) or 0
    local sW = getPlayerScreenWidth(playerNum) or getCore():getScreenWidth()
    local sH = getPlayerScreenHeight(playerNum) or getCore():getScreenHeight()
    local x = sL + math.floor((sW - self:getWidth()) / 2)
    local y = sT + math.floor((sH - self:getHeight()) / 2)
    if x < sL + 4 then x = sL + 4 end
    if y < sT + 4 then y = sT + 4 end
    self:setX(x)
    self:setY(y)
    self:setVisible(true)
    self:bringToTop()
end

function LatteNightStatsSettingsPanel:closePanel()
    self.pressed = nil
    self.moving = false
    self:setVisible(false)
    if self.ownerWidget then
        self.ownerWidget.settingsPanel = nil
    end
    self:removeFromUIManager()
end

function LatteNightStatsSettingsPanel:onResolutionChange()
    self:rebuildLayout()
    local playerNum = self.playerNum or 0
    local sL = getPlayerScreenLeft and getPlayerScreenLeft(playerNum) or 0
    local sT = getPlayerScreenTop and getPlayerScreenTop(playerNum) or 0
    local sW = getPlayerScreenWidth and getPlayerScreenWidth(playerNum) or 0
    local sH = getPlayerScreenHeight and getPlayerScreenHeight(playerNum) or 0
    if not sW or sW <= 0 then sW = getCore():getScreenWidth() end
    if not sH or sH <= 0 then sH = getCore():getScreenHeight() end
    local x = math.max(sL, math.min(self:getX(), math.max(sL, sL + sW - self:getWidth())))
    local y = math.max(sT, math.min(self:getY(), math.max(sT, sT + sH - self:getHeight())))
    self:setX(x)
    self:setY(y)
end

function LatteNightStatsSettingsPanel:render()
    local font = self.font or UIFont.Small
    local tm = getTextManager()
    local mx, my = self:getMouseX(), self:getMouseY()

    -- Header.
    self:drawText(LatteNightStatsText.get("SettingsTitle"), self.pad, math.floor((self.headerH - self.lineH) / 2), 0.98, 0.86, 0.66, 1, font)
    self:drawRect(self.pad, self.headerH - 1, self.width - self.pad * 2, 1, 0.35, 0.78, 0.64, 0.42)

    -- Column headings.
    local headings = { "GroupSections", "GroupDisplay" }
    local contentTop = self.headerH + self.pad
    for col = 1, 2 do
        local colX = self.pad + (col - 1) * (self.colW + self.colGap)
        self:drawText(LatteNightStatsText.get(headings[col]), colX + 2, contentTop, 0.82, 0.74, 0.62, 1, font)
    end

    -- Rows.
    for i = 1, #self.rowRects do
        local rect = self.rowRects[i]
        local row = rect.row
        local hovered = pointInRect(mx, my, rect)
        local pressed = self.pressed == rect
        if hovered or pressed then
            local alpha = pressed and 0.42 or 0.22
            self:drawRect(rect.x - 2, rect.y, rect.w + 4, rect.h - 1, alpha, 0.78, 0.64, 0.42)
        end
        local textY = rect.y + math.floor((rect.h - self.lineH) / 2)
        if row.kind == "toggle" then
            local on = row.getter and row.getter() or false
            local size = self.checkboxSize
            local boxX = rect.x + 4
            local boxY = rect.y + math.floor((rect.h - size) / 2)
            self:drawRect(boxX, boxY, size, size, 0.85, 0.10, 0.10, 0.12)
            self:drawRectBorder(boxX, boxY, size, size, 0.9, 0.66, 0.56, 0.44)
            if on then
                local inset = 3
                self:drawRect(boxX + inset, boxY + inset, size - inset * 2, size - inset * 2, 1, 0.92, 0.76, 0.48)
            end
            local r, g, b = 0.90, 0.90, 0.90
            if on then r, g, b = 1.0, 0.95, 0.84 end
            self:drawText(LatteNightStatsText.get(row.labelKey), boxX + size + 8, textY, r, g, b, 1, font)
        else
            local label
            if row.getLabel then
                label = row.getLabel()
            elseif row.labelKey then
                label = LatteNightStatsText.get(row.labelKey)
            else
                label = row.id
            end
            local boxX = rect.x - 2
            self:drawRect(boxX, rect.y, rect.w + 4, rect.h - 1, 0.28, 0.16, 0.16, 0.20)
            self:drawRectBorder(boxX, rect.y, rect.w + 4, rect.h - 1, 0.55, 0.62, 0.52, 0.40)
            local textW = tm:MeasureStringX(font, label)
            local tx = rect.x + math.floor((rect.w - textW) / 2)
            self:drawText(label, tx, textY, 0.97, 0.93, 0.85, 1, font)
        end
    end

    -- Action rects (header close and footer buttons).
    for i = 1, #self.actionRects do
        local rect = self.actionRects[i]
        local hovered = pointInRect(mx, my, rect)
        local pressed = self.pressed == rect
        if rect.button then
            local bgA = (hovered or pressed) and 0.36 or 0.24
            self:drawRect(rect.x, rect.y, rect.w, rect.h, bgA, 0.24, 0.22, 0.20)
            self:drawRectBorder(rect.x, rect.y, rect.w, rect.h, 0.70, 0.64, 0.52, 0.42)
            local label = LatteNightStatsText.get(rect.labelKey)
            local textW = tm:MeasureStringX(font, label)
            local tx = rect.x + math.floor((rect.w - textW) / 2)
            local ty = rect.y + math.floor((rect.h - self.lineH) / 2)
            self:drawText(label, tx, ty, 0.96, 0.92, 0.84, 1, font)
        else
            -- Header close button.
            local bgA = (hovered or pressed) and 0.45 or 0.20
            self:drawRect(rect.x, rect.y, rect.w, rect.h, bgA, 0.40, 0.18, 0.16)
            self:drawRectBorder(rect.x, rect.y, rect.w, rect.h, 0.70, 0.62, 0.42, 0.35)
            local cx = rect.x + math.floor(rect.w / 2)
            local cy = rect.y + math.floor(rect.h / 2)
            self:drawText("X", cx - math.floor(tm:MeasureStringX(font, "X") / 2), rect.y + math.floor((rect.h - self.lineH) / 2), 1, 0.92, 0.88, 1, font)
        end
    end
end

function LatteNightStatsSettingsPanel:destroy()
    self.moving = false
    self.pressed = nil
    self:setVisible(false)
    self:removeFromUIManager()
    self.javaObject = nil
end

return LatteNightStatsSettingsPanel
