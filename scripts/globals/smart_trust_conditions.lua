-----------------------------------
-- Flat condition groups stored in bounded integer character variables.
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

groups.parse = function(input, maximum, validate)
    local words = {}
    for word in input:gmatch('%S+') do
        table.insert(words, word)
    end

    local mode = words[1]
    if
        (mode ~= 'all' and mode ~= 'any') or
        #words < 3 or #words % 2 ~= 1 or #words > maximum * 2 + 1
    then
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
    local hasPredicates = predicates and #predicates > 0
    player:setVolatileCharVar(string.format('%sMode', prefix), hasPredicates and (mode == 'any' and 2 or 1) or 0)
    for index = 1, 4 do
        local predicate = predicates and predicates[index]
        local value = predicate and 1 + predicate[1] * 4096 + predicate[2] or 0
        player:setVolatileCharVar(string.format('%sP%d', prefix, index), value)
    end
end

groups.read = function(player, prefix)
    local saved = player:getCharVar(string.format('%sMode', prefix))
    if saved == 0 then
        return 'all', {}
    end

    local predicates = {}
    for index = 1, 4 do
        local value = player:getCharVar(string.format('%sP%d', prefix, index))
        if value == 0 then
            break
        end

        value = value - 1
        table.insert(predicates, { math.floor(value / 4096), value % 4096 })
    end

    return saved == 2 and 'any' or 'all', predicates
end

groups.serialize = function(predicates)
    local result = {}
    for _, predicate in ipairs(predicates) do
        table.insert(result, string.format('%d,%d', predicate[1], predicate[2]))
    end

    return #result > 0 and table.concat(result, ';') or '-'
end

groups.native = function(mode, predicates)
    if #predicates == 1 then
        return predicates[1]
    end

    if mode == 'any' then
        return { ai.logic.OR(unpack(predicates)) }
    end

    return predicates
end

return groups
