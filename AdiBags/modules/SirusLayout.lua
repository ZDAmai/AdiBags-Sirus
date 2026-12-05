-- AdiBags Sirus Edition 1.4.4: presentation and read-only item information.
-- No hooks or replacements of protected item-use functions.
local addonName, addon = ...
local mod = addon:NewModule('SirusLayout', 'AceEvent-3.0', 'AceTimer-3.0')
local ru = GetLocale() == 'ruRU'
local function T(en, russian) return ru and russian or en end
mod.uiName = T('Sirus: layout and information', 'Sirus: оформление и информация')
mod.uiDesc = T('Optional layout, bag statistics, vendor preview and item-level comparison.', 'Сворачивание, порядок разделов, темы, заполненность сумок и сравнение уровня предметов.')
mod.cannotDisable = true
local frames, overlays = {}, {}
local statsTimer
local function config() return addon.db.profile.sirusLayout end
local function money(n)
    return string.format(T('%dg %02ds %02dc', '%dз %02dс %02dм'), math.floor(n/10000), math.floor(n/100)%100, math.floor(n)%100)
end
function mod:OnInitialize()
    self.db = addon.db:RegisterNamespace(self.moduleName, {profile = {protected = {}}})
end
-- Cache only presentation totals, never a sale candidate list.
local bagStats={}
local priceRevision=0
local function clock() return GetTime and GetTime() or time() end
local function invalidateBag(bag)
    if type(bag)=='number' then bagStats[bag]=nil else bagStats={} end
