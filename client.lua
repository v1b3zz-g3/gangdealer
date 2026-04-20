--[[
    qb-gangdealer | client.lua
]]

local QBCore = exports['qb-core']:GetCoreObject()

local SpawnedDealers = {}
local DealerBlips    = {}
local DeathBlips     = {}
local DealerStates   = {}
local LootTargets    = {}
local NUIOpen        = false

-- ─────────────────────────────────────────────────────────────
-- UTILITIES
-- ─────────────────────────────────────────────────────────────
local function LoadModel(model)
    local hash = GetHashKey(model)
    RequestModel(hash)
    local t = 0
    while not HasModelLoaded(hash) do
        Wait(100); t = t + 1
        if t > 50 then return false end
    end
    return true
end

local function LoadAnim(dict)
    RequestAnimDict(dict)
    local t = 0
    while not HasAnimDictLoaded(dict) do
        Wait(100); t = t + 1
        if t > 30 then return false end
    end
    return true
end

local function DrawText3D(x, y, z, text)
    local onScreen, sx, sy = World3dToScreen2d(x, y, z)
    if not onScreen then return end
    local cam  = GetGameplayCamCoords()
    local dist = #(cam - vector3(x, y, z))
    if dist > Config.TextRenderDistance then return end
    local scale = math.min(math.max((1.0 / dist) * 2.0, 0.25), 0.75)
    SetTextScale(scale, scale)
    SetTextFont(0)
    SetTextProportional(1)
    SetTextColour(255, 255, 255, 215)
    SetTextEntry('STRING')
    SetTextCentre(true)
    AddTextComponentString(text)
    DrawText(sx, sy - 0.015)
    local bg = string.len(text) / 370.0
    DrawRect(sx, sy - 0.008, 0.015 + bg, 0.035, 0, 0, 0, 100)
end

-- ─────────────────────────────────────────────────────────────
-- BLIPS
-- ─────────────────────────────────────────────────────────────
local function ClearBlip(tbl, key)
    if tbl[key] and DoesBlipExist(tbl[key]) then RemoveBlip(tbl[key]) end
    tbl[key] = nil
end

local function UpdateDealerBlip(gang, state)
    ClearBlip(DealerBlips, gang)
    ClearBlip(DeathBlips,  gang)
    local cfg = Config.Gangs[gang]
    if not cfg then return end
    local pd = QBCore.Functions.GetPlayerData()
    if not pd.gang or pd.gang.name ~= gang then return end

    if state.status == 'selling' and state.currentWaypoint then
        local c = state.currentWaypoint.coords
        local b = AddBlipForCoord(c.x, c.y, c.z)
        SetBlipSprite(b, Config.BlipSprite); SetBlipColour(b, 5); SetBlipScale(b, Config.BlipScale)
        SetBlipAsShortRange(b, true)
        BeginTextCommandSetBlipName('STRING'); AddTextComponentString(cfg.label..' Dealer'); EndTextCommandSetBlipName(b)
        DealerBlips[gang] = b
    elseif state.status == 'completed' then
        local sp = cfg.startPos
        local b  = AddBlipForCoord(sp.x, sp.y, sp.z)
        SetBlipSprite(b, 140); SetBlipColour(b, 2); SetBlipScale(b, 0.9)
        SetBlipAsShortRange(b, false)
        BeginTextCommandSetBlipName('STRING'); AddTextComponentString(cfg.label..' Dealer — Collect!'); EndTextCommandSetBlipName(b)
        DealerBlips[gang] = b
    elseif state.status == 'dead' and state.deathCoords then
        local dc = state.deathCoords
        local b  = AddBlipForCoord(dc.x, dc.y, dc.z)
        SetBlipSprite(b, 161); SetBlipColour(b, 1); SetBlipScale(b, 0.9)
        SetBlipAsShortRange(b, false)
        BeginTextCommandSetBlipName('STRING'); AddTextComponentString(cfg.label..' Dealer — DEAD'); EndTextCommandSetBlipName(b)
        DeathBlips[gang] = b
    end
end

