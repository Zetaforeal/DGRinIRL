-- save_backup.lua
-- 文件夹级存档备份与崩溃自愈还原（兼容新玩家无存档目录与原子 .lock 锁）
-- 严格遵守原版零侵入架构：不 Hook SaveGameToSlot，直接在 Proton/Wine 环境内通过 LOCALAPPDATA 操作。

local State = require("state")

local SaveBackup = {}

-- 可替换的平台适配层（默认用于 Proton/Wine Windows 环境，单元测试可注入 POSIX/Mock 实现）
SaveBackup._adapter = {
    getenv = function(name)
        return os.getenv(name)
    end,
    sep = "\\",
    dirExists = function(path)
        local ok, _, code = os.rename(path, path)
        if not ok and code == 13 then
            return true
        end
        return ok == true
    end,
    mkdir = function(path)
        local res = os.execute(string.format('mkdir "%s" > nul 2>&1', path))
        return res == 0 or res == true
    end,
    copyDir = function(src, dst)
        local res = os.execute(string.format('xcopy "%s" "%s\\" /E /I /H /Y /Q > nul', src, dst))
        return res == 0 or res == true
    end,
    removeDir = function(path)
        local res = os.execute(string.format('rmdir /S /Q "%s" > nul 2>&1', path))
        return res == 0 or res == true
    end,
    removeFile = function(path)
        return os.remove(path)
    end,
}

--------------------------------------------------------------------------------
-- 路径解析（优先匹配 Steam 正式版真实存档路径 AppData\LocalLow\AllianceArts\PUKEY_GODDESS_SHOT_TRICK，
-- 若不存在则回退兼容 Demo/旧版路径 %LOCALAPPDATA%\PUKEY_GODDESS_SHOT_TRICK\Saved\SaveGames）
--------------------------------------------------------------------------------
function SaveBackup.GetPaths()
    local adapter = SaveBackup._adapter
    local sep = adapter.sep or "\\"

    local userProfile = adapter.getenv("USERPROFILE")
    local localAppData = adapter.getenv("LOCALAPPDATA")

    -- 推导 LocalLow 路径（Steam 正式版 GameData.sav / SystemData.sav 所在目录）
    local localLowBase = nil
    if userProfile and userProfile ~= "" then
        localLowBase = userProfile .. sep .. "AppData" .. sep .. "LocalLow" .. sep .. "AllianceArts"
    elseif localAppData and localAppData ~= "" then
        local parent = localAppData:match("^(.*)[/\\][^/\\]+$")
        if parent and parent ~= "" then
            localLowBase = parent .. sep .. "LocalLow" .. sep .. "AllianceArts"
        end
    end

    if localLowBase then
        local saveDir   = localLowBase .. sep .. "PUKEY_GODDESS_SHOT_TRICK"
        local backupDir = localLowBase .. sep .. "PUKEY_GODDESS_SHOT_TRICK_Backup"
        local lockFile  = backupDir .. sep .. ".lock"
        if SaveBackup.DirectoryExists(saveDir) or SaveBackup.DirectoryExists(backupDir) then
            return saveDir, backupDir, lockFile
        end
    end

    -- 兜底回退：%LOCALAPPDATA%\PUKEY_GODDESS_SHOT_TRICK\Saved\SaveGames
    if not localAppData or localAppData == "" then
        if userProfile and userProfile ~= "" then
            localAppData = userProfile .. sep .. "AppData" .. sep .. "Local"
        end
    end
    if not localAppData or localAppData == "" then
        return nil, nil, nil
    end
    local base      = localAppData .. sep .. "PUKEY_GODDESS_SHOT_TRICK" .. sep .. "Saved"
    local saveDir   = base .. sep .. "SaveGames"
    local backupDir = base .. sep .. "SaveGames_Backup"
    local lockFile  = backupDir .. sep .. ".lock"
    return saveDir, backupDir, lockFile
end

function SaveBackup.DirectoryExists(path)
    if type(path) ~= "string" or path == "" then return false end
    return SaveBackup._adapter.dirExists(path) == true
end

function SaveBackup.HasLockFile()
    local _, _, lockFile = SaveBackup.GetPaths()
    if not lockFile then return false end
    local f = io.open(lockFile, "r")
    if f then
        f:close()
        return true
    end
    return false
