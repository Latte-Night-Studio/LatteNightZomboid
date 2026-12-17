-- LatteNightZomboid Shared Entry Point
-- This file runs on both client and server

local LatteNightShared = {}

LatteNightShared.version = "1.0.0"
LatteNightShared.modName = "LatteNightZomboid"

function LatteNightShared.init()
    print("[LatteNightZomboid] Shared initialized v" .. LatteNightShared.version)
end

function LatteNightShared.log(message)
    print("[" .. LatteNightShared.modName .. "] " .. message)
end

LatteNightShared.init()

return LatteNightShared