-- LatteNightHealthWidget
-- Standalone health and endurance HUD widget for the LatteNightZomboidStats submod.
-- Uses vanilla Project Zomboid Build 42 UI, character stats and translation APIs.

require "ISUI/ISPanel"

LatteNightHealthWidget = ISPanel:derive("LatteNightHealthWidget")

local UI_PADDING = 8
local BAR_HEIGHT = 12
local ROW_SPACING = 2
local SECTION_GAP = 6

local TITLE_COLOR = { r = 0.95, g = 0.82, b = 0.66, a = 1.0 }
local BAR_BG_COLOR = { r = 0.12, g = 0.12, b = 0.13, a = 0.9 }
local WOUND_COLOR = { r = 0.92, g = 0.62, b = 0.52, a = 1.0 }

local function clamp01(value)
    if value < 0 then return 0 end
    if value > 1 then return 1 end
    return value
end

local function getHealthColor(health)
    local frac = clamp01(health / 100)
    local r = 0.95 - 0.58 * frac
    local g = 0.25 + 0.62 * frac
    local b = 0.20 + 0.05 * frac
    return r, g, b
end

local function getEnduranceColor(endurance)
    local frac = clamp01(endurance / 100)
    local r = 0.90 - 0.58 * frac
    local g = 0.30 + 0.48 * frac
    local b = 0.25 + 0.70 * frac
    return r, g, b
end

local function getHealthStatusKey(health)
    if health > 95 then return "IGUI_health_ok" end
    if health > 90 then return "IGUI_health_Slight_damage" end
    if health > 80 then return "IGUI_health_Very_Minor_damage" end
    if health > 70 then return "IGUI_health_Minor_damage" end
    if health > 50 then return "IGUI_health_Moderate_damage" end
    if health > 30 then return "IGUI_health_Severe_damage" end
    if health > 20 then return "IGUI_health_Very_Severe_damage" end
    if health > 10 then return "IGUI_health_Crital_damage" end
    if health > 5 then return "IGUI_health_Highly_Crital_damage" end
    if health > 0 then return "IGUI_health_Terminal_damage" end
    return "IGUI_health_Deceased"
end

local function isPartDamaged(part)
    return part:getHealth() < 99.5
        or part:HasInjury()
        or part:bandaged()
        or part:stitched()
        or part:getSplintFactor() > 0
        or part:getAdditionalPain() > 10
        or part:getStiffness() > 5
        or part:getBurnTime() > 0
        or part:haveBullet()
        or part:haveGlass()
        or part:isInfectedWound()
end

