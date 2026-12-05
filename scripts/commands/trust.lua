-----------------------------------
-- func: trust
-- desc: Orders and configures supported Trusts
-----------------------------------
require('scripts/globals/smart_trusts')

---@type TCommand
local commandObj = {}

commandObj.cmdprops =
{
    permission = 0,
    parameters = 's',
}

-- Public one-based indexes are used in player macros. Append new Trusts at the end.
local roster =
{
    { name = 'Valaineral', spell = xi.magic.spell.VALAINERAL },
    { name = 'Kupipi', spell = xi.magic.spell.KUPIPI },
}

local supportedTrustsById = {}
local labels = {}
for index, entry in ipairs(roster) do
    supportedTrustsById[entry.spell] = entry
    labels[index] = entry.name
end

-- The position of each name is its command index.
local rosterReply = 'TRUSTLIST|' .. table.concat(labels, ',')
local bookOperations =
{
    open = 'open', row = 'show', add = 'add', set = 'set', clear = 'clear',
    mode = 'mode', move = 'move', copy = 'copy',
}

local function sendError(player, code, detail)
    player:printToPlayer(string.format('TRUSTERR|%s|%s', code, detail), xi.msg.channel.SYSTEM_3)
end

local function sendActionStatus(player, action, detail)
    player:printToPlayer(string.format('TRUSTOK|%s|%s', action, detail), xi.msg.channel.SYSTEM_3)
end

local function sendProfile(player, trustName, index)
    local profile = xi.smartTrusts.getProfile(player, trustName)
    if not profile then
        sendError(player, 'trust', 'Use !trust list for available Trusts.')
        return
    end

    local mode = xi.smartTrusts.usesStock(player, trustName) and 'stock' or 'custom'
    player:printToPlayer(
        string.format('TRUSTCFG|%d|%s|%s|%s|%s|%s', index, profile.join, profile.pull, profile.cure, profile.distance, mode),
        xi.msg.channel.SYSTEM_3)
end

local function getOwnedTrusts(player)
    local trusts = {}
    local party = player:getPartyWithTrusts()

    for _, member in pairs(party) do
        local master = member:getMaster()
        if
            member:getObjType() == xi.objType.TRUST and
            master ~= nil and
            master:getID() == player:getID()
        then
            local entry = supportedTrustsById[member:getTrustID()]
            if entry then
                table.insert(trusts, { entity = member, name = entry.name:lower(), displayName = entry.name })
            end
        end
    end

    return trusts
end

local function normalizeName(name)
    local normalized = string.lower(name)
    normalized = string.gsub(normalized, '_', ' ')
    normalized = string.gsub(normalized, '%s+', ' ')

    return string.match(normalized, '^%s*(.-)%s*$')
end

local function getCursorTarget(player, requestedName)
    local target = player:getCursorTarget()
    if not target or not target:isMob() then
        return nil
    end

    if requestedName == '<t>' then
        return target
    end

    local normalizedRequest = normalizeName(requestedName)
    local entityName = normalizeName(target:getName())
    local packetName = normalizeName(target:getPacketName())

    if normalizedRequest ~= entityName and normalizedRequest ~= packetName then
        return nil
    end

    return target
end

local function stopTrusts(player, trusts)
    local stopped = false

    for _, trust in ipairs(trusts) do
        if player:orderTrust(trust.entity, 'stop') then
            stopped = true
        end
    end

    return stopped
end

