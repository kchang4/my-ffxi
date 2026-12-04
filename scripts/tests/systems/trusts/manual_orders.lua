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
    } GP_CLI_COMMAND_CHAT_STD;

    typedef struct {
        uint32_t header;
        float x, z, y;
        uint16_t moveTime, moveFrame;
        int8_t dir;
        uint8_t flags;
        uint16_t faceTarget;
        uint32_t timeNow, padding;
    } SmartTrustTestPosition;
]]

local function sendCommand(player, message)
    local packet = ffi.new('GP_CLI_COMMAND_CHAT_STD')
    ffi.copy(packet.Str, message)
    player.packets:send(0x0B5, packet, ffi.sizeof(packet))
    xi.test.world:skipTime(1)
end

local function getChatText(player)
    local messages = {}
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

            table.insert(messages, text)
        end
    end

    return table.concat(messages, '\n')
end

local function hasChatText(player, expected)
    return string.find(getChatText(player), expected, 1, true) ~= nil
end

local function findTrust(player, trustId)
    for _, member in ipairs(player:getPartyWithTrusts()) do
        if member:isTrust() and member:getTrustID() == trustId then
            return member
        end
    end

    return nil
end

local function tickWorld(seconds)
    for _ = 1, seconds do
        xi.test.world:skipTime(1)
        xi.test.world:tick()
    end
end

local function isAttacking(trust, target)
    local enemy = trust:getTarget()
    return trust:isEngaged() and enemy and enemy:getID() == target:getID()
end

local function horizontalDistance(first, second)
    local xDistance = first:getXPos() - second:getXPos()
    local zDistance = first:getZPos() - second:getZPos()
    return math.sqrt(xDistance * xDistance + zDistance * zDistance)
end

local function positionPull(player, trust, mob)
    -- Use the same navigable stretch for every case, independent of the rabbit's random region spawn.
    player:setPos(-368, -51.1, 270, 0)
    local start = GetFurthestValidPosition(trust:getMaster(), 0, 0)
    assert(start, 'precondition: pull fixture is on the West Ronfaure navmesh')
    player:setPos(start.x, start.y, start.z, 0)
    -- Give the opener a clear cast line and leave a real return trip to verify.
    for direction = 0, 7 do
        local pos = GetFurthestValidPosition(trust:getMaster(), 8, direction * math.pi / 4)
        if pos then
            trust:setPos(pos.x, pos.y, pos.z, 0)
            -- A region-spawned rabbit can retain its earlier roaming path after teleport.
            mob:clearPath()
            mob:setBaseSpeed(0)
            mob:setSpawn(pos.x, pos.y, pos.z, 0)
            mob:setPos(pos.x, pos.y, pos.z, 0)
            if horizontalDistance(player, trust) > 4 and player:canSee(mob, false) then
                return
            end
        end
    end

    error('precondition: a visible pull position on the navigation mesh')
end

