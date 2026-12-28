local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local MarketplaceService = game:GetService("MarketplaceService")
local VirtualUser = game:GetService("VirtualUser")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Lớp phủ luôn nằm trên cùng: ưu tiên gethui() (không bị game/GUI khác đè),
-- nếu executor không hỗ trợ thì dùng PlayerGui và DisplayOrder lớn nhất.
local OVERLAY_DISPLAY_ORDER = 2147483647

local function getOverlayContainer()
    local ok, hui = pcall(function()
        return gethui and gethui()
    end)
    if ok and typeof(hui) == "Instance" then
        return hui
    end
    return playerGui
end

local overlayParent = getOverlayContainer()

local requestFunc = (syn and syn.request)
    or (http and http.request)
    or http_request
    or (fluxus and fluxus.request)
    or request

local MIN_LEVEL = 1
local MAX_LEVEL = 30
local speedLevel = 1
local BASE_SPEED = 16
local VERTICAL_SPEED = 16

local function getSpeedMultiplier(level)
    return 1.5 ^ (level - 1)
end

local function getSpeedValue(level)
    return BASE_SPEED * getSpeedMultiplier(level)
end

local function formatSpeed(level)
    return string.format("Mốc %d  (%.4g studs/s)", level, getSpeedValue(level))
end

local CHANGE_INTERVAL = 0.12
local MAX_SERVER_PAGES = 20
local PAGE_DELAY = 0.25
local MIN_DISPLAY = 1
local MAX_DISPLAY = 100
local DEFAULT_DISPLAY = 20
local PROMPT_SEARCH_RADIUS = 32

local WINDOW_SIZE = UDim2.fromOffset(520, 506)
local BUBBLE_SIZE = UDim2.fromOffset(52, 52)
local TWEEN_MINIMIZE = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
local TWEEN_RESTORE = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TWEEN_CLOSE = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

local COLOR_BG = Color3.fromRGB(28, 32, 42)
local COLOR_STROKE = Color3.fromRGB(80, 190, 170)
local COLOR_TEXT = Color3.fromRGB(240, 245, 250)
local COLOR_HINT = Color3.fromRGB(150, 160, 175)
local COLOR_DARK_TEXT = Color3.fromRGB(15, 20, 25)
local COLOR_FLY_ON = Color3.fromRGB(100, 235, 150)
local COLOR_FLY_OFF = Color3.fromRGB(255, 205, 85)
local COLOR_NOCLIP_ON = Color3.fromRGB(90, 200, 255)
local COLOR_NOCLIP_OFF = Color3.fromRGB(150, 155, 165)
local COLOR_CLOSE = Color3.fromRGB(245, 100, 100)
local COLOR_MIN = Color3.fromRGB(255, 205, 85)
local COLOR_MINUS = Color3.fromRGB(120, 190, 245)
local COLOR_PLUS = Color3.fromRGB(120, 235, 170)
local COLOR_TAB_ON = Color3.fromRGB(110, 150, 255)
local COLOR_TAB_OFF = Color3.fromRGB(70, 76, 92)
local COLOR_JOIN = Color3.fromRGB(85, 85, 255)
local COLOR_CURRENT = Color3.fromRGB(90, 96, 110)
local COLOR_ROW = Color3.fromRGB(50, 56, 70)
local COLOR_LIST = Color3.fromRGB(40, 45, 56)

local flying = false
local noclip = false
local flyKey = Enum.KeyCode.F
local flyCapturing = false

-- Enum.KeyCode.Unknown nghĩa là chưa gán phím (bấm DELETE khi gán).
local function keyLabel(keyCode)
    if keyCode == nil or keyCode == Enum.KeyCode.Unknown then
        return "CHƯA GÁN"
    end
    return keyCode.Name
end

local character, humanoid, root
local attachment, velocity, orientation
local oldAutoRotate
local oldPlatformStand
local renderConnection

local noclipConnection
local noclipChanged = {}

local gameName = "Unknown"

local isDestroyed = false
local globalConnections = {}

local function trackConnection(conn)
    if conn then
        table.insert(globalConnections, conn)
    end
    return conn
end

local function disconnectAllConnections()
    for index = #globalConnections, 1, -1 do
        local conn = globalConnections[index]
        globalConnections[index] = nil
        if conn then
            pcall(function()
                conn:Disconnect()
            end)
        end
    end
end

local function rejoinServer(statusCallback)
    if statusCallback then
        statusCallback("Đang kết nối lại server hiện tại...")
    end
    local ok, err = pcall(function()
        if game.JobId and game.JobId ~= "" then
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, player)
        else
            TeleportService:Teleport(game.PlaceId, player)
        end
    end)
    if not ok and statusCallback then
        statusCallback("Rejoin thất bại: " .. tostring(err))
    end
end

for _, container in ipairs({ playerGui, overlayParent }) do
    for _, name in ipairs({ "FlyV4_HTZ", "LowServerFinder", "HTZ_Hub", "VietHentaiTools" }) do
        local old = container:FindFirstChild(name)
        if old then
            old:Destroy()
        end
    end
end

task.spawn(function()
    local message = {
        Title = "Việt Hentai Tools",
        Text = "Đã sẵn sàng!",
        Duration = 5
    }
    for _ = 1, 8 do
        local success = pcall(function()
            StarterGui:SetCore("SendNotification", message)
        end)
        if success then
            break
        end
        task.wait(0.5)
    end
end)

task.spawn(function()
    pcall(function()
        local info = MarketplaceService:GetProductInfo(game.PlaceId)
        gameName = info.Name or gameName
    end)
end)

local function makeCorner(parent, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = radius
    corner.Parent = parent
    return corner
end

local function makeButton(parent, name, text, position, size, color, textSize)
    local button = Instance.new("TextButton")
    button.Name = name
    button.Position = position
    button.Size = size
    button.BackgroundColor3 = color
    button.BorderSizePixel = 0
    button.Font = Enum.Font.GothamBold
    button.Text = text
    button.TextColor3 = COLOR_DARK_TEXT
    button.TextSize = textSize or 13
    button.AutoButtonColor = true
    button.Parent = parent
    makeCorner(button, UDim.new(0, 7))
    return button
end

local function makeLabel(parent, name, text, position, size, textSize)
    local label = Instance.new("TextLabel")
    label.Name = name
    label.Position = position
    label.Size = size
    label.BackgroundTransparency = 1
    label.Font = Enum.Font.GothamBold
    label.Text = text
    label.TextColor3 = COLOR_TEXT
    label.TextSize = textSize or 14
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.Parent = parent
    return label
end

local DRAG_THRESHOLD = 5

local function setupBubble(bubbleBtn, onClick)
    local dragging = false
    local moved = false
    local mouseStart
    local posStartX, posStartY

    bubbleBtn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            mouseStart = input.Position
            posStartX = bubbleBtn.Position.X.Offset
            posStartY = bubbleBtn.Position.Y.Offset
        end
    end)

    trackConnection(UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end

        local delta = input.Position - mouseStart
        if not moved and delta.Magnitude > DRAG_THRESHOLD then
            moved = true
        end
        if moved then
            bubbleBtn.Position = UDim2.fromOffset(posStartX + delta.X, posStartY + delta.Y)
        end
    end))

    trackConnection(UserInputService.InputEnded:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
            if not moved then
                onClick()
            end
        end
    end))
end

local gui = Instance.new("ScreenGui")
gui.Name = "VietHentaiTools"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = OVERLAY_DISPLAY_ORDER
gui.Parent = overlayParent

-- Giữ lớp phủ luôn ở trên cùng: nếu game thêm ScreenGui mới vào cùng container,
-- đưa lớp phủ về cuối danh sách con (thứ tự vẽ khi DisplayOrder bằng nhau).
local function raiseOverlay()
    if gui.DisplayOrder ~= OVERLAY_DISPLAY_ORDER then
        gui.DisplayOrder = OVERLAY_DISPLAY_ORDER
    end
    local children = overlayParent:GetChildren()
    if children[#children] ~= gui then
        gui.Parent = nil
        gui.Parent = overlayParent
    end
end

trackConnection(overlayParent.ChildAdded:Connect(function(child)
    if child ~= gui and child:IsA("ScreenGui") and not isDestroyed then
        task.defer(function()
            if gui.Parent and not isDestroyed then
                raiseOverlay()
            end
        end)
    end
end))

local main = Instance.new("Frame")
main.Name = "Main"
main.Size = WINDOW_SIZE
main.Position = UDim2.new(0.5, -WINDOW_SIZE.X.Offset / 2, 0.5, -WINDOW_SIZE.Y.Offset / 2)
main.BackgroundColor3 = COLOR_BG
main.BorderSizePixel = 0
main.Active = true
main.Draggable = true
main.ClipsDescendants = true
main.Visible = false
main.Parent = gui
makeCorner(main, UDim.new(0, 10))

local mainStroke = Instance.new("UIStroke")
mainStroke.Color = COLOR_STROKE
mainStroke.Thickness = 1.5
mainStroke.Parent = main

local title = makeLabel(main, "Title", "Việt Hentai Tools", UDim2.fromOffset(12, 8), UDim2.fromOffset(420, 26), 18)

local closeBtn = makeButton(main, "Close", "X", UDim2.fromOffset(482, 8), UDim2.fromOffset(30, 26), COLOR_CLOSE)

local SET = {
    windowKey = Enum.KeyCode.RightShift,
    capturing = false,
    file = "VHT_Settings.json",
    reserved = {
        [Enum.KeyCode.W] = true, [Enum.KeyCode.A] = true, [Enum.KeyCode.S] = true,
        [Enum.KeyCode.D] = true, [Enum.KeyCode.E] = true, [Enum.KeyCode.Q] = true,
        [Enum.KeyCode.N] = true, [Enum.KeyCode.G] = true,
        [Enum.KeyCode.Escape] = true,
    },
}

local ZM = {}
ZM.customMax = nil
ZM.originalMax = player.CameraMaxZoomDistance
ZM.originalMin = player.CameraMinZoomDistance
ZM.firstPerson = false

local TABS = { groupBtn = {}, sub = {} }
TABS.groupBtn.CHARACTER = makeButton(main, "TabCharacter", "CHARACTER", UDim2.fromOffset(14, 44), UDim2.fromOffset(200, 30), COLOR_TAB_OFF, 11)
TABS.groupBtn.GAME = makeButton(main, "TabGame", "GAME", UDim2.fromOffset(220, 44), UDim2.fromOffset(200, 30), COLOR_TAB_OFF, 11)
SET.tab = makeButton(main, "TabSetting", "SETTING", UDim2.fromOffset(428, 44), UDim2.fromOffset(78, 30), COLOR_TAB_OFF, 9)

local flyTab = makeButton(main, "TabFly", "FLY", UDim2.fromOffset(14, 84), UDim2.fromOffset(100, 28), COLOR_TAB_OFF, 9)
local moveTab = makeButton(main, "TabMove", "MOVE", UDim2.fromOffset(120, 84), UDim2.fromOffset(100, 28), COLOR_TAB_OFF, 9)
local teleportTab = makeButton(main, "TabTeleport", "TELEPORT", UDim2.fromOffset(226, 84), UDim2.fromOffset(100, 28), COLOR_TAB_OFF, 9)
local playerTab = makeButton(main, "TabPlayer", "PLAYER", UDim2.fromOffset(332, 84), UDim2.fromOffset(100, 28), COLOR_TAB_OFF, 9)
local aimTab = makeButton(main, "TabAim", "AIM", UDim2.fromOffset(14, 84), UDim2.fromOffset(90, 28), COLOR_TAB_OFF, 9)
local espTab = makeButton(main, "TabESP", "ESP", UDim2.fromOffset(110, 84), UDim2.fromOffset(90, 28), COLOR_TAB_OFF, 9)
ZM.tab = makeButton(main, "TabVisual", "VISUAL", UDim2.fromOffset(206, 84), UDim2.fromOffset(90, 28), COLOR_TAB_OFF, 9)
local serverTab = makeButton(main, "TabServer", "SERVER", UDim2.fromOffset(302, 84), UDim2.fromOffset(90, 28), COLOR_TAB_OFF, 9)
for _, tab in ipairs({ TABS.groupBtn.CHARACTER, TABS.groupBtn.GAME, SET.tab, flyTab, moveTab, teleportTab, playerTab, aimTab, espTab, ZM.tab, serverTab }) do
    tab.TextColor3 = COLOR_TEXT
end

-- Nhóm tab: CHARACTER và GAME, mỗi nhóm có các tab con hiển thị ở hàng dưới
TABS.groups = {
    CHARACTER = { "FLY", "MOVE", "TELEPORT", "PLAYER", "COMBAT" },
    GAME = { "AIM", "ESP", "VISUAL", "SERVER", "FPS" },
}
TABS.groupOf = {
    FLY = "CHARACTER", MOVE = "CHARACTER", TELEPORT = "CHARACTER", PLAYER = "CHARACTER",
    COMBAT = "CHARACTER",
    AIM = "GAME", ESP = "GAME", VISUAL = "GAME", SERVER = "GAME", FPS = "GAME",
}
TABS.sub = {
    FLY = flyTab, MOVE = moveTab, TELEPORT = teleportTab, PLAYER = playerTab,
    AIM = aimTab, ESP = espTab, VISUAL = ZM.tab, SERVER = serverTab,
}
TABS.current = nil

local flyPage = Instance.new("Frame")
flyPage.Name = "FlyPage"
flyPage.Position = UDim2.fromOffset(0, 120)
flyPage.Size = UDim2.fromOffset(520, 386)
flyPage.BackgroundTransparency = 1
flyPage.Parent = main

local flyTitle = makeLabel(flyPage, "FlyTitle", "DI CHUYỂN & BAY",
    UDim2.fromOffset(12, 8), UDim2.fromOffset(496, 20), 12)
flyTitle.TextColor3 = COLOR_HINT

local toggle = makeButton(flyPage, "ToggleFly", "FLY: OFF",
    UDim2.fromOffset(12, 34), UDim2.fromOffset(244, 40), COLOR_FLY_OFF, 14)

local noclipButton = makeButton(flyPage, "ToggleNoClip", "NOCLIP: OFF",
    UDim2.fromOffset(264, 34), UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)

local minus = makeButton(flyPage, "Minus", "-",
    UDim2.fromOffset(12, 86), UDim2.fromOffset(44, 38), COLOR_MINUS, 18)

local countBox = Instance.new("TextBox")
countBox.Name = "SpeedBox"
countBox.Position = UDim2.fromOffset(64, 86)
countBox.Size = UDim2.fromOffset(392, 38)
countBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
countBox.BorderSizePixel = 0
countBox.Font = Enum.Font.GothamBold
countBox.Text = formatSpeed(speedLevel)
countBox.TextColor3 = Color3.fromRGB(25, 30, 35)
countBox.TextSize = 16
countBox.ClearTextOnFocus = false
countBox.PlaceholderText = "Mốc (1-30)"
countBox.Parent = flyPage
makeCorner(countBox, UDim.new(0, 7))

local plus = makeButton(flyPage, "Plus", "+",
    UDim2.fromOffset(464, 86), UDim2.fromOffset(44, 38), COLOR_PLUS, 18)

local hint = makeLabel(flyPage, "Hint", "E: lên   Q: xuống   E gần vật: tương tác   " .. keyLabel(flyKey) .. ": bay   RightShift: ẩn/hiện",
    UDim2.fromOffset(12, 140), UDim2.fromOffset(496, 22), 11)
hint.Font = Enum.Font.Gotham
hint.TextColor3 = COLOR_HINT
hint.TextXAlignment = Enum.TextXAlignment.Center

-- Nút gán phím bay (mặc định F)
local flyKeyBtn = makeButton(flyPage, "FlyKeybind", "",
    UDim2.fromOffset(12, 170), UDim2.fromOffset(496, 34), COLOR_TAB_OFF, 12)

local function refreshFlyKeyButton()
    flyKeyBtn.Text = "PHÍM BAY: " .. keyLabel(flyKey) .. (flyCapturing and "  (nhấn phím mới...)" or "")
    flyKeyBtn.BackgroundColor3 = flyCapturing and COLOR_CLOSE or COLOR_TAB_OFF
end
refreshFlyKeyButton()

flyKeyBtn.Activated:Connect(function()
    flyCapturing = true
    refreshFlyKeyButton()
end)

local bubble = Instance.new("TextButton")
bubble.Name = "Bubble"
do
    local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    bubble.Position = UDim2.fromOffset(math.floor((viewport.X - BUBBLE_SIZE.X.Offset) / 2), 8)
end
bubble.Size = BUBBLE_SIZE
bubble.BackgroundColor3 = COLOR_STROKE
bubble.BorderSizePixel = 0
bubble.AutoButtonColor = false
bubble.Font = Enum.Font.GothamBold
bubble.Text = "VH"
bubble.TextColor3 = COLOR_DARK_TEXT
bubble.TextSize = 16
bubble.ClipsDescendants = true
bubble.Visible = true
bubble.Parent = gui
makeCorner(bubble, UDim.new(0.5, 0))

bubble.Text = ""
bubble.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
bubble.BackgroundTransparency = 0

local bubbleIcon = Instance.new("ImageLabel")
bubbleIcon.Name = "BubbleIcon"
bubbleIcon.Size = UDim2.fromScale(1, 1)
bubbleIcon.BackgroundTransparency = 1
local BUBBLE_ICON_ID = "97762580444093"
bubbleIcon.Image = "rbxassetid://" .. BUBBLE_ICON_ID
bubbleIcon.ScaleType = Enum.ScaleType.Fit
bubbleIcon.Parent = bubble

-- Thử lần lượt nhiều định dạng link ảnh; nếu đều không tải được thì hiện emoji dự phòng
task.spawn(function()
    local formats = {
        "rbxassetid://" .. BUBBLE_ICON_ID,
        "https://www.roblox.com/asset/?id=" .. BUBBLE_ICON_ID,
        "http://www.roblox.com/asset/?id=" .. BUBBLE_ICON_ID,
    }
    for _, link in ipairs(formats) do
        bubbleIcon.Image = link
        local waited = 0
        while waited < 2 and not bubbleIcon.IsLoaded do
            task.wait(0.2)
            waited += 0.2
        end
        if bubbleIcon.IsLoaded then
            return
        end
    end
    bubbleIcon.Visible = false
    bubble.Text = "🐱"
    bubble.TextSize = 24
end)

local function centeredWindowPosition()
    return UDim2.new(0.5, -WINDOW_SIZE.X.Offset / 2, 0.5, -WINDOW_SIZE.Y.Offset / 2)
end

local windowOpen = false
local windowBusy = false
local openPosition = centeredWindowPosition()

local function tweenWindow(info, goal, onDone)
    local tween = TweenService:Create(main, info, goal)
    if onDone then
        tween.Completed:Once(onDone)
    end
    tween:Play()
    return tween
end

local function minimizeWindow()
    if not windowOpen or windowBusy then
        return
    end
    windowBusy = true
    windowOpen = false
    openPosition = main.Position

    tweenWindow(TWEEN_MINIMIZE, {
        Size = BUBBLE_SIZE,
        Position = bubble.Position,
    }, function()
        main.Visible = false
        main.Size = WINDOW_SIZE
        main.Position = openPosition
        bubble.Visible = true
        windowBusy = false
    end)
end

local function openWindow()
    if windowOpen or windowBusy then
        return
    end
    windowBusy = true
    windowOpen = true
    openPosition = centeredWindowPosition()

    bubble.Visible = false
    main.Visible = true
    main.Size = BUBBLE_SIZE
    main.Position = bubble.Position

    tweenWindow(TWEEN_RESTORE, {
        Size = WINDOW_SIZE,
        Position = openPosition,
    }, function()
        windowBusy = false
    end)
end

local function toggleWindow()
    if windowOpen then
        minimizeWindow()
    else
        openWindow()
    end
end

setupBubble(bubble, openWindow)

do
    local viewportConnection = nil

    local function bindViewport()
        if viewportConnection then
            viewportConnection:Disconnect()
            viewportConnection = nil
        end

        local camera = workspace.CurrentCamera
        if not camera then
            return
        end

        viewportConnection = trackConnection(camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
            if windowOpen and not windowBusy then
                main.Position = centeredWindowPosition()
            end
        end))
    end

    bindViewport()
    trackConnection(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewport))
end

local ESP = {
    Enabled = false,
    Boxes = true,
    Names = true,
    Distance = true,
    Health = true,
    Tracers = false,
    TeamCheck = false,
    Skeleton = true,
    OcclusionCheck = true,
    MaxDistance = 1500,
    EnemyColor = Color3.fromRGB(255, 60, 60),
    TeamColor = Color3.fromRGB(60, 255, 120),
    VisibleColor = Color3.fromRGB(70, 255, 130),
    BlockedColor = Color3.fromRGB(255, 60, 60),
}

ESP.Available = pcall(function()
    Drawing.new("Line"):Remove()
end)

