-- LatteNightStatsTooltip
-- Small, non-interactive hover tooltip used by the stats widget.

if LatteNightStatsTooltip then
    return LatteNightStatsTooltip
end

require "ISUI/ISPanel"
require "LatteNightStatsText"

LatteNightStatsTooltip = ISPanel:derive("LatteNightStatsTooltip")

local function measure(font, text)
    return getTextManager():MeasureStringX(font, text or "")
end

local function wrapText(text, maxWidth, font)
    local lines = {}
    if not text or text == "" then
        return lines
    end
    local paragraphs = {}
    for paragraph in string.gmatch(text .. "\n", "(.-)\n") do
        paragraphs[#paragraphs + 1] = paragraph
    end
    for i = 1, #paragraphs do
        local paragraph = paragraphs[i]
        if paragraph == "" then
            lines[#lines + 1] = ""
        else
            local line = ""
            for word in string.gmatch(paragraph, "%S+") do
                local candidate = line == "" and word or (line .. " " .. word)
                if line ~= "" and measure(font, candidate) > maxWidth then
                    lines[#lines + 1] = line
                    line = word
                else
                    line = candidate
                end
            end
            if line ~= "" then
                lines[#lines + 1] = line
            end
        end
    end
    return lines
end

function LatteNightStatsTooltip:new()
    local o = ISPanel:new(0, 0, 10, 10)
    setmetatable(o, self)
    self.__index = self
    o.background = false
    o.moveWithMouse = false
    o.keepOnScreen = false
    o.anchorLeft = true
    o.anchorRight = false
    o.anchorTop = true
    o.anchorBottom = false
    o.title = nil
    o.desc = nil
    o.lines = {}
    o.textScale = 1
    o.pad = 6
    o.lineGap = 1
    return o
end

function LatteNightStatsTooltip:instantiate()
    ISPanel.instantiate(self)
    if self.javaObject then
        self.javaObject:setConsumeMouseEvents(false)
    end
end

function LatteNightStatsTooltip:onMouseDown(x, y)
    return false
end

function LatteNightStatsTooltip:onMouseUp(x, y)
    return false
end

function LatteNightStatsTooltip:onRightMouseDown(x, y)
    return false
end

function LatteNightStatsTooltip:onRightMouseUp(x, y)
    return false
end

function LatteNightStatsTooltip:show(tipTitle, tipDesc, scale)
    tipTitle = tipTitle or ""
    tipDesc = tipDesc or ""
    scale = scale or 1
    if self:isVisible() and self.title == tipTitle and self.desc == tipDesc and self.textScale == scale then
        return
    end
    self.title = tipTitle
    self.desc = tipDesc
    self.textScale = scale
    self.pad = math.max(4, math.floor(7 * scale + 0.5))
    self.lineGap = math.max(0, math.floor(1 * scale + 0.5))

    local font = UIFont.Small
    local lineH = getTextManager():getFontHeight(font) + self.lineGap
    local maxTextWidth = math.floor(250 * scale)
    self.lines = wrapText(tipDesc, maxTextWidth, font)
    local width = measure(font, tipTitle)
    for i = 1, #self.lines do
        local w = measure(font, self.lines[i])
        if w > width then width = w end
    end
    width = math.max(width, 40)
    local titleH = tipTitle ~= "" and lineH or 0
    local descH = #self.lines * lineH
    local height = self.pad * 2 + titleH + descH
    if tipTitle ~= "" and #self.lines > 0 then
        height = height + 2
    end
    self.lineH = lineH
    self.titleH = titleH
    self:setWidth(math.floor(width + self.pad * 2 + 0.5))
    self:setHeight(height)
    self:setVisible(true)
    self:bringToTop()
end

function LatteNightStatsTooltip:place(mouseX, mouseY, screenLeft, screenTop, screenWidth, screenHeight)
    local x = mouseX + 16
    local y = mouseY + 16
    local maxX = screenLeft + screenWidth - self:getWidth() - 4
    local maxY = screenTop + screenHeight - self:getHeight() - 4
    if x > maxX then x = mouseX - self:getWidth() - 12 end
    if y > maxY then y = mouseY - self:getHeight() - 12 end
    if x < screenLeft + 4 then x = screenLeft + 4 end
    if y < screenTop + 4 then y = screenTop + 4 end
    self:setX(math.floor(x))
    self:setY(math.floor(y))
end

function LatteNightStatsTooltip:render()
    local w = self:getWidth()
    local h = self:getHeight()
    self:drawRect(0, 0, w, h, 0.92, 0.06, 0.06, 0.08)
    self:drawRectBorder(0, 0, w, h, 0.85, 0.78, 0.64, 0.42)
    local font = UIFont.Small
    local x = self.pad
    local y = self.pad
    if self.title and self.title ~= "" then
        self:drawText(self.title, x, y, 0.98, 0.86, 0.66, 1, font)
        y = y + self.lineH
        if #self.lines > 0 then
            self:drawRect(x, y, w - self.pad * 2, 1, 0.35, 0.78, 0.64, 0.42)
            y = y + 2
        end
    end
    for i = 1, #self.lines do
        self:drawText(self.lines[i], x, y, 0.92, 0.92, 0.92, 1, font)
        y = y + self.lineH
    end
end

function LatteNightStatsTooltip:destroy()
    self:setVisible(false)
    self:removeFromUIManager()
    self.javaObject = nil
end

return LatteNightStatsTooltip
