-----------------------------------
-- Server-owned Trust ability grants and stable stock-row action choices.
-----------------------------------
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

-- Each row retains its native target, predicates, timing, and unlock level.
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

abilities.stockGrant = function(name, slot)
    local row = rows[name][slot]
    if row then
        local grant = manifests[name][row[1]]
        return grant[1], grant[2]
    end
end

abilities.restore = function(player, name, slot)
    if rows[name][slot] then
        player:setCharVar(optionKey(name, slot), 0)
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

            action = { ai.r.JA, ai.s.SPECIFIC, grant[1] }
        end

        addGambit(slot, target, conditions, action, ...)
    end
end

abilities.command = function(player, name, trustIndex, slot, option)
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

    local key = optionKey(name, index)
    if option ~= nil then
        local choice = tonumber(option)
        if not choice or (choice ~= 0 and not catalog[choice]) then
            player:printToPlayer('TRUSTERR|ability|Unknown ability option.', xi.msg.channel.SYSTEM_3)
            return
        end

        if
            choice ~= 0 and
            (level < catalog[row[1]][2] or level < catalog[choice][2])
        then
            player:printToPlayer('TRUSTERR|ability|This row or ability is locked at the current level.', xi.msg.channel.SYSTEM_3)
            return
        end

        player:setCharVar(key, choice)
    end

    for id, entry in ipairs(catalog) do
        player:printToPlayer(
            string.format('KJALIST|%d|%d|%d|%d|%s', trustIndex, index, id, entry[2], entry[3]),
            xi.msg.channel.SYSTEM_3)
    end

    player:printToPlayer(
        string.format('KJA|%d|%d|%d|%d|%d|%s', trustIndex, index, level, player:getCharVar(key), row[1], row[2]),
        xi.msg.channel.SYSTEM_3)
end

return abilities
