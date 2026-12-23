-- Clean up any existing instance if re-executed
if _G.IslandHubDestroy then
    pcall(_G.IslandHubDestroy)
end

local player = game.Players.LocalPlayer
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local GuiService = game:GetService("GuiService")

local Alive = true
local Conns = {}
local hasTarget = false
local islandCycleIndex = 1
local lastIslandHop = 0

local State = {
    FarmEnabled = false,
    TargetNames = {"ALL"},
    OffsetX = 0,
    OffsetY = 0,
    OffsetZ = 4,
    ToolName = "",
    BringMobs = true,
    AutoSkill = false,
    SkillKeys = "ZXCV",
    SkillDelay = 0.2,
    AutoReplay = false
}

local Rayfield = loadstring(game:HttpGet("https://sirius.menu"))()

_G.IslandHubDestroy = function()
    Alive = false
    State.FarmEnabled = false
    State.AutoSkill = false
    State.AutoReplay = false
    for _, c in ipairs(Conns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(Conns)
    if Rayfield then
        pcall(function() Rayfield:Destroy() end)
    end
    _G.IslandHubDestroy = nil
end

local function getTargetList()
    local list = {"ALL"}
    local seen = {["ALL"] = true}
    for _, folderName in ipairs({"Mobs", "Island"}) do
        local folder = workspace:FindFirstChild(folderName)
        if folder then
            for _, item in ipairs(folder:GetChildren()) do
                if not seen[item.Name] then
                    seen[item.Name] = true
                    table.insert(list, item.Name)
                end
                if folderName == "Mobs" then
                    for _, npc in ipairs(item:GetChildren()) do
                        if not seen[npc.Name] then
                            seen[npc.Name] = true
                            table.insert(list, npc.Name)
                        end
                    end
                end
            end
        end
    end
    return list
end

local function getToolList()
    local list = {"Auto (Slot 1)"}
    local seen = {["Auto (Slot 1)"] = true}
    local function scan(container)
        if not container then return end
        for _, item in ipairs(container:GetChildren()) do
            if item:IsA("Tool") and not seen[item.Name] then
                seen[item.Name] = true
                table.insert(list, item.Name)
            end
        end
    end
    scan(player.Character)
    scan(player:FindFirstChild("Backpack"))
    return list
end

local function getIslandCFrame(islandName)
    local islandFolder = workspace:FindFirstChild("Island")
    if islandFolder then
        local isl = islandFolder:FindFirstChild(islandName)
        if not isl then
            for _, v in ipairs(islandFolder:GetChildren()) do
                if string.find(string.lower(v.Name), string.lower(islandName), 1, true) then
                    isl = v
                    break
                end
            end
        end
        if isl then
            local part = isl:IsA("BasePart") and isl or isl:FindFirstChildWhichIsA("BasePart", true)
            if part then
                return part.CFrame + Vector3.new(0, 15, 0)
            elseif isl:IsA("Model") then
                return isl:GetPivot() + Vector3.new(0, 15, 0)
            end
        end
    end

    local mobsFolder = workspace:FindFirstChild("Mobs")
    local mIsl = mobsFolder and mobsFolder:FindFirstChild(islandName)
    if mIsl and mIsl:IsA("Model") then
        return mIsl:GetPivot() + Vector3.new(0, 15, 0)
    end
    return nil
end

-- Anti-AFK
table.insert(Conns, player.Idled:Connect(function()
    if Alive and (State.FarmEnabled or State.AutoReplay) then
        VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
        task.wait(0.05)
        VIM:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
    end
end))

local function matchesAnyTarget(nameLower, targets, exactOnly)
    for _, rawTarget in ipairs(targets) do
        local tLower = string.lower(rawTarget)
        if tLower == "all" or tLower == "" then
            return true
        end
        if exactOnly then
            if nameLower == tLower then return true end
        else
            if string.find(nameLower, tLower, 1, true) then return true end
        end
    end
    return false
end

-- Farm, Clump, & Multi-Target Boss/Island Hop Loop
task.spawn(function()
    local function getGroup(mobsFolder, targets, exactOnly)
        for _, island in ipairs(mobsFolder:GetChildren()) do
            local iLower = string.lower(island.Name)
            local iMatch = matchesAnyTarget(iLower, targets, exactOnly)
            local group = {}

            for _, npc in ipairs(island:GetChildren()) do
                local nLower = string.lower(npc.Name)
                local nMatch = iMatch or matchesAnyTarget(nLower, targets, exactOnly)
                if nMatch then
                    local r = npc:FindFirstChild("HumanoidRootPart")
                    local h = npc:FindFirstChildOfClass("Humanoid")
                    if r and h and h.Health > 0 then
                        table.insert(group, {model = npc, root = r})
                    end
                end
            end

            if #group > 0 then
                return group
            end
        end
        return nil
    end

    while Alive do
        if State.FarmEnabled then
            local char = player.Character
            local myRoot = char and char:FindFirstChild("HumanoidRootPart")
            local myHum = char and char:FindFirstChildOfClass("Humanoid")
            local mobsFolder = workspace:FindFirstChild("Mobs")
            local found = false

            if myRoot and myHum and myHum.Health > 0 and mobsFolder then
                local targets = (#State.TargetNames > 0) and State.TargetNames or {"ALL"}
                local group = getGroup(mobsFolder, targets, true) or getGroup(mobsFolder, targets, false)

                if group and #group > 0 then
                    local pRoot = group[1].root
                    local offset = CFrame.new(State.OffsetX, State.OffsetY, State.OffsetZ)
                    myRoot.CFrame = CFrame.lookAt((pRoot.CFrame * offset).Position, pRoot.Position)
                    found = true

                    if State.BringMobs and #group > 1 then
                        for i = 2, #group do
                            for _, part in ipairs(group[i].model:GetDescendants()) do
                                if part:IsA("BasePart") then part.CanCollide = false end
                            end
                            group[i].root.AssemblyLinearVelocity = Vector3.zero
                            group[i].root.CFrame = pRoot.CFrame
                        end
                    end
                elseif tick() - lastIslandHop >= 1.2 then
                    lastIslandHop = tick()
                    local candidates = {}

                    for _, island in ipairs(mobsFolder:GetChildren()) do
                        local iLower = string.lower(island.Name)
                        if matchesAnyTarget(iLower, targets, false) then
                            table.insert(candidates, island.Name)
                        else
                            for _, npc in ipairs(island:GetChildren()) do
                                if matchesAnyTarget(string.lower(npc.Name), targets, false) then
                                    table.insert(candidates, island.Name)
                                    break
                                end
                            end
                        end
                    end

                    if #candidates > 0 then
                        if islandCycleIndex > #candidates then islandCycleIndex = 1 end
                        local chosenIsland = candidates[islandCycleIndex]
                        islandCycleIndex += 1

                        local islCF = getIslandCFrame(chosenIsland)
                        if islCF then
                            myRoot.CFrame = islCF
                        end
                    end
                end
            end
            hasTarget = found
        else
            hasTarget = false
        end
        RunService.Heartbeat:Wait()
    end
end)

-- Tool Equip & Activate Loop
task.spawn(function()
    while Alive do
        if State.FarmEnabled and hasTarget then
            local char = player.Character
            local myHum = char and char:FindFirstChildOfClass("Humanoid")
            local backpack = player:FindFirstChild("Backpack")
            if char and myHum and myHum.Health > 0 then
                local tool = char:FindFirstChildOfClass("Tool")
                if State.ToolName ~= "" then
                    local dLower = string.lower(State.ToolName)
                    if not tool or not string.find(string.lower(tool.Name), dLower, 1, true) then
                        tool = nil
                        if backpack then
                            for _, item in ipairs(backpack:GetChildren()) do
                                if item:IsA("Tool") and string.find(string.lower(item.Name), dLower, 1, true) then
                                    myHum:EquipTool(item)
                                    tool = item
                                    break
                                end
                            end
                        end
                    end
                elseif not tool and backpack then
                    tool = backpack:FindFirstChildOfClass("Tool")
                    if tool then myHum:EquipTool(tool) end
                end
                if tool then tool:Activate() end
            end
        end
        task.wait(0.1)
    end
end)

-- AutoSkill Loop
task.spawn(function()
    while Alive do
        if State.AutoSkill and not UIS:GetFocusedTextBox() then
            local char = player.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if char and hum and hum.Health > 0 then
                for letter in string.gmatch(State.SkillKeys, "[A-Z]") do
                    if not Alive or not State.AutoSkill then break end
                    local kc = Enum.KeyCode[letter]
                    if kc then
                        VIM:SendKeyEvent(true, kc, false, game)
                        task.wait(0.05)
                        VIM:SendKeyEvent(false, kc, false, game)
                        task.wait(State.SkillDelay)
                    end
                end
            end
        end
        task.wait(0.15)
    end
end)

-- AutoReplay Loop
task.spawn(function()
    while Alive do
        if State.AutoReplay and not UIS:GetFocusedTextBox() then
            local pgui = player:FindFirstChild("PlayerGui")
            if pgui then
                for _, obj in ipairs(pgui:GetDescendants()) do
                    if not Alive then break end
                    if (obj:IsA("TextButton") or obj:IsA("TextLabel")) and obj.Text == "Replay" and obj.Visible then
                        local btn = obj:IsA("GuiButton") and obj or obj:FindFirstAncestorWhichIsA("GuiButton") or obj
                        if btn:IsA("GuiButton") and firesignal then
                            pcall(firesignal, btn.MouseButton1Click)
                        end
                        if btn.AbsoluteSize.X > 0 then
                            local inset = GuiService:GetGuiInset()
                            local cx = btn.AbsolutePosition.X + (btn.AbsoluteSize.X / 2)
                            local cy = btn.AbsolutePosition.Y + (btn.AbsoluteSize.Y / 2) + inset.Y
                            VIM:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
                            task.wait(0.05)
                            VIM:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
                        end
                        task.wait(2.5)
                        break
                    end
                end
            end
        end
        task.wait(0.8)
    end
end)

-- RAYFIELD UI (Zero Typing Required)
local Window = Rayfield:CreateWindow({
    Name = "IslandFarm Hub",
    LoadingTitle = "Loading IslandFarm...",
    LoadingSubtitle = "Rayfield Edition",
    ToggleUIKeybind = "K",
    ConfigurationSaving = { Enabled = false },
    KeySystem = false
})

local FarmTab = Window:CreateTab("Auto Farm", 4483362458)

local TargetDropdown = FarmTab:CreateDropdown({
    Name = "Select Mobs / Bosses / Islands (Multi-Select)",
    Options = getTargetList(),
    CurrentOption = {"ALL"},
    MultipleOptions = true,
    Callback = function(Options)
        if not Options or #Options == 0 then
            State.TargetNames = {"ALL"}
        else
            if #Options > 1 then
                local filtered = {}
                for _, opt in ipairs(Options) do
                    if opt ~= "ALL" then table.insert(filtered, opt) end
                end
                State.TargetNames = (#filtered > 0) and filtered or {"ALL"}
            else
                State.TargetNames = Options
            end
        end
    end,
})

local ToolDropdown = FarmTab:CreateDropdown({
    Name = "Select Weapon / Tool",
    Options = getToolList(),
    CurrentOption = {"Auto (Slot 1)"},
    MultipleOptions = false,
    Callback = function(Options)
        local chosen = Options[1] or "Auto (Slot 1)"
        State.ToolName = (chosen == "Auto (Slot 1)") and "" or chosen
    end,
})

FarmTab:CreateButton({
    Name = "Refresh Mobs, Bosses & Tools",
    Callback = function()
        TargetDropdown:Refresh(getTargetList())
        ToolDropdown:Refresh(getToolList())
        Rayfield:Notify({Title = "Refreshed", Content = "Updated targets and tools!", Duration = 2})
    end,
})

FarmTab:CreateToggle({
    Name = "Enable Auto Farm",
    CurrentValue = false,
    Callback = function(Val) State.FarmEnabled = Val end,
})

FarmTab:CreateToggle({
    Name = "Bring / Clump Mobs",
    CurrentValue = true,
    Callback = function(Val) State.BringMobs = Val end,
})

local PosTab = Window:CreateTab("Position", 4483362458)

PosTab:CreateSlider({
    Name = "X Offset", Range = {-20, 20}, Increment = 1, CurrentValue = 0,
    Callback = function(Val) State.OffsetX = Val end,
})

PosTab:CreateSlider({
    Name = "Y Offset (Height)", Range = {-20, 20}, Increment = 1, CurrentValue = 0,
    Callback = function(Val) State.OffsetY = Val end,
})

PosTab:CreateSlider({
    Name = "Z Offset (Distance Behind)", Range = {-20, 20}, Increment = 1, CurrentValue = 4,
    Callback = function(Val) State.OffsetZ = Val end,
})

local ExtraTab = Window:CreateTab("Skills & Raids", 4483362458)

ExtraTab:CreateDropdown({
    Name = "Select Skill Keys to Spam",
    Options = {"Z", "X", "C", "V", "B", "F", "E", "Q", "R"},
    CurrentOption = {"Z", "X", "C", "V"},
    MultipleOptions = true,
    Callback = function(Options)
        if Options and #Options > 0 then
            State.SkillKeys = table.concat(Options, "")
        else
            State.SkillKeys = ""
        end
    end,
})

ExtraTab:CreateToggle({
    Name = "Auto Skill Spam",
    CurrentValue = false,
    Callback = function(Val) State.AutoSkill = Val end,
})

ExtraTab:CreateToggle({
    Name = "Auto Replay (Raids)",
    CurrentValue = false,
    Callback = function(Val) State.AutoReplay = Val end,
})

local SettingsTab = Window:CreateTab("Settings", 4483362458)

SettingsTab:CreateButton({
    Name = "Destroy UI & Stop All Scripts",
    Callback = function()
        if _G.IslandHubDestroy then _G.IslandHubDestroy() end
    end,
})
