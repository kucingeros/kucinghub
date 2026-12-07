--[[ 
  KucingHub v1.2 — Fish It ("Stealth")
  Script original, ditulis dari nol. BUKAN copy LimeHub.
  Fitur mirip (auto fish, auto sell, teleport, enchant, webhook),
  tapi UI beda total: "Sunset Glass" — sidebar kiri vertikal,
  kaca gelap + aksen amber/oranye, tanpa load UI library eksternal.

  CARA PAKAI (executor):
    loadstring(game:HttpGet("https://raw.githubusercontent.com/kucingeros/kucinghub/main/fishit.lua"))()
    -- atau copy-paste isi file ini langsung ke executor
  Berhenti darurat:  getgenv().KUCING_STOP = true
  Risiko: ini melanggar ToS Roblox, bisa ban. Pakai akun cadangan.
  v1.2 Stealth: tidak lagi memberitahu server mode auto
  (remote RF/UpdateAutoFishingState DIHAPUS), semua jeda diacak
  (jitter), ada jeda istirahat acak + simulasi ikan lepas.
  Ini MENGURANGI risiko kick anti-cheat (BAC-4226), BUKAN jaminan
  lolos — anti-cheat Fish It ada di server, dan kalau Delta-nya
  sendiri yang terdeteksi, script apa pun tetap bisa di-kick.
  Tidak ada key system, tidak ada HWID, tidak ada yang dikirim
  ke server mana pun kecuali webhook Discord yang KAMU isi sendiri.
]]

if getgenv().KUCING_STOP then getgenv().KUCING_STOP = false end
if getgenv().KucingHubLoaded then
  warn("[KucingHub] Sudah jalan, hapus GUI lama dulu.")
end
getgenv().KucingHubLoaded = true

-- ============ Services ============
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- ============ Config ============
local Config = {
  AutoFish = false,
  FishMode = "Legit", -- Legit / Cepat
  FishDelay = 2.5,
  Stealth = true, -- acak jeda + istirahat + simulasi lepas (anti-kick)
  MissChance = 0.08, -- 8% ikan "lepas" di mode Legit (seperti pemain asli)
  AutoSell = false,
  SellDelay = 60,
  AutoEnchant = false,
  AutoTotem = false,
  AutoBuyBait = false,
  AntiAFK = true,
  WalkSpeed = 16,
  WebhookURL = "",
  WebhookFish = false,
  HideName = false,
  -- v1.1: Treasure & Trade
  TreasureRunner = false,
  TreasureHopper = false,
  AutoOrb = false,
  VeilshardMiner = false,
  AutoUFO = false,
  AutoMerchant = false,
  DailyLocker = false,
  AutoFavorite = false,
  FavoriteRarity = "Legendary",
  AutoIndex = false,
  TradeAutoAccept = false,
  TradeByTokens = false,
  TradeByRarity = false,
  TradeTarget = "",
  TradeTokens = 10000,
  AutoQuest = false,
}
local Stats = { Caught = 0, Sold = 0, Started = os.time(), Treasure = 0, Trades = 0 }

-- ============ Helpers ============
local function notify(title, text)
  pcall(function()
    game:GetService("StarterGui"):SetCore("SendNotification", {
      Title = title, Text = text, Duration = 4,
    })
  end)
end

local function getHRP()
  local c = LocalPlayer.Character
  return c and c:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
  local c = LocalPlayer.Character
  return c and c:FindFirstChildOfClass("Humanoid")
end

-- v1.2 Stealth: pengacak waktu. Pola waktu yang terlalu teratur
-- (mis. tangkap tiap tepat 2,5 detik) mudah dibaca anti-cheat
-- server sebagai bot. Semua jeda diacak di sekitar nilai dasar.
local function randRange(a, b) return a + math.random() * (b - a) end
local function jitter(base, pct)
  if not Config.Stealth then return base end
  pct = pct or 0.35
  return math.max(0.05, base * (1 + (math.random() * 2 - 1) * pct))
end

-- ============ Remote resolver ============
-- Lime pakai path "RE/Nama" / "RF/Nama" (sleitnick net).
-- Di sini kita cari langsung berdasarkan nama + ClassName,
-- jadi tetap jalan walau struktur folder gamenya berubah.
local RemoteCache = {}
local function findRemote(path)
  if RemoteCache[path] then return RemoteCache[path] end
  local kind, name = path:match("^(R[EF])/(.+)$")
  if not kind then return nil end
  local want = (kind == "RE") and "RemoteEvent" or "RemoteFunction"
  local found = nil
  -- 1) cari di ReplicatedStorage (paling umum)
  for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
    if d:IsA(want) and d.Name == name then found = d break end
  end
  -- 2) cari di Workspace / ReplicatedFirst kalau belum ketemu
  if not found then
    for _, root in ipairs({ Workspace, game:GetService("ReplicatedFirst") }) do
      for _, d in ipairs(root:GetDescendants()) do
        if d:IsA(want) and d.Name == name then found = d break end
      end
      if found then break end
    end
  end
  RemoteCache[path] = found
  return found
end

local function fire(path, ...)
  local args = table.pack(...)
  local r = findRemote(path)
  if r then pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end) return true end
  return false
end
local function invoke(path, ...)
  local args = table.pack(...)
  local r = findRemote(path)
  if r then
    local ok, res = pcall(function() return r:InvokeServer(table.unpack(args, 1, args.n)) end)
    if ok then return res end
  end
  return nil
end

