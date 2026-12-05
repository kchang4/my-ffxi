-----------------------------------
-- Trust: Kupipi
-----------------------------------
require('scripts/globals/smart_trusts')
local gambits = require('scripts/globals/kupipi_gambits')
local abilities = require('scripts/globals/smart_trust_abilities')

---@type TSpellTrust
local spellObject = {}

spellObject.onMagicCastingCheck = function(caster, target, spell)
    return xi.trust.canCast(caster, spell)
end

spellObject.onSpellCast = function(caster, target, spell)
    local windurstFirstTrust = caster:getCharVar('WindurstFirstTrust')
    local zone = caster:getZoneID()

    if
        windurstFirstTrust == 1 and
        (zone == xi.zone.EAST_SARUTABARUTA or zone == xi.zone.WEST_SARUTABARUTA)
    then
        caster:setCharVar('WindurstFirstTrust', 2)
    end

    return xi.trust.spawn(caster, spell)
end

spellObject.onMobSpawn = function(mob)
    mob:setTrustAbilityLevels(abilities.getAbilityLevels('kupipi'))
    xi.trust.teamworkMessage(mob, {
        [xi.magic.spell.SHANTOTTO] = xi.trust.messageOffset.TEAMWORK_1,
        [xi.magic.spell.STAR_SIBYL] = xi.trust.messageOffset.TEAMWORK_2,
    })

    local profile = xi.smartTrusts.getProfile(mob:getMaster(), 'kupipi')
    gambits.register(mob, profile)

    mob:setMobMod(xi.mobMod.TRUST_DISTANCE, xi.trust.movementType.NO_MOVE)
    xi.smartTrusts.applyDistance(mob, profile, 'kupipi')
end

spellObject.onMobDespawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DESPAWN)
end

spellObject.onMobDeath = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DEATH)
end

return spellObject
