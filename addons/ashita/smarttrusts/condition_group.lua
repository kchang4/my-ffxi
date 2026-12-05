local imgui = require('imgui')
local groups = {}
local limit = 8

-- All groups must pass. Within each group one matching condition is sufficient.
local function groupSizes(mode, count)
    if mode == 'any' then
        return { count }
    end

    local sizes = {}
    if mode == 'all' then
        for i = 1, count do
            sizes[i] = 1
        end

        return sizes
    end

    local total = 0
    for token in string.format('%s+', mode):gmatch('(.-)%+') do
        if not token:match('^[1-8]$') then
            return nil
        end

        local size = tonumber(token)
        total = total + size
        table.insert(sizes, size)
    end

    if total == count and #sizes > 0 then
        return sizes
    end
end

local function setSizes(group, sizes)
    if #sizes == #group then
        group.mode = 'all'
    elseif #sizes == 1 then
        group.mode = 'any'
    else
        group.mode = table.concat(sizes, '+')
    end
end

function groups.copy(group)
    local result = { mode = group.mode }
    for i, pair in ipairs(group) do
        result[i] = { pair[1], pair[2] }
    end

    return result
end

function groups.parse(mode, encoded)
    local result = { mode = mode }
    for token in string.format('%s;', encoded):gmatch('(.-);') do
        local id, value = token:match('^(%d+),(%d+)$')
        if not id or #result == limit then
            return nil
        end

        table.insert(result, { tonumber(id), tonumber(value) })
    end

    local sizes = groupSizes(mode, #result)
    if not sizes then
        return nil
    end

    setSizes(result, sizes)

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

function groups.describe(group, terms)
    local clauses = {}
    local first = 1
    for _, size in ipairs(groupSizes(group.mode, #group)) do
        local clause = table.concat(terms, ' OR ', first, first + size - 1)
        if size > 1 and size < #group then
            clause = string.format('(%s)', clause)
        end

        table.insert(clauses, clause)
        first = first + size
    end

    return table.concat(clauses, ' AND ')
end

local function renderRequiredGroups(group, renderPair, changed)
    local sizes = groupSizes(group.mode, #group)
    local first = 1
    local edit
    for index, size in ipairs(sizes) do
        local last = first + size - 1
        imgui.PushID(index)
        if index > 1 then
            imgui.TextUnformatted('AND')
        end

        imgui.TextUnformatted(string.format('Required group %d', index))
        imgui.Indent()
        for i = first, last do
            imgui.PushID(i)
            if i > first then
                imgui.TextUnformatted('OR')
            end

            renderPair(group[i])
            if size > 1 and imgui.Button('Remove condition') then
                edit = { index = index, at = i, remove = 1 }
            end

            imgui.PopID()
        end

        if #group < limit and imgui.Button('Add alternative') then
            edit = { index = index, at = last + 1 }
        end

        if #sizes > 1 and imgui.Button('Remove group') then
            edit = { index = index, at = first, remove = size }
        end

        imgui.Unindent()
        imgui.PopID()
        first = last + 1
    end

    if #group < limit and imgui.Button('Add required group') then
        edit = { index = #sizes + 1, at = #group + 1 }
    end

    if edit then
        if edit.remove then
            for _ = 1, edit.remove do
                table.remove(group, edit.at)
            end

            sizes[edit.index] = sizes[edit.index] - edit.remove
            if sizes[edit.index] == 0 then
                table.remove(sizes, edit.index)
            end
        else
            table.insert(group, edit.at, { -1, 0 })
            sizes[edit.index] = (sizes[edit.index] or 0) + 1
        end

        setSizes(group, sizes)
        changed()
    end
end

function groups.render(group, renderPair, changed)
    local labels = { all = 'All conditions', any = 'Any condition', grouped = 'Required groups' }
    local selected = (group.editGroups or not labels[group.mode]) and 'grouped' or group.mode
    if imgui.BeginCombo('Match', labels[selected]) then
        for _, mode in ipairs({ 'all', 'any', 'grouped' }) do
            if
                (#group > 1 or mode ~= 'any') and
                imgui.Selectable(labels[mode], mode == selected)
            then
                group.editGroups = mode == 'grouped'
                if not group.editGroups then
                    group.mode = #group == 1 and 'all' or mode
                end

                selected = mode
                changed()
            end
        end

        imgui.EndCombo()
    end

    if selected == 'grouped' then
        renderRequiredGroups(group, renderPair, changed)
        return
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
