local State         = require("state")
local ConfigManager = require("config_manager")
local SaveBackup    = require("save_backup")
local I18n          = require("i18n")

local UMGInjector = {}

local VIS_VISIBLE     = 0
local VIS_COLLAPSED   = 1
local VIS_HITINVIS    = 3
local VIS_SELFHITINVIS = 4

local COLOR_TRANSPARENT = { R = 0.0,   G = 0.0,   B = 0.0,   A = 0.0  }
local COLOR_BG_OFF      = { R = 0.07,  G = 0.025, B = 0.055, A = 0.90 }
local COLOR_BG_ON       = { R = 0.06,  G = 0.24,  B = 0.17,  A = 0.94 }
local COLOR_BG_HOVER    = { R = 0.88,  G = 0.08,  B = 0.35,  A = 0.95 }
local COLOR_TEXT_OFF    = { R = 0.92,  G = 0.84,  B = 0.88,  A = 1.0  }
local COLOR_TEXT_ON     = { R = 0.18,  G = 0.92,  B = 0.62,  A = 1.0  }
local COLOR_WHITE       = { R = 1.0,   G = 1.0,   B = 1.0,   A = 1.0  }
local COLOR_DARK_GOLD   = { R = 0.898, G = 0.757, B = 0.522, A = 1.0  }
local COLOR_SHADOW      = { R = 0.0,   G = 0.0,   B = 0.0,   A = 0.85 }

local titleUI = {
    titleRef         = nil,
    hostWidget       = nil,
    btn              = nil,
    border           = nil,
    textBlock        = nil,
    worldAddr        = 0,
    wasPressed       = false,
    wasHovered       = false,
    clickCooldownEnd = 0,
}

local subState = {
    hostWidget = nil,
    textBlock  = nil,
    worldAddr  = 0,
    token      = 0,
}

local hooksInstalled = false
local scheduledTitleKey = nil

local function slateColor(c)
    return { SpecifiedColor = c, ColorUseRule = 0 }
end

local function makeFText(str)
    local s = tostring(str)

    local ktl = State.StaticFind("/Script/Engine.Default__KismetTextLibrary")
    if State.IsValid(ktl) then
        local ok, txt = pcall(function() return ktl:Conv_StringToText(s) end)
        if ok and txt ~= nil then
            return txt
        end
    end
    local FTextFn = rawget(_G, "FText")
    if type(FTextFn) == "function" then
        return FTextFn(s)
    end
    return s
end

local function makeFName(str)
    local FNameFn = rawget(_G, "FName")
    if type(FNameFn) == "function" then
        return FNameFn(tostring(str))
    end
    return tostring(str)
end

local function getWorldAddr()
    local w = State.GetWorld()
    if not State.IsValid(w) then return 0 end
    local ok, addr = pcall(function() return w:GetAddress() end)
    return (ok and addr) or 0
end

local function findChineseFontObject()
    local fonts = State.FindAll("Font")
    local fallback = nil
    for _, f in ipairs(fonts) do
        if State.IsValid(f) then
            local okN, fullName = pcall(function() return f:GetFullName() end)
            if okN and type(fullName) == "string" and not fullName:find("Default__", 1, true) then
                if fullName:find("/Game/", 1, true) then
                    return f
                end
                if not fallback then
                    fallback = f
                end
            end
        end
    end
    return fallback
end

local function writeLinearColorFields(dst, col)
    if not dst or not col then return end
    pcall(function()
        dst.R = col.R
        dst.G = col.G
        dst.B = col.B
        dst.A = col.A
    end)
end

local function applyTextColorSafe(tb, col)
    if not (State.IsValid(tb) and col) then return end
    pcall(function()
        local co = tb.ColorAndOpacity
        if co then
            co.ColorUseRule = 0
            writeLinearColorFields(co.SpecifiedColor, col)
        end
    end)
end

local function applyTextStyleSafe(tb, text, size, color, fontObj)
    if not State.IsValid(tb) then return end
    if State.IsValid(fontObj) then
        pcall(function() tb.Font.FontObject = fontObj end)
    end
    if size then
        pcall(function() tb.Font.Size = size end)
    end
    if color then
        applyTextColorSafe(tb, color)
    end
    if text ~= nil then
        local ft = makeFText(text)
        pcall(function() tb:SetText(ft) end)
    end
