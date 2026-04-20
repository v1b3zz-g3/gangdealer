--[[
    qb-gangdealer | server.lua
]]

local QBCore = exports['qb-core']:GetCoreObject()
local ActiveDealers = {}

-- ─────────────────────────────────────────────────────────────
-- DATABASE BOOTSTRAP
-- ─────────────────────────────────────────────────────────────
MySQL.query([[
    CREATE TABLE IF NOT EXISTS `gang_dealers` (
        `id`           INT          NOT NULL AUTO_INCREMENT,
        `gang`         VARCHAR(50)  NOT NULL,
        `status`       VARCHAR(20)  NOT NULL DEFAULT 'idle',
        `drugs_json`   LONGTEXT,
        `total_value`  INT          NOT NULL DEFAULT 0,
        `earned_money` INT          NOT NULL DEFAULT 0,
        `start_time`   BIGINT,
        `end_time`     BIGINT,
        `death_coords` LONGTEXT,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_gang` (`gang`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
]])

MySQL.query([[
    CREATE TABLE IF NOT EXISTS `gang_dealer_locations` (
        `gang`      VARCHAR(50)  NOT NULL,
        `x`         FLOAT        NOT NULL DEFAULT 0,
        `y`         FLOAT        NOT NULL DEFAULT 0,
        `z`         FLOAT        NOT NULL DEFAULT 0,
        `h`         FLOAT        NOT NULL DEFAULT 0,
        `npc_model` VARCHAR(100),
        PRIMARY KEY (`gang`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
]])

-- ─────────────────────────────────────────────────────────────
-- LOAD STATE ON BOOT
-- ─────────────────────────────────────────────────────────────
CreateThread(function()
    Wait(600)

    local locs = MySQL.query.await('SELECT * FROM `gang_dealer_locations`')
    if locs then
        for _, row in ipairs(locs) do
            local cfg = Config.Gangs[row.gang]
            if cfg then
                cfg.startPos = { x = row.x, y = row.y, z = row.z, h = row.h }
                if row.npc_model and row.npc_model ~= '' then
                    cfg.npcModel = row.npc_model
                end
            end
        end
    end

    local rows = MySQL.query.await('SELECT * FROM `gang_dealers`')
    if not rows then return end

    local now = os.time()
    for _, row in ipairs(rows) do
        local gang   = row.gang
        local status = row.status
        if status == 'selling' and row.end_time and now >= row.end_time then
            local cut    = math.floor(row.total_value * (Config.CutPercentage / 100))
            local earned = row.total_value - cut
            status       = 'completed'
            MySQL.update('UPDATE `gang_dealers` SET status=?, earned_money=? WHERE gang=?',
                { 'completed', earned, gang })
            row.earned_money = earned
        end
        ActiveDealers[gang] = {
            gang        = gang,
            status      = status,
            drugs       = row.drugs_json and json.decode(row.drugs_json) or {},
            totalValue  = row.total_value  or 0,
            earnedMoney = row.earned_money or 0,
            startTime   = row.start_time,
            endTime     = row.end_time,
            deathCoords = row.death_coords and json.decode(row.death_coords) or nil,
        }
    end

    print(('[qb-gangdealer] Loaded %d dealer(s).'):format(#rows))
    SyncToAll()
end)

-- ─────────────────────────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────────────────────────
local function GetDealerWaypoint(gang)
    local d = ActiveDealers[gang]
    if not d or d.status ~= 'selling' or not d.startTime or not d.endTime then
        return nil, 0.0
    end
    local elapsed   = os.time() - d.startTime
    local totalTime = d.endTime - d.startTime
    local progress  = math.min(elapsed / totalTime, 1.0)
    local numZones  = #Config.SellZones
    local zoneIdx   = math.min(math.floor(progress * numZones) + 1, numZones)
    return Config.SellZones[zoneIdx], progress
end

function SyncToAll()
    local snapshot = {}
    for gang, d in pairs(ActiveDealers) do
        local waypoint, progress = GetDealerWaypoint(gang)
        snapshot[gang] = {
            gang            = gang,
            status          = d.status,
            totalValue      = d.totalValue,
            earnedMoney     = d.earnedMoney,
            progress        = progress,
            currentWaypoint = waypoint,
            deathCoords     = d.deathCoords,
        }
    end
    TriggerClientEvent('qb-gangdealer:client:syncState', -1, snapshot)
end

-- ─────────────────────────────────────────────────────────────
-- PERIODIC SYNC
-- ─────────────────────────────────────────────────────────────
CreateThread(function()
    while true do
        Wait(Config.SyncInterval)
        local now = os.time()
        for gang, d in pairs(ActiveDealers) do
            if d.status == 'selling' and d.endTime and now >= d.endTime then
                local cut    = math.floor(d.totalValue * (Config.CutPercentage / 100))
                local earned = d.totalValue - cut
                d.status      = 'completed'
                d.earnedMoney = earned
                MySQL.update('UPDATE `gang_dealers` SET status=?, earned_money=? WHERE gang=?',
                    { 'completed', earned, gang })
                TriggerClientEvent('qb-gangdealer:client:dealerCompleted', -1, gang, earned)
            end
        end
        SyncToAll()
    end
end)

-- ─────────────────────────────────────────────────────────────
-- ADMIN CHECK  (QBCore correct API)
-- ─────────────────────────────────────────────────────────────
local function IsAdmin(src)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return false end
    -- QBCore uses GetPermission which returns the ACE group string
    local permGroup = Player.PlayerData.permission
    if permGroup == 'god' or permGroup == 'admin' then return true end
    -- Fallback: check ACE directly
    return IsPlayerAceAllowed(tostring(src), 'command.gangdealerconfig')
end

-- ─────────────────────────────────────────────────────────────
-- ADMIN COMMAND
-- ─────────────────────────────────────────────────────────────
RegisterCommand('gangdealerconfig', function(src, args, rawCmd)
    if src == 0 then return end -- console
    if not IsAdmin(src) then
        TriggerClientEvent('QBCore:Notify', src, 'No permission.', 'error')
        return
    end

    local gangData = {}
    for key, cfg in pairs(Config.Gangs) do
        gangData[key] = {
            label    = cfg.label,
            x        = cfg.startPos and cfg.startPos.x or 0.0,
            y        = cfg.startPos and cfg.startPos.y or 0.0,
            z        = cfg.startPos and cfg.startPos.z or 0.0,
            h        = cfg.startPos and cfg.startPos.h or 0.0,
            npcModel = cfg.npcModel or '',
        }
    end

    local zoneData = {}
    for _, z in ipairs(Config.SellZones) do
        table.insert(zoneData, {
            coords = { x = z.coords.x, y = z.coords.y, z = z.coords.z },
            label  = z.label or '',
        })
    end

    TriggerClientEvent('qb-gangdealer:client:openAdminPanel', src, gangData, zoneData)
end, false)

-- Give ACE permission automatically to admins
AddEventHandler('onServerResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    ExecuteCommand('add_ace group.admin command.gangdealerconfig allow')
    ExecuteCommand('add_ace group.god command.gangdealerconfig allow')
end)

-- ─────────────────────────────────────────────────────────────
-- ADMIN SAVE EVENTS
-- ─────────────────────────────────────────────────────────────
RegisterNetEvent('qb-gangdealer:server:adminSaveGang', function(gang, data)
    local src = source
    if not IsAdmin(src) then return end

    local cfg = Config.Gangs[gang]
    if not cfg then
        TriggerClientEvent('QBCore:Notify', src, 'Unknown gang: ' .. tostring(gang), 'error')
        return
    end

    local x     = tonumber(data.x)        or 0
    local y     = tonumber(data.y)        or 0
    local z     = tonumber(data.z)        or 0
    local h     = tonumber(data.h)        or 0
    local model = tostring(data.npcModel  or ''):sub(1, 100)

    cfg.startPos = { x = x, y = y, z = z, h = h }
    if model ~= '' then cfg.npcModel = model end

    MySQL.query(
        'INSERT INTO `gang_dealer_locations` (gang,x,y,z,h,npc_model) VALUES (?,?,?,?,?,?) ' ..
        'ON DUPLICATE KEY UPDATE x=?,y=?,z=?,h=?,npc_model=?',
        { gang, x, y, z, h, model, x, y, z, h, model }
    )

    TriggerClientEvent('QBCore:Notify', src,
        ('Saved spawn for %s: %.1f, %.1f, %.1f'):format(cfg.label, x, y, z), 'success')
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:adminSaveAll', function(gangsData, zonesData)
    local src = source
    if not IsAdmin(src) then return end

    local saved = 0
    for gang, data in pairs(gangsData) do
        local cfg = Config.Gangs[gang]
        if cfg then
            local x     = tonumber(data.x)       or 0
            local y     = tonumber(data.y)       or 0
            local z     = tonumber(data.z)       or 0
            local h     = tonumber(data.h)       or 0
            local model = tostring(data.npcModel or ''):sub(1, 100)

            cfg.startPos = { x = x, y = y, z = z, h = h }
            if model ~= '' then cfg.npcModel = model end

            MySQL.query(
                'INSERT INTO `gang_dealer_locations` (gang,x,y,z,h,npc_model) VALUES (?,?,?,?,?,?) ' ..
                'ON DUPLICATE KEY UPDATE x=?,y=?,z=?,h=?,npc_model=?',
                { gang, x, y, z, h, model, x, y, z, h, model }
            )
            saved = saved + 1
        end
    end

    if zonesData and #zonesData > 0 then
        Config.SellZones = {}
        for _, z in ipairs(zonesData) do
            if z.coords then
                table.insert(Config.SellZones, {
                    coords = vector3(
                        tonumber(z.coords.x) or 0,
                        tonumber(z.coords.y) or 0,
                        tonumber(z.coords.z) or 0
                    ),
                    label = z.label or '',
                })
            end
        end
    end

    TriggerClientEvent('QBCore:Notify', src,
        ('Saved %d gang(s) and %d zone(s).'):format(saved, zonesData and #zonesData or 0), 'success')
    SyncToAll()
end)

-- ─────────────────────────────────────────────────────────────
-- STANDARD EVENTS
-- ─────────────────────────────────────────────────────────────
RegisterNetEvent('qb-gangdealer:server:requestSync', function()
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:depositDrugs', function()
    local src    = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local gang = Player.PlayerData.gang and Player.PlayerData.gang.name
    if not gang or not Config.Gangs[gang] then
        TriggerClientEvent('QBCore:Notify', src, 'You are not in a recognised gang.', 'error'); return
    end

    local d = ActiveDealers[gang]
    if d then
        if d.status == 'selling' then
            TriggerClientEvent('QBCore:Notify', src, 'Your dealer is already out on the streets.', 'error'); return
        end
        if d.status == 'completed' then
            TriggerClientEvent('QBCore:Notify', src, 'Your dealer has earnings to collect first.', 'error'); return
        end
    end

    local depositedDrugs = {}
    local totalValue     = 0
    for itemName, drugCfg in pairs(Config.Drugs) do
        local item = Player.Functions.GetItemByName(itemName)
        if item and item.amount > 0 then
            Player.Functions.RemoveItem(itemName, item.amount)
            TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[itemName], 'remove')
            depositedDrugs[itemName] = item.amount
            totalValue = totalValue + (drugCfg.price * item.amount)
        end
    end

    if totalValue == 0 then
        TriggerClientEvent('QBCore:Notify', src, 'You have no drugs to deposit.', 'error'); return
    end

    MySQL.query(
        "INSERT INTO `gang_dealers` (gang,status,drugs_json,total_value,earned_money) VALUES (?,'idle',?,?,0) " ..
        "ON DUPLICATE KEY UPDATE status='idle',drugs_json=?,total_value=?,earned_money=0,start_time=NULL,end_time=NULL,death_coords=NULL",
        { gang, json.encode(depositedDrugs), totalValue, json.encode(depositedDrugs), totalValue }
    )

    ActiveDealers[gang] = {
        gang=gang, status='idle', drugs=depositedDrugs, totalValue=totalValue,
        earnedMoney=0, startTime=nil, endTime=nil, deathCoords=nil,
    }

    TriggerClientEvent('QBCore:Notify', src,
        ('Deposited drugs worth $%d.'):format(totalValue), 'success')
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:startSelling', function()
    local src    = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local gang = Player.PlayerData.gang and Player.PlayerData.gang.name
    if not gang or not Config.Gangs[gang] then
        TriggerClientEvent('QBCore:Notify', src, 'You are not in a recognised gang.', 'error'); return
    end

    local d = ActiveDealers[gang]
    if not d or d.status ~= 'idle' or d.totalValue == 0 then
        TriggerClientEvent('QBCore:Notify', src, 'Deposit drugs before starting.', 'error'); return
    end

    local drugCount = 0
    for _, amount in pairs(d.drugs) do drugCount = drugCount + amount end

    local durationSecs = math.max(
        math.floor((drugCount * Config.SellTimePerDrug) / Config.SellSpeedMultiplier), 60)

    local now     = os.time()
    local endTime = now + durationSecs
    d.status    = 'selling'
    d.startTime = now
    d.endTime   = endTime

    MySQL.update('UPDATE `gang_dealers` SET status=?,start_time=?,end_time=?,death_coords=NULL WHERE gang=?',
        { 'selling', now, endTime, gang })

    TriggerClientEvent('QBCore:Notify', src,
        ('Dealer on the streets! ~%d min.'):format(math.ceil(durationSecs / 60)), 'success')
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:dealerKilled', function(gang, deathVec)
    if not gang or not Config.Gangs[gang] then return end
    local d = ActiveDealers[gang]
    if not d or d.status ~= 'selling' then return end

    local elapsed     = os.time() - d.startTime
    local totalTime   = d.endTime - d.startTime
    local progress    = math.min(elapsed / totalTime, 1.0)
    local remainValue = math.floor(d.totalValue * (1.0 - progress))

    d.status      = 'dead'
    d.deathCoords = deathVec
    d.earnedMoney = 0

    MySQL.update('UPDATE `gang_dealers` SET status=?,death_coords=?,earned_money=0 WHERE gang=?',
        { 'dead', json.encode(deathVec), gang })

    TriggerClientEvent('qb-gangdealer:client:dealerDied', -1, gang, deathVec, remainValue)
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:lootDrop', function(gang)
    local src    = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local d = ActiveDealers[gang]
    if not d or d.status ~= 'dead' then
        TriggerClientEvent('QBCore:Notify', src, 'Nothing left to loot.', 'error'); return
    end

    local dropAmount = math.floor(d.totalValue * 0.5)
    if dropAmount <= 0 then
        TriggerClientEvent('QBCore:Notify', src, 'The drop is empty.', 'error'); return
    end

    Player.Functions.AddMoney('cash', dropAmount, 'dealer-loot')
    TriggerClientEvent('QBCore:Notify', src,
        ('You looted $%d.'):format(dropAmount), 'success')

    d.totalValue = 0
    MySQL.update('UPDATE `gang_dealers` SET total_value=0 WHERE gang=?', { gang })
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:collectEarnings', function()
    local src    = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local gang = Player.PlayerData.gang and Player.PlayerData.gang.name
    if not gang or not Config.Gangs[gang] then
        TriggerClientEvent('QBCore:Notify', src, 'You are not in a recognised gang.', 'error'); return
    end

    local d = ActiveDealers[gang]
    if not d or d.status ~= 'completed' or d.earnedMoney <= 0 then
        TriggerClientEvent('QBCore:Notify', src, 'Nothing to collect.', 'error'); return
    end

    local payout = d.earnedMoney
    Player.Functions.AddMoney('cash', payout, 'gang-dealer-payout')

    ActiveDealers[gang] = {
        gang=gang, status='idle', drugs={}, totalValue=0,
        earnedMoney=0, startTime=nil, endTime=nil, deathCoords=nil,
    }

    MySQL.update(
        "UPDATE `gang_dealers` SET status='idle',drugs_json=NULL,total_value=0,earned_money=0," ..
        "start_time=NULL,end_time=NULL,death_coords=NULL WHERE gang=?", { gang })

    TriggerClientEvent('QBCore:Notify', src,
        ('Collected $%d (%d%% cut taken).'):format(payout, Config.CutPercentage), 'success')
    SyncToAll()
end)

RegisterNetEvent('qb-gangdealer:server:resetDealer', function()
    local src    = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local gang = Player.PlayerData.gang and Player.PlayerData.gang.name
    if not gang or not Config.Gangs[gang] then return end

    local d = ActiveDealers[gang]
    if not d or d.status ~= 'dead' then
        TriggerClientEvent('QBCore:Notify', src, 'Dealer is not dead.', 'error'); return
    end

    ActiveDealers[gang] = {
        gang=gang, status='idle', drugs={}, totalValue=0,
        earnedMoney=0, startTime=nil, endTime=nil, deathCoords=nil,
    }

    MySQL.update(
        "UPDATE `gang_dealers` SET status='idle',drugs_json=NULL,total_value=0,earned_money=0," ..
        "start_time=NULL,end_time=NULL,death_coords=NULL WHERE gang=?", { gang })

    TriggerClientEvent('QBCore:Notify', src, 'New dealer sent.', 'primary')
    SyncToAll()
end)

QBCore.Functions.CreateCallback('qb-gangdealer:server:getState', function(src, cb, gang)
    local d = ActiveDealers[gang]
    if not d then cb(nil); return end
    local waypoint, progress = GetDealerWaypoint(gang)
    cb({
        status          = d.status,
        totalValue      = d.totalValue,
        earnedMoney     = d.earnedMoney,
        progress        = progress,
        currentWaypoint = waypoint,
        deathCoords     = d.deathCoords,
    })
end)