-- ─────────────────────────────────────────────────────────────
-- NPC SPAWN (STATIC)
-- ─────────────────────────────────────────────────────────────
local function DespawnDealer(gang)
    local data = SpawnedDealers[gang]
    if not data then return end
    if data.entity and DoesEntityExist(data.entity) then
        exports['qb-target']:RemoveTargetEntity(data.entity)
        DeleteEntity(data.entity)
    end
    SpawnedDealers[gang] = nil
end

local function SpawnDealerNPC(gang, coords, heading)
    DespawnDealer(gang)
    local cfg = Config.Gangs[gang]
    if not cfg then return nil end

    local model = cfg.npcModel or 'a_m_y_downtown_01'
    if not LoadModel(model) then
        print('[qb-gangdealer] ERROR: could not load model '..model)
        return nil
    end

    local ped = CreatePed(4, GetHashKey(model),
        coords.x, coords.y, coords.z - 1.0, heading, false, true)

    SetEntityAsMissionEntity(ped, true, true)
    FreezeEntityPosition(ped, true)
    SetPedCanRagdoll(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, false)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 46, true)
    SetPedCombatAttributes(ped, 5, true)

    local maxHp = 200 + Config.NPCHealth
    SetEntityMaxHealth(ped, maxHp)
    SetEntityHealth(ped, maxHp)

    if Config.NPCCombatReaction then
        GiveWeaponToPed(ped, GetHashKey('WEAPON_PISTOL'), 250, false, true)
        SetPedCombatAbility(ped, 100)
        SetPedCombatMovement(ped, 2)
        SetPedCombatRange(ped, 2)
    end

    CreateThread(function()
        Wait(800)
        if not DoesEntityExist(ped) then return end
        local dict = 'amb@world_human_stand_mobile@male@base'
        if LoadAnim(dict) then
            TaskPlayAnim(ped, dict, 'base', 8.0, -8.0, -1, 1, 0, false, false, false)
        end
    end)

    SetModelAsNoLongerNeeded(GetHashKey(model))
    SpawnedDealers[gang] = { entity=ped, gang=gang, targetAdded=false, deathFired=false }
    return ped
end

-- ─────────────────────────────────────────────────────────────
-- QB-TARGET
-- ─────────────────────────────────────────────────────────────
local function BuildTargetOptions(gang, state)
    local pd       = QBCore.Functions.GetPlayerData()
    local isMyGang = pd.gang and pd.gang.name == gang
    local options  = {}

    if isMyGang then
        if state.status == 'idle' then
            table.insert(options, {
                label='Deposit Drugs', icon='fas fa-pills',
                action=function() TriggerServerEvent('qb-gangdealer:server:depositDrugs') end,
            })
        end
        if state.status == 'idle' and (state.totalValue or 0) > 0 then
            table.insert(options, {
                label='Start Selling ($'..(state.totalValue or 0)..' total)', icon='fas fa-play-circle',
                action=function() TriggerServerEvent('qb-gangdealer:server:startSelling') end,
            })
        end
        if state.status == 'selling' then
            table.insert(options, {
                label=('Check Progress (%d%%)'):format(math.floor((state.progress or 0)*100)),
                icon='fas fa-chart-line',
                action=function()
                    QBCore.Functions.Notify(('Dealer is %d%% done.'):format(math.floor((state.progress or 0)*100)), 'primary', 4000)
                end,
            })
        end
        if state.status == 'completed' then
            table.insert(options, {
                label=('Collect Earnings ($%d)'):format(state.earnedMoney or 0), icon='fas fa-hand-holding-usd',
                action=function() TriggerServerEvent('qb-gangdealer:server:collectEarnings') end,
            })
        end
        if state.status == 'dead' then
            table.insert(options, {
                label='Send Replacement Dealer', icon='fas fa-redo',
                action=function() TriggerServerEvent('qb-gangdealer:server:resetDealer') end,
            })
        end
    else
        table.insert(options, {
            label='Mind your business.', icon='fas fa-times-circle',
            action=function() QBCore.Functions.Notify('Not your dealer.', 'error') end,
        })
    end
    return options
