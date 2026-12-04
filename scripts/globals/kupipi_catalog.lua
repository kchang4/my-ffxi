-----------------------------------
-- Kupipi's editable vocabulary. Native enum IDs are sent by the server.
-----------------------------------
require('scripts/globals/gambits')

local catalog = {}
catalog.targets =
{
    SELF = { 'Kupipi', 'ally' },
    PARTY = { 'Party member', 'ally' },
    TARGET = { 'Current enemy', 'enemy' },
    MASTER = { 'Summoner', 'ally' },
    TANK = { 'Party Paladin or Rune Fencer', 'ally' },
    MELEE = { 'Party melee', 'ally' },
    RANGED = { 'Party ranged fighter', 'ally' },
    CASTER = { 'Party caster', 'ally' },
    TOP_ENMITY = { 'Party member with highest enmity', 'ally' },
    CURILLA = { 'Curilla', 'ally' },
    PARTY_DEAD = { 'Dead party member', 'ally', 'No allowed spell can target the dead.' },
    PARTY_MULTI = { 'Multiple party members', 'ally', 'Native target selection is not implemented.' },
    TRIGGER_SELF_ACTION_TARGET = { 'Check Kupipi and act on enemy', 'enemy' },
    TRIGGER_TARGET_ACTION_SELF = { 'Check enemy and act on Kupipi', 'ally' },
}

-- Name, argument kind, optional reason the predicate cannot be edited here.
catalog.conditions =
{
    ALWAYS = { 'Always', 'none' },
    HPP_LT = { 'HP below percent', 'hp' },
    HPP_GTE = { 'HP at least percent', 'hp' },
    MPP_LT = { 'MP below percent', 'mp' },
    MPP_GTE = { 'MP at least percent', 'mp' },
    TP_LT = { 'TP below', 'tp' },
    TP_GTE = { 'TP at least', 'tp' },
    LVL_LT = { 'Level below', 'level' },
    LVL_GTE = { 'Level at least', 'level' },
    STATUS = { 'Has status effect', 'effect' },
    NOT_STATUS = { 'Lacks status effect', 'effect' },
    STATUS_FLAG = { 'Has effect with flag', 'flag' },
    HAS_TOP_ENMITY = { 'Kupipi has enemy attention', 'none' },
    NOT_HAS_TOP_ENMITY = { 'Kupipi lacks enemy attention', 'none' },
    SC_AVAILABLE = { 'An opening weapon skill can now be chained', 'none' },
    NOT_SC_AVAILABLE = { 'No skillchain effect', 'none' },
    MB_AVAILABLE = { 'Magic burst available', 'none' },
    READYING_WS = { 'Readying weapon skill', 'none' },
    READYING_MS = { 'Readying monster skill', 'none' },
    READYING_JA = { 'Using job ability', 'none' },
    CASTING_MA = { 'Casting magic', 'none' },
    CASTING_DEBUFF = { 'Casting debuff magic', 'none' },
    RANDOM = { 'Random chance percent', 'chance' },
    NO_SAMBA = { 'Lacks Drain or Haste Samba', 'none' },
    NO_STORM = { 'Lacks storm effect', 'none' },
    PT_HAS_TANK = { 'Party has a Paladin, Ninja, or Rune Fencer', 'none' },
    NOT_PT_HAS_TANK = { 'Party has no Paladin, Ninja, or Rune Fencer', 'none' },
    IS_ECOSYSTEM = { 'Is ecosystem', 'ecosystem' },
    HP_MISSING = { 'Missing at least HP', 'missing' },
    CASTING_ELEMENT_MA = { 'Casting fire, ice, wind, earth, lightning, or water magic', 'none' },
    CAST_ELE_MA_SELF = { 'Casting fire, ice, wind, earth, lightning, or water magic on Kupipi', 'none' },
    CASTING_ELE_MA_AOE = { 'Casting area magic of fire, ice, wind, earth, lightning, or water', 'none' },
    NEED_ELE_BAREFFECT = { 'Needs elemental bar effect', 'none', 'Requires a bar spell action outside this book.' },
    NO_MAX_RUNE = { 'Below maximum runes', 'none', 'Kupipi does not use runes.' },
    HAS_RUNES = { 'Has runes', 'none' },
    LUNGE_MB_AVAILABLE = { 'Lunge magic burst available', 'none', 'Requires rune and Lunge actions.' },
    SUB_ANIMATION = { 'Sub animation equals', 'none', 'Internal animation values are not editable.' },
    JA_ON_COOLDOWN = { 'Job ability has recast time', 'none', 'Native check reads ability data, not live cooldown.' },
    VAL_URIEL_CHECK = { 'Valaineral Uriel Blade check', 'none', 'Specific to Valaineral.' },
    TIMER = { 'Timer interval in seconds', 'time' },
}

