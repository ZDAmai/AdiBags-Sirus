-- Native Sirus sell form integration. No direct auction posting calls, no
-- extra confirmation dialog, no private market queries. The client owns
-- selection, quantity, deposit, duration, validation and actual posting.
local addonName,addon=...
local ru=GetLocale()=='ruRU'
local function T(en,rus) return ru and rus or en end
local function truth(v) return v==true or v==1 end
local function call(fn,...)
    if type(fn)~='function' then return nil end
    local ok,a,b=pcall(fn,...)
    if ok then return a,b end
end
local function object(v) return type(v)=='table' or type(v)=='userdata' end
local function visible(f) return object(f) and truth(call(f.IsVisible or f.IsShown,f)) end
local function money(n)
    return string.format('%d%s %02d%s %02d%s',math.floor(n/10000),T('g','з'),math.floor(n/100)%100,T('s','с'),n%100,T('c','м'))
end
local function integer(n)
    return type(n)=='number' and n>=0 and n<math.huge and n==math.floor(n)
end
local function say(s)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage('|cffd8ae60AdiBags:|r '..s) end
end
local function keyString(k)
    if type(k)~='table' or not integer(k.itemID) or k.itemID==0 then return nil end
    local level,suffix,pet=k.itemLevel or 0,k.itemSuffix or 0,k.battlePetSpeciesID or 0
    if not integer(level) or type(suffix)~='number' or suffix~=math.floor(suffix) or math.abs(suffix)==math.huge or not integer(pet) then return nil end
    return k.itemID..':'..level..':'..suffix..':'..pet
end
local function getFrame(root)
    if not object(root) then return end
    if visible(root.CommoditiesSellFrame) then return root.CommoditiesSellFrame,2 end
    if visible(root.ItemSellFrame) then return root.ItemSellFrame,1 end
end
local function supports(root)
    return object(root) and object(root.CommoditiesSellFrame) and object(root.ItemSellFrame)
        and type(root.CommoditiesSellFrame.GetItem)=='function' and type(root.ItemSellFrame.GetItem)=='function'
end
local function nativeContext()
    local root=AuctionHouseFrame
    if not visible(root) then return end
    local frame,kind=getFrame(root)
    if not frame then return end
    local loc=call(frame.GetItem,frame)
    if not object(loc) then return nil,frame end
    local bag,slot=call(loc.GetBagAndSlot,loc)
    if not integer(bag) or bag>4 or not integer(slot) or slot==0 then return nil,frame end
    local link=GetContainerItemLink(bag,slot)
    local id=link and tonumber(link:match('item:(%d+)'))
    local valid=call(loc.IsValid,loc)
    if not id or (not truth(valid) and valid~=id) then return nil,frame end
    local a=C_AuctionHouse
    local k=a and call(a.GetItemKeyFromItem,loc)
    local encoded=keyString(k)
    if not encoded or k.itemID~=id then return nil,frame end
    -- Compare exact item variants. The stock item-sell form uses buyoutAmount
    -- as its per-item price, even when a search row aggregates multiple items.
    return {frame=frame,kind=kind,location=loc,bag=bag,slot=slot,id=id,link=link,key=k,encoded=encoded}
end
local function same(a,b)
    return a and b and a.frame==b.frame and a.kind==b.kind and a.bag==b.bag
        and a.slot==b.slot and a.link==b.link and a.encoded==b.encoded
end
local function blocked()
    return InCombatLockdown() or addon.globalLock
        or (addon.IsSirusAuctionScanning and addon:IsSirusAuctionScanning()) or GetCursorInfo()
end
function addon:IsSirusNativePostPending()
    local root=AuctionHouseFrame
    if not visible(root) then return false end
    local f=getFrame(root)
    return visible(AuctionHouseMultisellProgressFrame) or visible(root.DialogOverlay)
        or (f and (truth(f.multisellInProgress) or visible(f.DisabledOverlay) or (f.pendingPost~=nil and f.pendingPost~=false))) or false
end
function addon:HasSirusNativeSellItem()
    local f=getFrame(AuctionHouseFrame)
    return f and object(call(f.GetItem,f)) or false
end

