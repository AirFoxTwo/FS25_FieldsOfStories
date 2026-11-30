-- IAFarmlandTrade.lua
-- Farmland data queries and transaction functions for the Mayor Land Office conversation.
-- 
-- Provides functions to:
--   - Query buyable/sellable farmlands
--   - Calculate prices
--   - Execute buy/sell transactions

IAFarmlandTrade = {}

--- Get all farmlands that the player can buy.
-- Filters to farmlands NOT owned by any farm (unowned).
-- @return table array of { id, areaInHa, price, name }
function IAFarmlandTrade.getBuyableFarmlands()
    local buyable = {}
    if g_farmlandManager == nil then return buyable end
    
    local farmlands = g_farmlandManager:getFarmlands()
    if farmlands == nil then return buyable end
    
    for _, farmland in ipairs(farmlands) do
        local farmlandId = farmland.farmlandId or farmland.id
        if farmlandId ~= nil then
            local isOwned = IAFarmlandTrade._isFarmlandOwnedByPlayer(farmland)
            if not isOwned then
                local areaHa = IAFarmlandTrade._getFarmlandAreaHa(farmland)
                local price = IAFarmlandTrade._calculateBuyPrice(areaHa)
                table.insert(buyable, {
                    id = farmlandId,
                    areaInHa = areaHa,
                    price = price,
                    name = tostring(farmlandId),
                })
            end
        end
    end
    
    return buyable
end

--- Get all farmlands that the player can sell.
-- Filters to farmlands owned by the player.
-- @return table array of { id, areaInHa, sellPrice, name }
function IAFarmlandTrade.getSellableFarmlands()
    local sellable = {}
    if g_farmlandManager == nil then return sellable end
    
    local farmlands = g_farmlandManager:getFarmlands()
    if farmlands == nil then return sellable end
    
    for _, farmland in ipairs(farmlands) do
        local farmlandId = farmland.farmlandId or farmland.id
        if farmlandId ~= nil then
            local isOwned = IAFarmlandTrade._isFarmlandOwnedByPlayer(farmland)
            if isOwned then
                local areaHa = IAFarmlandTrade._getFarmlandAreaHa(farmland)
                local sellPrice = IAFarmlandTrade._calculateSellPrice(areaHa)
                table.insert(sellable, {
                    id = farmlandId,
                    areaInHa = areaHa,
                    sellPrice = sellPrice,
                    name = tostring(farmlandId),
                })
            end
        end
    end
    
    return sellable
end

--- Calculate buy price for a farmland based on area.
-- @param areaHa number area in hectares
-- @return number buy price
function IAFarmlandTrade._calculateBuyPrice(areaHa)
    local basePricePerHa = 10000
    local multiplier = 1.0
    if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil then
        local difficulty = g_currentMission.missionInfo.economicDifficulty
        if difficulty == 1 then
            multiplier = 1.2
        elseif difficulty == 3 then
            multiplier = 0.8
        end
    end
    return math.floor(areaHa * basePricePerHa * multiplier)
end

--- Calculate sell price for a farmland based on area.
-- Sell price is ~70% of buy price.
-- @param areaHa number area in hectares
-- @return number sell price
function IAFarmlandTrade._calculateSellPrice(areaHa)
    local buyPrice = IAFarmlandTrade._calculateBuyPrice(areaHa)
    return math.floor(buyPrice * 0.7)
end

--- Check if a farmland is owned by the player farm.
-- @param farmland farmland object
-- @return boolean
function IAFarmlandTrade._isFarmlandOwnedByPlayer(farmland)
    if farmland == nil then return false end
    
    if type(farmland.getHasOwner) == "function" then
        local ok, hasOwner = IAsafeCall("IAFarmlandTrade.isFarmlandOwned", farmland.getHasOwner, farmland)
        if ok then
            return hasOwner == true
        end
    end
    
    if farmland.ownerFarmId ~= nil then
        local playerFarmId = g_currentMission:getFarmId()
        return farmland.ownerFarmId == playerFarmId
    end
    
    if type(farmland.getIsOwnedByFarm) == "function" then
        local playerFarmId = g_currentMission:getFarmId()
        local ok, owned = IAsafeCall("IAFarmlandTrade.isFarmlandOwned", farmland.getIsOwnedByFarm, farmland, playerFarmId)
        if ok then
            return owned == true
        end
    end
    
    return false
