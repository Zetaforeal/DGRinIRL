-- panic_reset.lua
-- 紧急复位并禁用 Mod 快捷键（默认 F12，可由 party_config.json 中的 panic_key 指定）
-- 原子化回滚链：1. 立即停用 Mod -> 2. 清理运行时状态与 UMG 控件 -> 3. 无痕还原存档 -> 4. 退回缓存主菜单

local State      = require("state")
local SaveBackup = require("save_backup")

local PanicReset = {}

local keyBindRegistered = false

--------------------------------------------------------------------------------
-- 执行原子化紧急回滚
--------------------------------------------------------------------------------
function PanicReset.Execute()
    if not State.IsModActive then
    -- 1. 已处于停用状态，但仍检查是否残留备份锁以防万一
        if SaveBackup.HasLockFile() then
            SaveBackup.RestoreSaveGamesFolderSafe()
        end
        return false
    end

    State.Warn("=== PANIC ROLLBACK TRIGGERED (%s) ===", tostring(State.Config.panic_key))

    -- 1. 立即停用 Mod，所有自定义 Hook 回调即刻进入旁路 (No-Op)
    State.IsEntertainmentMode     = false
    State.IsPlayerDefeatedInParty = false
    State.IsInPartyMatch          = false
    State.IsModActive             = false

    -- 2. 还原临时修改的玩家酒量上限，清理所有局内状态与主菜单克隆的 UMG 控件
    if type(State.Callbacks.RestorePlayerAlcoholMax) == "function" then
        pcall(State.Callbacks.RestorePlayerAlcoholMax)
    end
    State.ResetMatchState()
    if type(State.Callbacks.HideInjectedUI) == "function" then
        pcall(State.Callbacks.HideInjectedUI)
    end

    -- 3. 无痕还原存档（若游戏正在 AsyncSaveData 落盘，自动等待落盘完成后再还原）
    SaveBackup.RestoreSaveGamesFolderSafe()

    -- 4. 若当前不在主菜单且 MainMenuLevelName 有效，强制退回主菜单；否则直接提示
    local currentWorld = State.GetWorldName()
    local mainMenu = State.MainMenuLevelName
    local notice = "「 已恢复原始存档并禁用娱乐模式 」"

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

--------------------------------------------------------------------------------
-- 绑定紧急复位快捷键
--------------------------------------------------------------------------------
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
