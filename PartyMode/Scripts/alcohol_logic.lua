local State      = require("state")
local SaveBackup = require("save_backup")

local AlcoholLogic = {}

local INTERACT_ID_DOOR_TO_TOILET = 14

local INT_EPSILON = 0.51

local hooksInstalled  = false
local watchdogStarted = false
local watchdogBusy    = false
local demonWasBusted  = false

function AlcoholLogic.DisableAlcoholReductionMechanics()

end

function AlcoholLogic.RestoreAlcoholReductionMechanics()
end

local function getTargetPlayerMax()
    return math.max(1, math.floor(State.Derived.N_max or 1))
end

local function getTargetDemonMax()
    local d = State.Derived.DemonMax
    if type(d) == "number" and d >= 1 then
        return math.floor(d)
    end
    return math.max(1, math.floor(getTargetPlayerMax() / 2))
end

local function writeAlcoholInt(statusComp, intVal, showChange, maxCap)
    if not State.IsValid(statusComp) then return false, 0 end
    local cap = maxCap or State.SafeGet(statusComp, "AlcoholMax") or getTargetPlayerMax()
    if cap <= 0 then cap = 1 end
    local targetInt = math.max(0, math.min(cap, math.floor(intVal + 0.5)))
    local ok = State.SafeCall(statusComp, "SetCurrentAlcohol", targetInt, showChange == true)
    return ok, targetInt
end

function AlcoholLogic.SanitizeDrinkAsset(drink)
    if not State.IsValid(drink) then return end
    for _, field in ipairs({ "Alcohol", "FinalAlcohol", "ResultAlcohol", "DefaultAlcohol" }) do
        local val = State.SafeGet(drink, field)
        if type(val) == "number" and val < 0 then
            State.SafeSet(drink, field, 0)
            State.Log("Clamped negative drink %s (%g -> 0)", field, val)
        end
    end
end

function AlcoholLogic.SanitizeDrinkListParam(listParam)
    local list = State.Unwrap(listParam)
    if list == nil then return end

    if type(list) == "table" then
        for _, item in ipairs(list) do
            AlcoholLogic.SanitizeDrinkAsset(item)
        end
        return
    end
    local okNum, num = pcall(function() return list:GetArrayNum() end)
    if okNum and type(num) == "number" and num > 0 then
        for i = 1, num do
            local okEl, el = pcall(function() return list[i] end)
            if okEl then
                AlcoholLogic.SanitizeDrinkAsset(State.Unwrap(el))
            end
        end
    elseif type(list.ForEach) == "function" then
        pcall(function()
            list:ForEach(function(_, elem)
                AlcoholLogic.SanitizeDrinkAsset(State.Unwrap(elem))
            end)
        end)
    end
end

function AlcoholLogic.OnPlayerDefeated()
    if State.IsPlayerDefeatedInParty then return end
    State.IsPlayerDefeatedInParty = true
    State.Log("Player reached max alcohol (100%%). Allowing native defeat animation & walk to toilet.")
end

function AlcoholLogic.EnsurePlayerAlcoholMax(playerStatus)
    playerStatus = playerStatus or State.GetPlayerStatus()
    if not State.IsValid(playerStatus) then return false end

    local targetMax = getTargetPlayerMax()
    local curMax = State.SafeGet(playerStatus, "AlcoholMax")
    if type(curMax) == "number" and curMax ~= targetMax then
        if State.SavedPlayerAlcoholMax == nil then
            State.SavedPlayerAlcoholMax = curMax
        end
        State.SafeCall(playerStatus, "SetAlcoholMax", targetMax)
        State.Log("Normalized player AlcoholMax (%d -> %d, original=%d)", curMax, targetMax, State.SavedPlayerAlcoholMax)
        return true
    end
    return false
end

function AlcoholLogic.EnsureBartenderAlcoholMax(demonStatus)
    demonStatus = demonStatus or State.GetBartenderStatus()
    if not State.IsValid(demonStatus) then return false end

    local targetMax = getTargetDemonMax()
    local curMax = State.SafeGet(demonStatus, "AlcoholMax")
    if type(curMax) == "number" and curMax ~= targetMax then
        if State.SavedDemonAlcoholMax == nil then
            State.SavedDemonAlcoholMax = curMax
        end
        State.SafeCall(demonStatus, "SetAlcoholMax", targetMax)
        State.Log("Normalized demon AlcoholMax (%d -> %d, original=%d)", curMax, targetMax, State.SavedDemonAlcoholMax)
        return true
    end
    return false
end

