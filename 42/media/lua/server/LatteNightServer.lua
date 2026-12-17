-- LatteNightZomboid Server Entry Point
-- This file runs on the server side only

local LatteNightServer = {}

function LatteNightServer.init()
    print("[LatteNightZomboid] Server initialized")
end

function LatteNightServer.onGameStart()
    print("[LatteNightZomboid] Game started on server")
end

Events.OnGameStart.Add(LatteNightServer.onGameStart)
LatteNightServer.init()

return LatteNightServer