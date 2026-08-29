-- Infinite Stamina (standalone)
-- Place as a LocalScript (PlayerScripts / StarterPlayerScripts / StarterCharacterScripts / PlayerGui) as appropriate.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
if not player then
    warn("inf_stam: No LocalPlayer found; script should run as a LocalScript.")
    return
end

-- Config / names (change if your game uses different names)
local EVENTS_FOLDER_NAME = "Events"          -- ReplicatedStorage.Events
local SPRINT_EVENT_NAME = "SprintEvent"     -- RemoteEvent used in original script
local SCREEN_GUI_NAME = "ScreenGui"         -- name of ScreenGui in PlayerGui that contains MobileRun
local MOBILE_RUN_NAME = "MobileRun"         -- name of mobile sprint button inside the ScreenGui
local KM_SPEED_ATTRIBUTE = "KM_MAX_PLAYER_SPEED"

-- Internal state
local serversidesprint = false
local updateEnabled = false
local walkspeed_backup = 0
local loopTask = nil

-- Helpers
local function safeGetEventsFolder()
    local ok, folder = pcall(function()
        return ReplicatedStorage:WaitForChild(EVENTS_FOLDER_NAME)
    end)
    return ok and folder or nil
end

local function waitForSprintEvent()
    local folder = safeGetEventsFolder()
    if not folder then
        warn("inf_stam: Events folder not found in ReplicatedStorage")
        return nil
    end
    local ok, ev = pcall(function() return folder:WaitForChild(SPRINT_EVENT_NAME) end)
    return ok and ev or nil
end

local function getPlayerGuiScreen()
    local pg = player:WaitForChild("PlayerGui")
    local sg = pg:FindFirstChild(SCREEN_GUI_NAME)
    return sg
end

local function getCharacter()
    return player.Character or player.CharacterAdded:Wait()
end

local function getHumanoidAndStats(char)
    if not char then return nil, nil end
    local humanoid = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid")
    local stats = char:FindFirstChild("Stats")
    return humanoid, stats
end

local function getMaxSpeed()
    local ok, val = pcall(function() return player:GetAttribute(KM_SPEED_ATTRIBUTE) end)
    if ok and type(val) == "number" then
        return val
    end
    return nil
end

-- Start a background task that enforces walk speed while updateEnabled is true.
local function startSpeedLoop(humanoid, sprintingValueObj)
    if loopTask then return end
    loopTask = task.spawn(function()
        while updateEnabled do
            local maxSpeed = getMaxSpeed()
            if maxSpeed and humanoid and humanoid.Parent then
                pcall(function()
                    humanoid.WalkSpeed = maxSpeed
                end)
            end
            if sprintingValueObj then
                pcall(function() sprintingValueObj.Value = updateEnabled end)
            end
            task.wait(0.03)
        end
        loopTask = nil
    end)
end

local function enablelooprunspeed(humanoid, sprintingValueObj)
    updateEnabled = true
    local maxSpeed = getMaxSpeed()
    if maxSpeed and humanoid then
        pcall(function() humanoid.WalkSpeed = maxSpeed end)
    end
    if sprintingValueObj then
        pcall(function() sprintingValueObj.Value = updateEnabled end)
    end
    startSpeedLoop(humanoid, sprintingValueObj)
    -- debug
    -- print("inf_stam: enabled")
end

local function disablelooprunspeed(humanoid, sprintingValueObj)
    updateEnabled = false
    -- restore backup only if server is not forcing sprint
    if walkspeed_backup ~= 0 and serversidesprint == false and humanoid then
        pcall(function() humanoid.WalkSpeed = walkspeed_backup end)
    end
    if sprintingValueObj then
        pcall(function() sprintingValueObj.Value = updateEnabled end)
    end
    -- debug
    -- print("inf_stam: disabled")
end

-- Wiring for one character
local function bindCharacter(char)
    local humanoid, stats = getHumanoidAndStats(char)
    if not humanoid or not stats then
        warn("inf_stam: couldn't find Humanoid or Stats on character")
        return
    end

    local sprintingValueObj = stats:FindFirstChild("Sprinting")

    -- preserve existing walkspeed
    walkspeed_backup = humanoid.WalkSpeed or 0

    local sprintEvent = waitForSprintEvent()
    if sprintEvent then
        -- When server fires OnClientEvent: treat as server-driven sprint (original script set serversidesprint=false in handler)
        sprintEvent.OnClientEvent:Connect(function(arg1)
            -- original AbstractLite sets serversidesprint = false here and then enables
            serversidesprint = false
            walkspeed_backup = humanoid.WalkSpeed or walkspeed_backup
            enablelooprunspeed(humanoid, sprintingValueObj)
        end)
    end

    -- Mobile GUI button
    local screengui = getPlayerGuiScreen()
    if screengui then
        local mobileRun = screengui:FindFirstChild(MOBILE_RUN_NAME)
        if mobileRun and mobileRun:IsA("GuiObject") then
            mobileRun.Activated:Connect(function()
                local label = mobileRun:FindFirstChild("TextLabel")
                local currentText = label and label.Text or ""
                if currentText == "SPRINT: OFF" then
                    if label then label.Text = "SPRINT: ON" end
                    if mobileRun:IsA("ImageButton") then
                        mobileRun.Image = "rbxassetid://11866539249"
                    end
                    if sprintEvent then
                        pcall(function() sprintEvent:FireServer(true) end)
                    end
                    serversidesprint = true
                    if screengui:FindFirstChild("SprintIcon") then
                        screengui.SprintIcon.Visible = false
                    end
                    enablelooprunspeed(humanoid, sprintingValueObj)
                    return
                end
                disablelooprunspeed(humanoid, sprintingValueObj)
                if label then label.Text = "SPRINT: OFF" end
                if mobileRun:IsA("ImageButton") then
                    mobileRun.Image = "rbxassetid://11866517702"
                end
                if screengui:FindFirstChild("SprintIcon") then
                    screengui.SprintIcon.Visible = false
                end
                if sprintEvent then
                    pcall(function() sprintEvent:FireServer(false) end)
                end
                serversidesprint = false
            end)
        end
    end

    -- Gamepad/keyboard (ButtonR1)
    local isProcessed = false
    UserInputService.InputBegan:Connect(function(inputObj, gameProcessedEvent)
        if gameProcessedEvent then return end
        if inputObj.KeyCode == Enum.KeyCode.ButtonR1 then
            if isProcessed then return end
            enablelooprunspeed(humanoid, sprintingValueObj)
            serversidesprint = true
            isProcessed = true
        end
    end)

    UserInputService.InputEnded:Connect(function(inputObj, gameProcessedEvent)
        if gameProcessedEvent then return end
        if inputObj.KeyCode == Enum.KeyCode.ButtonR1 then
            disablelooprunspeed(humanoid, sprintingValueObj)
            if sprintEvent then
                pcall(function() sprintEvent:FireServer(false) end)
            end
            serversidesprint = false
            isProcessed = false
        end
    end)
end

-- Setup on current and future characters
local function onCharacterReady(char)
    -- small delay to let Stats/Humanoid appear
    if not char then return end
    if not char.Parent then return end
    bindCharacter(char)
end

if player.Character then
    onCharacterReady(player.Character)
end
player.CharacterAdded:Connect(onCharacterReady)

-- Print debug
-- print("inf_stam: loaded")