end

local function RefreshDealerTarget(gang)
    local data  = SpawnedDealers[gang]
    local state = DealerStates[gang]
    if not data or not state then return end
    exports['qb-target']:RemoveTargetEntity(data.entity)
    exports['qb-target']:AddTargetEntity(data.entity, {
        options  = BuildTargetOptions(gang, state),
        distance = Config.InteractionDistance,
    })
    data.targetAdded = true
end

-- ─────────────────────────────────────────────────────────────
-- LOOT ZONE
-- ─────────────────────────────────────────────────────────────
local function AddLootZone(gang, deathCoords)
    if LootTargets[gang] then
        exports['qb-target']:RemoveZone(LootTargets[gang])
        LootTargets[gang] = nil
    end
    local zoneId = 'dealer_loot_'..gang
    exports['qb-target']:AddBoxZone(zoneId,
        vector3(deathCoords.x, deathCoords.y, deathCoords.z), 1.5, 1.5,
        { name=zoneId, heading=0, debugPoly=false, minZ=deathCoords.z-1.0, maxZ=deathCoords.z+1.5 },
        { options = { {
            label='Loot Dealer Drop', icon='fas fa-box-open',
            action=function()
                TriggerServerEvent('qb-gangdealer:server:lootDrop', gang)
                exports['qb-target']:RemoveZone(zoneId)
                LootTargets[gang] = nil
            end,
        } }, distance=2.0 }
    )
    LootTargets[gang] = zoneId
end

-- ─────────────────────────────────────────────────────────────
-- STATE RECONCILIATION
-- ─────────────────────────────────────────────────────────────
local function ReconcileState(snapshot)
    DealerStates = snapshot
    local pd     = QBCore.Functions.GetPlayerData()
    local myGang = pd.gang and pd.gang.name

    for gang, state in pairs(snapshot) do
        local cfg = Config.Gangs[gang]
        if not cfg then goto continue end
        if gang ~= myGang then goto continue end

        UpdateDealerBlip(gang, state)

        if state.status == 'dead' then
            DespawnDealer(gang)
            if state.deathCoords then AddLootZone(gang, state.deathCoords) end
        else
            local sp = cfg.startPos
            if not SpawnedDealers[gang] then
                local ped = SpawnDealerNPC(gang, { x=sp.x, y=sp.y, z=sp.z }, sp.h)
                if ped then RefreshDealerTarget(gang) end
            else
                RefreshDealerTarget(gang)
            end
        end

        ::continue::
    end

    for gang, _ in pairs(SpawnedDealers) do
        if not snapshot[gang] then DespawnDealer(gang) end
    end
end

-- ─────────────────────────────────────────────────────────────
-- DEATH DETECTION LOOP
-- ─────────────────────────────────────────────────────────────
CreateThread(function()
    while true do
        Wait(1000)
        for gang, data in pairs(SpawnedDealers) do
            if data and data.entity and DoesEntityExist(data.entity) then
                if IsEntityDead(data.entity) and not data.deathFired then
                    data.deathFired = true
                    local c = GetEntityCoords(data.entity)
                    TriggerServerEvent('qb-gangdealer:server:dealerKilled', gang, { x=c.x, y=c.y, z=c.z })
                end
            end
        end
    end
end)

-- ─────────────────────────────────────────────────────────────
-- 3D TEXT LOOP
-- ─────────────────────────────────────────────────────────────
CreateThread(function()
    while true do
        Wait(0)
        for gang, data in pairs(SpawnedDealers) do
            if data and data.entity and DoesEntityExist(data.entity) then
                local c     = GetEntityCoords(data.entity)
                local cfg   = Config.Gangs[gang]
                local state = DealerStates[gang]
                local label = cfg and (cfg.label..' Dealer') or 'Dealer'
                local extra = ''
                if state then
                    if     state.status == 'selling'   then extra = ('\n~y~Selling... %d%%'):format(math.floor((state.progress or 0)*100))
                    elseif state.status == 'completed' then extra = '\n~g~Ready to Collect!'
                    elseif state.status == 'dead'      then extra = '\n~r~[DEAD]'
                    end
                end
                DrawText3D(c.x, c.y, c.z + 1.3, '~w~'..label..extra)
            end
        end
    end
end)

