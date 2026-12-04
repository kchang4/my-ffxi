---@diagnostic disable: undefined-field
local ffi = require('ffi')

ffi.cdef [[
    typedef struct {
        uint16_t id : 9;
        uint16_t size : 7;
        uint16_t sync;
        uint8_t  Kind;
        uint8_t  unknown00;
        char     Str[128];
    } RegisteredTrustAbilityCommandPacket;
]]

local function getChatLines(player)
    local lines = {}
    for _, packet in pairs(player.packets:getIncoming()) do
        if packet.type == 0x017 then
            local text = ''
            for i = 0, packet.size - 24 do
                local byte = packet.data[i + 23]
                if byte == nil or byte == 0 then
                    break
                end

                text = string.format('%s%s', text, string.char(byte))
            end

            table.insert(lines, text)
        end
    end

    return lines
end

local function sendCommand(player, command)
    player.packets:clear()
    local packet = ffi.new('RegisteredTrustAbilityCommandPacket')
    ffi.copy(packet.Str, command)
    player.packets:send(0x0B5, packet, ffi.sizeof(packet))
    xi.test.world:skipTime(1)
    return getChatLines(player)
end

local function findLine(lines, prefix)
    for _, line in ipairs(lines) do
        if line:sub(1, #prefix) == prefix then
            return line
        end
    end

    return nil
end

local function countPrefix(lines, prefix)
    local count = 0
    for _, line in ipairs(lines) do
        if line:sub(1, #prefix) == prefix then
            count = count + 1
        end
    end

    return count
end

local function findTrust(player, trustId)
    for _, member in ipairs(player:getPartyWithTrusts()) do
        if member:isTrust() and member:getTrustID() == trustId then
            return member
        end
    end

    return nil
end

local function spawnValaineral(player)
    player:spawnTrust(xi.magic.spell.VALAINERAL)
    xi.test.world:skipTime(1)
    local valaineral = findTrust(player, xi.magic.spell.VALAINERAL)
    assert(valaineral, 'precondition: Valaineral was summoned')
    return valaineral
end

local function releaseValaineral(player, valaineral)
    player.actions:trigger(valaineral)
    xi.test.world:skipTime(3)
    assert(not findTrust(player, xi.magic.spell.VALAINERAL), 'Valaineral did not despawn')
end

local function spawnTestTarget(player)
    local mob = player.entities:moveTo('Wild_Rabbit')
    mob:respawn()
    mob:setMobMod(xi.mobMod.NO_MOVE, 1)
    mob:setUnkillable(true)
    mob:setPos(player:getPos())
    return mob
end

local function tickWorld(seconds)
    for _ = 1, seconds do
        xi.test.world:skipTime(1)
        xi.test.world:tick()
    end
end

describe('Registered Trust job abilities', function()
    before_each(function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 1)
    end)

    it('lists all eight Valaineral abilities and rejects a choice above the row level', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 20 })
        local valaineral = spawnValaineral(player)
        assert(valaineral:getMainLvl() == 20, 'precondition: Valaineral is level 20')

        local lines = sendCommand(player, '!trust abilities valaineral 3')
        local expected =
        {
            { 1, 5, 'Provoke' },
            { 2, 30, 'Sentinel' },
            { 3, 50, 'Chivalry' },
            { 4, 50, 'Defender' },
            { 5, 62, 'Rampart' },
            { 6, 70, 'Majesty' },
            { 7, 75, 'Fealty' },
            { 8, 75, 'Divine Emblem' },
        }

        assert(countPrefix(lines, 'KJALIST|valaineral|3|') == #expected, 'Valaineral did not return all eight abilities')
        for _, option in ipairs(expected) do
            local prefix = string.format('KJALIST|valaineral|3|%d|%d|', option[1], option[2])
            local row = findLine(lines, prefix)
            assert(row and row:sub(#prefix + 1) == option[3], string.format('option %d did not match its English name and level', option[1]))
        end

        local state = findLine(lines, 'KJA|valaineral|3|')
        assert(state == 'KJA|valaineral|3|20|0|2|Self lacks Sentinel', 'low-level row state was not reported correctly')

        local rejection = sendCommand(player, '!trust ability valaineral 3 1')
        assert(findLine(rejection, 'TRUSTERR|ability|'), 'a Provoke choice was accepted for a locked Sentinel row')
        assert(player:getCharVar('SmartTrustAbility_valaineral_3') == 0, 'rejected ability choice changed the saved value')

        rejection = sendCommand(player, '!trust ability valaineral 2 8')
        assert(findLine(rejection, 'TRUSTERR|ability|'), 'a level 75 ability was accepted at level 20')
        assert(player:getCharVar('SmartTrustAbility_valaineral_2') == 0, 'rejected high-level choice changed the saved value')
    end)

    it('selects a high-level ability, restores stock, and preserves a saved selection across resummon', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 80 })
        local valaineral = spawnValaineral(player)
        assert(valaineral:getMainLvl() == 80, 'precondition: Valaineral is level 80')

        local lines = sendCommand(player, '!trust ability valaineral 2 8')
        assert(findLine(lines, 'KJA|valaineral|2|80|8|1|Always'), 'Divine Emblem selection was not returned with its stock default')
        assert(player:getCharVar('SmartTrustAbility_valaineral_2') == 8, 'Divine Emblem selection was not stored')

        lines = sendCommand(player, '!trust ability valaineral 2 0')
        assert(findLine(lines, 'KJA|valaineral|2|80|0|1|Always'), 'restore did not return the row to its stock Provoke')
        assert(player:getCharVar('SmartTrustAbility_valaineral_2') == 0, 'restore did not clear the saved override')

        sendCommand(player, '!trust ability valaineral 2 8')
        local mob = spawnTestTarget(player)
        releaseValaineral(player, valaineral)
        valaineral = spawnValaineral(player)
        assert(valaineral:getMainLvl() == 80, 'resummoned Valaineral lost its high level')

        local usedEmblem = false
        valaineral:addListener('ABILITY_USE', 'TEST_REGISTERED_DIVINE_EMBLEM', function(_, _, ability)
            if ability:getID() == xi.ja.DIVINE_EMBLEM then
                usedEmblem = true
            end
        end)

        assert(player:orderTrust(valaineral, 'attack', mob), 'owner could not order Valaineral into combat')
        for _ = 1, 30 do
            tickWorld(1)
            if usedEmblem then
                break
            end
        end

        valaineral:removeListener('TEST_REGISTERED_DIVINE_EMBLEM')
        assert(usedEmblem, 'resummoned Valaineral did not register its selected Divine Emblem action')
        lines = sendCommand(player, '!trust abilities valaineral 2')
        assert(findLine(lines, 'KJA|valaineral|2|80|8|1|Always'), 'saved selection did not survive resummon')
    end)

    it('does not register a saved ability below its own unlock level after resummon', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 80 })
        local valaineral = spawnValaineral(player)
        sendCommand(player, '!trust ability valaineral 2 8')
        local mob = spawnTestTarget(player)
        releaseValaineral(player, valaineral)

        player:setLevel(74)
        valaineral = spawnValaineral(player)
        assert(valaineral:getMainLvl() == 74, 'resummoned Valaineral did not use the lower level')

        local usedEmblem = false
        valaineral:addListener('ABILITY_USE', 'TEST_LOCKED_DIVINE_EMBLEM', function(_, _, ability)
            if ability:getID() == xi.ja.DIVINE_EMBLEM then
                usedEmblem = true
            end
        end)

        assert(player:orderTrust(valaineral, 'attack', mob), 'owner could not order the lower-level Trust')
        tickWorld(20)
        valaineral:removeListener('TEST_LOCKED_DIVINE_EMBLEM')
        assert(not usedEmblem, 'a saved level 75 ability ran after Valaineral resummoned at level 74')

        local lines = sendCommand(player, '!trust abilities valaineral 2')
        assert(findLine(lines, 'KJA|valaineral|2|74|8|1|Always'), 'the locked saved option was not retained for display')
    end)

    it('keeps Kupipi without registered job abilities', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        spawnValaineral(player)

        local lines = sendCommand(player, '!trust abilities kupipi 2')
        assert(findLine(lines, 'TRUSTERR|ability|'), 'Kupipi unexpectedly exposed a registered ability row')
        lines = sendCommand(player, '!trust ability kupipi 2 1')
        assert(findLine(lines, 'TRUSTERR|ability|'), 'Kupipi unexpectedly accepted a job ability override')
    end)

    it('blocks Lua useJobAbility calls for a Trust ability outside its registered repertoire', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 80 })
        local mob = spawnTestTarget(player)
        local valaineral = spawnValaineral(player)
        assert(player:orderTrust(valaineral, 'attack', mob), 'owner could not order Valaineral into combat')

        local usedAggressor = false
        valaineral:addListener('ABILITY_USE', 'TEST_UNREGISTERED_AGGRESSOR', function(_, _, ability)
            if ability:getID() == xi.ja.AGGRESSOR then
                usedAggressor = true
            end
        end)

        valaineral:useJobAbility(xi.ja.AGGRESSOR)
        tickWorld(3)
        valaineral:removeListener('TEST_UNREGISTERED_AGGRESSOR')
        assert(not usedAggressor, 'Valaineral used an unregistered Aggressor through useJobAbility')
    end)
end)
