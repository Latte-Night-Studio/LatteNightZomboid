-- LatteNightStatsText
-- Custom label keys for the stats submod. Ukrainian translations live in the
-- separate LatteNightZomboidUA submod; the English strings below are only a
-- runtime fallback when that localization submod is not enabled.

if LatteNightStatsText then
    return LatteNightStatsText
end

LatteNightStatsText = {}

local EN = {
    Title = "Stats",
    SettingsTitle = "Widget settings",
    SettingsButton = "Widget settings",
    Collapse = "Collapse",
    Expand = "Expand",
    AutoHidden = "Auto-hidden: all normal",

    SectionHealth = "Health",
    SectionInjuries = "Injuries",
    SectionEndurance = "Endurance",
    SectionNeeds = "Basic needs",
    SectionCondition = "Condition",
    SectionClimate = "Temperature & wetness",
    SectionEffects = "Active effects",

    StatHealth = "Health",
    StatEndurance = "Endurance",
    StatHunger = "Hunger",
    StatThirst = "Thirst",
    StatFatigue = "Fatigue",
    StatStress = "Stress",
    StatPanic = "Panic",
    StatPain = "Pain",
    StatNausea = "Nausea",
    StatSickness = "Sickness",
    StatIntoxication = "Intoxication",
    StatTemperature = "Temperature",
    StatWetness = "Wetness",

    GroupSections = "Visible sections",
    GroupDisplay = "Display",
    GroupBehaviour = "Behaviour",
    OptHealth = "Health",
    OptInjuries = "Injuries",
    OptEndurance = "Endurance",
    OptNeeds = "Basic needs",
    OptCondition = "Condition",
    OptClimate = "Temperature & wetness",
    OptEffects = "Active effects",
    OptCompact = "Compact single-row mode",
    OptAutoHide = "Auto-hide (when everything is normal)",
    OptWarnings = "Warnings for critical condition",
    OptColorBlind = "Colour-blind mode (blue/yellow)",
    OptIcons = "Show icons",
    OptHideWithWindows = "Hide while windows are open",
    OptTooltips = "Hover tooltips",
    OptTrends = "Trend arrows",
    OptCollapsed = "Collapse widget",
    Scale = "Scale: %1",
    ScaleAuto = "Auto",
    ResetPosition = "Reset position",
    ResetSettings = "Reset settings",
    Close = "Close",

    NoEffects = "No active effects",
    NoInjuries = "No injuries",
    NoSections = "All sections are hidden",
    MoreRows = "and %1 more",

    EffectsBleeding = "Bleeding",
    EffectsFracture = "Fracture",
    EffectsBurn = "Burn",
    EffectsBullet = "Lodged bullet",
    EffectsGlass = "Lodged glass",
    EffectsInfectedWound = "Infected wound",
    EffectsDirtyBandage = "Dirty bandage",
    EffectsDeepWound = "Deep wound",
    EffectsBite = "Bite",
    EffectsCut = "Laceration",
    EffectsScratch = "Scratch",
    EffectsHeavyPain = "Severe pain",
    EffectsIntoxication = "Intoxication",
    EffectsFoodPoisoning = "Food poisoning",
    EffectsCold = "Cold",
    EffectsHypothermia = "Hypothermia",
    EffectsHyperthermia = "Overheating",
    EffectsZombieInfection = "Zombie infection",
    EffectsPoison = "Poisoning",
    EffectsSickness = "Sickness",

    TooltipHealth = "Overall health. Warning below 30%, critical below 15%.",
    TooltipInjuries = "Damaged body parts and their wounds.",
    TooltipEndurance = "Endurance is spent by running, fighting and heavy work.",
    TooltipHunger = "Hunger: 0% is full, 100% is starving.",
    TooltipThirst = "Thirst: 0% is hydrated, 100% is dangerously thirsty.",
    TooltipFatigue = "Fatigue: 0% is rested, 100% is exhausted and needs sleep.",
    TooltipStress = "Stress builds up from fear, injuries and daily survival.",
    TooltipPanic = "Panic rises near zombies and in dangerous situations.",
    TooltipPain = "Pain from injuries and medical conditions.",
    TooltipNausea = "Nausea from food poisoning or illness.",
    TooltipSickness = "Sickness from infection, bad food or harsh conditions.",
    TooltipIntoxication = "Intoxication from alcohol or medication.",
    TooltipTemperature = "Body temperature. Normal is about 37 \194\176C.",
    TooltipWetness = "Body wetness. 0% is dry, 100% is soaked.",
    TooltipEffects = "Bleeding, wounds, fractures and other negative effects.",
}

function LatteNightStatsText.get(name, ...)
    local fallback = EN[name] or name
    local key = "UI_LNS_" .. name
    -- The game rewrites %1 to its own format, so it must get the arguments.
    local value = getText(key, ...)
    if not value or value == "" or value == key then
        value = fallback
    end
    if select("#", ...) > 0 then
        local args = { ... }
        value = string.gsub(value, "%%(%d+)", function(index)
            local arg = args[tonumber(index) or 0]
            if arg == nil then
                return "%" .. index
            end
            return tostring(arg)
        end)
    end
    return value
end

return LatteNightStatsText
