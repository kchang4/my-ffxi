addon.name = 'smarttrusts'
addon.author = 'Smart Trusts'
addon.version = '0.1.0'
addon.desc = 'Configure and command Valaineral and Kupipi.'

require('common')
local imgui = require('imgui')
local kupipiEditor = require('kupipi_editor')
local valaineralAbilities = require('valaineral_abilities')
local positionEditor = require('position_editor')
local editors = { valaineral = valaineralAbilities, kupipi = kupipiEditor }
local roster = {}
local trustChoices = ''
local selected = { 0 }
local opened = { false }
local fields =
{
    { label = 'Group attack', values = { 'on', 'off' }, choices = 'Join\0Skip\0\0' },
    { label = 'Pull opener', values = { 'melee', 'job' } },
    { label = 'Party cures', values = { 'default', 'early', 'late' }, choices = 'Default\0Earlier\0Later\0\0' },
}

local character
local draft
local behavior
local reopenEditor = false
local gambits
local pending
local sentAt
local status = ''

local function request(operation, slot, active)
    if
        operation == 'load' or operation == 'list' or
        operation == 'stock' or operation == 'custom'
    then
        positionEditor.close()
    end

    local current = roster[selected[1] + 1]
    local command = '/say !trust list'
    if operation ~= 'list' then
        if not current then
            return
        end

        command = string.format('/say !trust %d show', current.index)
    end

    if operation == 'stock' or operation == 'custom' then
        command = string.format('/say !trust %d %s', current.index, operation)
    elseif operation == 'save' then
        local values = {}
        for i, field in ipairs(fields) do
            values[i] = field.values[draft[i][1] + 1]
        end

        command = string.format('/say !trust %d config %s', current.index, table.concat(values, ' '))
    elseif operation == 'rules' then
        gambits = {}
        command = string.format('/say !trust %d rules', current.index)
    elseif operation == 'restore' then
        command = string.format('/say !trust %d restore %d', current.index, slot)
    elseif operation == 'rule' then
        command = string.format('/say !trust %d rule %d %s', current.index, slot, active and 'on' or 'off')
    end

    pending = operation
    sentAt = ashita.time.get_tick64()
    status = 'Waiting for server...'
    AshitaCore:GetChatManager():QueueCommand(1, command)
end

ashita.events.register('command', 'smarttrusts_command', function(e)
    if e.command:lower():match('^/smarttrusts%s*$') then
        e.blocked = true
        opened[1] = not opened[1]
        if not opened[1] then
            kupipiEditor.closeWindow()
            valaineralAbilities.closeWindow()
            positionEditor.close()
        end

        character = nil
    end
end)

