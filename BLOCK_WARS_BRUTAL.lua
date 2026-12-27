-- lang: Luau · file: BLOCK_WARS_BRUTAL.lua · target: Block Wars (132768098780837) · Delta/mobile · <20k single-file
-- v1.7 BRUTAL: head-only aim via synthetic mouse input (ZERO direct cam.CFrame writes -> no camera fight),
-- chams + skeleton ESP, no-recoil via opposite mouse compensation. Client-side, no hooks/remotes/key.

local PS = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local LP = PS.LocalPlayer
local ENV = (type(getgenv) == "function" and getgenv()) or _G
local old = ENV.__BWBRUTAL
if old and old.unload then pcall(old.unload) end
local C = {aim = true, esp = true, nr = true, lead = 0.10, fov = 700, maxDist = 3000, sens = 0.0022}
local M = {
    alive = true, conns = {}, hl = {}, bones = {}, targets = {},
    scanAt = 0, sticky = nil, stickyAt = 0, last = nil, inputAt = -99,
    synthAt = -99, gui = nil, win = nil, btn = nil, feedOk = false,
}
ENV.__BWBRUTAL = M
local function log(s) print("[BW BRUTAL] " .. tostring(s)) end
local function conn(sig, fn)
    local ok, c = pcall(function() return sig:Connect(fn) end)
    if ok and c then M.conns[#M.conns + 1] = c; return c end
end
local function pOf(o, k)
    if not o then return nil end
    local ok, v = pcall(function() return o[k] end)
    if ok then return v end
end
local function attr(o, k)
    if not o then return nil end
    local ok, v = pcall(function() return o:GetAttribute(k) end)
    if ok then return v end
end
local function aliveObj(o) return pOf(o, "Parent") ~= nil end
local function humanoid(char)
    local ok, h = pcall(function() return char and char:FindFirstChildOfClass("Humanoid") end)
    return ok and h or nil
end
local function dead(char)
    local h = humanoid(char)
    if h then local hp = pOf(h, "Health"); if hp and hp <= 0 then return true end end
    return false
end
local function myTeam()
    local t = pOf(LP, "Team")
    return tostring((t and pOf(t, "Name")) or attr(LP, "TeamId") or attr(pOf(LP, "Character"), "TeamId") or "")
end
local function canDraw()
    return pcall(function() return (typeof and typeof(Drawing) == "table") or type(Drawing) == "table" end)
end
-- ===== FEED MOUSE INPUT (game's own camera controller handles rotation) =====
local function feed(dx, dy)
    if type(mousemovehook) == "function" then
        local ok = pcall(mousemovehook, dx, dy)
        if ok then M.feedOk = true; M.synthAt = os.clock(); return true end
    end
    local ok, io = pcall(function()
        local o = Instance.new("InputObject")
        pcall(function() o.UserInputType = Enum.UserInputType.MouseMovement end)
        pcall(function() o.InputState = Enum.UserInputState.Change end)
        pcall(function() o.Delta = Vector3.new(dx, dy, 0) end)
        return o
    end)
    if ok and io then
        M.feedOk = true; M.synthAt = os.clock()
        UIS.InputChanged:Fire(io)
        return true
    end
    local fake = {UserInputType = Enum.UserInputType.MouseMovement, Delta = {X = dx, Y = dy, Z = 0}}
    M.feedOk = true; M.synthAt = os.clock()
    UIS.InputChanged:Fire(fake)
    return true
end
-- ===== TARGET SCAN (players + bots, HEAD ONLY) =====
local function refreshTargets()
    local list, seen = {}, {}
    local mt = myTeam()
    local function add(char, pl, isBot)
        if not char or seen[char] or char == pOf(LP, "Character") then return end
        local root = char:FindFirstChild("HumanoidRootPart") or pOf(char, "PrimaryPart")
        if not root or dead(char) then return end
        local team = tostring((pl and pOf(pOf(pl, "Team"), "Name")) or attr(char, "TeamId") or attr(pl, "TeamId") or "")
        if mt ~= "" and team ~= "" and team == mt then return end
        local head = char:FindFirstChild("Head")
        local aim = head and pOf(head, "Position") or (pOf(root, "Position") + Vector3.new(0, 2.2, 0))
        local armed = false
        for _, d in ipairs(char:GetChildren()) do if d:IsA("Tool") then armed = true; break end end
        seen[char] = true
        list[#list + 1] = {
            char = char, root = root, aim = aim, armed = armed, isBot = isBot, team = team,
            name = (pl and (pOf(pl, "DisplayName") or pOf(pl, "Name"))) or pOf(char, "Name") or "Bot",
        }
    end
    for _, pl in ipairs(PS:GetPlayers()) do add(pOf(pl, "Character"), pl, false) end
    local budget, q = 900, {}
    local okW, kids = pcall(function() return workspace:GetChildren() end)
    if okW then for _, c in ipairs(kids) do q[#q + 1] = c end end
    local qi = 1
    while qi <= #q and budget > 0 do
        local o = q[qi]; qi = qi + 1; budget = budget - 1
        if o ~= pOf(LP, "Character") then
            if pcall(function() return o:IsA("Model") end) then
                local h = humanoid(o)
                if h and (pOf(h, "Health") or 0) > 0 and not seen[o] then
                    local tm = tostring(attr(o, "TeamId") or "")
                    if mt == "" or tm == "" or tm ~= mt then add(o, nil, true) end
                end
            end
            local okC, ch = pcall(function() return o:GetChildren() end)
            if okC then for _, c in ipairs(ch) do q[#q + 1] = c end end
        end
    end
    M.targets = list
end
local COL_ENEMY = Color3.fromRGB(255, 60, 60)
local COL_BOT = Color3.fromRGB(255, 155, 50)
local COL_TEAM = Color3.fromRGB(80, 255, 140)
-- ===== HEAD-ONLY AIM (screen-space proportional mouse feed) =====
local function aimStep()
    if not C.aim then M.sticky = nil; return end
    local cam = workspace.CurrentCamera
    if not cam or dead(pOf(LP, "Character")) then return end
    local origin = pOf(cam.CFrame, "Position")
    local vp = pOf(cam, "ViewportSize")
    local cx, cy = pOf(vp, "X") * 0.5, pOf(vp, "Y") * 0.5
    local best, bestScore = nil, math.huge
    local now = os.clock()
    for _, t in ipairs(M.targets) do
        local pred = t.aim
        if C.lead > 0 then
            local okV, v = pcall(function() return pOf(t.root, "AssemblyLinearVelocity") or pOf(t.root, "Velocity") end)
            if okV and v and v.Magnitude > 0.1 then pred = pred + v * C.lead end
        end
        local sp, on = cam:WorldToViewportPoint(pred)
        if on and sp.Z > 0 then
            local dist3 = (pOf(t.root, "Position") - origin).Magnitude
            if dist3 <= C.maxDist then
                local dx, dy = sp.X - cx, sp.Y - cy
                local d2 = math.sqrt(dx * dx + dy * dy)
                if d2 <= C.fov then
                    local s = d2 + dist3 * 0.01
                    if t.armed then s = s * 0.7 end
                    if M.sticky == t.char and now < M.stickyAt then s = s * 0.4 end
                    if s < bestScore then bestScore = s; best = {t = t, pred = pred, dx = dx, dy = dy} end
                end
            end
        end
    end
    if not best then M.sticky = nil; return end
    M.sticky = best.t.char; M.stickyAt = now + 0.6
    if math.abs(best.dx) < 1.5 and math.abs(best.dy) < 1.5 then return end
    local k = math.clamp(0.55 / math.max(C.sens, 0.0005) * 0.004, 0.25, 0.9)
    local mx = math.clamp(best.dx * k, -900, 900)
    local my = math.clamp(best.dy * k, -900, 900)
    feed(mx, my)
end
-- ===== NO RECOIL (opposite mouse feed, zero CFrame writes) =====
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local function angles(cf)
    local lf = pOf(cf, "LookVector")
    return atan2(-lf.X, -lf.Z), math.asin(math.clamp(lf.Y, -1, 1))
end
local function wrap(a)
    while a > math.pi do a = a - 2 * math.pi end
    while a < -math.pi do a = a + 2 * math.pi end
    return a
end
conn(UIS.InputChanged, function(input)
    local ut = pOf(input, "UserInputType")
    if ut == Enum.UserInputType.MouseMovement or ut == Enum.UserInputType.Touch then
        local d = pOf(input, "Delta")
        if d and (math.abs(d.X) > 0 or math.abs(d.Y) > 0) then M.inputAt = os.clock() end
    end
end)
local function nrStep()
    if not C.nr then M.last = nil; return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local okT, ct = pcall(function() return cam.CameraType end)
    local okCu, custom = pcall(function() return Enum.CameraType.Custom end)
    if okT and okCu and ct ~= custom then M.last = nil; return end
    local ok, cf = pcall(function() return cam.CFrame end)
    if not ok then return end
    local y, p = angles(cf)
    local now = os.clock()
    local fresh = (now - M.inputAt) < 0.032 or (now - M.synthAt) < 0.032
    if fresh or not M.last then M.last = {y = y, p = p}; return end
    local dy, dp = wrap(y - M.last.y), p - M.last.p
    local mag = math.sqrt(dy * dy + dp * dp)
    if mag <= 0.002 or mag > 0.25 then M.last = {y = y, p = p}; return end
    local s = math.max(C.sens, 0.0005)
    feed(dy / s, dp / s)
end
-- ===== ESP: CHAMS + SKELETON ONLY =====
local R15 = {
    {"Head", "Neck"}, {"Neck", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
    {"UpperTorso", "LeftUpperArm"}, {"LeftUpperArm", "LeftLowerArm"}, {"LeftLowerArm", "LeftHand"},
    {"UpperTorso", "RightUpperArm"}, {"RightUpperArm", "RightLowerArm"}, {"RightLowerArm", "RightHand"},
    {"LowerTorso", "LeftUpperLeg"}, {"LeftUpperLeg", "LeftLowerLeg"}, {"LeftLowerLeg", "LeftFoot"},
    {"LowerTorso", "RightUpperLeg"}, {"RightUpperLeg", "RightLowerLeg"}, {"RightLowerLeg", "RightFoot"},
}
local R6 = {{"Head", "Torso"}, {"Torso", "Left Arm"}, {"Torso", "Right Arm"}, {"Torso", "Left Leg"}, {"Torso", "Right Leg"}}
local function chamsFor(char)
    local h = M.hl[char]
    if h and aliveObj(h) then return h end
    local parent = (M.gui and aliveObj(M.gui)) and M.gui or pOf(LP, "PlayerGui")
    local ok, o = pcall(function()
        local x = Instance.new("Highlight")
        x.Adornee = char; x.FillTransparency = 0.25; x.OutlineTransparency = 0
        x.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop; x.Enabled = false; x.Parent = parent
        return x
    end)
    if ok then M.hl[char] = o end
    return o
end
local function bonesFor(char)
    local b = M.bones[char]
    if b and b.lines then return b end
    local isR15 = pcall(function() return char:FindFirstChild("UpperTorso") ~= nil end) and char:FindFirstChild("UpperTorso") ~= nil
    local def = isR15 and R15 or R6
    local lines = {}
    if canDraw() then
        for i = 1, #def do
            local ok, l = pcall(function() return Drawing.new("Line") end)
            if ok and l then
                pcall(function() l.Visible = false; l.Thickness = 1.6; l.Transparency = 0 end)
                lines[i] = l
            else break end
        end
    end
    b = {def = def, lines = lines}; M.bones[char] = b
    return b
end
local function bonePos(char, name)
    local o = char:FindFirstChild(name)
    if not o then return nil end
    local p = pOf(o, "Position")
    if p and p.X ~= nil and p.Z ~= nil then return p end
end
local function espStep(cam)
    for _, h in pairs(M.hl) do pcall(function() h.Enabled = false end) end
    for _, b in pairs(M.bones) do for _, l in ipairs(b.lines) do pcall(function() l.Visible = false end) end end
    if not C.esp then return end
    local origin = pOf(cam.CFrame, "Position")
    local mt = myTeam()
    for _, t in ipairs(M.targets) do
        if (pOf(t.root, "Position") - origin).Magnitude <= C.maxDist then
            local col = (t.team ~= "" and mt ~= "" and t.team == mt) and COL_TEAM or (t.isBot and COL_BOT or COL_ENEMY)
            local h = chamsFor(t.char)
            if h then pcall(function() h.Adornee = t.char; h.FillColor = col; h.OutlineColor = col; h.Enabled = true end) end
            local b = bonesFor(t.char)
            for i, bone in ipairs(b.def) do
                local l = b.lines[i]; if not l then break end
                local a, c = bonePos(t.char, bone[1]), bonePos(t.char, bone[2])
                if a and c then
                    local sa, oa = cam:WorldToViewportPoint(a)
                    local sc, oc = cam:WorldToViewportPoint(c)
                    if oa and oc and sa.Z > 0 and sc.Z > 0 then
                        pcall(function() l.From = Vector2.new(sa.X, sa.Y); l.To = Vector2.new(sc.X, sc.Y); l.Color = col; l.Visible = true end)
                    end
                end
            end
        end
    end
    for char, h in pairs(M.hl) do if not aliveObj(char) or dead(char) then pcall(function() h:Destroy() end); M.hl[char] = nil end end
    for char, b in pairs(M.bones) do
        if not aliveObj(char) or dead(char) then for _, l in ipairs(b.lines) do pcall(function() l:Remove() end) end; M.bones[char] = nil end
    end
end
-- ===== UI =====
local function uconn(sig, fn) conn(sig, fn) end
local function corner(o, r) pcall(function() local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o end) end
local function mk(cls, props, parent)
    local ok, o = pcall(function()
        local x = Instance.new(cls)
        for k, v in pairs(props) do pcall(function() x[k] = v end) end
        x.Parent = parent; return x
    end)
    return ok and o or nil
end
local function uiParent()
    local pg = LP and LP:FindFirstChild("PlayerGui")
    if not pg and LP then local ok, w = pcall(function() return LP:WaitForChild("PlayerGui", 3) end); if ok then pg = w end end
    if not pg and type(gethui) == "function" then local ok, h = pcall(gethui); if ok then pg = h end end
    return pg
end
local function rebuildUI()
    if M.gui then pcall(function() M.gui:Destroy() end) end
    local pg = uiParent(); if not pg then return false end
    local sg = mk("ScreenGui", {Name = "BWBrutal", ResetOnSpawn = false, DisplayOrder = 999, IgnoreGuiInset = true}, pg)
    if not sg then return false end
    M.gui = sg
    local win = mk("Frame", {Name = "Win", Size = UDim2.fromOffset(216, 148), Position = UDim2.new(0, 12, 0, 60),
        BackgroundColor3 = Color3.fromRGB(18, 20, 28), BorderSizePixel = 0, Active = true, ZIndex = 2}, sg)
    corner(win, 12); M.win = win; if not win then return false end
    mk("TextLabel", {Size = UDim2.new(1, -44, 0, 20), Position = UDim2.new(0, 10, 0, 8), BackgroundTransparency = 1,
        Text = "BW BRUTAL · HEAD ONLY", TextColor3 = Color3.fromRGB(255, 90, 90),
        Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left}, win)
    local close = mk("TextButton", {Size = UDim2.fromOffset(30, 26), Position = UDim2.new(1, -36, 0, 5),
        BackgroundColor3 = Color3.fromRGB(40, 44, 56), Text = "x", TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold, TextSize = 15, BorderSizePixel = 0}, win)
    corner(close, 6)
    if close then uconn(close.Activated, function() win.Visible = false end) end
    local function btn(key, label, y, col)
        local b = mk("TextButton", {Size = UDim2.new(1, -20, 0, 28), Position = UDim2.new(0, 10, 0, y),
            BackgroundColor3 = col, Text = label .. ": " .. (C[key] and "ON" or "OFF"),
            TextColor3 = Color3.fromRGB(15, 17, 22), Font = Enum.Font.GothamBold, TextSize = 12,
            BorderSizePixel = 0, AutoButtonColor = false, Active = true}, win)
        corner(b, 7)
        if b then uconn(b.Activated, function()
            C[key] = not C[key]
            b.Text = label .. ": " .. (C[key] and "ON" or "OFF")
            b.BackgroundColor3 = C[key] and col or Color3.fromRGB(48, 52, 64)
        end) end
    end
    btn("aim", "HEAD AIMBOT", 38, Color3.fromRGB(255, 90, 90))
    btn("esp", "CHAMS + SKEL", 72, Color3.fromRGB(90, 230, 140))
    btn("nr", "NO RECOIL", 106, Color3.fromRGB(90, 190, 255))
    local floatBtn = mk("TextButton", {Size = UDim2.fromOffset(48, 48), Position = UDim2.new(1, -60, 0, 12),
        BackgroundColor3 = Color3.fromRGB(255, 90, 90), Text = "B", TextColor3 = Color3.fromRGB(15, 17, 22),
        Font = Enum.Font.GothamBold, TextSize = 20, BorderSizePixel = 0, Active = true, AutoButtonColor = false, ZIndex = 10}, sg)
    corner(floatBtn, 14); M.btn = floatBtn
    if floatBtn then
        uconn(floatBtn.Activated, function() win.Visible = not win.Visible end)
        local drag, startP, startU, touch = false, nil, nil, nil
        uconn(floatBtn.InputBegan, function(input)
            local ut = pOf(input, "UserInputType")
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                drag, startP, startU, touch = true, pOf(input, "Position"), pOf(floatBtn, "Position"), input
            end
        end)
        uconn(UIS.InputChanged, function(input)
            if not drag or input ~= touch then return end
            local delta = pOf(input, "Position") - startP
            floatBtn.Position = UDim2.new(startU.X.Scale, startU.X.Offset + delta.X, startU.Y.Scale, startU.Y.Offset + delta.Y)
        end)
        uconn(UIS.InputEnded, function(input) if drag and input == touch then drag = false; touch = nil end end)
    end
    uconn(UIS.InputBegan, function(input, gp) if not gp and pOf(input, "KeyCode") == Enum.KeyCode.RightShift then win.Visible = not win.Visible end end)
    local parName = "nil"
    pcall(function() parName = tostring(sg.Parent and sg.Parent.Name or "nil") end)
    log("UI ready · parent=" .. parName)
    return true
end
local function uiAlive()
    local sg = M.gui
    if not sg then return false end
    local ok, p = pcall(function() return sg.Parent end)
    return ok and p ~= nil
end
function M.unload()
    if not M.alive then return end
    M.alive = false
    pcall(function() RS:UnbindFromRenderStep("BW_BRUTAL") end)
    for _, c in ipairs(M.conns) do pcall(function() c:Disconnect() end) end
    for _, h in pairs(M.hl) do pcall(function() h:Destroy() end) end
    for _, b in pairs(M.bones) do for _, l in ipairs(b.lines) do pcall(function() l:Remove() end) end end
    if M.gui then pcall(function() M.gui:Destroy() end) end
    M.hl, M.bones, M.gui, M.win, M.btn = {}, {}, nil, nil, nil
    if ENV.__BWBRUTAL == M then ENV.__BWBRUTAL = nil end
    log("unloaded")
end
log("boot · head-only mouse aim (no camera writes) + chams/skeleton + norecoil · placeId=" .. tostring(game.PlaceId))
if not pcall(rebuildUI) or not uiAlive() then
    task.spawn(function()
        for i = 1, 60 do
            if not M.alive then return end
            LP = PS.LocalPlayer
            if uiAlive() then return end
            if pcall(rebuildUI) and uiAlive() then return end
            task.wait(0.25)
        end
        log("UI could not be created (check console above)")
    end)
end
conn(RS.Heartbeat, function()
    if not M.alive then return end
    local now = os.clock()
    if now >= M.scanAt then
        M.scanAt = now + 0.15
        LP = PS.LocalPlayer
        local ok, err = pcall(refreshTargets)
        if not ok then log("scan: " .. tostring(err)) end
        if not uiAlive() then pcall(rebuildUI) end
    end
end)
pcall(function()
    RS:BindToRenderStep("BW_BRUTAL", Enum.RenderPriority.Camera.Value + 1, function()
        if not M.alive then return end
        local cam = workspace.CurrentCamera
        if not cam then return end
        local ok, err = pcall(function() aimStep(); nrStep(); espStep(cam) end)
        if not ok then log("step: " .. tostring(err)) end
    end)
end)
log("loaded · mouse-input head-only aim + chams/skeleton + norecoil · no hooks/remotes")
return M
