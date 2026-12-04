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

local supportedTrustsById =
{
    [xi.magic.spell.VALAINERAL] = 'valaineral',
    [xi.magic.spell.KUPIPI]     = 'kupipi',
}

local trustDisplayNames =
{
    valaineral = 'Valaineral',
    kupipi     = 'Kupipi',
}

local function sendError(player, code, detail)
    player:printToPlayer(string.format('TRUSTERR|%s|%s', code, detail), xi.msg.channel.SYSTEM_3)
end

local function sendActionStatus(player, action, detail)
    player:printToPlayer(string.format('TRUSTOK|%s|%s', action, detail), xi.msg.channel.SYSTEM_3)
end

local function sendProfile(player, trustName)
    local profile = xi.smartTrusts.getProfile(player, trustName)
    if not profile then
        sendError(player, 'trust', 'Use valaineral or kupipi.')
        return
    end

    player:printToPlayer(
        string.format('TRUSTCFG|%s|%s|%s|%s|%s', trustName, profile.join, profile.pull, profile.cure, profile.distance),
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
            local trustName = supportedTrustsById[member:getTrustID()]
            if trustName then
                table.insert(trusts, { entity = member, name = trustName })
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
        sendError(player, 'syntax', 'Use !trust attack <target>, !trust stop, or !trust <name> pull <target>.')
        return
    end

    input = string.lower(string.match(input, '^%s*(.-)%s*$'))

    local abilityTrust, abilitySlot = string.match(input, '^abilities%s+(%S+)%s+(%S+)$')
    if abilityTrust then
        require('scripts/globals/smart_trust_abilities').command(player, abilityTrust, abilitySlot, nil)
        return
    end

    local saveAbilityTrust, saveAbilitySlot, abilityOption = string.match(input, '^ability%s+(%S+)%s+(%S+)%s+(%S+)$')
    if saveAbilityTrust then
        require('scripts/globals/smart_trust_abilities').command(player, saveAbilityTrust, saveAbilitySlot, abilityOption)
        return
    end

    local bookInput = input:match('^book (.+)$')
    if bookInput then
        require('scripts/globals/kupipi_gambits').command(player, bookInput)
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
                    table.insert(joinedNames, trustDisplayNames[trust.name])
                else
                    table.insert(rejectedNames, trustDisplayNames[trust.name])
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
                    table.insert(skippedNames, trustDisplayNames[trust.name])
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

    local trustName, requestedTarget = string.match(input, '^(%S+)%s+pull%s+(.+)$')
    if trustName then
        requestedTarget = string.match(requestedTarget, '^%s*(.-)%s*$')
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

            sendActionStatus(player, 'pull', string.format('%s was ordered to pull using %s.', trustDisplayNames[trustName], method))
        else
            sendError(player, 'order', string.format('%s did not accept the pull order.', trustDisplayNames[trustName]))
        end

        return
    end

    local trustToShow = string.match(input, '^show%s+(%S+)$')
    if trustToShow then
        sendProfile(player, trustToShow)
        return
    end

    local trustNameToSave, join, pull, cure, distance = string.match(input, '^config%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)$')
    if trustNameToSave then
        if not xi.smartTrusts.saveProfile(player, trustNameToSave, join, pull, cure, distance) then
            sendError(player, 'config', 'Use join on/off, pull melee/job, cure default/early/late, distance default/melee/ranged.')
            return
        end

        sendProfile(player, trustNameToSave)
        return
    end

    local trustRules = string.match(input, '^rules%s+(%S+)$')
    if trustRules then
        require('scripts/globals/smart_trust_rules').command(player, trustRules, nil, nil)
        return
    end

    local rulesTrust, slot, enabled = string.match(input, '^rule%s+(%S+)%s+(%S+)%s+(%S+)$')
    if rulesTrust then
        if enabled ~= 'on' and enabled ~= 'off' then
            sendError(player, 'syntax', 'Use !trust rule <name> <slot> <on|off>.')
            return
        end

        require('scripts/globals/smart_trust_rules').command(player, rulesTrust, slot, enabled)
        return
    end

    sendError(player, 'syntax', 'Use !trust show/config/rules/rule/abilities/ability, attack, stop, or <name> pull.')
end

return commandObj
