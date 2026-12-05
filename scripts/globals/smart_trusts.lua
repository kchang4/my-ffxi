-----------------------------------
-- Smart Trust profiles
-----------------------------------
require('scripts/globals/magic')

xi = xi or {}
xi.smartTrusts = xi.smartTrusts or {}

local trustProfiles =
{
    valaineral =
    {
        charVar = 'SmartTrustVal',
        cureThresholds =
        {
            default = 50,
            early   = 70,
            late    = 25,
        },
    },
    kupipi =
    {
        charVar = 'SmartTrustKup',
        cureThresholds =
        {
            default = 75,
            early   = 90,
            late    = 50,
        },
    },
}

local profileOptions =
{
    join     = { 'on', 'off' },
    pull     = { 'melee', 'job' },
    cure     = { 'default', 'early', 'late' },
    distance = { 'default', 'melee', 'ranged' },
}

local function getOption(field, code)
    return profileOptions[field][code + 1]
end

local function getCode(field, selected)
    for code, option in ipairs(profileOptions[field]) do
        if option == selected then
            return code - 1
        end
    end

    return nil
end

xi.smartTrusts.isEnabled = function()
    return xi.settings.main.ENABLE_SMART_TRUSTS == 1
end

xi.smartTrusts.usesStock = function(player, name)
    return not xi.smartTrusts.isEnabled() or player:getCharVar('SmartTrustStock_' .. name) == 1
end

xi.smartTrusts.getProfile = function(player, trustName)
    local trust = trustProfiles[trustName]
    if not trust then
        return nil
    end

    local profile =
    {
        join     = profileOptions.join[1],
        pull     = profileOptions.pull[1],
        cure     = profileOptions.cure[1],
        distance = profileOptions.distance[1],
    }

    if xi.smartTrusts.usesStock(player, trustName) then
        return profile
    end

    local packed = player:getCharVar(trust.charVar)
    local joinCode = math.floor(packed / 1000)
    local pullCode = math.floor(packed / 100) % 10
    local cureCode = math.floor(packed / 10) % 10
    local distanceCode = packed % 10

    if
        packed < 0 or
        not getOption('join', joinCode) or
        not getOption('pull', pullCode) or
        not getOption('cure', cureCode) or
        not getOption('distance', distanceCode)
    then
        return profile
    end

    profile.join = getOption('join', joinCode)
    profile.pull = getOption('pull', pullCode)
    profile.cure = getOption('cure', cureCode)
    profile.distance = getOption('distance', distanceCode)

    return profile
end

xi.smartTrusts.saveProfile = function(player, trustName, join, pull, cure, distance)
    local trust = trustProfiles[trustName]
    local joinCode = getCode('join', join)
    local pullCode = getCode('pull', pull)
    local cureCode = getCode('cure', cure)
    local distanceCode = getCode('distance', distance)
    if not distance then
        distanceCode = trust and player:getCharVar(trust.charVar) % 10 or nil
    end

    if
        not xi.smartTrusts.isEnabled() or
        not trust or
        joinCode == nil or
        pullCode == nil or
        cureCode == nil or
        distanceCode == nil
    then
        return false
    end

    local packed = joinCode * 1000 + pullCode * 100 + cureCode * 10 + distanceCode
    local positionKey = string.format('SmartPos_%s', trustName)
    if distance and player:getCharVar(positionKey) ~= 0 then
        -- Persist an explicit legacy movement change and its profile together.
        player:setVolatileCharVar(trust.charVar, packed)
        player:setVolatileCharVar(positionKey, 0)
    else
        player:setCharVar(trust.charVar, packed)
    end

    return true
end

xi.smartTrusts.getCureThreshold = function(trustName, preset)
    local trust = trustProfiles[trustName]
    if not trust then
        return nil
    end

    return trust.cureThresholds[preset] or trust.cureThresholds.default
end

xi.smartTrusts.applyDistance = function(mob, profile, name)
    if require('scripts/globals/smart_trust_positions').apply(mob, name, profile) then
        return
    end

    if profile.distance == 'melee' then
        mob:setMobMod(xi.mobMod.TRUST_DISTANCE, xi.trust.movementType.MELEE)
    elseif profile.distance == 'ranged' then
        mob:setMobMod(xi.mobMod.TRUST_DISTANCE, xi.trust.movementType.MID_RANGE)
    end
end

return xi.smartTrusts
