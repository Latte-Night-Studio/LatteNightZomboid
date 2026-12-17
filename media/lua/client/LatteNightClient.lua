-- LatteNightZomboid Client Entry Point
-- This file runs on the client side only

local LatteNightClient = {}

function LatteNightClient.init()
    print("[LatteNightZomboid] Client initialized")
end

function LatteNightClient.onGameStart()
    print("[LatteNightZomboid] Game started on client")
end

Events.OnGameStart.Add(LatteNightClient.onGameStart)
LatteNightClient.init()

return LatteNightClient