AlcoholLogic.EnsurePlayerAlcoholMax100    = AlcoholLogic.EnsurePlayerAlcoholMax
AlcoholLogic.EnsureBartenderAlcoholMax100 = AlcoholLogic.EnsureBartenderAlcoholMax

function AlcoholLogic.RestorePlayerAlcoholMax()
    local restored = false
    if State.SavedPlayerAlcoholMax ~= nil then
        local original = State.SavedPlayerAlcoholMax
        State.SavedPlayerAlcoholMax = nil
        local playerStatus = State.GetPlayerStatus()
        if State.IsValid(playerStatus) then
            State.SafeCall(playerStatus, "SetAlcoholMax", original)
            State.Log("Restored player AlcoholMax -> %d", original)
            restored = true
        end
    end
    if State.SavedDemonAlcoholMax ~= nil then
        local origDemon = State.SavedDemonAlcoholMax
        State.SavedDemonAlcoholMax = nil
        local demonStatus = State.GetBartenderStatus()
        if State.IsValid(demonStatus) then
            State.SafeCall(demonStatus, "SetAlcoholMax", origDemon)
            State.Log("Restored demon AlcoholMax -> %d", origDemon)
            restored = true
        end
    end
    return restored
end

function AlcoholLogic.OnBattleStart()
    if not State.IsModActive or not State.IsEntertainmentMode then return end

    if not State.IsInPartyMatch then

        State.ResetMatchState()
        demonWasBusted = false
        SaveBackup.BackupSaveGamesFolder()
        State.IsInPartyMatch = true
        AlcoholLogic.EnsurePlayerAlcoholMax()
        AlcoholLogic.EnsureBartenderAlcoholMax()
        AlcoholLogic.DisableAlcoholReductionMechanics()

        local pStatus = State.GetPlayerStatus()
        if State.IsValid(pStatus) then
            local pInit = State.SafeGet(pStatus, "AlcoholCurrent")
            if type(pInit) == "number" and pInit > 0 then
                State.IsRevertingAlcohol = true
                pcall(writeAlcoholInt, pStatus, 0, false, getTargetPlayerMax())
                State.IsRevertingAlcohol = false
            end
        end
        State.LastWrittenPlayerInt = 0
        State.LastWrittenDemonInt  = 0
        State.Log(
            "Party match started (PlayerMax=%d cups, DemonMax=%d, target_knockouts=%d)",
            getTargetPlayerMax(), getTargetDemonMax(), State.Config.target_knockouts
        )
    else

        State.Log(
            "Party match round %d/%d started: restoring persisted player alcohol=%d (%d/%d cups)",
            State.DemonKnockouts + 1, State.Config.target_knockouts,
            State.PersistedPlayerAlcohol, State.DrunkCupsCount, getTargetPlayerMax()
        )
        State.LastValidDemonAlcohol = 0.0
        State.LastWrittenDemonInt   = 0
        demonWasBusted              = false

        local playerStatus = State.GetPlayerStatus()
        local demonStatus  = State.GetBartenderStatus()
        AlcoholLogic.EnsurePlayerAlcoholMax(playerStatus)
        AlcoholLogic.EnsureBartenderAlcoholMax(demonStatus)

        if State.IsValid(demonStatus) then
            State.IsResettingDemonRound = true
            State.SafeSet(demonStatus, "bBusted", false)
            pcall(writeAlcoholInt, demonStatus, 0, false, getTargetDemonMax())
            State.IsResettingDemonRound = false
        end

        if State.IsValid(playerStatus) and State.PersistedPlayerAlcohol > 0 then
            State.IsRevertingAlcohol = true
            local ok, _, written = pcall(writeAlcoholInt, playerStatus, State.PersistedPlayerAlcohol, false, getTargetPlayerMax())
            if ok and type(written) == "number" then
                State.LastWrittenPlayerInt = written
            end
            State.IsRevertingAlcohol = false
        end
    end
end