-- Only real positive buyouts; group equal prices before selecting the
-- two lowest DISTINCT tiers. Unknown quantities and different item
-- variants are excluded, not made up. Own offers remain in market totals.
local function levels(rows,kind,encoded)
    local byPrice={}
    for _,row in ipairs(rows) do
        if type(row)=='table' then
            local price
            -- Do not substitute a bid for the stock per-item buyout.
            if kind==2 then price=row.unitPrice else price=row.buyoutAmount end
            local quantity=row.quantity
            if integer(price) and price>0 and integer(quantity) and quantity>0
                and (kind==2 or keyString(row.itemKey)==encoded) then
                local result=byPrice[price]
                if not result then result={price=price,count=0,own=false};byPrice[price]=result end
                result.count=result.count+quantity
                result.own=result.own or truth(row.containsOwnerItem) or truth(row.containsAccountItem)
            end
        end
    end
    local first,second
    for _,entry in pairs(byPrice) do
        if not first or entry.price<first.price then second=first;first=entry
        elseif not second or entry.price<second.price then second=entry end
    end
    return first,second
end
function addon:SirusAuctionPriceLevels(rows,kind,k)
    return levels(rows,kind,keyString(k))
end
local current,quote,area,driver,registered,active,loading=nil,nil,nil,nil,{},false,false
local events={'COMMODITY_SEARCH_RESULTS_UPDATED','COMMODITY_SEARCH_RESULTS_ADDED','ITEM_SEARCH_RESULTS_UPDATED','ITEM_SEARCH_RESULTS_ADDED'}
local function hasEvents(kind)
    return registered[kind==2 and events[1] or events[3]]~=nil
end
local function priceField(c)
    if not c then return end
    local f=c.frame
    -- Sirus may use the stock retail price input or a different legacy field.
    local field=f.PriceInput
    if c.kind==1 and not object(field) then field=f.BuyoutPriceInput or f.BuyoutPrice end
    if object(field) and type(field.SetAmount)=='function' then return field end
end
local function canUse(c)
    if not c or blocked() or addon:IsSirusAuctionPosting() then return false end
    local a=C_AuctionHouse
    return a and truth(call(a.IsThrottledMessageSystemReady)) or false
end
local function applyPrice(index)
    local c=nativeContext()
    if not same(c,current) or not quote or GetTime()-quote.stamp>60 or not canUse(c) then
        say(T('Price is out of date. Refresh the native auction list.','Цена устарела. Обновите список лотов аукциона.'));return
    end
    local tier=quote[index]
    if not tier then return end
    local field=priceField(c)
    if field then
        local ok=pcall(field.SetAmount,field,tier.price)
        if ok and (type(field.GetAmount)~='function' or call(field.GetAmount,field)==tier.price) then return end
    end
    say(T('Set the native buyout price manually: ','Введите в штатное поле выкупа: ')..money(tier.price))
end
local function buildArea()
    local toolbar=addon.GetSirusAuctionToolbar and addon:GetSirusAuctionToolbar()
    if not toolbar or area then return end
    area=CreateFrame('Frame',nil,toolbar)
    area:SetSize(338,70);area:SetPoint('TOPLEFT',toolbar,'TOPLEFT',12,-118)
    local function label(x,y,w)
        local l=area:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
        l:SetPoint('TOPLEFT',area,'TOPLEFT',x,y);l:SetWidth(w);l:SetJustifyH('LEFT')
        return l
    end
    area.lines={label(0,-3,240),label(0,-26,240)}
    area.buttons={}
    for i=1,2 do
        local b=CreateFrame('Button',nil,area,'UIPanelButtonTemplate')
        b:SetSize(84,20);b:SetPoint('TOPRIGHT',area,'TOPRIGHT',0,-(i-1)*23)
        b:SetText(T('Set price','Поставить'))
        b:SetScript('OnClick',function() applyPrice(i) end)
        area.buttons[i]=b
    end
    area.note=label(0,-46,338)
    area.note:SetHeight(24);area.note:SetJustifyV('TOP')
    area:Hide()
end
local function dimension(f,method)
    if not object(f) then return end
    local v=call(f[method],f)
    if type(v)=='number' and v==v and math.abs(v)<math.huge then return v end
end
local function layout(frame)
    local toolbar=addon:GetSirusAuctionToolbar()
    local width,height=338,70
    local target,x,y=toolbar,12,-118
    -- Put the comparison directly below the stock Post button when the
    -- client has the verified empty space. Anchor our own frame only;
    -- never resize, replace or hook native sell controls. Sirus skins and
    -- small windows may have no room; use the existing toolbar instead.
    local post=frame.PostButton
    local fs,ps,as=dimension(frame,'GetEffectiveScale'),dimension(post,'GetEffectiveScale'),dimension(area,'GetEffectiveScale')
    local top,bottom,w,pb=dimension(frame,'GetTop'),dimension(frame,'GetBottom'),dimension(frame,'GetWidth'),dimension(post,'GetBottom')
    local check=frame.BuyoutModeCheckButton
    local ct,cs=dimension(check,'GetTop'),dimension(check,'GetEffectiveScale')
    if visible(post) and fs and ps and as and fs>0 and ps>0 and as>0 and top and bottom and w and pb then
        local floor=bottom*fs+8*as
        if visible(check) then
            if ct and cs then floor=math.max(floor,ct*cs+3*as) else floor=pb*ps end
        end
        if pb*ps-floor>=(height+4)*as and w*fs/as>=292 then
            target=frame;width=math.min(338,w*fs/as-24)
            x=12;y=(pb*ps-top*fs)/as-4
        end
    end
    if area.layoutTarget~=target or area.layoutWidth~=width or area.layoutY~=y then
        area:ClearAllPoints();area:SetPoint('TOPLEFT',target,'TOPLEFT',x,y);area:SetSize(width,height)
        for i=1,2 do area.lines[i]:SetWidth(width-90) end
        area.note:SetWidth(width)
        area.layoutTarget,area.layoutWidth,area.layoutY=target,width,y
    end
    addon:SetSirusAuctionToolbarMarketVisible(target==toolbar)
