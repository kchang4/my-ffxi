local imgui = require('imgui')

local slotCount = 18
local requestTimeout = 8000
local maximumCatalogPage = 128
local supportedKinds = { T = true, C = true, R = true, S = true, A = true, E = true, F = true, B = true }
local kindLabels =
{
    T = 'Targets',
    C = 'Conditions',
    R = 'Reactions',
    S = 'Selectors',
    A = 'Actions',
    E = 'Status effects',
    F = 'Status flags',
    B = 'Ecosystems',
}
local argumentRanges =
{
    hp = { 0, 100 },
    mp = { 0, 100 },
    tp = { 0, 3000 },
    level = { 1, 255 },
    missing = { 1, 4095 },
    chance = { 0, 100 },
    time = { 0, 4095 },
}
local retryChoices =
{
    { 0, 'No retry' },
    { 15, '15 seconds' },
    { 30, '30 seconds' },
    { 60, '60 seconds' },
    { 120, '120 seconds' },
    { 300, '300 seconds' },
}
local categories =
{
    { 1, 'Healing and waking' },
    { 2, 'Protection' },
    { 3, 'Status removal' },
    { 4, 'Enemy debuffs' },
}

local state =
{
    opened = { false },
    selectedSlot = { 1 },
    selectedCategory = { 1 },
    context = nil,
    pending = nil,
    catalog = {},
    catalogById = {},
    catalogReady = false,
    expectedPage = nil,
    visitedPages = {},
    bookBySlot = {},
    mode = nil,
    draft = nil,
    status = 'Open this window to load Kupipi priority rules.',
}

local function getTick()
    return ashita.time.get_tick64()
end

local function getCatalogEntry(kind, id)
    local entries = state.catalogById[kind]
    if not entries then
        return nil
    end

    return entries[id]
end

local function getSortedEntries(kind)
    local entries = state.catalog[kind] or {}
    table.sort(entries, function(left, right)
        if left.id == right.id then
            return left.name < right.name
        end

        return left.id < right.id
    end)

    return entries
end

local function copyTuple(tuple)
    if not tuple then
        return nil
    end

    return
    {
        target = { tuple.target },
        condition = { tuple.condition },
        argument = { tuple.argument },
        action = { tuple.action },
        retry = { tuple.retry },
    }
end

local function tuplesMatch(left, right)
    if not left or not right then
        return left == right
    end

    return left.target == right.target and left.condition == right.condition and left.argument == right.argument and left.action == right.action and left.retry == right.retry
end

local function clearTransientState()
    state.pending = nil
    state.catalog = {}
    state.catalogById = {}
    state.catalogReady = false
    state.expectedPage = nil
    state.visitedPages = {}
    state.bookBySlot = {}
    state.mode = nil
    state.draft = nil
end

local function queueBookCommand(operation, slot, arguments)
    local suffix = arguments or ''
    local command = string.format('/say !trust book %s %d', operation, slot)
    if suffix ~= '' then
        command = string.format('%s %s', command, suffix)
    end

    state.pending =
    {
        operation = operation,
        slot = slot,
        sentAt = getTick(),
    }
    state.status = string.format('Waiting for the server to %s priority %02d...', operation, slot)
    AshitaCore:GetChatManager():QueueCommand(1, command)
end

local function startOpen(slot)
    if not state.context or not state.context.loggedIn then
        state.status = 'Log in to open the Kupipi priority book.'
        return
    end

    clearTransientState()
    state.selectedSlot[1] = slot
    state.expectedPage = 1
    state.visitedPages[1] = true
    queueBookCommand('open', slot, '1')
    state.pending.page = 1
    state.status = 'Loading the server catalog...'
end

local function requestShow(slot)
    if state.pending then
        return
    end

    queueBookCommand('show', slot)
end

