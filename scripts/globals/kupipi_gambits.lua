-----------------------------------
-- Per-character Kupipi gambits, stored independently from the stock rule mask.
-----------------------------------
local catalog = require('scripts/globals/kupipi_catalog')
local groups = require('scripts/globals/smart_trust_conditions')
local book = {}
local slotCount = 32

-- Stable ranges for predicates that take arguments. Reserve the first 64 codes
-- for argument-free native conditions. Append new ranges without reordering.
local conditionRanges =
{
    { ai.c.HPP_LT, 101 }, { ai.c.HPP_GTE, 101 }, { ai.c.MPP_LT, 101 }, { ai.c.MPP_GTE, 101 },
    { ai.c.TP_LT, 3001 }, { ai.c.TP_GTE, 3001 }, { ai.c.LVL_LT, 256 }, { ai.c.LVL_GTE, 256 },
    { ai.c.STATUS, 1024 }, { ai.c.NOT_STATUS, 1024 }, { ai.c.STATUS_FLAG, 256 },
    { ai.c.RANDOM, 101 }, { ai.c.IS_ECOSYSTEM, 256 }, { ai.c.HP_MISSING, 4096 }, { ai.c.TIMER, 4096 },
}
local nextCode = 64
for _, range in ipairs(conditionRanges) do
    range[3] = nextCode
    nextCode = nextCode + range[2]
end

-- One signed charvar per slot, including spell-list additions with stable
-- action IDs up to 32 + 1023. Zero denotes an empty rule.
local predicateCount = 19000
local actionCount = 1088

local function encode(target, condition, argument, action, delay)
    local retry = 0
    for index, seconds in ipairs(catalog.delays) do
        if seconds == delay then
            retry = index - 1
            break
        end
    end

    local predicate = condition
    for _, range in ipairs(conditionRanges) do
        if range[1] == condition then
            predicate = range[3] + argument
            break
        end
    end

    return 1 + target + 16 * (predicate + predicateCount * (action - 1 + actionCount * retry))
end

local function validPredicate(condition, argument)
    if
        not condition or not argument or
        condition < 0 or condition >= 64 or argument < 0 or argument >= 4096 or
        condition ~= math.floor(condition) or argument ~= math.floor(argument)
    then
        return false
    end

    local conditionDef
    for key, definition in pairs(catalog.conditions) do
        if ai.c[key] == condition then
            conditionDef = definition
            break
        end
    end

    if not conditionDef or conditionDef[3] then
        return false
    end

    local kind = conditionDef[2]
    local range = groups.ranges[kind]
    if range then
        return argument >= range[1] and argument <= range[2]
    elseif kind == 'effect' or kind == 'flag' then
        local keys = kind == 'effect' and catalog.effects or catalog.flags
        local values = kind == 'effect' and xi.effect or xi.effectFlag
        for _, key in ipairs(keys) do
            if values[key] == argument then
                return true
            end
        end
    elseif kind == 'ecosystem' then
        for _, id in pairs(xi.ecosystem) do
            if id == argument then
                return true
            end
        end
    end

    return false
end

local function validate(target, condition, argument, action, delay)
    if
        not target or target < 0 or target >= 16 or
        not action or not delay or not validPredicate(condition, argument)
    then
        return false
    end

    local actionDef = catalog.getAction(action)
    if not actionDef or catalog.actionDetails(actionDef) ~= '-' then
        return false
    end

    local targetDef
    for key, definition in pairs(catalog.targets) do
        if ai.t[key] == target then
            targetDef = definition
            break
        end
    end

    if not targetDef or targetDef[3] or actionDef[3] ~= targetDef[2] then
        return false
    end

    for _, seconds in ipairs(catalog.delays) do
        if seconds == delay then
            return true
        end
    end

    return false
end

