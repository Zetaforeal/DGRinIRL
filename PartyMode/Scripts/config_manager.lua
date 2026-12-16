local State = require("state")
local json  = require("lib.json")
local I18n  = require("i18n")

local ConfigManager = {}

local DEFAULTS = {
    max_degree       = 52.0,
    max_vol_ml       = 250.0,
    cup_degree       = 52.0,
    cup_vol_ml       = 50.0,
    target_knockouts = 3,
    panic_key        = "F12",
    language         = I18n.DEFAULT_LANGUAGE,
}

local function languageCode(val)
    if val == nil then return DEFAULTS.language end
    local code = I18n.Normalize(val)
    if not code then
        State.Warn("Invalid config 'language' (%s), using default %s (supported: zh, en, ja)", tostring(val), DEFAULTS.language)
        return DEFAULTS.language
    end
    return code
end

local keyBindRegistered = false

local function positiveNumber(val, fallback, name)
    local n = tonumber(val)
    if n == nil or n ~= n or n <= 0 or n == math.huge then
        State.Warn("Invalid config '%s' (%s), using default %g", tostring(name), tostring(val), fallback)
        return fallback
    end
    return n
end

local function sanitizeConfig(raw)
    raw = (type(raw) == "table") and raw or {}
    local cfg = {
        max_degree       = positiveNumber(raw.max_degree, DEFAULTS.max_degree, "max_degree"),
        max_vol_ml       = positiveNumber(raw.max_vol_ml, DEFAULTS.max_vol_ml, "max_vol_ml"),
        cup_degree       = positiveNumber(raw.cup_degree, DEFAULTS.cup_degree, "cup_degree"),
        cup_vol_ml       = positiveNumber(raw.cup_vol_ml, DEFAULTS.cup_vol_ml, "cup_vol_ml"),
        target_knockouts = math.max(1, math.floor(positiveNumber(raw.target_knockouts, DEFAULTS.target_knockouts, "target_knockouts"))),
        panic_key        = (type(raw.panic_key) == "string" and raw.panic_key ~= "") and raw.panic_key or DEFAULTS.panic_key,
        language         = languageCode(raw.language),
    }

    if cfg.max_degree > 100.0 then
        State.Warn("max_degree (%g) > 100, clamping to 100.0", cfg.max_degree)
        cfg.max_degree = 100.0
    end
    if cfg.cup_degree > 100.0 then
        State.Warn("cup_degree (%g) > 100, clamping to 100.0", cfg.cup_degree)
        cfg.cup_degree = 100.0
    end
    return cfg
end

function ConfigManager.ComputeDerived(cfg)
    local aMax = cfg.max_vol_ml * (cfg.max_degree / 100.0)
    local aCup = cfg.cup_vol_ml * (cfg.cup_degree / 100.0)
    if aCup <= 0 then
        aCup = DEFAULTS.cup_vol_ml * (DEFAULTS.cup_degree / 100.0)
    end

    local nMax = math.max(1, math.floor((aMax / aCup) + 1e-9))
    local demonMax = math.max(1, math.floor(nMax / 2))
    return {
        A_max      = aMax,
        A_cup      = aCup,
        N_max      = nMax,
        DemonMax   = demonMax,
        UnitPerCup = 1.0,
    }
end

function ConfigManager.GetConfigPath()
    local root = State.GetModRootDir()
    local sep = root:find("\\", 1, true) and "\\" or "/"
    return root .. sep .. "party_config.json"
end

function ConfigManager.FormatReadySubtitle()
    local cfg = State.Config
    local d   = State.Derived
    return I18n.T("ready", d.N_max, cfg.max_degree, cfg.max_vol_ml, cfg.cup_degree, cfg.cup_vol_ml)
end

