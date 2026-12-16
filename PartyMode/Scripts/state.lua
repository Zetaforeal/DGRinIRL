local State = {}

local unpack = table.unpack or unpack
local okUEH, UEHelpers = pcall(require, "UEHelpers")
if not okUEH or type(UEHelpers) ~= "table" then
    UEHelpers = nil
end

State.IsModActive             = true
State.IsEntertainmentMode     = false
State.IsInPartyMatch          = false
State.IsPlayerDefeatedInParty = false

State.IsReloadingConfig       = false
State.IsModifyingDemonAlcohol = false
State.IsRevertingAlcohol      = false
State.IsResettingDemonRound   = false
State.IsMapTransitioning      = false

State.MainMenuLevelName       = nil
State.CurrentWorldName        = nil
State.PendingMainMenuSubtitle = nil

State.DrunkCupsCount          = 0
State.DemonKnockouts          = 0
State.PersistedPlayerAlcohol  = 0.0
State.LastAlignedAlcohol      = 0.0
State.LastValidPlayerAlcohol  = 0.0
State.LastValidDemonAlcohol   = 0.0
State.LastWrittenPlayerInt    = 0
State.LastWrittenDemonInt     = 0
State.SavedPlayerAlcoholMax   = nil
State.SavedDemonAlcoholMax    = nil

State.Config = {
    max_degree       = 52.0,
    max_vol_ml       = 250.0,
    cup_degree       = 52.0,
    cup_vol_ml       = 50.0,
    target_knockouts = 3,
    panic_key        = "F12",
    language         = "zh",
}
State.Derived = {
    A_max       = 130.0,
    A_cup       = 26.0,
    N_max       = 5,
    UnitPerCup  = 20.0,
}

State.Callbacks = {
    ShowSubtitle       = nil,
    UpdateToggleButton = nil,
    HideInjectedUI          = nil,
    OnConfigReloaded        = nil,
    RestorePlayerAlcoholMax = nil,
}

State.ModRootDir = nil

function State.Log(fmt, ...)
    local ok, msg = pcall(string.format, tostring(fmt), ...)
    print("[PartyMode] " .. (ok and msg or tostring(fmt)) .. "\n")
end

function State.Warn(fmt, ...)
    local ok, msg = pcall(string.format, tostring(fmt), ...)
    print("[PartyMode][WARN] " .. (ok and msg or tostring(fmt)) .. "\n")
end

function State.Error(fmt, ...)
    local ok, msg = pcall(string.format, tostring(fmt), ...)
    print("[PartyMode][ERROR] " .. (ok and msg or tostring(fmt)) .. "\n")
end

function State.GetModRootDir()
    if State.ModRootDir then
        return State.ModRootDir
    end

    local ok, info = pcall(debug.getinfo, State.GetModRootDir, "S")
    if ok and info and type(info.source) == "string" then
        local src = info.source:gsub("^@", "")
        local scriptsDir = src:match("^(.*)[/\\][^/\\]+$")
        if scriptsDir then
            local modDir = scriptsDir:match("^(.*)[/\\][^/\\]+$")
            if modDir and modDir ~= "" then
                State.ModRootDir = modDir
                return State.ModRootDir
            end
        end
    end

    State.ModRootDir = "ue4ss/Mods/PartyMode"
    return State.ModRootDir
end

function State.ResetMatchState()
    State.DemonKnockouts          = 0
    State.DrunkCupsCount          = 0
    State.PersistedPlayerAlcohol  = 0.0
    State.LastAlignedAlcohol      = 0.0
    State.LastValidPlayerAlcohol  = 0.0
    State.LastValidDemonAlcohol   = 0.0
    State.LastWrittenPlayerInt    = 0
    State.LastWrittenDemonInt     = 0
    State.SavedPlayerAlcoholMax   = nil
    State.SavedDemonAlcoholMax    = nil
    State.IsPlayerDefeatedInParty = false
    State.IsInPartyMatch          = false
