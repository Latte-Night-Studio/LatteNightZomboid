-- LatteNightStatsProviders
-- Collects a normalized snapshot of the local player's health, endurance,
-- needs, condition, temperature, wetness, injuries and active effects.
-- All math is done against the live vanilla CharacterStat limits so the
-- widget keeps working if Build 42 changes a stat range.

if LatteNightStatsProviders then
    return LatteNightStatsProviders
end

require "LatteNightStatsText"

LatteNightStatsProviders = {}

local P = LatteNightStatsProviders

P.SECTION_ORDER = {
    "health", "injuries", "endurance", "needs", "condition", "climate", "effects",
}

P.SECTION_TITLE = {
    health = "SectionHealth",
    injuries = "SectionInjuries",
    endurance = "SectionEndurance",
    needs = "SectionNeeds",
    condition = "SectionCondition",
    climate = "SectionClimate",
    effects = "SectionEffects",
}

local MOODLE_ICON_DIR = "media/ui/Moodles/32/"

-- The game's Lua compiler stores one byte per source character, so a literal
-- degree sign turns into "?". Its UTF-8 bytes have to be spelled out.
local CELSIUS = "\194\176C"

local SCALAR_DEFS = {
    {
        id = "health", section = "health", kind = "health",
        label = "StatHealth", tooltip = "TooltipHealth",
        icon = MOODLE_ICON_DIR .. "Status_InjuredMajor.png",
        invert = false, warn = 0.70, crit = 0.85,
    },
    {
        id = "endurance", section = "endurance", stat = CharacterStat.ENDURANCE,
        label = "StatEndurance", tooltip = "TooltipEndurance",
        icon = MOODLE_ICON_DIR .. "Mood_Exhausted.png",
        invert = false, warn = 0.75, crit = 0.90,
    },
    {
        id = "hunger", section = "needs", stat = CharacterStat.HUNGER,
        label = "StatHunger", tooltip = "TooltipHunger",
        icon = MOODLE_ICON_DIR .. "Status_Hunger.png",
        invert = true, warn = 0.50, crit = 0.80,
    },
    {
        id = "thirst", section = "needs", stat = CharacterStat.THIRST,
        label = "StatThirst", tooltip = "TooltipThirst",
        icon = MOODLE_ICON_DIR .. "Status_Thirst.png",
        invert = true, warn = 0.50, crit = 0.80,
    },
    {
        id = "fatigue", section = "needs", stat = CharacterStat.FATIGUE,
        label = "StatFatigue", tooltip = "TooltipFatigue",
        icon = MOODLE_ICON_DIR .. "Mood_Sleepy.png",
        invert = true, warn = 0.50, crit = 0.80,
    },
    {
        id = "stress", section = "condition", stat = CharacterStat.STRESS,
        label = "StatStress", tooltip = "TooltipStress",
        icon = MOODLE_ICON_DIR .. "Mood_Stressed.png",
        invert = true, warn = 0.40, crit = 0.70,
    },
    {
        id = "panic", section = "condition", stat = CharacterStat.PANIC,
        label = "StatPanic", tooltip = "TooltipPanic",
        icon = MOODLE_ICON_DIR .. "Mood_Panicked.png",
        invert = true, warn = 0.25, crit = 0.60,
    },
    {
        id = "pain", section = "condition", stat = CharacterStat.PAIN,
        label = "StatPain", tooltip = "TooltipPain",
        icon = MOODLE_ICON_DIR .. "Mood_Pained.png",
        invert = true, warn = 0.25, crit = 0.60,
    },
    {
        id = "nausea", section = "condition", stat = CharacterStat.FOOD_SICKNESS,
        label = "StatNausea", tooltip = "TooltipNausea",
        icon = MOODLE_ICON_DIR .. "Mood_Nauseous.png",
        invert = true, warn = 0.35, crit = 0.70,
    },
    {
        id = "intoxication", section = "condition", stat = CharacterStat.INTOXICATION,
        label = "StatIntoxication", tooltip = "TooltipIntoxication",
        icon = MOODLE_ICON_DIR .. "Mood_Drunk.png",
        invert = true, warn = 0.35, crit = 0.70,
    },
    {
        id = "sickness", section = "condition", stat = CharacterStat.SICKNESS,
        label = "StatSickness", tooltip = "TooltipSickness",
        icon = MOODLE_ICON_DIR .. "Mood_Ill.png",
        invert = true, warn = 0.35, crit = 0.70,
    },
    {
        id = "temperature", section = "climate", stat = CharacterStat.TEMPERATURE,
        kind = "temperature",
        label = "StatTemperature", tooltip = "TooltipTemperature",
        icon = MOODLE_ICON_DIR .. "Status_TemperatureHot.png",
        iconLow = MOODLE_ICON_DIR .. "Status_TemperatureLow.png",
        invert = false, warn = 0.50, crit = 0.80,
        barMin = 34.0, barMax = 40.0,
    },
    {
        id = "wetness", section = "climate", stat = CharacterStat.WETNESS,
        label = "StatWetness", tooltip = "TooltipWetness",
        icon = MOODLE_ICON_DIR .. "Status_Wet.png",
        invert = true, warn = 0.50, crit = 0.80,
    },
}