commandObj.onTrigger = function(player, input)
    if not xi.smartTrusts.isEnabled() then
        sendError(player, 'disabled', 'Smart Trust commands are disabled on this server.')
        return
    end

    if type(input) ~= 'string' then
        sendError(player, 'syntax', 'Use !trust attack <target>, !trust stop, or !trust <index> pull <target>.')
        return
    end

    input = string.lower(string.match(input, '^%s*(.-)%s*$'))

    if input == 'list' then
        player:printToPlayer(rosterReply, xi.msg.channel.SYSTEM_3)
        return
    end

    if input == 'stop' then
        local trusts = getOwnedTrusts(player)
        if #trusts == 0 then
            sendError(player, 'no_trust', 'Summon Valaineral or Kupipi first.')
            return
        end

        if stopTrusts(player, trusts) then
            sendActionStatus(player, 'stop', 'Supported Trusts were ordered to stop.')
        else
            sendError(player, 'order', 'No supported Trust accepted the stop order.')
        end

        return
    end

    local attackName = string.match(input, '^attack%s+(.+)$')
    if attackName then
        attackName = string.match(attackName, '^%s*(.-)%s*$')
        local target = getCursorTarget(player, attackName)
        if not target then
            sendError(player, 'target', 'Target a mob and use its selected name or <t>.')
            return
        end

        local trusts = getOwnedTrusts(player)
        if #trusts == 0 then
            sendError(player, 'no_trust', 'Summon Valaineral or Kupipi first.')
            return
        end

        local attacked = false
        local activeCount = 0
        local skipped = {}
        local joinedNames = {}
        local rejectedNames = {}

        for _, trust in ipairs(trusts) do
            local profile = xi.smartTrusts.getProfile(player, trust.name)
            if profile.join == 'on' then
                activeCount = activeCount + 1
                if player:orderTrust(trust.entity, 'attack', target) then
                    attacked = true
                    table.insert(joinedNames, trust.displayName)
                else
                    table.insert(rejectedNames, trust.displayName)
                end
            else
                table.insert(skipped, trust)
            end
        end

        if activeCount == 0 then
            sendError(player, 'nobody', 'No supported Trust is set to join this attack.')
            return
        end

        if attacked then
            stopTrusts(player, skipped)
            local detail = string.format('Attacking: %s.', table.concat(joinedNames, ', '))
            if #skipped > 0 then
                local skippedNames = {}
                for _, trust in ipairs(skipped) do
                    table.insert(skippedNames, trust.displayName)
                end

                detail = string.format('%s; %s was skipped and a stop was requested.', detail, table.concat(skippedNames, ' and '))
            end

            if #rejectedNames > 0 then
                detail = string.format('%s %s did not accept the attack order.', detail, table.concat(rejectedNames, ' and '))
            end

            sendActionStatus(player, 'attack', detail)
        else
            sendError(player, 'order', 'No supported Trust accepted the attack order.')
        end

        return
    end

    local token, verb, args = input:match('^(%d+)%s+(%S+)%s*(.*)$')
    local index = tonumber(token)
    local entry = roster[index]
    if not entry or tostring(index) ~= token then
        sendError(player, 'trust', 'Use !trust list, then !trust <index> <command>.')
        return
    end

    local trustName = entry.name:lower()
    if (verb == 'stock' or verb == 'custom') and args == '' then
        player:setCharVar('SmartTrustStock_' .. trustName, verb == 'stock' and 1 or 0)
        sendProfile(player, trustName, index)
        return
    end

    if verb == 'position' then
        require('scripts/globals/smart_trust_positions').command(player, trustName, index, args)
        return
    end

    if verb == 'template' or verb == 'restore' then
        local slot = tonumber(args:match('^(%d+)$'))
        local gambits = trustName == 'kupipi' and require('scripts/globals/kupipi_gambits') or require('scripts/globals/valaineral_gambits')
        local row = slot and gambits.template(slot)
        if not row then
            sendError(player, 'syntax', 'Choose a stock priority from the rules list.')
            return
        end

        if verb == 'restore' then
            if trustName == 'kupipi' then
                if not gambits.restore(player, slot) then
                    sendError(player, 'config', 'This stock spell is unavailable in the current server repertoire.')
                    return
                end
            else
                require('scripts/globals/smart_trust_abilities').restore(player, trustName, slot)
            end

            require('scripts/globals/smart_trust_rules').command(player, trustName, index, slot, 'on')
        else
            local groups = require('scripts/globals/smart_trust_conditions')
            local mode, predicates = groups.fromNative(row[2])
            if not mode then
                sendError(player, 'config', 'This stock condition layout cannot be represented by the editor.')
                return
            end

            local _, sizes = groups.layout(mode, #predicates)
            local expressions = {}
            local position = 1
            for _, size in ipairs(sizes) do
                local alternatives = {}
                for leaf = position, position + size - 1 do
                    table.insert(alternatives, table.concat(predicates[leaf], ','))
                end

                table.insert(expressions, table.concat(alternatives, '+'))
                position = position + size
            end

            player:printToPlayer(string.format('TRUSTTPL|%d|%d|%d|%d|%s|%s|%d',
                index, slot, row[5], row[1], table.concat(expressions, '&'), table.concat(row[3], ','), row[4]), xi.msg.channel.SYSTEM_3)
        end

        return
    end

    if verb == 'pull' and args ~= '' then
        local requestedTarget = args
        local target = getCursorTarget(player, requestedTarget)
        if not target then
            sendError(player, 'target', 'Target a mob and use its selected name or <t>.')
            return
        end

        local trusts = getOwnedTrusts(player)
        local selectedTrust
        for _, trust in ipairs(trusts) do
            if trust.name == trustName then
                selectedTrust = trust
                break
            end
        end

        if not selectedTrust then
            sendError(player, 'trust', 'Summon the named supported Trust first.')
            return
        end

        local profile = xi.smartTrusts.getProfile(player, trustName)
        local action = 'pull-melee'
        if profile.pull == 'job' then
            if trustName == 'valaineral' then
                action = 'pull-ability'
            else
                action = 'pull-spell'
            end
        end

        if player:orderTrust(selectedTrust.entity, action, target) then
            local method = 'a melee approach'
            if profile.pull == 'job' and trustName == 'valaineral' then
                method = 'Provoke'
            elseif profile.pull == 'job' then
                method = 'Slow'
            end

            sendActionStatus(player, 'pull', string.format('%s was ordered to pull using %s.', entry.name, method))
        else
            sendError(player, 'order', string.format('%s did not accept the pull order.', entry.name))
        end

        return
    end

    if verb == 'show' and args == '' then
        sendProfile(player, trustName, index)
        return
    elseif verb == 'config' then
        local join, pull, cure, distance = args:match('^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)$')
        if not join then
            join, pull, cure = args:match('^(%S+)%s+(%S+)%s+(%S+)$')
        end

        if not xi.smartTrusts.saveProfile(player, trustName, join, pull, cure, distance) then
            sendError(player, 'config', 'Use join on/off, pull melee/job, cure default/early/late, distance default/melee/ranged.')
            return
        end

        sendProfile(player, trustName, index)
        return
    elseif verb == 'rules' and args == '' then
        require('scripts/globals/smart_trust_rules').command(player, trustName, index)
        return
    elseif verb == 'rule' then
        local slot, enabled = args:match('^(%d+)%s+(%a+)$')
        if not slot or (enabled ~= 'on' and enabled ~= 'off') then
            sendError(player, 'syntax', 'Use !trust <index> rule <slot> <on|off>.')
            return
        end

        require('scripts/globals/smart_trust_rules').command(player, trustName, index, slot, enabled)
        return
    elseif verb == 'ability' or verb == 'abilities' then
        local slot, option, suffix
        if verb == 'ability' then
            slot, option, suffix = args:match('^(%d+)%s+(%d+)%s+(.+)$')
            if not slot then
                slot, option = args:match('^(%d+)%s+(%d+)$')
            end
        else
            slot = args:match('^(%d+)$')
        end

        require('scripts/globals/smart_trust_abilities').command(player, trustName, index, slot, option, suffix)
        return
    elseif bookOperations[verb] then
        if trustName ~= 'kupipi' then
            sendError(player, 'book', 'This Trust has no editable spell rule book.')
            return
        end

        require('scripts/globals/kupipi_gambits').command(player, bookOperations[verb] .. ' ' .. args)
        return
    end

    sendError(player, 'syntax', 'Use !trust list, !trust <index> show, !trust attack <t>, or !trust stop.')
end

return commandObj