end
local function hide()
    if area then area:Hide() end
    local p=addon.GetSirusAuctionToolbar and addon:GetSirusAuctionToolbar()
    if p and p.queue then p.queue:SetText(T('Post marked items','Выставить отмеченные')) end
    if addon.SetSirusAuctionToolbarMarketVisible then addon:SetSirusAuctionToolbarMarketVisible(false) end
end
local function render(frame)
    if not active or not frame or blocked() or addon:IsSirusNativePostPending() then hide();return end
    buildArea()
    if not area then return end
    local p=addon:GetSirusAuctionToolbar()
    if p and p.queue then p.queue:SetText(T('Next marked item','Следующий отмеченный')) end
    area:Show()
    layout(frame)
    local stale=quote and GetTime()-quote.stamp>60
    local usable=not stale and canUse(current) and priceField(current)
    for i=1,2 do
        local tier=quote and quote[i]
        local prefix=i==1 and T('Lowest/item: ','Мин./шт.: ') or T('Next/item: ','2-я/шт.: ')
        local value=tier and (money(tier.price)..' ('..tier.count..T(' pcs',' шт.')..')'..(tier.own and ' *' or '')) or '—'
        area.lines[i]:SetText(prefix..value)
        if tier and usable then area.buttons[i]:Enable() else area.buttons[i]:Disable() end
    end
    local note
    if not current then
        note=T('Place an item in the native sell slot.','Выберите предмет в штатном слоте продажи.')
    elseif not hasEvents(current.kind) then
        note=T('Market events unavailable. Use native prices.','API цен недоступно. Смотрите штатный список лотов.')
    elseif not quote then
        note=T('Waiting for prices. Refresh the native list if needed.','Ждём цены. При необходимости обновите список лотов.')
    elseif stale then
        note=T('Prices are older than 1 minute. Refresh the list.','Цены старше минуты. Обновите список лотов.')
    elseif not quote[1] then
        note=T('No comparable buyout among loaded listings.','В загруженных лотах нет подходящих цен выкупа.')
    else
        local a,b=quote[1],quote[2]
        local gap=b and b.price>=a.price*1.5 and a.count<=3 and b.count>=a.count*2
        if gap then note=T('Large gap: check the cheap listing.','Разрыв цен: проверьте дешёвый лот.');if quote.full==false then note=note..T(' Partial list.',' Не все лоты.') end
        elseif quote.full==false then note=T('Not all listings loaded.','Загружены не все лоты.')
        elseif not b then note=T('No second distinct price in loaded listings.','Другой цены в загруженных лотах нет.')
        elseif not priceField(current) then note=T('Enter a chosen price in the native field.','Введите выбранную цену в штатное поле.')
        else note=T('Loaded listings. * includes your offers.','По загруженным лотам. * есть ваши предложения.') end
    end
    area.note:SetText(note)
end
local function sync()
    if not active or blocked() or not visible(AuctionHouseFrame) then current=nil;quote=nil;hide();return end
    local c,emptyFrame=nativeContext()
    if not same(c,current) then current=c;quote=nil end
    return c,(c and c.frame or emptyFrame or getFrame(AuctionHouseFrame))
