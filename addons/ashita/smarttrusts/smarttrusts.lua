addon.name = 'smarttrusts'
addon.author = 'Smart Trusts'
addon.version = '0.1.0'
addon.desc = 'Configure and command Valaineral and Kupipi.'

require('common')
local imgui = require('imgui')
local kupipiEditor = require('kupipi_editor')
local valaineralAbilities = require('valaineral_abilities')
local editors = { valaineralAbilities, kupipiEditor }
local names = { 'valaineral', 'kupipi' }
local selected = { 0 }
local opened = { false }
local fields =
{
    { label = 'Group attack', values = { 'on', 'off' }, choices = 'Join\0Skip\0\0' },
    { label = 'Pull opener', values = { 'melee', 'job' } },
    { label = 'Party cures', values = { 'default', 'early', 'late' }, choices = 'Default\0Earlier\0Later\0\0' },
    { label = 'Fight distance', values = { 'default', 'melee', 'ranged' }, choices = 'Default\0Melee\0Ranged\0\0' },
}

local character
local draft
local gambits
local pending
local sentAt
local status = ''

local function request(operation, slot, active)
    local name = names[selected[1] + 1]
    local command = string.format('/say !trust show %s', name)
    if operation == 'save' then
        local values = {}
        for i, field in ipairs(fields) do
            values[i] = field.values[draft[i][1] + 1]
        end

        command = string.format('/say !trust config %s %s', name, table.concat(values, ' '))
    elseif operation == 'rules' then
        gambits = {}
        command = string.format('/say !trust rules %s', name)
    elseif operation == 'rule' then
        command = string.format('/say !trust rule %s %d %s', name, slot, active and 'on' or 'off')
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

    if not pending then
        return
    end

    if pending == 'rules' or pending == 'rule' then
        local name, count, entries = message:match('^TRUSTRULES|(%a+)|(%d+)(|.+)$')
        count = tonumber(count)
        if name ~= names[selected[1] + 1] or not count or count < 1 or count > 31 then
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

        status = pending == 'rule' and 'Gambit saved. Takes effect on next summon.' or 'Gambits in evaluation order.'
        pending = nil
        return
    end

    local name, join, pull, cure, distance = message:match('^TRUSTCFG|(%a+)|(%a+)|(%a+)|(%a+)|(%a+)$')
    if name ~= names[selected[1] + 1] then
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

    draft = resolved
    status = pending == 'save' and 'Saved. Resummon for cure and distance changes.' or 'Loaded from server.'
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
    kupipiEditor.setContext(playerId, playerName, zone, loggedIn)
    valaineralAbilities.setContext(playerId, playerName, zone, loggedIn)

    local characterKey = string.format('%d:%s', playerId, playerName)
    if character ~= characterKey then
        character = characterKey
        draft = nil
        gambits = nil
        pending = nil
        status = 'Log in to load your Trust profiles.'
        if loggedIn then
            request('load')
        end
    end

    if pending and ashita.time.get_tick64() - sentAt >= 8000 then
        pending = nil
        draft = nil
        gambits = nil
        status = 'No server reply. Refresh to read the saved profile.'
    end

    if imgui.Begin('Smart Trusts', opened, ImGuiWindowFlags_AlwaysAutoResize) then
        if loggedIn then
            if not pending and imgui.Combo('Trust', selected, 'Valaineral\0Kupipi\0\0') then
                local wasEditing = kupipiEditor.isOpen() or valaineralAbilities.isOpen()
                kupipiEditor.closeWindow()
                valaineralAbilities.closeWindow()
                draft = nil
                gambits = nil
                request('load')
                if wasEditing then
                    editors[selected[1] + 1].openWindow()
                end
            end

            if draft and not pending then
                for i, field in ipairs(fields) do
                    local choices = field.choices
                    if not choices then
                        choices = selected[1] == 0 and 'Melee\0Provoke\0\0' or 'Melee\0Slow\0\0'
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
                    if imgui.Button('Enable or disable stock rules') then
                        request('rules')
                    end
                else
                    if imgui.Button('Hide stock rules') then
                        gambits = nil
                    else
                        imgui.BeginChild('Gambit list', { 300, 190 }, true)
                        for i, rule in ipairs(gambits) do
                            local active = { rule.active }
                            if imgui.Checkbox(rule.label, active) then
                                request('rule', i, active[1])
                                break
                            end
                        end

                        imgui.EndChild()
                    end
                end
            end

            local editor = editors[selected[1] + 1]
            if not pending and not editor.isOpen() and imgui.Button('Edit gambits') then
                editor.openWindow()
            end

            imgui.Separator()
            if imgui.Button('Attack target') then
                AshitaCore:GetChatManager():QueueCommand(1, '/say !trust attack <t>')
            end

            imgui.SameLine()
            if imgui.Button('Stop all') then
                AshitaCore:GetChatManager():QueueCommand(1, '/say !trust stop')
            end

            if imgui.Button(string.format('Pull with %s', names[selected[1] + 1])) then
                AshitaCore:GetChatManager():QueueCommand(1, string.format('/say !trust %s pull <t>', names[selected[1] + 1]))
            end
        end

        imgui.TextUnformatted(status)
    end

    imgui.End()
    local editor = editors[selected[1] + 1]
    if opened[1] then
        editor.render()
    elseif editor.isOpen() then
        editor.closeWindow()
    end
end)
