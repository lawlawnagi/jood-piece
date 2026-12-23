-- Clean up any existing instance if re-executed
if _G.IslandHubDestroy then
    pcall(_G.IslandHubDestroy)
end

local player = game.Players.LocalPlayer
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")

local Alive = true
local Conns = {}
local hasTarget = false
local islandCycleIndex = 1
local lastIslandHop = 0

local State = {
    FarmEnabled = false,
    TargetNames = {"ALL"}, -- Now supports a list of multiple selected mobs/bosses/islands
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

local RayfieldRef = nil
local BackupGuiRef = nil

_G.IslandHubDestroy = function()
    Alive = false
    State.FarmEnabled = false
    State.AutoSkill = false
    State.AutoReplay = false
    for _, c in ipairs(Conns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(Conns)
    if RayfieldRef then
        pcall(function() RayfieldRef:Destroy() end)
        RayfieldRef = nil
    end
    if BackupGuiRef then
        pcall(function() BackupGuiRef:Destroy() end)
        BackupGuiRef = nil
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

-- Helper to check if a name matches ANY of the user's selected targets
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
                    -- Hop only between islands that hold any of your selected bosses/mobs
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

-- Load Rayfield UI (with automatic built-in fallback)
local ok, Rayfield = pcall(function()
    return loadstring(game:HttpGet("https://sirius.menu"))()
end)

if ok and Rayfield then
    RayfieldRef = Rayfield
    local Window = Rayfield:CreateWindow({
        Name = "IslandFarm Hub",
        LoadingTitle = "Loading IslandFarm...",
        LoadingSubtitle = "Multi-Target Boss Edition",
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
                -- If user picks specific bosses while "ALL" was still checked, ignore "ALL"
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
    FarmTab:CreateButton({
        Name = "Refresh Mob / Boss List",
        Callback = function()
            TargetDropdown:Refresh(getTargetList())
            Rayfield:Notify({Title = "Refreshed", Content = "Updated mob & boss list!", Duration = 2})
        end,
    })
    FarmTab:CreateInput({
        Name = "Preferred Tool (Blank = Slot 1)",
        PlaceholderText = "Combat / Katana / Pickaxe",
        RemoveTextAfterFocusLost = false,
        Callback = function(Text) State.ToolName = Text end,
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
        Name = "Y Offset", Range = {-20, 20}, Increment = 1, CurrentValue = 0,
        Callback = function(Val) State.OffsetY = Val end,
    })
    PosTab:CreateSlider({
        Name = "Z Offset", Range = {-20, 20}, Increment = 1, CurrentValue = 4,
        Callback = function(Val) State.OffsetZ = Val end,
    })

    local ExtraTab = Window:CreateTab("Skills & Raids", 4483362458)
    ExtraTab:CreateInput({
        Name = "Skill Keys", PlaceholderText = "ZXCV", RemoveTextAfterFocusLost = false,
        Callback = function(Text) if Text ~= "" then State.SkillKeys = string.upper(Text) end end,
    })
    ExtraTab:CreateToggle({
        Name = "Auto Skill Spam", CurrentValue = false,
        Callback = function(Val) State.AutoSkill = Val end,
    })
    ExtraTab:CreateToggle({
        Name = "Auto Replay (Raids)", CurrentValue = false,
        Callback = function(Val) State.AutoReplay = Val end,
    })

    local SettingsTab = Window:CreateTab("Settings", 4483362458)
    SettingsTab:CreateButton({
        Name = "Destroy UI & Stop All Scripts",
        Callback = function()
            if _G.IslandHubDestroy then _G.IslandHubDestroy() end
        end,
    })
else
    -- Built-in zero-dependency GUI fallback (supports comma-separated targets)
    local gui = Instance.new("ScreenGui")
    gui.Name = "IslandHubBackup"
    gui.ResetOnSpawn = false
    gui.Parent = CoreGui
    BackupGuiRef = gui

    local main = Instance.new("Frame", gui)
    main.Size = UDim2.new(0, 260, 0, 360)
    main.Position = UDim2.new(0.5, -130, 0.5, -180)
    main.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
    main.BorderSizePixel = 0
    main.Active = true
    main.Draggable = true
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 8)

    local title = Instance.new("TextLabel", main)
    title.Size = UDim2.new(1, 0, 0, 32)
    title.BackgroundColor3 = Color3.fromRGB(35, 35, 42)
    title.Text = "  IslandFarm Hub (Press K to hide)"
    title.TextColor3 = Color3.new(1, 1, 1)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.TextXAlignment = Enum.TextXAlignment.Left
    Instance.new("UICorner", title).CornerRadius = UDim.new(0, 8)

    table.insert(Conns, UIS.InputBegan:Connect(function(input, gp)
        if not gp and not UIS:GetFocusedTextBox() and input.KeyCode == Enum.KeyCode.K then
            gui.Enabled = not gui.Enabled
        end
    end))

    local function makeBox(y, placeholder, defaultText, onChange)
        local box = Instance.new("TextBox", main)
        box.Size = UDim2.new(1, -20, 0, 28)
        box.Position = UDim2.new(0, 10, 0, y)
        box.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
        box.TextColor3 = Color3.new(1, 1, 1)
        box.PlaceholderText = placeholder
        box.Text = defaultText
        box.Font = Enum.Font.Gotham
        box.TextSize = 12
        Instance.new("UICorner", box).CornerRadius = UDim.new(0, 6)
        box.FocusLost:Connect(function() onChange(box.Text) end)
        return box
    end

    local function makeToggle(y, label, initial, onToggle)
        local st = initial
        local btn = Instance.new("TextButton", main)
        btn.Size = UDim2.new(1, -20, 0, 28)
        btn.Position = UDim2.new(0, 10, 0, y)
        btn.Font = Enum.Font.GothamBold
        btn.TextSize = 12
        btn.TextColor3 = Color3.new(1, 1, 1)
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

        local function refresh()
            btn.Text = label .. ": " .. (st and "ON" or "OFF")
            btn.BackgroundColor3 = st and Color3.fromRGB(46, 160, 67) or Color3.fromRGB(60, 60, 70)
        end
        refresh()

        btn.MouseButton1Click:Connect(function()
            st = not st
            refresh()
            onToggle(st)
        end)
    end

    makeBox(40, "Targets (comma-separated, e.g. Boss1,Boss2)", "ALL", function(t)
        local list = {}
        for part in string.gmatch(t, "([^,]+)") do
            local trimmed = string.match(part, "^%s*(.-)%s*$")
            if trimmed ~= "" then table.insert(list, trimmed) end
        end
        State.TargetNames = (#list > 0) and list or {"ALL"}
    end)
    makeBox(74, "Tool Name (blank = slot 1)", "", function(t) State.ToolName = t end)
    makeBox(108, "Offset X,Y,Z (e.g. 0,0,4)", "0,0,4", function(t)
        local x, y, z = string.match(t, "([%-%.%d]+)%s*,%s*([%-%.%d]+)%s*,%s*([%-%.%d]+)")
        if x and y and z then
            State.OffsetX, State.OffsetY, State.OffsetZ = tonumber(x), tonumber(y), tonumber(z)
        end
    end)
    makeBox(142, "Skill Keys (e.g. ZXCV)", "ZXCV", function(t) if t ~= "" then State.SkillKeys = string.upper(t) end end)

    makeToggle(180, "Auto Farm", false, function(v) State.FarmEnabled = v end)
    makeToggle(214, "Bring Mobs", true, function(v) State.BringMobs = v end)
    makeToggle(248, "Auto Skill", false, function(v) State.AutoSkill = v end)
    makeToggle(282, "Auto Replay", false, function(v) State.AutoReplay = v end)

    local destroyBtn = Instance.new("TextButton", main)
    destroyBtn.Size = UDim2.new(1, -20, 0, 30)
    destroyBtn.Position = UDim2.new(0, 10, 0, 320)
    destroyBtn.BackgroundColor3 = Color3.fromRGB(185, 45, 45)
    destroyBtn.Text = "Destroy UI & Stop All"
    destroyBtn.TextColor3 = Color3.new(1, 1, 1)
    destroyBtn.Font = Enum.Font.GothamBold
    destroyBtn.TextSize = 12
    Instance.new("UICorner", destroyBtn).CornerRadius = UDim.new(0, 6)
    destroyBtn.MouseButton1Click:Connect(function()
        if _G.IslandHubDestroy then _G.IslandHubDestroy() end
    end)
end