function ConfigManager.LoadConfig(customPath)
    local path = customPath or ConfigManager.GetConfigPath()
    local f, openErr = io.open(path, "r")
    local raw = nil

    if f then
        local content = f:read("*a")
        f:close()
        if type(content) == "string" and content ~= "" then

            if content:sub(1, 3) == "\239\187\191" then
                content = content:sub(4)
            end
            local ok, decoded = pcall(json.decode, content)
            if ok and type(decoded) == "table" then
                raw = decoded
            else
                State.Error("Failed to parse %s: %s (using defaults)", path, tostring(decoded))
            end
        else
            State.Warn("Config file %s is empty (using defaults)", path)
        end
    else
        State.Warn("Cannot open %s (%s), using built-in defaults", path, tostring(openErr))
    end

    local cfg = sanitizeConfig(raw)
    local derived = ConfigManager.ComputeDerived(cfg)
    State.Config = cfg
    State.Derived = derived

    State.Log(
        "Config loaded: max=%g°/%gml (A_max=%.2fml), cup=%g°/%gml (A_cup=%.2fml) => N_max=%d, UnitPerCup=%.4f, knockouts=%d, panic=%s, lang=%s",
        cfg.max_degree, cfg.max_vol_ml, derived.A_max,
        cfg.cup_degree, cfg.cup_vol_ml, derived.A_cup,
        derived.N_max, derived.UnitPerCup, cfg.target_knockouts, cfg.panic_key, cfg.language
    )
    return cfg, derived
end

function ConfigManager.HotReload(customPath)
    if not State.IsModActive then
        return false
    end

    local cfg, derived = ConfigManager.LoadConfig(customPath)

    if State.IsEntertainmentMode and State.IsInPartyMatch then

        State.IsReloadingConfig = true

        local ok, err = pcall(function()
            local nMax     = math.max(1, derived.N_max)
            local demonMax = math.max(1, derived.DemonMax or math.floor(nMax / 2))

            local newAlcohol = math.min(nMax, State.DrunkCupsCount)
            State.PersistedPlayerAlcohol = newAlcohol
            State.LastAlignedAlcohol     = newAlcohol
            State.LastValidPlayerAlcohol = newAlcohol
            State.LastWrittenPlayerInt   = newAlcohol

            local playerStatus = State.GetPlayerStatus()
            if State.IsValid(playerStatus) then
                State.SafeCall(playerStatus, "SetAlcoholMax", nMax)
                State.SafeCall(playerStatus, "SetCurrentAlcohol", newAlcohol, false)
            end

            local demonStatus = State.GetBartenderStatus()
            if State.IsValid(demonStatus) then
                State.SafeCall(demonStatus, "SetAlcoholMax", demonMax)
                local dCur = State.SafeGet(demonStatus, "AlcoholCurrent")
                if type(dCur) == "number" and dCur > demonMax then
                    State.LastValidDemonAlcohol = demonMax
                    State.LastWrittenDemonInt   = demonMax
                    State.SafeCall(demonStatus, "SetCurrentAlcohol", demonMax, false)
                end
            end
        end)

        State.IsReloadingConfig = false
        if not ok then
            State.Error("HotReload in-match sync failed: %s", tostring(err))
        end

        if State.DrunkCupsCount >= derived.N_max then
            State.IsPlayerDefeatedInParty = true

            local playerStatus = State.GetPlayerStatus()
            if State.IsValid(playerStatus) then
                State.SafeCall(playerStatus, "SetCurrentAlcohol", derived.N_max, true)
                local alreadyBusted = State.SafeGet(playerStatus, "bBusted") == true
                if not alreadyBusted then
                    State.SafeCall(playerStatus, "Bust")
                end
            end

            if type(State.Callbacks.OnConfigReloaded) == "function" then
                pcall(State.Callbacks.OnConfigReloaded, true)
            end
        else
            if type(State.Callbacks.OnConfigReloaded) == "function" then
                pcall(State.Callbacks.OnConfigReloaded, false)
            end
        end
    end

    return true
end

function ConfigManager.Init()
    ConfigManager.LoadConfig()

    if keyBindRegistered then return end
    local registerKeyBind = rawget(_G, "RegisterKeyBind")
    local keyTable = rawget(_G, "Key")
    if type(registerKeyBind) == "function" and type(keyTable) == "table" and keyTable.F5 ~= nil then
        local ok, err = pcall(registerKeyBind, keyTable.F5, function()
            if not State.IsModActive then return end
            State.RunOnGameThread(function()
                ConfigManager.HotReload()
            end)
        end)
        if ok then
            keyBindRegistered = true
            State.Log("Registered F5 hot-reload keybind")
        else
            State.Error("Failed to register F5 keybind: %s", tostring(err))
        end
    end
end

return ConfigManager
