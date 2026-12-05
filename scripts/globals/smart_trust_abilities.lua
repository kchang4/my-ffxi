-----------------------------------
-- Server-owned Trust ability grants and stable stock-row action choices.
-----------------------------------
local groups = require('scripts/globals/smart_trust_conditions')
local abilities = {}

-- Option IDs are persisted. Append new entries; never reorder existing ones.
local manifests =
{
    valaineral =
    {
        { xi.ja.PROVOKE,       5,  'Provoke'       },
        { xi.ja.SENTINEL,      30, 'Sentinel'      },
        { xi.ja.CHIVALRY,      50, 'Chivalry'      },
        { xi.ja.DEFENDER,      50, 'Defender'      },
        { xi.ja.RAMPART,       62, 'Rampart'       },
        { xi.ja.MAJESTY,       70, 'Majesty'       },
        { xi.ja.FEALTY,        75, 'Fealty'        },
        { xi.ja.DIVINE_EMBLEM, 75, 'Divine Emblem' },
    },
    kupipi = {},
}

-- Each ability row retains its native target, timing, and unlock level.
local rows =
{
    valaineral =
    {
        [2]  = { 1, 'Always' },
        [3]  = { 2, 'Self lacks Sentinel' },
        [4]  = { 3, 'Self MP below 50% and TP at least 1000' },
        [5]  = { 4, 'Self lacks Sentinel and Sentinel has a recast time' },
        [6]  = { 5, 'Enemy has Manafont' },
        [7]  = { 5, 'Enemy has Chainspell' },
        [8]  = { 5, 'Enemy has Astral Flow' },
        [9]  = { 6, 'Self lacks Majesty' },
        [10] = { 7, 'Enemy casting a debuff' },
        [11] = { 8, 'Enemy lacks Flash' },
    },
    kupipi = {},
}

local trustSpells =
{
    valaineral = xi.magic.spell.VALAINERAL,
    kupipi     = xi.magic.spell.KUPIPI,
}

abilities.getAbilityLevels = function(name)
    local levels = {}
    for _, entry in ipairs(manifests[name] or {}) do
        levels[entry[1]] = entry[2]
    end

    return levels
end

local function optionKey(name, slot)
    return string.format('SmartTrustAbility_%s_%d', name, slot)
end

local function conditionKey(name, slot)
    return string.format('SmartTrustCond_%s_%d', name, slot)
end

local function conditionChoices(conditions)
    local choices = {}
    for key, definition in pairs(groups.scalar) do
        local range = groups.ranges[definition[2]]
        table.insert(choices, { ai.c[key], range[1], range[2], definition[1] })
    end

    local mode, predicates = groups.fromNative(conditions)

    for _, predicate in ipairs(predicates) do
        local found = false
        for _, choice in ipairs(choices) do
            found = found or
                (choice[1] == predicate[1] and predicate[2] >= choice[2] and predicate[2] <= choice[3])
        end

        if not found then
            local label = 'Stock condition'
            if predicate[1] == ai.c.CASTING_DEBUFF then
                label = 'Casting debuff magic'
            elseif predicate[1] == ai.c.JA_ON_COOLDOWN then
                label = 'Sentinel has a recast time'
            else
                for key, value in pairs(xi.effect) do
                    if value == predicate[2] then
                        label = string.format('%s %s', predicate[1] == ai.c.NOT_STATUS and 'Lacks' or 'Has', key:lower():gsub('_', ' '))
                        break
                    end
                end
            end

            table.insert(choices, { predicate[1], predicate[2], predicate[2], label })
        end
    end

    table.sort(choices, function(left, right)
        if left[1] == right[1] then
            return left[2] < right[2]
        end

        return left[1] < right[1]
    end)

    return choices, predicates, mode
end

local function validPredicate(choices, condition, argument)
    if
        not condition or not argument or
        condition ~= math.floor(condition) or argument ~= math.floor(argument)
    then
        return false
    end

    for _, choice in ipairs(choices) do
        if
            choice[1] == condition and
            argument >= choice[2] and argument <= choice[3]
        then
            return true
        end
    end

    return false
end

abilities.stockGrant = function(name, slot)
    local row = rows[name][slot]
    if row then
        local grant = manifests[name][row[1]]
        return grant[1], grant[2]
    end
end

abilities.restore = function(player, name, slot)
    if rows[name][slot] then
        player:setVolatileCharVar(optionKey(name, slot), 0)
        groups.write(player, conditionKey(name, slot), nil)
    end
end