function AlcoholLogic.ProcessPlayerAlcohol(rawCurrent, playerStatus)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return
    end
    if State.IsReloadingConfig or State.IsRevertingAlcohol then
        return
    end
    if type(rawCurrent) ~= "number" then return end

    local nMax = getTargetPlayerMax()

    if rawCurrent < State.LastWrittenPlayerInt then
        State.IsRevertingAlcohol = true
        local ok, err = pcall(writeAlcoholInt, playerStatus, State.LastWrittenPlayerInt, false, nMax)
        State.IsRevertingAlcohol = false
        if not ok then
            State.Error("Player alcohol ratchet revert failed: %s", tostring(err))
        end
        return
    end

    local deltaRaw = rawCurrent - State.LastWrittenPlayerInt
    if deltaRaw > 0 then
        local remainingCups = math.max(1, nMax - State.DrunkCupsCount)
        local cupsToDrink = math.min(remainingCups, math.max(1, math.floor(deltaRaw + 0.5)))

        State.DrunkCupsCount = State.DrunkCupsCount + cupsToDrink
        local reachedFull = (State.DrunkCupsCount >= nMax)
        local newVal = reachedFull and nMax or State.DrunkCupsCount

        State.PersistedPlayerAlcohol = newVal
        State.LastAlignedAlcohol     = newVal
        State.LastValidPlayerAlcohol = newVal

        State.IsRevertingAlcohol = true
        local ok, _, writtenInt = pcall(function()
            local wOk, tInt = writeAlcoholInt(playerStatus, newVal, true, nMax)
            if reachedFull and State.SafeGet(playerStatus, "bBusted") ~= true then
                State.SafeCall(playerStatus, "Bust")
            end
            return wOk, tInt
        end)
        State.IsRevertingAlcohol = false
        if ok and type(writtenInt) == "number" then
            State.LastWrittenPlayerInt = writtenInt
        elseif not ok then
            State.Error("Player aligned alcohol writeback failed: %s", tostring(writtenInt))
        end

        State.Log("Player drank %d cup(s) (total %d/%d)", cupsToDrink, State.DrunkCupsCount, nMax)

        if reachedFull then
            AlcoholLogic.OnPlayerDefeated()
        end
    end
end

function AlcoholLogic.ProcessDemonAlcohol(rawCurrent, demonStatus)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return
    end
    if State.IsReloadingConfig or State.IsModifyingDemonAlcohol or State.IsRevertingAlcohol or State.IsResettingDemonRound then
        return
    end
    if type(rawCurrent) ~= "number" then return end

    local demonMax = getTargetDemonMax()

    local clamped = math.max(0, math.min(demonMax, rawCurrent))
    State.LastValidDemonAlcohol = clamped
    State.LastWrittenDemonInt   = clamped

    if clamped >= demonMax then
        if not demonWasBusted then
            demonWasBusted = true
            State.Log("Demon reached max alcohol (%d/%d)!", clamped, demonMax)
        end
        if State.SafeGet(demonStatus, "bBusted") ~= true then
            State.IsModifyingDemonAlcohol = true
            pcall(function()
                writeAlcoholInt(demonStatus, demonMax, true, demonMax)
                State.SafeCall(demonStatus, "Bust")
            end)
            State.IsModifyingDemonAlcohol = false
        end
    elseif demonWasBusted and clamped == 0 then

        demonWasBusted = false
    end
end

function AlcoholLogic.HandleSearchModeStart(bWin)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return false
    end

    if not bWin then
        if not State.IsPlayerDefeatedInParty then
            AlcoholLogic.OnPlayerDefeated()
        end
        return false
    end

    local target = math.max(1, State.Config.target_knockouts or 3)
    if (State.DemonKnockouts + 1) < target then
        State.DemonKnockouts = State.DemonKnockouts + 1
        demonWasBusted = false

        State.IsResettingDemonRound = true
        State.IsModifyingDemonAlcohol = true
        local ok, err = pcall(function()
            State.LastValidDemonAlcohol = 0.0
            State.LastWrittenDemonInt   = 0
            local demonStatus = State.GetBartenderStatus()
            if State.IsValid(demonStatus) then
                State.SafeSet(demonStatus, "bBusted", false)
                writeAlcoholInt(demonStatus, 0, false, getTargetDemonMax())
            end
        end)
        State.IsModifyingDemonAlcohol = false
        State.IsResettingDemonRound = false
        if not ok then
            State.Error("Resetting demon for next round failed: %s", tostring(err))
        end

        State.ShowSubtitle(string.format(
            "「 已灌倒恶魔 %d/%d 轮 · 恶魔已重新满杯 」",
            State.DemonKnockouts, target
        ))

        State.Log("Demon knocked out (%d/%d): keeping between-round bar exploration; demon reset to 0, player alcohol persisted.", State.DemonKnockouts, target)
        return true
    else

        State.DemonKnockouts = State.DemonKnockouts + 1
        State.ShowSubtitle(string.format(
            "「 恭喜通关娱乐模式！已连灌恶魔 %d/%d 轮 」",
            State.DemonKnockouts, target
        ))
        State.Log("Final victory reached! DemonKnockouts=%d/%d -> allowing native victory", State.DemonKnockouts, target)
        return false
    end
end