local function parseTuple(value)
    if value == '-' then
        return nil, true
    end

    local target, condition, argument, action, retry = value:match('^(%d+),(%d+),(%d+),(%d+),(%d+)$')
    target = tonumber(target)
    condition = tonumber(condition)
    argument = tonumber(argument)
    action = tonumber(action)
    retry = tonumber(retry)
    if not target or not condition or not argument or not action or not retry then
        return nil, false
    end

    return
    {
        target = target,
        condition = condition,
        argument = argument,
        action = action,
        retry = retry,
    }, true
end

local function parseBook(message)
    local slotText, mode, stockText, legacyText, customText = message:match('^KUPBOOK|(%d+)|(%a+)|([^|]+)|([01])|([^|]+)$')
    local slot = tonumber(slotText)
    if
        not slot or
        slot < 1 or
        slot > slotCount or
        (mode ~= 'default' and mode ~= 'custom')
    then
        return nil, 'The server sent an invalid priority book row.'
    end

    local stock, stockValid = parseTuple(stockText)
    local custom, customValid = parseTuple(customText)
    if not stockValid or not customValid then
        return nil, 'The server sent a malformed priority tuple.'
    end

    return
    {
        slot = slot,
        mode = mode,
        stock = stock,
        legacyEnabled = legacyText == '1',
        custom = custom,
    }
end

local function loadDraft(slot)
    local row = state.bookBySlot[slot]
    if not row then
        state.draft = nil
        return
    end

    if state.mode == 'custom' and row.custom then
        state.draft = copyTuple(row.custom)
        state.status = string.format('Priority %02d is saved in your custom list.', slot)
        return
    end

    state.draft = copyTuple(row.stock)
    if state.mode == 'custom' then
        state.status = string.format('Priority %02d is empty in your custom list. The draft is copied from stock and is not saved until you click Save.', slot)
    else
        state.status = string.format('Priority %02d is using its stock rule.', slot)
    end
end

local function parseActionExtra(value)
    if not value then
        return nil, nil
    end

    local category, side = value:match('^(%d+):([%a]+)$')
    return tonumber(category), side
end

