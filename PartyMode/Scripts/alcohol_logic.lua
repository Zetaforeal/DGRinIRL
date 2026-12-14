-- alcohol_logic.lua
-- 核心玩法与数值状态机：
-- 1. 开局状态强制清零与存档备份
-- 2. 反向整数杯扣血对齐与溢出钳位（保留原版 100 上限）
-- 3. 玩家醉酒度跨轮次严格继承
-- 4. 恶魔单轮醉酒度严格设为玩家酒量一半（2.0x 增伤 + 防递归锁）
-- 5. 三轮车轮战击倒胜利判定与续杯拦截
-- 6. 单向醉酒棘轮（禁止降低醉酒度 + 负度数饮品归零）
-- 7. 战败演出完整放行 + 厕所门交互无痕退回主菜单

local State      = require("state")
local SaveBackup = require("save_backup")

local AlcoholLogic = {}

-- 来自 Bacchus_enums.hpp: EBCS_SearchModeInteractPointID::DoorToToilet = 14
local INTERACT_ID_DOOR_TO_TOILET = 14

-- 浮点/整型比较容差（辅助边界判断）
local INT_EPSILON = 0.51

local hooksInstalled  = false
local watchdogStarted = false
local watchdogBusy    = false
local demonWasBusted  = false

-- 降低醉酒度的效果只对恶魔生效，对玩家严格为 0（由玩家侧 Pre-Hook + 棘轮保证）
function AlcoholLogic.DisableAlcoholReductionMechanics()
    -- 保留恶魔解酒技能、回合醒酒与负度数饮品，使其可正常对恶魔生效；
    -- 玩家侧的降低醉酒度在 SetCurrentAlcohol / AddCurrentAlcohol Pre-Hook 与 PollOnce 中全部拦截为 0。
end

function AlcoholLogic.RestoreAlcoholReductionMechanics()
end

--------------------------------------------------------------------------------
-- 辅助：获取当前目标上限（玩家 = N_max，恶魔 = floor(N_max / 2)）
--------------------------------------------------------------------------------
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

--------------------------------------------------------------------------------
-- 负度数饮品归零（非破坏性钳位，严禁删除发牌池数组）
--------------------------------------------------------------------------------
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
    -- 支持 UE TArray（GetArrayNum / ForEach）与 Lua table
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

--------------------------------------------------------------------------------
-- 战败演出放行（严禁立即切换关卡，引导玩家前往厕所结束本局）
--------------------------------------------------------------------------------
function AlcoholLogic.OnPlayerDefeated()
    if State.IsPlayerDefeatedInParty then return end
    State.IsPlayerDefeatedInParty = true
    State.ShowSubtitle("「 酒量已达上限 · 请前往厕所结束本局 」")
    State.Log("Player reached max alcohol (100%%). Allowing native defeat animation & walk to toilet.")
end

--------------------------------------------------------------------------------
-- 将玩家酒量上限设为计算出的杯数上限 N_max，恶魔上限设为玩家的一半（保留原值以便退出/复位还原）
--------------------------------------------------------------------------------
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

-- 兼容旧命名别名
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

--------------------------------------------------------------------------------
-- 新开局 / 跨轮次对局初始化
--------------------------------------------------------------------------------
function AlcoholLogic.OnBattleStart()
    if not State.IsModActive or not State.IsEntertainmentMode then return end

    if not State.IsInPartyMatch then
        -- 全新对局：强制清零所有局内状态，并执行文件夹级存档备份
        State.ResetMatchState()
        demonWasBusted = false
        SaveBackup.BackupSaveGamesFolder()
        State.IsInPartyMatch = true
        AlcoholLogic.EnsurePlayerAlcoholMax()
        AlcoholLogic.EnsureBartenderAlcoholMax()
        AlcoholLogic.DisableAlcoholReductionMechanics()
        -- 同步开局当前初始酒精基线，防止载入动画/非零初始值被误判为本轮喝了第一杯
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
        -- 同一局的下一轮（Round 2 / Round 3）：玩家酒量跨轮严格继承，恶魔归零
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
        -- 明确清空恶魔醉酒度开启下一轮
        if State.IsValid(demonStatus) then
            State.IsResettingDemonRound = true
            State.SafeSet(demonStatus, "bBusted", false)
            pcall(writeAlcoholInt, demonStatus, 0, false, getTargetDemonMax())
            State.IsResettingDemonRound = false
        end
        -- 玩家醉酒度跨轮严格保持不变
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