-- ─────────────────────────────────────────────────────────────
-- ADMIN NUI
-- ─────────────────────────────────────────────────────────────
local function OpenNUI(gangData, sellZones)
    if NUIOpen then return end
    NUIOpen = true
    -- CRITICAL ORDER: focus FIRST, then send message
    SetNuiFocus(true, true)
    Wait(0) -- yield one frame so focus is applied
    SendNUIMessage({
        action    = 'openPanel',
        gangs     = gangData,
        sellZones = sellZones,
    })
end

local function CloseNUI()
    if not NUIOpen then return end
    NUIOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'closePanel' })
end

RegisterNetEvent('qb-gangdealer:client:openAdminPanel', function(gangData, sellZones)
    OpenNUI(gangData, sellZones)
end)

RegisterNetEvent('qb-gangdealer:client:closeAdminPanel', function()
    CloseNUI()
end)

RegisterNUICallback('closePanel', function(_, cb)
    NUIOpen = false
    SetNuiFocus(false, false)
    cb('ok')
end)

RegisterNUICallback('saveGang', function(data, cb)
    TriggerServerEvent('qb-gangdealer:server:adminSaveGang', data.gang, data.data)
    cb('ok')
end)

RegisterNUICallback('saveAll', function(data, cb)
    TriggerServerEvent('qb-gangdealer:server:adminSaveAll', data.gangs, data.sellZones)
    cb('ok')
end)

RegisterNUICallback('getPlayerPos', function(_, cb)
    local ped     = PlayerPedId()
    local coords  = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    SendNUIMessage({
        action = 'playerPos',
        x = coords.x, y = coords.y, z = coords.z, h = heading,
    })
    cb('ok')
end)

-- ─────────────────────────────────────────────────────────────
-- SERVER EVENTS
-- ─────────────────────────────────────────────────────────────
RegisterNetEvent('qb-gangdealer:client:syncState', function(snapshot)
    ReconcileState(snapshot)
end)

RegisterNetEvent('qb-gangdealer:client:dealerCompleted', function(gang, earned)
    local pd = QBCore.Functions.GetPlayerData()
    if pd.gang and pd.gang.name == gang then
        QBCore.Functions.Notify(('Your dealer is back! Collect $%d.'):format(earned), 'success', 7000)
    end
end)

RegisterNetEvent('qb-gangdealer:client:dealerDied', function(gang, deathCoords, dropValue)
    local pd = QBCore.Functions.GetPlayerData()
    if pd.gang and pd.gang.name == gang then
        QBCore.Functions.Notify(('Dealer killed! Dropped ~$%d. Check map.'):format(dropValue), 'error', 8000)
    end
    if deathCoords then
        local dist = #(GetEntityCoords(PlayerPedId()) - vector3(deathCoords.x, deathCoords.y, deathCoords.z))
        if dist < 200.0 then AddLootZone(gang, deathCoords) end
    end
    DespawnDealer(gang)
end)

-- ─────────────────────────────────────────────────────────────
-- LIFECYCLE
-- ─────────────────────────────────────────────────────────────
AddEventHandler('onClientResourceStart', function(name)
    if name ~= GetCurrentResourceName() then return end
    Wait(2000)
    TriggerServerEvent('qb-gangdealer:server:requestSync')
end)

AddEventHandler('onClientResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for gang, _ in pairs(SpawnedDealers) do DespawnDealer(gang) end
    for gang, _ in pairs(DealerBlips)    do ClearBlip(DealerBlips, gang) end
    for gang, _ in pairs(DeathBlips)     do ClearBlip(DeathBlips,  gang) end
    for _, id    in pairs(LootTargets)   do exports['qb-target']:RemoveZone(id) end
    if NUIOpen then SetNuiFocus(false, false) end
end)