-- LSB chat packets carry the channel at offset 4 and message at offset 23.
ashita.events.register('packet_in', 'smarttrusts_response', function(e)
    if e.id ~= 0x017 or not opened[1] or e.data:byte(5) ~= 29 then
        return
    end

    local message = e.data:sub(24):match('^[^%z]*')
    local directory = message:match('^TRUSTLIST|(.+)$')
    if directory and pending == 'list' then
        local entries, labels, seen = {}, {}, {}
        local index = 0
        for display in (directory .. ','):gmatch('(.-),') do
            index = index + 1
            local name = display:lower()
            if name == '' or seen[name] then
                return
            end

            seen[name] = true
            if editors[name] then
                table.insert(entries, { index = index, name = name, editor = editors[name] })
                table.insert(labels, string.format('%d - %s', index, display))
            end
        end

        roster = entries
        trustChoices = table.concat(labels, '\0') .. '\0\0'
        selected[1] = 0
        pending = nil
        e.blocked = true
        if #roster > 0 then
            request('load')
        else
            status = 'The server listed no Trusts supported by this addon.'
        end

        return
    end

    if positionEditor.handleMessage(message) then
        e.blocked = true
        return
    end

    local kupipiHandled = kupipiEditor.handleMessage(message)
    local abilityHandled = valaineralAbilities.handleMessage(message)
    if kupipiHandled or abilityHandled then
        e.blocked = true
        return
    end

    local result = message:match('^TRUSTOK|%a+|(.+)$')
    if result then
        status = result
        e.blocked = true
        return
    end

    local err = message:match('^TRUSTERR|(.+)$')
    if err then
        local code, detail = err:match('^(%w+)|(.+)$')
        if code == 'book' or code == 'ability' or code == 'abilities' then
            return
        end

        status = detail or err
        if
            not code or
            code == 'disabled' or
            code == 'config' or
            code == 'syntax' or
            code == 'trust'
        then
            pending = nil
        end

        e.blocked = true
        return
    end

    local current = roster[selected[1] + 1]
    if not pending or not current then
        return
    end

    if pending == 'rules' or pending == 'rule' or pending == 'restore' then
        local index, count, entries = message:match('^TRUSTRULES|(%d+)|(%d+)(|.+)$')
        count = tonumber(count)
        if tonumber(index) ~= current.index or not count or count < 1 or count > 31 then
            return
        end

        for slot, active, label in entries:gmatch('|(%d+),([01]),([^|]+)') do
            slot = tonumber(slot)
            if slot >= 1 and slot <= count then
                gambits[slot] = { label = label, active = active == '1' }
            end
        end

        e.blocked = true
        for i = 1, count do
            if not gambits[i] then
                return
            end
        end

        status = pending ~= 'rules' and 'Gambit saved. Takes effect on next summon.' or 'Gambits in evaluation order.'
        pending = nil
        return
    end

    local index, join, pull, cure, distance, mode = message:match('^TRUSTCFG|(%d+)|(%a+)|(%a+)|(%a+)|(%a+)|(%a+)$')
    if tonumber(index) ~= current.index then
        return
    end

    local received = { join, pull, cure, distance }
    local resolved = {}
    for i, field in ipairs(fields) do
        for j, value in ipairs(field.values) do
            if received[i] == value then
                resolved[i] = { j - 1 }
                break
            end
        end

        if not resolved[i] then
            return
        end
    end

    if mode ~= 'stock' and mode ~= 'custom' then
        return
    end

    if mode == 'stock' then
        current.editor.closeWindow()
    elseif reopenEditor then
        current.editor.openWindow(current.index)
    end

    reopenEditor = false

    behavior = mode
    draft = resolved
    status = pending == 'save' and 'Saved. Resummon for cure changes.' or 'Loaded from server.'
    pending = nil
    e.blocked = true
end)

