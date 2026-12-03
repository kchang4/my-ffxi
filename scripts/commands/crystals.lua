-----------------------------------
-- func: crystals
-- desc: Deposit crystals/clusters with the Ephemeral Moogle, check how many are stored, and withdraw them again.
--       Requires Expert rank (or higher) in at least one crafting skill.
-----------------------------------
---@type TCommand
local commandObj = {}

commandObj.cmdprops =
{
    permission = 0,
    parameters = 'sss',
}

-----------------------------------
-- Data
-----------------------------------
local maxStored    = 5000 -- Most of one element the Ephemeral Moogle will hold
local clusterValue = 12   -- One cluster is worth 12 crystals
local requiredRank = xi.craftRank.EXPERT

-- Display order matches the Currencies menu.
local elements =
{
    { name = 'fire',      column = 'fire_crystals',      crystal = xi.item.FIRE_CRYSTAL,      cluster = xi.item.FIRE_CLUSTER      },
    { name = 'ice',       column = 'ice_crystals',       crystal = xi.item.ICE_CRYSTAL,       cluster = xi.item.ICE_CLUSTER       },
    { name = 'wind',      column = 'wind_crystals',      crystal = xi.item.WIND_CRYSTAL,      cluster = xi.item.WIND_CLUSTER      },
    { name = 'earth',     column = 'earth_crystals',     crystal = xi.item.EARTH_CRYSTAL,     cluster = xi.item.EARTH_CLUSTER     },
    { name = 'lightning', column = 'lightning_crystals', crystal = xi.item.LIGHTNING_CRYSTAL, cluster = xi.item.LIGHTNING_CLUSTER },
    { name = 'water',     column = 'water_crystals',     crystal = xi.item.WATER_CRYSTAL,     cluster = xi.item.WATER_CLUSTER     },
    { name = 'light',     column = 'light_crystals',     crystal = xi.item.LIGHT_CRYSTAL,     cluster = xi.item.LIGHT_CLUSTER     },
    { name = 'dark',      column = 'dark_crystals',      crystal = xi.item.DARK_CRYSTAL,      cluster = xi.item.DARK_CLUSTER      },
}

local elementAliases =
{
    thunder = 'lightning',
}

-- The eight synthesis crafts count. Fishing, Synergy and digging do not.
local craftSkills =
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

-----------------------------------
-- Helpers
-----------------------------------
local function titleCase(name)
    return name:sub(1, 1):upper() .. name:sub(2)
end

local function findElement(name)
    if name == nil then
        return nil
    end

    name = string.lower(name)
    name = elementAliases[name] or name

    for _, element in ipairs(elements) do
        if element.name == name then
            return element
        end
    end

    return nil
end

local function hasRequiredCraftRank(player)
    for _, skillId in ipairs(craftSkills) do
        if player:getSkillRank(skillId) >= requiredRank then
            return true
        end
    end

    return false
end

-- Number of an item in the main inventory only (player:getItemCount() also counts wardrobes, mog house, etc).
local function countInInventory(player, itemId)
    local total = 0

    for _, item in ipairs(player:getItems(xi.inv.INVENTORY)) do
        if item:getID() == itemId then
            total = total + item:getQuantity()
        end
    end

    return total
end

-- Removes up to `quantity` of an item from the main inventory, stack by stack. Returns how many were actually removed.
local function removeFromInventory(player, itemId, quantity)
    local removed = 0

    for _, item in ipairs(player:getItems(xi.inv.INVENTORY)) do
        if removed >= quantity then
            break
        end

        if item:getID() == itemId then
            local take = math.min(item:getQuantity(), quantity - removed)

            if player:delItemAt(itemId, take, xi.inv.INVENTORY, item:getSlotID()) then
                removed = removed + take
            end
        end
    end

    return removed
end

-- Adds `quantity` of an item to the main inventory. Returns how many actually fit.
local function addToInventory(player, itemId, quantity)
    if quantity <= 0 then
        return 0
    end

    local before = countInInventory(player, itemId)
    player:addItem(itemId, quantity)

    return countInInventory(player, itemId) - before
end

local function getStored(player, element)
    return player:getCurrency(element.column)
end

-----------------------------------
-- Sub commands
-----------------------------------
local function printHelp(player)
    player:printToPlayer('--- !crystals ---')
    player:printToPlayer(string.format('Needs Expert rank in at least one crafting skill. The Ephemeral Moogle holds up to %d of each crystal.', maxStored))
    player:printToPlayer('!crystals - Lists these commands.')
    player:printToPlayer('!crystals status - Shows how many of each crystal are stored.')
    player:printToPlayer('  e.g. !crystals status')
    player:printToPlayer('!crystals deposit all - Stores every crystal and cluster in your inventory (clusters count as 12).')
    player:printToPlayer('  e.g. !crystals deposit all')
    player:printToPlayer('!crystals withdraw <element> all - Takes out as many as your inventory can hold, as clusters first.')
    player:printToPlayer('  e.g. !crystals withdraw dark all')
    player:printToPlayer('!crystals withdraw <element> <amount> - Same, but only the amount you choose.')
    player:printToPlayer('  e.g. !crystals withdraw fire 250')
    player:printToPlayer('!crystals help - Shows this list.')
    player:printToPlayer('Elements: fire, ice, wind, earth, lightning, water, light, dark')
end

local function printStatus(player)
    for _, element in ipairs(elements) do
        player:printToPlayer(string.format('%s crystals: %d', titleCase(element.name), getStored(player, element)))
    end
