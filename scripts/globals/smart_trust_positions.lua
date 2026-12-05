-----------------------------------
-- Server-owned combat position profiles. Field order and bit widths are persisted.
-----------------------------------
local positions = {}
local fields =
{
    { 'trigger', 'When to reposition', 2, { 'engaged', 'leash' }, { 'During combat', 'Outside leash' } },
    { 'leash', 'Summoner or enemy leash', 3, { '9', '12', '15', '18' } },
    { 'place', 'Destination', 2, { 'melee', 'ring', 'flank' }, { 'Melee range', 'Ring around enemy', 'Side of enemy' } },
    { 'side', 'Preferred flank', 2, { 'auto', 'left', 'right' }, { 'Either side', 'Enemy left', 'Enemy right' } },
    { 'range', 'Enemy distance', 3, { 'far', '6', '9', '12', '15', '18' }, { 'Farthest in healing reach', '6', '9', '12', '15', '18' } },
    { 'buffer', 'Healing range buffer', 2, { '1', '2', '3' } },
    { 'spread', 'When allies spread out', 2, { 'urgent', 'tank', 'most' }, { 'Emergency ally first', 'Tank first', 'Most allies' } },
    { 'blocked', 'When flanks are blocked', 2, { 'hold', 'cover' }, { 'Hold if able to heal', 'Seek better coverage' } },
}

local bases = { 'stock', 'flank', 'melee', 'ranged' }
local fieldIndex = {}
for i, field in ipairs(fields) do
    fieldIndex[field[1]] = i
end

local function indexOf(options, value)
    for i, option in ipairs(options) do
        if option == value then
            return i
        end
    end
end

local function preset(name, base)
    local values = { 'engaged', '15', 'melee', 'auto', '9', '2', 'urgent', 'hold' }
    if base == 'flank' then
        values[3] = 'flank'
        values[5] = 'far'
    elseif base == 'ranged' then
        values[3] = 'ring'
        values[5] = '6'
    elseif base == 'stock' and name == 'kupipi' then
        values[1] = 'leash'
        values[3] = 'ring'
    end

    return values
end

local function readProfile(name, packed, distance)
    local base = bases[packed % 8] or (distance == 'default' and 'stock' or distance)
    local values = preset(name, base)
    local mask = 0
    packed = math.floor(packed / 8)
    for i, field in ipairs(fields) do
        local radix = 2 ^ field[3]
        local value = field[4][packed % radix]
        if value and value ~= values[i] then
            values[i] = value
            mask = bit.bor(mask, bit.lshift(1, i - 1))
        end

        packed = math.floor(packed / radix)
    end

    return base, values, mask
end

local function save(player, key, name, base, values)
    local defaults = preset(name, base)
    local multiplier = 8
    local packed = indexOf(bases, base)
    for i, field in ipairs(fields) do
        if values[i] ~= defaults[i] then
            packed = packed + indexOf(field[4], values[i]) * multiplier
        end

        multiplier = multiplier * 2 ^ field[3]
    end

    player:setCharVar(key, packed)
    return packed
end

positions.apply = function(mob, name, profile)
    local owner = mob:getMaster()
    if xi.smartTrusts.usesStock(owner, name) then
        return false
    end

    local packed = owner:getCharVar(string.format('SmartPos_%s', name))
    if packed == 0 then
        return false
    end

    local _, values = readProfile(name, packed, profile.distance)
    local destination = xi.trust.movementType.MELEE
    if values[3] == 'ring' then
        destination = tonumber(values[5])
    elseif values[3] == 'flank' then
        destination = xi.trust.movementType.FLANK
        mob:setLocalVar('StPosSide', indexOf(fields[4][4], values[4]) - 1)
        mob:setLocalVar('StPosRange', tonumber(values[5]) or 0)
        mob:setLocalVar('StPosBuffer', tonumber(values[6]))
        mob:setLocalVar('StPosSpread', indexOf(fields[7][4], values[7]) - 1)
        mob:setLocalVar('StPosBlocked', indexOf(fields[8][4], values[8]) - 1)
    end

    mob:setLocalVar('StPosLeash', values[1] == 'leash' and tonumber(values[2]) or 0)
    mob:setMobMod(xi.mobMod.TRUST_DISTANCE, destination)
    return true
