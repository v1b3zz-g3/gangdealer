--[[
    qb-gangdealer | config.lua
    Central configuration — edit here to customise all dealer behaviour.
]]

Config = {}

-- ─────────────────────────────────────────────────────────────
-- GENERAL SETTINGS
-- ─────────────────────────────────────────────────────────────
Config.CutPercentage       = 30      -- % the dealer keeps from total sale value
Config.SellSpeedMultiplier = 1.0     -- Higher = faster sell completion (2.0 = 2× speed)
Config.SellTimePerDrug     = 30      -- Server seconds required to sell 1 unit of any drug
Config.NPCHealth           = 200     -- Extra health added on top of GTA default max
Config.NPCCombatReaction   = true    -- NPC will draw a pistol and fight when attacked
Config.InteractionDistance = 2.5     -- qb-target detection radius (metres)
Config.TextRenderDistance  = 15.0    -- Max distance (metres) for floating 3D text
Config.SyncInterval        = 30000   -- How often (ms) the server pushes state to clients

-- Map blip settings
Config.BlipSprite          = 309
Config.BlipScale           = 0.8

-- ─────────────────────────────────────────────────────────────
-- DRUG ITEMS THE DEALER CAN SELL
-- item key must match the QBCore shared item name exactly
-- ─────────────────────────────────────────────────────────────
Config.Drugs = {
    ['packaged_weed']          = { label = 'Weed',        price = 80  },
    ['coke']          = { label = 'Cocaine',     price = 500 },
    ['heroin']        = { label = 'Heroin',      price = 350 },
    ['meth']          = { label = 'Meth',        price = 300 },
    ['crack_cocaine'] = { label = 'Crack',       price = 250 },
    ['oxy']           = { label = 'Oxycodone',   price = 200 },
    ['weed_brick']    = { label = 'Weed Brick',  price = 600 },
    ['xanax']         = { label = 'Xanax',       price = 180 },
}

-- ─────────────────────────────────────────────────────────────
-- SELL ZONES  (NPC walks through these in order)
-- ─────────────────────────────────────────────────────────────
Config.SellZones = {
    { coords = vector3(-1345.0, -1278.0,  4.0), label = 'Strawberry'     },
    { coords = vector3(  128.0, -1935.0, 20.0), label = 'Davis'          },
    { coords = vector3( -100.0, -1620.0, 28.0), label = 'Cypress Flats'  },
    { coords = vector3( -600.0,  -880.0, 20.0), label = 'Little Seoul'   },
    { coords = vector3( 1200.0, -1450.0, 33.0), label = 'Chamberlain'    },
    { coords = vector3(  256.0, -1392.0, 28.0), label = 'Strawberry Ave' },
    { coords = vector3(  365.0, -2063.0, 20.0), label = 'Elysian Island' },
}

-- ─────────────────────────────────────────────────────────────
-- GANG DEFINITIONS
-- startPos  = where the NPC stands when idle / returns after selling
-- npcModel  = valid GTA V ped model hash string
-- ─────────────────────────────────────────────────────────────
Config.Gangs = {
    ['ballas'] = {
        label    = 'Ballas',
        startPos = { x = -1050.0, y = -1266.0, z = 5.0,  h = 180.0 },
        npcModel = 'g_m_y_ballaorig_01',
    },
    ['vagos'] = {
        label    = 'Vagos',
        startPos = { x =   252.0, y = -1310.0, z = 28.0, h =  90.0 },
        npcModel = 'g_m_y_mexgang01',
    },
    ['bloods'] = {
        label    = 'Bloods',
        startPos = { x =   140.0, y = -1964.0, z = 20.0, h = 270.0 },
        npcModel = 'g_m_y_famdnf_01',
    },
    ['families'] = {
        label    = 'Families',
        startPos = { x =  -395.0, y = -1609.0, z = 27.0, h = 180.0 },
        npcModel = 'g_m_y_famdnf_01',
    },
    ['marabunta'] = {
        label    = 'Marabunta Grande',
        startPos = { x =  1192.0, y = -1471.0, z = 33.0, h =   0.0 },
        npcModel = 'g_m_y_salvaboss_01',
    },
    ['lost'] = {
        label    = 'The Lost MC',
        startPos = { x =   960.0, y =  -145.0, z = 71.0, h = 320.0 },
        npcModel = 'g_m_y_lost01',
    },
    ['MarinosOg'] = {
        label    = 'Marinos OG',
        startPos = { x =  365.0, y = -2063.0, z = 20.0, h = 90.0 },
        npcModel = 'g_m_y_salvagoon_01',
    }
}