catalog.actions =
{
    { 'Cure I', 1, 'ally', 'SPECIFIC', 'CURE' },
    { 'Highest available Cure', 1, 'ally', 'HIGHEST', 'CURE' },
    { 'Highest available Protectra', 2, 'ally', 'HIGHEST', 'PROTECTRA' },
    { 'Highest available Shellra', 2, 'ally', 'HIGHEST', 'SHELLRA' },
    { 'Poisona', 3, 'ally', 'SPECIFIC', 'POISONA' },
    { 'Paralyna', 3, 'ally', 'SPECIFIC', 'PARALYNA' },
    { 'Blindna', 3, 'ally', 'SPECIFIC', 'BLINDNA' },
    { 'Silena', 3, 'ally', 'SPECIFIC', 'SILENA' },
    { 'Stona', 3, 'ally', 'SPECIFIC', 'STONA' },
    { 'Viruna', 3, 'ally', 'SPECIFIC', 'VIRUNA' },
    { 'Cursna', 3, 'ally', 'SPECIFIC', 'CURSNA' },
    { 'Erase', 3, 'ally', 'SPECIFIC', 'ERASE' },
    { 'Highest available Paralyze', 4, 'enemy', 'HIGHEST', 'PARALYZE' },
    { 'Highest available Slow', 4, 'enemy', 'HIGHEST', 'SLOW' },
    { 'Flash', 4, 'enemy', 'SPECIFIC', 'FLASH' },
    { 'Cure II', 1, 'ally', 'SPECIFIC', 'CURE_II' },
    { 'Cure III', 1, 'ally', 'SPECIFIC', 'CURE_III' },
    { 'Cure IV', 1, 'ally', 'SPECIFIC', 'CURE_IV' },
    { 'Cure V', 1, 'ally', 'SPECIFIC', 'CURE_V' },
    { 'Cure VI', 1, 'ally', 'SPECIFIC', 'CURE_VI' },
    { 'Protectra I', 2, 'ally', 'SPECIFIC', 'PROTECTRA' },
    { 'Protectra II', 2, 'ally', 'SPECIFIC', 'PROTECTRA_II' },
    { 'Protectra III', 2, 'ally', 'SPECIFIC', 'PROTECTRA_III' },
    { 'Protectra IV', 2, 'ally', 'SPECIFIC', 'PROTECTRA_IV' },
    { 'Protectra V', 2, 'ally', 'SPECIFIC', 'PROTECTRA_V' },
    { 'Shellra I', 2, 'ally', 'SPECIFIC', 'SHELLRA' },
    { 'Shellra II', 2, 'ally', 'SPECIFIC', 'SHELLRA_II' },
    { 'Shellra III', 2, 'ally', 'SPECIFIC', 'SHELLRA_III' },
    { 'Shellra IV', 2, 'ally', 'SPECIFIC', 'SHELLRA_IV' },
    { 'Shellra V', 2, 'ally', 'SPECIFIC', 'SHELLRA_V' },
    { 'Paralyze', 4, 'enemy', 'SPECIFIC', 'PARALYZE' },
    { 'Slow', 4, 'enemy', 'SPECIFIC', 'SLOW' },
}