local function decode(value)
    if
        type(value) ~= 'number' or value < 1 or
        value >= 2147483648 or value ~= math.floor(value)
    then
        return nil
    end

    value = value - 1
    local target = value % 16
    local predicate = math.floor(value / 16) % predicateCount
    local condition = predicate
    local argument = 0
    if predicate >= 64 then
        for _, range in ipairs(conditionRanges) do
            if predicate >= range[3] and predicate < range[3] + range[2] then
                condition = range[1]
                argument = predicate - range[3]
                break
            end
        end
    end

    local actionField = math.floor(value / (16 * predicateCount))
    local action = actionField % actionCount + 1
    local retry = math.floor(actionField / actionCount)
    local delay = catalog.delays[retry + 1]
    if validate(target, condition, argument, action, delay) then
        return target, condition, argument, action, delay
    end

    return nil
end

local defaults =
{
    { ai.t.PARTY, ai.c.HPP_LT, 25, 2, 0 },
    { ai.t.PARTY, ai.c.STATUS, xi.effect.SLEEP_I, 1, 0 },
    { ai.t.PARTY, ai.c.STATUS, xi.effect.SLEEP_II, 1, 0 },
    { ai.t.PARTY, ai.c.HPP_LT, 0, 2, 0 },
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

local function preset(slot, threshold)
    if slot == 4 then
        return { ai.t.PARTY, ai.c.HPP_LT, threshold, 2, 0 }
    end

    return defaults[slot]
end

local function slotKey(slot)
    return string.format('SmartKupSlot%02d', slot)
end

local function tuple(value)
    local target, condition, argument, action, delay
    if type(value) == 'table' then
        target, condition, argument, action, delay = unpack(value)
    else
        target, condition, argument, action, delay = decode(value)
    end

    if target then
        return string.format('%d,%d,%d,%d,%d', target, condition, argument, action, delay)
    end

    return '-'
end

local function spellReaction(action)
    local def = catalog.actions[action]
    local spells = def[4] == 'SPECIFIC' and xi.magic.spell or xi.magic.spellFamily
    local spell = type(def[5]) == 'number' and def[5] or spells[def[5]]
    return { ai.r.MA, ai.s[def[4]], spell }
end

book.template = function(slot)
    local rule = preset(slot, xi.smartTrusts.getCureThreshold('kupipi', 'default'))
    if rule then
        local target, condition, argument, action, delay = unpack(rule)
        return { target, { condition, argument }, spellReaction(action), delay, 1 }
    end
end

book.restore = function(player, slot)
    if player:getCharVar('SmartKupCustom') == 1 then
        local rule = preset(slot, xi.smartTrusts.getCureThreshold('kupipi', 'default'))
        if not validate(unpack(rule)) then
            return false
        end

        player:setVolatileCharVar(slotKey(slot), encode(unpack(rule)))
        groups.write(player, slotKey(slot), nil)
    end

    return true
end

book.register = function(mob, profile)
    local owner = mob:getMaster()
    local enabled = not xi.smartTrusts.usesStock(owner, 'kupipi')
    local custom = enabled and owner:getCharVar('SmartKupCustom') == 1
    local mask = enabled and owner:getCharVar('SmartTrustRules_kupipi') or 0
    local threshold = xi.smartTrusts.getCureThreshold('kupipi', profile.cure)
    for slot = 1, custom and slotCount or #defaults do
        local value = preset(slot, threshold)
        if custom then
            value = owner:getCharVar(slotKey(slot))
        elseif bit.band(mask, bit.lshift(1, slot - 1)) ~= 0 then
            value = 0
        end

        local target, condition, argument, action, delay
        if type(value) == 'table' then
            target, condition, argument, action, delay = unpack(value)
        else
            target, condition, argument, action, delay = decode(value)
        end

        if target then
            local mode, predicates = 'all', {}
            if custom then
                mode, predicates = groups.read(owner, slotKey(slot), 1)
            end

            local valid = #predicates <= 7
            for _, predicate in ipairs(predicates) do
                valid = valid and validPredicate(predicate[1], predicate[2])
            end

            if valid then
                table.insert(predicates, 1, { condition, argument })
                local reaction = spellReaction(action)
                local conditions = groups.native(mode, predicates)
                if delay > 0 then
                    mob:addGambit(target, conditions, reaction, delay)
                else
                    mob:addGambit(target, conditions, reaction)
                end
            end
        end
    end
end

local function sendIndex(player, threshold, mask)
    -- Each block fits in one FFXI system message, even with four-digit action IDs.
    for first = 1, slotCount, 8 do
        local entries = {}
        for slot = first, first + 7 do
            local value = player:getCharVar(slotKey(slot))
            local _, _, _, action = decode(value)
            local stock = preset(slot, threshold)
            local stockId = stock and stock[4] or 0
            if bit.band(mask, bit.lshift(1, slot - 1)) ~= 0 then
                stockId = -stockId
            end

            table.insert(entries, string.format('%d:%d', stockId, action or (value ~= 0 and -1 or 0)))
        end

        player:printToPlayer(string.format('KUPINDEX|%d|%s', first, table.concat(entries, ',')), xi.msg.channel.SYSTEM_3)
    end
end

book.command = function(player, input)
    if not xi.smartTrusts.isEnabled() then
        return
    end

    local op, index, args = input:match('^(%a+) (%d+) (.+)$')
    if not op then
        op, index = input:match('^(%a+) (%d+)$')
        args = ''
    end

    local slot = tonumber(index)
    local channel = xi.msg.channel.SYSTEM_3
    if not slot or slot < 1 or slot > slotCount then
        player:printToPlayer('TRUSTERR|book|Choose a priority from 1 to 32.', channel)
        return
    end

    local personal = player:getCharVar('SmartKupCustom') == 1
    local profile = xi.smartTrusts.getProfile(player, 'kupipi')
    local threshold = xi.smartTrusts.getCureThreshold('kupipi', profile.cure)
    local mask = player:getCharVar('SmartTrustRules_kupipi')
    local indexed = false
    if (op == 'add' or op == 'move' or op == 'copy') and not personal then
        player:printToPlayer('TRUSTERR|book|Switch to My rules first.', channel)
        return
    end

    if op == 'set' or op == 'add' then
        if op == 'add' and player:getCharVar(slotKey(slot)) ~= 0 then
            player:printToPlayer('TRUSTERR|book|This priority is occupied. Refresh and choose Add rule again.', channel)
            return
        end

        local t, c, v, a, d, suffix = args:match('^(%d+) (%d+) (%d+) (%d+) (%d+)(.*)$')
        local target, condition, argument, action, delay = tonumber(t), tonumber(c), tonumber(v), tonumber(a), tonumber(d)
        if not validate(target, condition, argument, action, delay) then
            player:printToPlayer('TRUSTERR|book|This rule is outside the allowed choices.', channel)
            return
        end

        local groupMode, predicates = 'all', {}
        if suffix ~= '' and suffix:sub(1, 1) ~= ' ' then
            player:printToPlayer('TRUSTERR|book|Separate the rule and condition group with a space.', channel)
            return
        end

        if suffix ~= '' then
            groupMode, predicates = groups.parse(suffix, 7, validPredicate, 1)

            if not groupMode then
                player:printToPlayer('TRUSTERR|book|Choose a valid condition grouping and at most eight valid predicates.', channel)
                return
            end
        end

        player:setVolatileCharVar(slotKey(slot), encode(target, condition, argument, action, delay))
        groups.write(player, slotKey(slot), groupMode, predicates)
    elseif op == 'clear' and args == '' then
        player:setVolatileCharVar(slotKey(slot), 0)
        groups.write(player, slotKey(slot), nil)
    elseif op == 'copy' and args == '' then
        for n = 1, slotCount do
            if player:getCharVar(slotKey(n)) ~= 0 then
                player:printToPlayer('TRUSTERR|book|Copying stock requires an empty personal list.', channel)
                return
            end
        end

        for n = 1, #defaults do
            local rule = preset(n, threshold)
            if bit.band(mask, bit.lshift(1, n - 1)) == 0 and validate(unpack(rule)) then
                player:setVolatileCharVar(slotKey(n), encode(unpack(rule)))
                groups.write(player, slotKey(n), nil)
            end
        end

        indexed = true
    elseif op == 'move' then
        local destination, expected = args:match('^(%d+) ([%d,;:%a%+%-]+)$')
        destination = tonumber(destination)
        local source = player:getCharVar(slotKey(slot))
        local sourceMode, sourcePredicates = groups.read(player, slotKey(slot), 1)
        local expectedSource = tuple(source)
        if #sourcePredicates > 0 or sourceMode ~= 'all' then
            expectedSource = string.format('%s:%s:%s', expectedSource, sourceMode, groups.serialize(sourcePredicates))
        end

        if
            not destination or destination < 1 or destination > slotCount or destination == slot or
            source == 0 or expectedSource ~= expected
        then
            player:printToPlayer('TRUSTERR|book|Invalid move or the source rule changed. Refresh the list.', channel)
            return
        end

        for n = math.min(slot, destination) + 1, math.max(slot, destination) - 1 do
            if player:getCharVar(slotKey(n)) ~= 0 then
                player:printToPlayer('TRUSTERR|book|Move one rule at a time.', channel)
                return
            end
        end

        local other = player:getCharVar(slotKey(destination))
        if other == 0 or not decode(other) then
            player:printToPlayer('TRUSTERR|book|The neighboring rule changed. Refresh the list.', channel)
            return
        end

        -- Both dirty charvars are collected together by the map's transactional persistence batch.
        local otherMode, otherPredicates = groups.read(player, slotKey(destination), 1)
        player:setVolatileCharVar(slotKey(slot), other)
        player:setVolatileCharVar(slotKey(destination), source)
        groups.write(player, slotKey(slot), otherMode, otherPredicates)
        groups.write(player, slotKey(destination), sourceMode, sourcePredicates)
        slot = destination
        indexed = true
    elseif op == 'mode' and (args == 'custom' or args == 'default') then
        player:setCharVar('SmartKupCustom', args == 'custom' and 1 or 0)
    elseif op == 'open' then
        indexed = true
        local page = args == '' and 1 or tonumber(args:match('^(%d+)$'))
        local records = catalog.records()
        local pages = math.ceil(#records / 6)
        if not page or page < 1 or page > pages then
            player:printToPlayer('TRUSTERR|book|Invalid catalog page.', channel)
            return
        end

        for i = (page - 1) * 6 + 1, math.min(page * 6, #records) do
            local entry = records[i]
            player:printToPlayer(string.format('KUPCAT|%s|%d|%s|%s|%s', unpack(entry)), channel)
        end

        local nextPage = page < pages and page + 1 or 0
        player:printToPlayer(string.format('KUPPAGE|%d', nextPage), channel)
        if nextPage ~= 0 then
            return
        end
    elseif op ~= 'show' or args ~= '' then
        player:printToPlayer('TRUSTERR|book|Unknown rule operation.', channel)
        return
    end

    if indexed then
        sendIndex(player, threshold, mask)
    end

    local stock = preset(slot, threshold)
    local custom = player:getCharVar(slotKey(slot))
    local mode = player:getCharVar('SmartKupCustom') == 1 and 'custom' or 'default'
    local active = bit.band(mask, bit.lshift(1, slot - 1)) == 0 and 1 or 0
    local groupMode, predicates = groups.read(player, slotKey(slot), 1)
    local response = string.format('KUPBOOK|%d|%s|%s|%d|%s', slot, mode, tuple(stock), active, tuple(custom))
    if #predicates > 0 then
        response = string.format('%s|%s|%s', response, groupMode, groups.serialize(predicates))
    end

    player:printToPlayer(response, channel)
end

return book