end

local function depositElement(player, element)
    local stored    = getStored(player, element)
    local room      = maxStored - stored
    local crystals  = countInInventory(player, element.crystal)
    local clusters  = countInInventory(player, element.cluster)
    local available = crystals + clusters * clusterValue

    if available == 0 then
        return 0, false
    end

    if room <= 0 then
        player:printToPlayer(string.format('%s crystals: Moogle is full (%d).', titleCase(element.name), maxStored))
        return 0, true
    end

    local deposit      = math.min(available, room)
    local useCrystals  = math.min(crystals, deposit)
    local fromClusters = deposit - useCrystals
    local breakCount   = math.ceil(fromClusters / clusterValue)
    local change       = breakCount * clusterValue - fromClusters

    -- Crystals go first, so clusters are only broken when the loose crystals are not enough.
    local removedCrystals = removeFromInventory(player, element.crystal, useCrystals)
    local depositedTotal  = removedCrystals

    -- With no free slot the change from a broken cluster cannot be placed, and a cluster that was taken cannot be
    -- put back either, so refuse before touching it.
    if breakCount > 0 and removedCrystals == useCrystals and player:getFreeSlotsCount() == 0 then
        player:printToPlayer(string.format('Free an inventory slot to deposit part of a %s cluster. It was left alone.', element.name))
    elseif breakCount > 0 and removedCrystals == useCrystals then
        local removedClusters = removeFromInventory(player, element.cluster, breakCount)

        if removedClusters == breakCount then
            -- The part of the last cluster that did not fit comes back as loose crystals.
            local returned = addToInventory(player, element.crystal, change)

            if returned == change then
                depositedTotal = depositedTotal + fromClusters
            else
                -- No room for the change: undo, so nothing is lost.
                removeFromInventory(player, element.crystal, returned)
                addToInventory(player, element.cluster, removedClusters)
                player:printToPlayer(string.format('Not enough inventory space to break a %s cluster, so it was left alone.', element.name))
            end
        else
            addToInventory(player, element.cluster, removedClusters)
        end
    end

    if depositedTotal > 0 then
        player:addCurrency(element.column, depositedTotal, maxStored)
    end

    return depositedTotal, true
end

local function depositAll(player)
    local hadAny = false

    for _, element in ipairs(elements) do
        local moved, hadStuff = depositElement(player, element)

        hadAny = hadAny or hadStuff

        if moved > 0 then
            player:printToPlayer(string.format('Deposited %d %s crystals. Stored: %d', moved, element.name, getStored(player, element)))
        end
    end

    if not hadAny then
        player:printToPlayer('You have no crystals or clusters to deposit.')
    end
end

local function withdrawElement(player, element, amountArg)
    local stored = getStored(player, element)

    if stored <= 0 then
        player:printToPlayer(string.format('You have no %s crystals stored.', element.name))
        return
    end

    local requested = stored

    if amountArg ~= 'all' then
        requested = tonumber(amountArg)

        if requested == nil or requested < 1 or requested ~= math.floor(requested) then
            player:printToPlayer('Amount must be a whole number greater than 0, or "all".')
            player:printToPlayer('e.g. !crystals withdraw ' .. element.name .. ' 250')
            return
        end

        requested = math.min(requested, stored)
    end

    if player:getFreeSlotsCount() == 0 then
        player:printToPlayer('Your inventory is full.')
        return
    end

    -- Clusters first (one slot holds 12 of them), then whatever is left over as loose crystals.
    local wantClusters = math.floor(requested / clusterValue)
    local addedClusters = addToInventory(player, element.cluster, wantClusters)
    local withdrawn     = addedClusters * clusterValue

    if addedClusters == wantClusters then
        withdrawn = withdrawn + addToInventory(player, element.crystal, requested % clusterValue)
    end

    if withdrawn <= 0 then
        player:printToPlayer('Your inventory is full.')
        return
    end

    player:delCurrency(element.column, withdrawn)

    player:printToPlayer(string.format('Withdrew %d %s crystals. Stored: %d', withdrawn, element.name, getStored(player, element)))

    if withdrawn < requested then
        player:printToPlayer(string.format('Only %d of %d fit in your inventory.', withdrawn, requested))
    end
end

-----------------------------------
-- Entry point
-----------------------------------
commandObj.onTrigger = function(player, action, arg1, arg2)
    -- Checked on every use, including the plain !crystals listing.
    if not hasRequiredCraftRank(player) then
        player:printToPlayer('You need Expert rank or higher in at least one crafting skill to use !crystals. Fishing and digging do not count.')
        return
    end

    action = action and string.lower(action) or nil

    if action == nil or action == 'help' then
        printHelp(player)
    elseif action == 'status' then
        printStatus(player)
    elseif action == 'deposit' then
        if arg1 ~= nil and string.lower(arg1) == 'all' then
            depositAll(player)
        else
            player:printToPlayer('Usage: !crystals deposit all')
        end
    elseif action == 'withdraw' then
        local element = findElement(arg1)

        if element == nil or arg2 == nil then
            player:printToPlayer('Usage: !crystals withdraw <element> <all|amount>')
            player:printToPlayer('Elements: fire, ice, wind, earth, lightning, water, light, dark')
            return
        end

        withdrawElement(player, element, string.lower(arg2))
    else
        player:printToPlayer(string.format('Unknown option "%s".', action))
        printHelp(player)
    end
end

return commandObj