end
local function onResults(_,event,k)
    if not active or blocked() then return end
    local c,frame=sync()
    if not c then render(frame);return end
    local commodity=event==events[1] or event==events[2]
    if commodity~=(c.kind==2) then return end
    if commodity then
        if k~=c.id then return end
    else
        local eventKey=keyString(k)
        local displayed=c.frame.listDisplayedItemKey
        -- The native gear-sell list may query a normalized item key with
        -- level/suffix 0. Accept that exact list, but still filter every row
        -- by the selected item's actual key before comparing prices.
        if eventKey~=c.encoded and not (eventKey and type(displayed)=='table' and displayed.itemID==c.id and keyString(displayed)==eventKey) then return end
    end
    local a=C_AuctionHouse
    if not a then return end
    local n,reader,full,ref
    if commodity then
        ref=c.id;n=call(a.GetNumCommoditySearchResults,ref);reader=a.GetCommoditySearchResultInfo
        if type(a.HasFullCommoditySearchResults)=='function' then full=call(a.HasFullCommoditySearchResults,ref) end
    else
        ref=k;n=call(a.GetNumItemSearchResults,ref);reader=a.GetItemSearchResultInfo
        if type(a.HasFullItemSearchResults)=='function' then full=call(a.HasFullItemSearchResults,ref) end
    end
    if not integer(n) or type(reader)~='function' then return end
    -- Rebuild from the client's current list after each matching result event;
    -- added/updated notifications cannot double-count previous rows.
    local rows={}
    for i=1,n do
        local row=call(reader,ref,i)
        if type(row)=='table' then rows[#rows+1]=row else full=false end
    end
    if not same(nativeContext(),c) then return end
    local a1,a2=levels(rows,c.kind,c.encoded)
    quote={a1,a2,stamp=GetTime()}
    if full==false or full==0 then quote.full=false elseif truth(full) then quote.full=true end
    render(frame)
end
function addon:StartSirusAuctionNative()
    if not supports(AuctionHouseFrame) then return end
    active=true
    if not driver then driver=CreateFrame('Frame',nil,UIParent);driver:SetScript('OnEvent',onResults) end
    for _,event in ipairs(events) do
        if not registered[event] then
            local ok,v=false,nil
            if FrameUtil and type(FrameUtil.RegisterFrameForCustomEvents)=='function' then
                ok,v=pcall(FrameUtil.RegisterFrameForCustomEvents,driver,{event})
                if ok and v~=false and v~=0 then registered[event]='custom' end
            end
            if not registered[event] and type(driver.RegisterEvent)=='function' then
                ok,v=pcall(driver.RegisterEvent,driver,event)
                if ok and v~=false and v~=0 then registered[event]='native' end
            end
        end
    end
    self:TickSirusAuctionNative()
end
function addon:CloseSirusAuctionNative()
    active=false;current=nil;quote=nil
    if driver then
        for event,mode in pairs(registered) do
            if mode=='custom' and FrameUtil and FrameUtil.UnregisterFrameForCustomEvents then
                pcall(FrameUtil.UnregisterFrameForCustomEvents,driver,{event})
            elseif mode=='native' then pcall(driver.UnregisterEvent,driver,event) end
            registered[event]=nil
        end
    end
    hide()
end
function addon:TickSirusAuctionNative()
    if not active or loading then return end
    local _,frame=sync()
    render(frame)
end
function addon:OpenSirusAuctionNativeQueue(mod)
    local root=AuctionHouseFrame
    if not supports(root) then return false end
    if type(root.SetPostItem)~='function' then
        say(T('Drag a marked item into the native sell slot. The price comparison works there; legacy queue is in options.','Перетащите отмеченную вещь в штатный слот продажи. Сравнение цен появится там; старая очередь есть в настройках.'))
        return true
    end
    if not visible(root) or blocked() or self:IsSirusAuctionPosting() then
        say(T('Auction busy. Finish the current action first.','Сначала завершите текущее действие на аукционе.'));return true
    end
    local a=C_AuctionHouse
    if not a or not truth(call(a.IsThrottledMessageSystemReady)) then
        say(T('Auction busy. Try again in a moment.','Аукцион занят. Попробуйте чуть позже.'));return true
    end
    if not active then self:StartSirusAuctionNative() end
    local c=nativeContext()
    local item=mod:NextNativeItem(c and c.bag,c and c.slot)
    if not item then
        say(T('No other marked items available.','Других доступных отмеченных предметов нет.'));return true
    end
    if not mod:CloseLegacyPanel() then return true end
    current=nil;quote=nil
    loading=true
    -- Use the client method once, only on this explicit click. Never pretend
    -- a failure succeeded or automatically try to post through another API.
    local ok=pcall(root.SetPostItem,root,item.location)
    loading=false
    local loaded=nativeContext()
    if not ok or not loaded or loaded.bag~=item.bag or loaded.slot~=item.slot or loaded.id~=item.id then
        say(T('Native sell slot could not be filled. Drag the item manually or use the legacy queue in options.',
            'Не удалось заполнить штатный слот. Перетащите вещь вручную или откройте старую очередь в настройках.'))
        self:TickSirusAuctionNative()
        return true
    end
    self:TickSirusAuctionNative()
    return true
end