end

--- Get the area of a farmland in hectares.
-- @param farmland farmland object
-- @return number area in hectares
function IAFarmlandTrade._getFarmlandAreaHa(farmland)
    if farmland == nil then return 0 end
    
    if farmland.area ~= nil then
        return farmland.area / 10000
    end
    
    if type(farmland.getArea) == "function" then
        local ok, area = IAsafeCall("IAFarmlandTrade.getFarmlandArea", farmland.getArea, farmland)
        if ok and area ~= nil then
            return area / 10000
        end
    end
    
    if IAHelper_getFieldForFarmlandId ~= nil then
        local field = IAHelper_getFieldForFarmlandId(farmland.farmlandId or farmland.id)
        if field ~= nil and field.area ~= nil then
            return field.area / 10000
        elseif field ~= nil and type(field.getArea) == "function" then
            local ok, area = IAsafeCall("IAFarmlandTrade.getFarmlandArea", field.getArea, field)
            if ok and area ~= nil then
                return area / 10000
            end
        end
    end
    
    return 0
end

--- Execute a buy transaction for a farmland.
-- @param farmlandId number the farmland ID to buy
-- @return boolean success
function IAFarmlandTrade.executeBuyTransaction(farmlandId)
    if farmlandId == nil then return false end
    if g_farmlandManager == nil or g_currentMission == nil then return false end
    
    local playerFarmId = g_currentMission:getFarmId()
    if playerFarmId == nil then return false end
    
    if type(g_farmlandManager.buyFarmland) == "function" then
        local ok, result = IAsafeCall("IAFarmlandTrade.executeBuyTransaction",
            g_farmlandManager.buyFarmland, g_farmlandManager, farmlandId, playerFarmId)
        if ok then
            IAprintDebug("IAFarmlandTrade.executeBuyTransaction()", "Bought farmland " .. tostring(farmlandId), nil, nil, nil)
            return true
        end
    end
    
    if type(g_currentMission.buyFarmland) == "function" then
        local ok, result = IAsafeCall("IAFarmlandTrade.executeBuyTransaction",
            g_currentMission.buyFarmland, g_currentMission, farmlandId)
        if ok then
            IAprintDebug("IAFarmlandTrade.executeBuyTransaction()", "Bought farmland " .. tostring(farmlandId), nil, nil, nil)
            return true
        end
    end
    
    IAprintDebug("IAFarmlandTrade.executeBuyTransaction()", "Failed to buy farmland " .. tostring(farmlandId), nil, nil, nil)
    return false
end

--- Execute a sell transaction for a farmland.
-- @param farmlandId number the farmland ID to sell
-- @return boolean success
function IAFarmlandTrade.executeSellTransaction(farmlandId)
    if farmlandId == nil then return false end
    if g_farmlandManager == nil or g_currentMission == nil then return false end
    
    local playerFarmId = g_currentMission:getFarmId()
    if playerFarmId == nil then return false end
    
    if type(g_farmlandManager.sellFarmland) == "function" then
        local ok, result = IAsafeCall("IAFarmlandTrade.executeSellTransaction",
            g_farmlandManager.sellFarmland, g_farmlandManager, farmlandId, playerFarmId)
        if ok then
            IAprintDebug("IAFarmlandTrade.executeSellTransaction()", "Sold farmland " .. tostring(farmlandId), nil, nil, nil)
            return true
        end
    end
    
    if type(g_currentMission.sellFarmland) == "function" then
        local ok, result = IAsafeCall("IAFarmlandTrade.executeSellTransaction",
            g_currentMission.sellFarmland, g_currentMission, farmlandId)
        if ok then
            IAprintDebug("IAFarmlandTrade.executeSellTransaction()", "Sold farmland " .. tostring(farmlandId), nil, nil, nil)
            return true
        end
    end
    
    IAprintDebug("IAFarmlandTrade.executeSellTransaction()", "Failed to sell farmland " .. tostring(farmlandId), nil, nil, nil)
    return false
end

return IAFarmlandTrade