--------------------------------------------------------------------------------
-- 玩家醉酒度变更处理：单向棘轮 + 反向整数杯扣血对齐与溢出钳位
--------------------------------------------------------------------------------
function AlcoholLogic.ProcessPlayerAlcohol(rawCurrent, playerStatus)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return
    end
    if State.IsReloadingConfig or State.IsRevertingAlcohol then
        return
    end
    if type(rawCurrent) ~= "number" then return end

    local nMax = getTargetPlayerMax()

    -- 1. 单向醉酒棘轮：严禁任何降低醉酒度（1 点 = 1 杯，精确整型比对）
    if rawCurrent < State.LastWrittenPlayerInt then
        State.IsRevertingAlcohol = true
        local ok, err = pcall(writeAlcoholInt, playerStatus, State.LastWrittenPlayerInt, false, nMax)
        State.IsRevertingAlcohol = false
        if not ok then
            State.Error("Player alcohol ratchet revert failed: %s", tostring(err))
        end
        return
    end

    -- 2. 检测正向醉酒增量 -> 1 点游戏醉酒度 = 现实 1 杯（带剩余杯数溢出钳位）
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

        -- 加锁将精确杯数回写至游戏对象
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

        -- 满血触发战败演出放行（不立即切图）
        if reachedFull then
            AlcoholLogic.OnPlayerDefeated()
        end
    end
end

--------------------------------------------------------------------------------
-- 恶魔醉酒度变更处理：允许恶魔降低醉酒度（解酒技能/回合醒酒/跨轮清空正常生效），达上限即倒地
--------------------------------------------------------------------------------
function AlcoholLogic.ProcessDemonAlcohol(rawCurrent, demonStatus)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return
    end
    if State.IsReloadingConfig or State.IsModifyingDemonAlcohol or State.IsRevertingAlcohol or State.IsResettingDemonRound then
        return
    end
    if type(rawCurrent) ~= "number" then return end

    local demonMax = getTargetDemonMax()

    -- 恶魔允许降低醉酒度（所有降低醉酒度的效果只对恶魔生效，且跨轮清空自然放行）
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
        -- 恶魔已被游戏清空开启下一轮
        demonWasBusted = false
    end
end

--------------------------------------------------------------------------------
-- 三轮车轮战：拦截恶魔倒地后的胜利结算跳转（未满 target_knockouts 时续杯开下一轮）
--------------------------------------------------------------------------------
function AlcoholLogic.HandleSearchModeStart(bWin)
    if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then
        return false
    end

    -- 战败进入搜索/走廊阶段：完整放行，等待玩家走向厕所门
    if not bWin then
        if not State.IsPlayerDefeatedInParty then
            AlcoholLogic.OnPlayerDefeated()
        end
        return false
    end

    -- 恶魔满瓶倒地后准备进入胜利阶段
    local target = math.max(1, State.Config.target_knockouts or 3)
    if (State.DemonKnockouts + 1) < target then
        State.DemonKnockouts = State.DemonKnockouts + 1

        -- 加锁重置恶魔醉酒度为 0，准备下一轮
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

        -- 延迟 150ms 在游戏线程触发原版下一轮发牌/续杯流程（MainGameSubsystem:Start(false)）
        State.Delay(150, function()
            if not State.IsModActive or not State.IsEntertainmentMode then return end
            local sub = State.GetMainSubsystem()
            if State.IsValid(sub) then
                State.SafeCall(sub, "Start", false)
            end
        end)

        State.Log("Intercepted win transition: DemonKnockouts=%d/%d -> starting next round", State.DemonKnockouts, target)
        return true
    else
        -- 达成最终胜利轮数：放行原版最终胜利结算过场动画
        State.DemonKnockouts = State.DemonKnockouts + 1
        State.Log("Final victory reached! DemonKnockouts=%d/%d -> allowing native victory", State.DemonKnockouts, target)
        return false
    end
end

