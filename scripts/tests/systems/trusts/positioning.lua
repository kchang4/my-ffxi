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
    } SmartTrustPositionCommandPacket;
]]

local function sendCommand(player, message)
    player.packets:clear()
    local packet = ffi.new('SmartTrustPositionCommandPacket')
    ffi.copy(packet.Str, message)
    player.packets:send(0x0B5, packet, ffi.sizeof(packet))
    xi.test.world:skipTime(1)

    local lines = {}
    for _, incoming in pairs(player.packets:getIncoming()) do
        if incoming.type == 0x017 then
            local text = ''
            for i = 0, incoming.size - 24 do
                local byte = incoming.data[i + 23]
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

local function findLine(lines, prefix)
    for _, line in ipairs(lines) do
        if line:sub(1, #prefix) == prefix then
            return line
        end
    end

    return nil
end

local function trustPosition(player, index)
    local line = findLine(sendCommand(player, string.format('!trust %d position show', index)), string.format('TRUSTPOS|%d|', index))
    assert(line, string.format('TRUSTPOS for Trust %d was missing', index))

    return line
end

local function assertExport(player, index, expectedBase, expectedValues)
    local lines = sendCommand(player, string.format('!trust %d position export', index))
    local expected =
    {
        string.format('!trust %d position %s', index, expectedBase),
        string.format('!trust %d position set %s', index, expectedValues),
    }

    assert(#lines == #expected, string.format('export returned %d lines instead of %d: %s', #lines, #expected, table.concat(lines, '\n')))
    for i, line in ipairs(expected) do
        assert(lines[i] == line, string.format('export line %d expected "%s", got "%s"', i, line, lines[i]))
    end

    return lines
end

local function importExport(player, index, lines, expectedPosition)
    for _, line in ipairs(lines) do
        sendCommand(player, line)
    end

    assert(trustPosition(player, index) == expectedPosition, 'exported commands did not restore the effective position profile')
end

local function tickWorld(seconds)
    for _ = 1, seconds do
        xi.test.world:skipTime(1)
        xi.test.world:tick()
    end
end

local function findTrust(player, trustId)
    for _, member in ipairs(player:getPartyWithTrusts()) do
        if member:isTrust() and member:getTrustID() == trustId then
            return member
        end
    end

    return nil
end

local function horizontalDistance(first, second)
    local firstPosition = first:getPos()
    local secondPosition = second:getPos()
    local xDistance = firstPosition.x - secondPosition.x
    local zDistance = firstPosition.z - secondPosition.z
    return math.sqrt(xDistance * xDistance + zDistance * zDistance)
end

local function positionText(entity)
    local position = entity:getPos()
    return string.format('(%.2f, %.2f, %.2f)', position.x, position.y, position.z)
end

local function combatFixture()
    local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
    local target = player.entities:moveTo('Forest_Hare')
    target:respawn()
    player:setPos(0, -40.15, 0, 0)
    local center = GetFurthestValidPosition(player, 0, 0)
    assert(center, 'precondition: a safe West Ronfaure position was available')
    player:setPos(center.x, center.y, center.z, 0)
    target:setMobMod(xi.mobMod.NO_MOVE, 1)
    target:setUnkillable(true)
    target:setBehavior(bit.bor(target:getBehavior(), xi.behavior.NO_TURN))
    target:clearPath()
    target:setBaseSpeed(0)
    target:setPos(center.x, center.y, center.z, 0)
    target:setRotation(0)
    return player, target, center
end

describe('Smart Trust position profiles', function()
    before_each(function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 1)
    end)

    it('exports effective Kupipi and Valaineral stock as complete, reusable commands', function()
        local kupipiStock = 'TRUSTPOS|2|stock|0|leash 15 ring auto 9 2 urgent hold'
        local valaineralStock = 'TRUSTPOS|1|stock|0|engaged 15 melee auto 9 2 urgent hold'
        local kupipiValues = 'trigger leash leash 15 place ring side auto range 9 buffer 2 spread urgent blocked hold'
        local valaineralValues = 'trigger engaged leash 15 place melee side auto range 9 buffer 2 spread urgent blocked hold'
        local kupipiOwner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local kupipiReceiver = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local valaineralOwner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local valaineralReceiver = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })

        sendCommand(kupipiOwner, '!trust 2 stock')
        assert(trustPosition(kupipiOwner, 2) == kupipiStock, 'Kupipi stock position did not reflect the server default')
        local kupipiExport = assertExport(kupipiOwner, 2, 'stock', kupipiValues)
        importExport(kupipiReceiver, 2, kupipiExport, kupipiStock)
        sendCommand(kupipiReceiver, '!trust 2 position flank')
        sendCommand(kupipiReceiver, kupipiExport[2])
        assert(trustPosition(kupipiReceiver, 2):match('|([^|]+)$') == kupipiStock:match('|([^|]+)$'), 'fields alone must recreate stock over a different preset')

        sendCommand(valaineralOwner, '!trust 1 stock')
        assert(trustPosition(valaineralOwner, 1) == valaineralStock, 'Valaineral stock position did not reflect the server default')
        local valaineralExport = assertExport(valaineralOwner, 1, 'stock', valaineralValues)
        importExport(valaineralReceiver, 1, valaineralExport, valaineralStock)
    end)

    it('round trips a customized flank profile between characters with two explicit commands', function()
        local source = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local destination = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local values = 'engaged 12 flank right far 3 most cover'

        sendCommand(source, '!trust 2 position flank')
        sendCommand(source, '!trust 2 position set leash 12 side right buffer 3 spread most blocked cover')
        local expected = trustPosition(source, 2)
        assert(expected == 'TRUSTPOS|2|flank|234|engaged 12 flank right far 3 most cover', 'the flank overrides were not saved as one effective profile')

        local exported = assertExport(source, 2, 'flank', 'trigger engaged leash 12 place flank side right range far buffer 3 spread most blocked cover')
        assert(exported[2] == string.format('!trust 2 position set %s', 'trigger engaged leash 12 place flank side right range far buffer 3 spread most blocked cover'),
            'flank export omitted full values or depended on hidden preset state')

        sendCommand(destination, '!trust 2 config on melee default ranged')
        assert(trustPosition(destination, 2) == 'TRUSTPOS|2|ranged|0|engaged 15 ring auto 6 2 urgent hold', 'precondition: destination had a different position setup')
        importExport(destination, 2, exported, expected)
        assert(destination:getCharVar('SmartTrustKup') ~= source:getCharVar('SmartTrustKup'), 'the export round trip reused the source character profile')
    end)

    it('rejects invalid or partial edits without changing any saved field', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local baseline = trustPosition(player, 2)
        local invalidCommands =
        {
            '!trust 2 position set leash 9 place ring range far',
            '!trust 2 position set trigger engaged leash 9 place ring range 9 side auto side left',
            '!trust 2 position set leash 9 buffer 4',
            '!trust 2 position set side diagonal',
            '!trust 2 position set unknown value',
            '!trust 2 position set leash 19',
        }

        for _, command in ipairs(invalidCommands) do
            local lines = sendCommand(player, command)
            assert(findLine(lines, 'TRUSTERR|position|'), string.format('invalid edit was accepted: %s', command))
            assert(trustPosition(player, 2) == baseline, string.format('invalid edit partially changed the profile: %s', command))
        end

        local valaineralBefore = trustPosition(player, 1)
        local valaineralFlank = sendCommand(player, '!trust 1 position set place flank')
        assert(findLine(valaineralFlank, 'TRUSTERR|position|'), 'Valaineral accepted a healer-only flank destination')
        assert(trustPosition(player, 1) == valaineralBefore, 'rejected Valaineral flank edit changed the profile')

        local valid = sendCommand(player, '!trust 2 position set trigger leash leash 9 place ring range 12 blocked cover')
        assert(findLine(valid, 'TRUSTPOS|2|'), 'valid edit was not accepted')
        assert(trustPosition(player, 2) == 'TRUSTPOS|2|stock|146|leash 9 ring auto 12 2 urgent cover', 'the valid multi-field edit did not save every field')

        sendCommand(player, '!trust 2 position reset blocked')
        assert(trustPosition(player, 2) == 'TRUSTPOS|2|stock|18|leash 9 ring auto 12 2 urgent hold', 'reset did not restore the selected field to its base value')
        sendCommand(player, '!trust 2 position default')
        assert(trustPosition(player, 2) == baseline, 'default did not clear all position overrides')

        sendCommand(player, '!trust 2 stock')
        local stock = trustPosition(player, 2)
        local rejection = sendCommand(player, '!trust 2 position set leash 9')
        assert(findLine(rejection, 'TRUSTERR|position|'), 'stock mode allowed a position edit')
        assert(trustPosition(player, 2) == stock, 'rejected stock edit changed the effective position')
    end)

    it('keeps position profiles and legacy distance settings character scoped', function()
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        local other = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })

        sendCommand(owner, '!trust 2 config on melee default ranged')
        assert(trustPosition(owner, 2) == 'TRUSTPOS|2|ranged|0|engaged 15 ring auto 6 2 urgent hold', 'legacy ranged distance did not produce its effective default position')
        sendCommand(owner, '!trust 2 position set side left buffer 3')
        assert(owner:getCharVar('SmartPos_kupipi') ~= 0, 'the owner did not receive a saved position profile')
        assert(owner:getCharVar('SmartTrustKup') == 2, 'saving position settings changed the legacy distance profile')

        assert(trustPosition(other, 2) == 'TRUSTPOS|2|stock|0|leash 15 ring auto 9 2 urgent hold', 'a second character inherited Kupipi settings')
        assert(other:getCharVar('SmartPos_kupipi') == 0, 'a second character received the owner position char var')
        assert(other:getCharVar('SmartTrustKup') == 0, 'a second character received the owner legacy distance char var')
    end)

    it('resumes the saved legacy distance after stock mode and applies profile fields on summon', function()
        local player = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        local expectedPosition = 'TRUSTPOS|1|ranged|0|engaged 15 ring auto 6 2 urgent hold'

        sendCommand(player, '!trust 1 config on melee default ranged')
        assert(trustPosition(player, 1) == expectedPosition, 'Valaineral legacy ranged distance was not visible')
        sendCommand(player, '!trust 1 stock')
        assert(trustPosition(player, 1) == 'TRUSTPOS|1|stock|0|engaged 15 melee auto 9 2 urgent hold', 'stock mode did not select the native Valaineral position')
        sendCommand(player, '!trust 1 custom')
        assert(trustPosition(player, 1) == expectedPosition, 'custom mode did not resume the saved legacy ranged distance')
        assert(player:getCharVar('SmartTrustVal') == 2, 'stock and custom switching changed the saved legacy distance')

        player:spawnTrust(xi.magic.spell.VALAINERAL)
        xi.test.world:skipTime(1)
        local valaineral = findTrust(player, xi.magic.spell.VALAINERAL)

        assert(valaineral, 'Valaineral was not summoned')
        assert(valaineral:getMobMod(xi.mobMod.TRUST_DISTANCE) == xi.trust.movementType.MID_RANGE, 'untouched legacy ranged distance was not applied on summon')
        assert(valaineral:getLocalVar('StPosLeash') == 0, 'an untouched profile unexpectedly set a position leash')

        player.actions:trigger(valaineral)
        xi.test.world:skipTime(3)

        sendCommand(player, '!trust 1 position set trigger leash leash 12 range 12 side left spread tank blocked cover')
        player:spawnTrust(xi.magic.spell.VALAINERAL)
        xi.test.world:skipTime(1)
        valaineral = findTrust(player, xi.magic.spell.VALAINERAL)

        assert(valaineral, 'Valaineral was not summoned')
        assert(valaineral:getMobMod(xi.mobMod.TRUST_DISTANCE) == 12, 'Valaineral did not receive the custom ring distance')
        assert(valaineral:getLocalVar('StPosLeash') == 12, 'Valaineral did not receive the custom leash')

        sendCommand(player, '!trust 2 position flank')
        sendCommand(player, '!trust 2 position set side right buffer 3 spread most blocked cover')
        player:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)
        local kupipi = findTrust(player, xi.magic.spell.KUPIPI)

        assert(kupipi, 'Kupipi was not summoned')
        assert(kupipi:getMobMod(xi.mobMod.TRUST_DISTANCE) == -3, 'Kupipi did not receive the flank movement type')
        assert(kupipi:getLocalVar('StPosSide') == 2, 'Kupipi did not receive the custom side')
        assert(kupipi:getLocalVar('StPosRange') == 0, 'Kupipi did not preserve far range')
        assert(kupipi:getLocalVar('StPosBuffer') == 3, 'Kupipi did not receive the custom healing buffer')
        assert(kupipi:getLocalVar('StPosSpread') == 2, 'Kupipi did not receive the custom spread rule')
        assert(kupipi:getLocalVar('StPosBlocked') == 1, 'Kupipi did not receive the custom blocked rule')
    end)

    it('positions Kupipi on the selected side, cures a party member, follows a turn, and stops', function()
        local player, target = combatFixture()
        sendCommand(player, '!trust 2 position set trigger engaged leash 15 place flank side left range far buffer 1 spread tank blocked hold')
        player:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)
        local kupipi = findTrust(player, xi.magic.spell.KUPIPI)
        assert(kupipi, 'Kupipi was not summoned')
        local start
        for direction = 0, 7 do
            local candidate = GetFurthestValidPosition(player, 8, direction * math.pi / 4)
            if candidate and player:canSee(target, false) then
                start = candidate
                break
            end
        end

        assert(start, 'precondition: a navigable starting position for Kupipi was available')
        kupipi:setPos(start.x, start.y, start.z, 0)
        assert(horizontalDistance(kupipi, player) > 4, 'precondition: Kupipi started away from the player')

        target:addEnmity(player, 10000, 10000)
        assert(player:orderTrust(kupipi, 'attack', target), 'the owner could not order Kupipi onto the test target')
        local settledOnLeft = false
        for _ = 1, 70 do
            tickWorld(1)
            local current = kupipi:getPos()
            local traveled = math.sqrt((current.x - start.x) ^ 2 + (current.z - start.z) ^ 2)
            if
                kupipi:isEngaged() and traveled > 3 and not kupipi:isFollowingPath() and horizontalDistance(kupipi, player) <= 14 and
                kupipi:isToEntitysLeft(target, 64)
            then
                settledOnLeft = true
                break
            end
        end

        local currentTarget = kupipi:getTarget()
        local currentTargetName = currentTarget and currentTarget:getName() or 'none'
        local details = string.format(
            'player=%s target=%s Kupipi=%s target-of-Kupipi=%s engaged=%s mobMod=%d leash=%d HPP=%d',
            positionText(player), positionText(target), positionText(kupipi), currentTargetName,
            tostring(kupipi:isEngaged()), kupipi:getMobMod(xi.mobMod.TRUST_DISTANCE), kupipi:getLocalVar('StPosLeash'), kupipi:getHPP())
        assert(settledOnLeft, string.format('Kupipi did not travel and settle on the selected left flank: %s', details))
        assert(kupipi:getMobMod(xi.mobMod.TRUST_DISTANCE) == -3, 'Kupipi did not use the native flank movement type')

        local lowHP = math.max(1, math.floor(player:getMaxHP() * 0.1))
        player:setHP(lowHP)
        local cureSpells =
        {
            [xi.magic.spell.CURE] = true,
            [xi.magic.spell.CURE_II] = true,
            [xi.magic.spell.CURE_III] = true,
            [xi.magic.spell.CURE_IV] = true,
            [xi.magic.spell.CURE_V] = true,
            [xi.magic.spell.CURE_VI] = true,
        }
        local usedCure = false
        kupipi:addListener('MAGIC_USE', 'SMART_TRUST_POSITION_CURE', function(_, healed, spell)
            if
                healed and healed:getID() == player:getID() and
                cureSpells[spell:getID()]
            then
                usedCure = true
            end
        end)

        for _ = 1, 20 do
            tickWorld(1)
            if usedCure and player:getHP() > lowHP then
                break
            end
        end

        kupipi:removeListener('SMART_TRUST_POSITION_CURE')
        assert(usedCure, string.format('Expected Cure: %s, owner HP %d, Kupipi MP %d, distance %.2f, player=%s, Kupipi=%s',
            details, player:getHPP(), kupipi:getMP(), horizontalDistance(kupipi, player), positionText(player), positionText(kupipi)))
        assert(player:getHP() > lowHP, 'the Cure did not restore the party member HP')

        local beforeTurn = kupipi:getPos()
        target:lookAt(kupipi:getPos())
        local turned = target:getRotPos()
        assert(not kupipi:isBeside(target, 64), 'the stationary test enemy must turn to face Kupipi')
        local reoriented = false
        for _ = 1, 60 do
            target:setRotation(turned)
            tickWorld(1)
            local current = kupipi:getPos()
            local moved = math.sqrt((current.x - beforeTurn.x) ^ 2 + (current.z - beforeTurn.z) ^ 2) > 3
            if moved and kupipi:isBeside(target, 64) then
                reoriented = true
                break
            end
        end

        assert(reoriented, string.format('Kupipi did not move to a flank after the target faced her: player=%s target=%s Kupipi=%s rotation=%d owner HP=%d, target-of-enemy=%s, Kupipi engaged=%s',
            positionText(player), positionText(target), positionText(kupipi), target:getRotPos(), player:getHPP(),
            target:getTarget() and target:getTarget():getName() or 'none', tostring(kupipi:isEngaged())))

        -- Lift the enemy into clear air. Its flank endpoints project too far
        -- onto the mesh, but the owner and Trust can still see and target it.
        for _ = 1, 12 do
            tickWorld(1)
            if not kupipi:isFollowingPath() then
                break
            end
        end

        local heldPosition = kupipi:getPos()
        local original = target:getPos()
        target:setPos(original.x, original.y - 9, original.z, original.rot)
        target:lookAt(kupipi:getPos())
        assert(player:canSee(target) and kupipi:canSee(target), 'elevated target must remain visible')
        tickWorld(12)
        local finalPosition = kupipi:getPos()
        target:setPos(original)
        local heldMovement = math.sqrt((finalPosition.x - heldPosition.x) ^ 2 + (finalPosition.z - heldPosition.z) ^ 2)
        assert(kupipi:isEngaged() and heldMovement < 1, string.format('blocked hold moved %.2f yalms, engaged=%s', heldMovement, tostring(kupipi:isEngaged())))

        sendCommand(player, '!trust stop')
        tickWorld(1)
        assert(not kupipi:isEngaged() and not kupipi:getTarget(), 'the stop command did not end Kupipi combat')
    end)

    it('holds at the exact configured leash distance and repositions beyond it', function()
        local player, target, center = combatFixture()
        sendCommand(player, '!trust 2 position set trigger leash leash 15 place ring range 9')

        player:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)
        local kupipi = findTrust(player, xi.magic.spell.KUPIPI)
        assert(kupipi, 'Kupipi was not summoned')
        kupipi:setPos(center.x + 15, center.y, center.z, 0)
        local exactStart = kupipi:getPos()
        assert(horizontalDistance(kupipi, player) == 15, string.format('boundary precondition was not exactly 15: player=%s target=%s Kupipi=%s distance=%.4f',
            positionText(player), positionText(target), positionText(kupipi), horizontalDistance(kupipi, player)))
        target:addEnmity(player, 10000, 10000)
        assert(player:orderTrust(kupipi, 'attack', target), 'the owner could not order Kupipi onto the test target')

        tickWorld(4)
        assert(horizontalDistance(kupipi, player) == 15, string.format('Kupipi moved at the 15-yalm boundary: player=%s target=%s Kupipi=%s',
            positionText(player), positionText(target), positionText(kupipi)))
        local afterExact = kupipi:getPos()
        assert(afterExact.x == exactStart.x and afterExact.z == exactStart.z, string.format('Kupipi repositioned while both leash distances equaled 15: player=%s target=%s Kupipi=%s',
            positionText(player), positionText(target), positionText(kupipi)))

        kupipi:setPos(center.x + 15.1, center.y, center.z, 0)
        local outside = kupipi:getPos()
        tickWorld(6)
        local afterOutside = kupipi:getPos()
        assert(afterOutside.x ~= outside.x or afterOutside.z ~= outside.z, string.format('Kupipi did not reposition after leaving the 15-yalm leash: player=%s target=%s Kupipi=%s engaged=%s mobMod=%d leash=%d HPP=%d',
            positionText(player), positionText(target), positionText(kupipi), tostring(kupipi:isEngaged()), kupipi:getMobMod(xi.mobMod.TRUST_DISTANCE), kupipi:getLocalVar('StPosLeash'), kupipi:getHPP()))
    end)
end)
