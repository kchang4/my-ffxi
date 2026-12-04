local imgui = require('imgui')

local firstSlot = 2
local lastSlot = 11
local requestTimeout = 8000

local state =
{
    opened = { false },
    selectedSlot = { firstSlot },
    choice = { 0 },
    context = nil,
    pending = nil,
    options = {},
    rows = {},
    dirty = false,
    status = 'Open this window to load Valaineral job ability rows.',
}

local function getTick()
    return ashita.time.get_tick64()
end

local function clearData()
    state.pending = nil
    state.options = {}
    state.rows = {}
    state.choice[1] = 0
    state.dirty = false
end

local function queueCommand(operation, slot, option)
    local command
    if operation == 'abilities' then
        command = string.format('/say !trust abilities valaineral %d', slot)
    else
        command = string.format('/say !trust ability valaineral %d %d', slot, option)
    end

    state.pending =
    {
        operation = operation,
        slot = slot,
        option = option,
        sentAt = getTick(),
    }
    state.status = string.format('Loading Valaineral priority %02d...', slot)
    AshitaCore:GetChatManager():QueueCommand(1, command)
end

local function getOption(slot, optionId)
    local entries = state.options[slot]
    if not entries then
        return nil
    end

    return entries[optionId]
end

local function sortedOptions(slot)
    local result = {}
    for _, entry in pairs(state.options[slot] or {}) do
        result[#result + 1] = entry
    end

    table.sort(result, function(left, right)
        if left.minLevel == right.minLevel then
            return left.id < right.id
        end

        return left.minLevel < right.minLevel
    end)

    return result
end

local function loadRow(slot)
    local row = state.rows[slot]
    if not row then
        state.choice[1] = 0
        state.dirty = false
        return
    end

    state.choice[1] = row.savedOption ~= 0 and row.savedOption or row.defaultOption
    state.dirty = false
    if row.savedOption == 0 then
        state.status = string.format('Priority %02d uses its stock job ability: %s.', slot, row.condition)
    else
        local saved = getOption(slot, row.savedOption)
        local name = saved and saved.label or string.format('option %d', row.savedOption)
        state.status = string.format('Priority %02d uses the saved job ability %s.', slot, name)
    end
end

local function requestSlot(slot)
    if state.pending or not state.context or not state.context.loggedIn then
        return
    end

    state.selectedSlot[1] = slot
    state.options[slot] = nil
    queueCommand('abilities', slot)
end

local function optionLabel(option)
    return string.format('%s (Lv. %d)', option.label, option.minLevel)
end

local function rowLevelRequired(slot)
    local row = state.rows[slot]
    if not row then
        return nil
    end

    local stock = getOption(slot, row.defaultOption)
    return stock and stock.minLevel or nil
end

local function optionDisabledReason(slot, option, row)
    local required = rowLevelRequired(slot)
    if required and row.level < required then
        return string.format('This priority is locked until level %d; Valaineral is level %d.', required, row.level)
    end

    if option.minLevel > row.level then
        return string.format('Requires level %d; Valaineral is level %d.', option.minLevel, row.level)
    end

    return ''
end

local function makeSlotLabel(slot)
    local row = state.rows[slot]
    if not row then
        return string.format('Priority %02d - not loaded', slot)
    end

    return string.format('Priority %02d - %s', slot, row.condition)
end

local function renderSlotSelector()
    local slot = state.selectedSlot[1]
    if not imgui.BeginCombo('Priority slot', makeSlotLabel(slot)) then
        return
    end

    for index = firstSlot, lastSlot do
        imgui.PushID(index)
        if imgui.Selectable(makeSlotLabel(index), index == slot) then
            state.selectedSlot[1] = index
            if state.rows[index] then
                loadRow(index)
            else
                requestSlot(index)
            end
        end

        imgui.PopID()
    end

    imgui.EndCombo()
end

local function renderAbilityChoices()
    local slot = state.selectedSlot[1]
    local row = state.rows[slot]
    if not row then
        imgui.TextDisabled(string.format('Load priority %02d to view its native job ability choices.', slot))
        return
    end

    imgui.TextWrapped(string.format('IF %s. This condition stays server-defined.', row.condition))
    local currentOption = row.savedOption ~= 0 and row.savedOption or row.defaultOption
    if row.savedOption == 0 then
        local stock = getOption(slot, row.defaultOption)
        local stockName = stock and optionLabel(stock) or string.format('option %d', row.defaultOption)
        imgui.TextWrapped(string.format('Current setting: stock - %s.', stockName))
    else
        local saved = getOption(slot, row.savedOption)
        local savedName = saved and optionLabel(saved) or string.format('option %d', row.savedOption)
        imgui.TextWrapped(string.format('Current setting: custom - %s.', savedName))
    end

    local required = rowLevelRequired(slot)
    if required and row.level < required then
        imgui.TextWrapped(string.format('This rule is locked until Valaineral reaches level %d. He is currently level %d.', required, row.level))
    else
        imgui.TextWrapped(string.format('Valaineral is level %d. Choices above his level are disabled.', row.level))
    end

    local selected = getOption(slot, state.choice[1])
    local preview = selected and optionLabel(selected) or string.format('Unknown ability option %d', state.choice[1])
    if imgui.BeginCombo('THEN job ability', preview) then
        for _, option in ipairs(sortedOptions(slot)) do
            local reason = optionDisabledReason(slot, option, row)
            local enabled = reason == ''
            local label = optionLabel(option)
            if not enabled then
                label = string.format('%s (disabled)', label)
            end

            imgui.PushID(option.id)
            if not enabled then
                imgui.BeginDisabled(true)
            end

            local clicked = imgui.Selectable(label, option.id == state.choice[1])
            if not enabled then
                imgui.EndDisabled()
            end

            if clicked and enabled then
                state.choice[1] = option.id
                state.dirty = option.id ~= currentOption
                state.status = string.format('Priority %02d has an unsaved ability choice.', slot)
                imgui.PopID()
                imgui.EndCombo()
                return
            end

            if reason ~= '' then
                imgui.Indent()
                imgui.TextWrapped(reason)
                imgui.Unindent()
            end

            imgui.PopID()
        end

        imgui.EndCombo()
    end

    local chosen = getOption(slot, state.choice[1])
    local canSave = state.pending == nil and chosen ~= nil and optionDisabledReason(slot, chosen, row) == '' and state.choice[1] ~= currentOption
    imgui.BeginDisabled(not canSave)
    if imgui.Button('Save ability') then
        queueCommand('ability', slot, state.choice[1])
    end

    imgui.EndDisabled()
    imgui.SameLine()
    imgui.BeginDisabled(state.pending ~= nil or row.savedOption == 0)
    if imgui.Button('Restore stock') then
        queueCommand('ability', slot, 0)
    end

    imgui.EndDisabled()
end

local function renderContents()
    if not state.context or not state.context.loggedIn then
        imgui.TextWrapped(state.status)
        return
    end

    if state.pending and getTick() - state.pending.sentAt >= requestTimeout then
        local slot = state.pending.slot
        state.pending = nil
        state.options[slot] = nil
        state.status = 'The server did not reply. Refresh this priority to reload its choices.'
    end

    imgui.BeginDisabled(state.pending ~= nil)
    if imgui.Button('Refresh priority') then
        requestSlot(state.selectedSlot[1])
    end

    imgui.EndDisabled()
    imgui.Separator()

    imgui.BeginDisabled(state.pending ~= nil)
    renderSlotSelector()
    imgui.EndDisabled()
    imgui.Separator()
    imgui.BeginDisabled(state.pending ~= nil)
    renderAbilityChoices()
    imgui.EndDisabled()
    imgui.Separator()
    imgui.TextWrapped(state.status)
end

local editor = {}

function editor.isActive()
    return state.opened[1] and state.context ~= nil and state.context.loggedIn
end

function editor.isOpen()
    return state.opened[1]
end

function editor.setContext(playerId, playerName, zone, loggedIn)
    local context =
    {
        playerId = playerId,
        playerName = playerName,
        zone = zone,
        loggedIn = loggedIn,
    }
    local previous = state.context
    local changed = not previous or previous.playerId ~= playerId or previous.playerName ~= playerName or previous.zone ~= zone or previous.loggedIn ~= loggedIn
    if not changed then
        return
    end

    state.context = context
    clearData()
    if loggedIn and playerId ~= 0 then
        state.status = 'Character or zone changed. Reloading Valaineral job abilities...'
        if state.opened[1] then
            requestSlot(state.selectedSlot[1])
        end
    else
        state.status = 'Log in to load Valaineral job abilities.'
    end
end

function editor.openWindow()
    state.opened[1] = true
    clearData()
    requestSlot(state.selectedSlot[1])
end

function editor.closeWindow()
    state.opened[1] = false
    clearData()
    state.status = 'Open this window to load Valaineral job ability rows.'
end

function editor.handleMessage(message)
    if not editor.isActive() then
        return false
    end

    local errorCode, detail = message:match('^TRUSTERR|([^|]+)|(.+)$')
    if errorCode == 'ability' or errorCode == 'abilities' then
        if state.pending then
            state.pending = nil
            state.status = detail
        end

        return true
    end

    if message:match('^KJALIST|') then
        if not state.pending then
            return true
        end

        local name, slotText, idText, levelText, label = message:match('^KJALIST|([^|]+)|(%d+)|(%d+)|(%d+)|([^|]*)$')
        local slot = tonumber(slotText)
        local id = tonumber(idText)
        local minLevel = tonumber(levelText)
        if name ~= 'valaineral' or slot ~= state.pending.slot or not id or not minLevel then
            return true
        end

        state.options[slot] = state.options[slot] or {}
        state.options[slot][id] =
        {
            id = id,
            minLevel = minLevel,
            label = label,
        }
        return true
    end

    if message:match('^KJA|') then
        if not state.pending then
            return true
        end

        local name, slotText, levelText, savedText, defaultText, condition = message:match('^KJA|([^|]+)|(%d+)|(%d+)|(%d+)|(%d+)|([^|]*)$')
        local slot = tonumber(slotText)
        local level = tonumber(levelText)
        local savedOption = tonumber(savedText)
        local defaultOption = tonumber(defaultText)
        if
            name ~= 'valaineral' or
            slot ~= state.pending.slot or
            not level or
            not savedOption or
            not defaultOption
        then
            return true
        end

        if
            state.pending.operation == 'ability' and
            savedOption ~= state.pending.option
        then
            return true
        end

        state.rows[slot] =
        {
            level = level,
            savedOption = savedOption,
            defaultOption = defaultOption,
            condition = condition,
        }
        local operation = state.pending.operation
        state.pending = nil
        state.selectedSlot[1] = slot
        loadRow(slot)
        if operation == 'ability' then
            state.status = savedOption == 0 and string.format('Priority %02d restored to its stock ability.', slot) or string.format('Priority %02d ability saved.', slot)
        end

        return true
    end

    return false
end

function editor.render()
    if not state.opened[1] then
        return
    end

    imgui.SetNextWindowSize({ 760, 480 }, ImGuiCond_FirstUseEver)
    if imgui.Begin('Valaineral Job Abilities', state.opened) then
        renderContents()
    end

    imgui.End()
    if not state.opened[1] then
        clearData()
        state.status = 'Open this window to load Valaineral job ability rows.'
    end
end

return editor
