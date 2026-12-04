-- AdiBags Sirus Edition: independent market cache plus optional Auctionator integration.
-- Price lookup is read-only and never changes item actions.
local addonName, addon = ...
local ru = GetLocale() == 'ruRU'
local function T(en, russian) return ru and russian or en end
local function validPrice(v)
    if type(v) == 'number' and v >= 1 and v < math.huge then return math.floor(v) end
end

local function api()
    local loaded = IsAddOnLoaded and IsAddOnLoaded('Auctionator')
    if not loaded or loaded == 0 then return end
    local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
    if type(v1) == 'table' and (type(v1.GetAuctionPriceByItemLink) == 'function' or type(v1.GetAuctionPriceByItemID) == 'function') then
        return 'v1', v1
    elseif type(Atr_GetAuctionBuyout) == 'function' then
        return 'legacy'
    end
end

function addon:HasSirusExternalAuctionPrices()
    return api() ~= nil
end

function addon:HasSirusAuctionPrices()
    return self:HasSirusExternalAuctionPrices()
        or (self.HasSirusAuctionScanner and self:HasSirusAuctionScanner())
        or (self.HasSirusLocalPrices and self:HasSirusLocalPrices()) or false
end

function addon:GetSirusValueSource()
    local cfg = self.db.profile.sirusLayout
    if cfg.priceSource == 'vendor' then return 'vendor' end
    if cfg.priceSource == 'auction' and self:HasSirusAuctionPrices() then return 'auction' end
    if self:HasSirusExternalAuctionPrices() or (self.HasSirusLocalPrices and self:HasSirusLocalPrices()) then return 'auction' end
    return 'vendor'
end

function addon:GetSirusAuctionPrice(link, cache)
    if type(link)~='string' or link=='' then return end
    if cache and cache[link] ~= nil then
        local r=cache[link]
        if r then return r.price,r.stamp,r.source,r.quote end
        return
    end
    local kind, v1 = api()
    local ok, result
    if kind == 'v1' then
        if type(v1.GetAuctionPriceByItemLink) == 'function' then
            ok, result = pcall(v1.GetAuctionPriceByItemLink, addonName, link)
        else
            local id = tonumber(link:match('item:(%d+)'))
            if id then ok, result = pcall(v1.GetAuctionPriceByItemID, addonName, id) end
        end
    elseif kind == 'legacy' then
        ok, result = pcall(Atr_GetAuctionBuyout, link)
    end
    result = ok and validPrice(result) or nil
    local stamp,source
    local own, ownStamp, quote
    if self.GetSirusLocalPrice then own,ownStamp,quote=self:GetSirusLocalPrice(link) end
    if result then
        source='Auctionator'
        -- External timestamp is only a database-wide scan date, not a per-item quote.
        local ext=self:GetSirusExternalAuctionScanTime()
        if own and ownStamp and (not ext or ownStamp>ext) then result,stamp,source=own,ownStamp,'AdiBags' end
    elseif own then result,stamp,source=own,ownStamp,'AdiBags' end
    if source~='AdiBags' then quote=nil end
    if cache then cache[link] = result and {price=result,stamp=stamp,source=source,quote=quote} or false end
    return result,stamp,source,quote
end

function addon:GetSirusExternalAuctionScanTime()
    -- Only completed browse scans are counted. Replicate timestamp marks initiation.
    local kind=api()
    local stamp
    if kind=='legacy' then stamp=AUCTIONATOR_LAST_SCAN_TIME
    elseif kind=='v1' and type(AUCTIONATOR_SAVEDVARS)=='table' then stamp=AUCTIONATOR_SAVEDVARS.TimeOfLastBrowseScan end
    if type(stamp)=='number' and stamp>0 and stamp<=time() then return stamp end
end
function addon:GetSirusAuctionScanTime()
    local own=self.GetSirusLocalScanTime and self:GetSirusLocalScanTime()
    local ext=self:GetSirusExternalAuctionScanTime()
    if own and ext then return math.max(own,ext) end
    return own or ext
end

-- Use actual slot tooltip, not the item ID alone: the same BoE can be bound
-- in one slot and tradeable in another. Private scanner never changes GameTooltip.
local scanner
local tradeCache = {}
local function clock() return GetTime and GetTime() or time() end
function addon:InvalidateSirusTradeCache(bag)
    if type(bag)=='number' then tradeCache[bag]=nil else tradeCache={} end
end
local scannerName = addonName..'SirusAuctionBoundScanner'
local function normalize(s)
    if type(s) ~= 'string' then return nil end
    return (s:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''):gsub('^%s+',''):gsub('%s+$',''))
end
local function boundLine(line)
    line = normalize(line)
    if not line then return false end
    return line == ITEM_SOULBOUND or line == ITEM_ACCOUNTBOUND or line == ITEM_BNETACCOUNTBOUND
        or line == ITEM_BIND_TO_ACCOUNT or line == ITEM_BIND_QUEST or line == ITEM_BIND_ON_PICKUP
        or line == 'Soulbound' or line == 'Account Bound' or line == 'Quest Item'
        or line == 'Персональный предмет' or line == 'Предмет привязан к учетной записи'
        or line == 'Предмет привязан к учётной записи' or line == 'Предмет задания'
