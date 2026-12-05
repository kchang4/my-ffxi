local imgui = require('imgui')
local groups = {}
local limit = 4

function groups.copy(group)
    local result = { mode = group.mode }
    for i, pair in ipairs(group) do
        result[i] = { pair[1], pair[2] }
    end

    return result
end

function groups.parse(mode, encoded)
    if mode ~= 'all' and mode ~= 'any' then
        return nil
    end

    local result = { mode = mode }
    for token in string.format('%s;', encoded):gmatch('(.-);') do
        local id, value = token:match('^(%d+),(%d+)$')
        if not id or #result == limit then
            return nil
        end

        table.insert(result, { tonumber(id), tonumber(value) })
    end

    if #result == 1 then
        result.mode = 'all'
    end

    return result
end

function groups.encode(group, first, pairSeparator, listSeparator)
    local pairs = {}
    for i = first, #group do
        table.insert(pairs, string.format('%d%s%d', group[i][1], pairSeparator, group[i][2]))
    end

    return table.concat(pairs, listSeparator)
end

function groups.equal(left, right)
    if not left or not right then
        return left == right
    end

    return left.mode == right.mode and groups.encode(left, 1, ',', ';') == groups.encode(right, 1, ',', ';')
end

function groups.render(group, renderPair, changed)
    if #group > 1 then
        local labels = { all = 'All conditions', any = 'Any condition' }
        if imgui.BeginCombo('Match', labels[group.mode]) then
            for _, mode in ipairs({ 'all', 'any' }) do
                if imgui.Selectable(labels[mode], group.mode == mode) then
                    group.mode = mode
                    changed()
                end
            end

            imgui.EndCombo()
        end
    end

    local remove
    for i, pair in ipairs(group) do
        imgui.PushID(i)
        if i > 1 then
            imgui.TextUnformatted(group.mode == 'all' and 'AND' or 'OR')
        end

        renderPair(pair)
        if #group > 1 and imgui.Button('Remove condition') then
            remove = i
        end

        imgui.PopID()
    end

    if remove then
        table.remove(group, remove)
        if #group == 1 then
            group.mode = 'all'
        end

        changed()
    end

    if #group < limit and imgui.Button('Add condition') then
        table.insert(group, { -1, 0 })
        changed()
    end
end

return groups