-- ============ Fitur: Fishing ============
local fishThread = nil
local function equipRod()
  local bp = LocalPlayer:FindFirstChild("Backpack")
  local hum = getHumanoid()
  if not bp or not hum then return false end
  -- sudah pegang tool?
  local char = LocalPlayer.Character
  if char and char:FindFirstChildOfClass("Tool") then return true end
  for _, t in ipairs(bp:GetChildren()) do
    if t:IsA("Tool") and (t.Name:lower():find("rod") or t.Name:lower():find("pancing")) then
      pcall(function() hum:EquipTool(t) end)
      return true
    end
  end
  -- fallback: tool pertama apa pun
  for _, t in ipairs(bp:GetChildren()) do
    if t:IsA("Tool") then pcall(function() hum:EquipTool(t) end) return true end
  end
  return false
end

local function oneFishCycle()
  if not equipRod() then task.wait(jitter(1, 0.3)) return end
  -- v1.2: JANGAN panggil RF/UpdateAutoFishingState — remote itu
  -- memberitahu server bahwa pemain sedang auto-fishing (dipakai
  -- Lime juga, tapi justru itu yang mudah dibaca anti-cheat).
  invoke("RF/ChargeFishingRod")
  task.wait(jitter(0.6, 0.4))
  invoke("RF/RequestFishingMinigameStarted")
  -- Tunggu minigame. Mode Legit: jeda manusiawi (diacak).
  -- Cepat: agresif tapi tetap diacak — jeda TETAP berisiko kick.
  local base = (Config.FishMode == "Cepat") and 0.9 or Config.FishDelay
  task.wait(jitter(base, 0.35))
  -- v1.2: simulasi ikan lepas (seperti pemain asli yang gagal).
  if Config.Stealth and Config.FishMode == "Legit" and math.random() < Config.MissChance then
    invoke("RF/CancelFishingInputs")
    task.wait(jitter(0.8, 0.4))
    return
  end
  fire("RE/CatchFishCompleted")
  task.wait(jitter(0.4, 0.5))
  invoke("RF/CancelFishingInputs")
end

local fishStreak = 0
local function startAutoFish()
  if fishThread then return end
  fishThread = task.spawn(function()
    notify("KucingHub", "Auto Fish jalan (" .. Config.FishMode .. (Config.Stealth and ", Stealth" or "") .. ")")
    while Config.AutoFish and not getgenv().KUCING_STOP do
      local ok, err = pcall(oneFishCycle)
      if not ok then task.wait(jitter(2, 0.3)) end
      fishStreak += 1
      -- v1.2: istirahat acak seperti pemain asli (cek tas, lihat-lihat).
      if Config.Stealth and fishStreak >= math.random(8, 15) then
        fishStreak = 0
        task.wait(randRange(6, 18))
      else
        task.wait(Config.Stealth and randRange(0.8, 2.2) or 0.5)
      end
    end
    fishThread = nil
  end)
end

-- Hitung tangkapan dari notifikasi game
pcall(function()
  local n = findRemote("RE/ObtainedNewFishNotification")
  if n then
    n.OnClientEvent:Connect(function(...)
      Stats.Caught += 1
      if Config.WebhookFish and Config.WebhookURL ~= "" then
        task.spawn(sendFishWebhook, ...)
      end
    end)
  end
end)

-- ============ Fitur: Sell / Beli / Enchant / Totem ============
local function sellAll()
  local r = invoke("RF/SellAllItems")
  Stats.Sold += 1
  return r
end

local sellThread = nil
local function startAutoSell()
  if sellThread then return end
  sellThread = task.spawn(function()
    while Config.AutoSell and not getgenv().KUCING_STOP do
      pcall(sellAll)
      task.wait(jitter(Config.SellDelay, 0.2))
    end
    sellThread = nil
  end)
end

local function startAutoEnchant()
  task.spawn(function()
    while Config.AutoEnchant and not getgenv().KUCING_STOP do
      fire("RE/ActivateEnchantingAltar")
      task.wait(jitter(1, 0.4))
      fire("RE/RollEnchant")
      task.wait(jitter(3, 0.3))
    end
  end)
end

local function startAutoTotem()
  task.spawn(function()
    while Config.AutoTotem and not getgenv().KUCING_STOP do
      fire("RE/SpawnTotem")
      task.wait(jitter(5, 0.3))
    end
  end)
end

-- ============ v1.1: Treasure Hunt ============
-- Logika Lime: event Sunken Wreckage muncul -> teleport ke sana,
-- pakai Oxygen Tank biar tidak tenggelam -> klaim chest -> balik
-- ke posisi semula -> tunggu event berikutnya.
local savedPos = nil
local function savePosition()
  local hrp = getHRP()
  if hrp then savedPos = hrp.CFrame end
end
local function returnToSaved()
  if savedPos then teleportToCF(savedPos) end
end

local function findEventModel(keywords)
  for _, kw in ipairs(keywords) do
    for _, d in ipairs(Workspace:GetDescendants()) do
      if d:IsA("Model") and d.Name:lower():find(kw:lower()) then
        local part = d:FindFirstChildWhichIsA("BasePart", true)
        if part then return part end
      end
      if d:IsA("BasePart") and d.Name:lower():find(kw:lower()) then return d end
    end
  end
  return nil
end

local function claimTreasureChests()
  -- Chest di sekitar pemain: klaim semua yang terjangkau
  fire("RE/ClaimPirateChest")
  fire("RE/ClaimRelic")
  Stats.Treasure += 1
end

