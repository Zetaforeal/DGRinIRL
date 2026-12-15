local State         = require("state")
local SaveBackup    = require("save_backup")
local ConfigManager = require("config_manager")
local UMGInjector   = require("umg_injector")
local AlcoholLogic  = require("alcohol_logic")
local PanicReset    = require("panic_reset")

local Main = {}

function Main.OnMapUnloading()

    if State.IsModActive and State.IsEntertainmentMode and not State.IsInPartyMatch then
        SaveBackup.BackupSaveGamesFolder()
    end
    State.IsMapTransitioning = true
    UMGInjector.ClearRefsOnMapUnload()
    State.Log("PreLoadMap -> paused watchdog & cleared UI refs")
end

local function scheduleBootAntiFreezeGuard()

    State.Delay(10000, function()
        if not State.IsModActive then return end
        if State.CurrentWorldName ~= "Boot" then return end
        local titleList = State.FindAll("WB_Title_C")
        for _, t in ipairs(titleList) do
            if State.GetObjectName(t) ~= "Default__WB_Title_C" then
                return
            end
        end
        local notices = State.FindAll("BCS_BootNoticeWidget")
        for _, w in ipairs(notices) do
            local nm = State.GetObjectName(w)
            if nm and not nm:find("Default__", 1, true) then
                State.Warn("BootNoticeWidget (%s) stalled >10s on Boot! Invoking OnLogoMovieFinished(true) to recover.", nm)
                State.SafeCall(w, "OnLogoMovieFinished", true)
                return
            end
        end
    end)
end

function Main.OnMapLoaded(worldName)

    UMGInjector.ClearRefsOnMapUnload()

    if type(worldName) ~= "string" or worldName == "" then
        worldName = State.GetWorldName() or ""
    end
    State.CurrentWorldName = worldName
    State.Log("PostLoadMap -> %s (MainMenu=%s, Active=%s, Party=%s)",
        tostring(worldName), tostring(State.MainMenuLevelName),
        tostring(State.IsModActive), tostring(State.IsEntertainmentMode))

    State.Delay(1000, function()
        State.IsMapTransitioning = false
    end)

    if worldName == "Boot" then
        scheduleBootAntiFreezeGuard()
    end

    local isMainMenu = (type(State.MainMenuLevelName) == "string"
        and State.MainMenuLevelName ~= ""
        and worldName == State.MainMenuLevelName)

    if isMainMenu then

        if type(State.Callbacks.RestorePlayerAlcoholMax) == "function" then
            pcall(State.Callbacks.RestorePlayerAlcoholMax)
        end
        if State.IsInPartyMatch or SaveBackup.HasLockFile() then
            SaveBackup.RestoreSaveGamesFolderSafe()
        end
        if State.IsInPartyMatch then
            State.IsEntertainmentMode = false
        end
        State.ResetMatchState()

        if type(State.PendingMainMenuSubtitle) == "string" and State.PendingMainMenuSubtitle ~= "" then
            local msg = State.PendingMainMenuSubtitle
            State.PendingMainMenuSubtitle = nil
            State.Delay(800, function()
                State.ShowSubtitle(msg)
            end)
        end

        if State.IsModActive then
            UMGInjector.DiscoverAndInjectTitle(25)
        end
    else

        if State.IsModActive and (State.MainMenuLevelName == nil or State.MainMenuLevelName == "") then
            UMGInjector.DiscoverAndInjectTitle(30)
        end

        if State.IsModActive and State.IsEntertainmentMode and not State.IsInPartyMatch then
            State.ResetMatchState()
        end
    end
end

function Main.Bootstrap()
    State.Log("==================================================")
    State.Log("Drunken Goddess Reflux - Party Mode Mod loading...")
    State.Log("==================================================")

    SaveBackup.CheckAndRecoverOnStartup()

    ConfigManager.Init()

    UMGInjector.Init()

    AlcoholLogic.Init()

    PanicReset.Init()

    local regLoadMapPre = rawget(_G, "RegisterLoadMapPreHook")
    if type(regLoadMapPre) == "function" then
        local ok, err = pcall(regLoadMapPre, function()
            Main.OnMapUnloading()
        end)
        if ok then
            State.Log("Registered RegisterLoadMapPreHook")
        else
            State.Warn("RegisterLoadMapPreHook failed: %s", tostring(err))
        end
    end

    local regLoadMap = rawget(_G, "RegisterLoadMapPostHook")
    if type(regLoadMap) == "function" then
        local ok, err = pcall(regLoadMap, function(_, worldNameParam)
            local wName = State.Unwrap(worldNameParam)
            if type(wName) ~= "string" then
                local okS, s = pcall(function() return wName:ToString() end)
                wName = okS and s or nil
            end
            State.RunOnGameThread(function()
                Main.OnMapLoaded(wName)
            end)
        end)
        if ok then
            State.Log("Registered RegisterLoadMapPostHook")
        else
            State.Warn("RegisterLoadMapPostHook failed: %s", tostring(err))
        end
    end

    State.Log("Party Mode Mod initialized successfully.")
end

if not rawget(_G, "__PARTY_MODE_TEST") then
    local ok, err = pcall(Main.Bootstrap)
    if not ok then
        State.Error("Bootstrap failed: %s", tostring(err))
    end
end

return Main
