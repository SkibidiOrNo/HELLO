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
local rigBaseOffset = CFrame.new(0, 0, -5.5)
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
    local base = root.CFrame * rigBaseOffset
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
        local lastTime = os.clock()
        local lastVelocity = Vector3.zero
        -- Arm angle/velocity are integrated as a damped pendulum. Gravity pulls
        -- each arm toward the hanging-down pose; player acceleration makes it lag/swing.
        local armAngle = {0, 0}
        local armVelocity = {0, 0}
        local legAngle = {0, 0}
        local legVelocity = {0, 0}
        local bobPhase = 0
        while running and #parts == #definitions do
            local now = os.clock()
            local dt = math.clamp(now - lastTime, 1/90, 0.08)
            lastTime = now
            local character = player.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not root then task.wait(0.1) continue end

            local velocity = root.AssemblyLinearVelocity
            local worldAcceleration = (velocity - lastVelocity) / dt
            lastVelocity = velocity
            local localAcceleration = root.CFrame:VectorToObjectSpace(worldAcceleration)
            local moving = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
            local drive = math.clamp(localAcceleration.X / 55, -0.9, 0.9)
            local forwardDrive = math.clamp(localAcceleration.Z / 65, -0.7, 0.7)

            for side = 1, 2 do
                local sign = side == 1 and -1 or 1
                -- Pendulum gravity + damping, with inertial response to body movement.
                local target = drive * 0.42 + forwardDrive * 0.28
                local accel = -7.5 * math.sin(armAngle[side]) - 2.8 * armVelocity[side] + target * 7
                armVelocity[side] = armVelocity[side] + accel * dt
                armAngle[side] = math.clamp(armAngle[side] + armVelocity[side] * dt, -1.15, 1.15)
                local legTarget = moving > 0.8 and math.sin(now * 6) * 0.48 or 0
                local legAccel = 16 * (legTarget - legAngle[side]) - 4.5 * legVelocity[side]
                legVelocity[side] = legVelocity[side] + legAccel * dt
                legAngle[side] = legAngle[side] + legVelocity[side] * dt
            end

            bobPhase = bobPhase + dt * (moving > 0.8 and 10 or 2)
            local bob = moving > 0.8 and math.abs(math.sin(bobPhase)) * 0.10 or 0
            local base = root.CFrame * rigBaseOffset
            local poses = {
                CFrame.new(0, 3.2 + bob, 0),
                CFrame.new(0, 5.15 + bob, 0),
            }
            -- Rotate each arm about its shoulder instead of simply sliding it up/down.
            local leftShoulder = CFrame.new(-1.4, 4.35 + bob, 0)
            local rightShoulder = CFrame.new(1.4, 4.35 + bob, 0)
            local leftSwing = CFrame.Angles(armAngle[1], 0, -0.04)
            local rightSwing = CFrame.Angles(armAngle[2], 0, 0.04)
            poses[3] = leftShoulder * leftSwing * CFrame.new(0, -0.70, 0)
            poses[4] = leftShoulder * leftSwing * CFrame.new(0, -1.85, 0)
            poses[5] = rightShoulder * rightSwing * CFrame.new(0, -0.70, 0)
            poses[6] = rightShoulder * rightSwing * CFrame.new(0, -1.85, 0)
            poses[7] = CFrame.new(-0.55, 1.0 + bob, 0) * CFrame.Angles(legAngle[1], 0, 0)
            poses[8] = CFrame.new(0.55, 1.0 + bob, 0) * CFrame.Angles(legAngle[2], 0, 0)

            local batch = table.create(#parts)
            for i, part in ipairs(parts) do
                batch[i] = {Part=part, CFrame=base * poses[i], Size=definitions[i].size}
            end
            invoke(endpoint, "SyncResize", batch)
            task.wait(0.06)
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