end
-- Read an existing visible tooltip without changing its owner or item.
-- Link/loot tooltips are not proof of a physical slot's tradability.
function addon:IsSirusTooltipBound(tip)
    if not tip or not tip.GetName or not tip.NumLines then return false end
    local name=tip:GetName()
    if type(name)~='string' then return false end
    for i=2,tip:NumLines() do
        local label=_G[name..'TextLeft'..i]
        if label and label.GetText and boundLine(label:GetText()) then return true end
    end
    return false
end
function addon:GetSirusTradeStatus(bag, slot, link, fresh)
    if type(bag) ~= 'number' or type(slot) ~= 'number' or not link
        or InCombatLockdown() then return 'unknown' end
    if GetContainerItemLink(bag,slot) ~= link then return 'unknown' end
    local now=clock()
    local cached=tradeCache[bag] and tradeCache[bag][slot]
    if not fresh and cached and cached.link==link and now>=cached.at and now-cached.at<2 then return cached.status end
    local function remember(status)
        tradeCache[bag]=tradeCache[bag] or {}
        tradeCache[bag][slot]={link=link,at=now,status=status}
        return status
    end
    -- Unknown results are never cached.
    if tradeCache[bag] then tradeCache[bag][slot]=nil end
    local name, _, quality, _, _, class, subclass = GetItemInfo(link)
    if not name or not class or type(quality) ~= 'number' or quality<0 then return 'unknown' end
    if addon.BI and (class == addon.BI['Quest'] or subclass == addon.BI['Quest']) then return remember('bound') end
    if GetContainerItemQuestInfo then
        local ok, quest, questID = pcall(GetContainerItemQuestInfo, bag, slot)
        if not ok then return 'unknown' end
        if ((quest and quest ~= 0) or (questID and questID ~= 0)) then return remember('bound') end
    end
    if not scanner then
        scanner = CreateFrame('GameTooltip', scannerName, UIParent, 'GameTooltipTemplate')
        scanner:SetOwner(UIParent, 'ANCHOR_NONE')
    end
    -- SetOwner resets content on the 3.3.5 client. Read only a private tooltip.
    scanner:SetOwner(UIParent, 'ANCHOR_NONE')
    scanner:ClearLines()
    local ok = pcall(scanner.SetBagItem, scanner, bag, slot)
    local lines = ok and scanner:NumLines() or 0
    local first = _G[scannerName..'TextLeft1']
    if lines < 1 or not first or not first:GetText() then
        scanner:Hide()
        return 'unknown'
    end
    local status = 'tradeable'
    for i=2,lines do
        local label = _G[scannerName..'TextLeft'..i]
        if label and boundLine(label:GetText()) then status = 'bound'; break end
    end
    scanner:Hide()
    return remember(status)
end

function addon:GetSirusAuctionSlotPrice(bag, slot, link, cache)
    if not self:HasSirusAuctionPrices() then return nil, 'unavailable' end
    local status = self:GetSirusTradeStatus(bag, slot, link)
    if status ~= 'tradeable' then return nil, status end
    local price,stamp,source,quote = self:GetSirusAuctionPrice(link, cache)
    return price, price and 'priced' or 'unknown', stamp,source,quote
end

-- For merged visual stacks visit every physical slot and count only tradeable copies.
function addon:GetSirusButtonValue(button, source, cache)
    if not button or not button.GetItemId or not button:GetItemId() then return nil,0,0,0 end
    local stack = button.GetStack and button:GetStack()
    button = stack or button
    local total, priced, unknown, bound = 0,0,0,0
    if not button.IterateSlots then return nil,0,0,0 end
    for _,bag,slot in button:IterateSlots() do
        local link = GetContainerItemLink(bag,slot)
        local amount = tonumber((select(2,GetContainerItemInfo(bag,slot)))) or 0
        if amount > 0 and link then
            local price, status
            if source == 'auction' then
                price, status = self:GetSirusAuctionSlotPrice(bag,slot,link,cache)
            else
                price = select(11,GetItemInfo(link))
                if type(price) ~= 'number' or price < 0 then price = nil end
            end
            if price then total=total+price*amount; priced=priced+amount
            elseif status == 'bound' then bound=bound+amount
            else unknown=unknown+amount end
        elseif amount > 0 then unknown=unknown+amount end
    end
    return priced > 0 and total or nil, priced, unknown, bound
end

-- Supported DB update notifications; old and new Auctionator forks use different APIs.
local registered = {}
local lastUpdate
function addon:GetSirusAuctionUpdateTime()
    return lastUpdate
end
function addon:RegisterSirusAuctionUpdates(callback)
    local kind, v1 = api()
    local register = kind == 'legacy' and Atr_RegisterFor_DBupdated or (v1 and v1.RegisterForDBUpdate)
    if type(register) ~= 'function' or registered[register] then return end
    local function updated(...)
        lastUpdate = time()
        callback(...)
    end
    local ok
    if kind == 'legacy' then ok = pcall(register,updated)
    else ok = pcall(register,addonName,updated) end
    if ok then registered[register] = true end
end