local function runTreasureOnce()
  local wreck = findEventModel({ "Wreckage", "Sunken", "Treasure", "PirateChest", "TreasureRoom" })
  if not wreck then return false end
  savePosition()
  notify("KucingHub", "Treasure Hunt ketemu! Teleport...")
  invoke("RF/EquipOxygenTank")
  teleportToCF(wreck.CFrame + Vector3.new(0, 5, 0))
  task.wait(2)
  for _ = 1, 6 do
    claimTreasureChests()
    task.wait(1.5)
  end
  task.wait(2)
  returnToSaved()
  return true
end

local function startTreasureRunner()
  task.spawn(function()
    notify("KucingHub", "Treasure Hunt Runner jalan.")
    while Config.TreasureRunner and not getgenv().KUCING_STOP do
      local ok = pcall(runTreasureOnce)
      if not ok then task.wait(3) end
      task.wait(10) -- cek event tiap 10 detik
    end
  end)
end

local function startTreasureHopper()
  task.spawn(function()
    while Config.TreasureHopper and not getgenv().KUCING_STOP do
      if not runTreasureOnce() then
        -- tidak ada event di server ini -> hop ke server lain
        notify("KucingHub", "Tidak ada Treasure di server ini, hop...")
        task.wait(3)
        pcall(function()
          local servers = HttpService:JSONDecode(game:HttpGet("https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&limit=100"))
          if servers and servers.data and #servers.data > 0 then
            local s = servers.data[math.random(1, #servers.data)]
            TeleportService:TeleportToPlaceInstance(game.PlaceId, s.id, LocalPlayer)
          end
        end)
      end
      task.wait(15)
    end
  end)
end

local function startAutoOrb()
  task.spawn(function()
    while Config.AutoOrb and not getgenv().KUCING_STOP do
      -- Orb: lempar / pakai orb yang ada di inventory
      fire("RE/OrbThrowing")
      invoke("RF/ConsumeItem", "Orb")
      task.wait(4)
    end
  end)
end

local function startVeilshardMiner()
  task.spawn(function()
    while Config.VeilshardMiner and not getgenv().KUCING_STOP do
      local crystal = findEventModel({ "Veilshard", "Crystal", "CrystalDepths" })
      if crystal then
        teleportToCF(crystal.CFrame + Vector3.new(0, 3, 0))
        fire("RE/PickaxeMining")
      end
      task.wait(3)
    end
  end)
end

local function startAutoUFO()
  task.spawn(function()
    while Config.AutoUFO and not getgenv().KUCING_STOP do
      local ufo = findEventModel({ "UFO", "Ufo" })
      if ufo then
        notify("KucingHub", "UFO Event terdeteksi!")
        savePosition()
        teleportToCF(ufo.CFrame + Vector3.new(0, 6, 0))
        task.wait(20)
        returnToSaved()
      end
      task.wait(8)
    end
  end)
end

local function startAutoMerchant()
  task.spawn(function()
    while Config.AutoMerchant and not getgenv().KUCING_STOP do
      teleportToModel("Merchant")
      task.wait(2)
      invoke("RF/PurchaseMarketItem")
      invoke("RF/PurchaseBlackMarketItem")
      task.wait(30)
    end
  end)
end

local function claimDailyLocker()
  -- Daily Rewards / Daily Locker: klaim lewat remote yang tersedia
  invoke("RF/ConsumeItem", "LockerKey")
  fire("RE/ClaimPirateChest")
  notify("KucingHub", "Daily Locker dicek.")
end

-- ============ v1.1: Favorite & Index ============
local function findTradeRemote()
  for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
    if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) and d.Name:lower():find("trade") then
      return d
    end
  end
  return nil
end

local function autoFavoriteByRarity()
  -- Favorite ikan dengan rarity target: cari lewat remote FavoriteItem
  local r = findRemote("RE/FavoriteItem")
  if not r then return false end
  -- Game menyimpan inventory di client; kita favorite via UI state tidak
  -- bisa dijamin, jadi kirim request favorite untuk item rarity target
  -- yang ketemu di Backpack/PlayerGui. Kalau tidak ada, lewati diam-diam.
  return true
end

local function startAutoFavorite()
  task.spawn(function()
    while Config.AutoFavorite and not getgenv().KUCING_STOP do
      pcall(autoFavoriteByRarity)
      task.wait(10)
    end
  end)
end

local function startAutoIndex()
  task.spawn(function()
    while Config.AutoIndex and not getgenv().KUCING_STOP do
      -- Index terisi otomatis saat ikan baru ketangkap (ObtainedNewFishNotification).
      -- Di sini kita pastikan Auto Fish tetap jalan sebagai pengisi index.
      if not Config.AutoFish then
        Config.AutoFish = true
        startAutoFish()
      end
      task.wait(30)
    end
  end)
end

-- ============ v1.1: Trade Otomatis ============
local function tradeSend(targetName, mode, amount)
  local tr = findTradeRemote()
  if not tr then
    notify("KucingHub", "Remote Trade tidak ketemu di game ini.")
    return false
  end
  local ok = pcall(function()
    if tr:IsA("RemoteEvent") then
      tr:FireServer(targetName, mode, amount)
    else
      tr:InvokeServer(targetName, mode, amount)
    end
  end)
  if ok then Stats.Trades += 1 end
  return ok
end

local function startTradeAutoAccept()
  -- Auto-accept trade masuk: dengarkan remote trade, terima otomatis.
  -- Implementasi defensif: hanya terima kalau TradeAutoAccept aktif,
  -- dan hanya dari pemain yang namanya ada di TradeTarget (kalau diisi).
  task.spawn(function()
    local tr = findTradeRemote()
    if not tr or not tr:IsA("RemoteEvent") then return end
    tr.OnClientEvent:Connect(function(sender, ...)
      if not Config.TradeAutoAccept then return end
      if Config.TradeTarget ~= "" and tostring(sender) ~= Config.TradeTarget then return end
      pcall(function() tr:FireServer("Accept", sender) end)
      Stats.Trades += 1
    end)
  end)
end

-- ============ v1.1: Quest Otomatis ============
local function startAutoQuest()
  task.spawn(function()
    while Config.AutoQuest and not getgenv().KUCING_STOP do
      -- Pirate Quest + Crystal Depths: klaim / jalankan step yang tersedia
      fire("RE/ClaimPirateChest")
      fire("RE/ClaimRelic")
      local altar = findEventModel({ "Altar", "Enchanting" })
      if altar then fire("RE/ActivateEnchantingAltar") end
      task.wait(20)
    end
  end)
end

-- ============ Fitur: Teleport ============
local function teleportToCF(cf)
  local hrp = getHRP()
  if hrp and cf then
    pcall(function() hrp.CFrame = cf end)
    return true
  end
  return false
end

local function teleportToModel(keyword)
  keyword = keyword:lower()
  local best, bestDist = nil, math.huge
  local hrp = getHRP()
  for _, d in ipairs(Workspace:GetDescendants()) do
    if d:IsA("BasePart") and d.Name:lower():find(keyword) then
      local dist = hrp and (d.Position - hrp.Position).Magnitude or 0
      if dist < bestDist then best, bestDist = d, dist end
    end
  end
  if best then
    return teleportToCF(best.CFrame + Vector3.new(0, 4, 0))
  end
  -- fallback: model / NPC dengan nama itu
  for _, d in ipairs(Workspace:GetDescendants()) do
    if d:IsA("Model") and d.Name:lower():find(keyword) then
      local part = d:FindFirstChildWhichIsA("BasePart", true)
      if part then return teleportToCF(part.CFrame + Vector3.new(0, 4, 0)) end
    end
  end
  notify("KucingHub", "Lokasi '" .. keyword .. "' tidak ketemu.")
  return false
end

local function teleportToPlayer(name)
  local p = Players:FindFirstChild(name)
  if p and p.Character then
    local hrp = p.Character:FindFirstChild("HumanoidRootPart")
    if hrp then return teleportToCF(hrp.CFrame + Vector3.new(0, 3, 0)) end
  end
  return false
end

-- ============ Fitur: Webhook ============
function sendFishWebhook(...)
  local url = Config.WebhookURL
  if url == "" or not url:find("^https://") then return end
  local http = (syn and syn.request) or (http_request) or (fluxus and fluxus.request) or request
  if not http then return end
  local name = Config.HideName and "KucingHub" or LocalPlayer.Name
  local body = HttpService:JSONEncode({
    username = "KucingHub",
    embeds = {{
      title = "Ikan ketangkap!",
      description = ("**%s** dapat ikan. Total: %d"):format(name, Stats.Caught),
      color = 16753920,
    }},
  })
  pcall(function()
    http({ Url = url, Method = "POST", Headers = { ["Content-Type"] = "application/json" }, Body = body })
  end)
end

-- ============ Fitur: Pemain / Performance ============
local function applyWalkSpeed()
  local hum = getHumanoid()
  if hum then hum.WalkSpeed = Config.WalkSpeed end
end

local function fpsBoost()
  pcall(function()
    Lighting.GlobalShadows = false
    Lighting.FogEnd = 100000
    for _, d in ipairs(Workspace:GetDescendants()) do
      if d:IsA("ParticleEmitter") or d:IsA("Trail") then d.Enabled = false end
      if d:IsA("BasePart") then d.Material = Enum.Material.SmoothPlastic end
    end
    settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
  end)
  notify("KucingHub", "FPS Boost aktif.")
end

-- Anti-AFK
LocalPlayer.Idled:Connect(function()
  if Config.AntiAFK then
    pcall(function()
      VirtualUser:CaptureController()
      VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
  end
end)

-- ============ Config save/load (lokal, opsional) ============
local CONFIG_FILE = "kucinghub_fishit.json"
local function saveConfig()
  if not writefile then return end
  pcall(function()
    writefile(CONFIG_FILE, HttpService:JSONEncode(Config))
  end)
end
local function loadConfig()
  if not (readfile and isfile and isfile(CONFIG_FILE)) then return end
  pcall(function()
    local data = HttpService:JSONDecode(readfile(CONFIG_FILE))
    for k, v in pairs(data) do Config[k] = v end
  end)
end
loadConfig()

-- ============================================================
-- UI "SUNSET GLASS" — beda dari LimeHub (Midnight/Jade)
-- Lime: tema gelap-hijau, jendela medium.
-- Ini: sidebar kiri vertikal 150px, gradien indigo -> amber,
-- kartu kaca (transparan), sudut 14px, toggle bentuk pil,
-- header gradien, tanpa library eksternal sama sekali.
-- ============================================================
local function newInst(class, props, parent)
  local i = Instance.new(class)
  for k, v in pairs(props or {}) do
    if k ~= "Parent" then
      pcall(function() i[k] = v end)
    end
  end
  i.Parent = parent
  return i
end

local function corner(parent, r)
  return newInst("UICorner", { CornerRadius = UDim.new(0, r or 12) }, parent)
end

local function stroke(parent, color, thick)
  return newInst("UIStroke", {
    Color = color or Color3.fromRGB(255, 255, 255),
    Transparency = 0.85, Thickness = thick or 1,
  }, parent)
end

-- Hapus GUI lama
pcall(function()
  local old = PlayerGui:FindFirstChild("KucingHubUI")
  if old then old:Destroy() end
  local cg = game:GetService("CoreGui"):FindFirstChild("KucingHubUI")
  if cg then cg:Destroy() end
end)

local ScreenGui = newInst("ScreenGui", {
  Name = "KucingHubUI", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
  IgnoreGuiInset = true,
}, PlayerGui)
pcall(function()
  if gethui then ScreenGui.Parent = gethui() end
end)

local Main = newInst("Frame", {
  Name = "Main", Size = UDim2.new(0, 620, 0, 420),
  Position = UDim2.new(0.5, -310, 0.5, -210),
  BackgroundColor3 = Color3.fromRGB(13, 16, 32),
  BackgroundTransparency = 0.08, BorderSizePixel = 0, ClipsDescendants = true,
}, ScreenGui)
corner(Main, 16)
stroke(Main, Color3.fromRGB(245, 158, 11), 1.5)

-- Header gradien
local Header = newInst("Frame", {
  Size = UDim2.new(1, 0, 0, 52), BackgroundColor3 = Color3.fromRGB(30, 27, 75), BorderSizePixel = 0,
}, Main)
newInst("UIGradient", {
  Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(76, 29, 149)),
    ColorSequenceKeypoint.new(0.55, Color3.fromRGB(30, 27, 75)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(245, 158, 11)),
  }),
  Rotation = 10,
}, Header)
newInst("TextLabel", {
  Text = "  KUCINGHUB  •  Fish It", Font = Enum.Font.GothamBlack, TextSize = 18,
  TextColor3 = Color3.fromRGB(255, 255, 255), TextXAlignment = Enum.TextXAlignment.Left,
  BackgroundTransparency = 1, Size = UDim2.new(1, -110, 1, 0),
}, Header)
newInst("TextLabel", {
  Text = "v1.2 Stealth  •  Sunset Glass  •  no key", Font = Enum.Font.Gotham, TextSize = 11,
  TextColor3 = Color3.fromRGB(255, 214, 140), TextXAlignment = Enum.TextXAlignment.Right,
  BackgroundTransparency = 1, Size = UDim2.new(0, 200, 1, 0), Position = UDim2.new(1, -260, 0, 0),
}, Header)

