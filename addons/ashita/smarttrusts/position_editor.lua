local imgui = require('imgui')
local editor = {}

-- Order of values and override bits in the TRUSTPOS reply. Choices come from the server.
local keys = { 'trigger', 'leash', 'place', 'side', 'range', 'buffer', 'spread', 'blocked' }
local state = {}

local function send(operation, args)
    state.pending = operation
    state.sent = ashita.time.get_tick64()
    state.message = 'Waiting for server...'
    AshitaCore:GetChatManager():QueueCommand(1, string.format('/say !trust %d position %s', state.index, args))
end

editor.close = function()
    state = {}
end

editor.handleMessage = function(message)
    if not state.pending then
        return false
    end

    local err = message:match('^TRUSTERR|position|(.+)$')
    if err then
        state.pending = nil
        state.message = err
        return true
    end

    local id, key, label, pairsText = message:match('^TRUSTOPT|(%d+)|(%a+)|([^|]+)|(.+)$')
    if state.pending == 'open' and tonumber(id) == state.index then
        local field = { label = label, values = {}, names = {} }
        for value, name in pairsText:gmatch('([%w]+)=([^,]+)') do
            table.insert(field.values, value)
            field.names[value] = name
        end

        state.fields[key] = field
        return true
    end

    if state.pending == 'export' then
        local index, args = message:match('^!trust (%d+) position (.+)$')
        if tonumber(index) == state.index then
            table.insert(state.export, message)
            if args:match('^set ') then
                state.pending = nil
                state.message = 'Exported to chat. The set command reconstructs all fields.'
            end
        end

        return false
    end

    local index, base, mask, text = message:match('^TRUSTPOS|(%d+)|(%a+)|(%d+)|(.+)$')
    if
        tonumber(index) ~= state.index or not state.fields.base or
        not state.fields.base.names[base]
    then
        return false
    end

    local values = {}
    for value in text:gmatch('%S+') do
        local fieldKey = keys[#values + 1]
        if not state.fields[fieldKey] or not state.fields[fieldKey].names[value] then
            return false
        end

        table.insert(values, value)
    end

    if #values ~= #keys then
        return false
    end

    state.message = state.pending == 'open' and 'Loaded from server.' or 'Saved. Resummon to apply positioning.'
    state.pending = nil
    state.base = base
    state.mask = tonumber(mask)
    state.saved = values
    state.draft = { unpack(values) }
    state.blank = false
    state.export = {}
    return true
end

local function choose(label, field, current)
    local chosen = current
    if imgui.BeginCombo(label, field.names[current] or 'Choose...') then
        for _, value in ipairs(field.values) do
            if imgui.Selectable(field.names[value], current == value) then
                chosen = value
            end
        end

        imgui.EndCombo()
    end

    return chosen
end

editor.render = function(index, readOnly)
    if not state.index then
        if imgui.Button('Combat positioning') then
            state = { index = index, fields = {}, export = {} }
            send('open', 'open')
        end

        return
    end

    if imgui.Button('Close positioning') then
        editor.close()
        return
    end

    if state.pending and ashita.time.get_tick64() - state.sent >= 8000 then
        state.pending = nil
        state.message = 'Request timed out. Reload positioning to check the server state.'
    end

    if not state.pending and imgui.Button('Reload positioning') then
        state.fields = {}
        state.saved = nil
        send('open', 'open')
    end

    if state.saved and not state.pending then
        local changes = {}
        local complete = true
        local overrides = {}
        for i, key in ipairs(keys) do
            if bit.band(state.mask, bit.lshift(1, i - 1)) ~= 0 then
                table.insert(overrides, state.fields[key].label)
            end
        end

        if readOnly then
            imgui.TextUnformatted('Full server stock behavior')
        else
            local base = choose('Position preset', state.fields.base, state.base)
            if base ~= state.base then
                send('preset', base)
                return
            end

            if #overrides > 0 then
                imgui.TextWrapped(string.format('Personal changes: %s', table.concat(overrides, ', ')))
                if imgui.Button('Restore preset defaults') then
                    send('preset', state.base)
                    return
                end
            end

            if imgui.Button('Build from blank fields') then
                state.draft = {}
                state.blank = true
            end
        end

        for i, key in ipairs(keys) do
            local field = state.fields[key]
            if readOnly then
                imgui.TextUnformatted(string.format('%s: %s', field.label, field.names[state.saved[i]]))
            else
                state.draft[i] = choose(field.label, field, state.draft[i])
                if not state.draft[i] then
                    complete = false
                elseif state.blank or state.draft[i] ~= state.saved[i] then
                    table.insert(changes, string.format('%s %s', key, state.draft[i]))
                end
            end
        end

        if complete then
            local values = state.draft
            local destination = 'Stay in melee range.'
            if values[3] == 'ring' then
                destination = string.format('Aim for %s yalms from the enemy.', values[5])
            elseif values[3] == 'flank' then
                local side = state.fields.side.names[values[4]]
                destination = string.format('%s. Aim to keep allies within %d yalms.', side, 15 - tonumber(values[6]))
            end

            if values[1] == 'leash' then
                imgui.TextWrapped(string.format('Reposition when the summoner or enemy is more than %s yalms away. %s', values[2], destination))
            else
                imgui.TextWrapped(destination)
            end
        end

        if not readOnly and complete and #changes > 0 and imgui.Button('Save positioning') then
            send('save', string.format('set %s', table.concat(changes, ' ')))
            return
        end

        if not readOnly and not state.blank and #changes == 0 then
            for i, key in ipairs(keys) do
                if
                    bit.band(state.mask, bit.lshift(1, i - 1)) ~= 0 and
                    imgui.SmallButton(string.format('Reset %s', state.fields[key].label))
                then
                    send('reset', string.format('reset %s', key))
                    return
                end
            end
        end

        if imgui.Button('Export saved positioning') then
            state.export = {}
            send('export', 'export')
        end

        for _, line in ipairs(state.export) do
            imgui.TextWrapped(line)
        end
    end

    imgui.TextWrapped(state.message or '')
end

return editor
