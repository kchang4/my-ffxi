-----------------------------------
-- Stock priorities shared by Valaineral's AI and the player command catalog.
-----------------------------------
local abilities = require('scripts/globals/smart_trust_abilities')
local gambits = {}

local function visit(addGambit, lvl, cureThreshold)
    if lvl >= 1 then
        addGambit(1, ai.t.TARGET, { ai.c.VAL_URIEL_CHECK, 0 }, { ai.r.MS, ai.s.SPECIFIC, xi.mobSkill.URIEL_BLADE_1 })
    end

    addGambit(2, ai.t.SELF, { ai.c.ALWAYS, 0 })
    addGambit(3, ai.t.SELF, { ai.c.NOT_STATUS, xi.effect.SENTINEL })
    addGambit(4, ai.t.SELF, { { ai.c.MPP_LT,         50             }, { ai.c.TP_GTE,     1000               } })
    addGambit(5, ai.t.SELF, { { ai.c.JA_ON_COOLDOWN, xi.ja.SENTINEL }, { ai.c.NOT_STATUS, xi.effect.SENTINEL } })
    addGambit(6, ai.t.TARGET, { ai.c.STATUS, xi.effect.MANAFONT    })
    addGambit(7, ai.t.TARGET, { ai.c.STATUS, xi.effect.CHAINSPELL  })
    addGambit(8, ai.t.TARGET, { ai.c.STATUS, xi.effect.ASTRAL_FLOW })
    addGambit(9, ai.t.SELF, { ai.c.NOT_STATUS, xi.effect.MAJESTY })
    addGambit(10, ai.t.TARGET, { ai.c.CASTING_DEBUFF, 0               })
    addGambit(11, ai.t.TARGET, { ai.c.NOT_STATUS,     xi.effect.FLASH })

    addGambit(12, ai.t.SELF,   { ai.c.NOT_STATUS, xi.effect.PROTECT  }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.PROTECT })
    addGambit(13, ai.t.TARGET, { ai.c.NOT_STATUS, xi.effect.FLASH    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.FLASH        })
    addGambit(14, ai.t.SELF,   { ai.c.NOT_STATUS, xi.effect.REPRISAL }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.REPRISAL     })
    addGambit(15, ai.t.PARTY,  { ai.c.HPP_LT,     cureThreshold      }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.CURE    })
    addGambit(16, ai.t.SELF,   { ai.c.HPP_LT,     70                 }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.CURE    })
    addGambit(17, ai.t.SELF,   { ai.c.NOT_STATUS, xi.effect.ENLIGHT  }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.ENLIGHT      })
    addGambit(18, ai.t.SELF,   { ai.c.NOT_STATUS, xi.effect.PHALANX  }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.PHALANX      })
    addGambit(19, ai.t.PARTY,  { ai.c.STATUS,     xi.effect.SLEEP_I  }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE         })
end

gambits.register = function(mob, profile)
    local rules = require('scripts/globals/smart_trust_rules')
    local addGambit = abilities.forTrust(mob, 'valaineral', rules.forTrust(mob, 'valaineral'))
    visit(addGambit, mob:getMainLvl(), xi.smartTrusts.getCureThreshold('valaineral', profile.cure))
end

gambits.template = function(slot)
    local result
    visit(function(index, target, conditions, action)
        if index == slot then
            local ability, level = abilities.stockGrant('valaineral', slot)
            result = { target, conditions, action or { ai.r.JA, ai.s.SPECIFIC, ability }, 0, level or 1 }
        end
    end, 99, xi.smartTrusts.getCureThreshold('valaineral', 'default'))

    return result
end

return gambits
