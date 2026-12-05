-----------------------------------
-- Stable slots in the saved disable mask. Append new rules at the end.
-----------------------------------
local labels =
{
    valaineral =
    {
        'Uriel Blade', 'Provoke', 'Sentinel', 'Chivalry', 'Defender',
        'Rampart against Manafont', 'Rampart against Chainspell', 'Rampart against Astral Flow',
        'Majesty', 'Fealty against debuffs', 'Divine Emblem', 'Protect self', 'Flash enemy',
        'Reprisal', 'Cure party', 'Cure self', 'Enlight', 'Phalanx', 'Wake sleeping ally',
    },
    kupipi =
    {
        'Emergency party cure', 'Wake Sleep I', 'Wake Sleep II', 'Routine party cure',
        'Protectra', 'Shellra', 'Poisona', 'Paralyna', 'Blindna', 'Silena', 'Stona', 'Viruna',
        'Cursna', 'Erase self', 'Erase party', 'Paralyze enemy', 'Slow enemy', 'Flash enemy',
    },
}

local rules = {}

-- Read once when constructing the gambits. The caller retains the native
-- level checks, registration order, conditions, actions and retry intervals.
rules.forTrust = function(mob, name)
    local disabled = 0
    if not xi.smartTrusts.usesStock(mob:getMaster(), name) then
        disabled = mob:getMaster():getCharVar(string.format('SmartTrustRules_%s', name))
    end

    return function(slot, ...)
        if bit.band(disabled, bit.lshift(1, slot - 1)) == 0 then
            mob:addGambit(...)
        end
    end
end

rules.command = function(player, name, trustIndex, slot, enabled)
    local catalog = labels[name]
    if not catalog or xi.settings.main.ENABLE_SMART_TRUSTS ~= 1 then
        player:printToPlayer('TRUSTERR|Unknown or disabled Trust.', xi.msg.channel.SYSTEM_3)
        return
    end

    local key = string.format('SmartTrustRules_%s', name)
    local disabled = player:getCharVar(key)
    local first = 1
    local last = #catalog
    if slot ~= nil then
        local index = tonumber(slot)
        if
            not index or
            not catalog[index] or
            (enabled ~= 'on' and enabled ~= 'off')
        then
            player:printToPlayer('TRUSTERR|Invalid gambit option.', xi.msg.channel.SYSTEM_3)
            return
        end

        local flag = bit.lshift(1, index - 1)
        if enabled == 'on' then
            disabled = bit.band(disabled, bit.bnot(flag))
        else
            disabled = bit.bor(disabled, flag)
        end

        player:setCharVar(key, disabled)
        first = index
        last = index
    end

    -- Pack several entries per message within the 150-byte FFXI chat limit.
    local prefix = string.format('TRUSTRULES|%d|%d', trustIndex, #catalog)
    local line = prefix
    for i = first, last do
        local active = bit.band(disabled, bit.lshift(1, i - 1)) == 0 and 1 or 0
        local entry = string.format('|%d,%d,%s', i, active, catalog[i])
        if #line + #entry > 145 then
            player:printToPlayer(line, xi.msg.channel.SYSTEM_3)
            line = prefix
        end

        line = string.format('%s%s', line, entry)
    end

    player:printToPlayer(line, xi.msg.channel.SYSTEM_3)
end

return rules