end

--------------------------------------------------------------------------------
-- 开局前备份（兼容新玩家无 SaveGames 目录）
--------------------------------------------------------------------------------
function SaveBackup.BackupSaveGamesFolder()
    local saveDir, backupDir, lockFile = SaveBackup.GetPaths()
    if not saveDir then
        State.Warn("BackupSaveGamesFolder: LOCALAPPDATA/USERPROFILE not set")
        return false
    end

    -- 幂等保护：若 .lock 已存在，说明已有有效备份，严禁覆盖原始存档备份
    local existing = io.open(lockFile, "r")
    if existing then
        existing:close()
        State.Log("Backup lock already exists (%s), keeping original backup", lockFile)
        return true
    end

    local adapter = SaveBackup._adapter
    adapter.mkdir(backupDir)

    local mode = "EMPTY_INIT"
    if SaveBackup.DirectoryExists(saveDir) then
        local ok = adapter.copyDir(saveDir, backupDir)
        if ok then
            mode = "BACKUP_OK"
        else
            State.Error("BackupSaveGamesFolder: xcopy failed (%s -> %s)", saveDir, backupDir)
            return false
        end
    end

    local lf, err = io.open(lockFile, "w")
    if not lf then
        State.Error("BackupSaveGamesFolder: failed to write lock file (%s): %s", lockFile, tostring(err))
        return false
    end
    lf:write(mode)
    lf:close()

    State.Log("SaveGames backup created (mode=%s, lock=%s)", mode, lockFile)
    return true
end

--------------------------------------------------------------------------------
-- 原子还原（必须确认目录操作成功后，最后一步才删除 .lock 文件）
--------------------------------------------------------------------------------
function SaveBackup.RestoreSaveGamesFolder()
    local saveDir, backupDir, lockFile = SaveBackup.GetPaths()
    if not saveDir then
        return false
    end

    local f = io.open(lockFile, "r")
    if not f then
        return false
    end
    local mode = f:read("*a") or ""
    f:close()

    local adapter = SaveBackup._adapter
    local sep = adapter.sep or "\\"

    if mode:find("EMPTY_INIT", 1, true) then
        -- 原始状态无存档目录：删除对局期间生成的 SaveGames
        if SaveBackup.DirectoryExists(saveDir) then
            local rmOk = adapter.removeDir(saveDir)
            if not rmOk and SaveBackup.DirectoryExists(saveDir) then
                State.Error("RestoreSaveGamesFolder: failed to remove generated SaveGames (%s); keeping .lock", saveDir)
                return false
            end
        end
        -- 确认目录清理成功后，最后一步删除 .lock 并清理备份目录
        adapter.removeFile(lockFile)
        adapter.removeDir(backupDir)
        State.Log("SaveGames restored (EMPTY_INIT: removed temporary saves)")
        return true

    elseif mode:find("BACKUP_OK", 1, true) then
        if SaveBackup.DirectoryExists(saveDir) then
            adapter.removeDir(saveDir)
        end
        local copyOk = adapter.copyDir(backupDir, saveDir)
        if not copyOk then
            State.Error("RestoreSaveGamesFolder: failed to restore backup (%s -> %s); keeping .lock for next recovery", backupDir, saveDir)
            return false
        end
        -- 移除随目录拷贝进 SaveGames 的 .lock 副本
        adapter.removeFile(saveDir .. sep .. ".lock")
        -- 确认恢复成功后，最后一步才删除 .lock 与备份目录
        adapter.removeFile(lockFile)
        adapter.removeDir(backupDir)
        State.Log("SaveGames restored (BACKUP_OK: restored original saves)")
        return true
    else
        State.Warn("RestoreSaveGamesFolder: unknown lock content '%s'; keeping .lock for safety", mode)
        return false
    end
end

--------------------------------------------------------------------------------
-- 启动自愈检查（Mod 初始化时调用）
--------------------------------------------------------------------------------
function SaveBackup.CheckAndRecoverOnStartup()
    if SaveBackup.HasLockFile() then
        State.Warn("Detected leftover SaveGames_Backup/.lock from previous abnormal exit! Auto-restoring...")
        return SaveBackup.RestoreSaveGamesFolder()
    end
    return false
end

return SaveBackup