end

local function newWidget(tree, classPath, objName)
    local cls = State.StaticFind(classPath)
    local sco = rawget(_G, "StaticConstructObject")
    if not (State.IsValid(cls) and State.IsValid(tree) and type(sco) == "function") then
        return nil
    end
    local ok, w = pcall(sco, cls, tree, makeFName(objName))
    if ok and State.IsValid(w) then return w end
    return nil
end

local function getToggleLabel(isOn)
    return I18n.T(isOn and "toggle_on" or "toggle_off")
end

local function refreshToggleVisual(hovered)
    if not (State.IsValid(titleUI.border) and State.IsValid(titleUI.textBlock)) then
        return
    end
    local isOn = State.IsEntertainmentMode == true
    local bgCol, txtCol
    if hovered then
        bgCol  = COLOR_BG_HOVER
        txtCol = COLOR_WHITE
    elseif isOn then
        bgCol  = COLOR_BG_ON
        txtCol = COLOR_TEXT_ON
    else
        bgCol  = COLOR_BG_OFF
        txtCol = COLOR_TEXT_OFF
    end
    pcall(function() writeLinearColorFields(titleUI.border.BrushColor, bgCol) end)
    applyTextColorSafe(titleUI.textBlock, txtCol)
    pcall(function() titleUI.textBlock:SetText(makeFText(getToggleLabel(isOn))) end)
end

function UMGInjector.UpdateToggleButtonLabel(isOn)
    refreshToggleVisual(titleUI.wasHovered)
end

function UMGInjector.ToggleEntertainmentMode()
    if not State.IsModActive then return end

    State.IsEntertainmentMode = not State.IsEntertainmentMode
    State.ResetMatchState()

    if State.IsEntertainmentMode then
        ConfigManager.LoadConfig()

        SaveBackup.BackupSaveGamesFolder()
        refreshToggleVisual(titleUI.wasHovered)
        State.Log("Entertainment Mode toggled ON")
    else

        if not State.IsInPartyMatch and SaveBackup.HasLockFile() then
            SaveBackup.RestoreSaveGamesFolderSafe()
        end
        refreshToggleVisual(titleUI.wasHovered)
        State.Log("Entertainment Mode toggled OFF")
    end
end

function UMGInjector.HideAndDestroyToggleButton()
    scheduledTitleKey = nil
    if State.IsValid(titleUI.hostWidget) then
        pcall(function() titleUI.hostWidget:SetVisibility(VIS_COLLAPSED) end)
        pcall(function() titleUI.hostWidget:RemoveFromParent() end)
    end
    titleUI.titleRef   = nil
    titleUI.hostWidget = nil
    titleUI.btn        = nil
    titleUI.border     = nil
    titleUI.textBlock  = nil
    titleUI.worldAddr  = 0
    titleUI.wasPressed = false
    titleUI.wasHovered = false
end

function UMGInjector.ClearRefsOnMapUnload()
    scheduledTitleKey  = nil
    titleUI.titleRef   = nil
    titleUI.hostWidget = nil
    titleUI.btn        = nil
    titleUI.border     = nil
    titleUI.textBlock  = nil
    titleUI.worldAddr  = 0
    titleUI.wasPressed = false
    titleUI.wasHovered = false

    subState.hostWidget = nil
    subState.textBlock  = nil
    subState.worldAddr  = 0
    subState.token      = subState.token + 1
end

function UMGInjector.ResetSubtitleCache()
    if State.IsValid(subState.hostWidget) then
        pcall(function() subState.hostWidget:SetVisibility(VIS_COLLAPSED) end)
        pcall(function() subState.hostWidget:RemoveFromParent() end)
    end
    subState.hostWidget = nil
    subState.textBlock  = nil
    subState.worldAddr  = 0
end