P.SCALAR_DEFS = SCALAR_DEFS

local SCALAR_BY_ID = {}
for i = 1, #SCALAR_DEFS do
    SCALAR_BY_ID[SCALAR_DEFS[i].id] = SCALAR_DEFS[i]
end
P.SCALAR_BY_ID = SCALAR_BY_ID

local function clamp(value, minValue, maxValue)
    if value < minValue then return minValue end
    if value > maxValue then return maxValue end
    return value
end

local function statFraction(statEnum, rawValue)
    local minValue = statEnum:getMinimumValue() or 0
    local maxValue = statEnum:getMaximumValue() or 1
    if maxValue <= minValue then
        return 0
    end
    return clamp((rawValue - minValue) / (maxValue - minValue), 0, 1)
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

local function getHealthStatusKey(healthPercent)
    if healthPercent > 95 then return "IGUI_health_ok" end
    if healthPercent > 90 then return "IGUI_health_Slight_damage" end
    if healthPercent > 80 then return "IGUI_health_Very_Minor_damage" end
    if healthPercent > 70 then return "IGUI_health_Minor_damage" end
    if healthPercent > 50 then return "IGUI_health_Moderate_damage" end
    if healthPercent > 30 then return "IGUI_health_Severe_damage" end
    if healthPercent > 20 then return "IGUI_health_Very_Severe_damage" end
    if healthPercent > 10 then return "IGUI_health_Crital_damage" end
    if healthPercent > 5 then return "IGUI_health_Highly_Crital_damage" end
    if healthPercent > 0 then return "IGUI_health_Terminal_damage" end
    return "IGUI_health_Deceased"
end

local function moodleLevel(player, moodleType)
    if not player or not moodleType then return 0 end
    local ok, level = pcall(function()
        local moodles = player:getMoodles()
        if moodles and moodles.getMoodleLevel then
            return moodles:getMoodleLevel(moodleType) or 0
        end
        return 0
    end)
    if ok and level then
        return level
    end
    return 0
end

