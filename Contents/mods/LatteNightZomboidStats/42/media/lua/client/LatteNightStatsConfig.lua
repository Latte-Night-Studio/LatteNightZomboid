-- LatteNightStatsConfig
-- Persistent client-side settings for the LatteNightZomboidStats widget.

if LatteNightStatsConfig then
    return LatteNightStatsConfig
end

require "LatteNightStatsText"

LatteNightStatsConfig = {}

local SETTINGS_FILE = "stats-settings.ini"
local SCALE_VALUES = { "auto", "0.8", "1.0", "1.2", "1.4", "1.6" }

local DEFAULTS = {
    compact = false,
    autoHide = false,
    warnings = true,
    colorBlind = false,
    icons = true,
    hideWithWindows = false,
    tooltips = true,
    trends = true,
    collapsed = false,
    scaleMode = "auto",
}

local SECTION_DEFAULTS = {
    health = true,
    injuries = true,
    endurance = true,
    needs = true,
    condition = true,
    climate = true,
    effects = true,
}

local VALID_SECTIONS = {
    "health", "injuries", "endurance", "needs", "condition", "climate", "effects",
}

local function clamp(value, minValue, maxValue)
    if value < minValue then return minValue end
    if value > maxValue then return maxValue end
    return value
end

local function isScaleValue(value)
    for i = 1, #SCALE_VALUES do
        if SCALE_VALUES[i] == value then
            return true
        end
    end
    return false
end

function LatteNightStatsConfig.new()
    local config = {
        sections = {},
        positions = {},
    }
    LatteNightStatsConfig.reset(config, true)
    return config
end

function LatteNightStatsConfig.reset(config, resetPositions)
    config.sections = config.sections or {}
    config.positions = config.positions or {}
    for key, value in pairs(DEFAULTS) do
        config[key] = value
    end
    for i = 1, #VALID_SECTIONS do
        config.sections[VALID_SECTIONS[i]] = SECTION_DEFAULTS[VALID_SECTIONS[i]]
    end
    if resetPositions then
        config.positions = {}
    end
end

local function setBoolean(config, key, value)
    if value == "true" then
        config[key] = true
    elseif value == "false" then
        config[key] = false
    end
end

function LatteNightStatsConfig.load()
    local config = LatteNightStatsConfig.new()
    if not getFileReader or not getFileWriter then
        return config
    end

    local ok, reader = pcall(getFileReader, SETTINGS_FILE, false)
    if not ok or not reader then
        return config
    end

    local readOk = pcall(function()
        while true do
            local line = reader:readLine()
            if not line then break end
            local key, value = string.match(line, "^([%w_]+)=(.*)$")
            if key and DEFAULTS[key] ~= nil then
                if type(DEFAULTS[key]) == "boolean" then
                    setBoolean(config, key, value)
                elseif key == "scaleMode" and isScaleValue(value) then
                    config.scaleMode = value
                end
            elseif key and config.sections[key] ~= nil then
                setBoolean(config.sections, key, value)
            end

            local section, sectionValue = string.match(line, "^section%.([%w_]+)=(.*)$")
            if section and config.sections[section] ~= nil then
                setBoolean(config.sections, section, sectionValue)
            end

            local playerNum, axis, posValue = string.match(line, "^pos%.(%d+)%.([xy])=(%-?[%d%.]+)$")
            if playerNum then
                local number = tonumber(posValue)
                if number then
                    playerNum = tonumber(playerNum)
                    config.positions[playerNum] = config.positions[playerNum] or {}
                    config.positions[playerNum][axis] = number
                end
            end
        end
    end)
    pcall(function() reader:close() end)
    if not readOk then
        LatteNightStatsConfig.reset(config, false)
    end
    return config
end

function LatteNightStatsConfig.save(config)
    if not getFileWriter or not config then
        return false
    end
    local ok, writer = pcall(getFileWriter, SETTINGS_FILE, true, false)
    if not ok or not writer then
        return false
    end

    local writeOk = pcall(function()
        writer:write("version=1\r\n")
        local booleanKeys = {
            "compact", "autoHide", "warnings", "colorBlind", "icons",
            "hideWithWindows", "tooltips", "trends", "collapsed",
        }
        for i = 1, #booleanKeys do
            local key = booleanKeys[i]
            writer:write(key .. "=" .. (config[key] and "true" or "false") .. "\r\n")
        end
        writer:write("scaleMode=" .. tostring(config.scaleMode) .. "\r\n")
        for i = 1, #VALID_SECTIONS do
            local key = VALID_SECTIONS[i]
            writer:write("section." .. key .. "=" .. (config.sections[key] and "true" or "false") .. "\r\n")
        end
        for playerNum, pos in pairs(config.positions or {}) do
            if type(playerNum) == "number" and type(pos) == "table" and pos.x and pos.y then
                writer:write(string.format("pos.%d.x=%.1f\r\n", playerNum, pos.x))
                writer:write(string.format("pos.%d.y=%.1f\r\n", playerNum, pos.y))
            end
        end
        writer:close()
    end)
    if not writeOk then
        pcall(function() writer:close() end)
    end
    return writeOk
end

function LatteNightStatsConfig.getScaleModeLabel(config)
    if config.scaleMode == "auto" then
        return LatteNightStatsText.get("ScaleAuto")
    end
    return string.format("%d%%", math.floor(tonumber(config.scaleMode) * 100 + 0.5))
end

function LatteNightStatsConfig.cycleScaleMode(config)
    local current = 1
    for i = 1, #SCALE_VALUES do
        if SCALE_VALUES[i] == tostring(config.scaleMode) then
            current = i
            break
        end
    end
    current = current + 1
    if current > #SCALE_VALUES then current = 1 end
    config.scaleMode = SCALE_VALUES[current]
    return config.scaleMode
end

function LatteNightStatsConfig.getScale(config, playerNum)
    if config.scaleMode ~= "auto" then
        return tonumber(config.scaleMode) or 1.0
    end

    local fontFactor = 1.0
    if getCore and getCore().getOptionFontSizeReal then
        fontFactor = clamp((getCore():getOptionFontSizeReal() or 3) / 3.0, 0.8, 1.4)
    end

    local screenHeight = nil
    if getPlayerScreenHeight then
        screenHeight = getPlayerScreenHeight(playerNum or 0)
    end
    if not screenHeight or screenHeight <= 0 then
        screenHeight = getCore():getScreenHeight()
    end
    local resolutionFactor = clamp((screenHeight or 1080) / 1080.0, 0.65, 1.5)
    return clamp(fontFactor * resolutionFactor, 0.65, 1.6)
end

LatteNightStatsConfig.SCALE_VALUES = SCALE_VALUES
LatteNightStatsConfig.SECTIONS = VALID_SECTIONS
LatteNightStatsConfig.DEFAULTS = DEFAULTS

return LatteNightStatsConfig