--------------------------------------------------------------------------------
-- 战败后厕所门交互拦截与无痕退出
--------------------------------------------------------------------------------
function AlcoholLogic.IsToiletDoorInteractObject(interactObj)
    if not State.IsValid(interactObj) then return false end

    -- 首选：精确匹配反射枚举 EBCS_SearchModeInteractPointID::DoorToToilet (14)
    local pointId = State.SafeGet(interactObj, "InteractPointID")
    if pointId == INTERACT_ID_DOOR_TO_TOILET then
        return true
    end

    -- 兜底：匹配对象名称关键字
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

    -- 还原临时修改的玩家酒量上限，重置局内状态并关闭娱乐模式标记
    AlcoholLogic.RestorePlayerAlcoholMax()
    State.ResetMatchState()
    State.IsEntertainmentMode     = false
    State.IsPlayerDefeatedInParty = false

    -- 立即还原原始存档
    SaveBackup.RestoreSaveGamesFolder()

    -- 退回缓存的主菜单关卡，并在加载完成后提示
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

--------------------------------------------------------------------------------
-- 单次轮询同步（捕获 C++ 直接改写 AlcoholCurrent 而不经过蓝图 UFunction 的情况）
--------------------------------------------------------------------------------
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

--------------------------------------------------------------------------------
-- 判断给定 UBCS_DrinkerStatusComponent 属于玩家还是恶魔
--------------------------------------------------------------------------------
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

--------------------------------------------------------------------------------
-- 安装所有玩法 Hook 与单一 LoopAsync 守护循环
--------------------------------------------------------------------------------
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

    -- 1. 对局开始 / 跨轮续杯
    safeRegisterHook("/Script/Bacchus.BCS_MainGameSubsystem:Start", nil, function()
        if not State.IsModActive or not State.IsEntertainmentMode then return end
        State.RunOnGameThread(function()
            AlcoholLogic.OnBattleStart()
        end)
    end)

    -- 2. 喝酒事件（Pandemonium 实测验证触发）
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

    -- 4. 角色醉酒度变更直接监听：所有降低醉酒度的效果只对恶魔生效，对玩家严格拦截为 0
    safeRegisterHook("/Script/Bacchus.BCS_DrinkerStatusComponent:SetCurrentAlcohol", function(selfParam, valueParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        if State.IsReloadingConfig or State.IsRevertingAlcohol then
            return
        end
        local comp = State.Unwrap(selfParam)
        local val  = State.Unwrap(valueParam)
        if not (State.IsValid(comp) and type(val) == "number") then return end

        -- 仅拦截玩家醉酒度降低（恶魔降低醉酒度与跨轮清空完全放行）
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

        -- 仅对玩家将负数醉酒度增量归零（恶魔正常享受降低醉酒度）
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

    -- 5. 三轮车轮战：监听 SearchModeSubsystem:Start(bWin, bEventScene)
    safeRegisterHook("/Script/Bacchus.BCS_SearchModeSubsystem:Start", function(_, bWinParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsInPartyMatch then return end
        local bWin = State.Unwrap(bWinParam) == true
        AlcoholLogic.HandleSearchModeStart(bWin)
    end)

    -- 6. 战败后厕所门交互拦截（ABCS_InteractObject:Interacted）
    safeRegisterHook("/Script/Bacchus.BCS_InteractObject:Interacted", function(selfParam)
        if not State.IsModActive or not State.IsEntertainmentMode or not State.IsPlayerDefeatedInParty then return end
        local interactObj = State.Unwrap(selfParam)
        if State.IsValid(interactObj) then
            AlcoholLogic.HandleInteractObject(interactObj)
        end
    end)

    -- 7. 单一 LoopAsync 守护循环（遵循 UE 5.8 单循环 + busy 互斥铁律；同时轮询主菜单按钮与局内醉酒度）
    if not watchdogStarted then
        local loopAsync = rawget(_G, "LoopAsync")
        if type(loopAsync) == "function" then
            watchdogStarted = true
            loopAsync(100, function()
                if not State.IsModActive then
                    return true -- 紧急停用后终止循环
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
                                -- 严格排除主菜单关卡 (Boot)，仅在真正进入对局阶段 (bIsGamePhase == true) 后才启动娱乐局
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