end

local function sendCatalog(player, index, name)
    local channel = xi.msg.channel.SYSTEM_3
    local choices = { 'stock=Server stock', 'melee=Melee', 'ranged=Ranged' }
    if name == 'kupipi' then
        table.insert(choices, 'flank=Flank healer')
    end

    player:printToPlayer(string.format('TRUSTOPT|%d|base|Preset|%s', index, table.concat(choices, ',')), channel)
    for _, field in ipairs(fields) do
        choices = {}
        for i, value in ipairs(field[4]) do
            if value ~= 'flank' or name == 'kupipi' then
                table.insert(choices, string.format('%s=%s', value, field[5] and field[5][i] or value))
            end
        end

        player:printToPlayer(string.format('TRUSTOPT|%d|%s|%s|%s', index, field[1], field[2], table.concat(choices, ',')), channel)
    end
end

positions.command = function(player, name, index, args)
    local channel = xi.msg.channel.SYSTEM_3
    local function reject(reason)
        player:printToPlayer(string.format('TRUSTERR|position|%s', reason), channel)
    end

    local words = {}
    for token in args:gmatch('%S+') do
        table.insert(words, token)
    end

    local op = words[1] or 'show'
    local stock = xi.smartTrusts.usesStock(player, name)
    local profile = xi.smartTrusts.getProfile(player, name)
    local key = string.format('SmartPos_%s', name)
    local packed = stock and 0 or player:getCharVar(key)
    local base, values, mask = readProfile(name, packed, profile.distance)
    if op == 'export' and #words == 1 then
        local pairsToSet = {}
        for i, field in ipairs(fields) do
            table.insert(pairsToSet, string.format('%s %s', field[1], values[i]))
        end

        player:printToPlayer(string.format('!trust %d position %s', index, base), channel)
        player:printToPlayer(string.format('!trust %d position set %s', index, table.concat(pairsToSet, ' ')), channel)
        return
    elseif op == 'open' and #words == 1 then
        sendCatalog(player, index, name)
    elseif op ~= 'show' or #words > 1 then
        if stock then
            reject('Select Use saved behavior before editing positioning.')
            return
        end

        if op == 'set' and #words >= 3 and #words % 2 == 1 then
            local seen = {}
            for n = 2, #words, 2 do
                local i = fieldIndex[words[n]]
                if not i or seen[i] or not indexOf(fields[i][4], words[n + 1]) then
                    reject('Unknown, repeated, or invalid position field.')
                    return
                end

                values[i] = words[n + 1]
                seen[i] = true
            end
        elseif op == 'reset' and #words == 2 and fieldIndex[words[2]] then
            local i = fieldIndex[words[2]]
            values[i] = preset(name, base)[i]
        elseif (op == 'default' or indexOf(bases, op)) and #words == 1 then
            base = op == 'default' and 'stock' or op
            values = preset(name, base)
        elseif
            op == 'flank' and #words == 3 and
            indexOf(fields[4][4], words[2]) and indexOf(fields[6][4], words[3])
        then
            base = 'flank'
            values = preset(name, base)
            values[4] = words[2]
            values[6] = words[3]
        else
            reject('Use position show, export, a preset, set <field> <value>, or reset <field>.')
            return
        end

        if (base == 'flank' or values[3] == 'flank') and name ~= 'kupipi' then
            reject('Flank healing is available to Kupipi.')
            return
        elseif values[3] == 'ring' and values[5] == 'far' then
            reject('Ring positioning requires a numeric enemy distance. Set place and range together.')
            return
        end

        packed = save(player, key, name, base, values)
        base, values, mask = readProfile(name, packed, profile.distance)
    end

    player:printToPlayer(string.format('TRUSTPOS|%d|%s|%d|%s', index, base, mask, table.concat(values, ' ')), channel)
end

return positions