function UMGInjector.InjectIntoTitle(title)
    if not State.IsModActive then return false end
    if not State.IsValid(title) then return false end

    local wName = State.GetObjectName(title)
    if wName == "Default__WB_Title_C" then
        return false
    end

    local worldName = State.GetWorldName()
    if worldName and worldName ~= "" and not State.MainMenuLevelName then
        State.MainMenuLevelName = worldName
        State.Log("Cached MainMenuLevelName = %s", State.MainMenuLevelName)
    end
    if SaveBackup.HasLockFile() and not State.IsInPartyMatch then
        SaveBackup.CheckAndRecoverOnStartup()
    end

    local curAddr = getWorldAddr()
    if State.IsValid(titleUI.hostWidget) and titleUI.worldAddr == curAddr and curAddr ~= 0 then
        titleUI.titleRef = title
        refreshToggleVisual(false)
        return true
    end

    UMGInjector.HideAndDestroyToggleButton()

    local world = State.GetWorld()
    local pc = State.GetPlayerController()
    local wbl = State.StaticFind("/Script/UMG.Default__WidgetBlueprintLibrary")
    local userWidgetCls = State.StaticFind("/Script/UMG.UserWidget")
    local treeCls = State.StaticFind("/Script/UMG.WidgetTree")

    if not (State.IsValid(world) and State.IsValid(pc) and State.IsValid(wbl) and State.IsValid(userWidgetCls)) then
        State.Warn("InjectIntoTitle deferred: World/PC/WBL not ready (world=%s, pc=%s)",
            tostring(State.IsValid(world)), tostring(State.IsValid(pc)))
        return false
    end

    State.Log("InjectIntoTitle step 1: creating host (world=%s, pc=%s)",
        tostring(State.GetObjectName(world)), tostring(State.GetObjectName(pc)))

    local ok, err = pcall(function()
        local host = wbl:Create(world, userWidgetCls, pc)
        State.Log("InjectIntoTitle step 2: host created (valid=%s)", tostring(State.IsValid(host)))
        if not State.IsValid(host) then
            error("WidgetBlueprintLibrary:Create returned invalid host")
        end
        if not State.IsValid(host.WidgetTree) and State.IsValid(treeCls) then
            local sco = rawget(_G, "StaticConstructObject")
            host.WidgetTree = sco(treeCls, host, makeFName("PartyMode_TitleTree"))
        end
        local tree = host.WidgetTree
        State.Log("InjectIntoTitle step 3: tree ready (valid=%s)", tostring(State.IsValid(tree)))
        if not State.IsValid(tree) then
            error("host.WidgetTree invalid")
        end

        local canvas = newWidget(tree, "/Script/UMG.CanvasPanel", "PartyMode_TitleCanvas")
        local btn    = newWidget(tree, "/Script/UMG.Button",      "PartyMode_ToggleBtn")
        local border = newWidget(tree, "/Script/UMG.Border",      "PartyMode_ToggleBorder")
        local tb     = newWidget(tree, "/Script/UMG.TextBlock",   "PartyMode_ToggleText")
        if not (canvas and btn and border and tb) then
            error("failed to construct Canvas/Button/Border/TextBlock")
        end

        tree.RootWidget = canvas
        State.Log("InjectIntoTitle step 4: widgets constructed, finding font...")

        local fontObj = findChineseFontObject()
        applyTextStyleSafe(tb, getToggleLabel(State.IsEntertainmentMode), 16, COLOR_TEXT_OFF, fontObj)

        State.Log("InjectIntoTitle step 5: wiring button hierarchy...")
        pcall(function()
            btn.IsFocusable = false
            writeLinearColorFields(btn.BackgroundColor, COLOR_TRANSPARENT)
            local pad = border.Padding
            if pad then
                pad.Left   = 20.0
                pad.Top    = 10.0
                pad.Right  = 20.0
                pad.Bottom = 10.0
            end
            border:SetHorizontalAlignment(2)
            border:SetVerticalAlignment(2)
            writeLinearColorFields(border.BrushColor, State.IsEntertainmentMode and COLOR_BG_ON or COLOR_BG_OFF)
            border:AddChild(tb)
            btn:AddChild(border)
        end)

        local slot = canvas:AddChildToCanvas(btn)
        if State.IsValid(slot) then
            pcall(function()
                local ld = slot.LayoutData
                if ld and ld.Offsets then
                    ld.Offsets.Left = 48.0
                    ld.Offsets.Top  = 42.0
                end
                slot:SetAutoSize(true)
            end)
        end

        State.Log("InjectIntoTitle step 6: AddToViewport...")
        host:AddToViewport(9990)

        titleUI.titleRef   = title
        titleUI.hostWidget = host
        titleUI.btn        = btn
        titleUI.border     = border
        titleUI.textBlock  = tb
        titleUI.worldAddr  = curAddr
        titleUI.wasPressed = false
        titleUI.wasHovered = false
    end)

    if not ok then
        State.Error("InjectIntoTitle failed: %s", tostring(err))
        UMGInjector.HideAndDestroyToggleButton()
        return false
    end

    refreshToggleVisual(false)
    State.Log("Injected standalone PartyMode Toggle button on title screen")
    return true
