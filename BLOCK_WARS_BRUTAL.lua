-- lang: Luau · file: BLOCK_WARS_BRUTAL.lua · target: Block Wars (132768098780837) · Delta/mobile · <20k
-- v1.9: ALL OFF on boot. Head-only aim, chams+skeleton, optional norecoil. No input injection, no hooks/remotes/key.
local PS = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local LP = PS.LocalPlayer
local ENV = (type(getgenv) == "function" and getgenv()) or _G
local old = ENV.__BWBRUTAL
if old and old.unload then pcall(old.unload) end
local C = {aim = false, esp = false, nr = false, lead = 0.08, fov = 500, maxDist = 2000}
local M = {
  alive = true, conns = {}, hl = {}, bones = {}, targets = {}, bound = false,
  scanAt = 0, espAt = 0, uiAt = 0, sticky = nil, stickyAt = 0, baseFov = nil,
  last = nil, inputAt = -99, camWrites = 0, rebuilds = 0, useHui = false,
  gui = nil, win = nil, btn = nil,
}
ENV.__BWBRUTAL = M
local syncRender
local function clearEsp()
  for _, h in pairs(M.hl) do pcall(function() h.Enabled = false end) end
  for _, b in pairs(M.bones) do for _, l in ipairs(b.lines) do pcall(function() l.Visible = false end) end end
end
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
local hasDraw = nil
local function canDraw()
  if hasDraw ~= nil then return hasDraw end
  hasDraw = pcall(function() return (typeof and typeof(Drawing) == "table") or type(Drawing) == "table" end)
  return hasDraw
end
local function customCam(cam)
  local okT, ct = pcall(function() return cam.CameraType end)
  local okC, custom = pcall(function() return Enum.CameraType.Custom end)
  return (not okT) or (not okC) or ct == custom
end
local function zoomed(cam)
  local ok, f = pcall(function() return tonumber(cam.FieldOfView) end)
  if not ok or not f then return false end
  if not M.baseFov then M.baseFov = f end
  return math.abs(f - M.baseFov) > 1.5
