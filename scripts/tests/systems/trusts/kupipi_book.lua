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
    } KupipiBookCommandPacket;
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
    local packet = ffi.new('KupipiBookCommandPacket')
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

local function parseBook(lines, slot)
    local line = findLine(lines, string.format('KUPBOOK|%d|', slot))
    assert(line, string.format('KUPBOOK row for slot %d was missing: %s', slot, table.concat(lines, '\n')))

    local responseSlot, mode, stock, legacyEnabled, custom = line:match('^KUPBOOK|(%d+)|([^|]+)|([^|]+)|([01])|([^|]+)$')
    assert(responseSlot, string.format('malformed KUPBOOK row: %s', line))
    assert(tonumber(responseSlot) == slot, string.format('KUPBOOK returned slot %s for slot %d', responseSlot, slot))

    return
    {
        mode = mode,
        stock = stock,
        legacyEnabled = tonumber(legacyEnabled),
        custom = custom,
    }
end

local function parseTuple(value)
    if value == '-' then
        return nil
    end

    local target, condition, argument, action, delay = value:match('^(%d+),(%d+),(%d+),(%d+),(%d+)$')
    assert(target, string.format('malformed rule tuple: %s', value))

    return { tonumber(target), tonumber(condition), tonumber(argument), tonumber(action), tonumber(delay) }
end

local function assertTuple(actual, expected, context)
    assert(actual, string.format('%s was blank', context))
    for index, value in ipairs(expected) do
        assert(actual[index] == value, string.format('%s field %d expected %d, got %d', context, index, value, actual[index]))
    end
end

local function countKeys(values)
    local count = 0
    for _ in pairs(values) do
        count = count + 1
    end

    return count
end

local function findKupipi(player)
    for _, member in ipairs(player:getPartyWithTrusts()) do
        if member:isTrust() and member:getTrustID() == xi.magic.spell.KUPIPI then
            return member
        end
    end

    return nil
end

local function readBook(player, slot)
    return parseBook(sendCommand(player, string.format('!trust 2 row %d', slot)), slot)
end

local function setRule(player, slot, tuple)
    return sendCommand(player, string.format('!trust 2 set %d %d %d %d %d %d', slot, unpack(tuple)))
end

local function getCatalog(player, slot)
    local records = {}
    local seen = {}
    local page = 1
    local pageCount = 0
    local finalBook

    while true do
        pageCount = pageCount + 1
        assert(pageCount <= 100, 'catalog pagination did not terminate')
        local lines = sendCommand(player, string.format('!trust 2 open %d %d', slot, page))
        local rowCount = 0
        for _, line in ipairs(lines) do
            local kind, id, name, detail, extra = line:match('^KUPCAT|([^|]+)|(%d+)|([^|]*)|([^|]*)|([^|]*)$')
            if kind then
                rowCount = rowCount + 1
                local key = string.format('%s:%s', kind, id)
                assert(not seen[key], string.format('duplicate catalog row %s', key))
                seen[key] = true
                records[key] = { kind = kind, id = tonumber(id), name = name, detail = detail, extra = extra }
            end

            local bookLine = line:match('^KUPBOOK|')
            if bookLine then
                finalBook = line
            end
        end

        local nextLine = findLine(lines, 'KUPPAGE|')
        assert(nextLine, string.format('catalog page %d omitted KUPPAGE', page))
        local nextPage = tonumber(nextLine:match('^KUPPAGE|(%d+)$'))
        assert(nextPage ~= nil, string.format('malformed KUPPAGE row: %s', nextLine))
        assert(rowCount >= 1 and rowCount <= 6, string.format('page %d had %d rows', page, rowCount))

        if nextPage == 0 then
            assert(findLine(lines, 'KUPBOOK|'), 'last catalog page omitted KUPBOOK')
            break
        end

        assert(not findLine(lines, 'KUPBOOK|'), string.format('page %d sent KUPBOOK before the last page', page))
        assert(nextPage == page + 1, string.format('page %d pointed to page %d', page, nextPage))
        page = nextPage
    end

    return records, pageCount, finalBook