function AlcoholLogic.IsToiletDoorInteractObject(interactObj)
    if not State.IsValid(interactObj) then return false end

    local pointId = State.SafeGet(interactObj, "InteractPointID")
    if pointId == INTERACT_ID_DOOR_TO_TOILET then
        return true
    end

    local okN, fullName = pcall(function() return interactObj:GetFullName() end)
    if okN and type(fullName) == "string" then
        local lower = fullName:lower()
        if lower:find("doortotoilet", 1, true)
            or lower:find("toiletdoor", 1, true)
            or lower:find("bathroomdoor", 1, true) then
            return true
        end
    end
    return false
end

function AlcoholLogic.HandleInteractObject(interactObj)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsPlayerDefeatedInParty then
        return false
    end
    if not AlcoholLogic.IsToiletDoorInteractObject(interactObj) then
        return false
    end

    State.Log("Toilet door interaction intercepted after party defeat! Restoring saves and returning to Main Menu.")

    AlcoholLogic.RestorePlayerAlcoholMax()
    State.ResetMatchState()
    State.IsEntertainmentMode     = false
    State.IsPlayerDefeatedInParty = false

    SaveBackup.RestoreSaveGamesFolderSafe()

    local notice = "「 娱乐局已结束 · 原始存档已恢复 」"
    if type(State.MainMenuLevelName) == "string" and State.MainMenuLevelName ~= "" then
        State.PendingMainMenuSubtitle = notice
        local opened = State.OpenLevel(State.MainMenuLevelName)
        if not opened then
            State.PendingMainMenuSubtitle = nil
            State.ShowSubtitle(notice)
        end
    else
        State.ShowSubtitle(notice)
    end

    return true
end

function AlcoholLogic.PollOnce()
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return
    end
    if State.IsReloadingConfig then return end

    local pStatus = State.GetPlayerStatus()
    if State.IsValid(pStatus) then
        AlcoholLogic.EnsurePlayerAlcoholMax100(pStatus)
        local pCur = State.SafeGet(pStatus, "AlcoholCurrent")
        if type(pCur) == "number" then
            AlcoholLogic.ProcessPlayerAlcohol(pCur, pStatus)
        end
        if State.SafeGet(pStatus, "bBusted") == true and not State.IsPlayerDefeatedInParty then
            AlcoholLogic.OnPlayerDefeated()
        end
    end

    local bStatus = State.GetBartenderStatus()
    if State.IsValid(bStatus) then
        AlcoholLogic.EnsureBartenderAlcoholMax100(bStatus)
        local bCur = State.SafeGet(bStatus, "AlcoholCurrent")
        if type(bCur) == "number" then
            AlcoholLogic.ProcessDemonAlcohol(bCur, bStatus)
        end
    end
end

local function dispatchStatusComp(statusComp)
    if not State.IsValid(statusComp) then return end
    local cur = State.SafeGet(statusComp, "AlcoholCurrent")
    if type(cur) ~= "number" then return end

    local pStatus = State.GetPlayerStatus()
    if State.IsValid(pStatus) and statusComp:GetAddress() == pStatus:GetAddress() then
        AlcoholLogic.ProcessPlayerAlcohol(cur, statusComp)
        return
    end

    local bStatus = State.GetBartenderStatus()
    if State.IsValid(bStatus) and statusComp:GetAddress() == bStatus:GetAddress() then
        AlcoholLogic.ProcessDemonAlcohol(cur, statusComp)
    end
end

local function safeRegisterHook(path, preFn, postFn)
    local registerHook = rawget(_G, "RegisterHook")
    if type(registerHook) ~= "function" then return false end
    local ok, err = pcall(registerHook, path, preFn or function() end, postFn)
    if not ok then
        State.Warn("Hook unavailable (%s): %s", path, tostring(err))
        return false
    end
    State.Log("Hooked %s", path)
    return true
end