abilities.forTrust = function(mob, name, addGambit)
    local catalog = manifests[name]
    local stockRows = rows[name]
    local master = mob:getMaster()
    local level = mob:getMainLvl()
    local enabled = not xi.smartTrusts.usesStock(master, name)

    return function(slot, target, conditions, action, ...)
        local row = stockRows[slot]
        if row then
            if level < catalog[row[1]][2] then
                return
            end

            local option = 0
            if enabled then
                option = master:getCharVar(optionKey(name, slot))
            end

            local grant = catalog[option ~= 0 and option or row[1]]
            -- A saved choice can become locked after level sync. Do not
            -- silently replace that choice with another ability.
            if not grant or level < grant[2] then
                return
            end

            if enabled then
                local mode, predicates = groups.read(master, conditionKey(name, slot))
                if #predicates > 0 then
                    local choices = conditionChoices(conditions)
                    for _, predicate in ipairs(predicates) do
                        if not validPredicate(choices, predicate[1], predicate[2]) then
                            return
                        end
                    end

                    conditions = groups.native(mode, predicates)
                end
            end

            action = { ai.r.JA, ai.s.SPECIFIC, grant[1] }
        end

        addGambit(slot, target, conditions, action, ...)
    end
end

abilities.command = function(player, name, trustIndex, slot, option, suffix)
    local index = tonumber(slot)
    local catalog = manifests[name]
    local row = rows[name] and rows[name][index]
    if xi.settings.main.ENABLE_SMART_TRUSTS ~= 1 or not catalog or not row then
        player:printToPlayer('TRUSTERR|ability|Choose a supported Trust job ability row.', xi.msg.channel.SYSTEM_3)
        return
    end

    local level = player:getMainLvl()
    for _, member in pairs(player:getPartyWithTrusts()) do
        if member:getObjType() == xi.objType.TRUST then
            local master = member:getMaster()
            if
                master and
                master:getID() == player:getID() and
                member:getTrustID() == trustSpells[name]
            then
                level = member:getMainLvl()
                break
            end
        end
    end

    local template = require('scripts/globals/valaineral_gambits').template(index)
    local choices, stockPredicates, stockMode = conditionChoices(template[2])
    if not stockMode then
        player:printToPlayer('TRUSTERR|ability|This stock condition layout cannot be edited.', xi.msg.channel.SYSTEM_3)
        return
    end

    local prefix = conditionKey(name, index)
    local key = optionKey(name, index)
    if option ~= nil then
        local choice = tonumber(option)
        if not choice or (choice ~= 0 and not catalog[choice]) then
            player:printToPlayer('TRUSTERR|ability|Unknown ability option.', xi.msg.channel.SYSTEM_3)
            return
        end

        local grant = catalog[choice == 0 and row[1] or choice]
        if
            (choice ~= 0 or suffix ~= nil) and
            (level < catalog[row[1]][2] or level < grant[2])
        then
            player:printToPlayer('TRUSTERR|ability|This row or ability is locked at the current level.', xi.msg.channel.SYSTEM_3)
            return
        end

        local mode, predicates
        if suffix ~= nil then
            mode, predicates = groups.parse(suffix, 8, function(condition, argument)
                return validPredicate(choices, condition, argument)
            end)

            if not mode then
                player:printToPlayer('TRUSTERR|ability|Choose a valid condition grouping and one to eight allowed predicates.', xi.msg.channel.SYSTEM_3)
                return
            end
        end

        if predicates and #predicates == 1 then
            mode = 'all'
        end

        player:setVolatileCharVar(key, choice)
        if mode then
            if
                mode == stockMode and
                groups.serialize(predicates) == groups.serialize(stockPredicates)
            then
                groups.write(player, prefix, nil)
            else
                groups.write(player, prefix, mode, predicates)
            end
        end
    end

    for id, entry in ipairs(catalog) do
        player:printToPlayer(
            string.format('KJALIST|%d|%d|%d|%d|%s', trustIndex, index, id, entry[2], entry[3]),
            xi.msg.channel.SYSTEM_3)
    end

    for _, predicate in ipairs(choices) do
        player:printToPlayer(
            string.format('KJAPRED|%d|%d|%d|%d|%d|%s', trustIndex, index, unpack(predicate)),
            xi.msg.channel.SYSTEM_3)
    end

    local mode, predicates = groups.read(player, prefix)
    if #predicates == 0 then
        mode, predicates = stockMode, stockPredicates
    end

    player:printToPlayer(
        string.format('KJACOND|%d|%d|%s|%s|%s|%s|%s', trustIndex, index, mode, groups.serialize(predicates), stockMode,
            groups.serialize(stockPredicates), template[1] == ai.t.SELF and 'Self' or 'Current enemy'),
        xi.msg.channel.SYSTEM_3)

    player:printToPlayer(
        string.format('KJA|%d|%d|%d|%d|%d|%s', trustIndex, index, level, player:getCharVar(key), row[1], row[2]),
        xi.msg.channel.SYSTEM_3)
end

return abilities
