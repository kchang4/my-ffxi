local helpers = require('scripts.tests.systems.trusts.helpers')
local sendCommand = helpers.sendCommand
local findLine = helpers.findLine

local function splitFields(line)
    local fields = {}
    for field in line:gmatch('[^|]+') do
        table.insert(fields, field)
    end

    return fields
end

local function readBook(player, slot)
    local lines = sendCommand(player, string.format('!trust 2 row %d', slot))
    local line = findLine(lines, string.format('KUPBOOK|%d|', slot))
    assert(line, string.format('KUPBOOK row for slot %d was missing', slot))

    local fields = splitFields(line)
    assert(#fields == 6 or #fields == 8, string.format('KUPBOOK row had %d fields: %s', #fields, line))

    return
    {
        mode = fields[3],
        stock = fields[4],
        active = fields[5],
        custom = fields[6],
        groupMode = fields[7],
        predicates = fields[8],
    }
end

local function findTrust(player, trustId)
    for _, member in ipairs(player:getPartyWithTrusts()) do
        if member:isTrust() and member:getTrustID() == trustId then
            return member
        end
    end

    return nil
end

local function spawnKupipi(player)
    player:spawnTrust(xi.magic.spell.KUPIPI)
    xi.test.world:skipTime(1)
    local kupipi = findTrust(player, xi.magic.spell.KUPIPI)
    assert(kupipi, 'precondition: Kupipi was summoned')
    return kupipi
end

local function spawnValaineral(player)
    player:spawnTrust(xi.magic.spell.VALAINERAL)
    xi.test.world:skipTime(1)
    local valaineral = findTrust(player, xi.magic.spell.VALAINERAL)
    assert(valaineral, 'precondition: Valaineral was summoned')
    return valaineral
end

local function releaseKupipi(player, kupipi)
    player.actions:trigger(kupipi)
    xi.test.world:skipTime(3)
    assert(not findTrust(player, xi.magic.spell.KUPIPI), 'Kupipi did not despawn')
end

local function tickWorld(seconds)
    for _ = 1, seconds do
        xi.test.world:skipTime(1)
        xi.test.world:tick()
    end
end

local function makeTestTarget(player)
    local mob = player.entities:moveTo('Wild_Rabbit')
    mob:respawn()
    mob:setMobMod(xi.mobMod.NO_MOVE, 1)
    mob:setUnkillable(true)
    mob:setPos(player:getPos())
    return mob
end

local function assertBookGroup(player, slot, expectedTuple, expectedMode, expectedPredicates)
    local row = readBook(player, slot)
    assert(row.custom == expectedTuple, string.format('slot %d custom tuple expected %s, got %s', slot, expectedTuple, row.custom))
    assert(row.groupMode == expectedMode, string.format('slot %d group mode expected %s, got %s', slot, expectedMode, row.groupMode))
    assert(row.predicates == expectedPredicates, string.format('slot %d group predicates expected %s, got %s', slot, expectedPredicates, row.predicates))
end

local function usesSlowAgainst(player, kupipi, target, listener, seconds)
    local usedSlow = false
    kupipi:addListener('MAGIC_USE', listener, function(_, spellTarget, spell)
        if
            spellTarget and
            spellTarget:getID() == target:getID() and
            spell:getID() == xi.magic.spell.SLOW
        then
            usedSlow = true
        end
    end)

    assert(player:orderTrust(kupipi, 'attack', target), 'owner could not order Kupipi onto the test target')
    tickWorld(seconds)
    kupipi:removeListener(listener)
    return usedSlow
end

describe('Grouped Smart Trust conditions', function()
    ---@type CClientEntityPair
    local owner

    before_each(function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 1)
        owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
    end)

    it('saves Kupipi groups atomically and moves their stale-write token with the rule', function()
        sendCommand(owner, '!trust 2 mode 1 custom')

        local firstTuple = string.format('%d,%d,60,2,0', ai.t.PARTY, ai.c.HPP_LT)
        local first = string.format('!trust 2 add 19 %d %d 60 2 0 any %d 45 %d 1000 %d 99',
            ai.t.PARTY, ai.c.HPP_LT, ai.c.MPP_LT, ai.c.TP_GTE, ai.c.LVL_LT)
        local lines = sendCommand(owner, first)
        assert(not findLine(lines, 'TRUSTERR|'), 'four-predicate Kupipi group was rejected')
        assertBookGroup(owner, 19, firstTuple, 'any', string.format('%d,45;%d,1000;%d,99', ai.c.MPP_LT, ai.c.TP_GTE, ai.c.LVL_LT))

        local invalidSuffixes =
        {
            'and 3 45',
            'any 3',
            'any 3 45 6',
            'any 3 45 6 1000 7 99 8 1',
            'any 999 1',
            'all 3 101',
        }
        for index, suffix in ipairs(invalidSuffixes) do
            lines = sendCommand(owner, string.format('!trust 2 set 19 %d %d 60 2 0 %s', ai.t.PARTY, ai.c.HPP_LT, suffix))
            assert(findLine(lines, 'TRUSTERR|book|'), string.format('invalid group suffix %d was accepted', index))
            assertBookGroup(owner, 19, firstTuple, 'any', string.format('%d,45;%d,1000;%d,99', ai.c.MPP_LT, ai.c.TP_GTE, ai.c.LVL_LT))
        end

        local secondTuple = string.format('%d,%d,55,2,0', ai.t.PARTY, ai.c.HPP_LT)
        lines = sendCommand(owner, string.format('!trust 2 add 20 %d %d 55 2 0 all %d 20', ai.t.PARTY, ai.c.HPP_LT, ai.c.MPP_LT))
        assert(not findLine(lines, 'TRUSTERR|'), 'valid adjacent rule was rejected')

        local groupedSource = string.format('%s:any:%d,45;%d,1000;%d,99', firstTuple, ai.c.MPP_LT, ai.c.TP_GTE, ai.c.LVL_LT)
        lines = sendCommand(owner, string.format('!trust 2 move 19 20 %s', firstTuple))
        assert(findLine(lines, 'TRUSTERR|book|'), 'move accepted a stale tuple-only token for a grouped rule')
        assertBookGroup(owner, 19, firstTuple, 'any', string.format('%d,45;%d,1000;%d,99', ai.c.MPP_LT, ai.c.TP_GTE, ai.c.LVL_LT))
        assertBookGroup(owner, 20, secondTuple, 'all', string.format('%d,20', ai.c.MPP_LT))

        lines = sendCommand(owner, string.format('!trust 2 move 19 20 %s', groupedSource))
        assert(not findLine(lines, 'TRUSTERR|'), 'move rejected the current grouped source token')
        assertBookGroup(owner, 19, secondTuple, 'all', string.format('%d,20', ai.c.MPP_LT))
        assertBookGroup(owner, 20, firstTuple, 'any', string.format('%d,45;%d,1000;%d,99', ai.c.MPP_LT, ai.c.TP_GTE, ai.c.LVL_LT))

        local changedTuple = string.format('%d,%d,60,2,0', ai.t.PARTY, ai.c.HPP_LT)
        lines = sendCommand(owner, string.format('!trust 2 set 20 %d %d 60 2 0 any %d 30', ai.t.PARTY, ai.c.HPP_LT, ai.c.MPP_LT))
        assert(not findLine(lines, 'TRUSTERR|'), 'valid grouped update was rejected')
        lines = sendCommand(owner, string.format('!trust 2 move 20 19 %s', groupedSource))
        assert(findLine(lines, 'TRUSTERR|book|'), 'move accepted a stale grouped source token')
        assertBookGroup(owner, 20, changedTuple, 'any', string.format('%d,30', ai.c.MPP_LT))

        lines = sendCommand(owner, '!trust 2 set 20 1 1 60 2 0')
        assert(not findLine(lines, 'TRUSTERR|'), 'legacy short set was rejected')
        local legacyRow = readBook(owner, 20)
        assert(legacyRow.custom == changedTuple and legacyRow.groupMode == nil, 'legacy short set retained or serialized a grouped suffix')

        lines = sendCommand(owner, '!trust 2 set 1 1 1 60 2 0 any 3 30')
        assert(not findLine(lines, 'TRUSTERR|'), 'grouped stock-slot rule was rejected')
        lines = sendCommand(owner, '!trust 2 restore 1')
        assert(not findLine(lines, 'TRUSTERR|'), 'restoring a stock slot failed')
        local restored = readBook(owner, 1)
        assert(restored.groupMode == nil and restored.custom == restored.stock, 'stock restore did not clear the grouped custom predicates')
    end)

    it('uses ALL and ANY against the same live Kupipi enemy candidate', function()
        local mob = makeTestTarget(owner)
        sendCommand(owner, '!trust 2 mode 1 custom')

        local grouped = string.format('!trust 2 add 19 %d %d %d 14 0 all %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS, ai.c.NOT_STATUS, xi.effect.SLOW)
        local lines = sendCommand(owner, grouped)
        assert(not findLine(lines, 'TRUSTERR|'), 'valid ALL combat rule was rejected')
        local kupipi = spawnKupipi(owner)
        assert(not usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_ALL', 20), 'ALL cast Slow when only the second predicate matched')

        lines = sendCommand(owner, string.format('!trust 2 set 19 %d %d %d 14 0 any %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS, ai.c.STATUS, xi.effect.SILENCE))
        assert(not findLine(lines, 'TRUSTERR|'), 'valid ANY combat rule was rejected')
        releaseKupipi(owner, kupipi)
        kupipi = spawnKupipi(owner)
        assert(not usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_ANY', 20), 'ANY cast Slow when neither predicate matched')

        lines = sendCommand(owner, string.format('!trust 2 set 19 %d %d %d 14 0 any %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS, ai.c.NOT_STATUS, xi.effect.SLOW))
        assert(not findLine(lines, 'TRUSTERR|'), 'valid ANY rule with a true second predicate was rejected')
        releaseKupipi(owner, kupipi)
        kupipi = spawnKupipi(owner)
        local usedSlow = usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_ANY_SECOND', 30)
        assert(usedSlow, 'ANY did not cast Slow when only its second predicate matched the enemy')
    end)

    it('reports Valaineral stock Chivalry conditions and preserves legacy ability commands', function()
        owner:setLevel(49)
        local locked = sendCommand(owner, '!trust 1 ability 4 0 any 3 50 6 1000')
        assert(findLine(locked, 'TRUSTERR|ability|'), 'option zero allowed a condition edit on a locked row')
        owner:setLevel(80)
        local lines = sendCommand(owner, '!trust 1 abilities 4')
        assert(findLine(lines, 'KJAPRED|1|4|3|0|100|MP below percent'), 'KJAPRED omitted the common MP condition choice')
        assert(findLine(lines, 'KJAPRED|1|4|6|0|3000|TP at least'), 'KJAPRED omitted the common TP condition choice')
        local stock = 'KJACOND|1|4|all|3,50;6,1000|all|3,50;6,1000|Self'
        assert(findLine(lines, stock), 'stock Chivalry did not retain its MPP-below-50 AND TP-at-least-1000 condition')

        lines = sendCommand(owner, '!trust 1 ability 4 3')
        assert(findLine(lines, 'KJA|1|4|80|3|3|Self MP below 50% and TP at least 1000'), 'legacy ability selection did not keep Chivalry')
        assert(findLine(lines, stock), 'legacy ability command changed the stock Chivalry conditions')

        local anyGroup = 'any 3 50 6 1000'
        lines = sendCommand(owner, string.format('!trust 1 ability 4 0 %s', anyGroup))
        local expectedAny = 'KJACOND|1|4|any|3,50;6,1000|all|3,50;6,1000|Self'
        assert(not findLine(lines, 'TRUSTERR|'), 'grouped stock Chivalry ability command was rejected')
        assert(findLine(lines, expectedAny), 'KJACOND did not report the requested ANY Chivalry conditions')

        lines = sendCommand(owner, '!trust 1 ability 4 3')
        assert(findLine(lines, expectedAny), 'legacy ability selection discarded the saved grouped conditions')
        lines = sendCommand(owner, '!trust 1 ability 4 0')
        assert(findLine(lines, expectedAny), 'legacy ability reset discarded the saved grouped conditions')

        local fourPredicates = 'all 3 25 6 1500 1 90 2 1'
        lines = sendCommand(owner, string.format('!trust 1 ability 4 3 %s', fourPredicates))
        local expectedCustom = 'KJACOND|1|4|all|3,25;6,1500;1,90;2,1|all|3,50;6,1000|Self'
        assert(not findLine(lines, 'TRUSTERR|'), 'four-condition Valaineral group was rejected')
        assert(findLine(lines, expectedCustom), 'KJACOND did not report the effective custom group and stock row')

        local invalidGroups =
        {
            'any 3 25 6 1500 1 90 2 1 3 20',
            'all 9 2',
            'any 3 101',
            'or 3 25',
            'any 3',
        }
        for index, suffix in ipairs(invalidGroups) do
            lines = sendCommand(owner, string.format('!trust 1 ability 4 3 %s', suffix))
            assert(findLine(lines, 'TRUSTERR|ability|'), string.format('invalid Valaineral group %d was accepted', index))
            assert(owner:getCharVar('SmartTrustAbility_valaineral_4') == 3, string.format('invalid Valaineral group %d changed the saved ability', index))
            lines = sendCommand(owner, '!trust 1 abilities 4')
            assert(findLine(lines, expectedCustom), string.format('invalid Valaineral group %d changed the saved conditions', index))
        end

        lines = sendCommand(owner, string.format('!trust 1 ability 4 0 %s', anyGroup))
        assert(findLine(lines, expectedAny), 'the two-condition ANY command could not be restored after validation checks')
        sendCommand(owner, '!trust 1 custom')
        local valaineral = spawnValaineral(owner)
        local captured
        local addGambit = function(slot, target, conditions, action, delay)
            if slot == 4 then
                captured = { target = target, conditions = conditions, action = action, delay = delay }
            end
        end

        local registerRow = require('scripts/globals/smart_trust_abilities').forTrust(valaineral, 'valaineral', addGambit)
        registerRow(4, ai.t.SELF, { { ai.c.MPP_LT, 50 }, { ai.c.TP_GTE, 1000 } })

        assert(captured and captured.target == ai.t.SELF, 'Valaineral did not register its grouped Chivalry row against itself')
        assert(captured.action[1] == ai.r.JA and captured.action[2] == ai.s.SPECIFIC and captured.action[3] == xi.ja.CHIVALRY,
            'Valaineral grouped stock row did not retain Chivalry as its action')
        assert(#captured.conditions == 1 and captured.conditions[1].logic == ai.logic.OR.value,
            'Valaineral did not wrap its grouped row in the native OR condition')
        local chivalryConditions = captured.conditions[1].conditions
        assert(#chivalryConditions == 2, 'Valaineral grouped Chivalry row did not retain both predicates')
        assert(chivalryConditions[1][1] == ai.c.MPP_LT and chivalryConditions[1][2] == 50, 'Valaineral OR omitted the MP condition')
        assert(chivalryConditions[2][1] == ai.c.TP_GTE and chivalryConditions[2][2] == 1000, 'Valaineral OR omitted the TP condition')

        lines = sendCommand(owner, '!trust 1 restore 4')
        assert(not findLine(lines, 'TRUSTERR|'), 'stock Chivalry restore failed')
        lines = sendCommand(owner, '!trust 1 abilities 4')
        assert(findLine(lines, stock), 'stock restore did not reset Chivalry conditions')
        assert(owner:getCharVar('SmartTrustAbility_valaineral_4') == 0, 'stock restore did not reset the ability choice')
        assert(owner:getCharVar('SmartTrustCond_valaineral_4Mode') == 0, 'stock restore did not clear the grouped condition mode')
        for index = 1, 4 do
            assert(owner:getCharVar(string.format('SmartTrustCond_valaineral_4P%d', index)) == 0, 'stock restore retained a grouped predicate')
        end
    end)
end)