catalog.effects =
{
    'SLEEP_I', 'SLEEP_II', 'PROTECT', 'SHELL', 'POISON', 'PARALYSIS', 'BLINDNESS',
    'SILENCE', 'PETRIFICATION', 'DISEASE', 'CURSE_I', 'SLOW', 'FLASH',
    'ATTACK_DOWN', 'DEFENSE_DOWN', 'BIND', 'WEIGHT',
}
catalog.flags = { 'ERASABLE' }
catalog.delays = { 0, 15, 30, 60, 120, 300 }

local spellLevels
local actionCache = {}
local recordCache
local extraIds = {}

-- Materialize any additional spells a server assigned to Kupipi. Derive their
-- IDs from native spell IDs so adding/removing a spell never remaps a saved rule.
local function loadRepertoire()
    if spellLevels then
        return
    end

    local loaded = GetTrustSpellLevels(xi.magic.spell.KUPIPI)
    if type(loaded) ~= 'table' or not next(loaded) then
        return
    end

    spellLevels = loaded
    local known = {}
    for _, action in ipairs(catalog.actions) do
        if action[4] == 'SPECIFIC' then
            known[xi.magic.spell[action[5]]] = true
        end
    end

    for spellId, entry in pairs(loaded) do
        if not known[spellId] then
            local flags = entry.targetFlags
            local side = bit.band(flags, xi.targetType.ENEMY) ~= 0 and 'enemy' or 'ally'
            local section = entry.isDebuff and 4 or 5
            if entry.isRaise then
                side = 'dead'
                catalog.targets.PARTY_DEAD = { 'Fallen party member', 'dead' }
            end

            local name = entry.name:gsub('_', ' '):gsub('(%a)([%w]*)', function(first, rest)
                local word = string.format('%s%s', first, rest)
                return word:match('^[ivx]+$') and word:upper() or string.format('%s%s', first:upper(), rest)
            end)

            local id = 32 + spellId
            catalog.actions[id] = { name, section, side, 'SPECIFIC', spellId }
            table.insert(extraIds, id)
        end
    end

    table.sort(extraIds)
end

catalog.getAction = function(id)
    loadRepertoire()
    return catalog.actions[id]
end

catalog.actionDetails = function(action)
    loadRepertoire()
    if actionCache[action] then
        return unpack(actionCache[action])
    end

    if not spellLevels then
        return 'Trust spell list is not available yet.', action[1]
    end

    local minimum
    if action[4] == 'SPECIFIC' then
        local id = type(action[5]) == 'number' and action[5] or xi.magic.spell[action[5]]
        local entry = spellLevels[id]
        minimum = entry and entry.minLevel
    else
        for _, entry in pairs(spellLevels) do
            if
                entry.family == xi.magic.spellFamily[action[5]] and
                (not minimum or entry.minLevel < minimum)
            then
                minimum = entry.minLevel
            end
        end
    end

    if not minimum then
        actionCache[action] = { 'Not present in Kupipi spell list.', action[1] }
        return unpack(actionCache[action])
    end

    actionCache[action] = { '-', string.format('%s (Lv. %d)', action[1], minimum) }
    return unpack(actionCache[action])
end