end
local function bagSummary(bag, hasAH, cache, details, vendor)
    local now=clock()
    local cached=bagStats[bag]
    if not details and cached and now>=cached.at and now-cached.at<3
        and (not hasAH or (cached.hasAH and cached.revision==priceRevision)) then return cached end
    local r={at=now,hasAH=hasAH,revision=priceRevision,used=0,total=GetContainerNumSlots(bag) or 0,
        value=0,unknown=0,junk=0,junkValue=0,candidates={},ahValue=0,ahUnknown=0,ahBound=0,ahPriced=0}
    for slot=1,r.total do
        local link=GetContainerItemLink(bag,slot)
        local texture,amount=GetContainerItemInfo(bag,slot)
        if link or texture then
            r.used=r.used+1
            if link then
                local name,_,_,_,_,_,_,_,_,_,price=GetItemInfo(link)
                amount=tonumber(amount) or 1
                if type(price)=='number' then r.value=r.value+price*amount else r.unknown=r.unknown+1 end
                if hasAH then
                    local ah,status=addon:GetSirusAuctionSlotPrice(bag,slot,link,cache)
                    if ah then r.ahValue=r.ahValue+ah*amount; r.ahPriced=r.ahPriced+1
                    elseif status=='bound' then r.ahBound=r.ahBound+1
                    else r.ahUnknown=r.ahUnknown+1 end
                end
                if vendor and vendor.GetCandidate and vendor:GetCandidate(bag,slot) then
                    r.junk=r.junk+1
                    if type(price)=='number' then r.junkValue=r.junkValue+price*amount end
                    r.candidates[#r.candidates+1]=(name or link)..' x'..amount
                end
            else
                r.unknown=r.unknown+1
                if hasAH then r.ahUnknown=r.ahUnknown+1 end
            end
        end
    end
    if not details then bagStats[bag]=r end
    return r
end
local function scan(frame, details)
    local used,total,value,unknown,junk,junkValue=0,0,0,0,0,0
    local ahValue,ahUnknown,ahBound,ahPriced=0,0,0,0
    local candidates,cache={},{}
    local hasAH=(details and addon:HasSirusAuctionPrices()) or (config().value and addon:GetSirusValueSource()=='auction')
    local vendor=details and not frame.isBank and addon:GetModule('SirusVendor',true)
    for bag in pairs(frame.bagIds) do
        if bag>=0 or bag==-1 then
            local r=bagSummary(bag,hasAH,cache,details,vendor)
            used,total,value,unknown=used+r.used,total+r.total,value+r.value,unknown+r.unknown
            junk,junkValue=junk+r.junk,junkValue+r.junkValue
            if hasAH then
                ahValue,ahUnknown,ahBound,ahPriced=ahValue+r.ahValue,ahUnknown+r.ahUnknown,ahBound+r.ahBound,ahPriced+r.ahPriced
            end
            for _,name in ipairs(r.candidates) do candidates[#candidates+1]=name end
        end
    end
    return used,total,value,unknown,junk,junkValue,candidates,ahValue,ahUnknown,ahBound,ahPriced
end

local function estimate(value, unknown, known, short)
    local display=money(value)
    if short and value>=10000 then display=string.format(T('%.1fg','%.1fз'),value/10000) end
    if unknown > 0 then return known and '~'..display or '?' end
    return display
end

local function scanTime(tip)
    local own = addon.GetSirusLocalScanTime and addon:GetSirusLocalScanTime()
    local ext = addon:GetSirusExternalAuctionScanTime()
    if own then tip:AddLine(T('AdiBags full scan: ', 'Полный скан AdiBags: ')..date('%d.%m.%Y %H:%M',own),.7,.7,.7) end
    if ext then tip:AddLine(T('Auctionator full scan: ', 'Полный скан Auctionator: ')..date('%d.%m.%Y %H:%M',ext),.7,.7,.7) end
    if not own and not ext then tip:AddLine(T('Full scan has not been recorded.','Полный скан ещё не записан.'),.7,.7,.7) end
    local stamp=own and ext and math.max(own,ext) or own or ext
    if stamp and time()-stamp>86400 then
        tip:AddLine(T('Full scan is over a day old. Refresh at the auction house.', 'Полному скану больше суток. Обновите цены на аукционе.'),1,.7,.2,true)
    end
    local updated=addon.GetSirusLocalUpdateTime and addon:GetSirusLocalUpdateTime()
    if updated then tip:AddLine(T('AdiBags DB updated: ', 'База AdiBags обновлена: ')..date('%d.%m.%Y %H:%M',updated),.7,.7,.7) end
    local external=addon:GetSirusAuctionUpdateTime()
    if external then tip:AddLine(T('Auctionator DB update this session: ', 'Обновление Auctionator в этой сессии: ')..date('%d.%m.%Y %H:%M',external),.7,.7,.7) end
end

-- Read-only prices in bag, loot and item-link tooltips. Generic item links
-- show a market reference, not proof that a specific copy can be sold.
function mod:AuctionItemTooltip(tip)
    local cfg = config()
    if not cfg.enabled or not cfg.auctionTooltip or InCombatLockdown() or not addon:HasSirusAuctionPrices() then return end
    local _,link = tip:GetItem()
    if type(link)~='string' or not link:match('item:%d+') then return end
    local b = tip:GetOwner()
    local isBag=b and b.sirusJunkTarget and b.acquired and b.container and b.GetItemId and b:GetItemId()
    local details=cfg.tooltipDetails or (IsShiftKeyDown and IsShiftKeyDown())
    local function externalTooltip(option)
        if not addon:HasSirusExternalAuctionPrices() or not Auctionator or not Auctionator.Config
            or not Auctionator.Config.Options or not Auctionator.Config.Get then return false end
        local key=Auctionator.Config.Options[option]
        if not key then return false end
        local ok,v=pcall(Auctionator.Config.Get,key)
        return ok and v
    end
    local total,priced,missing,bound,vendor,unit,status,stamp,source,quote
    if isBag then
        local current=GetContainerItemLink(b.bag,b.slot)
        if not current or link:match('item:[%-:%d]+') ~= current:match('item:[%-:%d]+') then return end
        local cache={}
        total,priced,missing,bound=addon:GetSirusButtonValue(b,'auction',cache)
        vendor=addon:GetSirusButtonValue(b,'vendor')
        unit,status,stamp,source,quote=addon:GetSirusAuctionSlotPrice(b.bag,b.slot,current,cache)
        if not unit and status=='unknown' and not addon:IsSirusTooltipBound(tip) then
            -- If binding could not be checked, a cached market PRICE is
            -- still useful, but never count it as sellable or in bag totals.
            unit,stamp,source,quote=addon:GetSirusAuctionPrice(current,cache)
            if unit then status='reference' end
        end
    else
        local name,_,_,_,_,class,subclass=GetItemInfo(link)
        if not name or (addon.BI and (class==addon.BI.Quest or subclass==addon.BI.Quest))
            or addon:IsSirusTooltipBound(tip) then return end
        unit,stamp,source,quote=addon:GetSirusAuctionPrice(link)
        status='reference';missing=unit and 0 or 1
    end
    local externalVendor=externalTooltip('VENDOR_TOOLTIPS')
    local externalAuction=source=='Auctionator' and externalTooltip('AUCTION_TOOLTIPS')
    if vendor and vendor>0 and not externalVendor then tip:AddDoubleLine((b.GetCount and b:GetCount()>1) and T('Vendor (stack)','Торговец (стопка)') or T('Vendor','Торговец'),money(vendor),.8,.8,.8,1,1,1) end
    if unit and not externalAuction then
        local label=status=='reference' and T('Auction (estimate)','Аукцион (оценка)') or T('Auction','Аукцион')
        tip:AddDoubleLine(label,money(unit),.8,.8,.8,1,.82,.3)
    elseif not unit and missing and missing>0 and not externalAuction then
        tip:AddLine(T('Auction: no cached price','Аукцион: нет цены в базе'),.7,.7,.7)
    end
    if total and (priced>1 or missing>0) and (not externalAuction or (b.GetStack and b:GetStack())) then
        tip:AddDoubleLine(T('Auction (stack)','Аукцион (стопка)'),estimate(total,missing,true),.8,.8,.8,1,.82,.3)
    end
    if quote and quote.partial then tip:AddLine(T('Price from search results','Цена из результатов поиска'),.9,.7,.3) end
    if details then
        if source then tip:AddLine(T('Source: ','Источник: ')..source,.7,.7,.7) end
        if stamp then tip:AddLine(T('Recorded: ','Цена записана: ')..date('%d.%m.%Y %H:%M',stamp),.7,.7,.7) end
        if isBag and status=='reference' then tip:AddLine(T('Tradability not verified','Возможность продажи не проверена'),.7,.7,.7) end
        if bound and bound>0 then tip:AddLine(T('Excluded bound items: ','Привязано / исключено: ')..bound,.7,.7,.7) end
        if isBag and missing and missing>0 then tip:AddLine(T('Unpriced items: ','Без подтверждённой оценки: ')..missing,.7,.7,.7) end
    elseif stamp and time()-stamp>86400 then
        tip:AddLine(T('Price over a day old','Цена старше суток'),.9,.7,.3)
    end
end
-- Additional gear/duplicate information is shown only while Shift is held.
function mod:SirusEquipmentTooltip(tip)
    if not config().enabled or InCombatLockdown() or not IsShiftKeyDown or not IsShiftKeyDown() then return end
    local b=tip:GetOwner()
    if not b or not b.sirusJunkTarget or not b.acquired or not b.container or not b:GetItemId() then return end
    local _,link=tip:GetItem()
    local current=GetContainerItemLink(b.bag,b.slot)
    if not link or not current or link:match('item:[%-:%d]+')~=current:match('item:[%-:%d]+') then return end
    local delta,state=addon:GetSirusGearComparison(current,{})
    if delta then
        tip:AddLine(T('Item level vs equipped: ','Уровень предмета относительно надетого: ')..string.format('%+d',delta),.8,.8,.8)
    elseif state=='empty' then tip:AddLine(T('Equipment slot is empty (class restrictions not checked).','Ячейка экипировки свободна (класс не проверен).'),.8,.8,.8,true) end
    local index=addon:SirusDuplicateIndex(b.container)
    local row=index[b:GetItemId()]
    if row and row.slots>1 then
        tip:AddLine(T('Same item ID here: ','Этот ID в окне: ')..row.slots..T(' slots, ',' яч., ')..row.units..T(' items',' шт.'),.8,.8,.8)
    end
end
local function update(frame, widget)
    local cfg = config()
    if not cfg.enabled or not (cfg.usage or cfg.value) then widget:Hide(); return end
    if not frame:IsVisible() or InCombatLockdown() then return end
    local used,total,value,unknown,_,_,_,ahValue,ahUnknown,_,ahPriced = scan(frame)
    local text = {}
    if cfg.usage then text[#text+1] = cfg.freeSlots and (T('Free: ','Своб.: ')..(total-used)) or (used .. '/' .. total) end
    if cfg.value then
        if addon:GetSirusValueSource() == 'auction' then
            text[#text+1] = T('AH: ', 'Аук: ') .. estimate(ahValue,ahUnknown,ahPriced>0,cfg.shortMoney)
        else
            text[#text+1] = T('Vendor: ', 'НПС: ') .. estimate(value,unknown,value>0,cfg.shortMoney)
        end
    end
    local label = table.concat(text, '  ')
    if widget.label:GetText() ~= label then
        widget.label:SetText(label)
        widget:SetWidth(math.max(30, widget.label:GetStringWidth()+8))
    end
    widget:Show()
end
function mod:RefreshStats(noSort)
    if statsTimer then self:CancelTimer(statsTimer, true); statsTimer=nil end
    for frame,widget in pairs(frames) do update(frame,widget) end
    if not noSort and (addon.HasSirusPriceSort and addon:HasSirusPriceSort() or addon.db.profile.sortingOrder == 'byValue') and not InCombatLockdown() and not addon.globalLock and not addon.holdYourBreath then
        self:SendMessage('AdiBags_OrderChanged')
    end
end
function mod:QueueStats(event, bag)
    if event=="AdiBags_AuctionPricesChanged" or event=="AuctionPricesChanged" then
        self.sirusPriceDirty=true; priceRevision=priceRevision+1
    elseif event=="AdiBags_BagUpdated" then invalidateBag(bag)
    elseif event=="GET_ITEM_INFO_RECEIVED" or event=="QUEST_LOG_UPDATE" or event=="UNIT_INVENTORY_CHANGED" then
        if event=="UNIT_INVENTORY_CHANGED" and bag~="player" then return end
        invalidateBag()
        addon:InvalidateSirusTradeCache()
    end
    if statsTimer or InCombatLockdown() then return end
    local cfg = config()
    if (not cfg.enabled or not (cfg.usage or cfg.value)) and not (addon.HasSirusPriceSort and addon:HasSirusPriceSort() or addon.db.profile.sortingOrder == 'byValue') then return end
    for frame in pairs(frames) do
        if frame:IsVisible() and (event ~= 'AdiBags_BagUpdated' or frame.bagIds[bag]) then
            statsTimer = self:ScheduleTimer('FlushStats', .2)
            return
        end
    end
end
function mod:FlushStats()
    statsTimer=nil
    local sort=self.sirusPriceDirty; self.sirusPriceDirty=nil
    self:RefreshStats(not sort)
end
function mod:OnBagFrameCreated(bag)
    local frame = bag:GetFrame()
    local widget = CreateFrame('Button', nil, frame)
    widget:SetSize(40,18)
    widget.label = widget:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
    widget.label:SetPoint('LEFT',widget,'LEFT',4,0)
    addon.SetupTooltip(widget, function(_, tip)
        local used,total,value,unknown,junk,junkValue,candidates,ahValue,ahUnknown,ahBound,ahPriced = scan(frame, true)
        tip:AddLine(T('Bag statistics', 'Содержимое сумок'),1,1,1)
        tip:AddLine(T('Occupied: ', 'Занято: ')..used..'/'..total)
        tip:AddLine(T('Free: ', 'Свободно: ')..(total-used))
        tip:AddLine(T('Vendor value: ', 'Цена у торговца: ')..estimate(value,unknown,value>0))
        if unknown > 0 then tip:AddLine(T('Unknown prices: ', 'Ячеек без цены: ')..unknown,1,.7,.2) end
        if addon:HasSirusAuctionPrices() then
            tip:AddLine(T('Auction estimate: ', 'Оценка аукциона: ')..estimate(ahValue,ahUnknown,ahPriced>0),1,.82,.3)
            tip:AddLine(T('Priced / unknown / excluded slots: ', 'Ячеек оценено / без цены / исключено: ')..ahPriced..' / '..ahUnknown..' / '..ahBound,.8,.8,.8)
            scanTime(tip)
            tip:AddLine(T('Not guaranteed sale proceeds; before fees.', 'Ориентир до комиссии, не гарантия продажи.'),.7,.7,.7,true)
        else
            tip:AddLine(T('Auction prices are not available yet.','Аукционные цены пока неизвестны.'),.8,.8,.8,true)
            if config().priceSource=='auto' then tip:AddLine(T('Automatic mode uses vendor prices for now.','Автоматический режим пока использует цены торговца.'),.8,.8,.8,true) end
        end
        if addon:HasSirusAuctionPrices() then
            tip:AddLine(T('Left-click: settings. Right-click: switch price source.', 'ЛКМ: настройки. ПКМ: сменить источник цен.'),1,.8,.3,true)
        else
            tip:AddLine(T('Left-click: settings.', 'ЛКМ: настройки.'),1,.8,.3,true)
        end
        if not frame.isBank then
            tip:AddLine(T('Eligible sale stacks: ', 'Стопок на продажу: ')..junk..' ('..money(junkValue)..')',.8,.8,.8)
            for i=1,math.min(#candidates,8) do tip:AddLine(candidates[i],.8,.8,.8) end
            if #candidates > 8 then tip:AddLine('...') end
            tip:AddLine(T('Preview only. Use the vendor button to sell. Click for settings.', 'Предпросмотр. Для продажи — кнопка у торговца. Клик — настройки.'),1,.8,.3,true)
        end
    end)
    widget:RegisterForClicks('LeftButtonUp','RightButtonUp')
    widget:SetScript('OnClick',function(_, button)
        if button ~= 'RightButton' then addon:OpenOptions('modules','SirusLayout'); return end
        if InCombatLockdown() then return end
        if addon:HasSirusAuctionPrices() then
            config().priceSource = addon:GetSirusValueSource() == 'auction' and 'vendor' or 'auction'
            mod:RefreshStats()
            LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
            if widget.UpdateTooltip and GameTooltip:GetOwner() == widget then widget:UpdateTooltip() end
        end
    end)
    frame:AddBottomWidget(widget,'LEFT',70)
    frames[frame] = widget
    frame:HookScript('OnShow',function() if not mod:IsEnabled() then return end; for id in pairs(frame.bagIds) do invalidateBag(id); addon:InvalidateSirusTradeCache(id) end; update(frame,widget); if (addon.HasSirusPriceSort and addon:HasSirusPriceSort() or addon.db.profile.sortingOrder == 'byValue') then mod:QueueStats('Show') end end)
    update(frame,widget)
end
local function orderSections(source,target)
    local frame = source.container
    if frame ~= target.container or source == target then return end
    local all = {}
    local ranks = addon.db.char.sirusOrders[frame.name] or {}
    for _,section in pairs(frame.sections) do all[#all+1] = section end
    table.sort(all,function(a,b)
        local ar,br = ranks[a.key] or math.huge,ranks[b.key] or math.huge
        if ar ~= br then return ar < br end
        local ao,bo = a:GetOrder(),b:GetOrder()
        if ao ~= bo then return ao > bo end
        if a.category ~= b.category then return a.category < b.category end
        return a.name < b.name
    end)
    local sourceIndex, targetIndex
    for i,section in ipairs(all) do
        if section == source then sourceIndex = i elseif section == target then targetIndex = i end
    end
    if not sourceIndex or not targetIndex then return end
    table.remove(all,sourceIndex)
    for i,section in ipairs(all) do if section == target then table.insert(all,i+(sourceIndex<targetIndex and 1 or 0),source); break end end
    local nextRanks = {}
    for i,section in ipairs(all) do nextRanks[section.key] = i end
    addon.db.char.sirusOrders[frame.name] = nextRanks
    mod:SendMessage('AdiBags_LayoutChanged')
end
function mod:SectionClick(_,header,mouseButton)
    local cfg = config()
    if not cfg.enabled or not cfg.fold or mouseButton ~= 'LeftButton' or GetCursorInfo() then return end
    if IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() or header.sirusDragging or (header.sirusDragEnded and GetTime()-header.sirusDragEnded < .15) then return end
    header.section:ToggleSirusFold()
end
function mod:SectionCreated(_,section)
    local header = section.Header
    header:RegisterForDrag('LeftButton')
    header:SetScript('OnDragStart', function(self)
        local cfg = config()
        self.sirusDragging = cfg.enabled and cfg.reorder and IsAltKeyDown() and not GetCursorInfo() and not InCombatLockdown()
    end)
    header:SetScript('OnDragStop', function(self)
        if not self.sirusDragging then return end
        self.sirusDragging = nil
        self.sirusDragEnded = GetTime()
        if InCombatLockdown() or GetCursorInfo() then return end
        local source = self.section
        if not source.container then return end
        local x,y = GetCursorPosition()
        for _,candidate in pairs(source.container.sections) do
            local h = candidate.Header
            if candidate ~= source and h:IsVisible() then
                local left,bottom,width,height = h:GetRect()
                local scale = h:GetEffectiveScale()
                local px,py = x/scale,y/scale
                if left and px >= left and px <= left+width and py >= bottom and py <= bottom+height then
                    orderSections(source,candidate)
                    return
                end
            end
        end
    end)
end
-- Per-button comparisons are short-lived display data.
local comparisonCache,comparisonAt={},nil
function mod:UpdateButton(_,button)
    local label = overlays[button]
    local cfg = config()
    if not cfg.enabled or not cfg.compare then if label then label:Hide() end; return end
    if not addon.GetSirusGearComparison then return end
    local now=clock()
    if not comparisonAt or now<comparisonAt or now-comparisonAt>.5 then comparisonCache={};comparisonAt=now end
    local delta,state=addon:GetSirusGearComparison(button:GetItemLink(),comparisonCache)
    if state~='empty' and (not delta or delta==0) then if label then label:Hide() end; return end
    if not label then
        label = button:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
        label:SetPoint('TOP',button,'TOP',0,-2)
        overlays[button] = label
    end
    label:SetText(state=='empty' and '+' or string.format('%+d',delta))
    if state=='empty' or delta>0 then label:SetTextColor(.3,1,.3) else label:SetTextColor(1,.4,.4) end
    label:Show()
end
function mod:RefreshEquipment() comparisonCache={};comparisonAt=nil;self:SendMessage('AdiBags_UpdateAllButtons') end
function mod:RefreshLayout()
    if InCombatLockdown() then return end
    invalidateBag(); addon:InvalidateSirusTradeCache()
    for frame in pairs(frames) do
        frame:UpdateSkin()
        for _,section in pairs(frame.sections) do section:SetDirtyLevel(2); section:UpdateSirusHeader() end
    end
    self:RefreshStats()
    self:SendMessage('AdiBags_LayoutChanged')
    self:RefreshEquipment()
end
function mod:AuctionPricesChanged()
    if self:IsEnabled() then self:SendMessage('AdiBags_AuctionPricesChanged') end
end
function mod:ConnectAuctionator()
    addon:RegisterSirusAuctionUpdates(function() mod:AuctionPricesChanged() end)
    self:AuctionPricesChanged()
end
function mod:AuctionAddonLoaded(_, name)
    if name == 'Auctionator' then self:ConnectAuctionator() end
end
function mod:OnEnable()
    if not self.auctionTooltipHooked then
        GameTooltip:HookScript('OnTooltipSetItem',function(tip)
            if mod:IsEnabled() then mod:AuctionItemTooltip(tip); if addon.GetSirusGearComparison then mod:SirusEquipmentTooltip(tip) end end
        end)
        self.auctionTooltipHooked = true
    end
    if not self.auctionLinkTooltipHooked and ItemRefTooltip and ItemRefTooltip.HookScript then
        self.auctionLinkTooltipHooked=pcall(ItemRefTooltip.HookScript,ItemRefTooltip,'OnTooltipSetItem',function(tip)
            if mod:IsEnabled() then mod:AuctionItemTooltip(tip) end
        end)
    end
    self:RegisterEvent('ADDON_LOADED','AuctionAddonLoaded')
    self:RegisterEvent('AUCTION_HOUSE_CLOSED','AuctionPricesChanged')
    self:ConnectAuctionator()
    addon.RegisterSectionHeaderScript(self,'OnClick','SectionClick')
    self:RegisterMessage('AdiBags_SectionCreated','SectionCreated')
    self:RegisterMessage('AdiBags_UpdateButton','UpdateButton')
    self:RegisterMessage('AdiBags_BagUpdated','QueueStats')
    self:RegisterMessage('AdiBags_FiltersChanged','QueueStats')
    self:RegisterMessage('AdiBags_AuctionPricesChanged','QueueStats')
    -- Older clients may not expose this cache event; BAG_UPDATE and OnShow also refresh.
    pcall(self.RegisterEvent,self,'GET_ITEM_INFO_RECEIVED','QueueStats')
    self:RegisterEvent('PLAYER_EQUIPMENT_CHANGED','RefreshEquipment')
    self:RegisterEvent('QUEST_LOG_UPDATE','QueueStats')
    self:RegisterEvent('UNIT_INVENTORY_CHANGED','QueueStats')
    self:RegisterEvent('PLAYER_REGEN_ENABLED','RefreshLayout')
    local pool = addon:GetPool('Section')
    if pool then for section in pool:IterateAllObjects() do self:SectionCreated(nil,section) end end
    addon:HookBagFrameCreation(self,'OnBagFrameCreated')
    self:RefreshLayout()
end
function mod:OnDisable()
    if statsTimer then self:CancelTimer(statsTimer, true); statsTimer=nil end
    addon.UnregisterAllSectionHeaderScripts(self)
    invalidateBag();addon:InvalidateSirusTradeCache();comparisonCache={};comparisonAt=nil
    for _,widget in pairs(frames) do widget:Hide() end
    for _,label in pairs(overlays) do label:Hide() end
end
function mod:GetOptions()
    local function toggle(key,en,russian,order)
        return {type='toggle', name=T(en,russian),order=order,disabled=function() return InCombatLockdown() end,get=function() return config()[key] end,
            set=function(_,v) if not InCombatLockdown() then config()[key]=v; mod:RefreshLayout() end end}
    end
    return {
        reference=toggle('reference','Reference-style inventory layout','Новый интерфейс в стиле WoW',5),
        enabled=toggle('enabled','Enable layout features','Включить улучшения',10),
        compact=toggle('compact','Compact categories automatically','Автоматически уплотнять категории',19),
        tooltipDetails=toggle('tooltipDetails','Always show detailed price information','Всегда показывать подробности цен (иначе Shift)',54),
        fold=toggle('fold','Fold sections on left-click','Сворачивать разделы по ЛКМ',20),
        reorder=toggle('reorder','Alt-drag section headers to reorder','Alt + перетаскивание заголовка',30),
        usage=toggle('usage','Show occupied / total slots','Показывать занятые / все ячейки',40),
        freeSlots=toggle('freeSlots','Show free slots instead of occupied / total','Показывать свободные ячейки вместо занятых / всех',41),
        shortMoney=toggle('shortMoney','Compact value in bag footer','Короткая сумма внизу окна',49),
        value=toggle('value','Show bag value','Показывать оценку стоимости сумок',50),
        priceSource={type='select',name=T('Price source','Источник цен'),order=51,
            desc=T('Use saved prices from AdiBags or optional Auctionator. Auto uses vendor prices until a database is available.','Цены из базы AdiBags или необязательного Auctionator. В автоматическом режиме до получения цен используется торговец.'),
            values={auto=T('Automatic (auction if available)','Автоматически (аукцион, если доступен)'),vendor=T('Vendor','Торговец'),auction=T('Auction','Аукцион')},
            get=function() return config().priceSource end,
            set=function(_,v) if not InCombatLockdown() then config().priceSource=v; mod:RefreshStats() end end},
        auctionTooltip=toggle('auctionTooltip','Show auction estimate in item tooltips','Показывать аукционную цену в подсказках предметов',52),
        auctionStatus={type='description',order=53,name=function()
            if addon:HasSirusExternalAuctionPrices() then return T('Auctionator connected (optional).','Auctionator подключён (необязательно).') end
            if addon:HasSirusLocalPrices() then return T('Own database: ','Собственная база: ')..addon:GetSirusLocalPriceCount()..T(' items',' предметов') end
            return T('Open the auction house and click Scan prices. No extra addon required.','Откройте аукцион и нажмите «Сканировать цены». Другой аддон не требуется.')
        end},
        compare=toggle('compare','Show item-level difference / empty equipment slot','Разница уровня предметов / свободная ячейка экипировки',60),
        theme={type='select',name=T('Theme','Тема'),order=70,values={sirus=T('Sirus preset','Стиль Sirus'),custom=T('Custom','Своя тема'),dark=T('Dark','Тёмная'),classic=T('Classic','Классическая'),minimal=T('Minimal','Минимализм')},get=function() return config().theme end,set=function(_,v) if not InCombatLockdown() then config().theme=v; mod:RefreshLayout() end end},
        resetOrder={type='execute',name=T('Reset section order','Сбросить порядок разделов'),order=80,func=function() if not InCombatLockdown() then wipe(addon.db.char.sirusOrders); mod:RefreshLayout() end end},
        resetFold={type='execute',name=T('Unfold all sections','Развернуть все разделы'),order=90,func=function() if not InCombatLockdown() then wipe(addon.db.char.sirusFolded); mod:RefreshLayout() end end},
        protection={type='description',name=T('Vendor preview excludes favorites and protected IDs. Actual sale has additional checks.','Список мусора исключает избранное и защищённые ID. При продаже выполняются дополнительные проверки.'),order=100},
        protect={type='input',name=T('Protect item ID or link','Защитить ID или ссылку предмета'),order=110,get=function() return '' end,set=function(_,v) local id=tonumber(v) or tonumber(v:match('item:(%d+)')); if id and id>0 and id==math.floor(id) then mod.db.profile.protected[id]=true; mod:SendMessage('AdiBags_FiltersChanged',true); mod:RefreshEquipment(); mod:RefreshStats() end end},
        unprotect={type='select',name=T('Remove protection','Снять защиту'),order=120,values=function() local t={}; for id in pairs(mod.db.profile.protected) do t[id]=(GetItemInfo(id) or tostring(id))..' ('..id..')' end; return t end,get=function() return nil end,set=function(_,id) mod.db.profile.protected[id]=nil; mod:SendMessage('AdiBags_FiltersChanged',true); mod:RefreshEquipment(); mod:RefreshStats() end},
    }
end
