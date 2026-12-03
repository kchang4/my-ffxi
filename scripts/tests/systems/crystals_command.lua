-----------------------------------
-- Tests for the !crystals command (scripts/commands/crystals.lua)
-----------------------------------
describe('!crystals command', function()
    ---@type CClientEntityPair
    local player

    local MAX_STORED = 5000

    local elements =
    {
        { name = 'fire',      label = 'Fire',      column = 'fire_crystals',      crystal = xi.item.FIRE_CRYSTAL,      cluster = xi.item.FIRE_CLUSTER      },
        { name = 'ice',       label = 'Ice',       column = 'ice_crystals',       crystal = xi.item.ICE_CRYSTAL,       cluster = xi.item.ICE_CLUSTER       },
        { name = 'wind',      label = 'Wind',      column = 'wind_crystals',      crystal = xi.item.WIND_CRYSTAL,      cluster = xi.item.WIND_CLUSTER      },
        { name = 'earth',     label = 'Earth',     column = 'earth_crystals',     crystal = xi.item.EARTH_CRYSTAL,     cluster = xi.item.EARTH_CLUSTER     },
        { name = 'lightning', label = 'Lightning', column = 'lightning_crystals', crystal = xi.item.LIGHTNING_CRYSTAL, cluster = xi.item.LIGHTNING_CLUSTER },
        { name = 'water',     label = 'Water',     column = 'water_crystals',     crystal = xi.item.WATER_CRYSTAL,     cluster = xi.item.WATER_CLUSTER     },
        { name = 'light',     label = 'Light',     column = 'light_crystals',     crystal = xi.item.LIGHT_CRYSTAL,     cluster = xi.item.LIGHT_CLUSTER     },
        { name = 'dark',      label = 'Dark',      column = 'dark_crystals',      crystal = xi.item.DARK_CRYSTAL,      cluster = xi.item.DARK_CLUSTER      },
    }

    local dark = elements[8]
    local fire = elements[1]

    -- The eight synthesis crafts. Fishing, Synergy and digging must NOT unlock the command.
    local qualifyingCrafts =
    {
        xi.skill.WOODWORKING,
        xi.skill.SMITHING,
        xi.skill.GOLDSMITHING,
        xi.skill.CLOTHCRAFT,
        xi.skill.LEATHERCRAFT,
        xi.skill.BONECRAFT,
        xi.skill.ALCHEMY,
        xi.skill.COOKING,
    }

    local nonQualifyingSkills =
    {
        { name = 'fishing', skill = xi.skill.FISHING },
        { name = 'synergy', skill = xi.skill.SYNERGY },
        { name = 'digging', skill = xi.skill.DIG },
    }

    -----------------------------------
    -- Helpers
    -----------------------------------
    local function readStr(pkt, startIdx, maxLen)
        local s = ''
        for i = 0, maxLen - 1 do
            local byte = pkt.data[startIdx + i]
            if byte == nil or byte == 0 then
                break
            end

            s = string.format('%s%s', s, string.char(byte))
        end

        return s
    end

    -- Every chat line (0x017) the server pushed to the player since the last clear.
    local function chatLines()
        local lines = {}
        for _, pkt in pairs(player.packets:getIncoming()) do
            if pkt.type == 0x017 then
                table.insert(lines, readStr(pkt, 23, pkt.size - 23))
            end
        end

        return lines
    end

    -- Runs the command exactly as the command handler would, and returns everything it printed.
    local function run(...)
        player.packets:clear()
        xi.commands.crystals.onTrigger(player, ...)

        return chatLines()
    end

    local function contains(lines, text)
        for _, line in ipairs(lines) do
            if string.find(line, text, 1, true) then
                return true
            end
        end

        return false
    end

    local function invCount(itemId)
        local total = 0
        for _, item in ipairs(player:getItems(xi.inv.INVENTORY)) do
            if item:getID() == itemId then
                total = total + item:getQuantity()
            end
        end

        return total
    end

    local function stored(element)
        return player:getCurrency(element.column)
    end

    -- Loose crystals and clusters together, expressed as crystals.
    local function totalValue(element)
        return stored(element) + invCount(element.crystal) + 12 * invCount(element.cluster)
    end

    local function fillInventoryLeavingFree(freeSlots)
        while player:getFreeSlotsCount() > freeSlots do
            player:addItem(xi.item.BRONZE_SWORD)
        end
    end

    local function expectEq(label, actual, expected)
        assert(actual == expected, string.format('%s: expected %s, saw %s', label, tostring(expected), tostring(actual)))
    end

    local function expectBlockedByRank(lines)
        assert(#lines == 1, string.format('expected exactly one line, saw %d', #lines))
        assert(string.find(lines[1], 'Expert', 1, true), 'expected the Expert rank message, saw: ' .. lines[1])
    end

    before_each(function()
        player = xi.test.world:spawnPlayer(
            {
                zone = xi.zone.SOUTHERN_SAN_DORIA,
            })

        -- Most tests want a qualified player. The rank gate tests reset this.
        player:setSkillRank(xi.skill.SMITHING, xi.craftRank.EXPERT)
    end)

    -----------------------------------
    -- Craft rank requirement
    -----------------------------------
    describe('craft rank requirement', function()
        local function clearRanks()
            for _, skill in ipairs(qualifyingCrafts) do
                player:setSkillRank(skill, 0)
            end

            for _, entry in ipairs(nonQualifyingSkills) do
                player:setSkillRank(entry.skill, 0)
            end
        end

        it('blocks every sub command when no craft is Expert', function()
            clearRanks()
            player:setCurrency(dark.column, 25)
            player:addItem(dark.crystal, 5)

            expectBlockedByRank(run())
            expectBlockedByRank(run('help'))
            expectBlockedByRank(run('status'))
            expectBlockedByRank(run('deposit', 'all'))
            expectBlockedByRank(run('withdraw', 'dark', 'all'))
            expectBlockedByRank(run('anything_else'))

            expectEq('stored is untouched', stored(dark), 25)
            expectEq('inventory is untouched', invCount(dark.crystal), 5)
        end)

        for _, entry in ipairs(nonQualifyingSkills) do
            it(string.format('does not count %s, even at Expert rank', entry.name), function()
                clearRanks()
                player:setSkillRank(entry.skill, xi.craftRank.EXPERT)

                expectBlockedByRank(run('status'))
            end)
        end

        it('does not unlock one rank below Expert (Veteran)', function()
            clearRanks()
            for _, skill in ipairs(qualifyingCrafts) do
                player:setSkillRank(skill, xi.craftRank.VETERAN)
            end

            expectBlockedByRank(run('status'))
        end)

        for _, skill in ipairs(qualifyingCrafts) do
            it(string.format('unlocks with Expert in craft skill %d alone', skill), function()
                clearRanks()
                player:setSkillRank(skill, xi.craftRank.EXPERT)

                local lines = run('status')
                expectEq('status line count', #lines, 8)
            end)
        end

        it('stays unlocked above Expert rank', function()
            clearRanks()
            player:setSkillRank(xi.skill.COOKING, xi.craftRank.GRANDMASTER)

            expectEq('status line count', #run('status'), 8)
        end)

        it('is checked on every use, not remembered', function()
            expectEq('qualified status line count', #run('status'), 8)

            clearRanks()
            expectBlockedByRank(run('status'))

            player:setSkillRank(xi.skill.ALCHEMY, xi.craftRank.EXPERT)
            expectEq('requalified status line count', #run('status'), 8)
        end)

        it('is not satisfied by other skills mixed in with a non-qualifying Expert', function()
            clearRanks()
            player:setSkillRank(xi.skill.FISHING, xi.craftRank.EXPERT)
            player:setSkillRank(xi.skill.SMITHING, xi.craftRank.VETERAN)

            expectBlockedByRank(run('status'))
        end)
    end)

    -----------------------------------
    -- help
    -----------------------------------
    describe('help', function()
        it('lists every command when called with no arguments', function()
            local lines = run()

            assert(contains(lines, '!crystals status'), 'missing status')
            assert(contains(lines, '!crystals deposit all'), 'missing deposit')
            assert(contains(lines, '!crystals withdraw <element> all'), 'missing withdraw all')
            assert(contains(lines, '!crystals withdraw <element> <amount>'), 'missing withdraw amount')
            assert(contains(lines, '!crystals help'), 'missing help')
        end)

        it('includes an example for each command', function()
            local lines = run('help')

            assert(contains(lines, 'e.g. !crystals status'), 'missing status example')
            assert(contains(lines, 'e.g. !crystals deposit all'), 'missing deposit example')
            assert(contains(lines, 'e.g. !crystals withdraw dark all'), 'missing withdraw all example')
            assert(contains(lines, 'e.g. !crystals withdraw fire 250'), 'missing withdraw amount example')
        end)

        it('prints the same thing for no argument and for help', function()
            local noArg = run()
            local help  = run('help')

            expectEq('line count', #help, #noArg)
            for i = 1, #help do
                expectEq('line ' .. i, help[i], noArg[i])
            end
        end)

        it('is case insensitive', function()
            assert(#run('HELP') > 5, 'HELP should print the help list')
        end)

        it('reports an unknown sub command and then shows help', function()
            local lines = run('bogus')

            assert(contains(lines, 'Unknown option "bogus"'), 'missing unknown option message')
            assert(contains(lines, '!crystals deposit all'), 'help list should follow')
        end)

        it('does not change any state', function()
            player:setCurrency(dark.column, 77)
            player:addItem(dark.crystal, 3)

            run()
            run('help')
            run('bogus')

            expectEq('stored', stored(dark), 77)
            expectEq('inventory', invCount(dark.crystal), 3)
        end)
    end)

    -----------------------------------
    -- status
    -----------------------------------
    describe('status', function()
        it('prints all eight elements in menu order with their stored counts', function()
            local values = { 4, 3, 4543, 243, 343, 22, 22, 22 }
            for i, element in ipairs(elements) do
                player:setCurrency(element.column, values[i])
            end

            local lines = run('status')

            expectEq('line count', #lines, 8)
            expectEq('fire', lines[1], 'Fire crystals: 4')
            expectEq('ice', lines[2], 'Ice crystals: 3')
            expectEq('wind', lines[3], 'Wind crystals: 4543')
            expectEq('earth', lines[4], 'Earth crystals: 243')
            expectEq('lightning', lines[5], 'Lightning crystals: 343')
            expectEq('water', lines[6], 'Water crystals: 22')
            expectEq('light', lines[7], 'Light crystals: 22')
            expectEq('dark', lines[8], 'Dark crystals: 22')
        end)

        it('shows zeros for a fresh character', function()
            local lines = run('status')

            expectEq('line count', #lines, 8)
            for i, element in ipairs(elements) do
                expectEq(element.name, lines[i], string.format('%s crystals: 0', element.label))
            end
        end)

        it('shows the maximum', function()
            player:setCurrency(fire.column, MAX_STORED)

            expectEq('fire', run('status')[1], 'Fire crystals: 5000')
        end)

        it('does not count crystals sitting in the inventory', function()
            player:addItem(fire.crystal, 12)
            player:addItem(fire.cluster, 2)

            expectEq('fire', run('status')[1], 'Fire crystals: 0')
        end)

        it('is case insensitive', function()
            expectEq('line count', #run('STATUS'), 8)
        end)

        it('does not change any state', function()
            player:setCurrency(fire.column, 10)
            player:addItem(fire.crystal, 4)

            run('status')

            expectEq('stored', stored(fire), 10)
            expectEq('inventory', invCount(fire.crystal), 4)
        end)
    end)

    -----------------------------------
    -- deposit all
    -----------------------------------
    describe('deposit all', function()
        it('stores loose crystals', function()
            player:addItem(dark.crystal, 7)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 7)
            expectEq('inventory', invCount(dark.crystal), 0)
        end)

        it('stores a full stack of crystals', function()
            player:addItem(dark.crystal, 12)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 12)
            expectEq('inventory', invCount(dark.crystal), 0)
        end)

        it('stores crystals spread over several stacks', function()
            player:addItem(dark.crystal, 30)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 30)
            expectEq('inventory', invCount(dark.crystal), 0)
        end)

        it('counts a cluster as 12 crystals', function()
            player:addItem(dark.cluster, 1)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 12)
            expectEq('clusters left', invCount(dark.cluster), 0)
        end)

        it('stores clusters spread over several stacks', function()
            player:addItem(dark.cluster, 15)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 180)
            expectEq('clusters left', invCount(dark.cluster), 0)
        end)

        it('stores crystals and clusters together', function()
            player:addItem(fire.crystal, 5)
            player:addItem(fire.cluster, 3)

            run('deposit', 'all')

            expectEq('stored', stored(fire), 41)
            expectEq('crystals left', invCount(fire.crystal), 0)
            expectEq('clusters left', invCount(fire.cluster), 0)
        end)

        it('adds to what is already stored', function()
            player:setCurrency(dark.column, 100)
            player:addItem(dark.crystal, 20)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 120)
        end)

        it('deposits every element in one go', function()
            for i, element in ipairs(elements) do
                player:addItem(element.crystal, i)
            end

            run('deposit', 'all')

            for i, element in ipairs(elements) do
                expectEq(element.name .. ' stored', stored(element), i)
                expectEq(element.name .. ' left', invCount(element.crystal), 0)
            end
        end)

        it('leaves other elements and other items alone', function()
            player:addItem(dark.crystal, 4)
            player:addItem(xi.item.BRONZE_SWORD)
            player:setCurrency(fire.column, 9)

            run('deposit', 'all')

            expectEq('dark stored', stored(dark), 4)
            expectEq('fire stored', stored(fire), 9)
            expectEq('sword kept', invCount(xi.item.BRONZE_SWORD), 1)
        end)

        it('reports what it deposited', function()
            player:addItem(dark.crystal, 4)

            assert(contains(run('deposit', 'all'), 'Deposited 4 dark crystals. Stored: 4'), 'missing deposit message')
        end)

        it('says so when there is nothing to deposit', function()
            assert(contains(run('deposit', 'all'), 'no crystals or clusters to deposit'), 'missing empty message')
        end)

        it('is case insensitive', function()
            player:addItem(dark.crystal, 3)

            run('DEPOSIT', 'ALL')

            expectEq('stored', stored(dark), 3)
        end)

        -- The 5000 cap -----------------------------------
        it('only stores up to the cap and keeps the rest as loose crystals', function()
            player:setCurrency(dark.column, 4999)
            player:addItem(dark.crystal, 11)

            run('deposit', 'all')

            expectEq('stored', stored(dark), MAX_STORED)
            expectEq('crystals left', invCount(dark.crystal), 10)
        end)

        it('turns a cluster into loose crystals when only part of it fits', function()
            player:setCurrency(dark.column, 4999)
            player:addItem(dark.cluster, 1)

            run('deposit', 'all')

            expectEq('stored', stored(dark), MAX_STORED)
            expectEq('cluster left', invCount(dark.cluster), 0)
            expectEq('crystals left', invCount(dark.crystal), 11)
        end)

        it('uses loose crystals before breaking a cluster', function()
            player:setCurrency(elements[4].column, 4995)
            player:addItem(elements[4].crystal, 3)
            player:addItem(elements[4].cluster, 1)

            run('deposit', 'all')

            expectEq('stored', stored(elements[4]), MAX_STORED)
            expectEq('cluster left', invCount(elements[4].cluster), 0)
            expectEq('crystals left', invCount(elements[4].crystal), 10)
        end)

        it('keeps a cluster whole when the loose crystals already fill the gap', function()
            player:setCurrency(dark.column, 4990)
            player:addItem(dark.crystal, 10)
            player:addItem(dark.cluster, 1)

            run('deposit', 'all')

            expectEq('stored', stored(dark), MAX_STORED)
            expectEq('crystals left', invCount(dark.crystal), 0)
            expectEq('cluster kept', invCount(dark.cluster), 1)
        end)

        it('fills to exactly the cap with whole clusters and no change', function()
            player:setCurrency(dark.column, 4988)
            player:addItem(dark.cluster, 2)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 5000)
            expectEq('clusters left', invCount(dark.cluster), 1)
            expectEq('crystals left', invCount(dark.crystal), 0)
        end)

        it('does nothing when already at the cap', function()
            player:setCurrency(dark.column, MAX_STORED)
            player:addItem(dark.crystal, 7)
            player:addItem(dark.cluster, 1)

            local lines = run('deposit', 'all')

            expectEq('stored', stored(dark), MAX_STORED)
            expectEq('crystals', invCount(dark.crystal), 7)
            expectEq('clusters', invCount(dark.cluster), 1)
            assert(contains(lines, 'full'), 'should say the moogle is full')
        end)

        it('never goes past the cap and never loses value', function()
            player:setCurrency(dark.column, 4900)
            player:addItem(dark.cluster, 15)
            player:addItem(dark.crystal, 9)
            local before = totalValue(dark)

            run('deposit', 'all')

            assert(stored(dark) <= MAX_STORED, 'stored went past the cap')
            expectEq('total value', totalValue(dark), before)
        end)

        it('caps each element separately', function()
            player:setCurrency(dark.column, MAX_STORED)
            player:addItem(dark.crystal, 5)
            player:addItem(fire.crystal, 5)

            run('deposit', 'all')

            expectEq('dark stays full', stored(dark), MAX_STORED)
            expectEq('dark crystals kept', invCount(dark.crystal), 5)
            expectEq('fire stored', stored(fire), 5)
        end)

        -- Inventory pressure -----------------------------------
        it('does not lose anything when the change from a cluster has nowhere to go', function()
            player:setCurrency(dark.column, 4999)
            player:addItem(dark.cluster, 12) -- one full slot of clusters
            fillInventoryLeavingFree(0)
            local before = totalValue(dark)

            run('deposit', 'all')

            expectEq('total value', totalValue(dark), before)
            assert(stored(dark) <= MAX_STORED, 'stored went past the cap')
        end)

        it('leaves the cluster alone and says why when the inventory is completely full', function()
            player:setCurrency(dark.column, 4999)
            player:addItem(dark.cluster, 12)
            fillInventoryLeavingFree(0)

            local lines = run('deposit', 'all')

            expectEq('stored', stored(dark), 4999)
            expectEq('clusters', invCount(dark.cluster), 12)
            assert(contains(lines, 'Free an inventory slot'), 'missing free-a-slot message')
        end)

        it('breaks a cluster when exactly one slot is free', function()
            player:setCurrency(dark.column, 4999)
            player:addItem(dark.cluster, 12)
            fillInventoryLeavingFree(1)

            run('deposit', 'all')

            expectEq('stored', stored(dark), MAX_STORED)
            expectEq('clusters', invCount(dark.cluster), 11)
            expectEq('crystals', invCount(dark.crystal), 11)
        end)

        it('can still deposit loose crystals when the inventory is full', function()
            player:addItem(dark.crystal, 5)
            fillInventoryLeavingFree(0)

            run('deposit', 'all')

            expectEq('stored', stored(dark), 5)
            expectEq('crystals left', invCount(dark.crystal), 0)
        end)

        it('frees the inventory slots it emptied', function()
            player:addItem(dark.crystal, 12)
            player:addItem(dark.cluster, 1)
            local before = player:getFreeSlotsCount()

            run('deposit', 'all')

            expectEq('free slots', player:getFreeSlotsCount(), before + 2)
        end)

        -- Bad input -----------------------------------
        it('needs the word "all"', function()
            player:addItem(dark.crystal, 5)

            local lines = run('deposit')
            assert(contains(lines, 'Usage: !crystals deposit all'), 'missing usage')

            lines = run('deposit', 'dark')
            assert(contains(lines, 'Usage: !crystals deposit all'), 'missing usage')

            expectEq('stored', stored(dark), 0)
            expectEq('inventory', invCount(dark.crystal), 5)
        end)
    end)

    -----------------------------------
    -- withdraw
    -----------------------------------
    describe('withdraw', function()
        it('gives clusters first and loose crystals for the rest (25 -> 2 clusters + 1 crystal)', function()
            player:setCurrency(dark.column, 25)
            local free = player:getFreeSlotsCount()

            run('withdraw', 'dark', 'all')

            expectEq('clusters', invCount(dark.cluster), 2)
            expectEq('crystals', invCount(dark.crystal), 1)
            expectEq('slots used', free - player:getFreeSlotsCount(), 2)
            expectEq('stored', stored(dark), 0)
        end)

        it('gives only clusters for an exact multiple of 12', function()
            player:setCurrency(dark.column, 24)

            run('withdraw', 'dark', 'all')

            expectEq('clusters', invCount(dark.cluster), 2)
            expectEq('crystals', invCount(dark.crystal), 0)
        end)

        it('gives only loose crystals below 12', function()
            player:setCurrency(dark.column, 5)

            run('withdraw', 'dark', 'all')

            expectEq('clusters', invCount(dark.cluster), 0)
            expectEq('crystals', invCount(dark.crystal), 5)
        end)

        it('puts a large number of clusters into one stack slot', function()
            player:setCurrency(dark.column, 144)
            local free = player:getFreeSlotsCount()

            run('withdraw', 'dark', 'all')

            expectEq('clusters', invCount(dark.cluster), 12)
            expectEq('slots used', free - player:getFreeSlotsCount(), 1)
        end)

        it('withdraws a large amount as clusters stacked 12 to a slot', function()
            player:setCurrency(dark.column, 1000)
            local free = player:getFreeSlotsCount()

            run('withdraw', 'dark', 'all')

            expectEq('clusters', invCount(dark.cluster), 83)
            expectEq('crystals', invCount(dark.crystal), 4)
            expectEq('slots used', free - player:getFreeSlotsCount(), 8) -- 7 cluster stacks + 1 crystal slot
            expectEq('stored', stored(dark), 0)
        end)

        it('limits a full 5000 store to what the inventory can hold', function()
            player:setCurrency(dark.column, MAX_STORED)
            local before = totalValue(dark)

            run('withdraw', 'dark', 'all')

            expectEq('total value', totalValue(dark), before)
            assert(player:getFreeSlotsCount() >= 0, 'inventory overflowed')
        end)

        it('withdraws an exact amount', function()
            player:setCurrency(fire.column, 30)

            run('withdraw', 'fire', '13')

            expectEq('clusters', invCount(fire.cluster), 1)
            expectEq('crystals', invCount(fire.crystal), 1)
            expectEq('stored', stored(fire), 17)
        end)

        it('withdraws a single crystal', function()
            player:setCurrency(fire.column, 30)

            run('withdraw', 'fire', '1')

            expectEq('crystals', invCount(fire.crystal), 1)
            expectEq('clusters', invCount(fire.cluster), 0)
            expectEq('stored', stored(fire), 29)
        end)

        it('caps the amount at what is stored', function()
            player:setCurrency(fire.column, 30)

            run('withdraw', 'fire', '100')

            expectEq('value moved', invCount(fire.cluster) * 12 + invCount(fire.crystal), 30)
            expectEq('stored', stored(fire), 0)
        end)

        it('reports what it withdrew', function()
            player:setCurrency(dark.column, 30)

            assert(contains(run('withdraw', 'dark', '12'), 'Withdrew 12 dark crystals. Stored: 18'), 'missing withdraw message')
        end)

        it('only touches the chosen element', function()
            player:setCurrency(dark.column, 30)
            player:setCurrency(fire.column, 30)

            run('withdraw', 'dark', 'all')

            expectEq('fire stored', stored(fire), 30)
            expectEq('fire inventory', invCount(fire.crystal) + invCount(fire.cluster), 0)
        end)

        for _, element in ipairs(elements) do
            it(string.format('works for %s', element.name), function()
                player:setCurrency(element.column, 26)

                run('withdraw', element.name, 'all')

                expectEq('clusters', invCount(element.cluster), 2)
                expectEq('crystals', invCount(element.crystal), 2)
                expectEq('stored', stored(element), 0)
            end)
        end

        it('accepts "thunder" for lightning', function()
            player:setCurrency(elements[5].column, 12)

            run('withdraw', 'thunder', 'all')

            expectEq('clusters', invCount(elements[5].cluster), 1)
        end)

        it('is case insensitive for element and amount', function()
            player:setCurrency(dark.column, 24)

            run('WITHDRAW', 'DARK', 'ALL')

            expectEq('clusters', invCount(dark.cluster), 2)
        end)

        -- Inventory pressure -----------------------------------
        it('stops at the inventory limit and keeps the rest stored', function()
            player:setCurrency(dark.column, 1000)
            fillInventoryLeavingFree(1)

            local lines = run('withdraw', 'dark', 'all')

            -- One free slot holds 12 clusters (144 crystals). No slot is left for loose crystals.
            expectEq('clusters', invCount(dark.cluster), 12)
            expectEq('crystals', invCount(dark.crystal), 0)
            expectEq('stored', stored(dark), 1000 - 144)
            assert(contains(lines, 'Only 144 of 1000 fit'), 'missing partial withdraw message')
        end)

        it('uses a single free slot for loose crystals when there are fewer than a cluster', function()
            player:setCurrency(dark.column, 7)
            fillInventoryLeavingFree(1)

            run('withdraw', 'dark', 'all')

            expectEq('crystals', invCount(dark.crystal), 7)
            expectEq('stored', stored(dark), 0)
        end)

        it('does nothing when the inventory is full', function()
            player:setCurrency(dark.column, 50)
            fillInventoryLeavingFree(0)

            local lines = run('withdraw', 'dark', 'all')

            expectEq('stored', stored(dark), 50)
            expectEq('clusters', invCount(dark.cluster), 0)
            expectEq('crystals', invCount(dark.crystal), 0)
            assert(contains(lines, 'inventory is full'), 'missing full inventory message')
        end)

        it('never withdraws more than it removes from the stored count', function()
            player:setCurrency(dark.column, 500)
            fillInventoryLeavingFree(2)
            local before = totalValue(dark)

            run('withdraw', 'dark', 'all')

            expectEq('total value', totalValue(dark), before)
        end)

        -- Error cases -----------------------------------
        it('says so when nothing is stored', function()
            local lines = run('withdraw', 'dark', 'all')

            assert(contains(lines, 'no dark crystals stored'), 'missing nothing-stored message')
            expectEq('inventory', invCount(dark.crystal) + invCount(dark.cluster), 0)
        end)

        for _, badAmount in ipairs({ 'abc', '0', '-5', '2.5', '1e', '', '--', '12abc' }) do
            it(string.format('rejects the amount "%s"', badAmount), function()
                player:setCurrency(dark.column, 25)

                local lines = run('withdraw', 'dark', badAmount)

                expectEq('stored', stored(dark), 25)
                expectEq('inventory', invCount(dark.crystal) + invCount(dark.cluster), 0)
                assert(#lines > 0, 'should explain the problem')
            end)
        end

        it('shows usage when the amount is missing', function()
            player:setCurrency(dark.column, 25)

            local lines = run('withdraw', 'dark')

            assert(contains(lines, 'Usage: !crystals withdraw <element> <all|amount>'), 'missing usage')
            expectEq('stored', stored(dark), 25)
        end)

        it('shows usage when the element and amount are missing', function()
            local lines = run('withdraw')

            assert(contains(lines, 'Usage: !crystals withdraw <element> <all|amount>'), 'missing usage')
        end)

        it('rejects an unknown element', function()
            player:setCurrency(dark.column, 25)

            local lines = run('withdraw', 'bogus', 'all')

            assert(contains(lines, 'Usage: !crystals withdraw'), 'missing usage')
            expectEq('stored', stored(dark), 25)
        end)

        it('rejects an element given with the word crystal on the end', function()
            player:setCurrency(dark.column, 25)

            run('withdraw', 'dark_crystals', 'all')

            expectEq('stored', stored(dark), 25)
        end)
    end)

    -----------------------------------
    -- Round trips
    -----------------------------------
    describe('round trips', function()
        it('deposit then withdraw returns the same value', function()
            player:addItem(dark.cluster, 3)
            player:addItem(dark.crystal, 5)

            run('deposit', 'all')
            expectEq('stored after deposit', stored(dark), 41)

            run('withdraw', 'dark', 'all')
            expectEq('stored after withdraw', stored(dark), 0)
            expectEq('value back', invCount(dark.cluster) * 12 + invCount(dark.crystal), 41)
        end)

        it('withdraw then deposit returns the same value', function()
            player:setCurrency(dark.column, 100)

            run('withdraw', 'dark', 'all')
            run('deposit', 'all')

            expectEq('stored', stored(dark), 100)
            expectEq('inventory', invCount(dark.cluster) + invCount(dark.crystal), 0)
        end)

        it('keeps the value constant through repeated use at the cap', function()
            player:setCurrency(dark.column, 4990)
            player:addItem(dark.cluster, 4)
            local before = totalValue(dark)

            for _ = 1, 3 do
                run('deposit', 'all')
                run('withdraw', 'dark', '30')
            end

            expectEq('total value', totalValue(dark), before)
            assert(stored(dark) <= MAX_STORED, 'stored went past the cap')
        end)

        it('status reflects deposits and withdrawals', function()
            player:addItem(dark.crystal, 12)
            run('deposit', 'all')
            expectEq('after deposit', run('status')[8], 'Dark crystals: 12')

            run('withdraw', 'dark', '5')
            expectEq('after withdraw', run('status')[8], 'Dark crystals: 7')
        end)
    end)
end)
