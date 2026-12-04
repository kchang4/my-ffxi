-----------------------------------
-- Per-character Kupipi gambits, stored independently from the stock rule mask.
-----------------------------------
local catalog = require('scripts/globals/kupipi_catalog')
local book = {}
local slotCount = 18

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

local function validate(target, condition, argument, action, delay)
    for _, value in ipairs({ target, condition, argument, action, delay }) do
        if type(value) ~= 'number' or value ~= math.floor(value) then
            return false
        end
    end

    if
        target == nil or condition == nil or argument == nil or
        action == nil or delay == nil
    then
        return false
    end

    local actionDef = catalog.getAction(action)
    local targetDef
    for key, def in pairs(catalog.targets) do
        if ai.t[key] == target then
            targetDef = def
            break
        end
    end

    local conditionDef
    for key, def in pairs(catalog.conditions) do
        if ai.c[key] == condition then
            conditionDef = def
            break
        end
    end

    if
        not targetDef or targetDef[3] or
        not conditionDef or conditionDef[3] or
        not actionDef or actionDef[3] ~= targetDef[2] or
        target < 0 or target >= 16 or condition < 0 or condition >= 64 or
        argument < 0 or argument >= 4096
    then
        return false
    end

    if catalog.actionDetails(actionDef) ~= '-' then
        return false
    end

    local validDelay = false
    for _, seconds in ipairs(catalog.delays) do
        if seconds == delay then
            validDelay = true
            break
        end
    end

    if not validDelay then
        return false
    end

    local kind = conditionDef[2]
    if kind == 'none' then
        return argument == 0
    elseif kind == 'hp' or kind == 'mp' or kind == 'chance' then
        return argument <= 100
    elseif kind == 'tp' then
        return argument <= 3000
    elseif kind == 'level' then
        return argument >= 1 and argument <= 255
    elseif kind == 'missing' then
        return argument >= 1
    elseif kind == 'time' then
        return true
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

book.register = function(mob, profile)
    local owner = mob:getMaster()
    local enabled = xi.smartTrusts.isEnabled()
    local custom = enabled and owner:getCharVar('SmartKupCustom') == 1
    local mask = enabled and owner:getCharVar('SmartTrustRules_kupipi') or 0
    local threshold = xi.smartTrusts.getCureThreshold('kupipi', profile.cure)
    for slot = 1, slotCount do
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
            local def = catalog.actions[action]
            local spells = def[4] == 'SPECIFIC' and xi.magic.spell or xi.magic.spellFamily
            local spell = type(def[5]) == 'number' and def[5] or spells[def[5]]
            local reaction = { ai.r.MA, ai.s[def[4]], spell }
            if delay > 0 then
                mob:addGambit(target, { condition, argument }, reaction, delay)
            else
                mob:addGambit(target, { condition, argument }, reaction)
            end
        end
    end
end

book.command = function(player, input)
    if not xi.smartTrusts.isEnabled() then
        return
    end

    local op, index, args = input:match('^(%a+) (%d+)%s*(.*)$')
    local slot = tonumber(index)
    local channel = xi.msg.channel.SYSTEM_3
    if not slot or slot < 1 or slot > slotCount then
        player:printToPlayer('TRUSTERR|book|Choose a priority from 1 to 18.', channel)
        return
    end

    if op == 'set' then
        local t, c, v, a, d = args:match('^(%d+) (%d+) (%d+) (%d+) (%d+)$')
        local target, condition, argument, action, delay = tonumber(t), tonumber(c), tonumber(v), tonumber(a), tonumber(d)
        if not validate(target, condition, argument, action, delay) then
            player:printToPlayer('TRUSTERR|book|This rule is outside the allowed choices.', channel)
            return
        end

        player:setCharVar(slotKey(slot), encode(target, condition, argument, action, delay))
    elseif op == 'clear' and args == '' then
        player:setCharVar(slotKey(slot), 0)
    elseif op == 'mode' and (args == 'custom' or args == 'default') then
        player:setCharVar('SmartKupCustom', args == 'custom' and 1 or 0)
    elseif op == 'open' then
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

    local profile = xi.smartTrusts.getProfile(player, 'kupipi')
    local stock = preset(slot, xi.smartTrusts.getCureThreshold('kupipi', profile.cure))
    local custom = player:getCharVar(slotKey(slot))
    local mode = player:getCharVar('SmartKupCustom') == 1 and 'custom' or 'default'
    local mask = player:getCharVar('SmartTrustRules_kupipi')
    local active = bit.band(mask, bit.lshift(1, slot - 1)) == 0 and 1 or 0
    player:printToPlayer(string.format('KUPBOOK|%d|%s|%s|%d|%s', slot, mode, tuple(stock), active, tuple(custom)), channel)
end

return book