end

function UMGInjector.PollTitleButton()
    if not State.IsModActive then return end
    if not State.IsValid(titleUI.hostWidget) or not State.IsValid(titleUI.btn) then
        return
    end

    local curAddr = getWorldAddr()
    if curAddr == 0 or curAddr ~= titleUI.worldAddr then
        UMGInjector.HideAndDestroyToggleButton()
        return
    end
    if titleUI.titleRef ~= nil and not State.IsValid(titleUI.titleRef) then
        UMGInjector.HideAndDestroyToggleButton()
        return
    end

    local okH, hovered = pcall(function() return titleUI.btn:IsHovered() end)
    if okH and hovered ~= titleUI.wasHovered then
        titleUI.wasHovered = hovered
        refreshToggleVisual(hovered)
    end

    local okP, pressed = pcall(function() return titleUI.btn:IsPressed() end)
    if okP then
        if pressed and not titleUI.wasPressed then
            titleUI.wasPressed = true
            local now = os.clock()
            if now >= (titleUI.clickCooldownEnd or 0) then
                titleUI.clickCooldownEnd = now + 0.30
                UMGInjector.ToggleEntertainmentMode()
            end
        elseif not pressed then
            titleUI.wasPressed = false
        end
    end
end

local function waitAndInjectTitle(title, attempts)
    attempts = attempts or 0
    if not State.IsModActive or attempts > 40 then return end
    if not State.IsValid(title) then return end

    local wName = State.GetObjectName(title)
    if wName == "Default__WB_Title_C" then return end

    if attempts == 0 then
        if scheduledTitleKey == wName then
            return
        end
        scheduledTitleKey = wName
    end

    State.Delay(800, function()
        if not State.IsModActive or not State.IsValid(title) then
            scheduledTitleKey = nil
            return
        end
        local pc = State.GetPlayerController()
        if State.IsValid(pc) then
            local ok = UMGInjector.InjectIntoTitle(title)
            if not ok then
                waitAndInjectTitle(title, attempts + 1)
            end
        else
            waitAndInjectTitle(title, attempts + 1)
        end
    end)
end

function UMGInjector.DiscoverAndInjectTitle(maxAttempts)
    maxAttempts = maxAttempts or 20
    if not State.IsModActive then return end

    local function step(remaining)
        if not State.IsModActive then return end
        if State.IsValid(titleUI.hostWidget) and titleUI.worldAddr == getWorldAddr() then return end

        local pick = nil
        local list = State.FindAll("WB_Title_C")
        for _, t in ipairs(list) do
            local nm = State.GetObjectName(t)
            if nm and nm ~= "Default__WB_Title_C" then
                pick = t
                break
            end
        end

        if pick then
            State.Log("Discovered live WB_Title_C (%s)", tostring(State.GetObjectName(pick)))
            waitAndInjectTitle(pick, 0)
            return
        end

        if remaining > 0 then
            State.Delay(1000, function()
                step(remaining - 1)
            end)
        end
    end

    State.RunOnGameThread(function()
        step(maxAttempts)
    end)
end

