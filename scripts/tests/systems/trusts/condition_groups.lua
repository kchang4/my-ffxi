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
    mob:disengage()
    mob:resetEnmity(player)
    player:disengage()
    player:resetEnmity(mob)
    return mob
end

local function assertBookGroup(player, slot, expectedTuple, expectedMode, expectedPredicates)
    local row = readBook(player, slot)
    assert(row.custom == expectedTuple, string.format('slot %d custom tuple expected %s, got %s', slot, expectedTuple, row.custom))
    assert(row.groupMode == expectedMode, string.format('slot %d group mode expected %s, got %s', slot, expectedMode, row.groupMode))
    assert(row.predicates == expectedPredicates, string.format('slot %d group predicates expected %s, got %s', slot, expectedPredicates, row.predicates))
end

local function usesSlowAgainst(player, kupipi, target, listener, seconds, skipOrder)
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

    if not skipOrder then
        if not player:orderTrust(kupipi, 'attack', target) then
            error('owner could not order Kupipi onto the test target')
        end
    end

    tickWorld(seconds)
    kupipi:removeListener(listener)
    return usedSlow
end

local function addMobStatus(mob, effect)
    mob:addStatusEffect(effect, { power = 1, duration = 600, origin = mob })
end

local function assertPredicates(actual, expected, context)
    assert(#actual == #expected, string.format('%s expected %d predicates, got %d', context, #expected, #actual))
    for index, predicate in ipairs(expected) do
        assert(actual[index][1] == predicate[1], string.format('%s predicate %d condition mismatch', context, index))
        assert(actual[index][2] == predicate[2], string.format('%s predicate %d value mismatch', context, index))
    end
end

local function captureChivalryRow(valaineral)
    local captured
    local addGambit = function(slot, target, conditions, action, delay)
        if slot == 4 then
            captured = { target = target, conditions = conditions, action = action, delay = delay }
        end
    end

    local registerRow = require('scripts/globals/smart_trust_abilities').forTrust(valaineral, 'valaineral', addGambit)
    registerRow(4, ai.t.SELF, { { ai.c.MPP_LT, 50 }, { ai.c.TP_GTE, 1000 } })
    return captured
end

describe('Grouped Smart Trust conditions', function()
    ---@type CClientEntityPair
    local owner

    before_each(function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 1)
        owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
    end)

    it('round-trips native stock and mixed condition layouts', function()
        local groups = require('scripts/globals/smart_trust_conditions')
        local kupipiTemplate = require('scripts/globals/kupipi_gambits').template(1)
        local kupipiMode, kupipiPredicates = groups.fromNative(kupipiTemplate[2])
        assert(kupipiMode == 'all', 'Kupipi stock predicate did not decode as ALL')
        assertPredicates(kupipiPredicates, { { ai.c.HPP_LT, 25 } }, 'Kupipi stock predicate')

        local valaineralTemplate = require('scripts/globals/valaineral_gambits').template(4)
        local valaineralMode, valaineralPredicates = groups.fromNative(valaineralTemplate[2])
        assert(valaineralMode == 'all', 'Valaineral stock Chivalry predicate did not decode as ALL')
        assertPredicates(valaineralPredicates, { { ai.c.MPP_LT, 50 }, { ai.c.TP_GTE, 1000 } }, 'Valaineral stock Chivalry')

        local mixedPredicates =
        {
            { ai.c.MPP_LT, 50 },
            { ai.c.TP_GTE, 1000 },
            { ai.c.HPP_LT, 75 },
            { ai.c.HPP_GTE, 20 },
        }
        local mixedModes = { '1+2', '2+2' }
        for _, mode in ipairs(mixedModes) do
            local count = mode == '1+2' and 3 or 4
            local nativePredicates = {}
            for index = 1, count do
                table.insert(nativePredicates, mixedPredicates[index])
            end

            local native = groups.native(mode, nativePredicates)
            local decodedMode, decodedPredicates = groups.fromNative(native)
            assert(decodedMode == mode, string.format('native %s group decoded as %s', mode, decodedMode))
            assertPredicates(decodedPredicates, nativePredicates, string.format('native %s group', mode))
        end

        local lines = sendCommand(owner, '!trust 1 template 4')
        assert(findLine(lines, 'TRUSTTPL|1|4|50|0|3,50&6,1000|'), 'Valaineral stock template did not decode its native AND predicates')
        lines = sendCommand(owner, '!trust 2 template 4')
        assert(findLine(lines, 'TRUSTTPL|2|4|1|1|1,75|'), 'Kupipi stock template did not decode its native predicate')
    end)

    it('saves Kupipi groups atomically and moves their stale-write token with the rule', function()
        sendCommand(owner, '!trust 2 mode 1 custom')

        local firstTuple = string.format('%d,%d,60,2,0', ai.t.PARTY, ai.c.HPP_LT)
        local first = string.format('!trust 2 add 19 %d %d 60 2 0 1+2 %d 45 %d 1000',
            ai.t.PARTY, ai.c.HPP_LT, ai.c.MPP_LT, ai.c.TP_GTE)
        local lines = sendCommand(owner, first)
        assert(not findLine(lines, 'TRUSTERR|'), 'mixed Kupipi group was rejected')
        assertBookGroup(owner, 19, firstTuple, '1+2', string.format('%d,45;%d,1000', ai.c.MPP_LT, ai.c.TP_GTE))

        local maxTuple = string.format('%d,%d,50,2,0', ai.t.PARTY, ai.c.HPP_LT)
        lines = sendCommand(owner, string.format('!trust 2 add 21 %d %d 50 2 0 all 2 0 3 100 4 0 5 3000 6 0 7 255 8 1',
            ai.t.PARTY, ai.c.HPP_LT))
        assert(not findLine(lines, 'TRUSTERR|'), 'eight-predicate Kupipi rule was rejected')
        assertBookGroup(owner, 21, maxTuple, 'all', '2,0;3,100;4,0;5,3000;6,0;7,255;8,1')

        local invalidSuffixes =
        {
            'and 3 45',
            'any 3',
            'any 3 45 6',
            '1+2 3 45',
            '2+2 3 45 6 1000',
            'any 999 1',
            'all 3 101',
            'any 1 10 2 20 3 30 4 40 5 50 6 60 7 70 8 80',
        }
        for index, suffix in ipairs(invalidSuffixes) do
            lines = sendCommand(owner, string.format('!trust 2 set 19 %d %d 60 2 0 %s', ai.t.PARTY, ai.c.HPP_LT, suffix))
            assert(findLine(lines, 'TRUSTERR|book|'), string.format('invalid group suffix %d was accepted', index))
            assertBookGroup(owner, 19, firstTuple, '1+2', string.format('%d,45;%d,1000', ai.c.MPP_LT, ai.c.TP_GTE))
        end

        local secondTuple = string.format('%d,%d,55,2,0', ai.t.PARTY, ai.c.HPP_LT)
        lines = sendCommand(owner, string.format('!trust 2 add 20 %d %d 55 2 0 2+2 %d 30 %d 20 %d 1500',
            ai.t.PARTY, ai.c.HPP_LT, ai.c.HPP_GTE, ai.c.MPP_LT, ai.c.TP_GTE))
        assert(not findLine(lines, 'TRUSTERR|'), 'valid adjacent rule was rejected')

        local groupedSource = string.format('%s:1+2:%d,45;%d,1000', firstTuple, ai.c.MPP_LT, ai.c.TP_GTE)
        lines = sendCommand(owner, string.format('!trust 2 move 19 20 %s', firstTuple))
        assert(findLine(lines, 'TRUSTERR|book|'), 'move accepted a stale tuple-only token for a grouped rule')
        assertBookGroup(owner, 19, firstTuple, '1+2', string.format('%d,45;%d,1000', ai.c.MPP_LT, ai.c.TP_GTE))
        assertBookGroup(owner, 20, secondTuple, '2+2', string.format('%d,30;%d,20;%d,1500', ai.c.HPP_GTE, ai.c.MPP_LT, ai.c.TP_GTE))

        lines = sendCommand(owner, string.format('!trust 2 move 19 20 %s', groupedSource))
        assert(not findLine(lines, 'TRUSTERR|'), 'move rejected the current grouped source token')
        assertBookGroup(owner, 19, secondTuple, '2+2', string.format('%d,30;%d,20;%d,1500', ai.c.HPP_GTE, ai.c.MPP_LT, ai.c.TP_GTE))
        assertBookGroup(owner, 20, firstTuple, '1+2', string.format('%d,45;%d,1000', ai.c.MPP_LT, ai.c.TP_GTE))

        local changedTuple = string.format('%d,%d,60,2,0', ai.t.PARTY, ai.c.HPP_LT)
        lines = sendCommand(owner, string.format('!trust 2 set 20 %d %d 60 2 0 any %d 30', ai.t.PARTY, ai.c.HPP_LT, ai.c.MPP_LT))
        assert(not findLine(lines, 'TRUSTERR|'), 'valid grouped update was rejected')
        lines = sendCommand(owner, string.format('!trust 2 move 20 19 %s', groupedSource))
        assert(findLine(lines, 'TRUSTERR|book|'), 'move accepted a stale grouped source token')
        assertBookGroup(owner, 20, changedTuple, 'any', string.format('%d,30', ai.c.MPP_LT))

        lines = sendCommand(owner, '!trust 2 set 21 1 1 50 2 0 any 1 10 2 20 3 30 4 40 5 50 6 60 7 70 8 80')
        assert(findLine(lines, 'TRUSTERR|book|'), 'nine-predicate Kupipi rule was accepted')
        assertBookGroup(owner, 21, maxTuple, 'all', '2,0;3,100;4,0;5,3000;6,0;7,255;8,1')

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

    it('uses ALL against one live Kupipi enemy candidate', function()
        local mob = makeTestTarget(owner)
        sendCommand(owner, '!trust 2 mode 1 custom')

        local grouped = string.format('!trust 2 add 19 %d %d %d 14 0 all %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS, ai.c.NOT_STATUS, xi.effect.SLOW)
        local lines = sendCommand(owner, grouped)
        assert(not findLine(lines, 'TRUSTERR|'), 'valid ALL combat rule was rejected')
        local kupipi = spawnKupipi(owner)
        assert(not usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_ALL', 20), 'ALL cast Slow when only the second predicate matched')
    end)

    it('keeps the legacy ANY rule false when both predicates are false', function()
        local mob = makeTestTarget(owner)
        sendCommand(owner, '!trust 2 mode 1 custom')

        local grouped = string.format('!trust 2 add 19 %d %d %d 14 0 any %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS, ai.c.STATUS, xi.effect.SILENCE)
        local lines = sendCommand(owner, grouped)
        assert(not findLine(lines, 'TRUSTERR|'), 'valid ANY combat rule was rejected')
        local kupipi = spawnKupipi(owner)
        assert(not usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_ANY_FALSE', 20), 'ANY cast Slow when neither predicate matched')
    end)

    it('allows the second legacy ANY predicate to make a live Kupipi rule true', function()
        local mob = makeTestTarget(owner)
        sendCommand(owner, '!trust 2 mode 1 custom')

        local grouped = string.format('!trust 2 add 19 %d %d %d 14 0 any %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS, ai.c.NOT_STATUS, xi.effect.SLOW)
        local lines = sendCommand(owner, grouped)
        assert(not findLine(lines, 'TRUSTERR|'), 'valid ANY combat rule was rejected')
        local kupipi = spawnKupipi(owner)
        assert(usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_ANY_SECOND', 30), 'ANY did not cast Slow when only its second predicate matched')
    end)

    it('evaluates mixed Kupipi groups against the same enemy candidate', function()
        local mob = makeTestTarget(owner)
        sendCommand(owner, '!trust 2 mode 1 custom')

        local mixed = string.format('!trust 2 add 19 %d %d %d 14 0 1+2 %d %d %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS,
            ai.c.STATUS, xi.effect.SILENCE, ai.c.STATUS, xi.effect.BLINDNESS)
        local lines = sendCommand(owner, mixed)
        assert(not findLine(lines, 'TRUSTERR|'), 'valid 1+2 combat group was rejected')
        addMobStatus(mob, xi.effect.SILENCE)
        local kupipi = spawnKupipi(owner)
        assert(not usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_1_2_FALSE', 20),
            '1+2 flattened to ANY when its required first predicate was false')

        mob:delStatusEffect(xi.effect.SILENCE)
        addMobStatus(mob, xi.effect.PARALYSIS)
        addMobStatus(mob, xi.effect.BLINDNESS)
        assert(usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_1_2_TRUE', 30, true),
            '1+2 did not allow its final OR alternative when the required predicate was true')
    end)

    it('requires both OR groups in a mixed 2+2 Kupipi rule', function()
        local mob = makeTestTarget(owner)
        sendCommand(owner, '!trust 2 mode 1 custom')

        local mixed = string.format('!trust 2 add 19 %d %d %d 14 0 2+2 %d %d %d %d %d %d',
            ai.t.TARGET, ai.c.STATUS, xi.effect.PARALYSIS,
            ai.c.STATUS, xi.effect.SILENCE, ai.c.STATUS, xi.effect.BLINDNESS, ai.c.STATUS, xi.effect.DISEASE)
        local lines = sendCommand(owner, mixed)
        assert(not findLine(lines, 'TRUSTERR|'), 'valid 2+2 combat group was rejected')
        addMobStatus(mob, xi.effect.SILENCE)
        local kupipi = spawnKupipi(owner)
        assert(not usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_2_2_FALSE', 20),
            '2+2 ignored its second required OR group')

        addMobStatus(mob, xi.effect.DISEASE)
        assert(usesSlowAgainst(owner, kupipi, mob, 'GROUPED_RULE_2_2_TRUE', 30, true),
            '2+2 did not accept the second alternative in each OR group')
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

        local onePlusTwo = '1+2 3 25 6 1500 1 90'
        lines = sendCommand(owner, string.format('!trust 1 ability 4 3 %s', onePlusTwo))
        local expectedOnePlusTwo = 'KJACOND|1|4|1+2|3,25;6,1500;1,90|all|3,50;6,1000|Self'
        assert(not findLine(lines, 'TRUSTERR|'), 'Valaineral 1+2 group was rejected')
        assert(findLine(lines, expectedOnePlusTwo), 'KJACOND did not report Valaineral 1+2 predicates')

        local twoPlusTwo = '2+2 3 25 6 1500 1 90 2 10'
        lines = sendCommand(owner, string.format('!trust 1 ability 4 3 %s', twoPlusTwo))
        local expectedTwoPlusTwo = 'KJACOND|1|4|2+2|3,25;6,1500;1,90;2,10|all|3,50;6,1000|Self'
        assert(not findLine(lines, 'TRUSTERR|'), 'Valaineral 2+2 group was rejected')
        assert(findLine(lines, expectedTwoPlusTwo), 'KJACOND did not report both required OR groups')

        local eightPredicates = 'all 1 90 2 10 3 40 4 30 5 2500 6 500 7 200 8 1'
        lines = sendCommand(owner, string.format('!trust 1 ability 4 3 %s', eightPredicates))
        local expectedEight = 'KJACOND|1|4|all|1,90;2,10;3,40;4,30;5,2500;6,500;7,200;8,1|all|3,50;6,1000|Self'
        assert(not findLine(lines, 'TRUSTERR|'), 'eight-predicate Valaineral group was rejected')
        assert(findLine(lines, expectedEight), 'KJACOND did not report all eight predicates')

        local invalidGroups =
        {
            '1+2 3 25 6 1500',
            '2+2 3 25 6 1500 1 90',
            'all 1 90 2 10 3 40 4 30 5 2500 6 500 7 200 8 1 1 80',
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
            assert(findLine(lines, expectedEight), string.format('invalid Valaineral group %d changed the saved conditions', index))
        end

        lines = sendCommand(owner, string.format('!trust 1 ability 4 0 %s', anyGroup))
        assert(findLine(lines, expectedAny), 'the two-condition ANY command could not be restored after validation checks')

        sendCommand(owner, '!trust 1 stock')
        local valaineral = spawnValaineral(owner)
        local stockCapture = captureChivalryRow(valaineral)
        assert(stockCapture and stockCapture.target == ai.t.SELF, 'stock Valaineral did not register Chivalry against itself')
        assert(#stockCapture.conditions == 2, 'stock Chivalry did not retain its two-condition AND list')
        assert(stockCapture.conditions[1][1] == ai.c.MPP_LT and stockCapture.conditions[1][2] == 50, 'stock Chivalry lost the MP condition')
        assert(stockCapture.conditions[2][1] == ai.c.TP_GTE and stockCapture.conditions[2][2] == 1000, 'stock Chivalry lost the TP condition')
        assert(stockCapture.action[1] == ai.r.JA and stockCapture.action[2] == ai.s.SPECIFIC and stockCapture.action[3] == xi.ja.CHIVALRY,
            'stock Chivalry row did not register its native ability')

        sendCommand(owner, '!trust 1 custom')
        local captured = captureChivalryRow(valaineral)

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
        for index = 1, 8 do
            assert(owner:getCharVar(string.format('SmartTrustCond_valaineral_4P%d', index)) == 0, 'stock restore retained a grouped predicate')
        end
    end)
end)
