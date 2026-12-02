-- Future Rig - F3X / Fork3X prototype
-- Uses the same SyncAPI pattern as the user's existing F3X screen script.
-- Run only in games where you are permitted to use the supplied building tools.
-- This is a part-animation prototype: no joints, no player-welding, and no server bypass.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

local TOOL_WORDS = {"fork3x", "forkf3x", "f3x", "building tools", "btools"}
local running = false
local parts = {}
local updateThread
local gui

local function findTool()
    local containers = {player:FindFirstChildOfClass("Backpack"), player.Character}
    for _, word in ipairs(TOOL_WORDS) do
        for _, container in ipairs(containers) do
            if container then
                for _, item in ipairs(container:GetChildren()) do
                    if item:IsA("Tool") and item:FindFirstChild("SyncAPI", true) then
                        local api = item:FindFirstChild("SyncAPI", true)
                        local endpoint = api and api:FindFirstChild("ServerEndpoint")
                        if endpoint then return item, endpoint end
                    end
                end
            end
        end
    end
    return nil, nil
end

local function invoke(endpoint, action, payload)
    local ok, result = pcall(function()
        return endpoint:InvokeServer(action, payload)
    end)
    if not ok then warn("FutureRig: " .. tostring(result)) end
    return ok, result
end

local function getRoot()
    local character = player.Character or player.CharacterAdded:Wait()
    return character:WaitForChild("HumanoidRootPart")
end

-- Local offsets are relative to the rig's root CFrame.
local definitions = {
    {name="Torso", size=Vector3.new(2.0, 2.5, 1.0), offset=CFrame.new(0, 3.2, 0), color=Color3.fromRGB(45, 145, 75)},
    {name="Head", size=Vector3.new(1.25, 1.25, 1.25), offset=CFrame.new(0, 5.15, 0), color=Color3.fromRGB(235, 190, 145)},
    {name="LeftUpperArm", size=Vector3.new(0.8, 1.45, 0.8), offset=CFrame.new(-1.4, 3.65, 0), color=Color3.fromRGB(45, 145, 75)},
    {name="LeftHand", size=Vector3.new(0.85, 0.85, 0.85), offset=CFrame.new(-1.4, 2.5, 0), color=Color3.fromRGB(245, 205, 35)},
    {name="RightUpperArm", size=Vector3.new(0.8, 1.45, 0.8), offset=CFrame.new(1.4, 3.65, 0), color=Color3.fromRGB(45, 145, 75)},
    {name="RightHand", size=Vector3.new(0.85, 0.85, 0.85), offset=CFrame.new(1.4, 2.5, 0), color=Color3.fromRGB(245, 205, 35)},
    {name="LeftLeg", size=Vector3.new(0.9, 1.8, 0.9), offset=CFrame.new(-0.55, 1.0, 0), color=Color3.fromRGB(45, 65, 125)},
    {name="RightLeg", size=Vector3.new(0.9, 1.8, 0.9), offset=CFrame.new(0.55, 1.0, 0), color=Color3.fromRGB(45, 65, 125)},
}

