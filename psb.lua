-- LocalScript di Frame
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local SetBombRange = ReplicatedStorage:WaitForChild("SetBombRange")

local frame = script.Parent
local sliderBar = frame:WaitForChild("SliderBar")
local knob = sliderBar:WaitForChild("Knob")
local valueLabel = frame:WaitForChild("ValueLabel")
local resetButton = frame:FindFirstChild("ResetButton")

-- konfigurasi slider (satuan: stud)
local MIN_RANGE = 5
local MAX_RANGE = 100
local STEP = 1 -- langkah perubahan

-- default
local currentValue = 15

-- helper: posisi knob -> value
local function posToValue(xLocal)
    local barSize = sliderBar.AbsoluteSize.X
    local clampedX = math.clamp(xLocal, 0, barSize)
    local t = clampedX / barSize
    local value = MIN_RANGE + (MAX_RANGE - MIN_RANGE) * t
    -- round ke STEP
    value = math.floor((value / STEP) + 0.5) * STEP
    return math.clamp(value, MIN_RANGE, MAX_RANGE)
end

local function valueToPos(value)
    local barSize = sliderBar.AbsoluteSize.X
    local t = (value - MIN_RANGE) / (MAX_RANGE - MIN_RANGE)
    return barSize * t
end

local function updateUI()
    valueLabel.Text = tostring(currentValue) .. " studs"
    -- update knob position (set using UDim2 offset)
    local pos = valueToPos(currentValue)
    knob.Position = UDim2.new(0, pos - knob.AbsoluteSize.X/2, 0.5, -knob.AbsoluteSize.Y/2)
end

-- drag logic
local dragging = false
local inputConnection, moveConnection, releaseConnection

knob.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        knob.AutoButtonColor = false
        local startPos = input.Position

        moveConnection = game:GetService("UserInputService").InputChanged:Connect(function(move)
            if dragging and move.UserInputType == Enum.UserInputType.MouseMovement or move.UserInputType == Enum.UserInputType.Touch then
                -- convert global mouse X to local X of sliderBar
                local absPos = move.Position
                local relative = sliderBar.AbsolutePosition
                local localX = absPos.X - relative.X
                local newVal = posToValue(localX)
                if newVal ~= currentValue then
                    currentValue = newVal
                    updateUI()
                end
            end
        end)

        releaseConnection = game:GetService("UserInputService").InputEnded:Connect(function(up)
            if dragging and (up.UserInputType == Enum.UserInputType.MouseButton1 or up.UserInputType == Enum.UserInputType.Touch) then
                dragging = false
                knob.AutoButtonColor = true
                if moveConnection then moveConnection:Disconnect() moveConnection = nil end
                if releaseConnection then releaseConnection:Disconnect() releaseConnection = nil end
                -- kirim ke server saat release (mengurangi spam)
                SetBombRange:FireServer(currentValue)
            end
        end)
    end
end)

-- juga support klik di track untuk langsung set
sliderBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        local localX = input.Position.X - sliderBar.AbsolutePosition.X
        currentValue = posToValue(localX)
        updateUI()
        SetBombRange:FireServer(currentValue)
    end
end)

-- Reset button (opsional)
if resetButton then
    resetButton.MouseButton1Click:Connect(function()
        currentValue = 15
        updateUI()
        SetBombRange:FireServer(currentValue)
    end)
end

-- inisialisasi UI saat GUI muncul
frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
    -- reposition knob setiap resize
    updateUI()
end)

updateUI()
-- kirim initial value (opsional)
SetBombRange:FireServer(currentValue)
Catatan: LocalScript ini melakukan drag knob -> update UI, tapi hanya kirim nilai ke server ketika pemain melepaskan drag atau klik di track (mengurangi spam server).

2) ServerScript: BombSettings (ServerScriptService)
Server harus validasi input (clamp, tipe number, rate limit, dan optional: hanya admin yang bisa set di luar batas normal). Ini mencegah exploit di mana client coba kirim angka raksasa.

lua
Copy code
-- BombSettings (ServerScriptService)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local SetBombRange = ReplicatedStorage:FindFirstChild("SetBombRange")

-- jika RemoteEvent belum ada, bikin
if not SetBombRange then
    SetBombRange = Instance.new("RemoteEvent")
    SetBombRange.Name = "SetBombRange"
    SetBombRange.Parent = ReplicatedStorage
end

-- konfigurasi server-side
local MIN_RANGE = 5
local MAX_RANGE = 100
local DEFAULT_RANGE = 15
local ADMIN_BYPASS = false -- jika true, admin bisa set lebih besar dari MAX_RANGE

-- rate limit per pemain (detik)
local RATE_LIMIT_SECONDS = 1
local lastSetTime = {}

local playerRanges = {} -- [userId] = range

-- helper: cek apakah player admin/dev (ubah sesuai kebutuhan)
local function isAdmin(player)
    -- contoh sederhana: userId list
    local admins = {
        [12345678] = true, -- masukkan userId lo kalau mau
    }
    return admins[player.UserId] == true
end

SetBombRange.OnServerEvent:Connect(function(player, requestedRange)
    -- basic validation
    if typeof(requestedRange) ~= "number" then
        return
    end

    -- rate limit
    local now = tick()
    local last = lastSetTime[player.UserId] or 0
    if now - last < RATE_LIMIT_SECONDS then
        -- tolong jangan spam; ignore
        return
    end
    lastSetTime[player.UserId] = now

    -- clamp value, kecuali admin dan ADMIN_BYPASS true
    local finalRange = requestedRange
    if not (ADMIN_BYPASS and isAdmin(player)) then
        finalRange = math.clamp(finalRange, MIN_RANGE, MAX_RANGE)
    end

    -- simpan
    playerRanges[player.UserId] = finalRange
    print(("[%s] set bomb range -> %d"):format(player.Name, finalRange))
end)

-- fallback function supaya script lain bisa query range
_G.GetPlayerBombRange = function(player)
    if not player then return DEFAULT_RANGE end
    return playerRanges[player.UserId] or DEFAULT_RANGE
end

-- bersihkan saat player leave
Players.PlayerRemoving:Connect(function(player)
    playerRanges[player.UserId] = nil
    lastSetTime[player.UserId] = nil
end)
