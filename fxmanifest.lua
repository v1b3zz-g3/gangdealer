--server_script '@sf_lib/src/include/server.lua'
--client_script '@sf_lib/src/include/client.lua'
fx_version 'cerulean'
game 'gta5'

author 'Vibezz'
description 'Gang NPC Dealer System - Persistent drug selling NPCs'
version '1.1.0'

shared_scripts {
    'config.lua'
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua'
}

client_scripts {
    'client.lua'
}

ui_page 'nui/index.html'

files {
    'nui/index.html'
}

dependencies {
    'qb-core',
    'oxmysql',
    'qb-target',
    'qb-menu',
}
