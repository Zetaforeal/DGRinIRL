-- main.lua
-- 《酒鬼女神的酒诡》(Drunken Goddess Reflux / PUKEY GODDESS SHOT TRICK)
-- 现实聚会娱乐模式 (Party Mode) UE4SS Lua Mod 入口
--
-- 核心生命周期：
-- 1. 启动自愈检查：若检测到残留 SaveGames_Backup/.lock，立即自动还原原始存档
-- 2. 初始化配置管理（F5 热重载）、UMG 主菜单 Toggle 与字幕、核心酒量与车轮战逻辑、F12 紧急复位
-- 3. 监听 PostLoadMap：动态缓存 MainMenuLevelName、返回主菜单时自动还原存档与重置状态、
--    清理跨地图失效的 UMG 字幕引用并重新注入主菜单按钮

local State         = require("state")
local SaveBackup    = require("save_backup")
local ConfigManager = require("config_manager")
local UMGInjector   = require("umg_injector")
local AlcoholLogic  = require("alcohol_logic")
local PanicReset    = require("panic_reset")

local Main = {}

--------------------------------------------------------------------------------
-- 关卡卸载前回调（PreLoadMap）：立即冻结轮询并丢弃旧 UObject 引用，彻底防切图闪退
--------------------------------------------------------------------------------
function Main.OnMapUnloading()
    -- 切入对局地图前再次幂等确保原始存档已备份（防止跨局保持娱乐模式开启时遗漏备份）
    if State.IsModActive and State.IsEntertainmentMode and not State.IsInPartyMatch then
        SaveBackup.BackupSaveGamesFolder()
    end
    State.IsMapTransitioning = true
    UMGInjector.ClearRefsOnMapUnload()
    State.Log("PreLoadMap -> paused watchdog & cleared UI refs")
end

local function scheduleBootAntiFreezeGuard()
    -- 防御机制：若在 Boot 警告页超过 10 秒仍未出现主菜单 WB_Title_C（例如 Proton 下媒体播放器或窗口失焦卡死），
    -- 自动调用 UBCS_BootNoticeWidget:OnLogoMovieFinished(true) 解除卡死进入主菜单
    State.Delay(10000, function()
        if not State.IsModActive then return end
        if State.CurrentWorldName ~= "Boot" then return end
        local titleList = State.FindAll("WB_Title_C")
        for _, t in ipairs(titleList) do
            if State.GetObjectName(t) ~= "Default__WB_Title_C" then
                return -- 主菜单已正常出现，无需干预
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

--------------------------------------------------------------------------------
-- 关卡加载完成回调（PostLoadMap）
--------------------------------------------------------------------------------
function Main.OnMapLoaded(worldName)
    -- 切图后旧 World 的 UMG 控件全部失效，立即清理缓存防止悬垂引用崩溃
    UMGInjector.ClearRefsOnMapUnload()

    if type(worldName) ~= "string" or worldName == "" then
        worldName = State.GetWorldName() or ""
    end
    State.CurrentWorldName = worldName
    State.Log("PostLoadMap -> %s (MainMenu=%s, Active=%s, Party=%s)",
        tostring(worldName), tostring(State.MainMenuLevelName),
        tostring(State.IsModActive), tostring(State.IsEntertainmentMode))

    -- 延迟 1000ms 待新关卡对象稳定后再恢复轮询
    State.Delay(1000, function()
        State.IsMapTransitioning = false
    end)

    if worldName == "Boot" then
        scheduleBootAntiFreezeGuard()
    end

    -- 检测是否返回主菜单关卡
    local isMainMenu = (type(State.MainMenuLevelName) == "string"
        and State.MainMenuLevelName ~= ""
        and worldName == State.MainMenuLevelName)

    if isMainMenu then
        -- 返回主菜单时：还原临时酒量上限、异步安全还原原始存档，并重置局内状态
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

        -- 播放切图前挂起的主菜单提示字幕（如紧急复位 / 厕所门退回提示）
        if type(State.PendingMainMenuSubtitle) == "string" and State.PendingMainMenuSubtitle ~= "" then
            local msg = State.PendingMainMenuSubtitle
            State.PendingMainMenuSubtitle = nil
            State.Delay(800, function()
                State.ShowSubtitle(msg)
            end)
        end

        -- 仅当 Mod 未被紧急禁用时，重新发现并注入主菜单 Toggle 按钮
        if State.IsModActive then
            UMGInjector.DiscoverAndInjectTitle(25)
        end
    else
        -- 首次从 Boot 切入首个关卡时 MainMenuLevelName 尚未缓存，主动探测 WB_Title_C
        if State.IsModActive and (State.MainMenuLevelName == nil or State.MainMenuLevelName == "") then
            UMGInjector.DiscoverAndInjectTitle(30)
        end
        -- 进入非主菜单关卡（对局地图）时：若处于娱乐模式但尚未进入对局，确保清零残余状态
        if State.IsModActive and State.IsEntertainmentMode and not State.IsInPartyMatch then
            State.ResetMatchState()
        end
    end
end

--------------------------------------------------------------------------------
-- Mod 启动初始化
--------------------------------------------------------------------------------
function Main.Bootstrap()
    State.Log("==================================================")
    State.Log("Drunken Goddess Reflux - Party Mode Mod loading...")
    State.Log("==================================================")

    -- 1. 启动自愈检查：纯 Lua 二进制文件还原零 cmd.exe，可安全在游戏加载 GameData.sav 之前立即还原
    SaveBackup.CheckAndRecoverOnStartup()

    -- 2. 加载 party_config.json 并注册 F5 热重载
    ConfigManager.Init()

    -- 3. 初始化主菜单 Toggle 按钮注入与暗金色瞬态字幕
    UMGInjector.Init()

    -- 4. 初始化酒量对齐、2.0x 恶魔增伤、三轮车轮战、单向棘轮与厕所门拦截
    AlcoholLogic.Init()

    -- 5. 注册 F12（或 panic_key）紧急复位与禁用 Mod
    PanicReset.Init()

    -- 6. 注册 PreLoadMap + PostLoadMap 监听（禁止 Hook PlayerController:ClientRestart，避免 UE5.8 崩溃）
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

-- 仅在 UE4SS 宿主环境自动启动（单元测试通过 require("main") 时可通过 _G.__PARTY_MODE_TEST 跳过自动执行）
if not rawget(_G, "__PARTY_MODE_TEST") then
    local ok, err = pcall(Main.Bootstrap)
    if not ok then
        State.Error("Bootstrap failed: %s", tostring(err))
    end
end

return Main