function AlcoholLogic.Init()
    State.Callbacks.RestorePlayerAlcoholMax = AlcoholLogic.RestorePlayerAlcoholMax
    if hooksInstalled then return end
    hooksInstalled = true

    safeRegisterHook("/Script/Bacchus.BCS_MainGameSubsystem:Start", nil, function()
        if not State.IsModActive or not State.IsEntertainmentMode then return end
        State.RunOnGameThread(function()
            AlcoholLogic.OnBattleStart()
        end)
    end)

    safeRegisterHook("/Script/Bacchus.BCS_MainGameSubsystem:OnPlayerDrinkedForAchievement", nil, function()
        if not State.IsModActive or not State.IsEntertainmentMode then return end
        State.RunOnGameThread(function()
            AlcoholLogic.PollOnce()
        end)
    end)

    safeRegisterHook("/Script/Bacchus.BCS_MainGameSubsystem:OnBartenderDrinkedForAchievement", nil, function()
        if not State.IsModActive or not State.IsEntertainmentMode then return end
        State.RunOnGameThread(function()
            AlcoholLogic.PollOnce()
        end)
    end)

    safeRegisterHook("/Script/Bacchus.BCS_DrinkerStatusComponent:SetCurrentAlcohol", function(selfParam, valueParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        if State.IsReloadingConfig or State.IsRevertingAlcohol then
            return
        end
        local comp = State.Unwrap(selfParam)
        local val  = State.Unwrap(valueParam)
        if not (State.IsValid(comp) and type(val) == "number") then return end

        local pStatus = State.GetPlayerStatus()
        if State.IsValid(pStatus) and comp:GetAddress() == pStatus:GetAddress() then
            if val < State.LastWrittenPlayerInt then
                pcall(function() valueParam:set(State.LastWrittenPlayerInt) end)
            end
        end
    end, function(selfParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        if State.IsReloadingConfig or State.IsRevertingAlcohol or State.IsModifyingDemonAlcohol or State.IsResettingDemonRound then
            return
        end
        local comp = State.Unwrap(selfParam)
        if State.IsValid(comp) then
            dispatchStatusComp(comp)
        end
    end)

    safeRegisterHook("/Script/Bacchus.BCS_DrinkerStatusComponent:AddCurrentAlcohol", function(selfParam, valueParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        if State.IsReloadingConfig or State.IsRevertingAlcohol then
            return
        end
        local comp  = State.Unwrap(selfParam)
        local delta = State.Unwrap(valueParam)
        if not (State.IsValid(comp) and type(delta) == "number" and delta < 0) then return end

        local pStatus = State.GetPlayerStatus()
        if State.IsValid(pStatus) and comp:GetAddress() == pStatus:GetAddress() then
            pcall(function() valueParam:set(0) end)
        end
    end, function(selfParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        if State.IsReloadingConfig or State.IsRevertingAlcohol or State.IsModifyingDemonAlcohol or State.IsResettingDemonRound then
            return
        end
        local comp = State.Unwrap(selfParam)
        if State.IsValid(comp) then
            dispatchStatusComp(comp)
        end
    end)

    safeRegisterHook("/Script/Bacchus.BCS_DrinkerStatusComponent:Reset", nil, function(selfParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        if State.IsReloadingConfig or State.IsRevertingAlcohol or State.IsResettingDemonRound then
            return
        end
        local comp = State.Unwrap(selfParam)
        if State.IsValid(comp) then
            dispatchStatusComp(comp)
        end
    end)

    safeRegisterHook("/Script/Bacchus.BCS_SearchModeSubsystem:Start", function(_, bWinParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        local bWin = State.Unwrap(bWinParam) == true
        AlcoholLogic.HandleSearchModeStart(bWin)
    end)

    safeRegisterHook("/Script/Bacchus.BCS_InteractObject:Interacted", function(selfParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsPlayerDefeatedInParty then return end
        local interactObj = State.Unwrap(selfParam)
        if State.IsValid(interactObj) then
            AlcoholLogic.HandleInteractObject(interactObj)
        end
    end)

    if not watchdogStarted then
        local loopAsync = rawget(_G, "LoopAsync")
        if type(loopAsync) == "function" then
            watchdogStarted = true
            loopAsync(100, function()
                if not State.IsModActive then
                    return true
                end
                if State.IsMapTransitioning or watchdogBusy then
                    return false
                end
                watchdogBusy = true
                State.RunOnGameThread(function()
                    if not State.IsMapTransitioning then
                        if type(State.Callbacks.PollTitleButton) == "function" then
                            pcall(State.Callbacks.PollTitleButton)
                        end
                        if State.IsEntertainmentMode then
                            if not State.IsInPartyMatch then

                                local curWorld = State.CurrentWorldName or State.GetWorldName()
                                local onMainMenu = (type(State.MainMenuLevelName) == "string"
                                    and State.MainMenuLevelName ~= ""
                                    and curWorld == State.MainMenuLevelName)
                                if not onMainMenu then
                                    local sub = State.GetMainSubsystem()
                                    local inPhase = State.IsValid(sub) and (State.SafeGet(sub, "bIsGamePhase") == true)
                                    if inPhase and State.IsValid(State.GetPlayerStatus()) and State.IsValid(State.GetBartenderStatus()) then
                                        pcall(AlcoholLogic.OnBattleStart)
                                    end
                                end
                            else
                                pcall(AlcoholLogic.PollOnce)
                            end
                        end
                    end
                    watchdogBusy = false
                end)
                return false
            end)
            State.Log("Started single 100ms UI & alcohol watchdog loop")
        end
    end
end

return AlcoholLogic