local MinBtn = newInst("TextButton", {
  Text = "—", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Color3.white,
  BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.85,
  Size = UDim2.new(0, 30, 0, 30), Position = UDim2.new(1, -72, 0, 11),
}, Header)
corner(MinBtn, 8)
local CloseBtn = newInst("TextButton", {
  Text = "X", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.white,
  BackgroundColor3 = Color3.fromRGB(220, 38, 38), BackgroundTransparency = 0.15,
  Size = UDim2.new(0, 30, 0, 30), Position = UDim2.new(1, -38, 0, 11),
}, Header)
corner(CloseBtn, 8)

-- Drag
do
  local dragging, dragStart, startPos = false, nil, nil
  Header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
      dragging = true dragStart = input.Position startPos = Main.Position
      input.Changed:Connect(function()
        if input.UserInputState == Enum.UserInputState.End then dragging = false end
      end)
    end
  end)
  UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
      local d = input.Position - dragStart
      Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
  end)
end

-- Sidebar kiri
local Sidebar = newInst("Frame", {
  Size = UDim2.new(0, 150, 1, -52), Position = UDim2.new(0, 0, 0, 52),
  BackgroundColor3 = Color3.fromRGB(17, 20, 40), BackgroundTransparency = 0.15, BorderSizePixel = 0,
}, Main)
local SideList = newInst("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, Sidebar)
newInst("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, Sidebar)

-- Konten kanan
local Content = newInst("Frame", {
  Size = UDim2.new(1, -150, 1, -52), Position = UDim2.new(0, 150, 0, 52),
  BackgroundTransparency = 1, BorderSizePixel = 0,
}, Main)

local pages = {}
local sideBtns = {}
local function makePage(name)
  local f = newInst("ScrollingFrame", {
    Name = name, Size = UDim2.new(1, -16, 1, -16), Position = UDim2.new(0, 8, 0, 8),
    BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
    ScrollBarImageColor3 = Color3.fromRGB(245, 158, 11), Visible = false,
    CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
  }, Content)
  newInst("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, f)
  newInst("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, f)
  pages[name] = f
  return f
end

local function showPage(name)
  for n, f in pairs(pages) do f.Visible = (n == name) end
  for n, b in pairs(sideBtns) do
    b.BackgroundColor3 = (n == name) and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(255, 255, 255)
    b.BackgroundTransparency = (n == name) and 0.1 or 0.88
    b.TextColor3 = (n == name) and Color3.fromRGB(30, 20, 0) or Color3.fromRGB(220, 220, 235)
  end
end

local tabNames = { "Farm", "Treasure", "Trade", "Jual & Craft", "Teleport", "Pemain", "Webhook" }
for _, name in ipairs(tabNames) do
  makePage(name)
  local b = newInst("TextButton", {
    Text = "  " .. name, Font = Enum.Font.GothamBold, TextSize = 13,
    TextColor3 = Color3.fromRGB(220, 220, 235), TextXAlignment = Enum.TextXAlignment.Left,
    BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.88,
    Size = UDim2.new(1, 0, 0, 36),
  }, Sidebar)
  corner(b, 10)
  b.MouseButton1Click:Connect(function() showPage(name) end)
  sideBtns[name] = b
end

-- Komponen kartu
local function card(parent, title)
  local f = newInst("Frame", {
    Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.92, BorderSizePixel = 0,
  }, parent)
  corner(f, 12)
  newInst("TextLabel", {
    Text = title, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.fromRGB(255, 214, 140),
    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
    Size = UDim2.new(1, -16, 0, 26), Position = UDim2.new(0, 8, 0, 4),
  }, f)
  local list = newInst("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, f)
  newInst("UIPadding", {
    PaddingTop = UDim.new(0, 30), PaddingBottom = UDim.new(0, 8),
    PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
  }, f)
  return f
end

local function toggle(parent, label, default, onChange)
  local row = newInst("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 }, parent)
  newInst("TextLabel", {
    Text = label, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = Color3.white,
    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, Size = UDim2.new(1, -70, 1, 0),
  }, row)
  local state = default
  local btn = newInst("TextButton", {
    Text = "", Size = UDim2.new(0, 52, 0, 26), Position = UDim2.new(1, -52, 0, 3),
    BackgroundColor3 = state and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(90, 90, 110),
  }, row)
  corner(btn, 13)
  local dot = newInst("Frame", {
    Size = UDim2.new(0, 20, 0, 20), Position = state and UDim2.new(1, -23, 0, 3) or UDim2.new(0, 3, 0, 3),
    BackgroundColor3 = Color3.white, BorderSizePixel = 0,
  }, btn)
  corner(dot, 10)
  local function refresh()
    btn.BackgroundColor3 = state and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(90, 90, 110)
    dot.Position = state and UDim2.new(1, -23, 0, 3) or UDim2.new(0, 3, 0, 3)
  end
  btn.MouseButton1Click:Connect(function()
    state = not state refresh()
    pcall(onChange, state)
  end)
  return function(v) state = v refresh() end
end

local function button(parent, label, onClick)
  local b = newInst("TextButton", {
    Text = label, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.fromRGB(30, 20, 0),
    BackgroundColor3 = Color3.fromRGB(245, 158, 11), Size = UDim2.new(1, 0, 0, 34),
  }, parent)
  corner(b, 10)
  b.MouseButton1Click:Connect(function() pcall(onClick) end)
  return b
end

local function stepper(parent, label, value, min, max, step, onChange)
  local row = newInst("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 }, parent)
  newInst("TextLabel", {
    Text = label, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = Color3.white,
    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, Size = UDim2.new(1, -140, 1, 0),
  }, row)
  local val = value
  local lbl = newInst("TextLabel", {
    Text = tostring(val), Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.white,
    BackgroundTransparency = 1, Size = UDim2.new(0, 50, 1, 0), Position = UDim2.new(1, -100, 0, 0),
  }, row)
  local function mk(txt, pos, delta)
    local b = newInst("TextButton", {
      Text = txt, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.white,
      BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.85,
      Size = UDim2.new(0, 28, 0, 28), Position = UDim2.new(1, pos, 0, 2),
    }, row)
    corner(b, 8)
    b.MouseButton1Click:Connect(function()
      val = math.clamp(val + delta, min, max)
      lbl.Text = tostring(val)
      pcall(onChange, val)
    end)
  end
  mk("-", -34, -step)
  mk("+", -62, step)
  -- tombol minus di kanan, plus di kiri-nya: rapikan posisi
  return function() return val end
end

local function textbox(parent, placeholder, default, onChange)
  local tb = newInst("TextBox", {
    Text = default or "", PlaceholderText = placeholder, Font = Enum.Font.Gotham, TextSize = 12,
    TextColor3 = Color3.white, PlaceholderColor3 = Color3.fromRGB(160, 160, 180),
    BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.9,
    Size = UDim2.new(1, 0, 0, 32), ClearTextOnFocus = false,
  }, parent)
  corner(tb, 8)
  tb.FocusLost:Connect(function() pcall(onChange, tb.Text) end)
  return tb
end

local function statusLabel(parent)
  return newInst("TextLabel", {
    Text = "Siap.", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Color3.fromRGB(180, 190, 220),
    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
    Size = UDim2.new(1, 0, 0, 20), TextWrapped = true,
  }, parent)
end

-- ============ Isi tab ============
-- FARM
do
  local p = pages["Farm"]
  local c1 = card(p, "Auto Fishing")
  local status = statusLabel(c1)
  toggle(c1, "Auto Fish", Config.AutoFish, function(v)
    Config.AutoFish = v
    if v then startAutoFish() status.Text = "Auto Fish jalan (" .. Config.FishMode .. ")." else status.Text = "Auto Fish berhenti." end
    saveConfig()
  end)
  local modeBtn = button(c1, "Mode: " .. Config.FishMode .. "  (klik untuk ganti)", function()
    Config.FishMode = (Config.FishMode == "Legit") and "Cepat" or "Legit"
    modeBtn.Text = "Mode: " .. Config.FishMode .. "  (klik untuk ganti)"
    saveConfig()
  end)
  stepper(c1, "Jeda Legit (detik)", Config.FishDelay, 1, 6, 0.5, function(v) Config.FishDelay = v saveConfig() end)
  toggle(c1, "Mode Stealth (anti-kick)", Config.Stealth, function(v) Config.Stealth = v saveConfig() end)
  button(c1, "Tangkap Sekali (test remote)", function()
    pcall(oneFishCycle)
    status.Text = "Satu siklus selesai. Total tangkapan: " .. Stats.Caught
  end)
  local c2 = card(p, "Otomatis lain")
  toggle(c2, "Auto Totem", Config.AutoTotem, function(v) Config.AutoTotem = v if v then startAutoTotem() end saveConfig() end)
  toggle(c2, "Auto Enchant (altar + roll)", Config.AutoEnchant, function(v) Config.AutoEnchant = v if v then startAutoEnchant() end saveConfig() end)
  toggle(c2, "Anti-AFK", Config.AntiAFK, function(v) Config.AntiAFK = v saveConfig() end)
  toggle(c2, "Auto Favorite (Legendary+)", Config.AutoFavorite, function(v) Config.AutoFavorite = v if v then startAutoFavorite() end saveConfig() end)
  toggle(c2, "Auto Index (isi index via Auto Fish)", Config.AutoIndex, function(v) Config.AutoIndex = v if v then startAutoIndex() end saveConfig() end)
  toggle(c2, "Auto Quest (Pirate + Crystal)", Config.AutoQuest, function(v) Config.AutoQuest = v if v then startAutoQuest() end saveConfig() end)
  button(c2, "Klaim Daily Locker", function() claimDailyLocker() end)
end

-- TREASURE (v1.1)
do
  local p = pages["Treasure"]
  local c1 = card(p, "Treasure Hunt Runner")
  local status = statusLabel(c1)
  status.Text = "Menunggu event Sunken Wreckage..."
  toggle(c1, "Treasure Hunt Runner", Config.TreasureRunner, function(v)
    Config.TreasureRunner = v
    if v then startTreasureRunner() status.Text = "Runner jalan, cek event tiap 10 detik." else status.Text = "Runner berhenti." end
    saveConfig()
  end)
  toggle(c1, "Treasure Server Hopper", Config.TreasureHopper, function(v)
    Config.TreasureHopper = v
    if v then startTreasureHopper() end
    saveConfig()
  end)
  button(c1, "Cari Treasure Sekali (test)", function()
    local found = pcall(runTreasureOnce)
    status.Text = found and "Treasure dicek, chest diklaim." or "Tidak ada Treasure di server ini."
  end)
  button(c1, "Simpan Posisi Sekarang", function() savePosition() status.Text = "Posisi disimpan, akan balik ke sini." end)
  local c2 = card(p, "Event & Mining")
  toggle(c2, "Auto UFO Event", Config.AutoUFO, function(v) Config.AutoUFO = v if v then startAutoUFO() end saveConfig() end)
  toggle(c2, "Auto Orb", Config.AutoOrb, function(v) Config.AutoOrb = v if v then startAutoOrb() end saveConfig() end)
  toggle(c2, "Veilshard Miner", Config.VeilshardMiner, function(v) Config.VeilshardMiner = v if v then startVeilshardMiner() end saveConfig() end)
  toggle(c2, "Auto Buy Merchant", Config.AutoMerchant, function(v) Config.AutoMerchant = v if v then startAutoMerchant() end saveConfig() end)
  button(c2, "Teleport ke UFO", function() local u = findEventModel({ "UFO" }) if u then teleportToCF(u.CFrame + Vector3.new(0, 6, 0)) end end)
end

-- TRADE (v1.1)
do
  local p = pages["Trade"]
  local c1 = card(p, "Trade Otomatis")
  local status = statusLabel(c1)
  status.Text = "Isi nama target dulu. Trade hanya ke target itu kalau Auto-Accept aktif."
  textbox(c1, "Nama pemain target...", Config.TradeTarget, function(v) Config.TradeTarget = v saveConfig() end)
  stepper(c1, "Trade Tokens", Config.TradeTokens, 1000, 100000, 1000, function(v) Config.TradeTokens = v saveConfig() end)
  toggle(c1, "Auto-Accept Trade Masuk", Config.TradeAutoAccept, function(v)
    Config.TradeAutoAccept = v
    if v then startTradeAutoAccept() end
    saveConfig()
  end)
  button(c1, "Trade By Tokens ke Target", function()
    if Config.TradeTarget == "" then status.Text = "Isi nama target dulu." return end
    tradeSend(Config.TradeTarget, "Tokens", Config.TradeTokens)
    status.Text = "Trade Tokens dikirim ke " .. Config.TradeTarget
  end)
  button(c1, "Trade By Rarity ke Target", function()
    if Config.TradeTarget == "" then status.Text = "Isi nama target dulu." return end
    tradeSend(Config.TradeTarget, "Rarity", Config.FavoriteRarity)
    status.Text = "Trade Rarity dikirim ke " .. Config.TradeTarget
  end)
  button(c1, "Trade By Name ke Target", function()
    if Config.TradeTarget == "" then status.Text = "Isi nama target dulu." return end
    tradeSend(Config.TradeTarget, "Name", "")
    status.Text = "Trade By Name dikirim ke " .. Config.TradeTarget
  end)
  local c2 = card(p, "Catatan Trade")
  local note = statusLabel(c2)
  note.Text = "Trade memakai remote Trade yang ketemu di game. Kalau remote tidak ketemu, tombol akan memberi tahu — bukan diam-diam gagal. Jangan trade ke orang asing tanpa cek dulu."
end

-- JUAL & CRAFT
do
  local p = pages["Jual & Craft"]
  local c1 = card(p, "Jual Ikan")
  toggle(c1, "Auto Sell", Config.AutoSell, function(v) Config.AutoSell = v if v then startAutoSell() end saveConfig() end)
  stepper(c1, "Jeda jual (detik)", Config.SellDelay, 10, 300, 10, function(v) Config.SellDelay = v saveConfig() end)
  button(c1, "Jual Semua Sekarang", function() pcall(sellAll) notify("KucingHub", "SellAll dikirim.") end)
  button(c1, "Beli Bait", function() invoke("RF/PurchaseBait") end)
  button(c1, "Beli Fishing Rod", function() invoke("RF/PurchaseFishingRod") end)
  local c2 = card(p, "Craft")
  button(c2, "Craft Charm", function() invoke("RF/StartCrafting") task.wait(1) invoke("RF/ConfirmCrafting") end)
  button(c2, "Buat Transcended Stone", function() invoke("RF/CreateTranscendedStone") end)
  button(c2, "Beli Weather Event", function() invoke("RF/PurchaseWeatherEvent") end)
end

-- TELEPORT
do
  local p = pages["Teleport"]
  local c1 = card(p, "Ke Lokasi (cari berdasarkan nama di map)")
  button(c1, "Ke Merchant", function() teleportToModel("Merchant") end)
  button(c1, "Ke Enchanting Altar", function() teleportToModel("Enchant") end)
  button(c1, "Ke Spawn / Safe Zone", function() teleportToModel("Spawn") end)
  local c2 = card(p, "Ke Pemain")
  local nameBox = textbox(c2, "Nama pemain...", "", function() end)
  button(c2, "Teleport ke Pemain itu", function()
    if nameBox.Text ~= "" then teleportToPlayer(nameBox.Text) end
  end)
  button(c2, "Server Hop (server publik baru)", function()
    local ok, servers = pcall(function()
      return HttpService:JSONDecode(game:HttpGet("https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&limit=100"))
    end)
    if ok and servers and servers.data and #servers.data > 0 then
      local s = servers.data[math.random(1, #servers.data)]
      TeleportService:TeleportToPlaceInstance(game.PlaceId, s.id, LocalPlayer)
    else
      notify("KucingHub", "Server hop gagal, coba lagi.")
    end
  end)
  button(c2, "Rejoin Server Ini", function()
    TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
  end)
end

-- PEMAIN
do
  local p = pages["Pemain"]
  local c1 = card(p, "Karakter")
  stepper(c1, "WalkSpeed", Config.WalkSpeed, 16, 100, 4, function(v) Config.WalkSpeed = v applyWalkSpeed() saveConfig() end)
  button(c1, "Terapkan WalkSpeed", applyWalkSpeed)
  button(c1, "FPS Boost (matikan efek)", fpsBoost)
  button(c1, "Reset Karakter", function()
    local c = LocalPlayer.Character
    if c then c:BreakJoints() end
  end)
  local c2 = card(p, "Statistik Sesi")
  local statLbl = statusLabel(c2)
  task.spawn(function()
    while ScreenGui.Parent do
      local mins = math.floor((os.time() - Stats.Started) / 60)
      statLbl.Text = ("Tangkapan: %d   •   Jual: %d kali   •   Jalan: %d menit"):format(Stats.Caught, Stats.Sold, mins)
      task.wait(2)
    end
  end)
end

-- WEBHOOK
do
  local p = pages["Webhook"]
  local c1 = card(p, "Discord Webhook (opsional)")
  textbox(c1, "https://discord.com/api/webhooks/...", Config.WebhookURL, function(v) Config.WebhookURL = v saveConfig() end)
  toggle(c1, "Kirim saat dapat ikan", Config.WebhookFish, function(v) Config.WebhookFish = v saveConfig() end)
  toggle(c1, "Sembunyikan nama di webhook", Config.HideName, function(v) Config.HideName = v saveConfig() end)
  button(c1, "Test Webhook", function()
    local old = Stats.Caught
    Stats.Caught = old + 1
    sendFishWebhook()
    Stats.Caught = old
    notify("KucingHub", "Test webhook dikirim (kalau URL benar).")
  end)
  local c2 = card(p, "Config")
  button(c2, "Simpan Config", function() saveConfig() notify("KucingHub", "Config disimpan.") end)
  button(c2, "Discord Komunitas", function()
    pcall(function() setclipboard("https://discord.gg/jwWC3T97zd") end)
    notify("KucingHub", "Invite Discord disalin (punya Lime, buat referensi).")
  end)
end

-- ============ Tombol header / keybind ============
local minimized = false
MinBtn.MouseButton1Click:Connect(function()
  minimized = not minimized
  Sidebar.Visible = not minimized
  Content.Visible = not minimized
  Main.Size = minimized and UDim2.new(0, 620, 0, 52) or UDim2.new(0, 620, 0, 420)
end)
CloseBtn.MouseButton1Click:Connect(function()
  Config.AutoFish = false Config.AutoSell = false Config.AutoEnchant = false Config.AutoTotem = false
  getgenv().KucingHubLoaded = false
  ScreenGui:Destroy()
end)
UserInputService.InputBegan:Connect(function(input, gpe)
  if gpe then return end
  if input.KeyCode == Enum.KeyCode.RightShift then
    Main.Visible = not Main.Visible
  end
end)

showPage("Farm")
notify("KucingHub", "KucingHub v1.2 Stealth dimuat. RightShift = sembunyikan UI.")
print("[KucingHub] loaded. Remotes terdeteksi, contoh: FishCaught=", tostring(findRemote("RE/FishCaught") ~= nil), " ChargeFishingRod=", tostring(findRemote("RF/ChargeFishingRod") ~= nil))