local function getActionCategories()
    local result = {}
    local seen = {}
    for _, category in ipairs(categories) do
        result[#result + 1] = category
        seen[category[1]] = true
    end

    for _, entry in ipairs(state.catalog.A or {}) do
        local section = parseActionExtra(entry.extra)
        if section and not seen[section] then
            seen[section] = true
            local label = section == 5 and 'Other spells' or string.format('Other section %d', section)
            result[#result + 1] = { section, label }
        end
    end

    table.sort(result, function(left, right)
        return left[1] < right[1]
    end)

    return result
end

local function actionMatchesTarget(targetSide, actionSide)
    if not targetSide or not actionSide then
        return true
    end

    return targetSide == actionSide
end

local function selectedTargetSide()
    if not state.draft then
        return nil
    end

    local target = getCatalogEntry('T', state.draft.target[1])
    if not target then
        return nil
    end

    if
        target.extra == 'ally' or
        target.extra == 'enemy' or
        target.extra == 'dead'
    then
        return target.extra
    end

    return nil
end

local function actionReason(entry)
    local reasons = {}
    if entry.detail ~= '-' then
        reasons[#reasons + 1] = entry.detail
    end

    local targetSide = selectedTargetSide()
    local _, actionSide = parseActionExtra(entry.extra)
    if not actionMatchesTarget(targetSide, actionSide) then
        reasons[#reasons + 1] = 'No valid target for that spell.'
    end

    return table.concat(reasons, '; ')
end

local function markDirty()
    state.status = string.format('Priority %02d has unsaved changes.', state.selectedSlot[1])
end

local function renderCatalogCombo(label, kind, selected, onSelect, includeActionSection)
    local selectedEntry = getCatalogEntry(kind, selected)
    local preview = selectedEntry and string.format('%s [%d]', selectedEntry.name, selectedEntry.id) or string.format('Unknown %s ID %d', kind, selected)
    if selectedEntry and selectedEntry.detail ~= '-' then
        preview = string.format('%s - %s', preview, selectedEntry.detail)
    elseif selectedEntry and includeActionSection then
        local reason = actionReason(selectedEntry)
        if reason ~= '' then
            preview = string.format('%s - %s', preview, reason)
        end
    end

    if not imgui.BeginCombo(label, preview) then
        return false
    end

    local targetSide = selectedTargetSide()
    for _, entry in ipairs(getSortedEntries(kind)) do
        local visible = true
        local reason = entry.detail == '-' and '' or entry.detail
        if includeActionSection then
            local section, side = parseActionExtra(entry.extra)
            if not section then
                section = 5
            end

            visible = section == state.selectedCategory[1]
            if visible and not actionMatchesTarget(targetSide, side) then
                if reason ~= '' then
                    reason = string.format('%s; No valid target for that spell.', reason)
                else
                    reason = 'No valid target for that spell.'
                end
            end
        end

        if visible then
            local canSelect = reason == ''
            local itemLabel = string.format('%s [%d]', entry.name, entry.id)
            if not canSelect then
                itemLabel = string.format('%s [%d] (disabled)', entry.name, entry.id)
            end

            imgui.PushID(kind)
            imgui.PushID(entry.id)
            if not canSelect then
                imgui.BeginDisabled(true)
            end

            local selectedItem = imgui.Selectable(itemLabel, entry.id == selected)
            if not canSelect then
                imgui.EndDisabled()
            end

            if selectedItem and canSelect then
                onSelect(entry.id)
                imgui.PopID()
                imgui.PopID()
                imgui.EndCombo()
                return true
            end

            if reason ~= '' then
                imgui.Indent()
                imgui.TextWrapped(reason)
                imgui.Unindent()
            end

            imgui.PopID()
            imgui.PopID()
        end
    end

    imgui.EndCombo()
    return false
end

local function renderRetryCombo()
    local selected = state.draft.retry[1]
    local preview = 'Choose a delay'
    for _, choice in ipairs(retryChoices) do
        if choice[1] == selected then
            preview = choice[2]
        end
    end

    if not imgui.BeginCombo('Retry delay', preview) then
        return
    end

    for _, choice in ipairs(retryChoices) do
        local clicked = imgui.Selectable(choice[2], choice[1] == selected)
        if clicked then
            state.draft.retry[1] = choice[1]
            markDirty()
        end
    end

    imgui.EndCombo()
end

local function renderArgument()
    local condition = getCatalogEntry('C', state.draft.condition[1])
    if not condition then
        imgui.TextDisabled(string.format('Argument type is unknown for condition ID %d.', state.draft.condition[1]))
        return
    end

    local argumentType = condition.extra
    if argumentType == 'none' then
        state.draft.argument[1] = 0
        imgui.TextDisabled('This condition has no argument. The server will receive 0.')
        return
    end

    if
        argumentType == 'effect' or
        argumentType == 'flag' or
        argumentType == 'ecosystem'
    then
        local kind = argumentType == 'effect' and 'E' or argumentType == 'flag' and 'F' or 'B'
        local label = argumentType == 'effect' and 'Status effect' or argumentType == 'flag' and 'Status flag' or 'Ecosystem'
        renderCatalogCombo(label, kind, state.draft.argument[1], function(id)
            state.draft.argument[1] = id
            markDirty()
        end)

        return
    end

    local range = argumentRanges[argumentType]
    if not range then
        imgui.TextDisabled(string.format('This condition uses an unsupported argument type: %s.', argumentType))
        return
    end

    local values = state.draft.argument
    if imgui.InputInt('Argument', values, 1, 10) then
        values[1] = math.max(range[1], math.min(range[2], values[1]))
        markDirty()
    else
        values[1] = math.max(range[1], math.min(range[2], values[1]))
    end

    imgui.TextDisabled(string.format('Enter an integer from %d to %d.', range[1], range[2]))
end

local function renderCatalogReference(kind)
    imgui.TextUnformatted(kindLabels[kind])
    for _, entry in ipairs(getSortedEntries(kind)) do
        local line = string.format('[%d] %s', entry.id, entry.name)
        if entry.detail == '-' then
            imgui.TextUnformatted(line)
        else
            imgui.TextDisabled(string.format('[%d] %s (disabled)', entry.id, entry.name))
            imgui.Indent()
            imgui.TextWrapped(entry.detail)
            imgui.Unindent()
        end
    end
end

local function tupleIsSavable()
    if not state.draft then
        return false
    end

    local target = getCatalogEntry('T', state.draft.target[1])
    local condition = getCatalogEntry('C', state.draft.condition[1])
    local action = getCatalogEntry('A', state.draft.action[1])
    if
        not target or target.detail ~= '-' or
        not condition or condition.detail ~= '-' or
        not action or action.detail ~= '-'
    then
        return false
    end

    local reason = actionReason(action)
    if reason ~= '' then
        return false
    end

    if condition.extra == 'none' then
        return state.draft.argument[1] == 0
    end

    local range = argumentRanges[condition.extra]
    if range then
        return state.draft.argument[1] >= range[1] and state.draft.argument[1] <= range[2]
    end

    local kind = condition.extra == 'effect' and 'E' or condition.extra == 'flag' and 'F' or condition.extra == 'ecosystem' and 'B' or nil
    if not kind then
        return false
    end

    local argument = getCatalogEntry(kind, state.draft.argument[1])
    return argument ~= nil and argument.detail == '-'
end

local function lowerFirst(value)
    return string.format('%s%s', value:sub(1, 1):lower(), value:sub(2))
end

local function targetPhrase(target)
    if not target then
        return 'the selected target'
    end

    if target.name == 'Party member' then
        return 'a party member'
    elseif target.name == 'Current enemy' then
        return 'the current enemy'
    elseif target.name == 'Kupipi' then
        return 'Kupipi'
    elseif target.name == 'Summoner' then
        return 'her summoner'
    end

    local name = target.name
    if name:match('^[A-Z]') then
        return string.format('the %s', lowerFirst(name))
    end

    return name
end

local function conditionPhrase(condition, target, argument)
    local subject = targetPhrase(target)
    local argumentType = condition.extra
    local name = condition.name
    local lowerName = lowerFirst(name)

    if argumentType == 'none' then
        if name == 'Always' then
            return 'always'
        elseif name:match('^Party ') or name:match('^Kupipi ') or name:match('^An ') then
            return lowerName
        elseif name:match('^Casting ') then
            return string.format('%s is %s', subject, lowerName)
        elseif name:match('^Readying ') then
            return string.format('%s is %s', subject, lowerName)
        elseif name:match('^Using ') then
            return string.format('%s is %s', subject, lowerName)
        elseif name == 'No skillchain effect' then
            return string.format('%s has no skillchain effect', subject)
        elseif name:match('^No ') then
            return string.format('%s has %s', subject, lowerName)
        end

        return string.format('%s %s', subject, lowerName)
    elseif argumentType == 'hp' or argumentType == 'mp' then
        local resource = argumentType:upper()
        if name:find('below') then
            return string.format('%s has less than %d%% %s', subject, argument, resource)
        end

        return string.format('%s has at least %d%% %s', subject, argument, resource)
    elseif argumentType == 'tp' then
        if name:find('below') then
            return string.format('%s has less than %d TP', subject, argument)
        end

        return string.format('%s has at least %d TP', subject, argument)
    elseif argumentType == 'level' then
        if name:find('below') then
            return string.format('%s is below level %d', subject, argument)
        end

        return string.format('%s is at least level %d', subject, argument)
    elseif argumentType == 'effect' then
        local effect = getCatalogEntry('E', argument)
        local effectName = effect and effect.name or string.format('status effect ID %d', argument)
        if name:find('Lacks') then
            return string.format('%s lacks %s', subject, effectName)
        end

        return string.format('%s has %s', subject, effectName)
    elseif argumentType == 'flag' then
        local flag = getCatalogEntry('F', argument)
        local flagName = flag and flag.name or string.format('effect flag ID %d', argument)
        return string.format('%s has an effect with the %s flag', subject, flagName:lower())
    elseif argumentType == 'chance' then
        return string.format('random chance is below %d%%', argument)
    elseif argumentType == 'ecosystem' then
        local ecosystem = getCatalogEntry('B', argument)
        local ecosystemName = ecosystem and ecosystem.name or string.format('ecosystem ID %d', argument)
        return string.format('%s belongs to the %s ecosystem', subject, ecosystemName)
    elseif argumentType == 'missing' then
        return string.format('%s is missing at least %d HP', subject, argument)
    elseif argumentType == 'time' then
        return string.format('the timer reaches %d seconds', argument)
    end

    return string.format('%s matches condition %s', subject, name)
end

local function ruleSentence()
    if not state.draft then
        return 'Choose a saved row to preview its rule.'
    end

    local target = getCatalogEntry('T', state.draft.target[1])
    local condition = getCatalogEntry('C', state.draft.condition[1])
    local action = getCatalogEntry('A', state.draft.action[1])
    if not target or not condition or not action then
        return 'This saved rule uses catalog entries that are unavailable. Replace them or clear the row.'
    end

    local predicate = conditionPhrase(condition, target, state.draft.argument[1])
    if predicate == 'always' then
        local sentence = string.format('Always cast %s on %s.', action.name, targetPhrase(target))
        local row = state.bookBySlot[state.selectedSlot[1]]
        if state.mode == 'default' and row and not row.legacyEnabled then
            return string.format('This stock row is disabled by its legacy setting. %s', sentence)
        end

        return sentence
    end

    local sentence = string.format('If %s, cast %s on %s.', predicate, action.name, targetPhrase(target))
    local row = state.bookBySlot[state.selectedSlot[1]]
    if state.mode == 'default' and row and not row.legacyEnabled then
        return string.format('This stock row is disabled by its legacy setting. %s', sentence)
    end

    return sentence
end

local function sendMutation(operation)
    if not state.draft then
        return
    end

    local slot = state.selectedSlot[1]
    if operation == 'set' then
        local tuple = state.draft
        local args = string.format('%d %d %d %d %d', tuple.target[1], tuple.condition[1], tuple.argument[1], tuple.action[1], tuple.retry[1])
        queueBookCommand('set', slot, args)
        state.pending.expected =
        {
            target = tuple.target[1],
            condition = tuple.condition[1],
            argument = tuple.argument[1],
            action = tuple.action[1],
            retry = tuple.retry[1],
        }
        return
    end

    queueBookCommand(operation, slot)
    if operation == 'clear' then
        state.pending.expectEmpty = true
    end
end

local function statusForRow(slot, row)
    if not row then
        return string.format('%02d - Not loaded', slot)
    end

    if state.mode == 'custom' then
        if not row.custom then
            return string.format('%02d - Empty', slot)
        end

        local action = getCatalogEntry('A', row.custom.action)
        local name = action and action.name or string.format('Action ID %d', row.custom.action)
        return string.format('%02d - %s', slot, name)
    end

    if not row.stock then
        return string.format('%02d - No stock rule', slot)
    end

    local action = getCatalogEntry('A', row.stock.action)
    local name = action and action.name or string.format('Action ID %d', row.stock.action)
    if not row.legacyEnabled then
        return string.format('%02d - Disabled - %s', slot, name)
    end

    return string.format('%02d - %s', slot, name)
end

local function renderSlotList()
    imgui.BeginDisabled(state.pending ~= nil)
    imgui.BeginChild('Kupipi priority slots', { 235, 330 }, true)
    for slot = 1, slotCount do
        imgui.PushID(slot)
        local label = statusForRow(slot, state.bookBySlot[slot])
        if imgui.Selectable(label, state.selectedSlot[1] == slot) then
            state.selectedSlot[1] = slot
            if state.bookBySlot[slot] then
                loadDraft(slot)
            elseif not state.pending then
                state.draft = nil
                requestShow(slot)
            end
        end

        imgui.PopID()
    end

    imgui.EndChild()
    imgui.EndDisabled()
end

local function renderRuleEditor()
    local slot = state.selectedSlot[1]
    local row = state.bookBySlot[slot]
    if not row then
        imgui.TextDisabled(string.format('Load priority %02d to edit its rule.', slot))
        return
    end

    imgui.TextUnformatted(string.format('Priority %02d', slot))
    if state.mode == 'custom' and not row.custom then
        imgui.TextDisabled('EMPTY custom slot. The current draft copies the stock rule and remains unsaved until you click Save.')
    elseif state.mode == 'custom' then
        imgui.TextUnformatted('This row is saved in your custom list.')
    else
        imgui.TextUnformatted('The stock list is active for this character.')
    end

    local stockState = row.legacyEnabled and 'enabled' or 'disabled'
    imgui.TextWrapped(string.format('Legacy stock rule, used only in stock/default mode: %s.', stockState))
    imgui.Separator()
    if not state.draft then
        imgui.TextDisabled('This stock row has no rule to load.')
        return
    end

    renderCatalogCombo('IF target', 'T', state.draft.target[1], function(id)
        state.draft.target[1] = id
        markDirty()
    end)

    renderCatalogCombo('Condition', 'C', state.draft.condition[1], function(id)
        state.draft.condition[1] = id
        local condition = getCatalogEntry('C', id)
        if condition and condition.extra == 'none' then
            state.draft.argument[1] = 0
        elseif condition then
            local range = argumentRanges[condition.extra]
            if range then
                state.draft.argument[1] = math.max(range[1], math.min(range[2], state.draft.argument[1]))
            end
        end

        markDirty()
    end)

    renderArgument()

    local actionCategories = getActionCategories()
    local categoryPreview = 'Choose action category'
    for _, category in ipairs(actionCategories) do
        if category[1] == state.selectedCategory[1] then
            categoryPreview = category[2]
        end
    end

    if imgui.BeginCombo('Action category', categoryPreview) then
        for _, category in ipairs(actionCategories) do
            if imgui.Selectable(category[2], category[1] == state.selectedCategory[1]) then
                state.selectedCategory[1] = category[1]
            end
        end

        imgui.EndCombo()
    end

    renderCatalogCombo('THEN action', 'A', state.draft.action[1], function(id)
        state.draft.action[1] = id
        markDirty()
    end, true)

    local action = getCatalogEntry('A', state.draft.action[1])
    if action then
        local reason = actionReason(action)
        if reason ~= '' then
            imgui.TextWrapped(string.format('Selected action is disabled: %s', reason))
        else
            local level = action.name:match('%(Lv%. (%d+)%)')
            if level then
                imgui.TextWrapped(string.format('The server spell list includes this action. Minimum level: %s. This editor does not check live recast or target availability.', level))
            end
        end
    end

    renderRetryCombo()
    imgui.Separator()
    imgui.TextWrapped(ruleSentence())
end

local function renderWindowControls()
    local disabled = state.pending ~= nil
    imgui.BeginDisabled(disabled)
    if imgui.RadioButton('Use stock list', state.mode == 'default') and state.mode ~= 'default' then
        queueBookCommand('mode', state.selectedSlot[1], 'default')
        state.pending.mode = 'default'
    end

    imgui.SameLine()
    if imgui.RadioButton('Use custom list', state.mode == 'custom') and state.mode ~= 'custom' then
        queueBookCommand('mode', state.selectedSlot[1], 'custom')
        state.pending.mode = 'custom'
    end

    imgui.SameLine()
    if imgui.Button('Refresh book') then
        startOpen(state.selectedSlot[1])
    end

    imgui.EndDisabled()
end

local function renderEditorButtons()
    local row = state.bookBySlot[state.selectedSlot[1]]
    local canMutate = state.pending == nil and state.mode == 'custom' and row ~= nil
    imgui.BeginDisabled(not canMutate)
    if imgui.Button('Load stock row') then
        state.draft = copyTuple(row.stock)
        state.status = string.format('Priority %02d draft copied from stock. The custom slot stays empty until you click Save.', state.selectedSlot[1])
    end

    imgui.SameLine()
    imgui.BeginDisabled(not tupleIsSavable())
    if imgui.Button('Save') then
        sendMutation('set')
    end

    imgui.EndDisabled()
    imgui.SameLine()
    imgui.BeginDisabled(not row or not row.custom)
    if imgui.Button('Clear custom row') then
        sendMutation('clear')
    end

    imgui.EndDisabled()
    imgui.EndDisabled()
end

local function renderCatalogPanel()
    if not imgui.CollapsingHeader('Full LSB reaction and selector catalog') then
        return
    end

    imgui.TextWrapped('These native reaction and selector choices are read-only because each action ID already includes both.')
    imgui.BeginChild('Full reaction and selector catalog', { 0, 140 }, true)
    imgui.Columns(2, 'kupipi_catalog_columns', false)
    renderCatalogReference('R')
    imgui.NextColumn()
    renderCatalogReference('S')
    imgui.Columns(1)
    imgui.EndChild()
end

local function renderContents()
    if not state.context or not state.context.loggedIn then
        imgui.TextWrapped(state.status)
        return
    end

    if state.pending and getTick() - state.pending.sentAt >= requestTimeout then
        local catalogFailed = state.pending.operation == 'open'
        state.pending = nil
        state.expectedPage = nil
        if catalogFailed then
            state.catalogReady = false
        end

        state.status = 'The server did not reply. Refresh the book to load the saved profile.'
    end

    renderWindowControls()
    imgui.Separator()

    if not state.catalogReady then
        imgui.TextWrapped(state.status)
        if not state.pending then
            if imgui.Button('Load catalog') then
                startOpen(state.selectedSlot[1])
            end
        end

        return
    end

    if state.mode == 'default' then
        imgui.TextWrapped('Stock/default mode uses the server profile. Custom priorities are stored separately and begin empty.')
    elseif state.mode == 'custom' then
        imgui.TextWrapped('Custom mode uses only saved custom rows. Empty priorities are skipped.')
    end

    imgui.BeginDisabled(state.pending ~= nil)
    if imgui.BeginChild('Kupipi editor columns', { 0, 355 }, false) then
        renderSlotList()
        imgui.SameLine()
        if imgui.BeginChild('Kupipi rule details', { 0, 330 }, true) then
            renderRuleEditor()
            renderEditorButtons()
        end

        imgui.EndChild()
    end

    imgui.EndChild()
    imgui.EndDisabled()
    renderCatalogPanel()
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
    clearTransientState()
    if loggedIn and playerId ~= 0 then
        state.status = 'Character or zone changed. Reloading Kupipi priorities...'
        if state.opened[1] then
            startOpen(state.selectedSlot[1])
        end
    else
        state.status = 'Log in to load Kupipi priorities.'
    end
end

function editor.openWindow()
    state.opened[1] = true
    startOpen(state.selectedSlot[1])
end

function editor.closeWindow()
    state.opened[1] = false
    clearTransientState()
    state.status = 'Open this window to load Kupipi priority rules.'
end

function editor.handleMessage(message)
    if not editor.isActive() then
        return false
    end

    local errorCode, errorDetail = message:match('^TRUSTERR|([^|]+)|(.+)$')
    if errorCode == 'book' or errorCode == 'disabled' then
        local operation, detail = errorDetail:match('^([^|]+)|(.+)$')
        if
            operation ~= 'open' and
            operation ~= 'show' and
            operation ~= 'set' and
            operation ~= 'clear' and
            operation ~= 'mode'
        then
            detail = errorDetail
        end

        local catalogFailed = state.pending and state.pending.operation == 'open'
        state.pending = nil
        state.expectedPage = nil
        if catalogFailed then
            state.catalogReady = false
        end

        state.status = detail
        return true
    end

    if message:match('^KUPCAT|') then
        if
            state.pending and
            state.pending.operation == 'open' and
            state.expectedPage
        then
            local kind, idText, name, catalogDetail, extra = message:match('^KUPCAT|([^|]+)|([^|]+)|([^|]*)|([^|]*)|([^|]*)$')
            local id = tonumber(idText)
            if kind and supportedKinds[kind] and id and catalogDetail and extra then
                state.catalog[kind] = state.catalog[kind] or {}
                state.catalogById[kind] = state.catalogById[kind] or {}
                local entry =
                {
                    kind = kind,
                    id = id,
                    name = name,
                    detail = catalogDetail,
                    extra = extra,
                }
                state.catalogById[kind][id] = entry
                local replaced = false
                for index, existing in ipairs(state.catalog[kind]) do
                    if existing.id == id then
                        state.catalog[kind][index] = entry
                        replaced = true
                        break
                    end
                end

                if not replaced then
                    state.catalog[kind][#state.catalog[kind] + 1] = entry
                end
            end
        end

        return true
    end

    local nextPageText = message:match('^KUPPAGE|(%d+)$')
    if nextPageText then
        if
            not state.pending or
            state.pending.operation ~= 'open' or
            not state.expectedPage
        then
            return true
        end

        local nextPage = tonumber(nextPageText)
        if nextPage == 0 then
            state.expectedPage = nil
            state.pending.awaitingBook = true
            state.pending.sentAt = getTick()
            state.status = 'Catalog loaded. Waiting for the selected priority...'
            return true
        end

        if
            nextPage < 1 or
            nextPage > maximumCatalogPage or
            nextPage ~= state.expectedPage + 1 or
            state.visitedPages[nextPage]
        then
            state.pending = nil
            state.expectedPage = nil
            state.catalogReady = false
            state.status = 'The catalog page sequence was invalid. Refresh the book to try again.'
            return true
        end

        state.visitedPages[nextPage] = true
        state.expectedPage = nextPage
        state.pending.page = nextPage
        state.pending.sentAt = getTick()
        state.status = string.format('Loading catalog page %d...', nextPage)
        AshitaCore:GetChatManager():QueueCommand(1, string.format('/say !trust book open %d %d', state.pending.slot, nextPage))
        return true
    end

    if message:match('^KUPBOOK|') then
        local row, errorMessage = parseBook(message)
        if not row then
            if state.pending then
                state.pending = nil
                state.expectedPage = nil
                state.catalogReady = false
                state.status = errorMessage
            end

            return true
        end

        local pending = state.pending
        if not pending then
            return true
        end

        if row.slot ~= pending.slot then
            return true
        end

        if pending.operation == 'open' and not pending.awaitingBook then
            return true
        end

        if pending.operation == 'mode' and row.mode ~= pending.mode then
            return true
        end

        if pending.expectEmpty and row.custom then
            return true
        end

        if pending.expected and not tuplesMatch(row.custom, pending.expected) then
            return true
        end

        state.bookBySlot[row.slot] = row
        state.mode = row.mode
        local operationStatus = nil
        if pending.operation == 'open' then
            state.catalogReady = true
            state.status = 'Priority book and catalog loaded.'
        elseif pending.operation == 'show' then
            state.status = string.format('Priority %02d loaded.', row.slot)
        elseif pending.operation == 'set' then
            state.status = string.format('Priority %02d saved in the custom list.', row.slot)
        elseif pending.operation == 'clear' then
            state.status = string.format('Custom priority %02d cleared.', row.slot)
            operationStatus = state.status
        elseif pending.operation == 'mode' then
            state.status = row.mode == 'custom' and 'Custom list is now active.' or 'Stock list is now active.'
            operationStatus = state.status
        end

        state.pending = nil
        state.expectedPage = nil
        if state.selectedSlot[1] == row.slot then
            loadDraft(row.slot)
        end

        if operationStatus then
            state.status = string.format('%s %s', operationStatus, state.status)
        end

        return true
    end

    return false
end

function editor.render()
    if not state.opened[1] then
        return
    end

    imgui.SetNextWindowSize({ 820, 640 }, ImGuiCond_FirstUseEver)
    if imgui.Begin('Kupipi Priority Book', state.opened) then
        renderContents()
    end

    imgui.End()
    if not state.opened[1] then
        clearTransientState()
        state.status = 'Open this window to load Kupipi priority rules.'
    end
end

return editor