local function clearRig(endpoint)
    running = false
    if #parts > 0 then
        for i = 1, #parts, 100 do
            local batch = {}
            for j = i, math.min(i + 99, #parts) do batch[#batch + 1] = parts[j] end
            invoke(endpoint, "Remove", batch)
        end
    end
    table.clear(parts)
end

local function createRig(endpoint)
    clearRig(endpoint)
    local root = getRoot()
    local base = root.CFrame * CFrame.new(0, 0, -8)
    local made = {}
    for _, def in ipairs(definitions) do
        local ok, part = pcall(function()
            return endpoint:InvokeServer("CreatePart", "Normal", base * def.offset, workspace)
        end)
        if not ok or not part then
            warn("FutureRig: couldn't create " .. def.name .. ". Check that this F3X version supports SyncAPI.")
            clearRig(endpoint)
            return false
        end
        parts[#parts + 1] = part
        made[#made + 1] = {part=part, def=def}
    end

    local anchorBatch, collisionBatch, materialBatch, colorBatch, resizeBatch = {}, {}, {}, {}, {}
    for _, entry in ipairs(made) do
        local p, d = entry.part, entry.def
        anchorBatch[#anchorBatch + 1] = {Part=p, Anchored=true}
        collisionBatch[#collisionBatch + 1] = {Part=p, CanCollide=false}
        materialBatch[#materialBatch + 1] = {Part=p, Material=Enum.Material.SmoothPlastic}
        colorBatch[#colorBatch + 1] = {Part=p, Color=d.color, UnionColoring=true}
        resizeBatch[#resizeBatch + 1] = {Part=p, CFrame=base * d.offset, Size=d.size}
    end
    invoke(endpoint, "SyncAnchor", anchorBatch)
    invoke(endpoint, "SyncCollision", collisionBatch)
    invoke(endpoint, "SyncMaterial", materialBatch)
    invoke(endpoint, "SyncColor", colorBatch)
    invoke(endpoint, "SyncResize", resizeBatch)
    return true
end

local function startAnimation(endpoint)
    if running or #parts ~= #definitions then return end
    running = true
    task.spawn(function()
        local started = os.clock()
        while running and #parts == #definitions do
            local character = player.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not root then task.wait(0.2) continue end
            local t = os.clock() - started
            local base = root.CFrame * CFrame.new(0, 0, -8)
            local walk = math.sin(t * 5)
            local bob = math.abs(math.sin(t * 5)) * 0.12
            local poses = {
                CFrame.new(0, 3.2 + bob, 0),
                CFrame.new(0, 5.15 + bob, 0),
                CFrame.new(-1.4, 3.65 + walk * 0.28, 0) * CFrame.Angles(0, 0, walk * 0.28),
                CFrame.new(-1.4, 2.5 + walk * 0.52, 0) * CFrame.Angles(0, 0, walk * 0.35),
                CFrame.new(1.4, 3.65 - walk * 0.28, 0) * CFrame.Angles(0, 0, -walk * 0.28),
                CFrame.new(1.4, 2.5 - walk * 0.52, 0) * CFrame.Angles(0, 0, -walk * 0.35),
                CFrame.new(-0.55, 1.0 - walk * 0.35, 0) * CFrame.Angles(walk * 0.18, 0, 0),
                CFrame.new(0.55, 1.0 + walk * 0.35, 0) * CFrame.Angles(-walk * 0.18, 0, 0),
            }
            local batch = table.create(#parts)
            for i, p in ipairs(parts) do
                batch[i] = {Part=p, CFrame=base * poses[i], Size=definitions[i].size}
            end
            -- Deliberately throttled to avoid flooding the game's building endpoint.
            invoke(endpoint, "SyncResize", batch)
            task.wait(0.12)
        end
    end)
end

local function makeGui(endpoint)
    if gui then gui:Destroy() end
    gui = Instance.new("ScreenGui")
    gui.Name = "FutureRigControls"
    gui.ResetOnSpawn = false
    gui.Parent = game:GetService("CoreGui")
    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(210, 138)
    frame.Position = UDim2.new(0, 18, 0.5, -69)
    frame.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
    frame.BorderSizePixel = 0
    frame.Parent = gui
    local corner = Instance.new("UICorner", frame); corner.CornerRadius = UDim.new(0, 8)
    local function button(text, y, callback)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -16, 0, 32)
        b.Position = UDim2.fromOffset(8, y)
        b.BackgroundColor3 = Color3.fromRGB(55, 105, 165)
        b.TextColor3 = Color3.new(1,1,1)
        b.Text = text
        b.TextSize = 14
        b.Font = Enum.Font.GothamSemibold
        b.Parent = frame
        local c = Instance.new("UICorner", b); c.CornerRadius = UDim.new(0, 6)
        b.MouseButton1Click:Connect(callback)
    end
    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -12, 0, 22)
    title.Position = UDim2.fromOffset(6, 3)
    title.BackgroundTransparency = 1
    title.Text = "Future Rig | F3X"
    title.TextColor3 = Color3.new(1,1,1)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.Parent = frame
    button("Build / Rebuild Rig", 29, function() if not running then createRig(endpoint) end end)
    button("Start / Stop Animation", 66, function() if running then running = false else startAnimation(endpoint) end end)
    button("Delete Rig", 103, function() clearRig(endpoint) end)
end

local tool, endpoint = findTool()
if not endpoint then
    warn("FutureRig: F3X/Fork3X with SyncAPI.ServerEndpoint wasn't found. Run ;btools first, then execute this script again.")
    return
end
makeGui(endpoint)
print("FutureRig loaded. Click Build / Rebuild Rig.")