end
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
    list[#list + 1] = {char = char, root = root, aim = aim, armed = armed, isBot = isBot, team = team}
  end
  for _, pl in ipairs(PS:GetPlayers()) do add(pOf(pl, "Character"), pl, false) end
  if #list >= 12 then M.targets = list; return end
  local budget, q = 60, workspace:GetChildren()
  local qi = 1
  while qi <= #q and budget > 0 and #list < 12 do
    local o = q[qi]; qi = qi + 1; budget = budget - 1
    if o ~= pOf(LP, "Character") and o:IsA("Model") and not seen[o] then
      local h = humanoid(o)
      if h and (pOf(h, "Health") or 0) > 0 then
        local tm = tostring(attr(o, "TeamId") or "")
        if mt == "" or tm == "" or tm ~= mt then add(o, nil, true) end
      end
      local ch = o:GetChildren()
      for j = 1, #ch do q[#q + 1] = ch[j] end
    end
  end
  M.targets = list
end
local COL_ENEMY = Color3.fromRGB(255, 60, 60)
local COL_BOT = Color3.fromRGB(255, 155, 50)
local COL_TEAM = Color3.fromRGB(80, 255, 140)
local function aimStep()
  if not C.aim then M.sticky = nil; return end
  local cam = workspace.CurrentCamera
  if not cam or not customCam(cam) or zoomed(cam) or dead(pOf(LP, "Character")) then M.sticky = nil; return end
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
          if s < bestScore then bestScore = s; best = {t = t, pred = pred} end
        end
      end
    end
  end
  if not best then M.sticky = nil; return end
  M.sticky = best.t.char; M.stickyAt = now + 0.5
  local want = best.pred - origin
  if want.Magnitude < 0.01 then return end
  want = want.Unit
  local look = pOf(cam.CFrame, "LookVector")
  local dot = look:Dot(want)
  if dot > 1 then dot = 1 elseif dot < -1 then dot = -1 end
  local ang = math.acos(dot)
  if ang < 0.001 then return end
  local axis = look:Cross(want)
  if axis.Magnitude < 1e-5 then axis = pOf(cam.CFrame, "RightVector") or Vector3.new(1, 0, 0) end
  local ok = pcall(function()
    cam.CFrame = CFrame.new(origin) * CFrame.fromAxisAngle(axis.Unit, ang) * cam.CFrame
  end)
  if ok then M.camWrites = M.camWrites + 1 end
end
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
  if not cam or not customCam(cam) or zoomed(cam) then M.last = nil; return end
  local ok, cf = pcall(function() return cam.CFrame end)
  if not ok then return end
  local y, p = angles(cf)
  local now = os.clock()
  if (now - M.inputAt) < 0.032 or not M.last then M.last = {y = y, p = p}; return end
  local dy, dp = wrap(y - M.last.y), p - M.last.p
  local mag = math.sqrt(dy * dy + dp * dp)
  if mag <= 0.003 or mag > 0.15 then M.last = {y = y, p = p}; return end
  pcall(function()
    cam.CFrame = CFrame.new(pOf(cam.CFrame, "Position")) * CFrame.Angles(M.last.p, M.last.y, 0)
  end)
end
local R15 = {
  {"Head", "Neck"}, {"Neck", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
  {"UpperTorso", "LeftUpperArm"}, {"UpperTorso", "RightUpperArm"},
  {"LowerTorso", "LeftUpperLeg"}, {"LowerTorso", "RightUpperLeg"},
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
  if b and b.lines and aliveObj(b.refs.Head) then return b end
  local def = char:FindFirstChild("UpperTorso") and R15 or R6
  local refs = {}
  for _, bone in ipairs(def) do
    refs[bone[1]] = char:FindFirstChild(bone[1])
    refs[bone[2]] = char:FindFirstChild(bone[2])
  end
  local lines = {}
  if canDraw() then
    for i = 1, #def do
      local ok, l = pcall(function() return Drawing.new("Line") end)
      if ok and l then
        l.Visible = false; l.Thickness = 1.6; l.Transparency = 0
        lines[i] = l
      else break end
    end
  end
  b = {def = def, lines = lines, refs = refs}; M.bones[char] = b
  return b
end
local function espStep(cam)
  clearEsp()
  if not C.esp then return end
  local origin = pOf(cam.CFrame, "Position")
  local mt = myTeam()
  local best = {}
  for _, t in ipairs(M.targets) do
    local d = (pOf(t.root, "Position") - origin).Magnitude
    if d <= C.maxDist then
      if #best < 4 then
        best[#best + 1] = {t = t, d = d}
      elseif d < best[4].d then
        best[4] = {t = t, d = d}
      end
      for i = #best - 1, 1, -1 do
        if best[i].d > best[i + 1].d then
          best[i], best[i + 1] = best[i + 1], best[i]
        else break end
      end
    end
  end
  for i = 1, #best do
    local t = best[i].t
    local col = (t.team ~= "" and mt ~= "" and t.team == mt) and COL_TEAM or (t.isBot and COL_BOT or COL_ENEMY)
    local h = chamsFor(t.char)
    if h then
      local ok, err = pcall(function()
        h.Adornee = t.char; h.FillColor = col; h.OutlineColor = col; h.Enabled = true
      end)
      if not ok then log("chams: " .. tostring(err)) end
    end
    local b = bonesFor(t.char)
    local ok, err = pcall(function()
      for j, bone in ipairs(b.def) do
        local l = b.lines[j]; if not l then break end
        local a, c = b.refs[bone[1]], b.refs[bone[2]]
        if a and c then
          local sa, oa = cam:WorldToViewportPoint(a.Position)
          local sc, oc = cam:WorldToViewportPoint(c.Position)
          if oa and oc and sa.Z > 0 and sc.Z > 0 then
            l.From = Vector2.new(sa.X, sa.Y); l.To = Vector2.new(sc.X, sc.Y); l.Color = col; l.Visible = true
          end
        end
      end
    end)
    if not ok then log("skeleton: " .. tostring(err)) end
  end
  for char, h in pairs(M.hl) do if not aliveObj(char) or dead(char) then pcall(function() h:Destroy() end); M.hl[char] = nil end end
  for char, b in pairs(M.bones) do
    if not aliveObj(char) or dead(char) then for _, l in ipairs(b.lines) do l:Remove() end; M.bones[char] = nil end
  end
end
local function uconn(sig, fn) conn(sig, fn) end
local function mk(cls, props, parent)
  local ok, o = pcall(function()
    local x = Instance.new(cls)
    for k, v in pairs(props) do pcall(function() x[k] = v end) end
    x.Parent = parent; return x
  end)
  return ok and o or nil
end
local function getPG()
  local ok, pg = pcall(function() return LP and LP:FindFirstChild("PlayerGui") or nil end)
  return ok and pg or nil
end
local function getHui()
  if type(gethui) == "function" then local ok, h = pcall(gethui); if ok and h then return h end end
  return nil
end
local function getCore()
  local ok, c = pcall(function() return game:GetService("CoreGui") end)
  return ok and c or nil
end
local function uiParent()
  return getHui() or getCore() or getPG()
end
local function rebuildUI()
  if M.gui then pcall(function() M.gui:Destroy() end) end
  local pg = uiParent(); if not pg then return false end
  local sg = mk("ScreenGui", {Name = "BWBrutal", ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999, IgnoreGuiInset = false}, pg)
  if not sg then return false end
  pcall(function() sg.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets end)
  M.gui = sg
  local win = mk("Frame", {Name = "Win", Size = UDim2.fromOffset(210, 148), Position = UDim2.new(0, 10, 0, 92),
    BackgroundColor3 = Color3.fromRGB(18, 20, 28), BorderSizePixel = 0, Active = true, ZIndex = 2}, sg)
  M.win = win; if not win then return false end
  mk("TextLabel", {Size = UDim2.new(1, -40, 0, 20), Position = UDim2.new(0, 10, 0, 6), BackgroundTransparency = 1,
    Text = "BW BRUTAL · HEAD ONLY", TextColor3 = Color3.fromRGB(255, 90, 90),
    Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left}, win)
  local close = mk("TextButton", {Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -30, 0, 5),
    BackgroundColor3 = Color3.fromRGB(40, 44, 56), Text = "x", TextColor3 = Color3.new(1, 1, 1),
    Font = Enum.Font.GothamBold, TextSize = 14, BorderSizePixel = 0}, win)
  if close then uconn(close.Activated, function() win.Visible = false end) end
  local function btn(key, label, y, col)
    local b = mk("TextButton", {Size = UDim2.new(1, -20, 0, 28), Position = UDim2.new(0, 10, 0, y),
      BackgroundColor3 = col, Text = label .. ": " .. (C[key] and "ON" or "OFF"),
      TextColor3 = Color3.fromRGB(15, 17, 22), Font = Enum.Font.GothamBold, TextSize = 12,
      BorderSizePixel = 0, AutoButtonColor = false, Active = true}, win)
    if b then uconn(b.Activated, function()
      C[key] = not C[key]
      b.Text = label .. ": " .. (C[key] and "ON" or "OFF")
      b.BackgroundColor3 = C[key] and col or Color3.fromRGB(48, 52, 64)
      if C.aim then M.scanAt = 0 end
      if not C.esp then clearEsp() end
      syncRender()
    end) end
  end
  btn("aim", "HEAD AIMBOT", 36, Color3.fromRGB(255, 90, 90))
  btn("esp", "CHAMS + SKEL", 70, Color3.fromRGB(90, 230, 140))
  btn("nr", "NO RECOIL", 104, Color3.fromRGB(90, 190, 255))
  local floatBtn = mk("TextButton", {Size = UDim2.fromOffset(48, 48), Position = UDim2.new(1, -58, 0, 76),
    BackgroundColor3 = Color3.fromRGB(255, 90, 90), Text = "B", TextColor3 = Color3.fromRGB(15, 17, 22),
    Font = Enum.Font.GothamBold, TextSize = 20, BorderSizePixel = 0, Active = true, AutoButtonColor = false, ZIndex = 10}, sg)
  M.btn = floatBtn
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
      if not drag or input ~= touch or not startP then return end
      local p = pOf(input, "Position"); if not p then return end
      local delta = p - startP
      floatBtn.Position = UDim2.new(startU.X.Scale, startU.X.Offset + delta.X, startU.Y.Scale, startU.Y.Offset + delta.Y)
    end)
    uconn(UIS.InputEnded, function(input) if drag and input == touch then drag = false; touch = nil end end)
  end
  uconn(UIS.InputBegan, function(input, gp)
    if not gp and pOf(input, "KeyCode") == Enum.KeyCode.RightShift then win.Visible = not win.Visible end
  end)
  log("UI ready · parent=" .. tostring(pOf(pg, "Name") or "?"))
  return true
end
local function uiAlive()
  local sg = M.gui
  if not sg then return false end
  local ok, p = pcall(function() return sg.Parent end)
  return ok and p ~= nil
end
syncRender = function()
  local need = C.aim or C.nr
  if need and not M.bound then
    M.bound = true
    pcall(function() RS:BindToRenderStep("BW_BRUTAL", Enum.RenderPriority.Camera.Value + 1, function()
      if not M.alive then return end
      local ok, err = pcall(function() aimStep(); nrStep() end)
      if not ok then log("step: " .. tostring(err)) end
    end) end)
  elseif not need and M.bound then
    M.bound = false
    pcall(function() RS:UnbindFromRenderStep("BW_BRUTAL") end)
    M.sticky, M.last = nil, nil
  end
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
log("boot · v1.9 · everything OFF · placeId=" .. tostring(game.PlaceId))
if not pcall(rebuildUI) or not uiAlive() then
  task.spawn(function()
    for i = 1, 24 do
      if not M.alive or uiAlive() then return end
      LP = pOf(PS, "LocalPlayer") or LP
      if pcall(rebuildUI) and uiAlive() then return end
      task.wait(0.15)
    end
  end)
end
conn(RS.Heartbeat, function()
  if not M.alive then return end
  local now = os.clock()
  if now >= M.uiAt then
    M.uiAt = now + 1.0
    LP = pOf(PS, "LocalPlayer") or LP
    if not uiAlive() then
      M.rebuilds = M.rebuilds + 1
      if M.rebuilds >= 3 then M.useHui = true end
      if M.rebuilds <= 5 then
        pcall(rebuildUI)
      elseif not M.uiBlocked then
        M.uiBlocked = true
        log("UI blocked by game/executor (stopped rebuilding to prevent lag)")
      end
    else
      M.rebuilds = 0
    end
  end
  if not (C.aim or C.esp) then M.targets = {}; return end
  if now >= M.scanAt then
    M.scanAt = now + 0.4
    local ok, err = pcall(refreshTargets)
    if not ok then log("scan: " .. tostring(err)) end
  end
  local cam = workspace.CurrentCamera
  if C.esp and cam and now >= M.espAt then
    M.espAt = now + 0.125
    local ok, err = pcall(espStep, cam)
    if not ok then log("esp: " .. tostring(err)) end
  end
end)
log("loaded · everything OFF · no hooks/remotes · no input injection")
return M
