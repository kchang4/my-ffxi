local imgui = require('imgui')
local layout = require('gambit_editor')
local groups = require('condition_group')

local trustIndex
local slotCount = 32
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
    index = {},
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
        group = groups.copy(tuple.group),
        action = { tuple.action },
        retry = { tuple.retry },
    }
end

local function tuplesMatch(left, right)
    if not left or not right then
        return left == right
    end

    return left.target == right.target and groups.equal(left.group, right.group) and left.action == right.action and left.retry == right.retry
end

local function clearTransientState()
    state.pending = nil
    state.catalog = {}
    state.catalogById = {}
    state.catalogReady = false
    state.expectedPage = nil
    state.visitedPages = {}
    state.bookBySlot = {}
    state.index = {}
    state.newSlot = nil
    state.mode = nil
    state.draft = nil
end

local function queueBookCommand(operation, slot, arguments)
    local suffix = arguments or ''
    local command = string.format('/say !trust %d %s %d', trustIndex, operation, slot)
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

    queueBookCommand('row', slot)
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
        group = { mode = 'all', { condition, argument } },
        action = action,
        retry = retry,
    }, true
end

local function parseBook(message)
    local base, matchMode, extras = message:match('^(KUPBOOK|[^|]+|[^|]+|[^|]+|[^|]+|[^|]+)|(%a+)|([^|]+)$')
    local slotText, mode, stockText, legacyText, customText = (base or message):match('^KUPBOOK|(%d+)|(%a+)|([^|]+)|([01])|([^|]+)$')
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
    if base then
        if not custom then
            return nil, 'The server sent conditions for an empty priority.'
        end

        custom.group = groups.parse(matchMode, string.format('%s;%s', groups.encode(custom.group, 1, ',', ';'), extras))
        customValid = custom.group ~= nil
    end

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

local function parseActionExtra(value)
    if not value then
        return nil, nil
    end

    local category, side = value:match('^(%d+):([%a]+)$')
    return tonumber(category), side
end

local function setDraft(tuple)
    state.draft = copyTuple(tuple)
    local action = tuple and getCatalogEntry('A', tuple.action)
    if action then
        state.selectedCategory[1] = parseActionExtra(action.extra) or 1
    end
end

local function loadDraft(slot)
    local row = state.bookBySlot[slot]
    if not row then
        state.draft = nil
        return
    end

    if state.mode == 'custom' and row.custom then
        setDraft(row.custom)
        state.status = string.format('Priority %02d is saved in your custom list.', slot)
        return
    end

    setDraft(row.stock)
    if state.mode == 'custom' then
        state.status = 'This priority is empty. Click Add rule to create a draft.'
    else
        state.status = string.format('Priority %02d is using its stock rule.', slot)
    end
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
    local preview = selectedEntry and string.format('%s [%d]', selectedEntry.name, selectedEntry.id) or 'Choose an option'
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

local function renderArgument(pair)
    local condition = getCatalogEntry('C', pair[1])
    if not condition then
        return
    end

    local argumentType = condition.extra
    if argumentType == 'none' then
        pair[2] = 0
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
        renderCatalogCombo(label, kind, pair[2], function(id)
            pair[2] = id
            markDirty()
        end)

        return
    end

    local range = argumentRanges[argumentType]
    if not range then
        imgui.TextDisabled(string.format('This condition uses an unsupported argument type: %s.', argumentType))
        return
    end

    local values = { pair[2] }
    if imgui.InputInt('Argument', values, 1, 10) then
        pair[2] = math.max(range[1], math.min(range[2], values[1]))
        markDirty()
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

local function validPredicate(pair)
    local condition = getCatalogEntry('C', pair[1])
    if not condition or condition.detail ~= '-' then
        return false
    end

    if condition.extra == 'none' then
        return pair[2] == 0
    end

    local range = argumentRanges[condition.extra]
    if range then
        return pair[2] >= range[1] and pair[2] <= range[2]
    end

    local kind = condition.extra == 'effect' and 'E' or condition.extra == 'flag' and 'F' or condition.extra == 'ecosystem' and 'B' or nil
    if not kind then
        return false
    end

    local argument = getCatalogEntry(kind, pair[2])
    return argument ~= nil and argument.detail == '-'
end