local function ensureSubtitleWidget()
    local curAddr = getWorldAddr()
    if State.IsValid(subState.hostWidget) and State.IsValid(subState.textBlock) and subState.worldAddr == curAddr and curAddr ~= 0 then
        return subState.textBlock, subState.hostWidget
    end

    UMGInjector.ResetSubtitleCache()

    local world = State.GetWorld()
    local pc = State.GetPlayerController()
    local wbl = State.StaticFind("/Script/UMG.Default__WidgetBlueprintLibrary")
    local userWidgetCls = State.StaticFind("/Script/UMG.UserWidget")
    local treeCls = State.StaticFind("/Script/UMG.WidgetTree")

    if not (State.IsValid(world) and State.IsValid(pc) and State.IsValid(wbl) and State.IsValid(userWidgetCls)) then
        return nil, nil
    end

    local ok, tb, host = pcall(function()
        local h = wbl:Create(world, userWidgetCls, pc)
        if not State.IsValid(h) then error("Create subtitle host failed") end
        if not State.IsValid(h.WidgetTree) and State.IsValid(treeCls) then
            local sco = rawget(_G, "StaticConstructObject")
            h.WidgetTree = sco(treeCls, h, makeFName("PartyMode_SubTree"))
        end
        local tree = h.WidgetTree
        local canvas = newWidget(tree, "/Script/UMG.CanvasPanel", "PartyMode_SubCanvas")
        local textB  = newWidget(tree, "/Script/UMG.TextBlock",   "PartyMode_SubText")
        if not (canvas and textB) then error("Create subtitle widgets failed") end

        tree.RootWidget = canvas

        local fontObj = findChineseFontObject()
        applyTextStyleSafe(textB, "", 22, COLOR_DARK_GOLD, fontObj)

        local slot = canvas:AddChildToCanvas(textB)
        if State.IsValid(slot) then
            pcall(function()
                local ld = slot.LayoutData
                if ld then
                    if ld.Anchors then
                        if ld.Anchors.Minimum then ld.Anchors.Minimum.X = 0.5; ld.Anchors.Minimum.Y = 0.88 end
                        if ld.Anchors.Maximum then ld.Anchors.Maximum.X = 0.5; ld.Anchors.Maximum.Y = 0.88 end
                    end
                    if ld.Alignment then
                        ld.Alignment.X = 0.5
                        ld.Alignment.Y = 0.5
                    end
                    if ld.Offsets then
                        ld.Offsets.Left   = 0.0
                        ld.Offsets.Top    = 0.0
                        ld.Offsets.Right  = 0.0
                        ld.Offsets.Bottom = 0.0
                    end
                end
                slot:SetAutoSize(true)
            end)
        end

        h:SetVisibility(VIS_COLLAPSED)
        h:AddToViewport(9995)
        State.Log("Subtitle overlay widget created successfully")
        return textB, h
    end)

    if not ok then
        State.Warn("Subtitle widget creation failed: %s", tostring(tb))
        return nil, nil
    end

    subState.hostWidget = host
    subState.textBlock  = tb
    subState.worldAddr  = curAddr
    return tb, host
end

function UMGInjector.ShowSubtitle(text, durationMs)
    if type(text) ~= "string" or text == "" then return end
    durationMs = durationMs or 3500

    State.RunOnGameThread(function()
        local tb, host = ensureSubtitleWidget()
        if not (State.IsValid(tb) and State.IsValid(host)) then
            return
        end

        subState.token = subState.token + 1
        local myToken = subState.token

        pcall(function() tb:SetText(makeFText(text)) end)
        pcall(function() host:SetVisibility(VIS_SELFHITINVIS) end)

        State.Delay(durationMs, function()
            if subState.token ~= myToken then return end
            if State.IsValid(subState.hostWidget) then
                pcall(function() subState.hostWidget:SetVisibility(VIS_COLLAPSED) end)
            end
        end)
    end)
end

function UMGInjector.Init()
    State.Callbacks.ShowSubtitle       = UMGInjector.ShowSubtitle
    State.Callbacks.UpdateToggleButton = UMGInjector.UpdateToggleButtonLabel
    State.Callbacks.HideInjectedUI     = UMGInjector.HideAndDestroyToggleButton
    State.Callbacks.PollTitleButton    = UMGInjector.PollTitleButton

    if hooksInstalled then return end
    hooksInstalled = true

    local notifyNew = rawget(_G, "NotifyOnNewObject")
    if type(notifyNew) == "function" then
        local ok, err = pcall(notifyNew, "/Script/UMG.UserWidget", function(obj)
            if not State.IsModActive then return end
            if not State.IsValid(obj) then return end
            local okC, cn = pcall(function() return obj:GetClass():GetFName():ToString() end)
            local nn = State.GetObjectName(obj)
            if okC and cn == "WB_Title_C" and nn ~= "Default__WB_Title_C" then
                State.Log("NotifyOnNewObject caught WB_Title_C (%s)", tostring(nn))
                waitAndInjectTitle(obj, 0)
            end
        end)
        if not ok then
            State.Warn("NotifyOnNewObject(UserWidget) unavailable: %s", tostring(err))
        end
    end

    UMGInjector.DiscoverAndInjectTitle(25)
end

return UMGInjector
