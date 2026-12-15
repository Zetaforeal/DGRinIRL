-- save_backup.lua
-- 存档备份与崩溃自愈还原（兼容新玩家无存档、原子 .lock 锁、纯 Lua 零弹窗文件级还原与异步存档等待）
-- 严格遵守原版零侵入架构：不 Hook SaveGameToSlot，直接操作 Steam 正式版 LocalLow / 旧版 SaveGames 目录。

local State = require("state")

local SaveBackup = {}

-- Steam 正式版 LocalLow 目录下受保护的进度存档文件（绝不触碰 SystemData.sav 画面/语言设置）
SaveBackup.TRACKED_SAV_FILES = {
    "GameData.sav",
    "ChallengeGameData.sav",
    "AutoSave.sav",
}

local function pureLuaCopyFile(src, dst)
    local inf = io.open(src, "rb")
    if not inf then return false end
    local data = inf:read("*a")
    inf:close()
    if data == nil then return false end

    local outf = io.open(dst, "wb")
    if not outf then return false end
    local ok = outf:write(data)
    outf:close()
    return ok ~= nil
end

local function pureLuaFileExists(path)
    local f = io.open(path, "rb")
    if f then
        f:close()
        return true
    end
    return false
end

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
    fileExists = pureLuaFileExists,
    copyFile = pureLuaCopyFile,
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

local function getCopyFileFn(adapter)
    return adapter.copyFile or pureLuaCopyFile
end

local function getFileExistsFn(adapter)
    return adapter.fileExists or pureLuaFileExists
end