local function tupleIsSavable()
    if not state.draft then
        return false
    end

    local target = getCatalogEntry('T', state.draft.target[1])
    local action = getCatalogEntry('A', state.draft.action[1])
    if
        not target or target.detail ~= '-' or
        not action or actionReason(action) ~= ''
    then
        return false
    end

    for _, pair in ipairs(state.draft.group) do
        if not validPredicate(pair) then
            return false
        end
    end

    return true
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
    local action = getCatalogEntry('A', state.draft.action[1])
    if state.newSlot and (not target or not action) then
        return 'Choose a target, condition and action for the new rule.'
    elseif not target or not action then
        return 'This saved rule uses catalog entries that are unavailable. Replace them or clear the row.'
    end

    local phrases = {}
    for _, pair in ipairs(state.draft.group) do
        local condition = getCatalogEntry('C', pair[1])
        if not condition then
            return 'Choose a condition for each line.'
        end

        table.insert(phrases, conditionPhrase(condition, target, pair[2]))
    end

    local predicate = table.concat(phrases, state.draft.group.mode == 'any' and ' or ' or ' and ')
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
        local args = string.format('%d %d %d %d %d', tuple.target[1], tuple.group[1][1], tuple.group[1][2], tuple.action[1], tuple.retry[1])
        if #tuple.group > 1 then
            args = string.format('%s %s %s', args, tuple.group.mode, groups.encode(tuple.group, 2, ' ', ' '))
        end

        queueBookCommand(state.newSlot == slot and 'add' or 'set', slot, args)
        state.pending.expected =
        {
            target = tuple.target[1],
            group = groups.copy(tuple.group),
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
    if state.newSlot == slot then
        return string.format('%02d - New rule', slot)
    end

    local indexed = state.index[slot]
    if not row and indexed then
        local id = state.mode == 'custom' and indexed.custom or indexed.stock
        local action = getCatalogEntry('A', math.abs(id))
        return string.format('%02d - %s', slot, action and action.name or (id == 0 and 'Empty' or 'Unavailable'))
    end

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

local function selectSlot(slot)
    state.newSlot = nil
    if state.bookBySlot[slot] then
        loadDraft(slot)
    else
        state.draft = nil
        requestShow(slot)
    end
end

local function renderCondition()
    renderCatalogCombo('Target', 'T', state.draft.target[1], function(id)
        state.draft.target[1] = id
        markDirty()
    end)

    groups.render(state.draft.group, function(pair)
        renderCatalogCombo('Condition', 'C', pair[1], function(id)
            pair[1] = id
            local condition = getCatalogEntry('C', id)
            if condition and condition.extra == 'none' then
                pair[2] = 0
            elseif condition then
                local range = argumentRanges[condition.extra]
                if range then
                    pair[2] = math.max(range[1], math.min(range[2], pair[2]))
                end
            end

            markDirty()
        end)

        renderArgument(pair)
    end, markDirty)
end

local function renderAction()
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

    renderCatalogCombo('Action', 'A', state.draft.action[1], function(id)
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
    if imgui.RadioButton('Server stock rules', state.mode == 'default') and state.mode ~= 'default' then
        state.selectedSlot[1] = math.min(18, state.selectedSlot[1])
        queueBookCommand('mode', state.selectedSlot[1], 'default')
        state.pending.mode = 'default'
    end

    imgui.SameLine()
    if imgui.RadioButton('My rules', state.mode == 'custom') and state.mode ~= 'custom' then
        for i = 1, slotCount do
            if state.index[i] and state.index[i].custom ~= 0 then
                state.selectedSlot[1] = i
                break
            end
        end

        queueBookCommand('mode', state.selectedSlot[1], 'custom')
        state.pending.mode = 'custom'
    end
end

local function canLoadStock(slot)
    return state.mode == 'custom' and state.bookBySlot[slot].stock ~= nil
end

local function moveButton(label, slot, direction)
    local dest = slot + direction
    while state.index[dest] and state.index[dest].custom == 0 do
        dest = dest + direction
    end

    local row = state.bookBySlot[slot]
    imgui.SameLine()
    local saved = row and row.custom
    local draft = state.draft
    local unchanged = saved and draft and saved.target == draft.target[1] and groups.equal(saved.group, draft.group) and saved.action == draft.action[1] and saved.retry == draft.retry[1]
    imgui.BeginDisabled(not unchanged or not state.index[dest] or state.index[dest].custom <= 0)
    if imgui.Button(label) then
        local r = row.custom
        local expected = string.format('%d,%d,%d,%d,%d', r.target, r.group[1][1], r.group[1][2], r.action, r.retry)
        if #r.group > 1 then
            expected = string.format('%s:%s:%s', expected, r.group.mode, groups.encode(r.group, 2, ',', ';'))
        end

        queueBookCommand('move', slot, string.format('%d %s', dest, expected))
        state.pending.destination = dest
    end

    imgui.EndDisabled()
end

local function renderListButtons()
    if state.mode ~= 'custom' then
        return
    end

    local last, firstFree = 0, nil
    for i = 1, slotCount do
        if not state.index[i] then
            return
        elseif state.index[i].custom ~= 0 then
            last = i
        elseif not firstFree then
            firstFree = i
        end
    end

    local slot = state.selectedSlot[1]
    imgui.BeginDisabled(not firstFree)
    if imgui.Button('Add rule') then
        local nextSlot = last < slotCount and last + 1 or firstFree
        state.selectedSlot[1] = nextSlot
        state.newSlot = nextSlot
        state.draft = nil
        requestShow(nextSlot)
    end

    imgui.EndDisabled()
    moveButton('Move up', slot, -1)
    moveButton('Move down', slot, 1)
    if last == 0 then
        imgui.SameLine()
        if imgui.Button('Copy stock rules') then
            queueBookCommand('copy', slot)
        end
    end
end

local function renderClearButton(slot)
    imgui.SameLine()
    imgui.BeginDisabled(state.pending ~= nil or state.mode ~= 'custom' or not state.bookBySlot[slot].custom)
    if imgui.Button('Clear custom row') then
        sendMutation('clear')
    end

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

local function checkTimeout()
    if state.pending and getTick() - state.pending.sentAt >= requestTimeout then
        local catalogFailed = state.pending.operation == 'open'
        state.pending = nil
        state.expectedPage = nil
        if catalogFailed then
            state.catalogReady = false
        end

        state.status = 'The server did not reply. Refresh the book to load the saved profile.'
    end
end

local view =
{
    name = 'Kupipi',
    description = function()
        if state.mode == 'custom' then
            return 'Your saved rules run from top to bottom. Add a rule, or move a saved rule up or down.'
        end

        return 'These are Kupipi\'s server defaults. Select My rules to build your own list or copy these rules.'
    end,

    visible = function(slot)
        if state.mode ~= 'custom' then
            return slot <= 18
        end

        return slot == state.newSlot or (state.index[slot] and state.index[slot].custom ~= 0)
    end,

    listButtons = renderListButtons,
    first = 1,
    last = slotCount,
    label = function(slot)
        return statusForRow(slot, state.bookBySlot[slot])
    end,

    select = selectSlot,
    checkTimeout = checkTimeout,
    refresh = startOpen,
    mode = renderWindowControls,
    readOnly = function()
        return state.mode == 'default'
    end,

    ready = function()
        return state.catalogReady
    end,

    hasRow = function(slot)
        local row = state.bookBySlot[slot]
        return row and state.draft and (state.mode ~= 'custom' or row.custom or state.newSlot == slot)
    end,

    condition = renderCondition,
    action = renderAction,
    canSave = function()
        return state.mode == 'custom' and tupleIsSavable()
    end,

    save = function()
        sendMutation('set')
    end,

    canLoadStock = canLoadStock,
    loadStock = function(slot)
        setDraft(state.bookBySlot[slot].stock)
    end,

    extraButtons = renderClearButton,
    reference = renderCatalogPanel,
}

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

function editor.openWindow(index)
    trustIndex = index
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
            operation ~= 'row' and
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
        AshitaCore:GetChatManager():QueueCommand(1, string.format('/say !trust %d open %d %d', trustIndex, state.pending.slot, nextPage))
        return true
    end

    if message:match('^KUPINDEX|') then
        local first, entries = message:match('^KUPINDEX|(%d+)|([%d,:%-]+)$')
        first = tonumber(first)
        if state.pending and first and first >= 1 and first + 7 <= slotCount then
            for stock, custom in entries:gmatch('(%-?%d+):(%-?%d+)') do
                if first > slotCount then
                    break
                end

                state.index[first] = { stock = tonumber(stock), custom = tonumber(custom) }
                first = first + 1
            end
        end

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

        if row.slot ~= (pending.destination or pending.slot) then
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

        if pending.operation == 'copy' or pending.operation == 'move' then
            state.bookBySlot = {}
            state.selectedSlot[1] = row.slot
        end

        if pending.operation ~= 'row' or row.custom then
            state.newSlot = nil
        end

        state.bookBySlot[row.slot] = row
        if state.index[row.slot] then
            state.index[row.slot].custom = row.custom and row.custom.action or 0
        end

        state.mode = row.mode
        local operationStatus = nil
        if pending.operation == 'open' then
            state.catalogReady = true
            state.status = 'Priority book and catalog loaded.'
        elseif pending.operation == 'row' then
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
            if state.newSlot == row.slot then
                setDraft({ target = -1, group = { mode = 'all', { -1, 0 } }, action = -1, retry = 0 })
                state.selectedCategory[1] = 1
                state.status = 'New rule. Choose IF and THEN, then Save.'
            end
        end

        if operationStatus then
            state.status = string.format('%s %s', operationStatus, state.status)
        end

        return true
    end

    return false
end

function editor.render()
    layout.window(state, view, editor.closeWindow)
end

return editor
