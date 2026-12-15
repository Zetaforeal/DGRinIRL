local State = require("state")

local SaveBackup = {}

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

function SaveBackup.BackupSaveGamesFolder()
    local saveDir, backupDir, lockFile, isLocalLow = SaveBackup.GetPaths()
    if not saveDir then
        State.Warn("BackupSaveGamesFolder: LOCALAPPDATA/USERPROFILE not set")
        return false
    end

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

            for _, fname in ipairs(SaveBackup.TRACKED_SAV_FILES) do
                if not restoredSet[fname] then
                    local extra = saveDir .. sep .. fname
                    if fileExists(extra) then
                        adapter.removeFile(extra)
                    end
                end
            end

            for _, fname in ipairs(files or {}) do
                adapter.removeFile(backupDir .. sep .. fname)
            end
            adapter.removeFile(lockFile)
            State.Log("SaveGames restored (LocalLow BACKUP_OK: pure-Lua restored %d file(s))", #(files or {}))
            return true
        end
    end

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

function SaveBackup.CheckAndRecoverOnStartup()
    if SaveBackup.HasLockFile() then
        State.Warn("Detected leftover backup .lock from previous abnormal exit! Auto-restoring immediately...")
        return SaveBackup.RestoreSaveGamesFolder()
    end
    return false
end

return SaveBackup