local function addEffect(effects, seen, key, severity)
    if seen[key] then
        if severity > seen[key].severity then
            seen[key].severity = severity
        end
        return
    end
    local effect = {
        key = key,
        label = LatteNightStatsText.get(key),
        severity = severity,
    }
    seen[key] = effect
    effects[#effects + 1] = effect
end

local function collectEffects(player, bodyDamage, stats, snapshot)
    local effects = {}
    local seen = {}
    snapshot.effects = effects
    snapshot.effectSeen = seen

    if bodyDamage then
        local bodyParts = bodyDamage:getBodyParts()
        if bodyParts then
            for i = 0, bodyParts:size() - 1 do
                local part = bodyParts:get(i)
                if part then
                    if part:bleeding() then addEffect(effects, seen, "EffectsBleeding", 2) end
                    if part:bitten() then addEffect(effects, seen, "EffectsBite", 2) end
                    if part:scratched() then addEffect(effects, seen, "EffectsScratch", 1) end
                    if part:isCut() then addEffect(effects, seen, "EffectsCut", 1) end
                    if part:deepWounded() then addEffect(effects, seen, "EffectsDeepWound", 2) end
                    if part:getFractureTime() > 0 then addEffect(effects, seen, "EffectsFracture", 2) end
                    if part:getBurnTime() > 0 then addEffect(effects, seen, "EffectsBurn", 2) end
                    if part:haveBullet() then addEffect(effects, seen, "EffectsBullet", 2) end
                    if part:haveGlass() then addEffect(effects, seen, "EffectsGlass", 2) end
                    if part:isInfectedWound() then addEffect(effects, seen, "EffectsInfectedWound", 1) end
                    if part:bandaged() and part:getBandageLife() <= 0 then
                        addEffect(effects, seen, "EffectsDirtyBandage", 1)
                    end
                    if part:getAdditionalPain() > 50 then
                        addEffect(effects, seen, "EffectsHeavyPain", 1)
                    end
                end
            end
        end

        local coldOk, hasCold = pcall(function() return bodyDamage:isHasACold() end)
        if coldOk and hasCold then
            addEffect(effects, seen, "EffectsCold", 1)
        end
    end

    if stats then
        local function statKeyAbove(statEnum, threshold, effectKey, severity)
            local ok, raw = pcall(function() return stats:get(statEnum) end)
            if ok and raw and statFraction(statEnum, raw) >= threshold then
                addEffect(effects, seen, effectKey, severity or 1)
            end
        end
        statKeyAbove(CharacterStat.INTOXICATION, 0.30, "EffectsIntoxication", 1)
        statKeyAbove(CharacterStat.FOOD_SICKNESS, 0.30, "EffectsFoodPoisoning", 1)
        statKeyAbove(CharacterStat.POISON, 0.10, "EffectsPoison", 2)
        statKeyAbove(CharacterStat.SICKNESS, 0.30, "EffectsSickness", 1)
        if CharacterStat.ZOMBIE_INFECTION then
            statKeyAbove(CharacterStat.ZOMBIE_INFECTION, 0.10, "EffectsZombieInfection", 2)
        end
    end

    if player then
        if moodleLevel(player, MoodleType.HYPOTHERMIA) > 0 then
            addEffect(effects, seen, "EffectsHypothermia", 2)
        end
        if moodleLevel(player, MoodleType.HYPERTHERMIA) > 0 then
            addEffect(effects, seen, "EffectsHyperthermia", 2)
        end
    end
end

function P.collect(player)
    local snapshot = {
        scalars = {},
        order = {},
        sectionScalars = {},
        sectionAlert = {},
        sectionCritical = {},
        damagedParts = {},
        effects = {},
        effectSeen = {},
        alive = false,
        anyAlert = false,
        anyCritical = false,
        healthStatusKey = "IGUI_health_Deceased",
    }

    local stats = nil
    local bodyDamage = nil
    if player then
        local dead = false
        local okDead, deadResult = pcall(function() return player:isDead() end)
        if okDead and deadResult then dead = true end
        if not dead then
            local okBody, body = pcall(function() return player:getBodyDamage() end)
            if okBody then bodyDamage = body end
            local okStats, playerStats = pcall(function() return player:getStats() end)
            if okStats then stats = playerStats end
        end
    end

    local sigParts = {}

    if not player or not bodyDamage then
        -- Dead or unavailable player: keep a safe, fully critical snapshot.
        for i = 1, #SCALAR_DEFS do
            local def = SCALAR_DEFS[i]
            local entry = {
                id = def.id,
                def = def,
                raw = 0,
                normalized = 0,
                metric = 0,
                bar = 0,
                percent = 0,
                text = def.kind == "temperature" and "0.0" .. CELSIUS or "0%",
                warn = true,
                crit = true,
                severity = 1,
                icon = def.icon,
            }
            snapshot.scalars[def.id] = entry
            snapshot.order[#snapshot.order + 1] = def.id
            snapshot.sectionScalars[def.section] = snapshot.sectionScalars[def.section] or {}
            snapshot.sectionScalars[def.section][#snapshot.sectionScalars[def.section] + 1] = def.id
            snapshot.sectionAlert[def.section] = true
            snapshot.sectionCritical[def.section] = true
            sigParts[#sigParts + 1] = def.id .. "=" .. entry.text .. "C"
        end
        snapshot.alive = false
        snapshot.anyAlert = true
        snapshot.anyCritical = true
        snapshot.signature = table.concat(sigParts, "|") .. "|dead"
        return snapshot
    end

    snapshot.alive = true

    local healthRaw = 0
    local okHealth, rawHealth = pcall(function() return bodyDamage:getHealth() end)
    if okHealth and rawHealth then healthRaw = rawHealth end
    healthRaw = clamp(healthRaw, 0, 100)
    snapshot.healthStatusKey = getHealthStatusKey(healthRaw)

    for i = 1, #SCALAR_DEFS do
        local def = SCALAR_DEFS[i]
        local raw = 0
        local normalized = 0
        local metric = 0
        local bar = 0
        local severity = 0
        local warn = false
        local crit = false

        if def.kind == "health" then
            raw = healthRaw
            normalized = clamp(raw / 100, 0, 1)
            metric = normalized
            bar = normalized
            severity = 1 - normalized
            warn = severity >= def.warn
            crit = severity >= def.crit
        elseif def.kind == "temperature" then
            local okVal, value = pcall(function() return stats:get(def.stat) end)
            if okVal and value then raw = value end
            normalized = statFraction(def.stat, raw)
            metric = normalized
            local barMin = def.barMin or def.stat:getMinimumValue() or 20
            local barMax = def.barMax or def.stat:getMaximumValue() or 40
            if barMax > barMin then
                bar = clamp((raw - barMin) / (barMax - barMin), 0, 1)
            else
                bar = 0
            end
            if raw < 37 then
                severity = clamp((37 - raw) / 2.0, 0, 1)
            else
                severity = clamp((raw - 37) / 2.0, 0, 1)
            end
            bar = clamp(bar, 0, 1)
            warn = severity >= def.warn
            crit = severity >= def.crit
        else
            local okVal, value = pcall(function()
                if not stats or not def.stat then return 0 end
                return stats:get(def.stat)
            end)
            if okVal and value then raw = value end
            normalized = statFraction(def.stat, raw)
            metric = normalized
            bar = normalized
            if def.invert then
                severity = normalized
            else
                severity = 1 - normalized
            end
            warn = severity >= def.warn
            crit = severity >= def.crit
        end

        local percent = normalized * 100
        local text
        if def.kind == "temperature" then
            text = string.format("%.1f", raw) .. CELSIUS
        else
            text = string.format("%d%%", math.floor(percent + 0.5))
        end

        local icon = def.icon
        if def.kind == "temperature" and raw < 36.0 and def.iconLow then
            icon = def.iconLow
        end

        local entry = {
            id = def.id,
            def = def,
            raw = raw,
            normalized = normalized,
            metric = metric,
            bar = bar,
            percent = percent,
            text = text,
            warn = warn,
            crit = crit,
            severity = severity,
            icon = icon,
        }
        snapshot.scalars[def.id] = entry
        snapshot.order[#snapshot.order + 1] = def.id
        if not snapshot.sectionScalars[def.section] then
            snapshot.sectionScalars[def.section] = {}
        end
        local list = snapshot.sectionScalars[def.section]
        list[#list + 1] = def.id

        if warn or crit then
            snapshot.sectionAlert[def.section] = true
            snapshot.anyAlert = true
        end
        if crit then
            snapshot.sectionCritical[def.section] = true
            snapshot.anyCritical = true
        end

        sigParts[#sigParts + 1] = def.id .. "=" .. text .. (warn and "W" or "") .. (crit and "C" or "")
    end

    -- Damaged body parts.
    local bodyParts = bodyDamage:getBodyParts()
    if bodyParts then
        for i = 0, bodyParts:size() - 1 do
            local part = bodyParts:get(i)
            if part and isPartDamaged(part) then
                local partHealth = clamp(part:getHealth() or 100, 0, 100)
                local tags = getPartWoundTags(part)
                local name = BodyPartType.getDisplayName(part:getType())
                snapshot.damagedParts[#snapshot.damagedParts + 1] = {
                    name = name,
                    health = partHealth,
                    tags = tags,
                }
                if partHealth < 100 or #tags > 0 then
                    snapshot.sectionAlert.injuries = true
                    snapshot.anyAlert = true
                end
                if partHealth <= 50 then
                    snapshot.sectionCritical.injuries = true
                    snapshot.anyCritical = true
                end
                sigParts[#sigParts + 1] = "part:" .. name .. ":" .. string.format("%d", math.floor(partHealth + 0.5)) .. ":" .. table.concat(tags, ",")
            end
        end
    end

    collectEffects(player, bodyDamage, stats, snapshot)
    if #snapshot.effects > 0 then
        snapshot.sectionAlert.effects = true
        snapshot.anyAlert = true
        for i = 1, #snapshot.effects do
            local effect = snapshot.effects[i]
            sigParts[#sigParts + 1] = "fx:" .. effect.key .. ":" .. tostring(effect.severity)
            if effect.severity >= 2 then
                snapshot.sectionCritical.effects = true
                snapshot.anyCritical = true
            end
        end
    end

    snapshot.signature = table.concat(sigParts, "|")
    return snapshot
end

-- Returns true when any enabled section currently has an alert.
function P.hasEnabledAlert(snapshot, config)
    if not snapshot then return false end
    for i = 1, #P.SECTION_ORDER do
        local section = P.SECTION_ORDER[i]
        if config.sections[section] and snapshot.sectionAlert[section] then
            return true
        end
    end
    return false
end

-- Returns true when any enabled section currently has a critical value.
function P.hasEnabledCritical(snapshot, config)
    if not snapshot then return false end
    for i = 1, #P.SECTION_ORDER do
        local section = P.SECTION_ORDER[i]
        if config.sections[section] and snapshot.sectionCritical[section] then
            return true
        end
    end
    return false
end

return P
