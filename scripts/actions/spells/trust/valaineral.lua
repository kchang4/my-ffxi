-----------------------------------
-- Trust: Valaineral
-----------------------------------
require('scripts/globals/smart_trusts')
local gambits = require('scripts/globals/valaineral_gambits')
local smartAbilities = require('scripts/globals/smart_trust_abilities')

---@type TSpellTrust
local spellObject = {}

spellObject.onMagicCastingCheck = function(caster, target, spell)
    return xi.trust.canCast(caster, spell)
end

spellObject.onSpellCast = function(caster, target, spell)
    -- Records of Eminence: Alter Ego: Valaineral
    if caster:getEminenceProgress(933) then
        xi.roe.onRecordTrigger(caster, 933)
    end

    return xi.trust.spawn(caster, spell)
end

spellObject.onMobSpawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.SPAWN)

    mob:setTrustAbilityLevels(smartAbilities.getAbilityLevels('valaineral'))
    local master = mob:getMaster()
    local profile = xi.smartTrusts.getProfile(master, 'valaineral')

    mob:setMobMod(xi.mobMod.CAN_SHIELD_BLOCK, 1)
    mob:setMobMod(xi.mobMod.CAN_PARRY, 3)

    local lvl = mob:getMainLvl()
    local shieldMasteryPower = 0

    if lvl >= 96 then
        shieldMasteryPower = 40
    elseif lvl >= 75 then
        shieldMasteryPower = 30
    elseif lvl >= 50 then
        shieldMasteryPower = 20
    elseif lvl >= 25 then
        shieldMasteryPower = 10
    end

    mob:setMod(xi.mod.SHIELD_MASTERY_TP, shieldMasteryPower)
    mob:setMod(xi.mod.SHIELDBLOCKRATE, 35)
    mob:addMod(xi.mod.SPELLINTERRUPT, 30)
    mob:addMod(xi.mod.CURE_POTENCY, 50)
    mob:addMod(xi.mod.FASTCAST, 30)
    mob:addMod(xi.mod.REFRESH, 2)
    mob:addMod(xi.mod.ENMITY, 25)
    mob:addMod(xi.mod.DMG, -800) -- Damage Taken -8%
    mob:addMod(xi.mod.HPP, 10)
    mob:addMod(xi.mod.MPP, 20)

    gambits.register(mob, profile)

    mob:setTrustTPSkillSettings(ai.tp.OPENER, ai.s.RANDOM, 2000)

    xi.smartTrusts.applyDistance(mob, profile, 'valaineral')

    mob:addListener('WEAPONSKILL_USE', 'VALAINERAL_WEAPONSKILL_USE', function(mobArg, target, skill, tp, action, damage)
        if skill:getID() == xi.mobSkill.URIEL_BLADE_1 then -- Uriel Blade
            -- Let the Blade of the Conqueror once again bring glory to the Kingdom!
            if math.randomInt(1, 100) <= 33 then
                if target:getID() == skill:getPrimaryTargetID() then
                    xi.trust.message(mobArg, xi.trust.messageOffset.SPECIAL_MOVE_1)
                end
            end

            mobArg:setLocalVar('[Gambit]LastUrielTime', GetSystemTime())
        end
    end)
end

spellObject.onMobDespawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DESPAWN)
end

spellObject.onMobDeath = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DEATH)
end

return spellObject