end

describe('Kupipi rule book', function()
    ---@type CClientEntityPair
    local owner
    ---@type CBaseEntity
    local kupipi

    before_each(function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 1)
        owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        owner:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)
        kupipi = findKupipi(owner)
        assert(kupipi, 'precondition: Kupipi was summoned')
    end)

    it('uses the published Trust index for every personal rule command', function()
        assert(findLine(sendCommand(owner, '!trust list'), 'TRUSTLIST|Valaineral,Kupipi'))
        sendCommand(owner, '!trust 2 mode 1 custom')
        local saved = sendCommand(owner, '!trust 2 add 1 1 1 60 2 0')
        assert(parseBook(saved, 1).custom == '1,1,60,2,0')
        for _, token in ipairs({ 'valaineral', 'kupipi', '910', '0', '3', '02', 'book' }) do
            assert(findLine(sendCommand(owner, '!trust ' .. token .. ' clear 1'), 'TRUSTERR|trust|'))
        end

        assert(findLine(sendCommand(owner, '!trust 1 clear 1'), 'TRUSTERR|book|'))
        assert(readBook(owner, 1).custom == '1,1,60,2,0')
    end)

    it('rebuilds both stock lists from indexed rows and preserves personal choices in stock mode', function()
        sendCommand(owner, '!trust 2 mode 1 custom')
        sendCommand(owner, '!trust 2 add 1 1 1 60 2 0')
        sendCommand(owner, '!trust 2 config off job late ranged')
        sendCommand(owner, '!trust 1 config off job early ranged')
        sendCommand(owner, '!trust 1 rule 1 off')
        sendCommand(owner, '!trust 1 ability 4 1')

        for index, name in ipairs({ 'valaineral', 'kupipi' }) do
            local count = index == 1 and 19 or 18
            local command = string.format('!trust %d ', index)
            local prefix = string.format('TRUSTCFG|%d|', index)
            assert(findLine(sendCommand(owner, command .. 'stock'), prefix .. 'on|melee|default|default|stock'))
            local templates = {}
            for slot = 1, count do
                local reply = findLine(sendCommand(owner, command .. 'template ' .. slot), string.format('TRUSTTPL|%d|%d|', index, slot))
                assert(reply, string.format('missing template %s %d', name, slot))
                local level, native = reply:match('^TRUSTTPL|%d+|%d+|(%d+)|(.+)$')
                templates[slot] = { level = tonumber(level), native = native }
            end

            assert(findLine(sendCommand(owner, command .. 'restore 0'), 'TRUSTERR|syntax|'))
            assert(findLine(sendCommand(owner, command .. 'template ' .. (count + 1)), 'TRUSTERR|syntax|'))
            for _, level in ipairs({ 1, 5, 29, 30, 49, 50, 61, 62, 69, 70, 74, 75, 99 }) do
                local expected = {}
                for _, row in ipairs(templates) do
                    if level >= row.level then
                        table.insert(expected, row.native)
                    end
                end

                local actual = {}
                local mob =
                {
                    getMainLvl = function()
                        return level
                    end,

                    getMaster = function()
                        return owner
                    end,

                    addGambit = function(_, target, predicate, action, delay)
                        local conditions = {}
                        for _, pair in ipairs(type(predicate[1]) == 'table' and predicate or { predicate }) do
                            table.insert(conditions, table.concat(pair, ','))
                        end

                        table.insert(actual, string.format('%d|%s|%s|%d', target, table.concat(conditions, '&'), table.concat(action, ','), delay or 0))
                    end,
                }
                require('scripts/globals/' .. name .. '_gambits').register(mob, xi.smartTrusts.getProfile(owner, name))
                assert(table.concat(expected, '/') == table.concat(actual, '/'), string.format('%s level %d replay differed', name, level))
            end

            assert(findLine(sendCommand(owner, command .. 'custom'), prefix .. 'off|job|'))
        end

        assert(readBook(owner, 1).custom == '1,1,60,2,0')
        assert(owner:getCharVar('SmartTrustAbility_valaineral_4') == 1)
        assert(owner:getCharVar('SmartTrustRules_valaineral') == 1)
        assert(findLine(sendCommand(owner, '!trust 1 restore 4'), 'TRUSTRULES|1|19|4,1,Chivalry'))
        assert(owner:getCharVar('SmartTrustAbility_valaineral_4') == 0)
        assert(owner:getCharVar('SmartTrustRules_valaineral') == 1)
        for slot = 1, 18 do
            sendCommand(owner, '!trust 2 restore ' .. slot)
        end

        assert(readBook(owner, 1).custom == '1,1,25,2,0')
        assert(readBook(owner, 4).custom == '1,1,75,2,0')
        assert(readBook(owner, 18).custom == readBook(owner, 18).stock)
    end)

    it('keeps all 18 stock rules semantically aligned with the legacy Kupipi behavior', function()
        local profile = xi.smartTrusts.getProfile(owner, 'kupipi')
        local threshold = xi.smartTrusts.getCureThreshold('kupipi', profile.cure)
        local expected =
        {
            { ai.t.PARTY, ai.c.HPP_LT, 25, 2, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.SLEEP_I, 1, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.SLEEP_II, 1, 0 },
            { ai.t.PARTY, ai.c.HPP_LT, threshold, 2, 0 },
            { ai.t.PARTY, ai.c.NOT_STATUS, xi.effect.PROTECT, 3, 0 },
            { ai.t.PARTY, ai.c.NOT_STATUS, xi.effect.SHELL, 4, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.POISON, 5, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.PARALYSIS, 6, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.BLINDNESS, 7, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.SILENCE, 8, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.PETRIFICATION, 9, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.DISEASE, 10, 0 },
            { ai.t.PARTY, ai.c.STATUS, xi.effect.CURSE_I, 11, 0 },
            { ai.t.SELF, ai.c.STATUS_FLAG, xi.effectFlag.ERASABLE, 12, 0 },
            { ai.t.PARTY, ai.c.STATUS_FLAG, xi.effectFlag.ERASABLE, 12, 0 },
            { ai.t.TARGET, ai.c.NOT_STATUS, xi.effect.PARALYSIS, 13, 60 },
            { ai.t.TARGET, ai.c.NOT_STATUS, xi.effect.SLOW, 14, 60 },
            { ai.t.TARGET, ai.c.NOT_STATUS, xi.effect.FLASH, 15, 60 },
        }

        assert(#expected == 18)
        for slot, tuple in ipairs(expected) do
            local row = readBook(owner, slot)
            assert(row.mode == 'default', string.format('slot %d did not start in default mode', slot))
            assert(row.legacyEnabled == 1, string.format('slot %d started disabled by the legacy mask', slot))
            assert(row.custom == '-', string.format('slot %d unexpectedly had a custom tuple', slot))
            assertTuple(parseTuple(row.stock), tuple, string.format('stock slot %d', slot))
        end
    end)

    it('streams every native target, condition, reaction, selector, and action through the catalog pages', function()
        local records, pageCount, finalBook = getCatalog(owner, 1)
        local enums =
        {
            T = ai.t,
            C = ai.c,
            R = ai.r,
            S = ai.s,
        }
        local disabled = { T = 0, C = 0, R = 0, S = 0 }
        for kind, values in pairs(enums) do
            assert(pageCount > 1, 'catalog unexpectedly fit in one page')
            for _, id in pairs(values) do
                local row = records[string.format('%s:%d', kind, id)]
                assert(row, string.format('catalog omitted native %s enum id %d', kind, id))
                assert(row.name ~= '', string.format('catalog gave %s enum id %d a blank English name', kind, id))
                if row.detail ~= '-' then
                    disabled[kind] = disabled[kind] + 1
                    assert(row.detail ~= '', string.format('disabled %s enum id %d omitted its reason', kind, id))
                end
            end
        end

        for kind, count in pairs(disabled) do
            assert(count > 0, string.format('catalog did not disclose any disabled %s rows', kind))
        end

        local actionCount = 0
        for key, row in pairs(records) do
            if row.kind == 'A' then
                actionCount = actionCount + 1
                local group, targetType = row.extra:match('^(%d+):(%a+)$')
                assert(group and tonumber(group) >= 1 and tonumber(group) <= 5, string.format('%s omitted its category', key))
                assert(targetType == 'ally' or targetType == 'enemy', string.format('%s omitted its target family', key))
            end
        end

        assert(actionCount >= 32, string.format('catalog exposed only %d action choices', actionCount))
        for action = 1, 32 do
            assert(records[string.format('A:%d', action)], string.format('catalog omitted baseline action %d', action))
        end

        local semantics =
        {
            { 'T', ai.t.SELF, 'Kupipi' },
            { 'T', ai.t.PARTY, 'Party member' },
            { 'C', ai.c.STATUS, 'Has status effect' },
            { 'C', ai.c.NOT_STATUS, 'Lacks status effect' },
            { 'R', ai.r.MA, 'Cast magic' },
            { 'S', ai.s.HIGHEST, 'Highest available spell' },
            { 'S', ai.s.SPECIFIC, 'Specific spell' },
            { 'A', 1, 'Cure I' },
            { 'A', 2, 'Highest available Cure' },
            { 'A', 3, 'Highest available Protectra' },
            { 'A', 4, 'Highest available Shellra' },
            { 'A', 12, 'Erase' },
            { 'A', 13, 'Highest available Paralyze' },
            { 'A', 14, 'Highest available Slow' },
            { 'A', 15, 'Flash' },
            { 'A', 16, 'Cure II' },
            { 'A', 17, 'Cure III' },
            { 'A', 18, 'Cure IV' },
            { 'A', 19, 'Cure V' },
            { 'A', 20, 'Cure VI' },
            { 'A', 21, 'Protectra I' },
            { 'A', 22, 'Protectra II' },
            { 'A', 23, 'Protectra III' },
            { 'A', 24, 'Protectra IV' },
            { 'A', 25, 'Protectra V' },
            { 'A', 26, 'Shellra I' },
            { 'A', 27, 'Shellra II' },
            { 'A', 28, 'Shellra III' },
            { 'A', 29, 'Shellra IV' },
            { 'A', 30, 'Shellra V' },
            { 'A', 31, 'Paralyze' },
            { 'A', 32, 'Slow' },
        }
        for _, semantic in ipairs(semantics) do
            local key = string.format('%s:%d', semantic[1], semantic[2])
            local row = records[key]
            assert(row, string.format('catalog omitted semantic row %s', key))
            local englishName = row.name:gsub(' %(Lv%. %d+%)$', '')
            assert(englishName == semantic[3], string.format('%s expected English meaning "%s", got "%s"', key, semantic[3], row.name))
        end

        assert(finalBook, 'final page did not include the requested book snapshot')
        assert(finalBook:match('^KUPBOOK|1|default|'), string.format('final page returned an unexpected book snapshot: %s', finalBook))
    end)

    it('exposes every spell assigned to Kupipi list 310 with its SQL level range', function()
        local levels = GetTrustSpellLevels(xi.magic.spell.KUPIPI)
        local expected =
        {
            { xi.magic.spell.CURE, 1 },
            { xi.magic.spell.CURE_II, 11 },
            { xi.magic.spell.CURE_III, 21 },
            { xi.magic.spell.CURE_IV, 41 },
            { xi.magic.spell.CURE_V, 61 },
            { xi.magic.spell.CURE_VI, 80 },
            { xi.magic.spell.POISONA, 6 },
            { xi.magic.spell.PARALYNA, 9 },
            { xi.magic.spell.BLINDNA, 14 },
            { xi.magic.spell.SILENA, 19 },
            { xi.magic.spell.STONA, 39 },
            { xi.magic.spell.VIRUNA, 34 },
            { xi.magic.spell.CURSNA, 29 },
            { xi.magic.spell.SLOW, 13 },
            { xi.magic.spell.PARALYZE, 6 },
            { xi.magic.spell.FLASH, 45 },
            { xi.magic.spell.PROTECTRA, 7 },
            { xi.magic.spell.PROTECTRA_II, 27 },
            { xi.magic.spell.PROTECTRA_III, 47 },
            { xi.magic.spell.PROTECTRA_IV, 63 },
            { xi.magic.spell.PROTECTRA_V, 75 },
            { xi.magic.spell.SHELLRA, 17 },
            { xi.magic.spell.SHELLRA_II, 37 },
            { xi.magic.spell.SHELLRA_III, 57 },
            { xi.magic.spell.SHELLRA_IV, 68 },
            { xi.magic.spell.SHELLRA_V, 75 },
            { xi.magic.spell.ERASE, 32 },
        }

        assert(type(levels) == 'table', 'GetTrustSpellLevels did not return a table')
        for _, row in ipairs(expected) do
            local spell = levels[row[1]]
            assert(spell, string.format('native spell map omitted SQL spell ID %d', row[1]))
            assert(spell.minLevel == row[2], string.format('spell %d expected SQL minimum level %d, got %d', row[1], row[2], spell.minLevel))
            assert(spell.maxLevel == 255, string.format('spell %d expected SQL maximum level 255, got %d', row[1], spell.maxLevel))
            assert(type(spell.family) == 'number', string.format('spell %d omitted family metadata', row[1]))
            assert(type(spell.name) == 'string' and spell.name ~= '', string.format('spell %d omitted its name', row[1]))
            assert(type(spell.targetFlags) == 'number', string.format('spell %d omitted target flags', row[1]))
            assert(type(spell.isDebuff) == 'boolean', string.format('spell %d omitted its debuff flag', row[1]))
            assert(type(spell.isRaise) == 'boolean', string.format('spell %d omitted its raise flag', row[1]))
        end

        assert(countKeys(levels) >= #expected, 'native spell map contained fewer spells than SQL list 310')
        assert(levels[xi.magic.spell.CURE].family == xi.magic.spellFamily.CURE, 'Cure spell family was not exposed')
        assert(levels[xi.magic.spell.PROTECTRA].family == xi.magic.spellFamily.PROTECTRA, 'Protectra spell family was not exposed')
        assert(levels[xi.magic.spell.SHELLRA].family == xi.magic.spellFamily.SHELLRA, 'Shellra spell family was not exposed')
        assert(levels[xi.magic.spell.PARALYZE].family == xi.magic.spellFamily.PARALYZE, 'Paralyze spell family was not exposed')
        assert(levels[xi.magic.spell.SLOW].family == xi.magic.spellFamily.SLOW, 'Slow spell family was not exposed')
    end)

    it('round-trips every enabled catalog action against its native target family', function()
        local records = getCatalog(owner, 1)
        local enabledActions = 0
        for _, action in pairs(records) do
            if action.kind == 'A' and action.detail == '-' then
                local _, targetType = action.extra:match('^(%d+):(%a+)$')
                local target = targetType == 'ally' and ai.t.PARTY or ai.t.TARGET
                local tuple = { target, ai.c.ALWAYS, 0, action.id, 0 }
                local lines = setRule(owner, 1, tuple)
                assert(not findLine(lines, 'TRUSTERR|'), string.format('enabled action %d was rejected for %s', action.id, targetType))
                assertTuple(parseTuple(parseBook(lines, 1).custom), tuple, string.format('action %d tuple', action.id))
                enabledActions = enabledActions + 1
            end
        end

        assert(enabledActions >= 32, string.format('only %d actions were saveable', enabledActions))
        local levels = GetTrustSpellLevels(xi.magic.spell.KUPIPI)
        if levels[xi.magic.spell.BANISH] then
            assert(records['A:60'], 'the Banish spell from SQL was omitted from the action catalog')
            assert(enabledActions > 32, 'an additional assigned spell did not create a saveable action')
        end
    end)

    it('saves and registers an extra spell action when Kupipi learns one from SQL', function()
        local levels = GetTrustSpellLevels(xi.magic.spell.KUPIPI)
        local banish = levels[xi.magic.spell.BANISH]
        if not banish then
            return
        end

        local records = getCatalog(owner, 1)
        local banishAction = records['A:60']
        assert(banishAction and banishAction.name:match('^Banish'), 'catalog did not expose Banish as action 60')
        assert(banishAction.extra == '5:enemy', 'Banish was not classified as an offensive action')

        local tuple = { ai.t.TARGET, ai.c.ALWAYS, 0, 60, 15 }
        local setLines = setRule(owner, 1, tuple)
        assert(not findLine(setLines, 'TRUSTERR|'), 'the extra Banish tuple was rejected')
        sendCommand(owner, '!trust 2 mode 1 custom')
        assertTuple(parseTuple(readBook(owner, 1).custom), tuple, 'saved Banish tuple')

        local mob = owner.entities:moveTo('Wild_Rabbit')
        mob:respawn()
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setUnkillable(true)
        mob:setPos(owner:getPos())

        owner.actions:trigger(kupipi)
        xi.test.world:skipTime(3)
        assert(not findKupipi(owner), 'Kupipi did not despawn before loading the extra action')
        owner:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)
        kupipi = findKupipi(owner)
        assert(kupipi, 'Kupipi was not resummoned with the extra action')

        local usedBanish = false
        kupipi:addListener('MAGIC_USE', 'KUPIPI_EXTRA_BANISH', function(_, target, spell)
            if
                target and
                target:getID() == mob:getID() and
                spell:getID() == xi.magic.spell.BANISH
            then
                usedBanish = true
            end
        end)

        assert(owner:orderTrust(kupipi, 'attack', mob), 'the owner could not order Kupipi onto the test target')
        for _ = 1, 30 do
            xi.test.world:skipTime(1)
            xi.test.world:tick()
            if usedBanish then
                break
            end
        end

        kupipi:removeListener('KUPIPI_EXTRA_BANISH')
        assert(usedBanish, 'Kupipi did not register and cast its newly assigned Banish spell')
    end)

    it('accepts each documented retry delay and rejects delays outside the catalog', function()
        local expectedDelays = { 0, 15, 30, 60, 120, 300 }
        for _, delay in ipairs(expectedDelays) do
            local tuple = { ai.t.PARTY, ai.c.HPP_LT, 42, 2, delay }
            local lines = setRule(owner, 1, tuple)
            assert(not findLine(lines, 'TRUSTERR|'), string.format('documented retry delay %d was rejected', delay))
            assertTuple(parseTuple(readBook(owner, 1).custom), tuple, string.format('retry delay %d', delay))
        end
    end)

    it('saves, blanks, restores, and reloads custom slots without losing their values', function()
        local custom = { ai.t.PARTY, ai.c.HPP_LT, 33, 2, 15 }
        local initial = readBook(owner, 1)
        assert(initial.custom == '-', 'empty custom slot was not represented by -')

        local setLines = setRule(owner, 1, custom)
        assert(not findLine(setLines, 'TRUSTERR|'), 'valid custom tuple was rejected')
        local saved = readBook(owner, 1)
        assertTuple(parseTuple(saved.stock), parseTuple(initial.stock), 'stock tuple after custom save')
        assertTuple(parseTuple(saved.custom), custom, 'custom tuple after save')

        local modeLines = sendCommand(owner, '!trust 2 mode 1 custom')
        assert(not findLine(modeLines, 'TRUSTERR|'), 'custom mode was rejected')
        assert(readBook(owner, 1).mode == 'custom', 'custom mode was not saved')

        local kupipiTrust = kupipi
        owner.actions:trigger(kupipiTrust)
        xi.test.world:skipTime(3)
        assert(not findKupipi(owner), 'Kupipi did not despawn for the reload check')
        owner:spawnTrust(xi.magic.spell.KUPIPI)
        xi.test.world:skipTime(1)
        kupipi = findKupipi(owner)
        assert(kupipi, 'Kupipi was not resummoned')
        local reloaded = readBook(owner, 1)
        assert(reloaded.mode == 'custom', 'custom mode did not survive a trust reload')
        assertTuple(parseTuple(reloaded.custom), custom, 'custom tuple after trust reload')

        local clearLines = sendCommand(owner, '!trust 2 clear 1')
        assert(not findLine(clearLines, 'TRUSTERR|'), 'clear rejected the slot')
        assert(readBook(owner, 1).custom == '-', 'cleared slot was not blank')

        setRule(owner, 1, custom)
        sendCommand(owner, '!trust 2 mode 1 default')
        local restored = readBook(owner, 1)
        assert(restored.mode == 'default', 'default mode was not restored')
        assertTuple(parseTuple(restored.custom), custom, 'custom tuple after restoring stock mode')
        assertTuple(parseTuple(restored.stock), parseTuple(initial.stock), 'stock tuple after restoring stock mode')
    end)

    it('keeps custom books separate between characters', function()
        local stranger = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        local ownerRule = { ai.t.PARTY, ai.c.HPP_LT, 31, 2, 30 }
        local strangerRule = { ai.t.PARTY, ai.c.HPP_LT, 47, 2, 120 }

        setRule(owner, 1, ownerRule)
        sendCommand(owner, '!trust 2 mode 1 custom')
        setRule(stranger, 1, strangerRule)
        sendCommand(stranger, '!trust 2 mode 1 custom')

        local ownerBook = readBook(owner, 1)
        local strangerBook = readBook(stranger, 1)
        assert(ownerBook.mode == 'custom' and strangerBook.mode == 'custom', 'mode was not saved independently')
        assertTuple(parseTuple(ownerBook.custom), ownerRule, 'owner custom tuple')
        assertTuple(parseTuple(strangerBook.custom), strangerRule, 'stranger custom tuple')
    end)

    it('rejects invalid enum pairs, arguments, actions, and retry delays without changing the saved tuple', function()
        local valid = { ai.t.PARTY, ai.c.HPP_LT, 37, 2, 60 }
        setRule(owner, 1, valid)

        local invalid =
        {
            { 999, ai.c.ALWAYS, 0, 1, 0 },
            { ai.t.PARTY, ai.c.STATUS, 999, 1, 0 },
            { ai.t.PARTY_MULTI, ai.c.ALWAYS, 0, 1, 0 },
            { ai.t.PARTY, ai.c.NEED_ELE_BAREFFECT, 0, 3, 0 },
            { ai.t.TARGET, ai.c.ALWAYS, 0, 1, 0 },
            { ai.t.PARTY, ai.c.ALWAYS, 1, 1, 0 },
            { ai.t.PARTY, ai.c.HPP_LT, 101, 2, 0 },
            { ai.t.PARTY, ai.c.HPP_LT, 37, 2, 45 },
            { ai.t.TARGET, ai.c.NOT_STATUS, xi.effect.SLOW, 16, 0 },
        }

        for index, tuple in ipairs(invalid) do
            local lines = setRule(owner, 1, tuple)
            assert(findLine(lines, 'TRUSTERR|book|'), string.format('invalid tuple %d did not return TRUSTERR|book|', index))
            assertTuple(parseTuple(readBook(owner, 1).custom), valid, string.format('saved tuple after invalid tuple %d', index))
        end
    end)

    it('validates direct add and move commands and registers the saved order', function()
        local a = '1 1 48 2 0'
        local b = '1 1 72 2 0'
        local expected = '1,1,72,2,0'
        assert(findLine(sendCommand(owner, '!trust 2 add 19 ' .. a), 'TRUSTERR|book|'))
        sendCommand(owner, '!trust 2 mode 1 custom')
        assert(parseBook(sendCommand(owner, '!trust 2 add 19 ' .. a), 19).custom == '1,1,48,2,0')
        assert(parseBook(sendCommand(owner, '!trust 2 add 32 ' .. b), 32).custom == expected)
        assert(findLine(sendCommand(owner, '!trust 2 add 19 ' .. b), 'TRUSTERR|book|'))
        assert(findLine(sendCommand(owner, '!trust 2 add 33 ' .. b), 'TRUSTERR|book|'))
        assert(findLine(sendCommand(owner, '!trust 2 add 20 2 1 72 2 0'), 'TRUSTERR|book|'))
        assert(findLine(sendCommand(owner, '!trust 2 move 32 19 1,1,20,2,0'), 'TRUSTERR|book|'))
        assert(findLine(sendCommand(owner, '!trust 2 move 32 31 ' .. expected), 'TRUSTERR|book|'))
        assert(findLine(sendCommand(owner, '!trust 2 copy 1'), 'TRUSTERR|book|'))
        sendCommand(owner, '!trust 2 add 21 ' .. a)
        assert(findLine(sendCommand(owner, '!trust 2 move 32 19 ' .. expected), 'TRUSTERR|book|'))
        sendCommand(owner, '!trust 2 clear 21')
        assert(parseBook(sendCommand(owner, '!trust 2 move 32 19 ' .. expected), 19).custom == expected)
        assert(readBook(owner, 32).custom == '1,1,48,2,0')
        assert(findLine(sendCommand(owner, '!trust 2 move 32 19 ' .. expected), 'TRUSTERR|book|'))

        local thresholds = {}
        local mob =
        {
            getMaster = function()
                return owner
            end,

            addGambit = function(_, _, condition)
                table.insert(thresholds, condition[2])
            end,
        }
        require('scripts/globals/kupipi_gambits').register(mob, xi.smartTrusts.getProfile(owner, 'kupipi'))
        assert(#thresholds == 2 and thresholds[1] == 72 and thresholds[2] == 48)
    end)

    it('copies enabled stock rules once and leaves room to append a new rule', function()
        sendCommand(owner, '!trust 2 rule 1 off')
        sendCommand(owner, '!trust 2 mode 1 custom')
        local lines = sendCommand(owner, '!trust 2 copy 1')
        assert(findLine(lines, 'KUPINDEX|1|'))
        assert(readBook(owner, 1).custom == '-')
        assert(readBook(owner, 4).custom == readBook(owner, 4).stock)
        assert(readBook(owner, 18).custom == readBook(owner, 18).stock)
        assert(parseBook(sendCommand(owner, '!trust 2 add 19 1 1 80 2 0'), 19).custom == '1,1,80,2,0')
        assert(findLine(sendCommand(owner, '!trust 2 copy 1'), 'TRUSTERR|book|'))
        sendCommand(owner, '!trust 2 mode 1 default')
        assert(readBook(owner, 19).stock == '-')
        assert(readBook(owner, 19).custom == '1,1,80,2,0')
    end)

    it('blocks rule book commands when smart Trusts are disabled', function()
        xi.test.world:setSetting('main.ENABLE_SMART_TRUSTS', 0)
        local lines = sendCommand(owner, '!trust 2 row 1')
        assert(findLine(lines, 'TRUSTERR|disabled|'), 'disabled server did not return its command error')
    end)
end)