--------------------------------------------------------------------------------
-- 路径解析：
-- 1. 优先匹配 Steam 正式版真实存档路径 AppData\LocalLow\AllianceArts\PUKEY_GODDESS_SHOT_TRICK
--    （即使新玩家尚未生成该目录，只要未检测到旧版 Saved\SaveGames，也默认锁定 LocalLow 以保护 EMPTY_INIT）
-- 2. 若 LocalLow 不存在且检测到旧版/Demo 路径 %LOCALAPPDATA%\PUKEY_GODDESS_SHOT_TRICK\Saved\SaveGames，则回退兼容
--------------------------------------------------------------------------------
function SaveBackup.GetPaths()
    local adapter = SaveBackup._adapter
    local sep = adapter.sep or "\\"

    local userProfile = adapter.getenv("USERPROFILE")
    local localAppData = adapter.getenv("LOCALAPPDATA")

    local localLowBase = nil
    if userProfile and userProfile ~= "" then
        localLowBase = userProfile .. sep .. "AppData" .. sep .. "LocalLow" .. sep .. "AllianceArts"
    elseif localAppData and localAppData ~= "" then
        local parent = localAppData:match("^(.*)[/\\][^/\\]+$")
        if parent and parent ~= "" then
            localLowBase = parent .. sep .. "LocalLow" .. sep .. "AllianceArts"
        end
    end

    local llSaveDir, llBackupDir, llLockFile
    if localLowBase then
        llSaveDir   = localLowBase .. sep .. "PUKEY_GODDESS_SHOT_TRICK"
        llBackupDir = localLowBase .. sep .. "PUKEY_GODDESS_SHOT_TRICK_Backup"
        llLockFile  = llBackupDir .. sep .. ".lock"
        if SaveBackup.DirectoryExists(llSaveDir) or SaveBackup.DirectoryExists(llBackupDir) then
            return llSaveDir, llBackupDir, llLockFile, true
        end
    end

    local effectiveLocal = localAppData
    if (not effectiveLocal or effectiveLocal == "") and userProfile and userProfile ~= "" then
        effectiveLocal = userProfile .. sep .. "AppData" .. sep .. "Local"
    end

    local legSaveDir, legBackupDir, legLockFile
    if effectiveLocal and effectiveLocal ~= "" then
        local base   = effectiveLocal .. sep .. "PUKEY_GODDESS_SHOT_TRICK" .. sep .. "Saved"
        legSaveDir   = base .. sep .. "SaveGames"
        legBackupDir = base .. sep .. "SaveGames_Backup"
        legLockFile  = legBackupDir .. sep .. ".lock"
        if SaveBackup.DirectoryExists(legSaveDir) or SaveBackup.DirectoryExists(legBackupDir) then
            return legSaveDir, legBackupDir, legLockFile, false
        end
    end

    -- 新玩家（两者均尚不存在）：Steam 正式版默认落盘在 LocalLow\AllianceArts\PUKEY_GODDESS_SHOT_TRICK
    if llSaveDir then
        return llSaveDir, llBackupDir, llLockFile, true
    end
    if legSaveDir then
        return legSaveDir, legBackupDir, legLockFile, false
    end
    return nil, nil, nil, false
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
-- 内部：解析 .lock 清单（兼容新格式 MODE=... / FILES=... 与旧格式纯文本）
--------------------------------------------------------------------------------
local function parseLockContent(raw)
    raw = raw or ""
    local mode = raw:match("MODE=([A-Z_]+)")
    local filesStr = raw:match("FILES=([^\r\n]*)")
    if mode then
        local files = {}
        if filesStr and filesStr ~= "" then
            for name in filesStr:gmatch("[^,]+") do
                local trimmed = name:match("^%s*(.-)%s*$")
                if trimmed and trimmed ~= "" then
                    files[#files + 1] = trimmed
                end
            end
        end
        return mode, files, true
    end
    if raw:find("EMPTY_INIT", 1, true) then
        return "EMPTY_INIT", {}, false
    elseif raw:find("BACKUP_OK", 1, true) then
        return "BACKUP_OK", nil, false
    end
    return nil, nil, false
end

--------------------------------------------------------------------------------
-- 开局前备份（纯 Lua 二进制备份 LocalLow 进度存档；兼容新玩家无存档与旧版目录模式）
--------------------------------------------------------------------------------
function SaveBackup.BackupSaveGamesFolder()
    local saveDir, backupDir, lockFile, isLocalLow = SaveBackup.GetPaths()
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
    local sep = adapter.sep or "\\"
    adapter.mkdir(backupDir)

    local lockContent
    if isLocalLow then
        -- Steam 正式版：纯 Lua 二进制逐个备份进度存档（不覆盖/删除 SystemData.sav）
        local fileExists = getFileExistsFn(adapter)
        local copyFile   = getCopyFileFn(adapter)
        local backedUp   = {}

        for _, fname in ipairs(SaveBackup.TRACKED_SAV_FILES) do
            local src = saveDir .. sep .. fname
            if fileExists(src) then
                local dst = backupDir .. sep .. fname
                if not copyFile(src, dst) then
                    State.Error("BackupSaveGamesFolder: pure-Lua copy failed (%s -> %s)", src, dst)
                    return false
                end
                backedUp[#backedUp + 1] = fname
            end
        end

        if #backedUp > 0 then
            lockContent = "MODE=BACKUP_OK\nFILES=" .. table.concat(backedUp, ",") .. "\n"
        else
            lockContent = "MODE=EMPTY_INIT\nFILES=\n"
        end
    else
        -- 旧版/Demo 兼容路径：整目录备份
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
        lockContent = mode
    end

    local lf, err = io.open(lockFile, "w")
    if not lf then
        State.Error("BackupSaveGamesFolder: failed to write lock file (%s): %s", lockFile, tostring(err))
        return false
    end
    lf:write(lockContent)
    lf:close()

    State.Log("SaveGames backup created (localLow=%s, lock=%s)", tostring(isLocalLow), lockFile)
    return true
end

--------------------------------------------------------------------------------
-- 原子还原（必须确认文件/目录操作全部成功后，最后一步才删除 .lock 文件）
-- LocalLow 新格式全程纯 Lua I/O，零 cmd.exe 进程，可在 Bootstrap 阶段安全执行且不卡死 Boot 警告页
--------------------------------------------------------------------------------
function SaveBackup.RestoreSaveGamesFolder()
    local saveDir, backupDir, lockFile, isLocalLow = SaveBackup.GetPaths()
    if not saveDir then
        return false
    end

    local f = io.open(lockFile, "r")
    if not f then
        return false
    end
    local raw = f:read("*a") or ""
    f:close()

    local adapter = SaveBackup._adapter
    local sep = adapter.sep or "\\"
    local mode, files, isStructured = parseLockContent(raw)

    if isLocalLow and isStructured then
        local fileExists = getFileExistsFn(adapter)
        local copyFile   = getCopyFileFn(adapter)

        if mode == "EMPTY_INIT" then
            -- 仅清理对局期间生成的进度 .sav 文件，保留 SystemData.sav（画质/语言设置）
            for _, fname in ipairs(SaveBackup.TRACKED_SAV_FILES) do
                local target = saveDir .. sep .. fname
                if fileExists(target) then
                    adapter.removeFile(target)
                    if fileExists(target) then
                        State.Error("RestoreSaveGamesFolder: failed to remove temp save (%s); keeping .lock", target)
                        return false
                    end
                end
            end
            adapter.removeFile(lockFile)
            State.Log("SaveGames restored (LocalLow EMPTY_INIT: removed temp progress saves, kept SystemData.sav)")
            return true

        elseif mode == "BACKUP_OK" then
            local restoredSet = {}
            for _, fname in ipairs(files or {}) do
                local src = backupDir .. sep .. fname
                local dst = saveDir .. sep .. fname
                if not copyFile(src, dst) then
                    State.Error("RestoreSaveGamesFolder: pure-Lua restore failed (%s -> %s); keeping .lock", src, dst)
                    return false
                end
                restoredSet[fname] = true
            end
            -- 清理对局期间新生成的、原本不存在的进度存档文件
            for _, fname in ipairs(SaveBackup.TRACKED_SAV_FILES) do
                if not restoredSet[fname] then
                    local extra = saveDir .. sep .. fname
                    if fileExists(extra) then
                        adapter.removeFile(extra)
                    end
                end
            end
            -- 确认全部还原成功后，最后一步删除备份副本与 .lock
            for _, fname in ipairs(files or {}) do
                adapter.removeFile(backupDir .. sep .. fname)
            end
            adapter.removeFile(lockFile)
            State.Log("SaveGames restored (LocalLow BACKUP_OK: pure-Lua restored %d file(s))", #(files or {}))
            return true
        end
    end

    -- 旧版 Saved\SaveGames 路径或旧版纯文本 .lock 兜底
    if mode == "EMPTY_INIT" then
        if SaveBackup.DirectoryExists(saveDir) then
            local rmOk = adapter.removeDir(saveDir)
            if not rmOk and SaveBackup.DirectoryExists(saveDir) then
                State.Error("RestoreSaveGamesFolder: failed to remove generated SaveGames (%s); keeping .lock", saveDir)
                return false
            end
        end
        adapter.removeFile(lockFile)
        adapter.removeDir(backupDir)
        State.Log("SaveGames restored (EMPTY_INIT: removed temporary saves)")
        return true

    elseif mode == "BACKUP_OK" then
        if SaveBackup.DirectoryExists(saveDir) then
            adapter.removeDir(saveDir)
        end
        local copyOk = adapter.copyDir(backupDir, saveDir)
        if not copyOk then
            State.Error("RestoreSaveGamesFolder: failed to restore backup (%s -> %s); keeping .lock for next recovery", backupDir, saveDir)
            return false
        end
        adapter.removeFile(saveDir .. sep .. ".lock")
        adapter.removeFile(lockFile)
        adapter.removeDir(backupDir)
        State.Log("SaveGames restored (BACKUP_OK: restored original saves)")
        return true
    else
        State.Warn("RestoreSaveGamesFolder: unknown lock content '%s'; keeping .lock for safety", raw)
        return false
    end
end

--------------------------------------------------------------------------------
-- 异步存档防竞态还原：若 UBCS_PlayerProgressSubsystem 正在 AsyncSaveData 落盘，
-- 则等待 IsSaving() == false 后再执行还原，防止异步存档在还原后覆盖原始存档。
--------------------------------------------------------------------------------
local function isGameCurrentlySaving()
    local pps = State.FindFirst("BCS_PlayerProgressSubsystem")
    if not State.IsValid(pps) then return false end
    local ok, saving = State.SafeCall(pps, "IsSaving")
    return ok and saving == true
end

function SaveBackup.RestoreSaveGamesFolderSafe(maxRetries)
    if not SaveBackup.HasLockFile() then
        return false
    end
    maxRetries = maxRetries or 12

    if isGameCurrentlySaving() and maxRetries > 0 then
        State.Log("AsyncSaveData in progress (IsSaving=true); deferring save restore (retries left=%d)...", maxRetries)
        State.Delay(250, function()
            SaveBackup.RestoreSaveGamesFolderSafe(maxRetries - 1)
        end)
        return true
    end

    return SaveBackup.RestoreSaveGamesFolder()
end

--------------------------------------------------------------------------------
-- 启动自愈检查（Mod 初始化 Bootstrap 时立即执行，早于游戏加载 GameData.sav）
--------------------------------------------------------------------------------
function SaveBackup.CheckAndRecoverOnStartup()
    if SaveBackup.HasLockFile() then
        State.Warn("Detected leftover backup .lock from previous abnormal exit! Auto-restoring immediately...")
        return SaveBackup.RestoreSaveGamesFolder()
    end
    return false
end

return SaveBackup