end

function State.Unwrap(param)
    if param == nil then return nil end
    local t = type(param)
    if t == "boolean" or t == "number" or t == "string" or t == "function" then
        return param
    end
    local ok, val = pcall(function()
        if type(param.get) == "function" then
            return param:get()
        end
        return param
    end)
    if ok then return val end
    return param
end

function State.IsValid(obj)
    if obj == nil then return false end
    obj = State.Unwrap(obj)
    if obj == nil then return false end
    local ok, res = pcall(function()
        if type(obj.IsValid) == "function" then
            return obj:IsValid()
        end
        return false
    end)
    return ok and res == true
end

function State.SafeGet(obj, prop)
    if not State.IsValid(obj) then return nil end
    local ok, val = pcall(function() return obj[prop] end)
    if ok then return val end
    return nil
end

function State.SafeSet(obj, prop, value)
    if not State.IsValid(obj) then return false, "invalid object" end
    local ok, err = pcall(function() obj[prop] = value end)
    if not ok then return false, tostring(err) end
    return true
end

function State.SafeCall(obj, fnName, ...)
    if not State.IsValid(obj) then return false, "invalid object" end
    local n = select("#", ...)
    local args = { ... }
    local ok, r1, r2, r3 = pcall(function()
        return obj[fnName](obj, unpack(args, 1, n))
    end)
    if not ok then return false, tostring(r1) end
    return true, r1, r2, r3
end

function State.RunOnGameThread(fn)
    if type(fn) ~= "function" then return end
    local exec = rawget(_G, "ExecuteInGameThread")
    if type(exec) == "function" then
        exec(function()
            local ok, err = pcall(fn)
            if not ok then
                State.Error("GameThread callback error: %s", tostring(err))
            end
        end)
    else
        local ok, err = pcall(fn)
        if not ok then
            State.Error("Callback error: %s", tostring(err))
        end
    end
end

function State.Delay(ms, fn)
    local d = rawget(_G, "ExecuteWithDelay")
    if type(d) == "function" then
        d(ms, function()
            State.RunOnGameThread(fn)
        end)
    else
        State.RunOnGameThread(fn)
    end
end

function State.FindFirst(className)
    local findFirst = rawget(_G, "FindFirstOf")
    if type(findFirst) ~= "function" then return nil end
    local ok, obj = pcall(findFirst, className)
    if ok and State.IsValid(obj) then return obj end
    return nil
end