local function getPartWoundTags(part)
    local tags = {}
    local function add(key)
        tags[#tags + 1] = getText(key)
    end

    if part:bleeding() then add("IGUI_health_Bleeding") end
    if part:bandaged() then
        if part:getBandageLife() > 0 then
            add("IGUI_health_Bandaged")
        else
            add("IGUI_health_DirtyBandage")
        end
    end
    if part:deepWounded() then add("IGUI_health_DeepWound") end
    if part:isCut() then add("IGUI_health_Cut") end
    if part:bitten() then add("IGUI_health_Bitten") end
    if part:scratched() then add("IGUI_health_Scratched") end
    if part:getFractureTime() > 0 then add("IGUI_health_Fracture") end
    if part:getSplintFactor() > 0 then add("IGUI_health_Splinted") end
    if part:getBurnTime() > 0 then add("IGUI_health_Burned") end
    if part:isInfectedWound() then add("IGUI_health_Infected") end
    if part:haveBullet() then add("IGUI_health_LodgedBullet") end
    if part:haveGlass() then add("IGUI_health_LodgedGlassShards") end
    if part:stitched() then add("IGUI_health_Stitched") end
    if part:getAdditionalPain() > 50 then
        add("IGUI_health_HeavyPain")
    elseif part:getAdditionalPain() > 10 then
        add("IGUI_health_Pain")
    end
    if part:getStiffness() > 5 then add("IGUI_health_Stiffness") end

    return tags
end

local function fitWoundTags(tags, maxWidth)
    local result = ""
    for i = 1, #tags do
        local candidate = result == "" and tags[i] or (result .. ", " .. tags[i])
        if result ~= "" and getTextManager():MeasureStringX(UIFont.Small, candidate) > maxWidth then
            return result .. ", ..."
        end
        result = candidate
    end
    return result
end

function LatteNightHealthWidget:new(x, y, width, player)
    local o = ISPanel:new(x, y, width, 80)
    setmetatable(o, self)
    self.__index = self

    o.player = player
    o.playerNum = player and player:getPlayerNum() or 0
    o.moveWithMouse = true
    o.backgroundColor = { r = 0.06, g = 0.06, b = 0.07, a = 0.82 }
    o.borderColor = { r = 0.60, g = 0.48, b = 0.36, a = 0.9 }

    o.health = 100
    o.endurance = 100
    o.statusKey = "IGUI_health_ok"
    o.damagedParts = {}
    o.lineHeight = getTextManager():getFontHeight(UIFont.Small) + 2

    return o
end

function LatteNightHealthWidget:updateHeight()
    local y = UI_PADDING
    y = y + self.lineHeight
    y = y + BAR_HEIGHT + 4
    y = y + self.lineHeight
    if #self.damagedParts > 0 then
        y = y + 2
        for i = 1, #self.damagedParts do
            y = y + self.lineHeight
            if self.damagedParts[i].tags ~= "" then
                y = y + self.lineHeight
            end
            y = y + ROW_SPACING
        end
    end
    y = y + SECTION_GAP
    y = y + self.lineHeight
    y = y + BAR_HEIGHT
    self:setHeight(math.max(90, y + UI_PADDING - ROW_SPACING))
end

function LatteNightHealthWidget:update()
    ISPanel.update(self)

    local player = getPlayer() or getSpecificPlayer(0) or self.player
    self.player = player
    self.damagedParts = {}
    self.health = 0
    self.endurance = 0
    self.statusKey = "IGUI_health_Deceased"
    self.lineHeight = getTextManager():getFontHeight(UIFont.Small) + 2

    local bodyDamage = nil
    if player and not player:isDead() then
        bodyDamage = player:getBodyDamage()
    end

    if bodyDamage then
        local health = bodyDamage:getHealth() or 0
        self.health = clamp01(health / 100) * 100
        self.statusKey = getHealthStatusKey(self.health)

        local enduranceStat = CharacterStat.ENDURANCE
        local rawEndurance = player:getStats():get(enduranceStat)
        if rawEndurance then
            local minEndurance = enduranceStat:getMinimumValue() or 0
            local maxEndurance = enduranceStat:getMaximumValue() or 1
            if maxEndurance > minEndurance then
                self.endurance = clamp01((rawEndurance - minEndurance) / (maxEndurance - minEndurance)) * 100
            end
        end

        local bodyParts = bodyDamage:getBodyParts()
        if bodyParts then
            local maxTagWidth = self.width - UI_PADDING * 2
            for i = 0, bodyParts:size() - 1 do
                local part = bodyParts:get(i)
                if part and isPartDamaged(part) then
                    local partHealth = part:getHealth() or 100
                    local tags = getPartWoundTags(part)
                    self.damagedParts[#self.damagedParts + 1] = {
                        name = BodyPartType.getDisplayName(part:getType()),
                        health = clamp01(partHealth / 100) * 100,
                        tags = fitWoundTags(tags, maxTagWidth),
                    }
                end
            end
        end
    end

    self:updateHeight()

    if getNumActivePlayers() > 1 then
        self:stayOnSplitScreen(self.playerNum or 0)
    end
end

function LatteNightHealthWidget:render()
    ISPanel.render(self)

    local x = UI_PADDING
    local contentWidth = self.width - UI_PADDING * 2
    local y = UI_PADDING
    local font = UIFont.Small
    local r, g, b = getHealthColor(self.health)

    self:drawText(getText("IGUI_XP_Health"), x, y, TITLE_COLOR.r, TITLE_COLOR.g, TITLE_COLOR.b, TITLE_COLOR.a, font)
    self:drawTextRight(string.format("%d%%", math.floor(self.health + 0.5)), self.width - UI_PADDING, y, r, g, b, 1, font)
    y = y + self.lineHeight

    self:drawRect(x, y, contentWidth, BAR_HEIGHT, BAR_BG_COLOR.a, BAR_BG_COLOR.r, BAR_BG_COLOR.g, BAR_BG_COLOR.b)
    if self.health > 0 then
        local fillWidth = math.max(1, math.floor(contentWidth * clamp01(self.health / 100)))
        self:drawRect(x, y, fillWidth, BAR_HEIGHT, 1, r, g, b)
    end
    self:drawRectBorder(x, y, contentWidth, BAR_HEIGHT, 0.75, 0.35, 0.35, 0.38)
    y = y + BAR_HEIGHT + 4

    self:drawText(getText(self.statusKey), x, y, r, g, b, 1, font)
    y = y + self.lineHeight

    if #self.damagedParts > 0 then
        y = y + 2
        for i = 1, #self.damagedParts do
            local part = self.damagedParts[i]
            local pr, pg, pb = getHealthColor(part.health)
            self:drawText(part.name, x, y, 0.95, 0.93, 0.90, 1, font)
            self:drawTextRight(string.format("%d%%", math.floor(part.health + 0.5)), self.width - UI_PADDING, y, pr, pg, pb, 1, font)
            y = y + self.lineHeight
            if part.tags ~= "" then
                self:drawText(part.tags, x + 4, y, WOUND_COLOR.r, WOUND_COLOR.g, WOUND_COLOR.b, WOUND_COLOR.a, font)
                y = y + self.lineHeight
            end
            y = y + ROW_SPACING
        end
    end

    y = y + SECTION_GAP
    local er, eg, eb = getEnduranceColor(self.endurance)
    self:drawText(getText("IGUI_StatsAndBody_Endurance"), x, y, TITLE_COLOR.r, TITLE_COLOR.g, TITLE_COLOR.b, TITLE_COLOR.a, font)
    self:drawTextRight(string.format("%d%%", math.floor(self.endurance + 0.5)), self.width - UI_PADDING, y, er, eg, eb, 1, font)
    y = y + self.lineHeight

    self:drawRect(x, y, contentWidth, BAR_HEIGHT, BAR_BG_COLOR.a, BAR_BG_COLOR.r, BAR_BG_COLOR.g, BAR_BG_COLOR.b)
    if self.endurance > 0 then
        local fillWidth = math.max(1, math.floor(contentWidth * clamp01(self.endurance / 100)))
        self:drawRect(x, y, fillWidth, BAR_HEIGHT, 1, er, eg, eb)
    end
    self:drawRectBorder(x, y, contentWidth, BAR_HEIGHT, 0.75, 0.35, 0.35, 0.38)
end