ashita.events.register('d3d_present', 'smarttrusts_window', function()
    if not opened[1] then
        if kupipiEditor.isOpen() then
            kupipiEditor.closeWindow()
        end

        if valaineralAbilities.isOpen() then
            valaineralAbilities.closeWindow()
        end

        return
    end

    local player = AshitaCore:GetMemoryManager():GetPlayer()
    local party = AshitaCore:GetMemoryManager():GetParty()
    local playerId = party:GetMemberServerId(0)
    local playerName = party:GetMemberName(0) or ''
    local zone = party:GetMemberZone(0) or 0
    local loggedIn = player:GetLoginStatus() == 2 and playerId ~= 0 and playerName ~= ''

    local characterKey = string.format('%d:%s:%d:%s', playerId, playerName, zone, tostring(loggedIn))
    if character ~= characterKey then
        character = characterKey
        roster = {}
        reopenEditor = false
        kupipiEditor.closeWindow()
        valaineralAbilities.closeWindow()
        draft = nil
        gambits = nil
        pending = nil
        status = 'Log in to load your Trust profiles.'
        if loggedIn then
            request('list')
        end
    end

    kupipiEditor.setContext(playerId, playerName, zone, loggedIn)
    valaineralAbilities.setContext(playerId, playerName, zone, loggedIn)

    if pending and ashita.time.get_tick64() - sentAt >= 8000 then
        pending = nil
        draft = nil
        gambits = nil
        status = 'No server reply. Refresh to read the saved profile.'
    end

    if imgui.Begin('Smart Trusts', opened, ImGuiWindowFlags_AlwaysAutoResize) then
        local current = roster[selected[1] + 1]
        if loggedIn and current then
            if not pending and imgui.Combo('Trust', selected, trustChoices) then
                current = roster[selected[1] + 1]
                reopenEditor = kupipiEditor.isOpen() or valaineralAbilities.isOpen()
                kupipiEditor.closeWindow()
                valaineralAbilities.closeWindow()
                draft = nil
                gambits = nil
                request('load')
            end

            if draft and not pending then
                if behavior == 'stock' then
                    imgui.TextWrapped('Server stock behavior. Resummon to apply combat changes.')
                    if imgui.Button('Use saved behavior') then
                        request('custom')
                    end
                else
                    if imgui.Button('Use full server stock behavior') then
                        current.editor.closeWindow()
                        gambits = nil
                        request('stock')
                    end
                end
            end

            if draft and not pending and behavior == 'custom' then
                for i, field in ipairs(fields) do
                    local choices = field.choices
                    if not choices then
                        choices = current.name == 'valaineral' and 'Melee\0Provoke\0\0' or 'Melee\0Slow\0\0'
                    end

                    if imgui.Combo(field.label, draft[i], choices) then
                        status = 'Unsaved changes.'
                    end
                end

                if imgui.Button('Save profile') then
                    request('save')
                end

                imgui.SameLine()
            end

            if not pending and imgui.Button('Refresh') then
                draft = nil
                gambits = nil
                request('load')
            end

            if draft and not pending then
                if not gambits then
                    local label = behavior == 'stock' and 'View stock priorities' or 'Enable or disable stock rules'
                    if imgui.Button(label) then
                        request('rules')
                    end
                else
                    if imgui.Button('Hide stock rules') then
                        gambits = nil
                    else
                        imgui.BeginChild('Gambit list', { 300, 190 }, true)
                        for i, rule in ipairs(gambits) do
                            if behavior == 'stock' then
                                imgui.Text(string.format('%d. %s', i, rule.label))
                            else
                                local active = { rule.active }
                                if imgui.Checkbox(rule.label, active) then
                                    request('rule', i, active[1])
                                    break
                                end

                                imgui.SameLine()
                                if imgui.SmallButton(string.format('Restore##stock%d', i)) then
                                    current.editor.closeWindow()
                                    request('restore', i)
                                    break
                                end
                            end
                        end

                        imgui.EndChild()
                    end
                end
            end

            if draft and not pending then
                positionEditor.render(current.index, behavior == 'stock')
            end

            local editor = current.editor
            if
                draft and behavior == 'custom' and not pending and
                not editor.isOpen() and imgui.Button('Edit gambits')
            then
                editor.openWindow(current.index)
            end

            imgui.Separator()
            if imgui.Button('Attack target') then
                AshitaCore:GetChatManager():QueueCommand(1, '/say !trust attack <t>')
            end

            imgui.SameLine()
            if imgui.Button('Stop all') then
                AshitaCore:GetChatManager():QueueCommand(1, '/say !trust stop')
            end

            if imgui.Button(string.format('Pull with %s', current.name)) then
                AshitaCore:GetChatManager():QueueCommand(1, string.format('/say !trust %d pull <t>', current.index))
            end
        elseif loggedIn and not pending and imgui.Button('Refresh Trust list') then
            request('list')
        end

        imgui.TextUnformatted(status)
    end

    imgui.End()
    local current = roster[selected[1] + 1]
    if current then
        if opened[1] then
            current.editor.render()
        elseif current.editor.isOpen() then
            current.editor.closeWindow()
        end
    end
end)
