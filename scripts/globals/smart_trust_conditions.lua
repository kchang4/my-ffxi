-----------------------------------
-- Native condition groups stored in bounded integer character variables.
-----------------------------------
local groups = {}

-- Shared scalar choices. Each Trust adds its permitted native checks.
groups.scalar =
{
    ALWAYS = { 'Always', 'none' },
    HPP_LT = { 'HP below percent', 'hp' },
    HPP_GTE = { 'HP at least percent', 'hp' },
    MPP_LT = { 'MP below percent', 'mp' },
    MPP_GTE = { 'MP at least percent', 'mp' },
    TP_LT = { 'TP below', 'tp' },
    TP_GTE = { 'TP at least', 'tp' },
    LVL_LT = { 'Level below', 'level' },
    LVL_GTE = { 'Level at least', 'level' },
    RANDOM = { 'Random chance percent', 'chance' },
    HP_MISSING = { 'Missing at least HP', 'missing' },
    TIMER = { 'Timer interval in seconds', 'time' },
}

groups.ranges =
{
    none    = { 0, 0 },
    hp      = { 0, 100 },
    mp      = { 0, 100 },
    tp      = { 0, 3000 },
    level   = { 1, 255 },
    chance  = { 0, 100 },
    missing = { 1, 4095 },
    time    = { 0, 4095 },
}

-- A size greater than one is an OR group; the native engine ANDs groups.
groups.layout = function(mode, count)
    if
        type(count) ~= 'number' or
        count < 1 or count > 8 or count ~= math.floor(count)
    then
        return nil
    end

    local sizes = {}
    if mode == 'all' then
        for index = 1, count do
            table.insert(sizes, 1)
        end
    elseif mode == 'any' then
        sizes = { count }
    elseif type(mode) == 'string' and mode:match('^[1-8][+1-8]*$') then
        local total = 0
        for size in mode:gmatch('[^+]+') do
            if not size:match('^[1-8]$') then
                return nil
            end

            table.insert(sizes, tonumber(size))
            total = total + tonumber(size)
        end

        if total ~= count or table.concat(sizes, '+') ~= mode then
            return nil
        end
    else
        return nil
    end

    if #sizes == count then
        mode = 'all'
    elseif #sizes == 1 then
        mode = 'any'
    else
        mode = table.concat(sizes, '+')
    end

    return mode, sizes
end

groups.parse = function(input, maximum, validate, offset)
    if type(input) ~= 'string' then
        return nil
    end

    local words = {}
    for word in input:gmatch('%S+') do
        table.insert(words, word)
    end

    if #words < 3 or #words % 2 ~= 1 or #words > maximum * 2 + 1 then
        return nil
    end

    local mode = groups.layout(words[1], (#words - 1) / 2 + (offset or 0))
    if not mode then
        return nil
    end

    local predicates = {}
    for index = 2, #words, 2 do
        local condition = tonumber(words[index])
        local argument = tonumber(words[index + 1])
        if
            not words[index]:match('^%d+$') or not words[index + 1]:match('^%d+$') or
            not validate(condition, argument)
        then
            return nil
        end

        table.insert(predicates, { condition, argument })
    end

    return mode, predicates
end

groups.write = function(player, prefix, mode, predicates)
    local saved = 0
    if predicates and #predicates > 0 then
        if mode == 'all' or mode == 'any' then
            saved = mode == 'any' and 2 or 1
        else
            for size in mode:gmatch('[1-8]') do
                saved = saved * 9 + tonumber(size)
            end

            saved = saved + 2
        end
    end

    player:setVolatileCharVar(string.format('%sMode', prefix), saved)
    for index = 1, 8 do
        local predicate = predicates and predicates[index]
        local value = predicate and 1 + predicate[1] * 4096 + predicate[2] or 0
        player:setVolatileCharVar(string.format('%sP%d', prefix, index), value)
    end
end

groups.read = function(player, prefix, offset)
    local saved = player:getCharVar(string.format('%sMode', prefix))
    if saved == 0 then
        return 'all', {}
    end

    local predicates = {}
    for index = 1, 8 do
        local value = player:getCharVar(string.format('%sP%d', prefix, index))
        if value == 0 then
            break
        end

        value = value - 1
        table.insert(predicates, { math.floor(value / 4096), value % 4096 })
    end

    local mode = saved == 2 and 'any' or 'all'
    if saved > 2 then
        local sizes = {}
        saved = saved - 2
        while saved > 0 do
            table.insert(sizes, 1, saved % 9)
            saved = math.floor(saved / 9)
        end

        mode = table.concat(sizes, '+')
    end

    mode = groups.layout(mode, #predicates + (offset or 0))
    if not mode then
        return 'all', {}
    end

    return mode, predicates
end

groups.serialize = function(predicates)
    local result = {}
    for _, predicate in ipairs(predicates) do
        table.insert(result, string.format('%d,%d', predicate[1], predicate[2]))
    end

    return #result > 0 and table.concat(result, ';') or '-'
end

groups.native = function(mode, predicates)
    local canonical, sizes = groups.layout(mode, #predicates)
    if not canonical then
        return nil
    end

    if #predicates == 1 then
        return predicates[1]
    end

    local result = {}
    local index = 1
    for _, size in ipairs(sizes) do
        if size == 1 then
            table.insert(result, predicates[index])
        else
            local alternatives = {}
            for position = index, index + size - 1 do
                table.insert(alternatives, predicates[position])
            end

            table.insert(result, ai.logic.OR(unpack(alternatives)))
        end

        index = index + size
    end

    return result
end

groups.fromNative = function(conditions)
    if type(conditions) ~= 'table' then
        return nil, {}
    end

    if type(conditions[1]) == 'number' then
        if type(conditions[2]) ~= 'number' then
            return nil, {}
        end

        return 'all', { conditions }
    end

    local sizes = {}
    local predicates = {}
    local native = conditions.conditions and { conditions } or conditions
    for _, group in ipairs(native) do
        if type(group) ~= 'table' then
            return nil, {}
        end

        if group.conditions then
            if
                type(group.conditions) ~= 'table' or
                (group.logic ~= nil and group.logic ~= ai.logic.AND and group.logic ~= ai.logic.OR.value)
            then
                return nil, {}
            end

            if group.logic == ai.logic.OR.value then
                table.insert(sizes, #group.conditions)
            else
                for _ = 1, #group.conditions do
                    table.insert(sizes, 1)
                end
            end

            for _, predicate in ipairs(group.conditions) do
                table.insert(predicates, predicate)
            end
        else
            table.insert(sizes, 1)
            table.insert(predicates, group)
        end
    end

    for _, predicate in ipairs(predicates) do
        if
            type(predicate) ~= 'table' or
            type(predicate[1]) ~= 'number' or type(predicate[2]) ~= 'number'
        then
            return nil, {}
        end
    end

    local mode = groups.layout(table.concat(sizes, '+'), #predicates)
    return mode, predicates
end

return groups