function State.FindAll(className)
    local findAll = rawget(_G, "FindAllOf")
    if type(findAll) ~= "function" then return {} end
    local ok, list = pcall(findAll, className)
    if not ok or type(list) ~= "table" then return {} end
    local validList = {}
    for _, obj in ipairs(list) do
        if State.IsValid(obj) then
            validList[#validList + 1] = obj
        end
    end
    return validList
end

function State.StaticFind(fullPath)
    local sfo = rawget(_G, "StaticFindObject")
    if type(sfo) ~= "function" then return nil end
    local ok, obj = pcall(sfo, fullPath)
    if ok and State.IsValid(obj) then return obj end
    return nil
end

function State.GetPlayerController()
    if UEHelpers and type(UEHelpers.GetPlayerController) == "function" then
        local ok, pc = pcall(UEHelpers.GetPlayerController)
        if ok and State.IsValid(pc) then
            local nm = State.GetObjectName(pc)
            if not (nm and nm:find("Default__", 1, true)) then
                return pc
            end
        end
    end
    local pcs = State.FindAll("PlayerController")
    for _, pc in ipairs(pcs) do
        local nm = State.GetObjectName(pc)
        if not (nm and nm:find("Default__", 1, true)) then
            return pc
        end
    end
    return nil
end

function State.GetWorld()
    if UEHelpers and type(UEHelpers.GetWorld) == "function" then
        local ok, w = pcall(UEHelpers.GetWorld)
        if ok and State.IsValid(w) then
            local nm = State.GetObjectName(w)
            if not (nm and nm:find("Default__", 1, true)) then
                return w
            end
        end
    end
    local pc = State.GetPlayerController()
    if State.IsValid(pc) then
        local ok, w = pcall(function() return pc:GetWorld() end)
        if ok and State.IsValid(w) then return w end
    end
    return State.FindFirst("World")
end

function State.GetObjectName(obj)
    if not State.IsValid(obj) then return nil end
    local ok, name = pcall(function()
        if type(obj.GetFName) == "function" then
            return obj:GetFName():ToString()
        end
        if type(obj.GetName) == "function" then
            return obj:GetName()
        end
        return nil
    end)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

function State.GetWorldName(world)
    world = world or State.GetWorld()
    return State.GetObjectName(world)
end

local function isNonDefault(obj)
    if not State.IsValid(obj) then return false end
    local nm = State.GetObjectName(obj)
    if nm and nm:find("Default__", 1, true) then
        return false
    end
    return true
end

function State.GetMainSubsystem()
    local sub = State.FindFirst("BCS_MainGameSubsystem")
    if isNonDefault(sub) then return sub end
    return nil
end

function State.GetPlayer()
    local sub = State.GetMainSubsystem()
    if State.IsValid(sub) then
        local p = State.SafeGet(sub, "Player")
        if isNonDefault(p) then return p end
    end
    local p = State.FindFirst("BCS_Drinker_Player")
    if isNonDefault(p) then return p end
    return nil
end

function State.GetBartender()
    local sub = State.GetMainSubsystem()
    if State.IsValid(sub) then
        local b = State.SafeGet(sub, "Bartender")
        if isNonDefault(b) then return b end
    end
    local b = State.FindFirst("BCS_Drinker_Bartender")
    if isNonDefault(b) then return b end
    return nil
end

function State.GetPlayerStatus()
    local p = State.GetPlayer()
    if not State.IsValid(p) then return nil end
    local st = State.SafeGet(p, "DrinkerStatus")
    return State.IsValid(st) and st or nil
end

function State.GetBartenderStatus()
    local b = State.GetBartender()
    if not State.IsValid(b) then return nil end
    local st = State.SafeGet(b, "DrinkerStatus")
    return State.IsValid(st) and st or nil
end

function State.OpenLevel(levelName)
    if type(levelName) ~= "string" or levelName == "" then
        State.Warn("OpenLevel aborted: invalid levelName")
        return false
    end
    local world = State.GetWorld()
    if not State.IsValid(world) then
        State.Warn("OpenLevel aborted: World not valid")
        return false
    end
    local gs = State.StaticFind("/Script/Engine.Default__GameplayStatics")
    if not State.IsValid(gs) then
        State.Warn("OpenLevel aborted: Default__GameplayStatics not found")
        return false
    end
    local FNameFn = rawget(_G, "FName")
    local levelFName = (type(FNameFn) == "function") and FNameFn(levelName) or levelName
    local ok, err = State.SafeCall(gs, "OpenLevel", world, levelFName, true, "")
    if not ok then
        State.Error("OpenLevel(%s) failed: %s", levelName, tostring(err))
        return false
    end
    State.Log("OpenLevel -> %s", levelName)
    return true
end

function State.ShowSubtitle(text)
    if type(text) ~= "string" or text == "" then return end
    State.Log("[Subtitle] %s", text)
    if type(State.Callbacks.ShowSubtitle) == "function" then
        pcall(State.Callbacks.ShowSubtitle, text)
    end
end

function State.ResolveKeyCode(keyName, fallbackKey)
    local keyTable = rawget(_G, "Key")
    if type(keyTable) ~= "table" then return fallbackKey end
    if type(keyName) == "string" and keyName ~= "" then
        local upper = keyName:upper()
        if keyTable[upper] ~= nil then
            return keyTable[upper]
        end
    end
    return fallbackKey or keyTable.F12
end

return State