describe('Smart Trust manual orders', function()
    ---@type CClientEntityPair
    local player
    ---@type CBaseEntity
    local mob
    ---@type CBaseEntity
    local valaineral
    ---@type CBaseEntity
    local kupipi

    before_each(function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 1)

        player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        mob = player.entities:moveTo('Wild_Rabbit')
        mob:respawn()
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setUnkillable(true)
        mob:setPos(player:getPos())
        -- The FFXI client sends its cursor target with its position while sheathed.
        local position = ffi.new('SmartTrustTestPosition')
        position.x = player:getXPos()
        position.z = player:getYPos()
        position.y = player:getZPos()
        position.faceTarget = mob:getTargID()
        player.packets:send(0x015, position, ffi.sizeof(position))
        assert(player:getCursorTarget() and player:getCursorTarget():getID() == mob:getID())

        player:spawnTrust(xi.magic.spell.VALAINERAL)
        player:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)

        valaineral = findTrust(player, xi.magic.spell.VALAINERAL)
        kupipi = findTrust(player, xi.magic.spell.KUPIPI)
        assert(valaineral and kupipi, 'precondition: Valaineral and Kupipi were summoned')
        -- Random summon offsets can place the second Trust behind terrain.
        valaineral:setPos(player:getPos())
        kupipi:setPos(player:getPos())
    end)

    it('reports the default profile, then saves and restores a customized profile', function()
        sendCommand(player, '!trust show kupipi')
        assert(hasChatText(player, 'TRUSTCFG|kupipi|on|melee|default|default'), 'Kupipi defaults were not reported')

        sendCommand(player, '!trust config kupipi off job early ranged')
        sendCommand(player, '!trust show kupipi')
        assert(hasChatText(player, 'TRUSTCFG|kupipi|off|job|early|ranged'), 'Kupipi profile was not saved')

        sendCommand(player, '!trust config kupipi on melee default default')
        sendCommand(player, '!trust show kupipi')
        assert(hasChatText(player, 'TRUSTCFG|kupipi|on|melee|default|default'), 'Kupipi profile was not restored to defaults')
    end)

    it('orders both supported Trusts to attack, then stops both', function()
        sendCommand(player, '!trust attack <t>')
        tickWorld(2)

        assert(isAttacking(valaineral, mob), 'Valaineral did not attack the selected target')
        assert(isAttacking(kupipi, mob), 'Kupipi did not attack the selected target')
        assert(hasChatText(player, 'TRUSTOK|attack|'), 'attack confirmation was not sent')

        sendCommand(player, '!trust stop')
        tickWorld(1)

        assert(not valaineral:isEngaged() and not valaineral:getTarget(), 'Valaineral did not stop')
        assert(not kupipi:isEngaged() and not kupipi:getTarget(), 'Kupipi did not stop')
        assert(hasChatText(player, 'TRUSTOK|stop|'), 'stop confirmation was not sent')
    end)

    it('saves individual combat gambits for only the issuing character', function()
        local other = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        sendCommand(player, '!trust rule valaineral 2 off')
        player.packets:clear()
        sendCommand(player, '!trust rules valaineral')
        assert(hasChatText(player, '|2,0,Provoke'), 'disabled Provoke was not in the saved profile')

        sendCommand(other, '!trust rules valaineral')
        assert(hasChatText(other, '|2,1,Provoke'), 'another character inherited the disabled gambit')

        sendCommand(player, '!trust rule valaineral 2 on')
        player.packets:clear()
        sendCommand(player, '!trust rules valaineral')
        assert(hasChatText(player, '|2,1,Provoke'), 'Provoke did not return to its default')
    end)

    it('stops immediately and waits for sleep to wear off before returning', function()
        valaineral:setPos(player:getXPos() + 8, player:getYPos(), player:getZPos())
        valaineral:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = mob })
        local sleepingAt = valaineral:getPos()
        assert(valaineral:hasStatusEffect(xi.effect.SLEEP_I))
        sendCommand(player, '!trust stop')
        tickWorld(2)
        assert(valaineral:getXPos() == sleepingAt.x and valaineral:getZPos() == sleepingAt.z)
        assert(not valaineral:isEngaged())
        valaineral:delStatusEffect(xi.effect.SLEEP_I)
    end)

    it('excludes a Trust with join set to off from a group attack', function()
        sendCommand(player, '!trust config kupipi off melee default default')
        sendCommand(player, '!trust attack <t>')
        tickWorld(2)

        assert(isAttacking(valaineral, mob), 'Valaineral did not attack the selected target')
        assert(not kupipi:isEngaged() and not kupipi:getTarget(), 'Kupipi ignored its join=off setting')
        assert(hasChatText(player, 'Kupipi was skipped'), 'the response did not report Kupipi as skipped')
    end)

    it('rejects an order from a player who does not own the Trust', function()
        assert(player:orderTrust(valaineral, 'attack', mob), 'owner attack order was rejected')
        tickWorld(1)

        local stranger = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        stranger:setPos(player:getPos())
        assert(not stranger:orderTrust(valaineral, 'stop', nil), 'a stranger ordered another player\'s Trust')
        tickWorld(1)

        assert(isAttacking(valaineral, mob), 'the foreign stop changed the owner\'s Trust order')
    end)

    it('refuses commands when smart Trusts are disabled', function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 0)

        assert(not player:orderTrust(kupipi, 'attack', mob), 'orderTrust accepted a command while disabled')
        sendCommand(player, '!trust attack <t>')

        assert(not valaineral:isEngaged() and not kupipi:isEngaged(), 'Trusts followed an order while disabled')
        assert(hasChatText(player, 'TRUSTERR|disabled|'), 'disabled-command response was not sent')
    end)

    it('refuses to attack or pull another party\'s claimed monster', function()
        local claimant = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        claimant:setPos(mob:getPos())
        mob:updateClaim(claimant)

        sendCommand(player, '!trust attack <t>')
        assert(hasChatText(player, 'TRUSTERR|order|'))
        player.packets:clear()
        sendCommand(player, '!trust kupipi pull <t>')
        assert(hasChatText(player, 'TRUSTERR|order|'))
        assert(not valaineral:isEngaged() and not kupipi:isEngaged())
    end)

    it('cancels a pull and follows the summoner after stop', function()
        positionPull(player, valaineral, mob)
        sendCommand(player, '!trust valaineral pull <t>')
        assert(hasChatText(player, 'TRUSTOK|pull|'))
        sendCommand(player, '!trust stop')
        tickWorld(8)

        assert(not valaineral:isEngaged() and not valaineral:getTarget())
        assert(horizontalDistance(valaineral, player) <= 3.5)
    end)

    it('tags with melee, returns to the owner and re-engages by default', function()
        local tagged = false
        local regrouped = false
        valaineral:addListener('ATTACK', 'SMART_TRUST_MELEE', function(_, target)
            tagged = target:getID() == mob:getID()
        end)

        valaineral:addListener('ENGAGE', 'SMART_TRUST_REGROUP', function(_, target)
            if tagged and target:getID() == mob:getID() then
                regrouped = horizontalDistance(valaineral, player) <= 3.5
            end
        end)

        positionPull(player, valaineral, mob)
        valaineral:setPos(player:getPos())
        sendCommand(player, '!trust valaineral pull <t>')
        assert(hasChatText(player, 'TRUSTOK|pull|'), getChatText(player))
        for _ = 1, 25 do
            tickWorld(1)
            if regrouped then
                break
            end
        end

        valaineral:removeListener('SMART_TRUST_MELEE')
        valaineral:removeListener('SMART_TRUST_REGROUP')
        assert(tagged and regrouped, 'melee opener did not complete the tag and return')
    end)

    it('uses Valaineral\'s Provoke for a job-based pull', function()
        local usedAbility
        local distanceAtProvoke
        local returnedBeforeAttack = false

        valaineral:addListener('ABILITY_USE', 'SMART_TRUST_PROVOKE', function(_, _, ability)
            if ability:getID() == xi.jobAbility.PROVOKE and not usedAbility then
                usedAbility = ability:getID()
                distanceAtProvoke = horizontalDistance(valaineral, player)
            end
        end)

        sendCommand(player, '!trust config valaineral on job default default')
        positionPull(player, valaineral, mob)
        sendCommand(player, '!trust valaineral pull <t>')
        assert(hasChatText(player, 'TRUSTOK|pull|'), getChatText(player))
        for _ = 1, 25 do
            tickWorld(1)
            if isAttacking(valaineral, mob) then
                returnedBeforeAttack = horizontalDistance(valaineral, player) <= 3.5
                break
            end
        end

        valaineral:removeListener('SMART_TRUST_PROVOKE')

        assert(usedAbility == xi.jobAbility.PROVOKE, 'Valaineral did not use Provoke for the pull')
        assert(distanceAtProvoke and distanceAtProvoke > 3.5, 'Valaineral did not move out to pull the target')
        assert(returnedBeforeAttack, 'Valaineral did not return to the party before attacking')
        assert(hasChatText(player, 'TRUSTOK|pull|'), 'pull confirmation was not sent')
    end)

    it('uses Kupipi\'s Slow for a job-based pull', function()
        local usedSpell
        local returnedBeforeAttack = false

        kupipi:addListener('MAGIC_USE', 'SMART_TRUST_SLOW', function(_, target, spell)
            if
                target and
                target:getID() == mob:getID() and
                spell:getID() == xi.magic.spell.SLOW
            then
                usedSpell = spell:getID()
            end
        end)

        sendCommand(player, '!trust config kupipi on job default default')
        positionPull(player, kupipi, mob)
        sendCommand(player, '!trust kupipi pull <t>')
        assert(hasChatText(player, 'TRUSTOK|pull|'), getChatText(player))
        for _ = 1, 25 do
            tickWorld(1)
            if usedSpell and isAttacking(kupipi, mob) then
                returnedBeforeAttack = horizontalDistance(kupipi, player) <= 3.5
                break
            end
        end

        kupipi:removeListener('SMART_TRUST_SLOW')

        assert(usedSpell == xi.magic.spell.SLOW, 'Kupipi did not cast Slow on the selected target')
        assert(returnedBeforeAttack, 'Kupipi did not return to the party before attacking')
        assert(hasChatText(player, 'TRUSTOK|pull|'), 'pull confirmation was not sent')
    end)
end)