-- Build a deterministic snapshot from the actual enum tables, including future keys.
catalog.records = function()
    if recordCache then
        return recordCache
    end

    loadRepertoire()
    local records = {}
    local groups =
    {
        { 'T', ai.t, catalog.targets },
        { 'C', ai.c, catalog.conditions },
        { 'R', ai.r,
            {
                ATTACK = { 'Melee attack', '-', 'This book only casts spells.' },
                RATTACK = { 'Ranged attack', '-', 'Kupipi has no ranged attack action here.' },
                MA = { 'Cast magic', '-' },
                JA = { 'Use a job ability', '-', 'Kupipi has no assigned gambit job abilities.' },
                WS = { 'Weapon skill', '-', 'Native trust skills run outside this spell book.' },
                MS = { 'Monster skill', '-', 'Kupipi has no monster skill action here.' },
                ANIM_STRING = { 'Animation string', '-', 'Animation actions are not editable.' },
            },
        },
        { 'S', ai.s,
            {
                HIGHEST = { 'Highest available spell', '-' },
                LOWEST = { 'Lowest spell', '-', 'Native magic selector is not implemented.' },
                SPECIFIC = { 'Specific spell', '-' },
                RANDOM = { 'Random choice', '-', 'Not implemented for magic actions.' },
                MB_ELEMENT = { 'Magic burst element', '-', 'No elemental burst spell actions are allowed.' },
                SPECIAL_AYAME = { 'Ayame weapon skill', '-', 'Specific to Ayame.' },
                SPECIAL_AUGUST = { 'August weapon skill', '-', 'Specific to August.' },
                BEST_AGAINST_TARGET = { 'Best against target', '-', 'No elemental damage spell actions are allowed.' },
                BEST_SAMBA = { 'Best Samba', '-', 'Kupipi has no Samba action.' },
                HIGHEST_WALTZ = { 'Highest Waltz', '-', 'Kupipi has no Waltz action.' },
                ENTRUSTED = { 'Entrusted geomancy', '-', 'Kupipi has no geomancy action.' },
                BEST_INDI = { 'Best Indi spell', '-', 'Kupipi has no Indi spell action.' },
                STORM_DAY = { 'Storm for current day', '-', 'Kupipi has no storm spell action.' },
                HELIX_DAY = { 'Helix for current day', '-', 'Kupipi has no helix spell action.' },
                EN_MOB_WEAKNESS = { 'Enspell for enemy weakness', '-', 'Kupipi has no enspell action.' },
                STORM_MOB_WEAKNESS = { 'Storm for enemy weakness', '-', 'Kupipi has no storm spell action.' },
                HELIX_MOB_WEAKNESS = { 'Helix for enemy weakness', '-', 'Kupipi has no helix spell action.' },
                DEF_BAR_ELEMENT = { 'Defensive elemental bar spell', '-', 'No bar spell actions are allowed.' },
                RUNE_DAY = { 'Rune for current day', '-', 'Kupipi has no rune action.' },
                RANDOM_ANIMATION = { 'Random animation', '-', 'Animation actions are not editable.' },
            },
        },
    }
    for _, group in ipairs(groups) do
        local entries = {}
        for key, id in pairs(group[2]) do
            local def = group[3][key]
            local name = key:lower():gsub('_', ' '):gsub('^%l', string.upper)
            local reason = 'This server option has no editor support yet.'
            local extra = '-'
            if def then
                name = def[1]
                extra = def[2]
                reason = def[3] or '-'
            end

            table.insert(entries, { group[1], id, name, reason, extra })
        end

        table.sort(entries, function(a, b)
            return a[2] < b[2]
        end)

        for _, entry in ipairs(entries) do
            table.insert(records, entry)
        end
    end

    local actionIds = {}
    for id = 1, 32 do
        table.insert(actionIds, id)
    end

    for _, id in ipairs(extraIds) do
        table.insert(actionIds, id)
    end

    for _, id in ipairs(actionIds) do
        local action = catalog.actions[id]
        local reason, name = catalog.actionDetails(action)
        table.insert(records, { 'A', id, name, reason, string.format('%d:%s', action[2], action[3]) })
    end

    for _, group in ipairs({ { 'E', xi.effect, catalog.effects }, { 'F', xi.effectFlag, catalog.flags } }) do
        for _, key in ipairs(group[3]) do
            table.insert(records, { group[1], group[2][key], key:lower():gsub('_', ' '):gsub('^%l', string.upper):gsub(' i$', ' I'):gsub(' ii$', ' II'), '-', '-' })
        end
    end

    local ecosystems = {}
    for key, id in pairs(xi.ecosystem) do
        table.insert(ecosystems, { 'B', id, key:lower():gsub('_', ' '):gsub('^%l', string.upper):gsub(' i$', ' I'):gsub(' ii$', ' II'), '-', '-' })
    end

    table.sort(ecosystems, function(a, b)
        return a[2] < b[2]
    end)

    for _, entry in ipairs(ecosystems) do
        table.insert(records, entry)
    end

    if spellLevels then
        recordCache = records
    end

    return records
end

return catalog
