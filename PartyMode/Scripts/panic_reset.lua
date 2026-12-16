local State      = require("state")
local SaveBackup = require("save_backup")
local I18n       = require("i18n")

local PanicReset = {}

local keyBindRegistered = false

function PanicReset.Execute()
    if not State.IsModActive then

        if SaveBackup.HasLockFile() then
            SaveBackup.RestoreSaveGamesFolderSafe()
        end
        return false
    end

    State.Warn("=== PANIC ROLLBACK TRIGGERED (%s) ===", tostring(State.Config.panic_key))

    State.IsEntertainmentMode     = false
    State.IsPlayerDefeatedInParty = false
    State.IsInPartyMatch          = false
    State.IsModActive             = false

    if type(State.Callbacks.RestorePlayerAlcoholMax) == "function" then
        pcall(State.Callbacks.RestorePlayerAlcoholMax)
    end
    State.ResetMatchState()
    if type(State.Callbacks.HideInjectedUI) == "function" then
        pcall(State.Callbacks.HideInjectedUI)
    end

    SaveBackup.RestoreSaveGamesFolderSafe()

    local currentWorld = State.GetWorldName()
    local mainMenu = State.MainMenuLevelName
    local notice = I18n.T("panic_notice")

    if type(mainMenu) == "string" and mainMenu ~= "" and currentWorld ~= mainMenu then
        State.PendingMainMenuSubtitle = notice
        local opened = State.OpenLevel(mainMenu)
        if not opened then
            State.PendingMainMenuSubtitle = nil
            State.ShowSubtitle(notice)
        end
    else
        State.ShowSubtitle(notice)
    end

    return true
end

function PanicReset.Init()
    if keyBindRegistered then return end
    local registerKeyBind = rawget(_G, "RegisterKeyBind")
    local keyTable = rawget(_G, "Key")
    if type(registerKeyBind) ~= "function" or type(keyTable) ~= "table" then
        return
    end

    local keyName = (State.Config and State.Config.panic_key) or "F12"
    local keyCode = State.ResolveKeyCode(keyName, keyTable.F12)
    if keyCode == nil then
        State.Error("Cannot resolve panic_key '%s', fallback to F12 failed", tostring(keyName))
        return
    end

    local ok, err = pcall(registerKeyBind, keyCode, function()
        State.RunOnGameThread(function()
            PanicReset.Execute()
        end)
    end)
    if ok then
        keyBindRegistered = true
        State.Log("Registered panic rollback keybind: %s", tostring(keyName))
    else
        State.Error("Failed to register panic keybind (%s): %s", tostring(keyName), tostring(err))
    end
end

return PanicReset