;(function()
local espObjects = {}
local espOcclusion = {}
local espConnection

local function newDrawing(class, props)
    local d = Drawing.new(class)
    for k, v in pairs(props) do
        d[k] = v
    end
    return d
end

local function createESP(targetPlayer)
    local existing = espObjects[targetPlayer]
    if existing then
        return existing
    end

    local skeleton = {}
    for index = 1, 14 do
        skeleton[index] = newDrawing("Line", { Thickness = 1, Visible = false })
    end

    local obj = {
        Outline = newDrawing("Square", { Thickness = 3, Filled = false, Color = Color3.new(0, 0, 0), Transparency = 0.6, Visible = false }),
        Box = newDrawing("Square", { Thickness = 1, Filled = false, Visible = false }),
        Name = newDrawing("Text", { Size = 13, Center = true, Outline = true, Color = Color3.new(1, 1, 1), Visible = false }),
        Tracer = newDrawing("Line", { Thickness = 1, Visible = false }),
        HpBack = newDrawing("Line", { Thickness = 3, Color = Color3.new(0, 0, 0), Visible = false }),
        HpFill = newDrawing("Line", { Thickness = 2, Visible = false }),
        Skeleton = skeleton,
    }

    espObjects[targetPlayer] = obj
    return obj
end

local function hideObj(obj)
    for key, d in pairs(obj) do
        if key == "Skeleton" then
            for _, line in ipairs(d) do
                line.Visible = false
            end
        else
            d.Visible = false
        end
    end
end

local function removeESP(targetPlayer)
    local obj = espObjects[targetPlayer]
    if not obj then
        return
    end
    for key, d in pairs(obj) do
        if key == "Skeleton" then
            for _, line in ipairs(d) do
                line:Remove()
            end
        else
            d:Remove()
        end
    end
    espObjects[targetPlayer] = nil
    espOcclusion[targetPlayer] = nil
end

local function isTeammate(targetPlayer)
    return player.Team ~= nil and targetPlayer.Team == player.Team
end

local function toScreen(camera, worldPos)
    local v = camera:WorldToViewportPoint(worldPos)
    return Vector2.new(v.X, v.Y), v.Z > 0
end

local ESP_BONES_R15 = {
    { "Head", "UpperTorso" },
    { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" },
    { "LeftUpperArm", "LeftLowerArm" },
    { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" },
    { "RightUpperArm", "RightLowerArm" },
    { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" },
    { "LeftUpperLeg", "LeftLowerLeg" },
    { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" },
    { "RightUpperLeg", "RightLowerLeg" },
    { "RightLowerLeg", "RightFoot" },
}

local ESP_BONES_R6 = {
    { "Head", "Torso" },
    { "Torso", "Left Arm" },
    { "Torso", "Right Arm" },
    { "Torso", "Left Leg" },
    { "Torso", "Right Leg" },
}

local espRay = {
    params = RaycastParams.new(),
    filter = {},
}
espRay.params.FilterType = Enum.RaycastFilterType.Exclude
espRay.params.IgnoreWater = true

local function isESPOccluded(targetPlayer, camera, position, character)
    local cached = espOcclusion[targetPlayer]
    local now = os.clock()
    if cached and now - cached.time < 0.12 then
        return cached.visible
    end

    table.clear(espRay.filter)
    local localCharacter = player.Character
    if localCharacter then
        espRay.filter[1] = localCharacter
    end
    espRay.params.FilterDescendantsInstances = espRay.filter

    local hit = workspace:Raycast(camera.CFrame.Position, position - camera.CFrame.Position, espRay.params)
    local visible = true
    if hit and hit.Instance then
        visible = hit.Instance:IsDescendantOf(character)
    end

    espOcclusion[targetPlayer] = { time = now, visible = visible }
    return visible
end

local function updateESPSkeleton(char, obj, camera, color)
    local bones = char:FindFirstChild("UpperTorso") and ESP_BONES_R15 or ESP_BONES_R6
    local lines = obj.Skeleton

    for index = 1, #lines do
        local line = lines[index]
        local bone = bones[index]
        local shown = false

        if ESP.Skeleton and bone then
            local partA = char:FindFirstChild(bone[1])
            local partB = char:FindFirstChild(bone[2])
            if partA and partB then
                local from, fromFront = toScreen(camera, partA.Position)
                local to, toFront = toScreen(camera, partB.Position)
                if fromFront and toFront then
                    line.From = from
                    line.To = to
                    line.Color = color
                    shown = true
                end
            end
        end

        line.Visible = shown
    end
end

local function updateESPPlayer(targetPlayer, obj, camera, localRoot)
    local char = targetPlayer.Character
    local targetRoot = char and char:FindFirstChild("HumanoidRootPart")
    local head = char and char:FindFirstChild("Head")
    local hum = char and char:FindFirstChildOfClass("Humanoid")

    if not (ESP.Enabled and targetRoot and head and hum and hum.Health > 0) then
        hideObj(obj)
        return
    end

    local distance = localRoot and (targetRoot.Position - localRoot.Position).Magnitude or 0
    if distance > ESP.MaxDistance then
        hideObj(obj)
        return
    end

    local headTop, headInFront = toScreen(camera, head.Position + Vector3.new(0, head.Size.Y / 2 + 0.3, 0))
    local footBottom, footInFront = toScreen(camera, targetRoot.Position - Vector3.new(0, 3, 0))
    if not (headInFront and footInFront) then
        hideObj(obj)
        return
    end

    local color = (ESP.TeamCheck and isTeammate(targetPlayer)) and ESP.TeamColor or ESP.EnemyColor
    if ESP.OcclusionCheck then
        local visible = isESPOccluded(targetPlayer, camera, head.Position, char)
        color = visible and ESP.VisibleColor or ESP.BlockedColor
    end

    local height = math.abs(footBottom.Y - headTop.Y)
    local width = height / 2
    local centerX = (headTop.X + footBottom.X) / 2
    local boxPos = Vector2.new(centerX - width / 2, headTop.Y)
    local boxSize = Vector2.new(width, height)

    obj.Outline.Visible = ESP.Boxes
    obj.Box.Visible = ESP.Boxes
    if ESP.Boxes then
        obj.Outline.Position = boxPos
        obj.Outline.Size = boxSize
        obj.Box.Position = boxPos
        obj.Box.Size = boxSize
        obj.Box.Color = color
    end

    local labelParts = {}
    if ESP.Names then
        table.insert(labelParts, targetPlayer.DisplayName)
    end
    if ESP.Distance then
        table.insert(labelParts, string.format("[%dm]", distance))
    end

    obj.Name.Visible = #labelParts > 0
    if obj.Name.Visible then
        obj.Name.Text = table.concat(labelParts, " ")
        obj.Name.Color = color
        obj.Name.Position = Vector2.new(centerX, boxPos.Y - 16)
    end

    obj.HpBack.Visible = ESP.Health
    obj.HpFill.Visible = ESP.Health
    if ESP.Health then
        local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
        local x = boxPos.X - 5
        obj.HpBack.From = Vector2.new(x, boxPos.Y)
        obj.HpBack.To = Vector2.new(x, boxPos.Y + height)
        obj.HpFill.From = Vector2.new(x, boxPos.Y + height)
        obj.HpFill.To = Vector2.new(x, boxPos.Y + height * (1 - ratio))
        if ESP.OcclusionCheck then
            obj.HpFill.Color = color
        else
            obj.HpFill.Color = Color3.fromHSV(ratio * 0.33, 1, 1)
        end
    end

    obj.Tracer.Visible = ESP.Tracers
    if ESP.Tracers then
        local vp = camera.ViewportSize
        obj.Tracer.From = Vector2.new(vp.X / 2, vp.Y)
        obj.Tracer.To = Vector2.new(centerX, footBottom.Y)
        obj.Tracer.Color = color
    end

    updateESPSkeleton(char, obj, camera, color)
end

local function refreshESP()
    local camera = workspace.CurrentCamera
    if not camera then
        return
    end

    local localChar = player.Character
    local localRoot = localChar and localChar:FindFirstChild("HumanoidRootPart")

    for _, targetPlayer in ipairs(Players:GetPlayers()) do
        if targetPlayer ~= player then
            updateESPPlayer(targetPlayer, createESP(targetPlayer), camera, localRoot)
        end
    end
end

local function setESPEnabled(state)
    ESP.Enabled = state and ESP.Available

    if ESP.Enabled then
        if not espConnection then
            espConnection = RunService.RenderStepped:Connect(refreshESP)
        end
    else
        if espConnection then
            espConnection:Disconnect()
            espConnection = nil
        end
        for _, obj in pairs(espObjects) do
            hideObj(obj)
        end
    end
end

function ESP.Destroy()
    setESPEnabled(false)
    for targetPlayer in pairs(espObjects) do
        removeESP(targetPlayer)
    end
end

trackConnection(Players.PlayerRemoving:Connect(removeESP))

local espPage = Instance.new("Frame")
espPage.Name = "ESPPage"
espPage.Position = UDim2.fromOffset(0, 120)
espPage.Size = UDim2.fromOffset(520, 386)
espPage.BackgroundTransparency = 1
espPage.Visible = false
espPage.Parent = main

local espToggles = {
    { key = "Enabled", text = "ESP" },
    { key = "Boxes", text = "BOX" },
    { key = "Skeleton", text = "XƯƠNG" },
    { key = "Names", text = "TÊN" },
    { key = "Distance", text = "KHOẢNG CÁCH" },
    { key = "Health", text = "MÁU" },
    { key = "Tracers", text = "TRACER" },
    { key = "TeamCheck", text = "TEAM CHECK" },
    { key = "OcclusionCheck", text = "CHECK VẬT CẢN" },
}
local espButtons = {}

local function refreshESPButtons()
    for _, item in ipairs(espToggles) do
        local on = ESP[item.key]
        local btn = espButtons[item.key]
        btn.Text = item.text .. (on and ": ON" or ": OFF")
        btn.BackgroundColor3 = on and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end
end

for i, item in ipairs(espToggles) do
    local col = (i - 1) % 2
    local row = math.floor((i - 1) / 2)
    local btn = makeButton(espPage, "ESP_" .. item.key, item.text,
        UDim2.fromOffset(12 + col * 252, 10 + row * 46),
        UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)
    espButtons[item.key] = btn

    btn.Activated:Connect(function()
        if item.key == "Enabled" then
            setESPEnabled(not ESP.Enabled)
        else
            ESP[item.key] = not ESP[item.key]
        end
        refreshESPButtons()
    end)
end

if espButtons.OcclusionCheck then
    espButtons.OcclusionCheck.Size = UDim2.fromOffset(496, 40)
end

local espHint = makeLabel(espPage, "Hint", "G: bật/tắt ESP   |   CHECK VẬT CẢN: xanh = nhìn thấy, đỏ = bị che",
    UDim2.fromOffset(12, 242), UDim2.fromOffset(496, 20), 9)
espHint.Font = Enum.Font.Gotham
espHint.TextColor3 = COLOR_HINT
espHint.TextXAlignment = Enum.TextXAlignment.Center

if not ESP.Available then
    espHint.Text = "Executor không hỗ trợ Drawing API, ESP không khả dụng"
end

ESP.Page = espPage
ESP.setEnabled = setESPEnabled
ESP.refreshButtons = refreshESPButtons
refreshESPButtons()
end)()

-- =====================================================================
-- AIM ASSIST (Player + NPC) - phần viết lại
-- Gồm: chọn đối tượng, FOV, độ mượt, dự đoán, vùng chết, kiểm tra vật cản,
-- ưu tiên mục tiêu, bỏ qua đồng đội, vòng FOV và phím bật/tắt riêng.
-- =====================================================================

local Aim

;(function()

    local AIM_MODES = { "BOTH", "PLAYERS", "NPCS" }
    local AIM_MODE_TEXT = {
        BOTH = "PLAYER + NPC",
        PLAYERS = "CHỈ PLAYER",
        NPCS = "CHỈ NPC",
    }

    local AIM_PARTS = { "HEAD", "TORSO", "AUTO" }
    local AIM_PART_TEXT = {
        HEAD = "ĐẦU",
        TORSO = "THÂN",
        AUTO = "TỰ ĐỘNG",
    }

    local AIM_PRIORITIES = { "FOV", "DISTANCE", "HEALTH" }
    local AIM_PRIORITY_TEXT = {
        FOV = "GẦN TÂM",
        DISTANCE = "GẦN NHẤT",
        HEALTH = "MÁU THẤP NHẤT",
    }

    local AIM_ACTIVATIONS = { "HOLD", "ALWAYS" }
    local AIM_ACTIVATION_TEXT = {
        HOLD = "GIỮ CHUỘT PHẢI",
        ALWAYS = "LUÔN BẬT",
    }

    Aim = {
        Enabled = false,
        Mode = "BOTH",            -- BOTH | PLAYERS | NPCS
        FOV = 120,                -- bán kính vòng ngắm (pixel)
        Smoothness = 8,           -- 1 = bám ngay, 30 = rất mượt
        MaxDistance = 500,        -- studs
        MinDistance = 0,          -- bỏ qua mục tiêu quá gần
        Prediction = 0,           -- giây dự đoán trước theo vận tốc
        Deadzone = 4,             -- pixel quanh tâm thì ngừng xoay
        TargetPart = "HEAD",      -- HEAD | TORSO | AUTO
        Priority = "FOV",         -- FOV | DISTANCE | HEALTH
        VisibilityCheck = true,
        TeamCheck = true,
        ShowCircle = true,
        ActivateMode = "HOLD",    -- HOLD | ALWAYS
        ToggleKey = Enum.KeyCode.H,
        Capturing = false,
        Holding = false,
        Locked = false,
        CurrentModel = nil,
        CurrentDistance = 0,
        TargetName = "",
        TargetKind = "",
        NPCs = {},
        Circle = nil,
    }

    local AIM_STICKINESS = 0.8   -- mục tiêu mới phải tốt hơn 20% mới đổi
    local AIM_SWITCH_RATIO = AIM_STICKINESS

    local aimStatus
    local aimNumbers = {}

    local function setAimStatus(message)
        if aimStatus then
            aimStatus.Text = message
        end
    end

    local function cycleValue(list, current)
        for index = 1, #list do
            if list[index] == current then
                return list[index % #list + 1]
            end
        end
        return list[1]
    end

    local function formatAimNumber(spec, value)
        if spec.decimals then
            return string.format("%.2f", value)
        end
        return tostring(math.floor(value + 0.5))
    end

    local espAimNote = makeLabel(ESP.Page, "AimMovedNote",
        "Aim Assist đã chuyển sang mục AIM trong nhóm GAME.",
        UDim2.fromOffset(12, 268), UDim2.fromOffset(496, 20), 10)
    espAimNote.Font = Enum.Font.Gotham
    espAimNote.TextColor3 = COLOR_HINT
    espAimNote.TextXAlignment = Enum.TextXAlignment.Center

    local aimPage = Instance.new("Frame")
    aimPage.Name = "AimPage"
    aimPage.Position = UDim2.fromOffset(0, 120)
    aimPage.Size = UDim2.fromOffset(520, 386)
    aimPage.BackgroundTransparency = 1
    aimPage.Visible = false
    aimPage.Parent = main

    local aimScroll = Instance.new("ScrollingFrame")
    aimScroll.Name = "AimScroll"
    aimScroll.Position = UDim2.fromOffset(8, 6)
    aimScroll.Size = UDim2.fromOffset(504, 336)
    aimScroll.BackgroundColor3 = COLOR_LIST
    aimScroll.BorderSizePixel = 0
    aimScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    aimScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    aimScroll.ScrollBarThickness = 4
    aimScroll.ScrollBarImageColor3 = COLOR_HINT
    aimScroll.ScrollingDirection = Enum.ScrollingDirection.Y
    aimScroll.Parent = aimPage
    makeCorner(aimScroll, UDim.new(0, 8))

    local aimLayout = Instance.new("UIListLayout")
    aimLayout.SortOrder = Enum.SortOrder.LayoutOrder
    aimLayout.Padding = UDim.new(0, 5)
    aimLayout.Parent = aimScroll

    local aimPadding = Instance.new("UIPadding")
    aimPadding.PaddingTop = UDim.new(0, 6)
    aimPadding.PaddingLeft = UDim.new(0, 6)
    aimPadding.PaddingRight = UDim.new(0, 6)
    aimPadding.PaddingBottom = UDim.new(0, 6)
    aimPadding.Parent = aimScroll

    local aimRowOrder = 0

    local function addAimRow(name, height)
        aimRowOrder += 1

        local row = Instance.new("Frame")
        row.Name = name
        row.Size = UDim2.new(1, 0, 0, height)
        row.BackgroundColor3 = COLOR_ROW
        row.BorderSizePixel = 0
        row.LayoutOrder = aimRowOrder
        row.Parent = aimScroll
        makeCorner(row, UDim.new(0, 6))

        return row
    end

    local function addAimButton(name, text, color, height, textSize)
        local row = addAimRow(name, height)
        return makeButton(row, name .. "Button", text,
            UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0), color, textSize or 12)
    end

    local function addAimNumber(name, labelText, key, minValue, maxValue, decimals)
        local row = addAimRow(name, 34)

        local label = Instance.new("TextLabel")
        label.Name = "Label"
        label.Position = UDim2.fromOffset(10, 0)
        label.Size = UDim2.new(0, 178, 1, 0)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.GothamBold
        label.Text = labelText
        label.TextColor3 = COLOR_TEXT
        label.TextSize = 11
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextTruncate = Enum.TextTruncate.AtEnd
        label.Parent = row

        local box = Instance.new("TextBox")
        box.Name = "Input"
        box.Position = UDim2.fromOffset(192, 4)
        box.Size = UDim2.new(1, -202, 1, -8)
        box.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
        box.BorderSizePixel = 0
        box.Font = Enum.Font.GothamBold
        box.TextColor3 = Color3.fromRGB(25, 30, 35)
        box.TextSize = 12
        box.ClearTextOnFocus = false
        box.PlaceholderText = string.format("%s - %s", tostring(minValue), tostring(maxValue))
        box.Parent = row
        makeCorner(box, UDim.new(0, 6))

        local spec = {
            box = box,
            key = key,
            min = minValue,
            max = maxValue,
            decimals = decimals,
            label = labelText,
        }
        spec.box.Text = formatAimNumber(spec, Aim[key])
        table.insert(aimNumbers, spec)

        return box
    end

    local aimToggleBtn = addAimButton("AimToggle", "AIM ASSIST: OFF", COLOR_NOCLIP_OFF, 42, 14)
    local aimModeBtn = addAimButton("AimMode", "", COLOR_MINUS, 34, 12)
    local aimActivationBtn = addAimButton("AimActivation", "", COLOR_MINUS, 34, 12)
    local aimKeyBtn = addAimButton("AimKeybind", "", COLOR_TAB_OFF, 30, 11)
    local aimPartBtn = addAimButton("AimPart", "", COLOR_MINUS, 34, 12)
    local aimPriorityBtn = addAimButton("AimPriority", "", COLOR_MINUS, 34, 12)
    local aimVisibilityBtn = addAimButton("AimVisibility", "", COLOR_FLY_ON, 34, 12)
    local aimTeamBtn = addAimButton("AimTeam", "", COLOR_FLY_ON, 34, 12)
    local aimCircleBtn = addAimButton("AimCircle", "", COLOR_FLY_ON, 34, 12)

    addAimNumber("AimFOV", "FOV (bán kính, px)", "FOV", 20, 800, false)
    addAimNumber("AimSmooth", "Độ mượt (1 - 30)", "Smoothness", 1, 30, false)
    addAimNumber("AimDistance", "Khoảng cách tối đa", "MaxDistance", 10, 5000, false)
    addAimNumber("AimMinDistance", "Khoảng cách tối thiểu", "MinDistance", 0, 500, false)
    addAimNumber("AimPrediction", "Dự đoán trước (giây)", "Prediction", 0, 1, true)
    addAimNumber("AimDeadzone", "Vùng chết (px)", "Deadzone", 0, 100, false)

    aimStatus = makeLabel(aimPage, "AimStatus",
        "Aim Assist sẵn sàng. Giữ chuột phải để ngắm.",
        UDim2.fromOffset(10, 348), UDim2.fromOffset(500, 32), 10)
    aimStatus.Font = Enum.Font.Gotham
    aimStatus.TextColor3 = COLOR_HINT
    aimStatus.TextXAlignment = Enum.TextXAlignment.Center
    aimStatus.TextWrapped = true

    local function applyAimNumber(spec)
        local value = tonumber(spec.box.Text)
        if not value then
            spec.box.Text = formatAimNumber(spec, Aim[spec.key])
            setAimStatus("Giá trị không hợp lệ cho " .. spec.label .. ".")
            return false
        end

        value = math.clamp(value, spec.min, spec.max)
        if not spec.decimals then
            value = math.floor(value + 0.5)
        end

        Aim[spec.key] = value
        spec.box.Text = formatAimNumber(spec, value)

        if spec.key == "FOV" and Aim.Circle then
            Aim.Circle.Radius = Aim.FOV
        end

        return true
    end

    for _, spec in ipairs(aimNumbers) do
        spec.box.FocusLost:Connect(function()
            if applyAimNumber(spec) then
                setAimStatus(spec.label .. ": " .. formatAimNumber(spec, Aim[spec.key]))
            end
        end)
    end

    pcall(function()
        if type(Drawing) == "table" and type(Drawing.new) == "function" then
            local circle = Drawing.new("Circle")
            circle.NumSides = 64
            circle.Thickness = 1.5
            circle.Filled = false
            circle.Color = Color3.fromRGB(255, 90, 90)
            circle.Transparency = 0.85
            circle.Visible = false
            Aim.Circle = circle
        end
    end)

    local aimPool = {}
    local aimRayParams = RaycastParams.new()
    aimRayParams.FilterType = Enum.RaycastFilterType.Exclude
    aimRayParams.IgnoreWater = true

    local aimRayFilter = {}

    local function isInsidePlayerCharacter(model, playerCharacters)
        local parent = model.Parent
        while parent and parent ~= workspace do
            if playerCharacters[parent] then
                return true
            end
            parent = parent.Parent
        end
        return false
    end

    local function rebuildAimTargets()
        local playerCharacters = {}
        for _, otherPlayer in ipairs(Players:GetPlayers()) do
            local character = otherPlayer.Character
            if character then
                playerCharacters[character] = true
            end
        end

        local found = {}
        local ok = pcall(function()
            for _, instance in ipairs(workspace:GetDescendants()) do
                if instance:IsA("Model") and not playerCharacters[instance] then
                    local humanoid = instance:FindFirstChildOfClass("Humanoid")
                    if humanoid and humanoid.Health > 0
                        and not isInsidePlayerCharacter(instance, playerCharacters) then
                        found[#found + 1] = instance
                    end
                end
            end
        end)

        if ok then
            Aim.NPCs = found
        end
    end

    local AIM_HEAD_PARTS = { "Head", "HumanoidRootPart" }
    local AIM_TORSO_PARTS = { "UpperTorso", "Torso", "HumanoidRootPart" }
    local AIM_AUTO_PARTS = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }

    local function getAimPartList()
        if Aim.TargetPart == "TORSO" then
            return AIM_TORSO_PARTS
        end
        if Aim.TargetPart == "AUTO" then
            return AIM_AUTO_PARTS
        end
        return AIM_HEAD_PARTS
    end

    local function chooseAimPart(model, camera, center)
        local partNames = getAimPartList()
        local bestPart = nil
        local bestOffset = nil

        for index = 1, #partNames do
            local part = model:FindFirstChild(partNames[index])
            if part and part:IsA("BasePart") then
                local viewportPoint = camera:WorldToViewportPoint(part.Position)
                if viewportPoint.Z > 0 then
                    local screenPosition = Vector2.new(viewportPoint.X, viewportPoint.Y)
                    local offset = (screenPosition - center).Magnitude
                    if offset <= Aim.FOV and (bestOffset == nil or offset < bestOffset) then
                        bestPart = part
                        bestOffset = offset
                    end
                end

                -- Chế độ cố định: chỉ dùng phần đầu tiên tồn tại trên model.
                if Aim.TargetPart ~= "AUTO" then
                    break
                end
            end
        end

        return bestPart, bestOffset
    end

    local function isAimPathClear(camera, model, position)
        if not Aim.VisibilityCheck then
            return true
        end

        table.clear(aimRayFilter)
        local localCharacter = player.Character
        if localCharacter then
            aimRayFilter[1] = localCharacter
        end
        aimRayParams.FilterDescendantsInstances = aimRayFilter

        local origin = camera.CFrame.Position
        local hit = workspace:Raycast(origin, position - origin, aimRayParams)
        if not hit then
            return true
        end

        return hit.Instance ~= nil and hit.Instance:IsDescendantOf(model)
    end

    local function collectAimCandidates(camera, origin, center)
        local count = 0
        local biasScore = nil

        local function consider(model)
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            if not humanoid or humanoid.Health <= 0 then
                return
            end

            local rootPart = model:FindFirstChild("HumanoidRootPart")
            if not rootPart then
                return
            end

            local otherPlayer = Players:GetPlayerFromCharacter(model)
            if Aim.TeamCheck and otherPlayer and player.Team
                and otherPlayer.Team == player.Team then
                return
            end

            local distance = (rootPart.Position - origin).Magnitude
            if distance < Aim.MinDistance or distance > Aim.MaxDistance then
                return
            end

            local part, screenDistance = chooseAimPart(model, camera, center)
            if not part then
                return
            end

            local score
            if Aim.Priority == "DISTANCE" then
                score = distance
            elseif Aim.Priority == "HEALTH" then
                score = math.max(humanoid.Health, 0)
            else
                score = screenDistance
            end

            count += 1
            local entry = aimPool[count]
            if not entry then
                entry = {}
                aimPool[count] = entry
            end

            entry.model = model
            entry.humanoid = humanoid
            entry.part = part
            entry.distance = distance
            entry.score = score
            entry.isPlayer = otherPlayer ~= nil

            if model == Aim.CurrentModel then
                biasScore = score
            end
        end

        if Aim.Mode ~= "NPCS" then
            for _, otherPlayer in ipairs(Players:GetPlayers()) do
                if otherPlayer ~= player then
                    local character = otherPlayer.Character
                    if character and character.Parent then
                        consider(character)
                    end
                end
            end
        end

        if Aim.Mode ~= "PLAYERS" then
            local npcs = Aim.NPCs
            for index = 1, #npcs do
                local model = npcs[index]
                if model.Parent then
                    consider(model)
                end
            end
        end

        for index = count + 1, #aimPool do
            aimPool[index] = nil
        end

        if count > 1 then
            table.sort(aimPool, function(a, b)
                return a.score < b.score
            end)
        end

        return count, biasScore
    end

    local function pickAimTarget(count, biasScore, camera)
        if biasScore then
            for index = 1, count do
                local entry = aimPool[index]
                local isCurrent = entry.model == Aim.CurrentModel
                if isCurrent or entry.score < biasScore * AIM_SWITCH_RATIO then
                    if isAimPathClear(camera, entry.model, entry.part.Position) then
                        return entry
                    end
                end
            end
        end

        for index = 1, count do
            local entry = aimPool[index]
            if isAimPathClear(camera, entry.model, entry.part.Position) then
                return entry
            end
        end

        return nil
    end

    local function aimAtTarget(camera, entry, dt)
        local targetPosition = entry.part.Position
        if Aim.Prediction > 0 then
            targetPosition += entry.part.AssemblyLinearVelocity * Aim.Prediction
        end

        local cameraPosition = camera.CFrame.Position
        if (targetPosition - cameraPosition).Magnitude < 0.05 then
            return
        end

        local center = camera.ViewportSize / 2
        local viewportPoint = camera:WorldToViewportPoint(targetPosition)
        if viewportPoint.Z <= 0 then
            return
        end

        local offset = (Vector2.new(viewportPoint.X, viewportPoint.Y) - center).Magnitude
        if offset <= Aim.Deadzone then
            return
        end

        local desired = CFrame.lookAt(cameraPosition, targetPosition)
        local smoothness = Aim.Smoothness
        local alpha
        if smoothness <= 1 then
            alpha = 1
        else
            -- Tương đương alpha = 1 / smoothness ở 60 FPS nhưng không phụ thuộc FPS.
            local rate = -60 * math.log(1 - 1 / smoothness)
            alpha = 1 - math.exp(-dt * rate)
        end
        alpha = math.clamp(alpha, 0, 1)

        camera.CFrame = camera.CFrame:Lerp(desired, alpha)
    end

    local function updateAimCircle()
        local circle = Aim.Circle
        if not circle then
            return
        end

        local camera = workspace.CurrentCamera
        if not camera or not Aim.Enabled or not Aim.ShowCircle then
            circle.Visible = false
            return
        end

        circle.Position = camera.ViewportSize / 2
        circle.Radius = Aim.FOV
        circle.Color = Aim.Locked and Color3.fromRGB(90, 235, 150) or Color3.fromRGB(255, 90, 90)
        circle.Visible = true
    end

    local function updateAimAssist(dt)
        local camera = workspace.CurrentCamera
        if not camera or not Aim.Enabled then
            return
        end

        if Aim.ActivateMode ~= "ALWAYS" and not Aim.Holding then
            Aim.Locked = false
            Aim.CurrentModel = nil
            return
        end

        -- Freecam đang điều khiển camera: không giành quyền xoay.
        if camera.CameraType == Enum.CameraType.Scriptable then
            Aim.Locked = false
            return
        end

        local localCharacter = player.Character
        local localRoot = localCharacter and localCharacter:FindFirstChild("HumanoidRootPart")
        local origin = localRoot and localRoot.Position or camera.CFrame.Position
        local center = camera.ViewportSize / 2

        local count, biasScore = collectAimCandidates(camera, origin, center)

        local chosen = nil
        if count > 0 then
            chosen = pickAimTarget(count, biasScore, camera)
        end

        if not chosen then
            Aim.CurrentModel = nil
            Aim.TargetName = ""
            Aim.CurrentDistance = 0
            Aim.Locked = false
            return
        end

        Aim.CurrentModel = chosen.model
        Aim.TargetName = chosen.model.Name
        Aim.TargetKind = chosen.isPlayer and "PLAYER" or "NPC"
        Aim.CurrentDistance = chosen.distance
        Aim.Locked = true

        aimAtTarget(camera, chosen, dt)
    end

    local AIM_RENDER_NAME = "VHT_AimAssist"
    local aimBound = false
    local aimStatusClock = 0

    local function onAimRender(dt)
        updateAimCircle()
        updateAimAssist(dt)

        aimStatusClock += dt
        if aimStatusClock < 0.25 then
            return
        end
        aimStatusClock = 0

        if Aim.Locked then
            setAimStatus(string.format("Đang ngắm: %s (%s) | %.0f studs",
                Aim.TargetName, Aim.TargetKind, Aim.CurrentDistance))
        elseif aimStatus and string.find(aimStatus.Text, "Đang ngắm", 1, true) then
            setAimStatus("Giữ chuột phải để hỗ trợ ngắm.")
        end
    end

    local function startAimLoop()
        if aimBound then
            return
        end
        RunService:BindToRenderStep(AIM_RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, onAimRender)
        aimBound = true
    end

    local function stopAimLoop()
        if aimBound then
            pcall(function()
                RunService:UnbindFromRenderStep(AIM_RENDER_NAME)
            end)
            aimBound = false
        end

        Aim.Locked = false
        Aim.CurrentModel = nil
        Aim.TargetName = ""
        Aim.TargetKind = ""
        if Aim.Circle then
            Aim.Circle.Visible = false
        end
    end

    local function refreshAimButtons()
        aimToggleBtn.Text = "AIM ASSIST: " .. (Aim.Enabled and "ON" or "OFF")
        aimToggleBtn.BackgroundColor3 = Aim.Enabled and COLOR_FLY_ON or COLOR_NOCLIP_OFF

        aimModeBtn.Text = "ĐỐI TƯỢNG: " .. AIM_MODE_TEXT[Aim.Mode]
        aimActivationBtn.Text = "KÍCH HOẠT: " .. AIM_ACTIVATION_TEXT[Aim.ActivateMode]
        aimKeyBtn.Text = "PHÍM BẬT/TẮT: " .. keyLabel(Aim.ToggleKey)
            .. (Aim.Capturing and " (nhấn phím...)" or "")
        aimKeyBtn.BackgroundColor3 = Aim.Capturing and COLOR_CLOSE or COLOR_TAB_OFF
        aimPartBtn.Text = "ĐIỂM NGẮM: " .. AIM_PART_TEXT[Aim.TargetPart]
        aimPriorityBtn.Text = "ƯU TIÊN: " .. AIM_PRIORITY_TEXT[Aim.Priority]

        aimVisibilityBtn.Text = "KIỂM TRA VẬT CẢN: " .. (Aim.VisibilityCheck and "ON" or "OFF")
        aimVisibilityBtn.BackgroundColor3 = Aim.VisibilityCheck and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        aimTeamBtn.Text = "BỎ QUA ĐỒNG ĐỘI: " .. (Aim.TeamCheck and "ON" or "OFF")
        aimTeamBtn.BackgroundColor3 = Aim.TeamCheck and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        aimCircleBtn.Text = "VÒNG FOV: " .. (Aim.ShowCircle and "ON" or "OFF")
        aimCircleBtn.BackgroundColor3 = Aim.ShowCircle and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end

    local function setAimEnabled(enabled)
        Aim.Enabled = enabled == true

        if Aim.Enabled then
            rebuildAimTargets()
            startAimLoop()
            local modeText = Aim.ActivateMode == "HOLD"
                and "Giữ chuột phải để ngắm."
                or "Đang tự động ngắm mục tiêu."
            local npcText = Aim.Mode == "PLAYERS" and "" or string.format("%d NPC | ", #Aim.NPCs)
            setAimStatus("Aim Assist ON. " .. npcText .. modeText)
        else
            stopAimLoop()
            Aim.Holding = false
            setAimStatus("Aim Assist OFF.")
        end

        refreshAimButtons()
    end

    aimToggleBtn.Activated:Connect(function()
        setAimEnabled(not Aim.Enabled)
    end)

    aimModeBtn.Activated:Connect(function()
        Aim.Mode = cycleValue(AIM_MODES, Aim.Mode)
        refreshAimButtons()
        setAimStatus("Đối tượng ngắm: " .. AIM_MODE_TEXT[Aim.Mode])
    end)

    aimActivationBtn.Activated:Connect(function()
        Aim.ActivateMode = cycleValue(AIM_ACTIVATIONS, Aim.ActivateMode)
        Aim.Holding = false
        refreshAimButtons()
        setAimStatus(Aim.ActivateMode == "HOLD"
            and "Kích hoạt: giữ chuột phải."
            or "Kích hoạt: luôn bật khi Aim Assist ON.")
    end)

    aimPartBtn.Activated:Connect(function()
        Aim.TargetPart = cycleValue(AIM_PARTS, Aim.TargetPart)
        refreshAimButtons()
        setAimStatus("Điểm ngắm: " .. AIM_PART_TEXT[Aim.TargetPart])
    end)

    aimPriorityBtn.Activated:Connect(function()
        Aim.Priority = cycleValue(AIM_PRIORITIES, Aim.Priority)
        refreshAimButtons()
        setAimStatus("Ưu tiên mục tiêu: " .. AIM_PRIORITY_TEXT[Aim.Priority])
    end)

    aimVisibilityBtn.Activated:Connect(function()
        Aim.VisibilityCheck = not Aim.VisibilityCheck
        refreshAimButtons()
        setAimStatus("Kiểm tra vật cản: " .. (Aim.VisibilityCheck and "ON" or "OFF"))
    end)

    aimTeamBtn.Activated:Connect(function()
        Aim.TeamCheck = not Aim.TeamCheck
        refreshAimButtons()
        setAimStatus("Bỏ qua đồng đội: " .. (Aim.TeamCheck and "ON" or "OFF"))
    end)

    aimCircleBtn.Activated:Connect(function()
        Aim.ShowCircle = not Aim.ShowCircle
        refreshAimButtons()
        setAimStatus("Vòng FOV: " .. (Aim.ShowCircle and "ON" or "OFF"))
    end)

    aimKeyBtn.Activated:Connect(function()
        Aim.Capturing = true
        refreshAimButtons()
        setAimStatus("Nhấn một phím để bật/tắt Aim Assist. ESC để hủy.")
    end)

    trackConnection(UserInputService.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton2 then
            if not UserInputService:GetFocusedTextBox() then
                Aim.Holding = true
            end
        end
    end))

    trackConnection(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton2 then
            Aim.Holding = false
        end
    end))

    function Aim.applyConfig(data)
        if type(data) ~= "table" then
            return
        end

        if type(data.aimMode) == "string" and AIM_MODE_TEXT[data.aimMode] then
            Aim.Mode = data.aimMode
        end

        if type(data.aimTargetPart) == "string" then
            -- Tương thích cấu hình cũ ("Head" / "Torso").
            local legacyPart = string.upper(data.aimTargetPart)
            if AIM_PART_TEXT[legacyPart] then
                Aim.TargetPart = legacyPart
            end
        end

        if type(data.aimPriority) == "string" and AIM_PRIORITY_TEXT[data.aimPriority] then
            Aim.Priority = data.aimPriority
        end

        if type(data.aimActivateMode) == "string" and AIM_ACTIVATION_TEXT[data.aimActivateMode] then
            Aim.ActivateMode = data.aimActivateMode
        end

        if type(data.aimToggleKey) == "string" and Enum.KeyCode[data.aimToggleKey] then
            Aim.ToggleKey = Enum.KeyCode[data.aimToggleKey]
        end

        if type(data.aimVisibilityCheck) == "boolean" then
            Aim.VisibilityCheck = data.aimVisibilityCheck
        end
        if type(data.aimTeamCheck) == "boolean" then
            Aim.TeamCheck = data.aimTeamCheck
        end
        if type(data.aimShowCircle) == "boolean" then
            Aim.ShowCircle = data.aimShowCircle
        end

        local function clampInteger(value, minValue, maxValue, fallback)
            local number = tonumber(value)
            if not number then
                return fallback
            end
            return math.floor(math.clamp(number, minValue, maxValue) + 0.5)
        end

        Aim.FOV = clampInteger(data.aimFOV, 20, 800, Aim.FOV)
        Aim.Smoothness = clampInteger(data.aimSmoothness, 1, 30, Aim.Smoothness)
        Aim.MaxDistance = clampInteger(data.aimMaxDistance, 10, 5000, Aim.MaxDistance)
        Aim.MinDistance = clampInteger(data.aimMinDistance, 0, 500, Aim.MinDistance)
        Aim.Deadzone = clampInteger(data.aimDeadzone, 0, 100, Aim.Deadzone)

        if type(data.aimPrediction) == "number" then
            Aim.Prediction = math.clamp(data.aimPrediction, 0, 1)
        end

        for _, spec in ipairs(aimNumbers) do
            spec.box.Text = formatAimNumber(spec, Aim[spec.key])
        end

        refreshAimButtons()

        if type(data.aimEnabled) == "boolean" then
            setAimEnabled(data.aimEnabled)
        end
    end

    function Aim.destroy()
        setAimEnabled(false)
        if Aim.Circle then
            pcall(function()
                Aim.Circle:Remove()
            end)
            Aim.Circle = nil
        end
    end

    Aim.setEnabled = setAimEnabled
    Aim.refreshButtons = refreshAimButtons
    Aim.setStatus = setAimStatus
    Aim.Page = aimPage

    refreshAimButtons()

    task.spawn(function()
        while gui.Parent do
            if Aim.Enabled then
                pcall(rebuildAimTargets)
            end
            task.wait(1)
        end
    end)

end)()

local teleportPage = Instance.new("Frame")
teleportPage.Name = "TeleportPage"
teleportPage.Position = UDim2.fromOffset(0, 120)
teleportPage.Size = UDim2.fromOffset(520, 386)
teleportPage.BackgroundTransparency = 1
teleportPage.Visible = false
teleportPage.Parent = main

local teleportTitle = makeLabel(teleportPage, "TeleportTitle", "DỊCH CHUYỂN & FREE CAM",
    UDim2.fromOffset(12, 8), UDim2.fromOffset(496, 20), 12)
teleportTitle.TextColor3 = COLOR_HINT

local pointNameBox = Instance.new("TextBox")
pointNameBox.Name = "PointName"
pointNameBox.Position = UDim2.fromOffset(12, 36)
pointNameBox.Size = UDim2.fromOffset(330, 34)
pointNameBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
pointNameBox.BorderSizePixel = 0
pointNameBox.Font = Enum.Font.Gotham
pointNameBox.Text = ""
pointNameBox.PlaceholderText = "Tên điểm dịch chuyển..."
pointNameBox.ClearTextOnFocus = false
pointNameBox.TextColor3 = Color3.fromRGB(25, 30, 35)
pointNameBox.TextSize = 13
pointNameBox.Parent = teleportPage
makeCorner(pointNameBox, UDim.new(0, 7))

local savePointBtn = makeButton(teleportPage, "SavePoint", "LƯU VỊ TRÍ",
    UDim2.fromOffset(352, 36), UDim2.fromOffset(156, 34), COLOR_PLUS, 12)

local FC = {}

FC.toggleBtn = makeButton(teleportPage, "FreecamToggle", "FREE CAM: OFF",
    UDim2.fromOffset(12, 76), UDim2.fromOffset(244, 34), COLOR_NOCLIP_OFF, 12)
FC.speedBox = Instance.new("TextBox")
FC.speedBox.Name = "FreecamSpeedBox"
FC.speedBox.Position = UDim2.fromOffset(264, 76)
FC.speedBox.Size = UDim2.fromOffset(244, 34)
FC.speedBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
FC.speedBox.BorderSizePixel = 0
FC.speedBox.Font = Enum.Font.GothamBold
FC.speedBox.Text = "64"
FC.speedBox.PlaceholderText = "Tốc độ free cam"
FC.speedBox.ClearTextOnFocus = false
FC.speedBox.TextColor3 = Color3.fromRGB(25, 30, 35)
FC.speedBox.TextSize = 13
FC.speedBox.Parent = teleportPage
makeCorner(FC.speedBox, UDim.new(0, 7))

FC.keybindBtn = makeButton(teleportPage, "FreecamKeybind", "PHÍM FREE CAM: P",
    UDim2.fromOffset(12, 114), UDim2.fromOffset(196, 26), COLOR_TAB_OFF, 10)

local teleportStatus = makeLabel(teleportPage, "TeleportStatus", "WASD di chuyển | E lên | Q xuống | Chuột xoay",
    UDim2.fromOffset(216, 114), UDim2.fromOffset(292, 26), 9)
teleportStatus.Font = Enum.Font.Gotham
teleportStatus.TextColor3 = COLOR_HINT
teleportStatus.TextWrapped = true

local pointList = Instance.new("ScrollingFrame")
pointList.Name = "PointList"
pointList.Position = UDim2.fromOffset(12, 148)
pointList.Size = UDim2.fromOffset(496, 222)
pointList.BackgroundColor3 = COLOR_LIST
pointList.BorderSizePixel = 0
pointList.CanvasSize = UDim2.new(0, 0, 0, 0)
pointList.AutomaticCanvasSize = Enum.AutomaticSize.Y
pointList.ScrollBarThickness = 5
pointList.Parent = teleportPage
makeCorner(pointList, UDim.new(0, 8))

local pointLayout = Instance.new("UIListLayout")
pointLayout.SortOrder = Enum.SortOrder.LayoutOrder
pointLayout.Padding = UDim.new(0, 6)
pointLayout.Parent = pointList

local pointPadding = Instance.new("UIPadding")
pointPadding.PaddingTop = UDim.new(0, 6)
pointPadding.PaddingLeft = UDim.new(0, 6)
pointPadding.PaddingRight = UDim.new(0, 6)
pointPadding.PaddingBottom = UDim.new(0, 6)
pointPadding.Parent = pointList

local savedPoints = {}
local pointFile = "VHT_TeleportPoints_" .. tostring(game.PlaceId) .. ".json"
local fileRead = readfile
local fileWrite = writefile
local fileExists = isfile
local fileStorageAvailable = type(fileRead) == "function"
    and type(fileWrite) == "function"

local function setTeleportStatus(message)
    teleportStatus.Text = message
end

local function persistPoints()
    if not fileStorageAvailable then
        setTeleportStatus("Executor không hỗ trợ lưu file; điểm chỉ giữ đến khi thoát script.")
        return false
    end

    local ok, err = pcall(function()
        fileWrite(pointFile, HttpService:JSONEncode(savedPoints))
    end)
    if not ok then
        setTeleportStatus("Không thể ghi file: " .. tostring(err))
        return false
    end
    return true
end

local function loadPoints()
    if not fileStorageAvailable then
        setTeleportStatus("Không có API file; điểm sẽ không được lưu sau khi thoát.")
        return
    end

    local ok, result = pcall(function()
        if type(fileExists) == "function" and not fileExists(pointFile) then
            return {}
        end
        return HttpService:JSONDecode(fileRead(pointFile))
    end)

    if ok and type(result) == "table" then
        for _, point in ipairs(result) do
            if type(point) == "table"
                and type(point.name) == "string"
                and type(point.x) == "number"
                and type(point.y) == "number"
                and type(point.z) == "number" then
                table.insert(savedPoints, {
                    name = point.name,
                    x = point.x,
                    y = point.y,
                    z = point.z,
                })
            end
        end
    elseif not ok then
        setTeleportStatus("File điểm lưu bị lỗi hoặc không đọc được: " .. tostring(result))
    end
end

local function clearPointRows()
    for _, child in ipairs(pointList:GetChildren()) do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end
end

local function renderSavedPoints()
    clearPointRows()

    for index, point in ipairs(savedPoints) do
        local row = Instance.new("Frame")
        row.Name = "PointRow_" .. tostring(index)
        row.Size = UDim2.new(1, 0, 0, 42)
        row.BackgroundColor3 = COLOR_ROW
        row.BorderSizePixel = 0
        row.LayoutOrder = index
        row.Parent = pointList
        makeCorner(row, UDim.new(0, 7))

        local info = Instance.new("TextLabel")
        info.Name = "PointInfo"
        info.Position = UDim2.fromOffset(9, 0)
        info.Size = UDim2.new(1, -174, 1, 0)
        info.BackgroundTransparency = 1
        info.Font = Enum.Font.Gotham
        info.Text = string.format("%s  |  %.1f, %.1f, %.1f", point.name, point.x, point.y, point.z)
        info.TextColor3 = COLOR_TEXT
        info.TextSize = 11
        info.TextXAlignment = Enum.TextXAlignment.Left
        info.TextTruncate = Enum.TextTruncate.AtEnd
        info.Parent = row

        local goButton = makeButton(row, "Go", "ĐẾN", UDim2.new(1, -158, 0.5, -15),
            UDim2.fromOffset(72, 30), COLOR_PLUS, 11)
        local deleteButton = makeButton(row, "Delete", "XÓA", UDim2.new(1, -80, 0.5, -15),
            UDim2.fromOffset(70, 30), COLOR_CLOSE, 11)

        goButton.Activated:Connect(function()
            local currentCharacter = player.Character
            local currentRoot = currentCharacter and currentCharacter:FindFirstChild("HumanoidRootPart")
            if not currentRoot then
                setTeleportStatus("Không tìm thấy nhân vật; hãy đợi nhân vật tải xong.")
                return
            end

            local destination = Vector3.new(point.x, point.y, point.z)
            local ok, err = pcall(function()
                currentRoot.CFrame = CFrame.new(destination + Vector3.new(0, 3, 0))
            end)
            if ok then
                setTeleportStatus("Đã dịch chuyển đến: " .. point.name)
            else
                setTeleportStatus("Teleport thất bại: " .. tostring(err))
            end
        end)

        deleteButton.Activated:Connect(function()
            for pointIndex, savedPoint in ipairs(savedPoints) do
                if savedPoint == point then
                    table.remove(savedPoints, pointIndex)
                    break
                end
            end
            persistPoints()
            renderSavedPoints()
            setTeleportStatus("Đã xóa điểm: " .. point.name)
        end)
    end

    if #savedPoints == 0 then
        setTeleportStatus("Chưa có điểm nào. Đứng tại vị trí muốn lưu rồi nhấn LƯU VỊ TRÍ.")
    elseif fileStorageAvailable then
        setTeleportStatus(string.format("Đã lưu %d điểm | Tự động lưu theo PlaceId này.", #savedPoints))
    end
end

savePointBtn.Activated:Connect(function()
    local currentCharacter = player.Character
    local currentRoot = currentCharacter and currentCharacter:FindFirstChild("HumanoidRootPart")
    if not currentRoot then
        setTeleportStatus("Không thể lưu: nhân vật chưa tải xong.")
        return
    end

    local pointName = pointNameBox.Text:gsub("^%s+", ""):gsub("%s+$", "")
    if pointName == "" then
        pointName = "Điểm " .. tostring(#savedPoints + 1)
    end

    local position = currentRoot.Position
    table.insert(savedPoints, {
        name = pointName,
        x = position.X,
        y = position.Y,
        z = position.Z,
    })

    local savedToDisk = persistPoints()
    renderSavedPoints()
    if savedToDisk then
        setTeleportStatus("Đã lưu điểm: " .. pointName)
    else
        setTeleportStatus("Đã lưu tạm điểm: " .. pointName .. " (không ghi được file).")
    end
    pointNameBox.Text = ""
end)

loadPoints()
renderSavedPoints()

local destroyScript
local MOVE = {}

;(function()
    local movePage = Instance.new("Frame")
    movePage.Name = "MovePage"
    movePage.Position = UDim2.fromOffset(0, 120)
    movePage.Size = UDim2.fromOffset(520, 386)
    movePage.BackgroundTransparency = 1
    movePage.Visible = false
    movePage.Parent = main
    MOVE.page = movePage

    local moveScroll = Instance.new("ScrollingFrame")
    moveScroll.Name = "MoveScroll"
    moveScroll.Position = UDim2.fromOffset(8, 6)
    moveScroll.Size = UDim2.fromOffset(504, 372)
    moveScroll.BackgroundColor3 = COLOR_LIST
    moveScroll.BorderSizePixel = 0
    moveScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    moveScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    moveScroll.ScrollBarThickness = 4
    moveScroll.ScrollBarImageColor3 = COLOR_HINT
    moveScroll.ScrollingDirection = Enum.ScrollingDirection.Y
    moveScroll.Parent = movePage
    makeCorner(moveScroll, UDim.new(0, 8))

    do
        local moveLayout = Instance.new("UIListLayout")
        moveLayout.SortOrder = Enum.SortOrder.LayoutOrder
        moveLayout.Padding = UDim.new(0, 6)
        moveLayout.Parent = moveScroll

        local movePadding = Instance.new("UIPadding")
        movePadding.PaddingTop = UDim.new(0, 8)
        movePadding.PaddingLeft = UDim.new(0, 8)
        movePadding.PaddingRight = UDim.new(0, 8)
        movePadding.PaddingBottom = UDim.new(0, 8)
        movePadding.Parent = moveScroll
    end

    local function makeMoveSection(name, height, order)
        local frame = Instance.new("Frame")
        frame.Name = name
        frame.Size = UDim2.new(1, 0, 0, height)
        frame.BackgroundColor3 = COLOR_ROW
        frame.BorderSizePixel = 0
        frame.LayoutOrder = order
        frame.Parent = moveScroll
        makeCorner(frame, UDim.new(0, 7))
        return frame
    end

    local speedSection = makeMoveSection("SpeedSection", 156, 1)

    makeLabel(speedSection, "SpeedTitle", "TỐC ĐỘ DI CHUYỂN (WALKSPEED)",
        UDim2.fromOffset(10, 6), UDim2.fromOffset(468, 20), 12).TextColor3 = COLOR_HINT

    local walkSpeedBox = Instance.new("TextBox")
    walkSpeedBox.Name = "WalkSpeedBox"
    walkSpeedBox.Position = UDim2.fromOffset(10, 30)
    walkSpeedBox.Size = UDim2.fromOffset(308, 34)
    walkSpeedBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
    walkSpeedBox.BorderSizePixel = 0
    walkSpeedBox.Font = Enum.Font.GothamBold
    walkSpeedBox.Text = "32"
    walkSpeedBox.PlaceholderText = "Nhập WalkSpeed (0.1 - 500)"
    walkSpeedBox.ClearTextOnFocus = false
    walkSpeedBox.TextColor3 = Color3.fromRGB(25, 30, 35)
    walkSpeedBox.TextSize = 14
    walkSpeedBox.Parent = speedSection
    makeCorner(walkSpeedBox, UDim.new(0, 7))

    local applySpeedBtn = makeButton(speedSection, "ApplyWalkSpeed", "ÁP DỤNG",
        UDim2.fromOffset(326, 30), UDim2.fromOffset(152, 34), COLOR_PLUS, 12)

    local directSpeedBtn = makeButton(speedSection, "SpeedModeDirect", "CÁCH 1: ĐẶT WALKSpeed",
        UDim2.fromOffset(10, 72), UDim2.fromOffset(230, 36), COLOR_NOCLIP_OFF, 11)
    local loopSpeedBtn = makeButton(speedSection, "SpeedModeLoop", "CÁCH 2: GIỮ WALKSpeed",
        UDim2.fromOffset(248, 72), UDim2.fromOffset(230, 36), COLOR_NOCLIP_OFF, 11)

    local speedStatus = makeLabel(speedSection, "SpeedStatus", "Nhập tốc độ rồi nhấn ÁP DỤNG.",
        UDim2.fromOffset(10, 114), UDim2.fromOffset(468, 36), 10)
    speedStatus.Font = Enum.Font.Gotham
    speedStatus.TextColor3 = COLOR_HINT
    speedStatus.TextWrapped = true

    local SPEED_MIN = 0.1
    local SPEED_MAX = 500
    local requestedWalkSpeed = 32
    local speedMode = nil
    local speedConnection = nil
    local originalWalkSpeed = nil
    local speedTargetHumanoid = nil

    local function setSpeedStatus(message)
        speedStatus.Text = message
    end

    local function updateSpeedModeButtons()
        directSpeedBtn.Text = "CÁCH 1: ĐẶT WALKSpeed" .. (speedMode == "direct" and " [ON]" or " [OFF]")
        loopSpeedBtn.Text = "CÁCH 2: GIỮ WALKSpeed" .. (speedMode == "loop" and " [ON]" or " [OFF]")
        directSpeedBtn.BackgroundColor3 = speedMode == "direct" and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        loopSpeedBtn.BackgroundColor3 = speedMode == "loop" and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end

    local function captureSpeedBaseline(hum)
        if speedTargetHumanoid ~= hum then
            speedTargetHumanoid = hum
            originalWalkSpeed = hum and hum.WalkSpeed or nil
        end
    end

    local function applyRequestedWalkSpeed()
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not hum then
            setSpeedStatus("Chưa tìm thấy Humanoid. Hãy đợi nhân vật tải xong.")
            return false
        end
        captureSpeedBaseline(hum)
        local ok, err = pcall(function()
            hum.WalkSpeed = requestedWalkSpeed
        end)
        if not ok then
            setSpeedStatus("Không thể đặt WalkSpeed: " .. tostring(err))
            return false
        end
        return true
    end

    local function stopSpeedMode(restore)
        if speedConnection then
            speedConnection:Disconnect()
            speedConnection = nil
        end

        local hum = speedTargetHumanoid
        if restore and hum and hum.Parent and originalWalkSpeed then
            pcall(function()
                hum.WalkSpeed = originalWalkSpeed
            end)
        end

        speedMode = nil
        speedTargetHumanoid = nil
        originalWalkSpeed = nil
        updateSpeedModeButtons()
    end

    local function setSpeedMode(mode)
        if speedMode == mode then
            stopSpeedMode(true)
            setSpeedStatus("Đã tắt chế độ tăng tốc và khôi phục tốc độ trước đó.")
            return
        end

        stopSpeedMode(true)
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not hum then
            setSpeedStatus("Chưa tìm thấy nhân vật. Hãy thử bật lại sau.")
            return
        end

        speedMode = mode
        captureSpeedBaseline(hum)
        if not applyRequestedWalkSpeed() then
            stopSpeedMode(false)
            return
        end

        if mode == "loop" then
            speedConnection = RunService.Heartbeat:Connect(function()
                local currentCharacter = player.Character
                local currentHumanoid = currentCharacter and currentCharacter:FindFirstChildOfClass("Humanoid")
                if currentHumanoid then
                    captureSpeedBaseline(currentHumanoid)
                    if currentHumanoid.WalkSpeed ~= requestedWalkSpeed then
                        pcall(function()
                            currentHumanoid.WalkSpeed = requestedWalkSpeed
                        end)
                    end
                end
            end)
            setSpeedStatus(string.format("Đang bật giữ tốc độ %.1f. Nếu game ghi đè WalkSpeed, script sẽ đặt lại mỗi frame.", requestedWalkSpeed))
        else
            setSpeedStatus(string.format("Đã đặt WalkSpeed = %.1f một lần. Nếu game tự ghi đè, hãy thử CÁCH 2.", requestedWalkSpeed))
        end
        updateSpeedModeButtons()
    end

    local function readRequestedWalkSpeed()
        local value = tonumber(walkSpeedBox.Text)
        if not value or value < SPEED_MIN or value > SPEED_MAX then
            setSpeedStatus("Giá trị không hợp lệ. Hãy nhập số từ 0.1 đến 500.")
            walkSpeedBox.Text = tostring(requestedWalkSpeed)
            return false
        end
        requestedWalkSpeed = value
        walkSpeedBox.Text = tostring(requestedWalkSpeed)
        if speedMode then
            local activeMode = speedMode
            setSpeedMode(activeMode)
            if speedMode ~= activeMode then
                setSpeedMode(activeMode)
            end
            setSpeedStatus(string.format("Đã cập nhật tốc độ: %.1f | Phương pháp: %s",
                requestedWalkSpeed, activeMode == "loop" and "Giữ WalkSpeed" or "Đặt một lần"))
        else
            setSpeedStatus(string.format("Đã lưu mức tốc độ %.1f. Chọn một phương pháp để bật.", requestedWalkSpeed))
        end
        return true
    end

    applySpeedBtn.Activated:Connect(readRequestedWalkSpeed)
    walkSpeedBox.FocusLost:Connect(function(enterPressed)
        if enterPressed then
            readRequestedWalkSpeed()
        end
    end)
    directSpeedBtn.Activated:Connect(function()
        setSpeedMode("direct")
    end)
    loopSpeedBtn.Activated:Connect(function()
        setSpeedMode("loop")
    end)
    updateSpeedModeButtons()

    MOVE.getRequestedWalkSpeed = function()
        return requestedWalkSpeed
    end
    MOVE.setRequestedWalkSpeed = function(value)
        requestedWalkSpeed = value
        walkSpeedBox.Text = tostring(value)
    end
    MOVE.getSpeedMode = function()
        return speedMode
    end
    MOVE.setSpeedMode = setSpeedMode
    MOVE.stopSpeedMode = stopSpeedMode
    MOVE.onSpeedCharacterAdded = function(newCharacter)
        if speedMode then
            task.defer(function()
                local newHumanoid = newCharacter:WaitForChild("Humanoid", 10)
                if newHumanoid and speedMode then
                    speedTargetHumanoid = nil
                    originalWalkSpeed = nil
                    captureSpeedBaseline(newHumanoid)
                    pcall(function()
                        newHumanoid.WalkSpeed = requestedWalkSpeed
                    end)
                end
            end)
        end
    end
end)()

-- ===== INF JUMP, BUNNY HOP, WALK ON WATER, SWIM =====
;(function()
    local moveScroll = MOVE.page:WaitForChild("MoveScroll")
    local function makeMoveSection(name, height, order)
        local frame = Instance.new("Frame")
        frame.Name = name
        frame.Size = UDim2.new(1, 0, 0, height)
        frame.BackgroundColor3 = COLOR_ROW
        frame.BorderSizePixel = 0
        frame.LayoutOrder = order
        frame.Parent = moveScroll
        makeCorner(frame, UDim.new(0, 7))
        return frame
    end

    local jumpSection = makeMoveSection("JumpBhopSection", 136, 2)

    makeLabel(jumpSection, "JumpBhopTitle", "NHẢY VÔ HẠN & BUNNY HOP",
        UDim2.fromOffset(10, 6), UDim2.fromOffset(468, 20), 12).TextColor3 = COLOR_HINT

    local infJumpBtn = makeButton(jumpSection, "InfJumpToggle", "INF JUMP: OFF",
        UDim2.fromOffset(10, 30), UDim2.fromOffset(230, 36), COLOR_NOCLIP_OFF, 12)
    local bhopBtn = makeButton(jumpSection, "BhopToggle", "BUNNY HOP: OFF",
        UDim2.fromOffset(248, 30), UDim2.fromOffset(230, 36), COLOR_NOCLIP_OFF, 12)

    makeLabel(jumpSection, "BhopSpeedLabel", "Tốc độ Bunny Hop (16 - 200):",
        UDim2.fromOffset(10, 74), UDim2.fromOffset(210, 28), 11)

    local bhopSpeedBox = Instance.new("TextBox")
    bhopSpeedBox.Name = "BhopSpeedBox"
    bhopSpeedBox.Position = UDim2.fromOffset(224, 74)
    bhopSpeedBox.Size = UDim2.fromOffset(146, 28)
    bhopSpeedBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
    bhopSpeedBox.BorderSizePixel = 0
    bhopSpeedBox.Font = Enum.Font.GothamBold
    bhopSpeedBox.Text = "36"
    bhopSpeedBox.PlaceholderText = "16 - 200"
    bhopSpeedBox.ClearTextOnFocus = false
    bhopSpeedBox.TextColor3 = Color3.fromRGB(25, 30, 35)
    bhopSpeedBox.TextSize = 13
    bhopSpeedBox.Parent = jumpSection
    makeCorner(bhopSpeedBox, UDim.new(0, 6))

    local bhopApplyBtn = makeButton(jumpSection, "BhopApply", "ÁP DỤNG",
        UDim2.fromOffset(378, 74), UDim2.fromOffset(100, 28), COLOR_PLUS, 11)

    local jumpStatus = makeLabel(jumpSection, "JumpBhopStatus",
        "Inf Jump: nhảy trên không. Bunny Hop: giữ Space để tự nhảy và tăng đà.",
        UDim2.fromOffset(10, 106), UDim2.fromOffset(468, 24), 10)
    jumpStatus.Font = Enum.Font.Gotham
    jumpStatus.TextColor3 = COLOR_HINT
    jumpStatus.TextWrapped = true

    local waterSection = makeMoveSection("WaterSection", 136, 3)

    makeLabel(waterSection, "WaterTitle", "NƯỚC: ĐI TRÊN MẶT NƯỚC & BƠI TỰ DO",
        UDim2.fromOffset(10, 6), UDim2.fromOffset(468, 20), 12).TextColor3 = COLOR_HINT

    local waterWalkBtn = makeButton(waterSection, "WaterWalkToggle", "WALK ON WATER: OFF",
        UDim2.fromOffset(10, 30), UDim2.fromOffset(230, 36), COLOR_NOCLIP_OFF, 12)
    local swimBtn = makeButton(waterSection, "SwimToggle", "SWIM: OFF",
        UDim2.fromOffset(248, 30), UDim2.fromOffset(230, 36), COLOR_NOCLIP_OFF, 12)

    makeLabel(waterSection, "SwimSpeedLabel", "Tốc độ Swim (10 - 200):",
        UDim2.fromOffset(10, 74), UDim2.fromOffset(210, 28), 11)

    local swimSpeedBox = Instance.new("TextBox")
    swimSpeedBox.Name = "SwimSpeedBox"
    swimSpeedBox.Position = UDim2.fromOffset(224, 74)
    swimSpeedBox.Size = UDim2.fromOffset(146, 28)
    swimSpeedBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
    swimSpeedBox.BorderSizePixel = 0
    swimSpeedBox.Font = Enum.Font.GothamBold
    swimSpeedBox.Text = "32"
    swimSpeedBox.PlaceholderText = "10 - 200"
    swimSpeedBox.ClearTextOnFocus = false
    swimSpeedBox.TextColor3 = Color3.fromRGB(25, 30, 35)
    swimSpeedBox.TextSize = 13
    swimSpeedBox.Parent = waterSection
    makeCorner(swimSpeedBox, UDim.new(0, 6))

    local swimApplyBtn = makeButton(waterSection, "SwimApply", "ÁP DỤNG",
        UDim2.fromOffset(378, 74), UDim2.fromOffset(100, 28), COLOR_PLUS, 11)

    local waterStatus = makeLabel(waterSection, "WaterStatus",
        "Walk on Water: đi trên nước. Swim: bơi tự do (Space/E lên, Q/Ctrl xuống).",
        UDim2.fromOffset(10, 106), UDim2.fromOffset(468, 24), 10)
    waterStatus.Font = Enum.Font.Gotham
    waterStatus.TextColor3 = COLOR_HINT
    waterStatus.TextWrapped = true

    -- Inf Jump state
    MOVE.infJump = false
    local jumpConn = nil

    local function refreshJumpButtons()
        infJumpBtn.Text = "INF JUMP: " .. (MOVE.infJump and "ON" or "OFF")
        infJumpBtn.BackgroundColor3 = MOVE.infJump and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end

    function MOVE.setInfJump(state)
        MOVE.infJump = state == true
        if MOVE.infJump then
            if not jumpConn then
                jumpConn = UserInputService.JumpRequest:Connect(function()
                    if not MOVE.infJump or flying or FC.enabled then
                        return
                    end
                    local char = player.Character
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    if hum and hum.Health > 0 then
                        pcall(function()
                            hum:ChangeState(Enum.HumanoidStateType.Jumping)
                        end)
                    end
                end)
            end
            jumpStatus.Text = "Inf Jump ON: có thể nhấn Space nhảy liên tục trên không."
        else
            if jumpConn then
                jumpConn:Disconnect()
                jumpConn = nil
            end
            jumpStatus.Text = "Inf Jump OFF."
        end
        refreshJumpButtons()
    end

    -- Bunny Hop state
    MOVE.bhop = false
    MOVE.bhopSpeed = 36
    local bhopConn = nil

    local function refreshBhopButtons()
        bhopBtn.Text = "BUNNY HOP: " .. (MOVE.bhop and "ON" or "OFF")
        bhopBtn.BackgroundColor3 = MOVE.bhop and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        bhopSpeedBox.Text = tostring(MOVE.bhopSpeed)
    end

    function MOVE.setBhopSpeed(value)
        local num = tonumber(value)
        if not num then
            bhopSpeedBox.Text = tostring(MOVE.bhopSpeed)
            jumpStatus.Text = "Tốc độ Bunny Hop không hợp lệ (16 - 200)."
            return false
        end
        MOVE.bhopSpeed = math.floor(math.clamp(num, 16, 200) + 0.5)
        bhopSpeedBox.Text = tostring(MOVE.bhopSpeed)
        jumpStatus.Text = string.format("Đã đặt tốc độ Bunny Hop: %d.", MOVE.bhopSpeed)
        return true
    end

    function MOVE.setBhop(state)
        MOVE.bhop = state == true
        if MOVE.bhop then
            if not bhopConn then
                bhopConn = RunService.Heartbeat:Connect(function()
                    if not MOVE.bhop or flying or FC.enabled or MOVE.swim then
                        return
                    end
                    if UserInputService:GetFocusedTextBox() then
                        return
                    end

                    local char = player.Character
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    local rootPart = char and char:FindFirstChild("HumanoidRootPart")
                    if not (hum and rootPart and hum.Health > 0) then
                        return
                    end

                    local spaceHeld = UserInputService:IsKeyDown(Enum.KeyCode.Space)
                    if spaceHeld and hum.FloorMaterial ~= Enum.Material.Air
                        and hum:GetState() ~= Enum.HumanoidStateType.Jumping then
                        hum.Jump = true
                    end

                    if hum.MoveDirection.Magnitude > 0
                        and (spaceHeld or hum.FloorMaterial == Enum.Material.Air) then
                        local vel = rootPart.AssemblyLinearVelocity
                        local dir = hum.MoveDirection.Unit * MOVE.bhopSpeed
                        rootPart.AssemblyLinearVelocity = Vector3.new(dir.X, vel.Y, dir.Z)
                    end
                end)
            end
            jumpStatus.Text = string.format("Bunny Hop ON (tốc độ %d). Giữ Space + di chuyển.", MOVE.bhopSpeed)
        else
            if bhopConn then
                bhopConn:Disconnect()
                bhopConn = nil
            end
            jumpStatus.Text = "Bunny Hop OFF."
        end
        refreshBhopButtons()
    end

    -- Walk on Water state
    MOVE.waterWalk = false
    local waterConn = nil
    local waterPlatform = nil
    local waterRayParams = RaycastParams.new()
    waterRayParams.FilterType = Enum.RaycastFilterType.Exclude
    waterRayParams.IgnoreWater = false

    local function ensureWaterPlatform()
        if waterPlatform and waterPlatform.Parent then
            return waterPlatform
        end
        local part = Instance.new("Part")
        part.Name = "VHT_WaterPlatform"
        part.Size = Vector3.new(14, 1, 14)
        part.Anchored = true
        part.CanCollide = false
        part.CanTouch = false
        part.CanQuery = false
        part.Transparency = 1
        part.Material = Enum.Material.SmoothPlastic
        part.CFrame = CFrame.new(0, -99999, 0)
        part.Parent = workspace
        waterPlatform = part
        return part
    end

    local function isWaterHit(hit)
        if not hit then
            return false
        end
        if hit.Material == Enum.Material.Water then
            return true
        end
        local inst = hit.Instance
        if inst and inst ~= workspace.Terrain and inst:IsA("BasePart")
            and not inst.CanCollide and string.find(string.lower(inst.Name), "water", 1, true) then
            return true
        end
        return false
    end

    local function refreshWaterButtons()
        waterWalkBtn.Text = "WALK ON WATER: " .. (MOVE.waterWalk and "ON" or "OFF")
        waterWalkBtn.BackgroundColor3 = MOVE.waterWalk and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        swimBtn.Text = "SWIM: " .. (MOVE.swim and "ON" or "OFF")
        swimBtn.BackgroundColor3 = MOVE.swim and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        swimSpeedBox.Text = tostring(MOVE.swimSpeed)
    end

    function MOVE.setWaterWalk(state)
        MOVE.waterWalk = state == true
        if MOVE.waterWalk then
            if MOVE.swim then
                MOVE.setSwim(false)
            end
            local platform = ensureWaterPlatform()
            if not waterConn then
                waterConn = RunService.Heartbeat:Connect(function()
                    if not MOVE.waterWalk then
                        return
                    end
                    local char = player.Character
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    local rootPart = char and char:FindFirstChild("HumanoidRootPart")
                    if not (hum and rootPart and hum.Health > 0) then
                        platform.CanCollide = false
                        return
                    end

                    pcall(function()
                        hum:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
                    end)

                    waterRayParams.FilterDescendantsInstances = { char, platform }
                    local origin = rootPart.Position + Vector3.new(0, 6, 0)
                    local hit = workspace:Raycast(origin, Vector3.new(0, -18, 0), waterRayParams)
                    if isWaterHit(hit) then
                        local surfaceY = hit.Position.Y
                        platform.CFrame = CFrame.new(rootPart.Position.X, surfaceY - 0.5, rootPart.Position.Z)
                        platform.CanCollide = true

                        if rootPart.Position.Y < surfaceY + 1.5 and not flying then
                            local vel = rootPart.AssemblyLinearVelocity
                            rootPart.AssemblyLinearVelocity = Vector3.new(vel.X, math.max(vel.Y, 0), vel.Z)
                            rootPart.CFrame = CFrame.new(rootPart.Position.X, surfaceY + 2.8, rootPart.Position.Z)
                                * (rootPart.CFrame - rootPart.CFrame.Position)
                        end
                        if hum:GetState() == Enum.HumanoidStateType.Swimming then
                            pcall(function()
                                hum:ChangeState(Enum.HumanoidStateType.Running)
                            end)
                        end
                    else
                        platform.CanCollide = false
                    end
                end)
            end
            waterStatus.Text = "Walk on Water ON: có thể đi bộ trên mặt nước."
        else
            if waterConn then
                waterConn:Disconnect()
                waterConn = nil
            end
            if waterPlatform then
                waterPlatform:Destroy()
                waterPlatform = nil
            end
            local char = player.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum then
                pcall(function()
                    hum:SetStateEnabled(Enum.HumanoidStateType.Swimming, true)
                end)
            end
            waterStatus.Text = "Walk on Water OFF."
        end
        refreshWaterButtons()
    end

    -- Swim state (bơi tự do)
    MOVE.swim = false
    MOVE.swimSpeed = 32
    local swimConn = nil
    local savedGravity = nil
    local SWIM_DISABLED_STATES = {
        Enum.HumanoidStateType.Running,
        Enum.HumanoidStateType.RunningNoPhysics,
        Enum.HumanoidStateType.Freefall,
        Enum.HumanoidStateType.FallingDown,
        Enum.HumanoidStateType.Landed,
        Enum.HumanoidStateType.GettingUp,
        Enum.HumanoidStateType.Climbing,
        Enum.HumanoidStateType.Jumping,
    }

    local function setSwimHumanoidStates(hum, enabled)
        for _, st in ipairs(SWIM_DISABLED_STATES) do
            pcall(function()
                hum:SetStateEnabled(st, enabled)
            end)
        end
    end

    function MOVE.setSwimSpeed(value)
        local num = tonumber(value)
        if not num then
            swimSpeedBox.Text = tostring(MOVE.swimSpeed)
            waterStatus.Text = "Tốc độ Swim không hợp lệ (10 - 200)."
            return false
        end
        MOVE.swimSpeed = math.floor(math.clamp(num, 10, 200) + 0.5)
        swimSpeedBox.Text = tostring(MOVE.swimSpeed)
        waterStatus.Text = string.format("Đã đặt tốc độ Swim: %d.", MOVE.swimSpeed)
        return true
    end

    function MOVE.setSwim(state)
        MOVE.swim = state == true
        if MOVE.swim then
            if MOVE.waterWalk then
                MOVE.setWaterWalk(false)
            end
            if flying and stopFlight then
                stopFlight()
            end

            if savedGravity == nil then
                savedGravity = workspace.Gravity
            end
            workspace.Gravity = 0

            local char = player.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum then
                setSwimHumanoidStates(hum, false)
                pcall(function()
                    hum:ChangeState(Enum.HumanoidStateType.Swimming)
                end)
            end

            if not swimConn then
                swimConn = RunService.Heartbeat:Connect(function()
                    if not MOVE.swim then
                        return
                    end
                    local currentChar = player.Character
                    local currentHum = currentChar and currentChar:FindFirstChildOfClass("Humanoid")
                    local rootPart = currentChar and currentChar:FindFirstChild("HumanoidRootPart")
                    if not (currentHum and rootPart and currentHum.Health > 0) then
                        return
                    end

                    setSwimHumanoidStates(currentHum, false)
                    if currentHum:GetState() ~= Enum.HumanoidStateType.Swimming then
                        pcall(function()
                            currentHum:ChangeState(Enum.HumanoidStateType.Swimming)
                        end)
                    end

                    local camera = workspace.CurrentCamera
                    if not camera then
                        return
                    end

                    local moveVec = Vector3.zero
                    if not UserInputService:GetFocusedTextBox() then
                        if UserInputService:IsKeyDown(Enum.KeyCode.W) then
                            moveVec += camera.CFrame.LookVector
                        end
                        if UserInputService:IsKeyDown(Enum.KeyCode.S) then
                            moveVec -= camera.CFrame.LookVector
                        end
                        if UserInputService:IsKeyDown(Enum.KeyCode.D) then
                            moveVec += camera.CFrame.RightVector
                        end
                        if UserInputService:IsKeyDown(Enum.KeyCode.A) then
                            moveVec -= camera.CFrame.RightVector
                        end
                        if UserInputService:IsKeyDown(Enum.KeyCode.Space)
                            or UserInputService:IsKeyDown(Enum.KeyCode.E) then
                            moveVec += Vector3.new(0, 1, 0)
                        end
                        if UserInputService:IsKeyDown(Enum.KeyCode.Q)
                            or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
                            moveVec -= Vector3.new(0, 1, 0)
                        end
                    end

                    if moveVec.Magnitude > 0 then
                        rootPart.AssemblyLinearVelocity = moveVec.Unit * MOVE.swimSpeed
                    else
                        rootPart.AssemblyLinearVelocity = rootPart.AssemblyLinearVelocity * 0.75
                    end
                end)
            end
            waterStatus.Text = string.format("Swim ON (tốc độ %d): WASD theo camera, Space/E lên, Q/Ctrl xuống.", MOVE.swimSpeed)
        else
            if swimConn then
                swimConn:Disconnect()
                swimConn = nil
            end
            if savedGravity ~= nil then
                workspace.Gravity = savedGravity
                savedGravity = nil
            end
            local char = player.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum then
                setSwimHumanoidStates(hum, true)
                pcall(function()
                    hum:ChangeState(Enum.HumanoidStateType.GettingUp)
                end)
            end
            waterStatus.Text = "Swim OFF."
        end
        refreshWaterButtons()
    end

    function MOVE.onCharacterAdded(newCharacter)
        if MOVE.waterWalk or MOVE.swim then
            task.defer(function()
                local newHum = newCharacter:WaitForChild("Humanoid", 10)
                if not newHum then
                    return
                end
                if MOVE.waterWalk then
                    pcall(function()
                        newHum:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
                    end)
                elseif MOVE.swim then
                    setSwimHumanoidStates(newHum, false)
                    pcall(function()
                        newHum:ChangeState(Enum.HumanoidStateType.Swimming)
                    end)
                end
            end)
        end
    end

    function MOVE.destroy()
        MOVE.setInfJump(false)
        MOVE.setBhop(false)
        MOVE.setWaterWalk(false)
        MOVE.setSwim(false)
    end

    infJumpBtn.Activated:Connect(function()
        MOVE.setInfJump(not MOVE.infJump)
    end)
    bhopBtn.Activated:Connect(function()
        MOVE.setBhop(not MOVE.bhop)
    end)
    bhopApplyBtn.Activated:Connect(function()
        MOVE.setBhopSpeed(bhopSpeedBox.Text)
    end)
    bhopSpeedBox.FocusLost:Connect(function(enterPressed)
        if enterPressed then
            MOVE.setBhopSpeed(bhopSpeedBox.Text)
        end
    end)

    waterWalkBtn.Activated:Connect(function()
        MOVE.setWaterWalk(not MOVE.waterWalk)
    end)
    swimBtn.Activated:Connect(function()
        MOVE.setSwim(not MOVE.swim)
    end)
    swimApplyBtn.Activated:Connect(function()
        MOVE.setSwimSpeed(swimSpeedBox.Text)
    end)
    swimSpeedBox.FocusLost:Connect(function(enterPressed)
        if enterPressed then
            MOVE.setSwimSpeed(swimSpeedBox.Text)
        end
    end)

    refreshJumpButtons()
    refreshBhopButtons()
    refreshWaterButtons()
end)()

-- ===== TAB PLAYER (ANTI-AFK + TP TO PLAYER) =====
local PLAYER_TAB = {}
PLAYER_TAB.page = Instance.new("Frame")
PLAYER_TAB.page.Name = "PlayerPage"
PLAYER_TAB.page.Position = UDim2.fromOffset(0, 120)
PLAYER_TAB.page.Size = UDim2.fromOffset(520, 386)
PLAYER_TAB.page.BackgroundTransparency = 1
PLAYER_TAB.page.Visible = false
PLAYER_TAB.page.Parent = main

;(function()
    local playerPage = PLAYER_TAB.page

    makeLabel(playerPage, "AfkTitle", "CHỐNG TREO MÁY (ANTI-AFK)",
        UDim2.fromOffset(12, 6), UDim2.fromOffset(496, 18), 11).TextColor3 = COLOR_HINT

    local antiAfkBtn = makeButton(playerPage, "AntiAfkToggle", "ANTI-AFK: OFF",
        UDim2.fromOffset(12, 26), UDim2.fromOffset(200, 34), COLOR_NOCLIP_OFF, 12)

    local antiAfkStatus = makeLabel(playerPage, "AntiAfkStatus", "Trạng thái: Đang tắt",
        UDim2.fromOffset(220, 26), UDim2.fromOffset(288, 34), 10)
    antiAfkStatus.Font = Enum.Font.Gotham
    antiAfkStatus.TextColor3 = COLOR_HINT
    antiAfkStatus.TextWrapped = true

    makeLabel(playerPage, "TpPlayerTitle", "DỊCH CHUYỂN TỚI NGƯỜI CHƠI (TP TO PLAYER)",
        UDim2.fromOffset(12, 68), UDim2.fromOffset(496, 18), 11).TextColor3 = COLOR_HINT

    local searchBox = Instance.new("TextBox")
    searchBox.Name = "PlayerSearch"
    searchBox.Position = UDim2.fromOffset(12, 90)
    searchBox.Size = UDim2.fromOffset(366, 32)
    searchBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
    searchBox.BorderSizePixel = 0
    searchBox.Font = Enum.Font.Gotham
    searchBox.Text = ""
    searchBox.PlaceholderText = "Tìm theo tên hoặc DisplayName..."
    searchBox.ClearTextOnFocus = false
    searchBox.TextColor3 = Color3.fromRGB(25, 30, 35)
    searchBox.TextSize = 12
    searchBox.Parent = playerPage
    makeCorner(searchBox, UDim.new(0, 7))

    local refreshPlayersBtn = makeButton(playerPage, "RefreshPlayers", "LÀM MỚI",
        UDim2.fromOffset(386, 90), UDim2.fromOffset(122, 32), COLOR_PLUS, 12)

    local playerListFrame = Instance.new("ScrollingFrame")
    playerListFrame.Name = "PlayerList"
    playerListFrame.Position = UDim2.fromOffset(12, 128)
    playerListFrame.Size = UDim2.fromOffset(496, 224)
    playerListFrame.BackgroundColor3 = COLOR_LIST
    playerListFrame.BorderSizePixel = 0
    playerListFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
    playerListFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
    playerListFrame.ScrollBarThickness = 5
    playerListFrame.Parent = playerPage
    makeCorner(playerListFrame, UDim.new(0, 8))

    local pLayout = Instance.new("UIListLayout")
    pLayout.SortOrder = Enum.SortOrder.LayoutOrder
    pLayout.Padding = UDim.new(0, 5)
    pLayout.Parent = playerListFrame

    local pPadding = Instance.new("UIPadding")
    pPadding.PaddingTop = UDim.new(0, 6)
    pPadding.PaddingLeft = UDim.new(0, 6)
    pPadding.PaddingRight = UDim.new(0, 6)
    pPadding.PaddingBottom = UDim.new(0, 6)
    pPadding.Parent = playerListFrame

    local playerStatus = makeLabel(playerPage, "PlayerStatus",
        "Chọn người chơi bên trên rồi bấm TP để dịch chuyển tới.",
        UDim2.fromOffset(12, 358), UDim2.fromOffset(496, 22), 10)
    playerStatus.Font = Enum.Font.Gotham
    playerStatus.TextColor3 = COLOR_HINT

    -- Anti-AFK logic
    PLAYER_TAB.antiAfk = false
    PLAYER_TAB.afkCount = 0
    local idleConn = nil

    local function updateAfkUI()
        antiAfkBtn.Text = "ANTI-AFK: " .. (PLAYER_TAB.antiAfk and "ON" or "OFF")
        antiAfkBtn.BackgroundColor3 = PLAYER_TAB.antiAfk and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        if PLAYER_TAB.antiAfk then
            antiAfkStatus.Text = string.format("Đang bật · Đã chặn kick AFK %d lần", PLAYER_TAB.afkCount)
        else
            antiAfkStatus.Text = "Trạng thái: Đang tắt"
        end
    end

    function PLAYER_TAB.setAntiAfk(state)
        PLAYER_TAB.antiAfk = state == true
        if PLAYER_TAB.antiAfk then
            if not idleConn then
                idleConn = player.Idled:Connect(function()
                    if not PLAYER_TAB.antiAfk then
                        return
                    end
                    local ok = pcall(function()
                        local cam = workspace.CurrentCamera
                        local cf = cam and cam.CFrame or CFrame.new()
                        VirtualUser:CaptureController()
                        VirtualUser:ClickButton2(Vector2.new(0, 0), cf)
                    end)
                    if ok then
                        PLAYER_TAB.afkCount += 1
                        updateAfkUI()
                    end
                end)
            end
        else
            if idleConn then
                idleConn:Disconnect()
                idleConn = nil
            end
        end
        updateAfkUI()
    end

    antiAfkBtn.Activated:Connect(function()
        PLAYER_TAB.setAntiAfk(not PLAYER_TAB.antiAfk)
    end)

    -- TP to Player logic
    local distanceLabels = {}

    local function getDistanceText(targetPlayer)
        local myChar = player.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
        local targetChar = targetPlayer.Character
        local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")
        if not targetRoot then
            return "Chưa spawn"
        end
        if not myRoot then
            return "Đã spawn"
        end
        local dist = (targetRoot.Position - myRoot.Position).Magnitude
        return string.format("%.0f studs", dist)
    end

    local function formatPlayerRowText(targetPlayer)
        if targetPlayer.DisplayName ~= targetPlayer.Name then
            return string.format("%s (@%s)  ·  %s",
                targetPlayer.DisplayName, targetPlayer.Name, getDistanceText(targetPlayer))
        end
        return string.format("%s  ·  %s", targetPlayer.Name, getDistanceText(targetPlayer))
    end

    local function teleportToPlayer(targetPlayer)
        if not targetPlayer or not targetPlayer.Parent then
            playerStatus.Text = "Người chơi đã rời server."
            PLAYER_TAB.refreshPlayers()
            return
        end

        local myChar = player.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
        if not myRoot then
            playerStatus.Text = "Nhân vật của bạn chưa sẵn sàng."
            return
        end

        local targetChar = targetPlayer.Character
        local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")
        if not targetRoot then
            playerStatus.Text = targetPlayer.DisplayName .. " chưa spawn trong map."
            return
        end

        if FC.enabled then
            stopFreecam(false)
        end

        local ok, err = pcall(function()
            myRoot.AssemblyLinearVelocity = Vector3.zero
            myRoot.CFrame = targetRoot.CFrame * CFrame.new(0, 3, 2.5)
        end)
        if ok then
            playerStatus.Text = "Đã dịch chuyển tới: " .. targetPlayer.DisplayName
        else
            playerStatus.Text = "TP thất bại: " .. tostring(err)
        end
    end

    function PLAYER_TAB.refreshPlayers()
        table.clear(distanceLabels)
        for _, child in ipairs(playerListFrame:GetChildren()) do
            if child:IsA("Frame") or child:IsA("TextLabel") then
                child:Destroy()
            end
        end

        local query = string.lower(searchBox.Text:gsub("^%s+", ""):gsub("%s+$", ""))
        local candidates = {}
        for _, otherPlayer in ipairs(Players:GetPlayers()) do
            if otherPlayer ~= player then
                local nameMatch = query == ""
                    or string.find(string.lower(otherPlayer.Name), query, 1, true)
                    or string.find(string.lower(otherPlayer.DisplayName), query, 1, true)
                if nameMatch then
                    candidates[#candidates + 1] = otherPlayer
                end
            end
        end

        table.sort(candidates, function(a, b)
            return string.lower(a.DisplayName) < string.lower(b.DisplayName)
        end)

        if #candidates == 0 then
            local empty = makeLabel(playerListFrame, "Empty",
                query == "" and "Không có người chơi nào khác trong server." or "Không tìm thấy người chơi phù hợp.",
                UDim2.fromOffset(4, 6), UDim2.new(1, -8, 0, 24), 11)
            empty.Font = Enum.Font.Gotham
            empty.TextColor3 = COLOR_HINT
            empty.TextXAlignment = Enum.TextXAlignment.Center
            playerStatus.Text = "0 người chơi hiển thị."
            return
        end

        for index, otherPlayer in ipairs(candidates) do
            local row = Instance.new("Frame")
            row.Name = "PlayerRow_" .. otherPlayer.Name
            row.Size = UDim2.new(1, 0, 0, 38)
            row.BackgroundColor3 = COLOR_ROW
            row.BorderSizePixel = 0
            row.LayoutOrder = index
            row.Parent = playerListFrame
            makeCorner(row, UDim.new(0, 6))

            local label = makeLabel(row, "Info", formatPlayerRowText(otherPlayer),
                UDim2.fromOffset(10, 0), UDim2.new(1, -96, 1, 0), 11)
            label.Font = Enum.Font.Gotham

            local tpBtn = makeButton(row, "TP", "TP",
                UDim2.new(1, -82, 0.5, -13), UDim2.fromOffset(72, 26), COLOR_PLUS, 11)

            distanceLabels[otherPlayer] = label

            tpBtn.Activated:Connect(function()
                teleportToPlayer(otherPlayer)
            end)
        end

        playerStatus.Text = string.format("Đang hiển thị %d người chơi.", #candidates)
    end

    searchBox:GetPropertyChangedSignal("Text"):Connect(PLAYER_TAB.refreshPlayers)
    refreshPlayersBtn.Activated:Connect(PLAYER_TAB.refreshPlayers)

    trackConnection(Players.PlayerAdded:Connect(function()
        if not isDestroyed and playerPage.Visible then
            PLAYER_TAB.refreshPlayers()
        end
    end))
    trackConnection(Players.PlayerRemoving:Connect(function()
        if not isDestroyed and playerPage.Visible then
            task.defer(PLAYER_TAB.refreshPlayers)
        end
    end))

    task.spawn(function()
        while not isDestroyed and gui.Parent do
            if playerPage.Visible and windowOpen then
                for targetPlayer, label in pairs(distanceLabels) do
                    if targetPlayer.Parent and label.Parent then
                        label.Text = formatPlayerRowText(targetPlayer)
                    end
                end
            end
            task.wait(0.5)
        end
    end)

    function PLAYER_TAB.destroy()
        PLAYER_TAB.setAntiAfk(false)
        table.clear(distanceLabels)
    end

    updateAfkUI()
    PLAYER_TAB.refreshPlayers()
end)()

-- ===== MODULE MỚI: COMBAT (HITBOX, ANTI-VOID, GOD MODE) / COPY / FPS =====
local COMBAT = { hitbox = false, hitboxSize = 10, antiVoid = false, godMode = false }
local hitboxOriginals = setmetatable({}, { __mode = "k" })
local lastSafeCFrame = nil
local lastVoidRescue = 0

local combatTab = makeButton(main, "TabCombat", "COMBAT", UDim2.fromOffset(0, 84), UDim2.fromOffset(90, 28), COLOR_TAB_OFF, 9)
local fpsTab = makeButton(main, "TabFPS", "FPS", UDim2.fromOffset(0, 84), UDim2.fromOffset(90, 28), COLOR_TAB_OFF, 9)
combatTab.TextColor3 = COLOR_TEXT
fpsTab.TextColor3 = COLOR_TEXT

TABS.groups.CHARACTER = { "FLY", "MOVE", "TELEPORT", "PLAYER", "COMBAT" }
TABS.groups.GAME = { "AIM", "ESP", "VISUAL", "SERVER", "FPS" }
TABS.groupOf.COMBAT = "CHARACTER"
TABS.groupOf.FPS = "GAME"
TABS.sub.COMBAT = combatTab
TABS.sub.FPS = fpsTab

-- ---------- COMBAT PAGE ----------
local combatPage = Instance.new("Frame")
combatPage.Name = "CombatPage"
combatPage.Position = UDim2.fromOffset(0, 120)
combatPage.Size = UDim2.fromOffset(520, 386)
combatPage.BackgroundTransparency = 1
combatPage.Visible = false
combatPage.Parent = main

local combatTitle = makeLabel(combatPage, "CombatTitle", "COMBAT & BẢO VỆ", UDim2.fromOffset(12, 8), UDim2.fromOffset(496, 20), 12)
combatTitle.TextColor3 = COLOR_HINT

local hitboxBtn = makeButton(combatPage, "ToggleHitbox", "HITBOX: OFF", UDim2.fromOffset(12, 34), UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)
local antiVoidBtn = makeButton(combatPage, "ToggleAntiVoid", "ANTI-VOID: OFF", UDim2.fromOffset(264, 34), UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)
local godBtn = makeButton(combatPage, "ToggleGodMode", "GOD MODE: OFF", UDim2.fromOffset(12, 84), UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)

local hitboxMinus = makeButton(combatPage, "HitboxMinus", "-", UDim2.fromOffset(12, 136), UDim2.fromOffset(44, 38), COLOR_MINUS, 18)
local hitboxSizeLabel = makeLabel(combatPage, "HitboxSize", "", UDim2.fromOffset(64, 136), UDim2.fromOffset(392, 38), 13)
hitboxSizeLabel.BackgroundTransparency = 0
hitboxSizeLabel.BackgroundColor3 = COLOR_LIST
hitboxSizeLabel.TextXAlignment = Enum.TextXAlignment.Center
makeCorner(hitboxSizeLabel, UDim.new(0, 7))
local hitboxPlus = makeButton(combatPage, "HitboxPlus", "+", UDim2.fromOffset(464, 136), UDim2.fromOffset(44, 38), COLOR_PLUS, 18)

local combatHint = makeLabel(combatPage, "CombatHint",
    "Hitbox chỉ phóng to người chơi khác. Anti-Void đưa bạn về chỗ đứng gần nhất khi rơi xuống vực.",
    UDim2.fromOffset(12, 186), UDim2.fromOffset(496, 36), 11)
combatHint.Font = Enum.Font.Gotham
combatHint.TextColor3 = COLOR_HINT
combatHint.TextWrapped = true
combatHint.TextXAlignment = Enum.TextXAlignment.Center
combatHint.TextYAlignment = Enum.TextYAlignment.Top

local function refreshCombatButtons()
    local function paint(btn, label, state)
        btn.Text = label .. ": " .. (state and "ON" or "OFF")
        btn.BackgroundColor3 = state and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end
    paint(hitboxBtn, "HITBOX", COMBAT.hitbox)
    paint(antiVoidBtn, "ANTI-VOID", COMBAT.antiVoid)
    paint(godBtn, "GOD MODE", COMBAT.godMode)
    hitboxSizeLabel.Text = string.format("Kích thước hitbox: %d studs", COMBAT.hitboxSize)
end

local function restoreHitboxes()
    for root, data in pairs(hitboxOriginals) do
        if root and root.Parent then
            pcall(function()
                root.Size = data.Size
                root.Transparency = data.Transparency
                root.CanCollide = data.CanCollide
            end)
        end
        hitboxOriginals[root] = nil
    end
end

local function updateHitboxes()
    local size = Vector3.new(COMBAT.hitboxSize, COMBAT.hitboxSize, COMBAT.hitboxSize)
    for _, other in ipairs(Players:GetPlayers()) do
        if other ~= player and other.Character then
            local root = other.Character:FindFirstChild("HumanoidRootPart")
            if root then
                if not hitboxOriginals[root] then
                    hitboxOriginals[root] = {
                        Size = root.Size,
                        Transparency = root.Transparency,
                        CanCollide = root.CanCollide,
                    }
                end
                root.Size = size
                root.Transparency = 0.7
                root.CanCollide = false
            end
        end
    end
end

function COMBAT.setHitbox(state)
    COMBAT.hitbox = state == true
    if not COMBAT.hitbox then
        restoreHitboxes()
    end
    refreshCombatButtons()
end

function COMBAT.setAntiVoid(state)
    COMBAT.antiVoid = state == true
    refreshCombatButtons()
end

function COMBAT.setGodMode(state)
    COMBAT.godMode = state == true
    refreshCombatButtons()
end

function COMBAT.setHitboxSize(value)
    COMBAT.hitboxSize = math.clamp(math.floor(value + 0.5), 2, 60)
    refreshCombatButtons()
end

hitboxBtn.Activated:Connect(function() COMBAT.setHitbox(not COMBAT.hitbox) end)
antiVoidBtn.Activated:Connect(function() COMBAT.setAntiVoid(not COMBAT.antiVoid) end)
godBtn.Activated:Connect(function() COMBAT.setGodMode(not COMBAT.godMode) end)
hitboxMinus.Activated:Connect(function() COMBAT.setHitboxSize(COMBAT.hitboxSize - 2) end)
hitboxPlus.Activated:Connect(function() COMBAT.setHitboxSize(COMBAT.hitboxSize + 2) end)

trackConnection(player.CharacterAdded:Connect(function()
    lastSafeCFrame = nil
end))

local hitboxTimer = 0
trackConnection(RunService.Heartbeat:Connect(function(dt)
    if isDestroyed then
        return
    end

    if COMBAT.hitbox then
        hitboxTimer += dt
        if hitboxTimer >= 0.2 then
            hitboxTimer = 0
            pcall(updateHitboxes)
        end
    end

    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")

    if COMBAT.godMode and hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
        hum.Health = hum.MaxHealth
    end

    if not (hum and root) or FC.enabled then
        return
    end

    if hum.FloorMaterial ~= Enum.Material.Air then
        lastSafeCFrame = root.CFrame
    end

    if COMBAT.antiVoid and lastSafeCFrame then
        local inVoid = root.Position.Y < workspace.FallenPartsDestroyHeight + 50
        local fellTooFar = hum.FloorMaterial == Enum.Material.Air
            and root.Position.Y < lastSafeCFrame.Position.Y - 150
        if (inVoid or fellTooFar) and os.clock() - lastVoidRescue > 0.5 then
            lastVoidRescue = os.clock()
            pcall(function()
                root.AssemblyLinearVelocity = Vector3.zero
                root.CFrame = lastSafeCFrame + Vector3.new(0, 5, 0)
            end)
        end
    end
end))

refreshCombatButtons()

-- ---------- FPS PAGE ----------
local fpsPage = Instance.new("Frame")
fpsPage.Name = "FpsPage"
fpsPage.Position = UDim2.fromOffset(0, 120)
fpsPage.Size = UDim2.fromOffset(520, 386)
fpsPage.BackgroundTransparency = 1
fpsPage.Visible = false
fpsPage.Parent = main

local fpsTitle = makeLabel(fpsPage, "FpsTitle", "FPS UNLOCKER & HIỂN THỊ FPS", UDim2.fromOffset(12, 8), UDim2.fromOffset(496, 20), 12)
fpsTitle.TextColor3 = COLOR_HINT

local fpsUnlockBtn = makeButton(fpsPage, "ToggleFpsUnlock", "FPS UNLOCK: OFF", UDim2.fromOffset(12, 34), UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)
local fpsDisplayBtn = makeButton(fpsPage, "ToggleFpsDisplay", "HIỂN THỊ FPS: OFF", UDim2.fromOffset(264, 34), UDim2.fromOffset(244, 40), COLOR_NOCLIP_OFF, 14)

local fpsReadout = makeLabel(fpsPage, "FpsReadout", "FPS hiện tại: --", UDim2.fromOffset(12, 96), UDim2.fromOffset(496, 40), 22)
fpsReadout.TextXAlignment = Enum.TextXAlignment.Center
fpsReadout.TextColor3 = COLOR_FLY_ON

local fpsStatus = makeLabel(fpsPage, "FpsStatus", "", UDim2.fromOffset(12, 150), UDim2.fromOffset(496, 60), 11)
fpsStatus.Font = Enum.Font.Gotham
fpsStatus.TextColor3 = COLOR_HINT
fpsStatus.TextWrapped = true
fpsStatus.TextXAlignment = Enum.TextXAlignment.Center
fpsStatus.TextYAlignment = Enum.TextYAlignment.Top

local fpsOverlay = Instance.new("TextLabel")
fpsOverlay.Name = "FPSDisplay"
fpsOverlay.AnchorPoint = Vector2.new(0.5, 0)
fpsOverlay.Position = UDim2.new(0.5, 0, 0, 6)
fpsOverlay.Size = UDim2.fromOffset(190, 22)
fpsOverlay.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
fpsOverlay.BackgroundTransparency = 0.4
fpsOverlay.BorderSizePixel = 0
fpsOverlay.Font = Enum.Font.GothamBold
fpsOverlay.TextSize = 14
fpsOverlay.TextColor3 = Color3.fromRGB(120, 255, 170)
fpsOverlay.Text = "FPS: --"
fpsOverlay.Visible = false
fpsOverlay.ZIndex = 50
fpsOverlay.Parent = gui
makeCorner(fpsOverlay, UDim.new(0, 6))

local FPSM = {
    unlocked = false,
    display = false,
    supported = type(setfpscap) == "function",
    originalCap = 60,
}
do
    if type(getfpscap) == "function" then
        local ok, value = pcall(getfpscap)
        if ok and type(value) == "number" and value > 0 then
            FPSM.originalCap = value
        end
    end
end

local function refreshFpsButtons()
    fpsUnlockBtn.Text = "FPS UNLOCK: " .. (FPSM.unlocked and "ON" or "OFF")
    fpsUnlockBtn.BackgroundColor3 = FPSM.unlocked and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    fpsDisplayBtn.Text = "HIỂN THỊ FPS: " .. (FPSM.display and "ON" or "OFF")
    fpsDisplayBtn.BackgroundColor3 = FPSM.display and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    fpsOverlay.Visible = FPSM.display
end

function FPSM.setUnlocked(state)
    if state and not FPSM.supported then
        FPSM.unlocked = false
        fpsStatus.Text = "Executor này không hỗ trợ setfpscap nên không thể mở khóa FPS."
        refreshFpsButtons()
        return
    end

    FPSM.unlocked = state == true
    local target = FPSM.unlocked and 999 or FPSM.originalCap
    local ok, err = pcall(setfpscap, target)
    if not ok then
        FPSM.unlocked = false
        fpsStatus.Text = "Không đổi được giới hạn FPS: " .. tostring(err)
    elseif FPSM.unlocked then
        fpsStatus.Text = "Đã mở khóa giới hạn FPS (999). Tắt để trả về " .. tostring(FPSM.originalCap) .. "."
    else
        fpsStatus.Text = "Đã trả giới hạn FPS về " .. tostring(FPSM.originalCap) .. "."
    end
    refreshFpsButtons()
end

function FPSM.setDisplay(state)
    FPSM.display = state == true
    refreshFpsButtons()
end

fpsUnlockBtn.Activated:Connect(function() FPSM.setUnlocked(not FPSM.unlocked) end)
fpsDisplayBtn.Activated:Connect(function() FPSM.setDisplay(not FPSM.display) end)

local fpsFrames, fpsElapsed = 0, 0
trackConnection(RunService.RenderStepped:Connect(function(dt)
    fpsFrames += 1
    fpsElapsed += dt
    if fpsElapsed >= 0.5 then
        local fps = math.floor(fpsFrames / fpsElapsed + 0.5)
        fpsFrames = 0
        fpsElapsed = 0
        local frameMs = fps > 0 and (1000 / fps) or 0
        fpsOverlay.Text = string.format("FPS: %d  ·  %.1f ms", fps, frameMs)
        fpsReadout.Text = "FPS hiện tại: " .. tostring(fps)
    end
end))

refreshFpsButtons()

local function destroyNewFeatures()
    COMBAT.setHitbox(false)
    COMBAT.setAntiVoid(false)
    COMBAT.setGodMode(false)
    if FPSM.unlocked then
        FPSM.setUnlocked(false)
    end
end

local function refreshToggles()
    if flying then
        toggle.Text = "FLY: ON"
        toggle.BackgroundColor3 = COLOR_FLY_ON
    else
        toggle.Text = "FLY: OFF"
        toggle.BackgroundColor3 = COLOR_FLY_OFF
    end

    if noclip then
        noclipButton.Text = "NOCLIP: ON"
        noclipButton.BackgroundColor3 = COLOR_NOCLIP_ON
    else
        noclipButton.Text = "NOCLIP: OFF"
        noclipButton.BackgroundColor3 = COLOR_NOCLIP_OFF
    end
end

refreshToggles()

local function updateCountBox()
    countBox.Text = formatSpeed(speedLevel)
end

local function setSpeed(value)
    value = math.floor(tonumber(value) or MIN_LEVEL)
    speedLevel = math.clamp(value, MIN_LEVEL, MAX_LEVEL)
    updateCountBox()
end

local function changeSpeed(amount)
    setSpeed(speedLevel + amount)
end

countBox.Focused:Connect(function()
    countBox.Text = tostring(speedLevel)
end)

countBox.FocusLost:Connect(function()
    setSpeed(countBox.Text)
end)

local holdTokens = {}

local function bindHold(button, amount)
    button.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end

        local token = {}
        holdTokens[button] = token
        changeSpeed(amount)

        task.spawn(function()
            task.wait(0.35)
            while holdTokens[button] == token do
                changeSpeed(amount)
                task.wait(CHANGE_INTERVAL)
            end
        end)
    end)

    button.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            holdTokens[button] = nil
        end
    end)
end

bindHold(plus, 1)
bindHold(minus, -1)

local function getCharacter()
    character = player.Character or player.CharacterAdded:Wait()
    humanoid = character:WaitForChild("Humanoid")
    root = character:WaitForChild("HumanoidRootPart")
end

local function restoreCollisions()
    for part, wasCollidable in pairs(noclipChanged) do
        if part and part.Parent then
            part.CanCollide = wasCollidable
        end
    end
    table.clear(noclipChanged)
end

local function startNoclip()
    if noclipConnection then
        return
    end

    noclipConnection = RunService.Stepped:Connect(function()
        local char = player.Character
        if not char then
            return
        end

        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") and part.CanCollide then
                noclipChanged[part] = true
                part.CanCollide = false
            end
        end
    end)
end

local function stopNoclip()
    if noclipConnection then
        noclipConnection:Disconnect()
        noclipConnection = nil
    end
    restoreCollisions()
end

local function setNoclip(state)
    noclip = state
    if noclip then
        startNoclip()
    else
        stopNoclip()
    end
    refreshToggles()
end

local function toggleNoclip()
    setNoclip(not noclip)
end

local stopFlight

local promptParams = OverlapParams.new()
promptParams.FilterType = Enum.RaycastFilterType.Exclude

local function hasInteractableNearby(rootPart)
    promptParams.FilterDescendantsInstances = character and { character } or {}

    local parts = workspace:GetPartBoundsInRadius(rootPart.Position, PROMPT_SEARCH_RADIUS, promptParams)
    for _, part in ipairs(parts) do
        for _, inst in ipairs(part:GetDescendants()) do
            if inst:IsA("ProximityPrompt") and inst.Enabled then
                local distance = (part.Position - rootPart.Position).Magnitude
                if distance <= inst.MaxActivationDistance then
                    return true
                end
            end
        end
    end

    return false
end

local function getKeyboardMove(camera)
    local forward = 0
    local sideways = 0

    if UserInputService:IsKeyDown(Enum.KeyCode.W) then forward += 1 end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then forward -= 1 end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then sideways += 1 end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then sideways -= 1 end

    local look = camera.CFrame.LookVector
    local right = camera.CFrame.RightVector
    local direction = look * forward
    local flatRight = Vector3.new(right.X, 0, right.Z)

    if flatRight.Magnitude > 0 then
        direction += flatRight.Unit * sideways
    end
    if direction.Magnitude > 1 then
        direction = direction.Unit
    end

    return direction
end

stopFlight = function()
    flying = false
    refreshToggles()

    if renderConnection then
        renderConnection:Disconnect()
        renderConnection = nil
    end

    if velocity then velocity:Destroy(); velocity = nil end
    if orientation then orientation:Destroy(); orientation = nil end
    if attachment then attachment:Destroy(); attachment = nil end

    if humanoid and humanoid.Parent then
        humanoid.AutoRotate = oldAutoRotate == nil and true or oldAutoRotate
        humanoid.PlatformStand = oldPlatformStand == nil and false or oldPlatformStand
        humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
    end
end

FC.enabled = false
FC.connection = nil
FC.camera = nil
FC.position = nil
FC.yaw, FC.pitch = 0, 0
FC.minSpeed, FC.maxSpeed = 1, 500
FC.key = Enum.KeyCode.R
FC.capturing = false

function FC.refreshKeybind()
    FC.keybindBtn.Text = "PHÍM FREE CAM: " .. keyLabel(FC.key)
end

FC.lock = { root = nil, anchored = false, controls = nil }

function FC.setLocked(locked)
    if locked then
        local character = player.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root then
            FC.lock.root = root
            FC.lock.anchored = root.Anchored
            root.AssemblyLinearVelocity = Vector3.zero
            root.Anchored = true
        end
        pcall(function()
            local playerScripts = player:FindFirstChild("PlayerScripts")
            local playerModule = playerScripts and playerScripts:FindFirstChild("PlayerModule")
            if playerModule then
                FC.lock.controls = require(playerModule):GetControls()
                FC.lock.controls:Disable()
            end
        end)
    else
        if FC.lock.root and FC.lock.root.Parent then
            FC.lock.root.Anchored = FC.lock.anchored
        end
        FC.lock.root = nil
        if FC.lock.controls then
            pcall(function() FC.lock.controls:Enable() end)
            FC.lock.controls = nil
        end
    end
end

local ESC_CORE_ACTION = "VHT_FreecamEscape"
local function setFreecamEscapeSink(state)
    local ContextActionService = game:GetService("ContextActionService")
    if state then
        ContextActionService:BindCoreAction(ESC_CORE_ACTION, function(_, inputState)
            if inputState == Enum.UserInputState.Begin and FC.enabled then
                task.defer(FC.escapeExit)
            end
            return Enum.ContextActionResult.Sink
        end, false, Enum.KeyCode.Escape)
    else
        ContextActionService:UnbindCoreAction(ESC_CORE_ACTION)
    end
end

local function stopFreecam(teleportToCamera)
    if not FC.enabled then return end
    FC.enabled = false
    setFreecamEscapeSink(false)
    if FC.connection then
        FC.connection:Disconnect()
        FC.connection = nil
    end

    local destination = FC.position
    local facing = CFrame.fromOrientation(FC.pitch, FC.yaw, 0).LookVector
    local camera = workspace.CurrentCamera
    if camera then
        camera.CameraType = FC.oldType or Enum.CameraType.Custom
        local currentCharacter = player.Character
        local currentHumanoid = currentCharacter and currentCharacter:FindFirstChildOfClass("Humanoid")
        camera.CameraSubject = FC.oldSubject and FC.oldSubject.Parent and FC.oldSubject
            or currentHumanoid
        if FC.oldCFrame then camera.CFrame = FC.oldCFrame end
        if FC.oldFov then camera.FieldOfView = FC.oldFov end
    end
    FC.setLocked(false)
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    UserInputService.MouseIconEnabled = true

    if teleportToCamera and destination then
        local currentCharacter = player.Character
        local currentRoot = currentCharacter and currentCharacter:FindFirstChild("HumanoidRootPart")
        if currentRoot then
            local look = Vector3.new(facing.X, 0, facing.Z)
            if look.Magnitude < 0.001 then
                look = Vector3.new(0, 0, -1)
            else
                look = look.Unit
            end
            pcall(function()
                currentRoot.AssemblyLinearVelocity = Vector3.zero
                currentRoot.CFrame = CFrame.lookAt(destination, destination + look)
            end)
            setTeleportStatus("Đã tắt Free Cam và đưa nhân vật tới vị trí camera.")
        else
            setTeleportStatus("Đã tắt Free Cam nhưng không tìm thấy nhân vật để dịch chuyển.")
        end
    else
        setTeleportStatus("Free Cam đã tắt.")
    end
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    UserInputService.MouseIconEnabled = true
    FC.toggleBtn.Text = "FREE CAM: OFF"
    FC.toggleBtn.BackgroundColor3 = COLOR_NOCLIP_OFF
end

local function startFreecam()
    local currentCharacter = player.Character
    local currentRoot = currentCharacter and currentCharacter:FindFirstChild("HumanoidRootPart")
    if not currentRoot then
        setTeleportStatus("Chưa tìm thấy nhân vật để bật Free Cam.")
        return
    end
    if flying and stopFlight then stopFlight() end

    local camera = workspace.CurrentCamera
    if not camera then
        setTeleportStatus("Không tìm thấy camera hiện tại.")
        return
    end

    FC.enabled = true
    setFreecamEscapeSink(true)
    FC.camera = camera
    FC.oldType = camera.CameraType
    FC.oldSubject = camera.CameraSubject
    FC.oldCFrame = camera.CFrame
    FC.oldFov = camera.FieldOfView
    FC.oldMouseBehavior = UserInputService.MouseBehavior
    FC.oldMouseIcon = UserInputService.MouseIconEnabled
    FC.position = camera.CFrame.Position
    local look = camera.CFrame.LookVector
    FC.yaw = math.atan2(-look.X, -look.Z)
    FC.pitch = math.asin(math.clamp(look.Y, -1, 1))
    camera.CameraType = Enum.CameraType.Scriptable
    FC.setLocked(true)
    UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
    UserInputService.MouseIconEnabled = false
    FC.toggleBtn.Text = "FREE CAM: ON"
    FC.toggleBtn.BackgroundColor3 = COLOR_FLY_ON
    setTeleportStatus("Free Cam ON | WASD di chuyển, chuột xoay. ESC thoát không tele. Nhấn " .. keyLabel(FC.key) .. " để tắt và dịch chuyển.")

    FC.connection = RunService.RenderStepped:Connect(function(dt)
        if not FC.enabled then return end
        local activeCamera = workspace.CurrentCamera
        if not activeCamera then stopFreecam(false); return end

        local delta = UserInputService:GetMouseDelta()
        FC.yaw -= delta.X * 0.0025
        FC.pitch = math.clamp(FC.pitch - delta.Y * 0.0025, math.rad(-89), math.rad(89))
        local rotation = CFrame.fromOrientation(FC.pitch, FC.yaw, 0)
        local move = Vector3.zero
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then move += rotation.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then move -= rotation.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then move += rotation.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then move -= rotation.RightVector end
        if move.Magnitude > 1 then move = move.Unit end

        local speed = tonumber(FC.speedBox.Text) or 64
        speed = math.clamp(speed, FC.minSpeed, FC.maxSpeed)
        FC.position += move * speed * dt
        activeCamera.CFrame = CFrame.new(FC.position) * rotation
    end)
end

FC.requestStop = function() stopFreecam(false) end

function FC.recoverControls()
    pcall(function()
        local playerScripts = player:FindFirstChild("PlayerScripts")
        local playerModule = playerScripts and playerScripts:FindFirstChild("PlayerModule")
        if playerModule then
            require(playerModule):GetControls():Enable()
        end
    end)

    local camera = workspace.CurrentCamera
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if camera then
        camera.CameraType = Enum.CameraType.Custom
        if hum then
            camera.CameraSubject = hum
        end
    end
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    UserInputService.MouseIconEnabled = true
end

function FC.escapeExit()
    if FC.enabled then
        stopFreecam(false)
    end
    FC.recoverControls()
end

local function toggleFreecam()
    if FC.enabled then
        stopFreecam(true)
    else
        startFreecam()
    end
end

FC.toggleBtn.Activated:Connect(toggleFreecam)

FC.keybindBtn.Activated:Connect(function()
    FC.capturing = true
    FC.keybindBtn.Text = "NHẤN PHÍM MUỐN GÁN..."
    setTeleportStatus("Nhấn một phím để gán bật/tắt Free Cam. ESC để hủy.")
end)

FC.refreshKeybind()

local function startFlight()
    if MOVE and MOVE.swim then
        MOVE.setSwim(false)
    end
    getCharacter()
    if not humanoid or not root or humanoid.Health <= 0 then
        return
    end

    flying = true
    refreshToggles()

    oldAutoRotate = humanoid.AutoRotate
    oldPlatformStand = humanoid.PlatformStand

    humanoid.AutoRotate = false
    humanoid.PlatformStand = false

    attachment = Instance.new("Attachment")
    attachment.Name = "FlyV4Attachment"
    attachment.Parent = root

    velocity = Instance.new("LinearVelocity")
    velocity.Name = "FlyV4Velocity"
    velocity.Attachment0 = attachment
    velocity.RelativeTo = Enum.ActuatorRelativeTo.World
    velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
    velocity.MaxForce = math.huge
    velocity.VectorVelocity = Vector3.zero
    velocity.Parent = root

    orientation = Instance.new("AlignOrientation")
    orientation.Name = "FlyV4Orientation"
    orientation.Mode = Enum.OrientationAlignmentMode.OneAttachment
    orientation.Attachment0 = attachment
    orientation.MaxTorque = math.huge
    orientation.Responsiveness = 20
    orientation.Parent = root

    humanoid:ChangeState(Enum.HumanoidStateType.Physics)

    renderConnection = RunService.RenderStepped:Connect(function()
        if not flying or not character or not character.Parent
            or not humanoid or humanoid.Health <= 0
            or not root or not root.Parent then
            stopFlight()
            return
        end

        local camera = workspace.CurrentCamera
        if not camera then return end

        local moveDirection = getKeyboardMove(camera)

        local upHeld = UserInputService:IsKeyDown(Enum.KeyCode.E)
            or UserInputService:IsKeyDown(Enum.KeyCode.Up)
        local downHeld = UserInputService:IsKeyDown(Enum.KeyCode.Q)
            or UserInputService:IsKeyDown(Enum.KeyCode.Down)

        local vertical = 0
        if upHeld and not hasInteractableNearby(root) then
            vertical += 1
        end
        if downHeld then
            vertical -= 1
        end

        local multiplier = getSpeedMultiplier(speedLevel)
        local moveVelocity = moveDirection * (BASE_SPEED * multiplier)
            + Vector3.new(0, vertical * VERTICAL_SPEED * multiplier, 0)

        velocity.VectorVelocity = moveVelocity

        local look = camera.CFrame.LookVector
        local flatLook = Vector3.new(look.X, 0, look.Z)
        if flatLook.Magnitude > 0.001 then
            orientation.CFrame = CFrame.lookAt(root.Position, root.Position + flatLook.Unit)
        end
    end)
end

local function toggleFlight()
    if flying then
        stopFlight()
    else
        startFlight()
    end
end

local SERVER = {}

;(function()
local serverLoaded = false
local serverLoading = false
local maxDisplay = DEFAULT_DISPLAY
local sortAscending = true
local cachedServers = {}

local serverPage = Instance.new("Frame")
serverPage.Name = "ServerPage"
serverPage.Position = UDim2.fromOffset(0, 120)
serverPage.Size = UDim2.fromOffset(520, 386)
serverPage.BackgroundTransparency = 1
serverPage.Visible = false
serverPage.Parent = main
SERVER.page = serverPage

local serverStatus = makeLabel(serverPage, "Status", "Chưa tải",
    UDim2.fromOffset(12, 6), UDim2.fromOffset(252, 26), 12)
serverStatus.Font = Enum.Font.Gotham

local rejoinQuickBtn = makeButton(serverPage, "RejoinQuick", "REJOIN",
    UDim2.fromOffset(272, 6), UDim2.fromOffset(96, 26), COLOR_FLY_OFF, 12)

local refreshBtn = makeButton(serverPage, "Refresh", "LÀM MỚI",
    UDim2.fromOffset(376, 6), UDim2.fromOffset(132, 26), COLOR_PLUS, 12)

local maxBox = Instance.new("TextBox")
maxBox.Name = "MaxBox"
maxBox.Position = UDim2.fromOffset(12, 40)
maxBox.Size = UDim2.fromOffset(170, 28)
maxBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
maxBox.BorderSizePixel = 0
maxBox.Font = Enum.Font.GothamBold
maxBox.Text = tostring(maxDisplay)
maxBox.TextColor3 = Color3.fromRGB(25, 30, 35)
maxBox.TextSize = 13
maxBox.ClearTextOnFocus = false
maxBox.PlaceholderText = "Số server hiển thị (1-100)"
maxBox.Parent = serverPage
makeCorner(maxBox, UDim.new(0, 7))

local sortBtn = makeButton(serverPage, "Sort", "SẮP XẾP: ÍT → NHIỀU",
    UDim2.fromOffset(192, 40), UDim2.fromOffset(316, 28), COLOR_MINUS, 12)

local serverList = Instance.new("ScrollingFrame")
serverList.Name = "ServerList"
serverList.Position = UDim2.fromOffset(12, 76)
serverList.Size = UDim2.fromOffset(496, 302)
serverList.BackgroundColor3 = COLOR_LIST
serverList.BorderSizePixel = 0
serverList.CanvasSize = UDim2.new(0, 0, 0, 0)
serverList.AutomaticCanvasSize = Enum.AutomaticSize.Y
serverList.ScrollBarThickness = 5
serverList.Parent = serverPage
makeCorner(serverList, UDim.new(0, 8))

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 6)
listLayout.Parent = serverList

local listPadding = Instance.new("UIPadding")
listPadding.PaddingTop = UDim.new(0, 6)
listPadding.PaddingLeft = UDim.new(0, 6)
listPadding.PaddingRight = UDim.new(0, 6)
listPadding.PaddingBottom = UDim.new(0, 6)
listPadding.Parent = serverList

local function setStatus(text)
    serverStatus.Text = text
end

local function clearServerList()
    for _, child in ipairs(serverList:GetChildren()) do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end
end

local function serverRoom(server)
    return math.max((server.maxPlayers or 0) - (server.playing or 0), 0)
end

local function createServerEntry(server, order)
    local row = Instance.new("Frame")
    row.Name = "ServerRow"
    row.Size = UDim2.new(1, 0, 0, 52)
    row.BackgroundColor3 = COLOR_ROW
    row.BorderSizePixel = 0
    row.LayoutOrder = order
    row.Parent = serverList
    makeCorner(row, UDim.new(0, 8))

    local info = Instance.new("TextLabel")
    info.Name = "ServerInfo"
    info.Position = UDim2.fromOffset(10, 0)
    info.Size = UDim2.new(1, -120, 1, 0)
    info.BackgroundTransparency = 1
    info.Font = Enum.Font.Gotham
    info.TextSize = 13
    info.TextColor3 = COLOR_TEXT
    info.TextXAlignment = Enum.TextXAlignment.Left
    info.TextYAlignment = Enum.TextYAlignment.Center
    info.TextTruncate = Enum.TextTruncate.AtEnd
    info.Text = string.format("👥 %d/%d  ·  còn %d chỗ\nID: %s",
        server.playing, server.maxPlayers, serverRoom(server), tostring(server.id))
    info.Parent = row

    local isCurrent = server.id == game.JobId

    local joinBtn = Instance.new("TextButton")
    joinBtn.Name = "Join"
    joinBtn.Position = UDim2.new(1, -100, 0.5, -17)
    joinBtn.Size = UDim2.fromOffset(88, 34)
    joinBtn.BackgroundColor3 = isCurrent and COLOR_CURRENT or COLOR_JOIN
    joinBtn.BorderSizePixel = 0
    joinBtn.Font = Enum.Font.GothamBold
    joinBtn.TextSize = 13
    joinBtn.TextColor3 = COLOR_TEXT
    joinBtn.Text = isCurrent and "HIỆN TẠI" or "JOIN 🚀"
    joinBtn.AutoButtonColor = not isCurrent
    joinBtn.Parent = row
    makeCorner(joinBtn, UDim.new(0, 7))

    if not isCurrent then
        joinBtn.Activated:Connect(function()
            setStatus("Đang teleport...")
            local ok, err = pcall(function()
                TeleportService:TeleportToPlaceInstance(game.PlaceId, server.id, player)
            end)
            if not ok then
                setStatus("Teleport lỗi: " .. tostring(err))
            end
        end)
    end
end

local loadServers

local function renderServers(list)
    local sorted = {}
    for _, server in ipairs(list) do
        table.insert(sorted, server)
    end

    table.sort(sorted, function(a, b)
        if sortAscending then
            -- Ít người trước.
            if a.playing ~= b.playing then
                return a.playing < b.playing
            end
            if a.maxPlayers ~= b.maxPlayers then
                return a.maxPlayers < b.maxPlayers
            end
            return tostring(a.id) < tostring(b.id)
        end

        -- Gần đầy trước: ưu tiên server còn ít chỗ trống nhất.
        local roomA, roomB = serverRoom(a), serverRoom(b)
        if roomA ~= roomB then
            return roomA < roomB
        end
        if a.playing ~= b.playing then
            return a.playing > b.playing
        end
        return tostring(a.id) < tostring(b.id)
    end)

    clearServerList()

    local shown = 0
    for _, server in ipairs(sorted) do
        if shown >= maxDisplay then
            break
        end
        shown += 1
        createServerEntry(server, shown)
    end

    return shown, #sorted
end

local function refreshServerView(note)
    local shown, total = renderServers(cachedServers)

    if total == 0 then
        setStatus("Không có server nào còn chỗ." .. (note and (" | " .. note) or ""))
    else
        local text = string.format("Hiển thị %d / %d server còn chỗ", shown, total)
        if note then
            text = text .. " | " .. note
        end
        setStatus(text)
    end
end

local function updateSortButton()
    sortBtn.Text = sortAscending and "SẮP XẾP: ÍT → NHIỀU" or "SẮP XẾP: GẦN ĐẦY → ÍT"
end

local function setMaxDisplay(value)
    value = math.floor(tonumber(value) or maxDisplay)
    value = math.clamp(value, MIN_DISPLAY, MAX_DISPLAY)
    local changed = value ~= maxDisplay
    maxDisplay = value
    maxBox.Text = tostring(maxDisplay)

    if changed and serverLoaded and not serverLoading then
        loadServers()
    end
end

local function getPageLimit(needed)
    if needed <= 10 then return 10 end
    if needed <= 25 then return 25 end
    if needed <= 50 then return 50 end
    return 100
end

local function fetchPage(cursor, limit, order)
    if not requestFunc then
        return nil, "Executor không hỗ trợ HTTP request"
    end

    local url = string.format(
        "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&limit=%d",
        game.PlaceId, order or "Asc", limit
    )
    if cursor then
        url = url .. "&cursor=" .. cursor
    end

    local lastError = "không rõ lỗi"

    for attempt = 1, 3 do
        local ok, response = pcall(requestFunc, { Url = url, Method = "GET" })
        if not ok or not response then
            return nil, "request thất bại"
        end

        if response.StatusCode == 429 then
            lastError = "bị giới hạn tốc độ, thử lại sau"
            task.wait(2 * attempt)
        else
            if not response.Body then
                return nil, "không có dữ liệu"
            end

            local decoded, data = pcall(function()
                return HttpService:JSONDecode(response.Body)
            end)
            if not decoded or type(data) ~= "table" then
                return nil, "không đọc được dữ liệu"
            end

            return data
        end
    end

    return nil, lastError
end

loadServers = function()
    if serverLoading then
        return
    end
    serverLoading = true
    serverLoaded = true

    local target = maxDisplay
    local limit = getPageLimit(target)
    local order = sortAscending and "Asc" or "Desc"
    -- Chế độ "gần đầy" gom thêm ứng viên để chọn server sát full nhất.
    local collectCap = sortAscending and target or math.min(target * 2, MAX_DISPLAY)
    local minimumPages = sortAscending and 1 or 2

    setStatus(string.format("Đang quét... 0 / %d server (%s)",
        target, sortAscending and "ít người" or "gần đầy"))
    refreshBtn.Text = "ĐANG QUÉT"

    task.spawn(function()
        local found = {}
        local seen = {}
        local cursor = nil
        local pages = 0
        local errorMsg = nil
        local nearFull = 0
        local enough = false

        repeat
            local data, err = fetchPage(cursor, limit, order)
            if not data then
                errorMsg = err
                break
            end

            for _, server in ipairs(data.data or {}) do
                if #found >= collectCap then
                    break
                end
                if server.playing < server.maxPlayers and not seen[server.id] then
                    seen[server.id] = true
                    table.insert(found, server)
                    if serverRoom(server) <= 1 then
                        nearFull += 1
                    end
                end
            end

            pages += 1
            cursor = data.nextPageCursor

            renderServers(found)
            setStatus(string.format("Đang quét... %d / %d server (%s)",
                math.min(#found, target), target, sortAscending and "ít người" or "gần đầy"))

            enough = #found >= target and pages >= minimumPages
            if not enough and cursor and pages < MAX_SERVER_PAGES then
                task.wait(PAGE_DELAY)
            end
        until enough or not cursor or pages >= MAX_SERVER_PAGES

        if errorMsg and #found == 0 then
            setStatus("Lỗi: " .. errorMsg .. " (giữ danh sách cũ)")
        else
            cachedServers = found

            local note = nil
            if errorMsg then
                note = "quét chưa đủ: " .. errorMsg
            elseif not sortAscending and nearFull > 0 then
                note = string.format("%d server gần đầy", nearFull)
            end
            refreshServerView(note)
        end

        refreshBtn.Text = "LÀM MỚI"
        serverLoading = false
    end)
end

refreshBtn.Activated:Connect(loadServers)
rejoinQuickBtn.Activated:Connect(function()
    rejoinServer(setStatus)
end)

maxBox.FocusLost:Connect(function()
    setMaxDisplay(maxBox.Text)
end)

sortBtn.Activated:Connect(function()
    sortAscending = not sortAscending
    updateSortButton()

    if not serverLoaded then
        return
    end

    if serverLoading then
        refreshServerView()
    else
        loadServers()
    end
end)

updateSortButton()
SERVER.load = loadServers
SERVER.isLoaded = function()
    return serverLoaded
end
end)()

local VIS = {}

;(function()
    local Lighting = game:GetService("Lighting")

    VIS.Fullbright = false
    VIS.NoFog = false

    ZM.page = Instance.new("Frame")
    ZM.page.Name = "VisualPage"
    ZM.page.Position = UDim2.fromOffset(0, 120)
    ZM.page.Size = UDim2.fromOffset(520, 386)
    ZM.page.BackgroundTransparency = 1
    ZM.page.Visible = false
    ZM.page.Parent = main

    local visualTitle = makeLabel(ZM.page, "VisualTitle", "HÌNH ẢNH",
        UDim2.fromOffset(12, 8), UDim2.fromOffset(496, 20), 12)
    visualTitle.TextColor3 = COLOR_HINT

    local fullbrightBtn = makeButton(ZM.page, "Fullbright", "FULLBRIGHT: OFF",
        UDim2.fromOffset(12, 32), UDim2.fromOffset(244, 38), COLOR_NOCLIP_OFF, 12)
    local noFogBtn = makeButton(ZM.page, "NoFog", "NO FOG: OFF",
        UDim2.fromOffset(264, 32), UDim2.fromOffset(244, 38), COLOR_NOCLIP_OFF, 12)

    local zoomTitle = makeLabel(ZM.page, "ZoomTitle", "ZOOM CAMERA",
        UDim2.fromOffset(12, 80), UDim2.fromOffset(496, 20), 12)
    zoomTitle.TextColor3 = COLOR_HINT

    local currentLabel = makeLabel(ZM.page, "ZoomCurrent", "",
        UDim2.fromOffset(12, 102), UDim2.fromOffset(496, 18), 11)
    currentLabel.TextColor3 = COLOR_HINT

    local maxBox = Instance.new("TextBox")
    maxBox.Name = "ZoomMaxBox"
    maxBox.Position = UDim2.fromOffset(12, 126)
    maxBox.Size = UDim2.fromOffset(330, 38)
    maxBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
    maxBox.BorderSizePixel = 0
    maxBox.Font = Enum.Font.GothamBold
    maxBox.Text = ""
    maxBox.PlaceholderText = "Nhập max zoom (ví dụ 400)"
    maxBox.ClearTextOnFocus = false
    maxBox.TextColor3 = Color3.fromRGB(25, 30, 35)
    maxBox.TextSize = 15
    maxBox.Parent = ZM.page
    makeCorner(maxBox, UDim.new(0, 7))

    local applyBtn = makeButton(ZM.page, "ApplyMaxZoom", "ÁP DỤNG",
        UDim2.fromOffset(352, 126), UDim2.fromOffset(156, 38), COLOR_PLUS, 13)

    local resetBtn = makeButton(ZM.page, "ResetMaxZoom", "RESET MAX ZOOM",
        UDim2.fromOffset(12, 172), UDim2.fromOffset(496, 32), COLOR_NOCLIP_OFF, 12)

    local firstPersonBtn = makeButton(ZM.page, "UnlockFirstPerson", "",
        UDim2.fromOffset(12, 210), UDim2.fromOffset(496, 32), COLOR_NOCLIP_OFF, 12)

    local statusLabel = makeLabel(ZM.page, "VisualStatus",
        "FULLBRIGHT giúp nhìn rõ bản đồ; NO FOG xóa sương mù.",
        UDim2.fromOffset(12, 250), UDim2.fromOffset(496, 44), 10)
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextColor3 = COLOR_HINT
    statusLabel.TextWrapped = true

    local visualHint = makeLabel(ZM.page, "VisualHint",
        "Zoom: nhập max zoom rồi nhấn ÁP DỤNG. Góc nhìn thứ nhất: kéo zoom về sát.",
        UDim2.fromOffset(12, 306), UDim2.fromOffset(496, 44), 10)
    visualHint.Font = Enum.Font.Gotham
    visualHint.TextColor3 = COLOR_HINT
    visualHint.TextWrapped = true

    function ZM.setStatus(message)
        statusLabel.Text = message
    end

    function ZM.refresh()
        currentLabel.Text = string.format("Max zoom: %s | Min zoom: %s",
            tostring(player.CameraMaxZoomDistance), tostring(player.CameraMinZoomDistance))
        maxBox.Text = tostring(player.CameraMaxZoomDistance)
        firstPersonBtn.Text = ZM.firstPerson and "GÓC NHÌN THỨ NHẤT: ON" or "GÓC NHÌN THỨ NHẤT: OFF"
        firstPersonBtn.BackgroundColor3 = ZM.firstPerson and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end

    applyBtn.Activated:Connect(function()
        local number = tonumber(maxBox.Text)
        if not number then
            ZM.setStatus("Giá trị max zoom không hợp lệ.")
            return
        end
        number = math.clamp(number, 0.5, 100000)
        player.CameraMaxZoomDistance = number
        ZM.customMax = number
        ZM.setStatus("Đã đặt max zoom: " .. tostring(number))
        ZM.refresh()
    end)

    resetBtn.Activated:Connect(function()
        player.CameraMaxZoomDistance = ZM.originalMax
        ZM.customMax = nil
        ZM.setStatus("Đã khôi phục max zoom gốc: " .. tostring(ZM.originalMax))
        ZM.refresh()
    end)

    firstPersonBtn.Activated:Connect(function()
        ZM.firstPerson = not ZM.firstPerson
        player.CameraMinZoomDistance = ZM.firstPerson and 0.5 or ZM.originalMin
        ZM.setStatus(ZM.firstPerson
            and "Đã mở khóa góc nhìn thứ nhất: kéo zoom về sát để vào góc nhìn thứ nhất."
            or "Đã khôi phục min zoom gốc của game.")
        ZM.refresh()
    end)

    -- ===== FULLBRIGHT / NO FOG =====
    local saved = nil
    local atmosphere = nil
    local atmosphereDensity = nil
    local visualConnection = nil

    local function saveLighting()
        if saved then
            return
        end
        saved = {
            Brightness = Lighting.Brightness,
            Ambient = Lighting.Ambient,
            OutdoorAmbient = Lighting.OutdoorAmbient,
            GlobalShadows = Lighting.GlobalShadows,
            EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
            EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
            FogStart = Lighting.FogStart,
            FogEnd = Lighting.FogEnd,
            FogColor = Lighting.FogColor,
        }
    end

    local function findAtmosphere()
        if not atmosphere or not atmosphere.Parent then
            atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
            atmosphereDensity = atmosphere and atmosphere.Density or nil
        end
        return atmosphere
    end

    local function enforceFullbright()
        Lighting.Brightness = math.max(Lighting.Brightness, 3)
        Lighting.Ambient = Color3.fromRGB(210, 210, 210)
        Lighting.OutdoorAmbient = Color3.fromRGB(210, 210, 210)
        Lighting.GlobalShadows = false
        Lighting.EnvironmentDiffuseScale = 0
        Lighting.EnvironmentSpecularScale = 0
    end

    local function enforceNoFog()
        Lighting.FogStart = 0
        Lighting.FogEnd = 100000
        local currentAtmosphere = findAtmosphere()
        if currentAtmosphere then
            currentAtmosphere.Density = 0
        end
    end

    local function restoreFullbright()
        if not saved then
            return
        end
        Lighting.Brightness = saved.Brightness
        Lighting.Ambient = saved.Ambient
        Lighting.OutdoorAmbient = saved.OutdoorAmbient
        Lighting.GlobalShadows = saved.GlobalShadows
        Lighting.EnvironmentDiffuseScale = saved.EnvironmentDiffuseScale
        Lighting.EnvironmentSpecularScale = saved.EnvironmentSpecularScale
    end

    local function restoreNoFog()
        if not saved then
            return
        end
        Lighting.FogStart = saved.FogStart
        Lighting.FogEnd = saved.FogEnd
        Lighting.FogColor = saved.FogColor
        if atmosphere and atmosphere.Parent and atmosphereDensity then
            atmosphere.Density = atmosphereDensity
        end
    end

    local function updateVisualLoop()
        local active = VIS.Fullbright or VIS.NoFog
        if active and not visualConnection then
            local lastApply = 0
            visualConnection = RunService.Heartbeat:Connect(function()
                local now = os.clock()
                if now - lastApply < 0.1 then
                    return
                end
                lastApply = now

                if VIS.Fullbright then
                    enforceFullbright()
                end
                if VIS.NoFog then
                    enforceNoFog()
                end
            end)
        elseif not active and visualConnection then
            visualConnection:Disconnect()
            visualConnection = nil
        end
    end

    local function refreshVisualButtons()
        fullbrightBtn.Text = "FULLBRIGHT: " .. (VIS.Fullbright and "ON" or "OFF")
        fullbrightBtn.BackgroundColor3 = VIS.Fullbright and COLOR_FLY_ON or COLOR_NOCLIP_OFF
        noFogBtn.Text = "NO FOG: " .. (VIS.NoFog and "ON" or "OFF")
        noFogBtn.BackgroundColor3 = VIS.NoFog and COLOR_FLY_ON or COLOR_NOCLIP_OFF
    end

    function VIS.setFullbright(state)
        VIS.Fullbright = state == true
        if VIS.Fullbright then
            saveLighting()
            enforceFullbright()
        else
            restoreFullbright()
        end
        updateVisualLoop()
        refreshVisualButtons()
        ZM.setStatus(VIS.Fullbright and "Đã bật FULLBRIGHT." or "Đã tắt FULLBRIGHT.")
    end

    function VIS.setNoFog(state)
        VIS.NoFog = state == true
        if VIS.NoFog then
            saveLighting()
            enforceNoFog()
        else
            restoreNoFog()
        end
        updateVisualLoop()
        refreshVisualButtons()
        ZM.setStatus(VIS.NoFog and "Đã bật NO FOG." or "Đã tắt NO FOG.")
    end

    fullbrightBtn.Activated:Connect(function()
        VIS.setFullbright(not VIS.Fullbright)
    end)

    noFogBtn.Activated:Connect(function()
        VIS.setNoFog(not VIS.NoFog)
    end)

    function VIS.applyConfig(data)
        if type(data) ~= "table" then
            return
        end
        if type(data.fullbright) == "boolean" and data.fullbright ~= VIS.Fullbright then
            VIS.setFullbright(data.fullbright)
        end
        if type(data.noFog) == "boolean" and data.noFog ~= VIS.NoFog then
            VIS.setNoFog(data.noFog)
        end
    end

    function VIS.destroy()
        if VIS.Fullbright then
            VIS.setFullbright(false)
        end
        if VIS.NoFog then
            VIS.setNoFog(false)
        end
        if visualConnection then
            visualConnection:Disconnect()
            visualConnection = nil
        end
    end

    refreshVisualButtons()
    ZM.refresh()
end)()

SET.page = Instance.new("Frame")
SET.page.Name = "SettingPage"
SET.page.Position = UDim2.fromOffset(0, 120)
SET.page.Size = UDim2.fromOffset(520, 386)
SET.page.BackgroundTransparency = 1
SET.page.Visible = false
SET.page.Parent = main

local function makeSubPage(name)
    local page = Instance.new("Frame")
    page.Name = name
    page.Size = UDim2.fromOffset(520, 386)
    page.BackgroundTransparency = 1
    page.Visible = false
    page.Parent = SET.page
    return page
end
SET.configPage = makeSubPage("ConfigPage")
SET.infoPage = makeSubPage("InfoPage")

SET.subConfigBtn = makeButton(main, "SubConfig", "CONFIG", UDim2.fromOffset(14, 84), UDim2.fromOffset(250, 28), COLOR_TAB_ON, 9)
SET.subInfoBtn = makeButton(main, "SubInfo", "INFO", UDim2.fromOffset(270, 84), UDim2.fromOffset(236, 28), COLOR_TAB_OFF, 9)
SET.subConfigBtn.TextColor3 = COLOR_TEXT
SET.subInfoBtn.TextColor3 = COLOR_TEXT
SET.subConfigBtn.Visible = false
SET.subInfoBtn.Visible = false

function SET.showSub(name)
    SET.configPage.Visible = name == "CONFIG"
    SET.infoPage.Visible = name == "INFO"
    SET.subConfigBtn.BackgroundColor3 = name == "CONFIG" and COLOR_TAB_ON or COLOR_TAB_OFF
    SET.subInfoBtn.BackgroundColor3 = name == "INFO" and COLOR_TAB_ON or COLOR_TAB_OFF
    if name == "INFO" and SET.onInfoShown then
        SET.onInfoShown()
    end
end
SET.subConfigBtn.Activated:Connect(function() SET.showSub("CONFIG") end)
SET.subInfoBtn.Activated:Connect(function() SET.showSub("INFO") end)
SET.showSub("CONFIG")

makeLabel(SET.configPage, "SettingTitle", "CẤU HÌNH",
    UDim2.fromOffset(12, 10), UDim2.fromOffset(496, 22), 15)

SET.configNameBox = Instance.new("TextBox")
SET.configNameBox.Name = "ConfigName"
SET.configNameBox.Position = UDim2.fromOffset(12, 36)
SET.configNameBox.Size = UDim2.fromOffset(330, 34)
SET.configNameBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
SET.configNameBox.BorderSizePixel = 0
SET.configNameBox.Font = Enum.Font.Gotham
SET.configNameBox.Text = ""
SET.configNameBox.PlaceholderText = "Tên cấu hình..."
SET.configNameBox.ClearTextOnFocus = false
SET.configNameBox.TextColor3 = Color3.fromRGB(25, 30, 35)
SET.configNameBox.TextSize = 13
SET.configNameBox.Parent = SET.configPage
makeCorner(SET.configNameBox, UDim.new(0, 7))

SET.saveBtn = makeButton(SET.configPage, "SaveConfig", "LƯU CẤU HÌNH",
    UDim2.fromOffset(352, 36), UDim2.fromOffset(156, 34), COLOR_PLUS, 12)

makeLabel(SET.configPage, "ProfilesLabel", "CẤU HÌNH ĐÃ LƯU — bấm TẢI để áp dụng",
    UDim2.fromOffset(12, 78), UDim2.fromOffset(496, 18), 10).TextColor3 = COLOR_HINT

SET.profileList = Instance.new("ScrollingFrame")
SET.profileList.Name = "ProfileList"
SET.profileList.Position = UDim2.fromOffset(12, 98)
SET.profileList.Size = UDim2.fromOffset(496, 152)
SET.profileList.BackgroundColor3 = COLOR_LIST
SET.profileList.BorderSizePixel = 0
SET.profileList.CanvasSize = UDim2.new(0, 0, 0, 0)
SET.profileList.AutomaticCanvasSize = Enum.AutomaticSize.Y
SET.profileList.ScrollBarThickness = 5
SET.profileList.Parent = SET.configPage
makeCorner(SET.profileList, UDim.new(0, 8))

local profileLayout = Instance.new("UIListLayout")
profileLayout.SortOrder = Enum.SortOrder.LayoutOrder
profileLayout.Padding = UDim.new(0, 5)
profileLayout.Parent = SET.profileList

local profilePadding = Instance.new("UIPadding")
profilePadding.PaddingTop = UDim.new(0, 6)
profilePadding.PaddingLeft = UDim.new(0, 6)
profilePadding.PaddingRight = UDim.new(0, 6)
profilePadding.PaddingBottom = UDim.new(0, 6)
profilePadding.Parent = SET.profileList

local profileEmpty = makeLabel(SET.profileList, "Empty",
    "Chưa có cấu hình nào. Nhập tên rồi bấm LƯU CẤU HÌNH.",
    UDim2.fromOffset(2, 6), UDim2.new(1, -4, 0, 20), 10)
profileEmpty.Font = Enum.Font.Gotham
profileEmpty.TextColor3 = COLOR_HINT
profileEmpty.TextXAlignment = Enum.TextXAlignment.Center

SET.windowKeyBtn = makeButton(SET.configPage, "WindowKeyBind", "",
    UDim2.fromOffset(12, 260), UDim2.fromOffset(496, 32), COLOR_MINUS, 12)

SET.themeBtn = makeButton(SET.configPage, "ThemeButton", "ĐỔI THEME: MẶC ĐỊNH",
    UDim2.fromOffset(12, 298), UDim2.fromOffset(244, 30), COLOR_NOCLIP_OFF, 12)

SET.statusLabel = makeLabel(SET.configPage, "SettingStatus",
    "Cấu hình tự động tải khi mở script; cấu hình có tên được lưu riêng.",
    UDim2.fromOffset(12, 336), UDim2.fromOffset(496, 44), 10)
SET.statusLabel.Font = Enum.Font.Gotham
SET.statusLabel.TextColor3 = COLOR_HINT
SET.statusLabel.TextWrapped = true

-- ===== BẢNG XẾP HẠNG (GIỮ TAB ĐỂ XEM, ĐỌC TỪ leaderstats CỦA GAME) =====
local lbFrame = Instance.new("Frame")
lbFrame.Name = "LeaderboardOverlay"
lbFrame.AnchorPoint = Vector2.new(0.5, 0)
lbFrame.Position = UDim2.new(0.5, 0, 0, 60)
lbFrame.Size = UDim2.fromOffset(480, 360)
lbFrame.BackgroundColor3 = COLOR_BG
lbFrame.BorderSizePixel = 0
lbFrame.Visible = false
lbFrame.ZIndex = 40
lbFrame.Parent = gui
makeCorner(lbFrame, UDim.new(0, 10))

local lbStroke = Instance.new("UIStroke")
lbStroke.Color = COLOR_STROKE
lbStroke.Thickness = 1.5
lbStroke.Parent = lbFrame

local lbTitle = makeLabel(lbFrame, "LbTitle", "BẢNG XẾP HẠNG", UDim2.fromOffset(12, 8), UDim2.fromOffset(456, 20), 13)
lbTitle.TextXAlignment = Enum.TextXAlignment.Center

local lbHeader = Instance.new("Frame")
lbHeader.Name = "LbHeader"
lbHeader.Position = UDim2.fromOffset(12, 34)
lbHeader.Size = UDim2.fromOffset(456, 24)
lbHeader.BackgroundColor3 = COLOR_ROW
lbHeader.BorderSizePixel = 0
lbHeader.Parent = lbFrame
makeCorner(lbHeader, UDim.new(0, 6))

local lbScroll = Instance.new("ScrollingFrame")
lbScroll.Name = "LbRows"
lbScroll.Position = UDim2.fromOffset(12, 62)
lbScroll.Size = UDim2.fromOffset(456, 286)
lbScroll.BackgroundTransparency = 1
lbScroll.BorderSizePixel = 0
lbScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
lbScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
lbScroll.ScrollBarThickness = 4
lbScroll.Parent = lbFrame

local lbLayout = Instance.new("UIListLayout")
lbLayout.SortOrder = Enum.SortOrder.LayoutOrder
lbLayout.Padding = UDim.new(0, 3)
lbLayout.Parent = lbScroll

local function formatStatValue(v)
    if type(v) ~= "number" then
        return tostring(v)
    end
    if v ~= math.floor(v) then
        return string.format("%.2f", v)
    end
    local digits = string.format("%.0f", math.abs(v))
    digits = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    digits = digits:gsub("^,", "")
    return (v < 0 and "-" or "") .. digits
end

local function renderLeaderboard()
    for _, child in ipairs(lbScroll:GetChildren()) do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end
    for _, child in ipairs(lbHeader:GetChildren()) do
        if child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    local columns, seen, rows = {}, {}, {}
    for _, otherPlayer in ipairs(Players:GetPlayers()) do
        local values = {}
        local folder = otherPlayer:FindFirstChild("leaderstats")
        if folder then
            for _, stat in ipairs(folder:GetChildren()) do
                if stat:IsA("ValueBase") then
                    values[stat.Name] = stat.Value
                    if not seen[stat.Name] then
                        seen[stat.Name] = true
                        table.insert(columns, stat.Name)
                    end
                end
            end
        end
        table.insert(rows, { player = otherPlayer, values = values })
    end

    -- Sắp xếp theo cột đầu tiên (giảm dần), cột đầu không phải số thì sắp theo tên
    local firstColumn = columns[1]
    local function sortKey(row)
        local v = firstColumn and row.values[firstColumn]
        return type(v) == "number" and v or -math.huge
    end
    table.sort(rows, function(a, b)
        local ka, kb = sortKey(a), sortKey(b)
        if ka ~= kb then
            return ka > kb
        end
        return string.lower(a.player.DisplayName) < string.lower(b.player.DisplayName)
    end)

    local nameWidth = 170
    local statCount = #columns
    local colWidth = statCount > 0 and math.clamp(math.floor(270 / statCount), 60, 140) or 0
    local function statX(index)
        return nameWidth + (index - 1) * colWidth
    end

    lbTitle.Text = statCount > 0 and "BẢNG XẾP HẠNG" or "BẢNG XẾP HẠNG (game không có leaderstats)"

    local function headerLabel(name, x, width, text, align)
        local label = makeLabel(lbHeader, name, text, UDim2.fromOffset(x, 0), UDim2.fromOffset(width, 24), 11)
        label.TextColor3 = COLOR_HINT
        label.TextXAlignment = align
        return label
    end
    headerLabel("HdrName", 10, nameWidth - 12, "Tên", Enum.TextXAlignment.Left)
    for index, col in ipairs(columns) do
        headerLabel("Hdr_" .. col, statX(index), colWidth - 8, col, Enum.TextXAlignment.Right)
    end

    for index, row in ipairs(rows) do
        local rowFrame = Instance.new("Frame")
        rowFrame.Name = "Row_" .. row.player.Name
        rowFrame.Size = UDim2.new(1, -4, 0, 24)
        rowFrame.BackgroundColor3 = row.player == player and COLOR_CURRENT or COLOR_ROW
        rowFrame.BorderSizePixel = 0
        rowFrame.LayoutOrder = index
        rowFrame.Parent = lbScroll
        makeCorner(rowFrame, UDim.new(0, 6))

        local function cell(name, x, width, text, align)
            local label = makeLabel(rowFrame, name, text, UDim2.fromOffset(x, 0), UDim2.fromOffset(width, 24), 11)
            label.Font = Enum.Font.Gotham
            label.TextXAlignment = align
            return label
        end

        cell("Name", 8, nameWidth - 12, row.player.DisplayName, Enum.TextXAlignment.Left)
        for cIndex, col in ipairs(columns) do
            local v = row.values[col]
            cell("Col_" .. col, statX(cIndex), colWidth - 8,
                v ~= nil and formatStatValue(v) or "—", Enum.TextXAlignment.Right)
        end
    end
end

trackConnection(UserInputService.InputBegan:Connect(function(input)
    if input.KeyCode == Enum.KeyCode.Tab and not UserInputService:GetFocusedTextBox() then
        lbFrame.Visible = true
        renderLeaderboard()
    end
end))

trackConnection(UserInputService.InputEnded:Connect(function(input)
    if input.KeyCode == Enum.KeyCode.Tab then
        lbFrame.Visible = false
    end
end))

task.spawn(function()
    while not isDestroyed and gui.Parent do
        if lbFrame.Visible then
            renderLeaderboard()
        end
        task.wait(0.5)
    end
end)

-- ===== HỆ THỐNG (CHUYỂN TỪ TAB SYSTEM SANG SETTING) =====
local SYSTEM_TAB = {}
SYSTEM_TAB.page = Instance.new("Frame")
SYSTEM_TAB.page.Name = "SystemSection"
SYSTEM_TAB.page.Position = UDim2.fromOffset(0, 0)
SYSTEM_TAB.page.Size = UDim2.fromOffset(520, 386)
SYSTEM_TAB.page.BackgroundTransparency = 1
SYSTEM_TAB.page.Parent = SET.infoPage

;(function()
    local systemPage = SYSTEM_TAB.page

    makeLabel(systemPage, "SystemTitle", "HỆ THỐNG & PHIÊN GAME",
        UDim2.fromOffset(12, 10), UDim2.fromOffset(496, 22), 14)

    local gameCard = Instance.new("Frame")
    gameCard.Name = "GameInfoCard"
    gameCard.Position = UDim2.fromOffset(12, 38)
    gameCard.Size = UDim2.fromOffset(242, 132)
    gameCard.BackgroundColor3 = COLOR_LIST
    gameCard.BorderSizePixel = 0
    gameCard.Parent = systemPage
    makeCorner(gameCard, UDim.new(0, 8))

    local infoText = makeLabel(gameCard, "SessionInfoText", "",
        UDim2.fromOffset(10, 8), UDim2.fromOffset(222, 116), 11)
    infoText.Font = Enum.Font.Gotham
    infoText.TextWrapped = true
    infoText.TextYAlignment = Enum.TextYAlignment.Top

    local playerCard = Instance.new("Frame")
    playerCard.Name = "PlayerListCard"
    playerCard.Position = UDim2.fromOffset(266, 38)
    playerCard.Size = UDim2.fromOffset(242, 132)
    playerCard.BackgroundColor3 = COLOR_LIST
    playerCard.BorderSizePixel = 0
    playerCard.Parent = systemPage
    makeCorner(playerCard, UDim.new(0, 8))

    local playerTitle = makeLabel(playerCard, "PlayerListTitle", "Người chơi",
        UDim2.fromOffset(10, 6), UDim2.fromOffset(222, 18), 11)
    playerTitle.TextColor3 = COLOR_HINT

    local playerScroll = Instance.new("ScrollingFrame")
    playerScroll.Name = "PlayerList"
    playerScroll.Position = UDim2.fromOffset(6, 28)
    playerScroll.Size = UDim2.fromOffset(230, 98)
    playerScroll.BackgroundTransparency = 1
    playerScroll.BorderSizePixel = 0
    playerScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    playerScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    playerScroll.ScrollBarThickness = 4
    playerScroll.Parent = playerCard

    local playerLayout = Instance.new("UIListLayout")
    playerLayout.SortOrder = Enum.SortOrder.LayoutOrder
    playerLayout.Padding = UDim.new(0, 2)
    playerLayout.Parent = playerScroll

    local function refreshPlayerList()
        for _, child in ipairs(playerScroll:GetChildren()) do
            if child:IsA("TextLabel") then
                child:Destroy()
            end
        end

        local list = Players:GetPlayers()
        table.sort(list, function(a, b)
            return string.lower(a.DisplayName) < string.lower(b.DisplayName)
        end)

        for index, otherPlayer in ipairs(list) do
            local text = string.format("%s (@%s)", otherPlayer.DisplayName, otherPlayer.Name)
            if otherPlayer == player then
                text = text .. " (bạn)"
            end
            local row = makeLabel(playerScroll, "P_" .. otherPlayer.Name, text,
                UDim2.fromOffset(0, 0), UDim2.new(1, -6, 0, 16), 10)
            row.Font = Enum.Font.Gotham
            row.LayoutOrder = index
        end
        playerTitle.Text = string.format("Người chơi (%d)", #list)
    end

    local function updateSessionInfo()
        local jobIdText = (game.JobId and game.JobId ~= "") and game.JobId or "(Trống / Studio)"
        infoText.Text = string.format("Game: %s\nPlaceId: %s\nJobId: %s",
            tostring(gameName), tostring(game.PlaceId), jobIdText)
        refreshPlayerList()
    end
    updateSessionInfo()
    SET.onInfoShown = updateSessionInfo

    trackConnection(Players.PlayerAdded:Connect(function()
        if not isDestroyed and SET.infoPage.Visible then
            refreshPlayerList()
        end
    end))
    trackConnection(Players.PlayerRemoving:Connect(function()
        if not isDestroyed and SET.infoPage.Visible then
            task.defer(refreshPlayerList)
        end
    end))

    local copyJobBtn = makeButton(systemPage, "CopyJobId", "SAO CHÉP JOB ID",
        UDim2.fromOffset(12, 178), UDim2.fromOffset(496, 34), COLOR_MINUS, 12)

    local rejoinBtn = makeButton(systemPage, "RejoinServer", "REJOIN SERVER",
        UDim2.fromOffset(12, 218), UDim2.fromOffset(496, 40), COLOR_FLY_OFF, 14)

    local destroyBtn = makeButton(systemPage, "DestroyScript", "DESTROY SCRIPT",
        UDim2.fromOffset(12, 264), UDim2.fromOffset(496, 40), COLOR_CLOSE, 14)

    local systemStatus = makeLabel(systemPage, "SystemStatus",
        "Rejoin: vào lại đúng server hiện tại. Destroy Script: tắt mọi chức năng và xóa UI.",
        UDim2.fromOffset(12, 310), UDim2.fromOffset(496, 66), 10)
    systemStatus.Font = Enum.Font.Gotham
    systemStatus.TextColor3 = COLOR_HINT
    systemStatus.TextWrapped = true

    function SYSTEM_TAB.setStatus(msg)
        systemStatus.Text = msg
    end

    copyJobBtn.Activated:Connect(function()
        updateSessionInfo()
        local clip = setclipboard or toclipboard or (Clipboard and Clipboard.set)
        if type(clip) ~= "function" then
            SYSTEM_TAB.setStatus("Executor không hỗ trợ copy clipboard.")
            return
        end
        local job = (game.JobId and game.JobId ~= "") and game.JobId or tostring(game.PlaceId)
        local ok, err = pcall(clip, job)
        if ok then
            SYSTEM_TAB.setStatus("Đã sao chép: " .. job)
        else
            SYSTEM_TAB.setStatus("Không thể sao chép: " .. tostring(err))
        end
    end)

    rejoinBtn.Activated:Connect(function()
        rejoinServer(SYSTEM_TAB.setStatus)
    end)

    local destroyArmed = false
    local destroyToken = 0

    destroyBtn.Activated:Connect(function()
        if not destroyArmed then
            destroyArmed = true
            destroyToken += 1
            local currentToken = destroyToken
            destroyBtn.Text = "XÁC NHẬN HỦY SCRIPT? (BẤM LẠI)"
            SYSTEM_TAB.setStatus("Bấm lại DESTROY SCRIPT trong 4 giây để xác nhận gỡ hoàn toàn script.")
            task.delay(4, function()
                if destroyArmed and destroyToken == currentToken and not isDestroyed then
                    destroyArmed = false
                    destroyBtn.Text = "DESTROY SCRIPT"
                    SYSTEM_TAB.setStatus("Đã hủy thao tác Destroy Script.")
                end
            end)
            return
        end

        if destroyScript then
            destroyScript(true)
        end
    end)

    SYSTEM_TAB.refreshInfo = updateSessionInfo
end)()


function SET.setStatus(message)
    SET.statusLabel.Text = message
end

function SET.refresh()
    SET.windowKeyBtn.Text = "PHÍM MỞ/ĐÓNG POPUP: " .. keyLabel(SET.windowKey)
        .. (SET.capturing and "  (nhấn phím mới...)" or "")
    SET.windowKeyBtn.BackgroundColor3 = SET.capturing and COLOR_CLOSE or COLOR_MINUS
    hint.Text = "E: lên   Q: xuống   E gần vật: tương tác   " .. keyLabel(flyKey) .. ": bay   " .. keyLabel(SET.windowKey) .. ": ẩn/hiện"
end

;(function()
    -- Một file cấu hình dùng chung cho mọi game
    local profilesFile = "VHT_Profiles.json"
    local legacyProfilesFile = "VHT_Profiles_" .. tostring(game.PlaceId) .. ".json"
    local savedProfiles = {}

    local function persistProfiles()
        if not fileStorageAvailable then
            SET.setStatus("Executor không hỗ trợ lưu file; cấu hình chỉ giữ trong phiên này.")
            return false
        end

        local ok, err = pcall(function()
            fileWrite(profilesFile, HttpService:JSONEncode(savedProfiles))
        end)
        if not ok then
            SET.setStatus("Không thể ghi file cấu hình: " .. tostring(err))
            return false
        end
        return true
    end

    local function clearProfileRows()
        for _, child in ipairs(SET.profileList:GetChildren()) do
            if child:IsA("Frame") then
                child:Destroy()
            end
        end
    end

    local function renderProfiles()
        clearProfileRows()

        local names = {}
        for name in pairs(savedProfiles) do
            names[#names + 1] = name
        end

        table.sort(names, function(a, b)
            local timeA = tonumber(savedProfiles[a].savedAt) or 0
            local timeB = tonumber(savedProfiles[b].savedAt) or 0
            if timeA ~= timeB then
                return timeA > timeB
            end
            return a < b
        end)

        profileEmpty.Visible = #names == 0

        for index, name in ipairs(names) do
            local row = Instance.new("Frame")
            row.Name = "ProfileRow"
            row.Size = UDim2.new(1, 0, 0, 38)
            row.BackgroundColor3 = COLOR_ROW
            row.BorderSizePixel = 0
            row.LayoutOrder = index
            row.Parent = SET.profileList
            makeCorner(row, UDim.new(0, 6))

            local nameLabel = Instance.new("TextLabel")
            nameLabel.Name = "Name"
            nameLabel.Position = UDim2.fromOffset(8, 0)
            nameLabel.Size = UDim2.new(1, -152, 1, 0)
            nameLabel.BackgroundTransparency = 1
            nameLabel.Font = Enum.Font.Gotham
            nameLabel.TextSize = 11
            nameLabel.TextColor3 = COLOR_TEXT
            nameLabel.TextXAlignment = Enum.TextXAlignment.Left
            nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
            nameLabel.Text = name
            nameLabel.Parent = row

            local loadBtn = makeButton(row, "Load", "TẢI",
                UDim2.new(1, -146, 0.5, -12), UDim2.fromOffset(64, 24), COLOR_PLUS, 11)
            local deleteBtn = makeButton(row, "Delete", "XÓA",
                UDim2.new(1, -78, 0.5, -12), UDim2.fromOffset(64, 24), COLOR_CLOSE, 11)

            loadBtn.Activated:Connect(function()
                SET.applyProfile(name)
            end)

            deleteBtn.Activated:Connect(function()
                savedProfiles[name] = nil
                persistProfiles()
                renderProfiles()
                SET.setStatus("Đã xóa cấu hình: " .. name)
            end)
        end
    end

    local function loadProfiles()
        if not fileStorageAvailable then
            return
        end

        local function readProfileFile(path)
            local ok, data = pcall(function()
                if type(fileExists) == "function" and not fileExists(path) then
                    return {}
                end
                return HttpService:JSONDecode(fileRead(path))
            end)
            if ok and type(data) == "table" then
                return data
            end
            return {}
        end

        for name, config in pairs(readProfileFile(profilesFile)) do
            if type(name) == "string" and type(config) == "table" then
                savedProfiles[name] = config
            end
        end

        -- Chuyển cấu hình cũ (lưu theo từng game) vào file chung, không ghi đè cấu hình đã có
        local legacy = readProfileFile(legacyProfilesFile)
        local migrated = false
        for name, config in pairs(legacy) do
            if type(name) == "string" and type(config) == "table" and savedProfiles[name] == nil then
                savedProfiles[name] = config
                migrated = true
            end
        end
        if migrated then
            persistProfiles()
        end
    end

    function SET.applyProfile(name)
        local config = savedProfiles[name]
        if not config then
            SET.setStatus("Không tìm thấy cấu hình: " .. tostring(name))
            return
        end
        SET.applyConfig(config)
        SET.setStatus("Đã tải cấu hình: " .. name)
    end

    local pendingOverwrite = nil

    function SET.saveProfile()
        local name = SET.configNameBox.Text
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then
            local index = 1
            name = "Cấu hình " .. tostring(index)
            while savedProfiles[name] do
                index += 1
                name = "Cấu hình " .. tostring(index)
            end
        end

        if savedProfiles[name] and pendingOverwrite ~= name then
            pendingOverwrite = name
            SET.setStatus("Cấu hình \"" .. name .. "\" đã tồn tại. Bấm LƯU lần nữa trong 4 giây để ghi đè.")
            task.delay(4, function()
                if pendingOverwrite == name then
                    pendingOverwrite = nil
                    SET.setStatus("Đã hủy ghi đè cấu hình \"" .. name .. "\".")
                end
            end)
            return
        end
        pendingOverwrite = nil

        local config = SET.build()
        config.savedAt = os.time()
        savedProfiles[name] = config

        local ok = persistProfiles()
        if fileStorageAvailable then
            pcall(function()
                fileWrite(SET.file, HttpService:JSONEncode(config))
            end)
        end

        renderProfiles()
        SET.configNameBox.Text = ""
        SET.setStatus(ok and ("Đã lưu cấu hình: " .. name)
            or ("Đã lưu tạm trong phiên: " .. name))
    end

    function SET.reloadProfiles()
        savedProfiles = {}
        loadProfiles()
        renderProfiles()
    end

    SET.reloadProfiles()
end)()
function TABS.layout(groupName)
    local list = groupName and TABS.groups[groupName] or {}
    for _, btn in pairs(TABS.sub) do
        btn.Visible = false
    end
    local n = #list
    if n == 0 then
        return
    end
    local width = math.floor((492 - (n - 1) * 6) / n)
    for i, key in ipairs(list) do
        local btn = TABS.sub[key]
        btn.Visible = true
        btn.Size = UDim2.fromOffset(width, 28)
        btn.Position = UDim2.fromOffset(14 + (i - 1) * (width + 6), 84)
    end
end

local function showTab(tabName)
    flyPage.Visible = tabName == "FLY"
    MOVE.page.Visible = tabName == "MOVE"
    teleportPage.Visible = tabName == "TELEPORT"
    PLAYER_TAB.page.Visible = tabName == "PLAYER"
    Aim.Page.Visible = tabName == "AIM"
    ESP.Page.Visible = tabName == "ESP"
    ZM.page.Visible = tabName == "VISUAL"
    SERVER.page.Visible = tabName == "SERVER"
    SET.page.Visible = tabName == "SETTING"
    SET.subConfigBtn.Visible = tabName == "SETTING"
    SET.subInfoBtn.Visible = tabName == "SETTING"
    combatPage.Visible = tabName == "COMBAT"
    fpsPage.Visible = tabName == "FPS"

    local group = TABS.groupOf[tabName]
    if group ~= TABS.current then
        TABS.current = group
        TABS.layout(group)
    end

    for key, btn in pairs(TABS.sub) do
        btn.BackgroundColor3 = key == tabName and COLOR_TAB_ON or COLOR_TAB_OFF
    end
    for name, btn in pairs(TABS.groupBtn) do
        btn.BackgroundColor3 = name == group and COLOR_TAB_ON or COLOR_TAB_OFF
    end
    SET.tab.BackgroundColor3 = tabName == "SETTING" and COLOR_TAB_ON or COLOR_TAB_OFF

    if tabName == "SERVER" and not SERVER.isLoaded() then
        SERVER.load()
    elseif tabName == "PLAYER" then
        PLAYER_TAB.refreshPlayers()
    elseif tabName == "SETTING" and SYSTEM_TAB.refreshInfo then
        SYSTEM_TAB.refreshInfo()
    end
end

showTab("FLY")

toggle.Activated:Connect(toggleFlight)
noclipButton.Activated:Connect(toggleNoclip)
TABS.groupBtn.CHARACTER.Activated:Connect(function()
    if TABS.current ~= "CHARACTER" then showTab(TABS.groups.CHARACTER[1]) end
end)
TABS.groupBtn.GAME.Activated:Connect(function()
    if TABS.current ~= "GAME" then showTab(TABS.groups.GAME[1]) end
end)
flyTab.Activated:Connect(function() showTab("FLY") end)
moveTab.Activated:Connect(function() showTab("MOVE") end)
teleportTab.Activated:Connect(function() showTab("TELEPORT") end)
playerTab.Activated:Connect(function() showTab("PLAYER") end)
aimTab.Activated:Connect(function() showTab("AIM") end)
espTab.Activated:Connect(function() showTab("ESP") end)
ZM.tab.Activated:Connect(function() showTab("VISUAL") end)
serverTab.Activated:Connect(function() showTab("SERVER") end)
combatTab.Activated:Connect(function() showTab("COMBAT") end)
fpsTab.Activated:Connect(function() showTab("FPS") end)
SET.tab.Activated:Connect(function() showTab("SETTING") end)

trackConnection(UserInputService.InputBegan:Connect(function(input, processed)

    if SET.capturing and input.UserInputType == Enum.UserInputType.Keyboard then
        SET.capturing = false
        if input.KeyCode == Enum.KeyCode.Escape then
            SET.setStatus("Đã hủy gán phím popup.")
        elseif input.KeyCode == Enum.KeyCode.Delete then
            SET.windowKey = Enum.KeyCode.Unknown
            SET.setStatus("Đã bỏ gán phím popup.")
        elseif input.KeyCode ~= Enum.KeyCode.Unknown
            and not SET.reserved[input.KeyCode]
            and input.KeyCode ~= FC.key
            and input.KeyCode ~= Aim.ToggleKey
            and input.KeyCode ~= flyKey then
            SET.windowKey = input.KeyCode
            SET.setStatus("Đã gán phím popup: " .. keyLabel(SET.windowKey))
        else
            SET.setStatus("Phím này đang dùng cho chức năng khác. Hãy chọn phím khác.")
        end
        SET.refresh()
        return
    end

    if Aim.Capturing and input.UserInputType == Enum.UserInputType.Keyboard then
        Aim.Capturing = false
        if input.KeyCode == Enum.KeyCode.Escape then
            Aim.setStatus("Đã hủy gán phím Aim Assist.")
        elseif input.KeyCode == Enum.KeyCode.Delete then
            Aim.ToggleKey = Enum.KeyCode.Unknown
            Aim.setStatus("Đã bỏ gán phím Aim Assist.")
        elseif input.KeyCode ~= Enum.KeyCode.Unknown
            and not SET.reserved[input.KeyCode]
            and input.KeyCode ~= FC.key
            and input.KeyCode ~= SET.windowKey
            and input.KeyCode ~= flyKey then
            Aim.ToggleKey = input.KeyCode
            Aim.setStatus("Đã gán phím " .. keyLabel(Aim.ToggleKey) .. " để bật/tắt Aim Assist.")
        else
            Aim.setStatus("Phím này đang dùng cho chức năng khác. Hãy chọn phím khác.")
        end
        Aim.refreshButtons()
        return
    end

    if FC.capturing and input.UserInputType == Enum.UserInputType.Keyboard then
        if input.KeyCode == Enum.KeyCode.Escape then
            FC.capturing = false
            FC.refreshKeybind()
            setTeleportStatus("Đã hủy gán phím Free Cam.")
            return
        end

        if input.KeyCode == Enum.KeyCode.Delete then
            FC.key = Enum.KeyCode.Unknown
            FC.capturing = false
            FC.refreshKeybind()
            setTeleportStatus("Đã bỏ gán phím Free Cam.")
            return
        end

        local reservedKeys = {
            [Enum.KeyCode.W] = true,
            [Enum.KeyCode.A] = true,
            [Enum.KeyCode.S] = true,
            [Enum.KeyCode.D] = true,
            [Enum.KeyCode.E] = true,
            [Enum.KeyCode.Q] = true,
            [Enum.KeyCode.N] = true,
            [Enum.KeyCode.G] = true,
        }

        if input.KeyCode ~= Enum.KeyCode.Unknown
            and not reservedKeys[input.KeyCode]
            and input.KeyCode ~= SET.windowKey
            and input.KeyCode ~= Aim.ToggleKey
            and input.KeyCode ~= flyKey then
            FC.key = input.KeyCode
            FC.capturing = false
            FC.refreshKeybind()
            setTeleportStatus("Đã gán phím " .. keyLabel(FC.key) .. " để bật/tắt Free Cam.")
        else
            setTeleportStatus("Phím này đang được dùng cho chức năng khác. Hãy chọn phím khác.")
        end
        return
    end

    if flyCapturing and input.UserInputType == Enum.UserInputType.Keyboard then
        flyCapturing = false
        if input.KeyCode == Enum.KeyCode.Escape then
            hint.Text = "Đã hủy gán phím bay."
        elseif input.KeyCode == Enum.KeyCode.Delete then
            flyKey = Enum.KeyCode.Unknown
            hint.Text = "Đã bỏ gán phím bay."
        elseif input.KeyCode ~= Enum.KeyCode.Unknown
            and not SET.reserved[input.KeyCode]
            and input.KeyCode ~= FC.key
            and input.KeyCode ~= Aim.ToggleKey
            and input.KeyCode ~= SET.windowKey then
            flyKey = input.KeyCode
            hint.Text = "Đã gán phím bay: " .. keyLabel(flyKey)
        else
            hint.Text = "Phím này đang dùng cho chức năng khác. Hãy chọn phím khác."
        end
        refreshFlyKeyButton()
        return
    end

    if input.KeyCode == Enum.KeyCode.Escape and FC.enabled then
        stopFreecam(false)
        return
    end

    if processed or UserInputService:GetFocusedTextBox() then
        return
    end

    if input.KeyCode == Enum.KeyCode.Unknown then
        return
    end

    if input.KeyCode == FC.key then
        toggleFreecam()
    elseif input.KeyCode == flyKey then
        toggleFlight()
    elseif input.KeyCode == Enum.KeyCode.N then
        toggleNoclip()
    elseif input.KeyCode == Enum.KeyCode.G then
        ESP.setEnabled(not ESP.Enabled)
        ESP.refreshButtons()
    elseif input.KeyCode == Aim.ToggleKey then
        Aim.setEnabled(not Aim.Enabled)
    elseif input.KeyCode == SET.windowKey then
        toggleWindow()
    end
end))

destroyScript = function(animate)
    if isDestroyed then
        return
    end
    isDestroyed = true

    if FC.enabled then stopFreecam(false) end
    if flying then
        stopFlight()
    end

    setNoclip(false)
    ESP.Destroy()
    Aim.destroy()
    VIS.destroy()
    MOVE.stopSpeedMode(true)
    MOVE.destroy()
    PLAYER_TAB.destroy()
    destroyNewFeatures()
    disconnectAllConnections()

    if animate and windowOpen then
        windowOpen = false
        local tween = TweenService:Create(main, TWEEN_CLOSE, {
            Size = BUBBLE_SIZE,
            Position = bubble.Position,
        })
        tween.Completed:Once(function()
            if gui then
                gui:Destroy()
            end
        end)
        tween:Play()
    elseif gui then
        gui:Destroy()
    end
end

closeBtn.Activated:Connect(minimizeWindow)

trackConnection(player.CharacterAdded:Connect(function(newCharacter)
    if FC.enabled then stopFreecam(false) end
    if flying then
        stopFlight()
    end
    table.clear(noclipChanged)
    character = newCharacter
    humanoid = nil
    root = nil

    MOVE.onCharacterAdded(newCharacter)
    MOVE.onSpeedCharacterAdded(newCharacter)
end))

-- ===== THEME =====
local THEMES = {
    {
        name = "Mặc định",
        bg = Color3.fromRGB(28, 32, 42), list = Color3.fromRGB(40, 45, 56), row = Color3.fromRGB(50, 56, 70),
        stroke = Color3.fromRGB(80, 190, 170), text = Color3.fromRGB(240, 245, 250), hint = Color3.fromRGB(150, 160, 175),
        tabOff = Color3.fromRGB(70, 76, 92), tabOn = Color3.fromRGB(110, 150, 255),
        current = Color3.fromRGB(90, 96, 110),
        on = Color3.fromRGB(100, 235, 150), plus = Color3.fromRGB(120, 235, 170),
        minus = Color3.fromRGB(120, 190, 245), warn = Color3.fromRGB(255, 205, 85),
        close = Color3.fromRGB(245, 100, 100), off = Color3.fromRGB(150, 155, 165),
        input = Color3.fromRGB(245, 245, 245), inputText = Color3.fromRGB(25, 30, 35),
        join = Color3.fromRGB(85, 85, 255), noclipOn = Color3.fromRGB(90, 200, 255),
    },
    {
        name = "Tím đêm",
        bg = Color3.fromRGB(30, 22, 44), list = Color3.fromRGB(42, 32, 60), row = Color3.fromRGB(56, 44, 78),
        stroke = Color3.fromRGB(170, 110, 255), text = Color3.fromRGB(240, 235, 250), hint = Color3.fromRGB(170, 155, 190),
        tabOff = Color3.fromRGB(75, 62, 98), tabOn = Color3.fromRGB(150, 100, 240),
        current = Color3.fromRGB(88, 70, 118),
        on = Color3.fromRGB(175, 125, 255), plus = Color3.fromRGB(195, 160, 255),
        minus = Color3.fromRGB(150, 130, 240), warn = Color3.fromRGB(255, 190, 120),
        close = Color3.fromRGB(255, 110, 150), off = Color3.fromRGB(120, 110, 140),
        input = Color3.fromRGB(98, 84, 130), inputText = Color3.fromRGB(255, 255, 255),
        join = Color3.fromRGB(120, 100, 255), noclipOn = Color3.fromRGB(175, 125, 255),
    },
    {
        name = "Đỏ rượu",
        bg = Color3.fromRGB(34, 22, 26), list = Color3.fromRGB(48, 30, 36), row = Color3.fromRGB(62, 40, 48),
        stroke = Color3.fromRGB(230, 90, 110), text = Color3.fromRGB(250, 238, 240), hint = Color3.fromRGB(185, 160, 165),
        tabOff = Color3.fromRGB(84, 58, 66), tabOn = Color3.fromRGB(200, 70, 95),
        current = Color3.fromRGB(100, 66, 76),
        on = Color3.fromRGB(235, 105, 125), plus = Color3.fromRGB(245, 140, 155),
        minus = Color3.fromRGB(240, 130, 100), warn = Color3.fromRGB(255, 200, 110),
        close = Color3.fromRGB(255, 80, 100), off = Color3.fromRGB(130, 115, 120),
        input = Color3.fromRGB(116, 74, 86), inputText = Color3.fromRGB(255, 255, 255),
        join = Color3.fromRGB(200, 70, 95), noclipOn = Color3.fromRGB(235, 105, 125),
    },
    {
        name = "Xanh biển",
        bg = Color3.fromRGB(16, 28, 44), list = Color3.fromRGB(24, 40, 60), row = Color3.fromRGB(32, 52, 76),
        stroke = Color3.fromRGB(90, 200, 255), text = Color3.fromRGB(235, 245, 255), hint = Color3.fromRGB(150, 175, 195),
        tabOff = Color3.fromRGB(50, 70, 95), tabOn = Color3.fromRGB(60, 130, 220),
        current = Color3.fromRGB(50, 74, 102),
        on = Color3.fromRGB(90, 195, 255), plus = Color3.fromRGB(125, 210, 255),
        minus = Color3.fromRGB(80, 170, 240), warn = Color3.fromRGB(255, 215, 100),
        close = Color3.fromRGB(255, 110, 110), off = Color3.fromRGB(120, 140, 160),
        input = Color3.fromRGB(60, 92, 128), inputText = Color3.fromRGB(255, 255, 255),
        join = Color3.fromRGB(60, 130, 220), noclipOn = Color3.fromRGB(90, 195, 255),
    },
    {
        name = "Sáng",
        bg = Color3.fromRGB(240, 242, 246), list = Color3.fromRGB(225, 229, 236), row = Color3.fromRGB(210, 215, 225),
        stroke = Color3.fromRGB(60, 130, 200), text = Color3.fromRGB(25, 30, 40), hint = Color3.fromRGB(90, 100, 115),
        tabOff = Color3.fromRGB(190, 196, 208), tabOn = Color3.fromRGB(70, 120, 230),
        current = Color3.fromRGB(200, 206, 218),
        on = Color3.fromRGB(60, 120, 230), plus = Color3.fromRGB(80, 140, 235),
        minus = Color3.fromRGB(50, 110, 200), warn = Color3.fromRGB(230, 160, 40),
        close = Color3.fromRGB(220, 60, 60), off = Color3.fromRGB(150, 155, 165),
        input = Color3.fromRGB(245, 245, 245), inputText = Color3.fromRGB(25, 30, 35),
        join = Color3.fromRGB(70, 120, 230), noclipOn = Color3.fromRGB(60, 120, 230),
    },
}

local currentThemeIndex = 1
local activePalette = THEMES[1]

local function applyThemePalette(theme)
    local old = {
        bg = COLOR_BG, list = COLOR_LIST, row = COLOR_ROW, stroke = COLOR_STROKE,
        text = COLOR_TEXT, hint = COLOR_HINT, tabOff = COLOR_TAB_OFF, tabOn = COLOR_TAB_ON,
        current = COLOR_CURRENT, on = COLOR_FLY_ON, plus = COLOR_PLUS, minus = COLOR_MINUS,
        warn = COLOR_MIN, close = COLOR_CLOSE, off = COLOR_NOCLIP_OFF,
        input = activePalette.input, inputText = activePalette.inputText,
        join = COLOR_JOIN, noclipOn = COLOR_NOCLIP_ON,
    }

    COLOR_BG = theme.bg
    COLOR_LIST = theme.list
    COLOR_ROW = theme.row
    COLOR_STROKE = theme.stroke
    COLOR_TEXT = theme.text
    COLOR_HINT = theme.hint
    COLOR_TAB_OFF = theme.tabOff
    COLOR_TAB_ON = theme.tabOn
    COLOR_CURRENT = theme.current
    COLOR_FLY_ON = theme.on
    COLOR_PLUS = theme.plus
    COLOR_MINUS = theme.minus
    COLOR_MIN = theme.warn
    COLOR_FLY_OFF = theme.warn
    COLOR_CLOSE = theme.close
    COLOR_NOCLIP_OFF = theme.off
    COLOR_JOIN = theme.join
    COLOR_NOCLIP_ON = theme.noclipOn
    activePalette = theme

    local function mapBackground(c)
        if c == old.bg then return theme.bg end
        if c == old.list then return theme.list end
        if c == old.row then return theme.row end
        if c == old.current then return theme.current end
        if c == old.tabOff then return theme.tabOff end
        if c == old.tabOn then return theme.tabOn end
        if c == old.on then return theme.on end
        if c == old.plus then return theme.plus end
        if c == old.minus then return theme.minus end
        if c == old.warn then return theme.warn end
        if c == old.close then return theme.close end
        if c == old.off then return theme.off end
        if c == old.input then return theme.input end
        if c == old.join then return theme.join end
        if c == old.noclipOn then return theme.noclipOn end
        return nil
    end

    for _, inst in ipairs(gui:GetDescendants()) do
        if inst:IsA("GuiObject") and inst.BackgroundTransparency < 1 then
            local newColor = mapBackground(inst.BackgroundColor3)
            if newColor then
                inst.BackgroundColor3 = newColor
            end
        end
        if inst:IsA("TextBox") and inst.TextColor3 == old.inputText then
            inst.TextColor3 = theme.inputText
        elseif inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
            if inst.TextColor3 == old.text then
                inst.TextColor3 = theme.text
            elseif inst.TextColor3 == old.hint then
                inst.TextColor3 = theme.hint
            end
        end
        if inst:IsA("UIStroke") and inst.Color == old.stroke then
            inst.Color = theme.stroke
        end
    end
end

local function setTheme(index)
    currentThemeIndex = index
    local theme = THEMES[index]
    applyThemePalette(theme)
    SET.themeBtn.Text = "ĐỔI THEME: " .. theme.name:upper()
end

SET.themeBtn.Activated:Connect(function()
    local nextIndex = currentThemeIndex % #THEMES + 1
    setTheme(nextIndex)
    SET.setStatus("Đã đổi theme: " .. THEMES[nextIndex].name)
end)

-- ===== NGÔN NGỮ (TIẾNG VIỆT / TIẾNG ANH) =====
local VI_EN_PAIRS = {
    {"Hitbox chỉ phóng to người chơi khác. Anti-Void đưa bạn về chỗ đứng gần nhất khi rơi xuống vực.", "Hitbox only enlarges other players. Anti-Void returns you to the nearest safe spot when you fall into the void."},
    {"HITBOX CHỈ PHÓNG TO NGƯỜI CHƠI KHÁC. ANTI-VOID ĐƯA BẠN VỀ CHỖ ĐỨNG GẦN NHẤT KHI RƠI XUỐNG VỰC.", "HITBOX ONLY ENLARGES OTHER PLAYERS. ANTI-VOID RETURNS YOU TO THE NEAREST SAFE SPOT WHEN YOU FALL INTO THE VOID."},
    {"Rejoin: vào lại đúng server hiện tại. Destroy Script: tắt mọi chức năng và xóa UI.", "Rejoin: reconnect to this same server. Destroy Script: turn off all features and remove the UI."},
    {"REJOIN: VÀO LẠI ĐÚNG SERVER HIỆN TẠI. DESTROY SCRIPT: TẮT MỌI CHỨC NĂNG VÀ XÓA UI.", "REJOIN: RECONNECT TO THIS SAME SERVER. DESTROY SCRIPT: TURN OFF ALL FEATURES AND REMOVE THE UI."},
    {"Walk on Water: đi trên nước. Swim: bơi tự do (Space/E lên, Q/Ctrl xuống).", "Walk on Water: walk on water. Swim: free swim (Space/E up, Q/Ctrl down)."},
    {"WALK ON WATER: ĐI TRÊN NƯỚC. SWIM: BƠI TỰ DO (SPACE/E LÊN, Q/CTRL XUỐNG).", "WALK ON WATER: WALK ON WATER. SWIM: FREE SWIM (SPACE/E UP, Q/CTRL DOWN)."},
    {"Zoom: nhập max zoom rồi nhấn ÁP DỤNG. Góc nhìn thứ nhất: kéo zoom về sát.", "Zoom: enter max zoom and press APPLY. First person: pull the zoom in close."},
    {"ZOOM: NHẬP MAX ZOOM RỒI NHẤN ÁP DỤNG. GÓC NHÌN THỨ NHẤT: KÉO ZOOM VỀ SÁT.", "ZOOM: ENTER MAX ZOOM AND PRESS APPLY. FIRST PERSON: PULL THE ZOOM IN CLOSE."},
    {"Đã mở khóa góc nhìn thứ nhất: kéo zoom về sát để vào góc nhìn thứ nhất.", "First person unlocked: pull the zoom in close to enter first person."},
    {"ĐÃ MỞ KHÓA GÓC NHÌN THỨ NHẤT: KÉO ZOOM VỀ SÁT ĐỂ VÀO GÓC NHÌN THỨ NHẤT.", "FIRST PERSON UNLOCKED: PULL THE ZOOM IN CLOSE TO ENTER FIRST PERSON."},
    {"Inf Jump: nhảy trên không. Bunny Hop: giữ Space để tự nhảy và tăng đà.", "Inf Jump: jump in the air. Bunny Hop: hold Space to auto-jump and build speed."},
    {"INF JUMP: NHẢY TRÊN KHÔNG. BUNNY HOP: GIỮ SPACE ĐỂ TỰ NHẢY VÀ TĂNG ĐÀ.", "INF JUMP: JUMP IN THE AIR. BUNNY HOP: HOLD SPACE TO AUTO-JUMP AND BUILD SPEED."},
    {"Free Cam ON | WASD di chuyển, chuột xoay. ESC thoát không tele. Nhấn ", "Free Cam ON | WASD to move, mouse to rotate. ESC exits without teleport. Press "},
    {"FREE CAM ON | WASD DI CHUYỂN, CHUỘT XOAY. ESC THOÁT KHÔNG TELE. NHẤN ", "FREE CAM ON | WASD TO MOVE, MOUSE TO ROTATE. ESC EXITS WITHOUT TELEPORT. PRESS "},
    {"Bấm lại DESTROY SCRIPT trong 4 giây để xác nhận gỡ hoàn toàn script.", "Press DESTROY SCRIPT again within 4 seconds to confirm full removal."},
    {"BẤM LẠI DESTROY SCRIPT TRONG 4 GIÂY ĐỂ XÁC NHẬN GỠ HOÀN TOÀN SCRIPT.", "PRESS DESTROY SCRIPT AGAIN WITHIN 4 SECONDS TO CONFIRM FULL REMOVAL."},
    {"Cấu hình tự động tải khi mở script; cấu hình có tên được lưu riêng.", "Auto-loads when the script opens; named configs are saved separately."},
    {"CẤU HÌNH TỰ ĐỘNG TẢI KHI MỞ SCRIPT; CẤU HÌNH CÓ TÊN ĐƯỢC LƯU RIÊNG.", "AUTO-LOADS WHEN THE SCRIPT OPENS; NAMED CONFIGS ARE SAVED SEPARATELY."},
    {"Executor không hỗ trợ lưu file; điểm chỉ giữ đến khi thoát script.", "Executor does not support file saving; points are kept until the script exits."},
    {"EXECUTOR KHÔNG HỖ TRỢ LƯU FILE; ĐIỂM CHỈ GIỮ ĐẾN KHI THOÁT SCRIPT.", "EXECUTOR DOES NOT SUPPORT FILE SAVING; POINTS ARE KEPT UNTIL THE SCRIPT EXITS."},
    {"Executor không hỗ trợ lưu file; cấu hình chỉ giữ trong phiên này.", "Executor does not support file saving; config is kept this session only."},
    {"EXECUTOR KHÔNG HỖ TRỢ LƯU FILE; CẤU HÌNH CHỈ GIỮ TRONG PHIÊN NÀY.", "EXECUTOR DOES NOT SUPPORT FILE SAVING; CONFIG IS KEPT THIS SESSION ONLY."},
    {"G: bật/tắt ESP   |   CHECK VẬT CẢN: xanh = nhìn thấy, đỏ = bị che", "G: toggle ESP   |   OCCLUSION CHECK: green = visible, red = blocked"},
    {"G: BẬT/TẮT ESP   |   CHECK VẬT CẢN: XANH = NHÌN THẤY, ĐỎ = BỊ CHE", "G: TOGGLE ESP   |   OCCLUSION CHECK: GREEN = VISIBLE, RED = BLOCKED"},
    {"Chưa có điểm nào. Đứng tại vị trí muốn lưu rồi nhấn LƯU VỊ TRÍ.", "No points yet. Stand where you want and press SAVE POSITION."},
    {"CHƯA CÓ ĐIỂM NÀO. ĐỨNG TẠI VỊ TRÍ MUỐN LƯU RỒI NHẤN LƯU VỊ TRÍ.", "NO POINTS YET. STAND WHERE YOU WANT AND PRESS SAVE POSITION."},
    {"Phím này đang được dùng cho chức năng khác. Hãy chọn phím khác.", "This key is used by another function. Choose another key."},
    {"PHÍM NÀY ĐANG ĐƯỢC DÙNG CHO CHỨC NĂNG KHÁC. HÃY CHỌN PHÍM KHÁC.", "THIS KEY IS USED BY ANOTHER FUNCTION. CHOOSE ANOTHER KEY."},
    {"E: lên   Q: xuống   E gần vật: tương tác   RightShift: ẩn/hiện", "E: up   Q: down   E near object: interact   RightShift: hide/show"},
    {"E: LÊN   Q: XUỐNG   E GẦN VẬT: TƯƠNG TÁC   RIGHTSHIFT: ẨN/HIỆN", "E: UP   Q: DOWN   E NEAR OBJECT: INTERACT   RIGHTSHIFT: HIDE/SHOW"},
    {"Executor này không hỗ trợ setfpscap nên không thể mở khóa FPS.", "This executor does not support setfpscap, FPS unlock unavailable."},
    {"EXECUTOR NÀY KHÔNG HỖ TRỢ SETFPSCAP NÊN KHÔNG THỂ MỞ KHÓA FPS.", "THIS EXECUTOR DOES NOT SUPPORT SETFPSCAP, FPS UNLOCK UNAVAILABLE."},
    {"Đã tắt Free Cam nhưng không tìm thấy nhân vật để dịch chuyển.", "Free Cam off, but the character was not found to teleport."},
    {"ĐÃ TẮT FREE CAM NHƯNG KHÔNG TÌM THẤY NHÂN VẬT ĐỂ DỊCH CHUYỂN.", "FREE CAM OFF, BUT THE CHARACTER WAS NOT FOUND TO TELEPORT."},
    {"Phím này đang dùng cho chức năng khác. Hãy chọn phím khác.", "This key is used by another function. Choose another key."},
    {"PHÍM NÀY ĐANG DÙNG CHO CHỨC NĂNG KHÁC. HÃY CHỌN PHÍM KHÁC.", "THIS KEY IS USED BY ANOTHER FUNCTION. CHOOSE ANOTHER KEY."},
    {". Nếu game ghi đè WalkSpeed, script sẽ đặt lại mỗi frame.", ". If the game overrides WalkSpeed, the script resets it every frame."},
    {". NẾU GAME GHI ĐÈ WALKSPEED, SCRIPT SẼ ĐẶT LẠI MỖI FRAME.", ". IF THE GAME OVERRIDES WALKSPEED, THE SCRIPT RESETS IT EVERY FRAME."},
    {"Inf Jump ON: có thể nhấn Space nhảy liên tục trên không.", "Inf Jump ON: press Space to keep jumping in the air."},
    {"INF JUMP ON: CÓ THỂ NHẤN SPACE NHẢY LIÊN TỤC TRÊN KHÔNG.", "INF JUMP ON: PRESS SPACE TO KEEP JUMPING IN THE AIR."},
    {"Không có API file; điểm sẽ không được lưu sau khi thoát.", "No file API; points won't be saved after exit."},
    {"KHÔNG CÓ API FILE; ĐIỂM SẼ KHÔNG ĐƯỢC LƯU SAU KHI THOÁT.", "NO FILE API; POINTS WON'T BE SAVED AFTER EXIT."},
    {"Chọn người chơi bên trên rồi bấm TP để dịch chuyển tới.", "Select a player above and press TP to teleport."},
    {"CHỌN NGƯỜI CHƠI BÊN TRÊN RỒI BẤM TP ĐỂ DỊCH CHUYỂN TỚI.", "SELECT A PLAYER ABOVE AND PRESS TP TO TELEPORT."},
    {"Executor không hỗ trợ Drawing API, ESP không khả dụng", "Executor does not support the Drawing API, ESP unavailable"},
    {"EXECUTOR KHÔNG HỖ TRỢ DRAWING API, ESP KHÔNG KHẢ DỤNG", "EXECUTOR DOES NOT SUPPORT THE DRAWING API, ESP UNAVAILABLE"},
    {"Chưa có cấu hình nào. Nhập tên rồi bấm LƯU CẤU HÌNH.", "No configs yet. Enter a name and press SAVE CONFIG."},
    {"CHƯA CÓ CẤU HÌNH NÀO. NHẬP TÊN RỒI BẤM LƯU CẤU HÌNH.", "NO CONFIGS YET. ENTER A NAME AND PRESS SAVE CONFIG."},
    {" đã tồn tại. Bấm LƯU lần nữa trong 4 giây để ghi đè.", " already exists. Press SAVE again within 4 seconds to overwrite."},
    {" ĐÃ TỒN TẠI. BẤM LƯU LẦN NỮA TRONG 4 GIÂY ĐỂ GHI ĐÈ.", " ALREADY EXISTS. PRESS SAVE AGAIN WITHIN 4 SECONDS TO OVERWRITE."},
    {"FULLBRIGHT giúp nhìn rõ bản đồ; NO FOG xóa sương mù.", "FULLBRIGHT makes the map clearer; NO FOG removes fog."},
    {"FULLBRIGHT GIÚP NHÌN RÕ BẢN ĐỒ; NO FOG XÓA SƯƠNG MÙ.", "FULLBRIGHT MAKES THE MAP CLEARER; NO FOG REMOVES FOG."},
    {"Đã tắt chế độ tăng tốc và khôi phục tốc độ trước đó.", "Speed boost off and previous speed restored."},
    {"ĐÃ TẮT CHẾ ĐỘ TĂNG TỐC VÀ KHÔI PHỤC TỐC ĐỘ TRƯỚC ĐÓ.", "SPEED BOOST OFF AND PREVIOUS SPEED RESTORED."},
    {"Không tìm thấy nhân vật; hãy đợi nhân vật tải xong.", "Character not found; wait for it to load."},
    {"KHÔNG TÌM THẤY NHÂN VẬT; HÃY ĐỢI NHÂN VẬT TẢI XONG.", "CHARACTER NOT FOUND; WAIT FOR IT TO LOAD."},
    {"Aim Assist đã chuyển sang mục AIM trong nhóm GAME.", "Aim Assist moved to the AIM tab in GAME group."},
    {"AIM ASSIST ĐÃ CHUYỂN SANG MỤC AIM TRONG NHÓM GAME.", "AIM ASSIST MOVED TO THE AIM TAB IN GAME GROUP."},
    {"Chưa tìm thấy Humanoid. Hãy đợi nhân vật tải xong.", "Humanoid not found. Wait for the character to load."},
    {"CHƯA TÌM THẤY HUMANOID. HÃY ĐỢI NHÂN VẬT TẢI XONG.", "HUMANOID NOT FOUND. WAIT FOR THE CHARACTER TO LOAD."},
    {"Nhấn một phím để gán bật/tắt Free Cam. ESC để hủy.", "Press a key to bind the Free Cam toggle. ESC to cancel."},
    {"NHẤN MỘT PHÍM ĐỂ GÁN BẬT/TẮT FREE CAM. ESC ĐỂ HỦY.", "PRESS A KEY TO BIND THE FREE CAM TOGGLE. ESC TO CANCEL."},
    {"Đã tắt Free Cam và đưa nhân vật tới vị trí camera.", "Free Cam off and the character moved to the camera position."},
    {"ĐÃ TẮT FREE CAM VÀ ĐƯA NHÂN VẬT TỚI VỊ TRÍ CAMERA.", "FREE CAM OFF AND THE CHARACTER MOVED TO THE CAMERA POSITION."},
    {"Giá trị không hợp lệ. Hãy nhập số từ 0.1 đến 500.", "Invalid value. Enter a number from 0.1 to 500."},
    {"GIÁ TRỊ KHÔNG HỢP LỆ. HÃY NHẬP SỐ TỪ 0.1 ĐẾN 500.", "INVALID VALUE. ENTER A NUMBER FROM 0.1 TO 500."},
    {"Nhấn một phím để bật/tắt Aim Assist. ESC để hủy.", "Press a key to toggle Aim Assist. ESC to cancel."},
    {"NHẤN MỘT PHÍM ĐỂ BẬT/TẮT AIM ASSIST. ESC ĐỂ HỦY.", "PRESS A KEY TO TOGGLE AIM ASSIST. ESC TO CANCEL."},
    {"): WASD theo camera, Space/E lên, Q/Ctrl xuống.", "): WASD follows the camera, Space/E up, Q/Ctrl down."},
    {"): WASD THEO CAMERA, SPACE/E LÊN, Q/CTRL XUỐNG.", "): WASD FOLLOWS THE CAMERA, SPACE/E UP, Q/CTRL DOWN."},
    {"WASD di chuyển | E lên | Q xuống | Chuột xoay", "WASD move | E up | Q down | Mouse rotate"},
    {"WASD DI CHUYỂN | E LÊN | Q XUỐNG | CHUỘT XOAY", "WASD MOVE | E UP | Q DOWN | MOUSE ROTATE"},
    {"Walk on Water ON: có thể đi bộ trên mặt nước.", "Walk on Water ON: you can walk on water."},
    {"WALK ON WATER ON: CÓ THỂ ĐI BỘ TRÊN MẶT NƯỚC.", "WALK ON WATER ON: YOU CAN WALK ON WATER."},
    {" một lần. Nếu game tự ghi đè, hãy thử CÁCH 2.", " once. If the game overrides it, try METHOD 2."},
    {" MỘT LẦN. NẾU GAME TỰ GHI ĐÈ, HÃY THỬ CÁCH 2.", " ONCE. IF THE GAME OVERRIDES IT, TRY METHOD 2."},
    {"Aim Assist sẵn sàng. Giữ chuột phải để ngắm.", "Aim Assist ready. Hold right mouse to aim."},
    {"AIM ASSIST SẴN SÀNG. GIỮ CHUỘT PHẢI ĐỂ NGẮM.", "AIM ASSIST READY. HOLD RIGHT MOUSE TO AIM."},
    {"Chưa tìm thấy nhân vật. Hãy thử bật lại sau.", "Character not found. Try again later."},
    {"CHƯA TÌM THẤY NHÂN VẬT. HÃY THỬ BẬT LẠI SAU.", "CHARACTER NOT FOUND. TRY AGAIN LATER."},
    {"Nhấn phím mới để mở/đóng popup (ESC để hủy).", "Press a new key to open/close the popup (ESC to cancel)."},
    {"NHẤN PHÍM MỚI ĐỂ MỞ/ĐÓNG POPUP (ESC ĐỂ HỦY).", "PRESS A NEW KEY TO OPEN/CLOSE THE POPUP (ESC TO CANCEL)."},
    {"E: lên   Q: xuống   E gần vật: tương tác   ", "E: up   Q: down   E near object: interact   "},
    {"E: LÊN   Q: XUỐNG   E GẦN VẬT: TƯƠNG TÁC   ", "E: UP   Q: DOWN   E NEAR OBJECT: INTERACT   "},
    {"File điểm lưu bị lỗi hoặc không đọc được: ", "Saved points file is corrupted or unreadable: "},
    {"FILE ĐIỂM LƯU BỊ LỖI HOẶC KHÔNG ĐỌC ĐƯỢC: ", "SAVED POINTS FILE IS CORRUPTED OR UNREADABLE: "},
    {"Không có người chơi nào khác trong server.", "No other players in the server."},
    {"KHÔNG CÓ NGƯỜI CHƠI NÀO KHÁC TRONG SERVER.", "NO OTHER PLAYERS IN THE SERVER."},
    {"BẢNG XẾP HẠNG (game không có leaderstats)", "LEADERBOARD (game has no leaderstats)"},
    {"BẢNG XẾP HẠNG (GAME KHÔNG CÓ LEADERSTATS)", "LEADERBOARD (GAME HAS NO LEADERSTATS)"},
    {"DỊCH CHUYỂN TỚI NGƯỜI CHƠI (TP TO PLAYER)", "TELEPORT TO PLAYER (TP)"},
    {"Tốc độ Bunny Hop không hợp lệ (16 - 200).", "Invalid Bunny Hop speed (16 - 200)."},
    {"TỐC ĐỘ BUNNY HOP KHÔNG HỢP LỆ (16 - 200).", "INVALID BUNNY HOP SPEED (16 - 200)."},
    {"Chưa tìm thấy nhân vật để bật Free Cam.", "Character not found to enable Free Cam."},
    {"CHƯA TÌM THẤY NHÂN VẬT ĐỂ BẬT FREE CAM.", "CHARACTER NOT FOUND TO ENABLE FREE CAM."},
    {"Không thể lưu: nhân vật chưa tải xong.", "Cannot save: character not loaded yet."},
    {"KHÔNG THỂ LƯU: NHÂN VẬT CHƯA TẢI XONG.", "CANNOT SAVE: CHARACTER NOT LOADED YET."},
    {"Kích hoạt: luôn bật khi Aim Assist ON.", "Activate: always on while Aim Assist is ON."},
    {"KÍCH HOẠT: LUÔN BẬT KHI AIM ASSIST ON.", "ACTIVATE: ALWAYS ON WHILE AIM ASSIST IS ON."},
    {"Executor không hỗ trợ copy clipboard.", "Executor does not support clipboard copy."},
    {"EXECUTOR KHÔNG HỖ TRỢ COPY CLIPBOARD.", "EXECUTOR DOES NOT SUPPORT CLIPBOARD COPY."},
    {" điểm | Tự động lưu theo PlaceId này.", " points | Auto-saved for this PlaceId."},
    {" ĐIỂM | TỰ ĐỘNG LƯU THEO PLACEID NÀY.", " POINTS | AUTO-SAVED FOR THIS PLACEID."},
    {"CẤU HÌNH ĐÃ LƯU — bấm TẢI để áp dụng", "SAVED CONFIGS — press LOAD to apply"},
    {"CẤU HÌNH ĐÃ LƯU — BẤM TẢI ĐỂ ÁP DỤNG", "SAVED CONFIGS — PRESS LOAD TO APPLY"},
    {"Tốc độ Swim không hợp lệ (10 - 200).", "Invalid Swim speed (10 - 200)."},
    {"TỐC ĐỘ SWIM KHÔNG HỢP LỆ (10 - 200).", "INVALID SWIM SPEED (10 - 200)."},
    {"Đang kết nối lại server hiện tại...", "Reconnecting to this server..."},
    {"ĐANG KẾT NỐI LẠI SERVER HIỆN TẠI...", "RECONNECTING TO THIS SERVER..."},
    {"Đã khôi phục min zoom gốc của game.", "Original game min zoom restored."},
    {"ĐÃ KHÔI PHỤC MIN ZOOM GỐC CỦA GAME.", "ORIGINAL GAME MIN ZOOM RESTORED."},
    {"Executor không hỗ trợ HTTP request", "Executor does not support HTTP requests"},
    {"EXECUTOR KHÔNG HỖ TRỢ HTTP REQUEST", "EXECUTOR DOES NOT SUPPORT HTTP REQUESTS"},
    {"Không tìm thấy người chơi phù hợp.", "No matching players found."},
    {"KHÔNG TÌM THẤY NGƯỜI CHƠI PHÙ HỢP.", "NO MATCHING PLAYERS FOUND."},
    {"NƯỚC: ĐI TRÊN MẶT NƯỚC & BƠI TỰ DO", "WATER: WALK ON WATER & FREE SWIM"},
    {"Tìm theo tên hoặc DisplayName...", "Search by name or DisplayName..."},
    {"TÌM THEO TÊN HOẶC DISPLAYNAME...", "SEARCH BY NAME OR DISPLAYNAME..."},
    {"Không tìm thấy camera hiện tại.", "Current camera not found."},
    {"KHÔNG TÌM THẤY CAMERA HIỆN TẠI.", "CURRENT CAMERA NOT FOUND."},
    {"Nhân vật của bạn chưa sẵn sàng.", "Your character is not ready."},
    {"NHÂN VẬT CỦA BẠN CHƯA SẴN SÀNG.", "YOUR CHARACTER IS NOT READY."},
    {"bị giới hạn tốc độ, thử lại sau", "rate limited, try again later"},
    {"BỊ GIỚI HẠN TỐC ĐỘ, THỬ LẠI SAU", "RATE LIMITED, TRY AGAIN LATER"},
    {"Đã hủy thao tác Destroy Script.", "Destroy Script cancelled."},
    {"ĐÃ HỦY THAO TÁC DESTROY SCRIPT.", "DESTROY SCRIPT CANCELLED."},
    {"Giá trị max zoom không hợp lệ.", "Invalid max zoom value."},
    {"GIÁ TRỊ MAX ZOOM KHÔNG HỢP LỆ.", "INVALID MAX ZOOM VALUE."},
    {"Giữ chuột phải để hỗ trợ ngắm.", "Hold right mouse to assist aiming."},
    {"GIỮ CHUỘT PHẢI ĐỂ HỖ TRỢ NGẮM.", "HOLD RIGHT MOUSE TO ASSIST AIMING."},
    {"XÁC NHẬN HỦY SCRIPT? (BẤM LẠI)", "CONFIRM DESTROY SCRIPT? (PRESS AGAIN)"},
    {". Chọn một phương pháp để bật.", ". Choose a method to enable."},
    {". CHỌN MỘT PHƯƠNG PHÁP ĐỂ BẬT.", ". CHOOSE A METHOD TO ENABLE."},
    {"Đã mở khóa giới hạn FPS (999).", "FPS cap unlocked (999)."},
    {"ĐÃ MỞ KHÓA GIỚI HẠN FPS (999).", "FPS CAP UNLOCKED (999)."},
    {"Không thể ghi file cấu hình: ", "Could not write config file: "},
    {"KHÔNG THỂ GHI FILE CẤU HÌNH: ", "COULD NOT WRITE CONFIG FILE: "},
    {"Không đổi được giới hạn FPS: ", "Could not change FPS cap: "},
    {"KHÔNG ĐỔI ĐƯỢC GIỚI HẠN FPS: ", "COULD NOT CHANGE FPS CAP: "},
    {"Nhập tốc độ rồi nhấn ÁP DỤNG.", "Enter a speed and press APPLY."},
    {"NHẬP TỐC ĐỘ RỒI NHẤN ÁP DỤNG.", "ENTER A SPEED AND PRESS APPLY."},
    {"Không có server nào còn chỗ.", "No servers with room."},
    {"KHÔNG CÓ SERVER NÀO CÒN CHỖ.", "NO SERVERS WITH ROOM."},
    {"TỐC ĐỘ DI CHUYỂN (WALKSPEED)", "MOVE SPEED (WALKSPEED)"},
    {"Tốc độ Bunny Hop (16 - 200):", "Bunny Hop speed (16 - 200):"},
    {"TỐC ĐỘ BUNNY HOP (16 - 200):", "BUNNY HOP SPEED (16 - 200):"},
    {"Đang bật · Đã chặn kick AFK ", "On · Blocked AFK kicks: "},
    {"ĐANG BẬT · ĐÃ CHẶN KICK AFK ", "ON · BLOCKED AFK KICKS: "},
    {"FPS UNLOCKER & HIỂN THỊ FPS", "FPS UNLOCKER & FPS DISPLAY"},
    {"Đang tự động ngắm mục tiêu.", "Auto-aiming at target."},
    {"ĐANG TỰ ĐỘNG NGẮM MỤC TIÊU.", "AUTO-AIMING AT TARGET."},
    {"Đã hủy gán phím Aim Assist.", "Aim Assist bind cancelled."},
    {"ĐÃ HỦY GÁN PHÍM AIM ASSIST.", "AIM ASSIST BIND CANCELLED."},
    {"Đã khôi phục max zoom gốc: ", "Original max zoom restored: "},
    {"ĐÃ KHÔI PHỤC MAX ZOOM GỐC: ", "ORIGINAL MAX ZOOM RESTORED: "},
    {"Kích hoạt: giữ chuột phải.", "Activate: hold right mouse."},
    {"KÍCH HOẠT: GIỮ CHUỘT PHẢI.", "ACTIVATE: HOLD RIGHT MOUSE."},
    {"Nhập WalkSpeed (0.1 - 500)", "Enter WalkSpeed (0.1 - 500)"},
    {"NHẬP WALKSPEED (0.1 - 500)", "ENTER WALKSPEED (0.1 - 500)"},
    {"Số server hiển thị (1-100)", "Servers shown (1-100)"},
    {"SỐ SERVER HIỂN THỊ (1-100)", "SERVERS SHOWN (1-100)"},
    {"Đã chuyển sang tiếng Việt.", "Switched to Vietnamese."},
    {"ĐÃ CHUYỂN SANG TIẾNG VIỆT.", "SWITCHED TO VIETNAMESE."},
    {"). Giữ Space + di chuyển.", "). Hold Space + move."},
    {"). GIỮ SPACE + DI CHUYỂN.", "). HOLD SPACE + MOVE."},
    {"CHỐNG TREO MÁY (ANTI-AFK)", "ANTI-IDLE (ANTI-AFK)"},
    {"Giá trị không hợp lệ cho ", "Invalid value for "},
    {"GIÁ TRỊ KHÔNG HỢP LỆ CHO ", "INVALID VALUE FOR "},
    {"Không thể đặt WalkSpeed: ", "Could not set WalkSpeed: "},
    {"KHÔNG THỂ ĐẶT WALKSPEED: ", "COULD NOT SET WALKSPEED: "},
    {"Không tìm thấy cấu hình: ", "Config not found: "},
    {"KHÔNG TÌM THẤY CẤU HÌNH: ", "CONFIG NOT FOUND: "},
    {"Người chơi đã rời server.", "Player left the server."},
    {"NGƯỜI CHƠI ĐÃ RỜI SERVER.", "PLAYER LEFT THE SERVER."},
    {"Nhập max zoom (ví dụ 400)", "Enter max zoom (e.g. 400)"},
    {"NHẬP MAX ZOOM (VÍ DỤ 400)", "ENTER MAX ZOOM (E.G. 400)"},
    {"Đã hủy gán phím Free Cam.", "Free Cam bind cancelled."},
    {"ĐÃ HỦY GÁN PHÍM FREE CAM.", "FREE CAM BIND CANCELLED."},
    {"Đã đặt tốc độ Bunny Hop: ", "Bunny Hop speed set: "},
    {"ĐÃ ĐẶT TỐC ĐỘ BUNNY HOP: ", "BUNNY HOP SPEED SET: "},
    {"Đã chuyển sang tiếng Anh.", "Switched to English."},
    {"ĐÃ CHUYỂN SANG TIẾNG ANH.", "SWITCHED TO ENGLISH."},
    {"Đã lưu tạm trong phiên: ", "Saved for this session only: "},
    {"ĐÃ LƯU TẠM TRONG PHIÊN: ", "SAVED FOR THIS SESSION ONLY: "},
    {"Đã hủy ghi đè cấu hình ", "Overwrite cancelled for config "},
    {"ĐÃ HỦY GHI ĐÈ CẤU HÌNH ", "OVERWRITE CANCELLED FOR CONFIG "},
    {"Giữ chuột phải để ngắm.", "Hold right mouse to aim."},
    {"GIỮ CHUỘT PHẢI ĐỂ NGẮM.", "HOLD RIGHT MOUSE TO AIM."},
    {"NHẢY VÔ HẠN & BUNNY HOP", "INF JUMP & BUNNY HOP"},
    {"Tên điểm dịch chuyển...", "Teleport point name..."},
    {"TÊN ĐIỂM DỊCH CHUYỂN...", "TELEPORT POINT NAME..."},
    {"Tốc độ Swim (10 - 200):", "Swim speed (10 - 200):"},
    {"TỐC ĐỘ SWIM (10 - 200):", "SWIM SPEED (10 - 200):"},
    {"(không ghi được file).", "(could not write file)."},
    {"(KHÔNG GHI ĐƯỢC FILE).", "(COULD NOT WRITE FILE)."},
    {"để bật/tắt Aim Assist.", "to toggle Aim Assist."},
    {"ĐỂ BẬT/TẮT AIM ASSIST.", "TO TOGGLE AIM ASSIST."},
    {"để tắt và dịch chuyển.", "to turn off and teleport."},
    {"ĐỂ TẮT VÀ DỊCH CHUYỂN.", "TO TURN OFF AND TELEPORT."},
    {"DỊCH CHUYỂN & FREE CAM", "TELEPORT & FREE CAM"},
    {"GÓC NHÌN THỨ NHẤT: OFF", "FIRST PERSON: OFF"},
    {"không đọc được dữ liệu", "could not read data"},
    {"KHÔNG ĐỌC ĐƯỢC DỮ LIỆU", "COULD NOT READ DATA"},
    {"Đã hủy gán phím popup.", "Popup key bind cancelled."},
    {"ĐÃ HỦY GÁN PHÍM POPUP.", "POPUP KEY BIND CANCELLED."},
    {"chưa spawn trong map.", "not spawned in map yet."},
    {"CHƯA SPAWN TRONG MAP.", "NOT SPAWNED IN MAP YET."},
    {" người chơi hiển thị.", " players shown."},
    {" NGƯỜI CHƠI HIỂN THỊ.", " PLAYERS SHOWN."},
    {"Bunny Hop ON (tốc độ ", "Bunny Hop ON (speed "},
    {"BUNNY HOP ON (TỐC ĐỘ ", "BUNNY HOP ON (SPEED "},
    {"CÁCH 1: ĐẶT WALKSpeed", "METHOD 1: SET WALKSPEED"},
    {"CÁCH 1: ĐẶT WALKSPEED", "METHOD 1: SET WALKSPEED"},
    {"CÁCH 2: GIỮ WALKSpeed", "METHOD 2: HOLD WALKSPEED"},
    {"CÁCH 2: GIỮ WALKSPEED", "METHOD 2: HOLD WALKSPEED"},
    {"GÓC NHÌN THỨ NHẤT: ON", "FIRST PERSON: ON"},
    {"HỆ THỐNG & PHIÊN GAME", "SYSTEM & GAME SESSION"},
    {"Khoảng cách tối thiểu", "Min distance"},
    {"KHOẢNG CÁCH TỐI THIỂU", "MIN DISTANCE"},
    {"NHẤN PHÍM MUỐN GÁN...", "PRESS THE KEY TO BIND..."},
    {"SẮP XẾP: GẦN ĐẦY → ÍT", "SORT: MOST FULL → LEAST"},
    {"để bật/tắt Free Cam.", "to toggle Free Cam."},
    {"ĐỂ BẬT/TẮT FREE CAM.", "TO TOGGLE FREE CAM."},
    {"Dự đoán trước (giây)", "Prediction (seconds)"},
    {"DỰ ĐOÁN TRƯỚC (GIÂY)", "PREDICTION (SECONDS)"},
    {"Không thể ghi file: ", "Could not write file: "},
    {"KHÔNG THỂ GHI FILE: ", "COULD NOT WRITE FILE: "},
    {"Không thể sao chép: ", "Could not copy: "},
    {"KHÔNG THỂ SAO CHÉP: ", "COULD NOT COPY: "},
    {"PHÍM MỞ/ĐÓNG POPUP: ", "POPUP KEY: "},
    {"Trạng thái: Đang tắt", "Status: Off"},
    {"TRẠNG THÁI: ĐANG TẮT", "STATUS: OFF"},
    {"Đang bật giữ tốc độ ", "Holding speed "},
    {"ĐANG BẬT GIỮ TỐC ĐỘ ", "HOLDING SPEED "},
    {"Đã cập nhật tốc độ: ", "Speed updated: "},
    {"ĐÃ CẬP NHẬT TỐC ĐỘ: ", "SPEED UPDATED: "},
    {"Đã dịch chuyển tới: ", "Teleported to: "},
    {"ĐÃ DỊCH CHUYỂN TỚI: ", "TELEPORTED TO: "},
    {"Đã dịch chuyển đến: ", "Teleported to: "},
    {"ĐÃ DỊCH CHUYỂN ĐẾN: ", "TELEPORTED TO: "},
    {"Đã đặt tốc độ Swim: ", "Swim speed set: "},
    {"ĐÃ ĐẶT TỐC ĐỘ SWIM: ", "SWIM SPEED SET: "},
    {"Kích thước hitbox: ", "Hitbox size: "},
    {"KÍCH THƯỚC HITBOX: ", "HITBOX SIZE: "},
    {"SẮP XẾP: ÍT → NHIỀU", "SORT: FEWEST → MOST"},
    {"Teleport thất bại: ", "Teleport failed: "},
    {"TELEPORT THẤT BẠI: ", "TELEPORT FAILED: "},
    {"Đã gán phím popup: ", "Popup key bound: "},
    {"ĐÃ GÁN PHÍM POPUP: ", "POPUP KEY BOUND: "},
    {"Đã đặt WalkSpeed = ", "WalkSpeed set to "},
    {"ĐÃ ĐẶT WALKSPEED = ", "WALKSPEED SET TO "},
    {"(nhấn phím mới...)", "(press new key...)"},
    {"(NHẤN PHÍM MỚI...)", "(PRESS NEW KEY...)"},
    {"(giữ danh sách cũ)", "(keep old list)"},
    {"(GIỮ DANH SÁCH CŨ)", "(KEEP OLD LIST)"},
    {"FOV (bán kính, px)", "FOV (radius, px)"},
    {"FOV (BÁN KÍNH, PX)", "FOV (RADIUS, PX)"},
    {"KIỂM TRA VẬT CẢN: ", "OCCLUSION CHECK: "},
    {"Khoảng cách tối đa", "Max distance"},
    {"KHOẢNG CÁCH TỐI ĐA", "MAX DISTANCE"},
    {"Kiểm tra vật cản: ", "Occlusion check: "},
    {"Đã bật FULLBRIGHT.", "FULLBRIGHT on."},
    {"ĐÃ BẬT FULLBRIGHT.", "FULLBRIGHT ON."},
    {"Đã lưu mức tốc độ ", "Saved speed level "},
    {"ĐÃ LƯU MỨC TỐC ĐỘ ", "SAVED SPEED LEVEL "},
    {"Đã tắt FULLBRIGHT.", "FULLBRIGHT off."},
    {"ĐÃ TẮT FULLBRIGHT.", "FULLBRIGHT OFF."},
    {"Ưu tiên mục tiêu: ", "Target priority: "},
    {"ƯU TIÊN MỤC TIÊU: ", "TARGET PRIORITY: "},
    {"Rejoin thất bại: ", "Rejoin failed: "},
    {"REJOIN THẤT BẠI: ", "REJOIN FAILED: "},
    {"Đã lưu cấu hình: ", "Config saved: "},
    {"ĐÃ LƯU CẤU HÌNH: ", "CONFIG SAVED: "},
    {"Đã lưu tạm điểm: ", "Point saved temporarily: "},
    {"ĐÃ LƯU TẠM ĐIỂM: ", "POINT SAVED TEMPORARILY: "},
    {"Đã tải cấu hình: ", "Config loaded: "},
    {"ĐÃ TẢI CẤU HÌNH: ", "CONFIG LOADED: "},
    {"Đã xóa cấu hình: ", "Config deleted: "},
    {"ĐÃ XÓA CẤU HÌNH: ", "CONFIG DELETED: "},
    {"Đã đặt max zoom: ", "Max zoom set: "},
    {"ĐÃ ĐẶT MAX ZOOM: ", "MAX ZOOM SET: "},
    {"(Trống / Studio)", "(Empty / Studio)"},
    {"(TRỐNG / STUDIO)", "(EMPTY / STUDIO)"},
    {"Free Cam đã tắt.", "Free Cam turned off."},
    {"FREE CAM ĐÃ TẮT.", "FREE CAM TURNED OFF."},
    {"Swim ON (tốc độ ", "Swim ON (speed "},
    {"SWIM ON (TỐC ĐỘ ", "SWIM ON (SPEED "},
    {"không có dữ liệu", "no data"},
    {"KHÔNG CÓ DỮ LIỆU", "NO DATA"},
    {"request thất bại", "request failed"},
    {"REQUEST THẤT BẠI", "REQUEST FAILED"},
    {"Đang teleport...", "Teleporting..."},
    {"ĐANG TELEPORT...", "TELEPORTING..."},
    {" | Phương pháp: ", " | Method: "},
    {" | PHƯƠNG PHÁP: ", " | METHOD: "},
    {"Đối tượng ngắm: ", "Aim target: "},
    {"ĐỐI TƯỢNG NGẮM: ", "AIM TARGET: "},
    {"Độ mượt (1 - 30)", "Smoothness (1 - 30)"},
    {"ĐỘ MƯỢT (1 - 30)", "SMOOTHNESS (1 - 30)"},
    {" server gần đầy", " server nearly full"},
    {" SERVER GẦN ĐẦY", " SERVER NEARLY FULL"},
    {"Bỏ qua đồng đội", "Ignore teammates"},
    {"BỎ QUA ĐỒNG ĐỘI", "IGNORE TEAMMATES"},
    {"COMBAT & BẢO VỆ", "COMBAT & PROTECTION"},
    {"DI CHUYỂN & BAY", "MOVE & FLY"},
    {" server còn chỗ", " servers with room"},
    {" SERVER CÒN CHỖ", " SERVERS WITH ROOM"},
    {"PHÍM FREE CAM: ", "FREE CAM KEY: "},
    {"SAO CHÉP JOB ID", "COPY JOB ID"},
    {"Tên cấu hình...", "Config name..."},
    {"TÊN CẤU HÌNH...", "CONFIG NAME..."},
    {"Tốc độ free cam", "Free cam speed"},
    {"TỐC ĐỘ FREE CAM", "FREE CAM SPEED"},
    {"(nhấn phím...)", "(press key...)"},
    {"(NHẤN PHÍM...)", "(PRESS KEY...)"},
    {"FPS hiện tại: ", "Current FPS: "},
    {"FPS HIỆN TẠI: ", "CURRENT FPS: "},
    {"GIỮ CHUỘT PHẢI", "HOLD RIGHT MOUSE"},
    {"HIỂN THỊ FPS: ", "SHOW FPS: "},
    {"PHÍM BẬT/TẮT: ", "TOGGLE KEY: "},
    {"Teleport lỗi: ", "Teleport error: "},
    {"TELEPORT LỖI: ", "TELEPORT ERROR: "},
    {"Vùng chết (px)", "Dead zone (px)"},
    {"VÙNG CHẾT (PX)", "DEAD ZONE (PX)"},
    {"quét chưa đủ: ", "scan incomplete: "},
    {"QUÉT CHƯA ĐỦ: ", "SCAN INCOMPLETE: "},
    {"Đang hiển thị ", "Showing "},
    {"ĐANG HIỂN THỊ ", "SHOWING "},
    {"Đã bật NO FOG.", "NO FOG on."},
    {"ĐÃ BẬT NO FOG.", "NO FOG ON."},
    {"Tắt để trả về ", "Turn off to restore "},
    {"TẮT ĐỂ TRẢ VỀ ", "TURN OFF TO RESTORE "},
    {"Đã tắt NO FOG.", "NO FOG off."},
    {"ĐÃ TẮT NO FOG.", "NO FOG OFF."},
    {"Đã đổi theme: ", "Theme changed: "},
    {"ĐÃ ĐỔI THEME: ", "THEME CHANGED: "},
    {"BẢNG XẾP HẠNG", "LEADERBOARD"},
    {"CHECK VẬT CẢN", "OCCLUSION CHECK"},
    {"Giữ WalkSpeed", "Hold WalkSpeed"},
    {"GIỮ WALKSPEED", "HOLD WALKSPEED"},
    {"MÁU THẤP NHẤT", "LOWEST HEALTH"},
    {"TP thất bại: ", "TP failed: "},
    {"TP THẤT BẠI: ", "TP FAILED: "},
    {"Đã lưu điểm: ", "Point saved: "},
    {"ĐÃ LƯU ĐIỂM: ", "POINT SAVED: "},
    {"Đã sao chép: ", "Copied: "},
    {"ĐÃ SAO CHÉP: ", "COPIED: "},
    {"Đã xóa điểm: ", "Point deleted: "},
    {"ĐÃ XÓA ĐIỂM: ", "POINT DELETED: "},
    {"LƯU CẤU HÌNH", "SAVE CONFIG"},
    {"không rõ lỗi", "unknown error"},
    {"KHÔNG RÕ LỖI", "UNKNOWN ERROR"},
    {" người chơi.", " players."},
    {" NGƯỜI CHƠI.", " PLAYERS."},
    {"Đang quét...", "Scanning..."},
    {"ĐANG QUÉT...", "SCANNING..."},
    {"Đã gán phím ", "Bound key "},
    {"ĐÃ GÁN PHÍM ", "BOUND KEY "},
    {"Đã sẵn sàng!", "Ready!"},
    {"ĐÃ SẴN SÀNG!", "READY!"},
    {"KHOẢNG CÁCH", "DISTANCE"},
    {"KÍCH HOẠT: ", "ACTIVATE: "},
    {"ĐIỂM NGẮM: ", "AIM POINT: "},
    {"Đang ngắm: ", "Aiming: "},
    {"ĐANG NGẮM: ", "AIMING: "},
    {"Điểm ngắm: ", "Aim point: "},
    {"Đặt một lần", "Set once"},
    {"ĐẶT MỘT LẦN", "SET ONCE"},
    {"ĐỐI TƯỢNG: ", "TARGET: "},
    {"ĐỔI THEME: ", "CHANGE THEME: "},
    {"CHỈ PLAYER", "PLAYERS ONLY"},
    {"Chưa spawn", "Not spawned"},
    {"CHƯA SPAWN", "NOT SPAWNED"},
    {"LƯU VỊ TRÍ", "SAVE POSITION"},
    {"Mốc (1-30)", "Level (1-30)"},
    {"MỐC (1-30)", "LEVEL (1-30)"},
    {"Người chơi", "Players"},
    {"NGƯỜI CHƠI", "PLAYERS"},
    {"VÒNG FOV: ", "FOV CIRCLE: "},
    {"Vòng FOV: ", "FOV circle: "},
    {": ẩn/hiện", ": hide/show"},
    {": ẨN/HIỆN", ": HIDE/SHOW"},
    {"Cấu hình ", "Config "},
    {"CẤU HÌNH ", "CONFIG "},
    {"Hiển thị ", "Showing "},
    {"HIỂN THỊ ", "SHOWING "},
    {"Xanh biển", "Ocean Blue"},
    {"XANH BIỂN", "OCEAN BLUE"},
    {"ĐANG QUÉT", "SCANNING"},
    {"Đang ngắm", "Aiming"},
    {"ĐANG NGẮM", "AIMING"},
    {" server (", " servers ("},
    {" SERVER (", " SERVERS ("},
    {"ƯU TIÊN: ", "PRIORITY: "},
    {"Chưa tải", "Not loaded"},
    {"CHƯA TẢI", "NOT LOADED"},
    {"CẤU HÌNH", "CONFIG"},
    {"GẦN NHẤT", "NEAREST"},
    {"HIỆN TẠI", "CURRENT"},
    {"HÌNH ẢNH", "IMAGE"},
    {"LUÔN BẬT", "ALWAYS ON"},
    {"Mặc định", "Default"},
    {"MẶC ĐỊNH", "DEFAULT"},
    {"ít người", "few players"},
    {"ÍT NGƯỜI", "FEW PLAYERS"},
    {"Đã spawn", "Spawned"},
    {"ĐÃ SPAWN", "SPAWNED"},
    {"CHỈ NPC", "NPCS ONLY"},
    {"GẦN TÂM", "NEAR CENTER"},
    {"LÀM MỚI", "REFRESH"},
    {"Tím đêm", "Purple Night"},
    {"TÍM ĐÊM", "PURPLE NIGHT"},
    {"TỰ ĐỘNG", "AUTO"},
    {"gần đầy", "nearly full"},
    {"GẦN ĐẦY", "NEARLY FULL"},
    {"ÁP DỤNG", "APPLY"},
    {"Đã lưu ", "Saved "},
    {"ĐÃ LƯU ", "SAVED "},
    {"Đỏ rượu", "Wine Red"},
    {"ĐỎ RƯỢU", "WINE RED"},
    {"(bạn)", "(you)"},
    {"(BẠN)", "(YOU)"},
    {"Lỗi: ", "Error: "},
    {"LỖI: ", "ERROR: "},
    {"XƯƠNG", "SKELETON"},
    {"Điểm ", "Point "},
    {"ĐIỂM ", "POINT "},
    {"Mốc ", "Level "},
    {"MỐC ", "LEVEL "},
    {"Sáng", "Light"},
    {"SÁNG", "LIGHT"},
    {"THÂN", "TORSO"},
    {" lần", " times"},
    {" LẦN", " TIMES"},
    {"còn ", ""},
    {"CÒN ", ""},
    {" chỗ", " slots left"},
    {" CHỖ", " SLOTS LEFT"},
    {"MÁU", "HEALTH"},
    {"TÊN", "NAME"},
    {"TẢI", "LOAD"},
    {"XÓA", "DELETE"},
    {"ĐẦU", "HEAD"},
    {"ĐẾN", "TO"},
}

local currentLanguage = "vi"
local i18nBusy = false

local function plainReplace(s, from, to)
    local parts, start = {}, 1
    while true do
        local i, j = string.find(s, from, start, true)
        if not i then
            break
        end
        table.insert(parts, string.sub(s, start, i - 1))
        table.insert(parts, to)
        start = j + 1
    end
    table.insert(parts, string.sub(s, start))
    return table.concat(parts)
end

local function translateToEnglish(s)
    local out = s
    for _, pair in ipairs(VI_EN_PAIRS) do
        out = plainReplace(out, pair[1], pair[2])
    end
    return out
end

local function localizedProps(inst)
    if inst:IsA("TextBox") then
        return { "Text", "PlaceholderText" }
    end
    if inst:IsA("TextLabel") or inst:IsA("TextButton") then
        return { "Text" }
    end
    return nil
end

local function i18nOnChange(inst, prop)
    if i18nBusy or inst:GetAttribute("NoTranslate") then
        return
    end
    if prop == "Text" and inst:IsA("TextBox") and inst:IsFocused() then
        return
    end
    local value = inst[prop]
    if type(value) ~= "string" or value == "" then
        return
    end
    inst:SetAttribute("VI_" .. prop, value)
    if currentLanguage == "en" then
        local translated = translateToEnglish(value)
        if translated ~= value then
            i18nBusy = true
            inst[prop] = translated
            i18nBusy = false
        end
    end
end

local function i18nAttach(inst)
    local props = localizedProps(inst)
    if not props then
        return
    end
    for _, prop in ipairs(props) do
        inst:GetPropertyChangedSignal(prop):Connect(function()
            i18nOnChange(inst, prop)
        end)
        i18nOnChange(inst, prop)
    end
end

function setLanguage(lang)
    local target = lang == "en" and "en" or "vi"
    if target == currentLanguage then
        return
    end
    currentLanguage = target

    for _, inst in ipairs(gui:GetDescendants()) do
        local props = localizedProps(inst)
        if props and not inst:GetAttribute("NoTranslate") then
            for _, prop in ipairs(props) do
                if target == "en" then
                    i18nOnChange(inst, prop)
                else
                    local viValue = inst:GetAttribute("VI_" .. prop)
                    if viValue then
                        i18nBusy = true
                        inst[prop] = viValue
                        i18nBusy = false
                    end
                end
            end
        end
    end

    SET.langBtn.Text = currentLanguage == "en" and "LANGUAGE: ENGLISH" or "NGÔN NGỮ: TIẾNG VIỆT"
end

SET.langBtn = makeButton(SET.configPage, "LangButton", "NGÔN NGỮ: TIẾNG VIỆT",
    UDim2.fromOffset(264, 298), UDim2.fromOffset(244, 30), COLOR_NOCLIP_OFF, 12)
SET.langBtn:SetAttribute("NoTranslate", true)

SET.langBtn.Activated:Connect(function()
    setLanguage(currentLanguage == "vi" and "en" or "vi")
    SET.setStatus(currentLanguage == "en" and "Đã chuyển sang tiếng Anh." or "Đã chuyển sang tiếng Việt.")
end)

trackConnection(gui.DescendantAdded:Connect(i18nAttach))
for _, inst in ipairs(gui:GetDescendants()) do
    i18nAttach(inst)
end

function SET.build()
    return {
        esp = ESP.Enabled,
        espBoxes = ESP.Boxes,
        espSkeleton = ESP.Skeleton,
        espNames = ESP.Names,
        espDistance = ESP.Distance,
        espHealth = ESP.Health,
        espTracers = ESP.Tracers,
        espTeamCheck = ESP.TeamCheck,
        espOcclusion = ESP.OcclusionCheck,
        espMaxDistance = ESP.MaxDistance,
        fullbright = VIS.Fullbright,
        noFog = VIS.NoFog,
        noclip = noclip,
        speedMode = MOVE.getSpeedMode(),
        walkSpeed = MOVE.getRequestedWalkSpeed(),
        infJump = MOVE.infJump,
        bunnyHop = MOVE.bhop,
        bhopSpeed = MOVE.bhopSpeed,
        walkOnWater = MOVE.waterWalk,
        swim = MOVE.swim,
        swimSpeed = MOVE.swimSpeed,
        antiAfk = PLAYER_TAB.antiAfk,
        windowKey = SET.windowKey.Name,
        freecamKey = FC.key.Name,
        flyKey = flyKey.Name,
        freecamSpeed = FC.speedBox.Text,
        firstPerson = ZM.firstPerson,
        maxZoom = ZM.customMax,
        aimEnabled = Aim.Enabled,
        aimMode = Aim.Mode,
        aimFOV = Aim.FOV,
        aimSmoothness = Aim.Smoothness,
        aimMaxDistance = Aim.MaxDistance,
        aimMinDistance = Aim.MinDistance,
        aimPrediction = Aim.Prediction,
        aimDeadzone = Aim.Deadzone,
        aimTargetPart = Aim.TargetPart,
        aimPriority = Aim.Priority,
        aimVisibilityCheck = Aim.VisibilityCheck,
        aimTeamCheck = Aim.TeamCheck,
        aimShowCircle = Aim.ShowCircle,
        aimActivateMode = Aim.ActivateMode,
        aimToggleKey = Aim.ToggleKey.Name,
        flySpeedLevel = speedLevel,
        theme = THEMES[currentThemeIndex].name,
        language = currentLanguage,
        combatHitbox = COMBAT.hitbox,
        combatHitboxSize = COMBAT.hitboxSize,
        combatAntiVoid = COMBAT.antiVoid,
        combatGodMode = COMBAT.godMode,
        fpsUnlock = FPSM.unlocked,
        fpsDisplay = FPSM.display,
        serverMaxDisplay = maxDisplay,
        serverSortAscending = sortAscending,
    }
end

function SET.applyConfig(data)
    if type(data) ~= "table" then
        return
    end

    if type(data.windowKey) == "string" and Enum.KeyCode[data.windowKey] then
        SET.windowKey = Enum.KeyCode[data.windowKey]
    end
    if type(data.freecamKey) == "string" and Enum.KeyCode[data.freecamKey] then
        FC.key = Enum.KeyCode[data.freecamKey]
        FC.refreshKeybind()
    end
    if type(data.flyKey) == "string" and Enum.KeyCode[data.flyKey] then
        flyKey = Enum.KeyCode[data.flyKey]
        refreshFlyKeyButton()
    end
    if data.freecamSpeed ~= nil then
        FC.speedBox.Text = tostring(data.freecamSpeed)
    end
    if type(data.walkSpeed) == "number" then
        MOVE.setRequestedWalkSpeed(data.walkSpeed)
    end
    if type(data.bhopSpeed) == "number" then
        MOVE.setBhopSpeed(data.bhopSpeed)
    end
    if type(data.swimSpeed) == "number" then
        MOVE.setSwimSpeed(data.swimSpeed)
    end
    if type(data.infJump) == "boolean" then
        MOVE.setInfJump(data.infJump)
    end
    if type(data.bunnyHop) == "boolean" then
        MOVE.setBhop(data.bunnyHop)
    end
    if type(data.walkOnWater) == "boolean" then
        MOVE.setWaterWalk(data.walkOnWater)
    end
    if type(data.swim) == "boolean" then
        MOVE.setSwim(data.swim)
    end
    if type(data.antiAfk) == "boolean" then
        PLAYER_TAB.setAntiAfk(data.antiAfk)
    end
    if type(data.noclip) == "boolean" then
        setNoclip(data.noclip)
    end
    if type(data.esp) == "boolean" then
        ESP.setEnabled(data.esp)
    end
    if type(data.espBoxes) == "boolean" then
        ESP.Boxes = data.espBoxes
    end
    if type(data.espSkeleton) == "boolean" then
        ESP.Skeleton = data.espSkeleton
    end
    if type(data.espNames) == "boolean" then
        ESP.Names = data.espNames
    end
    if type(data.espDistance) == "boolean" then
        ESP.Distance = data.espDistance
    end
    if type(data.espHealth) == "boolean" then
        ESP.Health = data.espHealth
    end
    if type(data.espTracers) == "boolean" then
        ESP.Tracers = data.espTracers
    end
    if type(data.espTeamCheck) == "boolean" then
        ESP.TeamCheck = data.espTeamCheck
    end
    if type(data.espOcclusion) == "boolean" then
        ESP.OcclusionCheck = data.espOcclusion
    end
    if type(data.espMaxDistance) == "number" then
        ESP.MaxDistance = math.clamp(data.espMaxDistance, 50, 5000)
    end
    ESP.refreshButtons()
    if type(data.language) == "string" then
        setLanguage(data.language)
    end
    if type(data.theme) == "string" then
        for index, theme in ipairs(THEMES) do
            if theme.name == data.theme then
                setTheme(index)
                break
            end
        end
    end
    if type(data.flySpeedLevel) == "number" then
        setSpeed(data.flySpeedLevel)
    end
    if type(data.combatHitboxSize) == "number" then
        COMBAT.setHitboxSize(data.combatHitboxSize)
    end
    if type(data.combatHitbox) == "boolean" then
        COMBAT.setHitbox(data.combatHitbox)
    end
    if type(data.combatAntiVoid) == "boolean" then
        COMBAT.setAntiVoid(data.combatAntiVoid)
    end
    if type(data.combatGodMode) == "boolean" then
        COMBAT.setGodMode(data.combatGodMode)
    end
    if type(data.fpsDisplay) == "boolean" then
        FPSM.setDisplay(data.fpsDisplay)
    end
    if type(data.fpsUnlock) == "boolean" then
        FPSM.setUnlocked(data.fpsUnlock)
    end
    if type(data.serverMaxDisplay) == "number" then
        setMaxDisplay(data.serverMaxDisplay)
    end
    if type(data.serverSortAscending) == "boolean" then
        sortAscending = data.serverSortAscending
        updateSortButton()
    end
    Aim.applyConfig(data)
    VIS.applyConfig(data)

    if type(data.firstPerson) == "boolean" then
        ZM.firstPerson = data.firstPerson
        player.CameraMinZoomDistance = ZM.firstPerson and 0.5 or ZM.originalMin
    end
    if type(data.maxZoom) == "number" then
        ZM.customMax = data.maxZoom
        player.CameraMaxZoomDistance = data.maxZoom
    end
    if data.speedMode == "direct" or data.speedMode == "loop" then
        local mode = data.speedMode
        if MOVE.getSpeedMode() ~= mode then
            task.spawn(function()
                if not player.Character then
                    player.CharacterAdded:Wait()
                end
                local hum = player.Character and player.Character:WaitForChild("Humanoid", 10)
                if hum then
                    MOVE.setSpeedMode(mode)
                end
            end)
        end
    else
        MOVE.stopSpeedMode(true)
    end

    SET.refresh()
    ZM.refresh()
end

function SET.load()
    if not fileStorageAvailable then
        return
    end

    local ok, data = pcall(function()
        if type(fileExists) == "function" and not fileExists(SET.file) then
            return nil
        end
        return HttpService:JSONDecode(fileRead(SET.file))
    end)

    if ok and type(data) == "table" then
        SET.applyConfig(data)
    end
end

SET.windowKeyBtn.Activated:Connect(function()
    SET.capturing = true
    SET.refresh()
    SET.setStatus("Nhấn phím mới để mở/đóng popup (ESC để hủy).")
end)


SET.saveBtn.Activated:Connect(SET.saveProfile)

SET.load()
SET.refresh()
ZM.refresh()
