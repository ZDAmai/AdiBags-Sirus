-- Independent, explicitly confirmed posting of marked bag items using Sirus auction API.
local addonName, addon = ...
local mod = addon:NewModule('SirusAuctionQueue','AceEvent-3.0','AceTimer-3.0')
local ru=GetLocale()=='ruRU'
local function T(en,rus) return ru and rus or en end
mod.uiName=T('Sirus: auction queue','Sirus: очередь аукциона')
mod.uiDesc=T('Mark item types for the native sell form, compare prices and post with the native post button.','Отмечайте виды предметов для штатной продажи, сравнивайте цены и выставляйте лоты кнопкой игры.')
local controls, headerButtons={},{}
local panel, selected, pending, proposal
local skipped,blocked={},{}
local countDirty=true
local lastDiagnostics,lastEligible={},nil
local bindingStates={}
local duration=2
local function truth(v) return v==true or v==1 end
-- Sirus ItemLocation:IsValid() returns the item ID for an occupied slot
-- (confirmed in-game: Copper Ore returned 2770). Accept only the matching
-- positive ID, or the conventional boolean/1; never accept arbitrary numbers.
local function itemTruth(v,id)
    return truth(v) or (type(v)=='number' and type(id)=='number' and id>0 and v==id)
end
local function call(fn,...)
    if type(fn)~='function' then return nil end
    local ok,v=pcall(fn,...)
    if ok then return v end
end
local function ah() return C_AuctionHouse end
local function open()
    return AuctionHouseFrame and AuctionHouseFrame:IsVisible() and not InCombatLockdown()
end
local postingFunctions={'PostItem','PostCommodity','IsSellItemValid','GetItemCommodityStatus','GetAvailablePostCount','GetMaxBidPrice','CalculateItemDeposit','CalculateCommodityDeposit','IsThrottledMessageSystemReady'}
local function apiReady()
    if not open() then return false end
    local a=ah()
    if type(a)~='table' then return false,'C_AuctionHouse' end
    if not ItemLocation or type(ItemLocation.CreateFromBagAndSlot)~='function' then return false,'ItemLocation.CreateFromBagAndSlot' end
    for _,name in ipairs(postingFunctions) do
        if type(a[name])~='function' then return false,'C_AuctionHouse.'..name end
    end
    return true
end
local function say(message)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage('|cffd8ae60AdiBags:|r '..message) end
end
local function money(n)
    return string.format('%d%s %02d%s %02d%s',math.floor(n/10000),T('g','з'),math.floor(n/100)%100,T('s','с'),n%100,T('c','м'))
end
local function protected(id)
    local layout=addon:GetModule('SirusLayout',true)
    local fav=addon:GetModule('SirusFavorites',true)
    local vendor=addon:GetModule('SirusVendor',true)
    return (vendor and vendor.GetMark and vendor:GetMark(id)=='keep') or id==6948 or (layout and layout.db and layout.db.profile.protected[id])
        or (fav and fav.db and fav.db.profile.items[id])
end
local function identity(bag,slot)
    local link=GetContainerItemLink(bag,slot)
    local id=link and tonumber(link:match('item:(%d+)'))
    local _,count,locked=GetContainerItemInfo(bag,slot)
    if id and type(count)=='number' and count>0 and not truth(locked) then return id,link,count end
end
function mod:OnInitialize()
    self.db=addon.db:RegisterNamespace(self.moduleName,{char={marks={}},profile={nativeSell=true}})
    addon:SetCategoryOrder(T('For auction','На аукцион'),105)
end
function mod:IsMarked(id)
    return self.db and id and self.db.char.marks[id] or false
end
function mod:Changed()
    countDirty=true
    self:SendMessage('AdiBags_FiltersChanged',true)
    self:SendMessage('AdiBags_UpdateAllButtons')
    LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
end
function mod:Toggle(id)
    if not self:IsEnabled() or not self.db or InCombatLockdown() or addon.globalLock or pending or proposal or type(id)~='number' or id<=0 or id~=math.floor(id) or id==math.huge then return false end
    if self:IsMarked(id) then self.db.char.marks[id]=nil; self:Changed(); return true end
    if protected(id) then say(T('Item is protected.','Предмет защищён или находится в избранном.')); return false end
    local valid=false
    for bag=0,4 do
        for slot=1,GetContainerNumSlots(bag) or 0 do
            local itemID,link=identity(bag,slot)
            if itemID==id and addon:GetSirusTradeStatus(bag,slot,link)=='tradeable' then valid=true; break end
        end
        if valid then break end
    end
    if not valid then say(T('No tradeable copy found in bags.','В сумках нет доступного для продажи экземпляра.')); return false end
    local vendor=addon:GetModule('SirusVendor',true)
    if vendor and vendor.GetMark and vendor:GetMark(id)=='keep' then
        say(T('Remove the keep mark first.','Сначала снимите метку «Не продавать».')); return false
    end
    if vendor and vendor.GetMark and vendor:GetMark(id)=='sell' then
        if not vendor:SetMark(id,nil) then return false end
    end
    self.db.char.marks[id]=true
    self:Changed()
    return true
end
function mod:IsMarkedSlot(bag,slot,id)
    if not self:IsEnabled() or not self:IsMarked(id) or type(bag)~="number" or bag<0 or bag>4 or protected(id) then return false end
    local link=GetContainerItemLink(bag,slot)
    if not link then return false end
    local k=bag..':'..slot
    local record=bindingStates[k]
    if not InCombatLockdown() then
        local status=addon:GetSirusTradeStatus(bag,slot,link)
        bindingStates[k]={link=link,status=status}
        return status=='tradeable'
    end
    return record and record.link==link and record.status=='tradeable' or false
end
BINDING_NAME_ADIBAGS_SIRUS_TOGGLE_AUCTION=T('Toggle auction mark on hovered item','Пометить предмет на аукцион')
function AdiBags_SirusToggleAuction()
    if not GetMouseFocus or GetCursorInfo() then return end
    local b=GetMouseFocus()
    if b and b.sirusJunkTarget and b.acquired and b:IsVisible() and b.bag and b.bag>=0 and b.bag<=4 then
        local id=identity(b.bag,b.slot)
        if id and id==b:GetItemId() then mod:Toggle(id) end
    end
end
local function markCursor()
    if InCombatLockdown() or pending or proposal then return end
    local kind,id=GetCursorInfo()
    if kind~='item' or type(id)~='number' then return end
    ClearCursor()
    if not GetCursorInfo() then mod:Toggle(id) end
end
function mod:OnBagFrameCreated(bag)
    local f=bag:GetFrame()
    if f.isBank then return end
    local b=CreateFrame('Button',nil,f,'UIPanelButtonTemplate')
    b:SetSize(22,20); b:SetText(T('AH','А'))
    b:SetScript('OnReceiveDrag',markCursor)
    b:SetScript('OnClick',function()
        if GetCursorInfo()=='item' then markCursor()
        elseif not GetCursorInfo() then
            if open() then mod:OpenQueue() else addon:OpenOptions('modules','SirusAuctionQueue') end
        end
    end)
    addon.SetupTooltip(b,{T('For auction','На аукцион'),T('Drag a tradeable item here to mark or unmark all copies of its ID.','Перетащите предмет для отметки / отмены. Правило действует на все экземпляры его ID.'),T('Click: queue at auction, settings elsewhere.','Клик: у аукциониста — очередь, вне аукциона — настройки.')})
    f:AddHeaderWidget(b,9)
    headerButtons[b]=true
end
function mod:UpdateLabel(_,b)
    local label=controls[b]
    if b.bag and self:IsMarkedSlot(b.bag,b.slot,b:GetItemId()) then
        if not label then
            label=b:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
            label:SetPoint('TOPLEFT',b,'TOPLEFT',2,-1)
            controls[b]=label
        end
        label:SetText(T('AH','А')); label:SetTextColor(.35,.8,1); label:Show()
    elseif label then label:Hide() end
end
local function read(fn,...)
    if type(fn)~='function' then return nil,'missing' end
    local ok,v=pcall(fn,...)
    if not ok then return nil,tostring(v):sub(1,130) end
    return v
end
local function detail(v,err)
    if err then return err end
    if type(v)=='table' then return 'table' end
    return tostring(v)
end
local function inspect(bag,slot,fresh,native)
    if (not native and not apiReady()) or (native and (not open() or type(ah())~='table' or not ItemLocation)) then return nil,'api','Auction API unavailable' end
    local id,link,count=identity(bag,slot)
    if not id then
        local _,n,locked=GetContainerItemInfo(bag,slot)
        return nil,'slot','count='..tostring(n)..', locked='..tostring(locked)
    end
    if not mod:IsMarked(id) then return nil,'unmarked' end
    if protected(id) then return nil,'protected' end
    local trade=addon:GetSirusTradeStatus(bag,slot,link,fresh)
    if trade~='tradeable' then return nil,trade=='bound' and 'bound' or 'trade',tostring(trade) end
    local location,err=read(ItemLocation.CreateFromBagAndSlot,ItemLocation,bag,slot)
    if type(location)~='table' and type(location)~='userdata' then return nil,'location','CreateFromBagAndSlot: '..detail(location,err) end
    local valid,validErr=read(location.IsValid,location)
    if not itemTruth(valid,id) then return nil,'location','IsValid: '..detail(valid,validErr) end
    local a=ah()
    -- Sirus-compatible selling code resolves the item key before inspecting
    -- commodity metadata. This also allows us to confirm the exact item ID.
    local itemKey,keyErr
    if type(a.GetItemKeyFromItem)=='function' then
        itemKey,keyErr=read(a.GetItemKeyFromItem,location)
        if type(itemKey)=='table' and tonumber(itemKey.itemID)~=id then
            return nil,'location','GetItemKeyFromItem: ID '..tostring(itemKey.itemID)..' != '..id
        end
    end
    local allowed,allowErr=read(a.IsSellItemValid,location,false)
    -- Some implementations only accept the location argument. Try the native
    -- one-argument signature on an API failure, never override an explicit denial.
    if allowed==nil then allowed,allowErr=read(a.IsSellItemValid,location) end
    if not itemTruth(allowed,id) then return nil,'sell','IsSellItemValid: '..detail(allowed,allowErr) end
    local rawKind,kindErr=read(a.GetItemCommodityStatus,location)
    local numeric=(type(rawKind)=='number' or type(rawKind)=='string') and tonumber(rawKind) or nil
    local kind
    local enum=Enum and Enum.ItemCommodityStatus
    if type(enum)=='table' and type(enum.Item)=='number' and type(enum.Commodity)=='number' and numeric~=nil then
        if numeric==enum.Item then kind=1
        elseif numeric==enum.Commodity then kind=2 end
    elseif numeric==1 or numeric==2 then kind=numeric end
    -- When a known item's commodity enum is missing or not initialized,
    -- consult the client's own exact item-key metadata, not guesses about class.
    if not kind and type(itemKey)=='table' and tonumber(itemKey.itemID)==id and type(a.GetItemKeyInfo)=='function' then
        local info=read(a.GetItemKeyInfo,itemKey)
        if type(info)=='table' and (not info.itemID or tonumber(info.itemID)==id) then
            if info.isCommodity==true then kind=2
            elseif info.isCommodity==false then kind=1 end
        end
    end
    if not kind then return nil,'kind','GetItemCommodityStatus: '..detail(rawKind,kindErr)..'; itemKey: '..detail(itemKey,keyErr) end
    local rawLimit,limitErr=read(a.GetAvailablePostCount,location)
    local limit=(type(rawLimit)=='number' or type(rawLimit)=='string') and tonumber(rawLimit) or nil
    if not limit or limit~=limit or limit==math.huge or limit<1 then return nil,'limit','GetAvailablePostCount: '..detail(rawLimit,limitErr) end
    -- Validate the physical stack and the server's available quantity.
    -- Do not invent a quantity or bypass the client's sell checks.
    return {bag=bag,slot=slot,id=id,link=link,count=count,limit=kind==1 and 1 or math.floor(math.min(limit,count)),kind=kind,location=location}
end
local function countID(id)
    local n=0
    for bag=0,4 do for slot=1,GetContainerNumSlots(bag) or 0 do
        if GetContainerItemID(bag,slot)==id then n=n+(select(2,GetContainerItemInfo(bag,slot)) or 0) end
    end end
    return n
end
local reasons={
    api=T('auction unavailable','аукцион недоступен'),
    slot=T('slot locked/changed','ячейка занята или изменилась'),
    unmarked=T('not marked','метка снята'),
    protected=T('protected','предмет защищён'),
    bound=T('bound/quest','персональный или квестовый'),
    trade=T('binding unknown','не удалось проверить привязку'),
    location=T('item location invalid','клиент не распознал ячейку'),
    sell=T('client disallows posting','клиент не разрешил выставление'),
    kind=T('auction item type unknown','не определён тип лота'),
    limit=T('available quantity unknown/zero','нет доступного количества'),
}
local reasonOrder={'api','slot','unmarked','protected','bound','trade','location','sell','kind','limit'}
local function countQueue(choose)
    local first,stacks,units,excluded,eligible=nil,0,0,0,0
    local diagnostics={}
    for bag=0,4 do for slot=1,GetContainerNumSlots(bag) or 0 do
        local id=GetContainerItemID(bag,slot)
        if mod:IsMarked(id) then
            stacks=stacks+1
            units=units+(tonumber((select(2,GetContainerItemInfo(bag,slot)))) or 0)
            if blocked[id] or skipped[bag..':'..slot..':'..id] then excluded=excluded+1
            elseif choose then
                local item,reason,raw=inspect(bag,slot)
                if item then eligible=eligible+1;if not first then first=item end
                elseif reason then
                    local r=diagnostics[reason]
                    if not r then
                        r={count=0,bag=bag,slot=slot,link=GetContainerItemLink(bag,slot) or tostring(id),raw=raw}
                        diagnostics[reason]=r
                    end
                    r.count=r.count+1
                end
            end
        end
    end end
    return first,stacks,units,excluded,choose and eligible or nil,diagnostics
end
local function queueCount(stacks,units,excluded,eligible,diagnostics)
    if not panel or not panel.count then return end
    if eligible~=nil then lastEligible=eligible;lastDiagnostics=diagnostics or {} end
    panel.count:SetText(T('Marked: ','Отмечено: ')..stacks..T(' stacks / ',' стоп. / ')..units..T(' items',' шт.')..
        T('; Ready: ','; Доступно: ')..tostring(lastEligible or 0)..T('; Skipped: ','; Пропуск: ')..excluded)
    countDirty=false
end
local function summary()
    local parts={}
    for _,code in ipairs(reasonOrder) do
        local r=lastDiagnostics[code]
        if r then parts[#parts+1]=r.count..' - '..reasons[code] end
    end
    return table.concat(parts,'; ')
end
local function report()
    local found=false
    for _,code in ipairs(reasonOrder) do
        local r=lastDiagnostics[code]
        if r then
            found=true
            say(r.count..' - '..reasons[code]..'; '..r.link..' ('..r.bag..':'..r.slot..')'..(r.raw and ': '..r.raw or ''))
        end
    end
    if not found then say(T('No diagnostic errors. Check marked and skipped items.','Ошибок проверки нет. Проверьте метки и пропущенные предметы.')) end
end
local function key(item) return item.bag..':'..item.slot..':'..item.id end
local function same(a,b)
    return a and b and a.bag==b.bag and a.slot==b.slot and a.link==b.link and a.count==b.count and a.kind==b.kind
end
local function positive(v)
    return type(v)=='number' and v==v and v>0 and v<math.huge and v==math.floor(v)
end
local function priceInCopper(text)
    -- Exact silver precision, client silently rejects copper prices.
    text=(text or ''):gsub(',','.')
    if not text:match('^%d+%.?%d?%d?$') then return end
    local n=tonumber(text)
    if n and n>0 and n<=100000000 then return math.floor(n*100+.5)*100 end
end
local function deposit(item,qty)
    local a=ah()
    local d
    if item.kind==2 then d=call(a.CalculateCommodityDeposit,item.id,duration,qty)
    else d=call(a.CalculateItemDeposit,item.location,duration,qty) end
    if type(d)~='number' or d<0 or d~=d or d==math.huge then return end
    return math.max(100,math.ceil(d/100)*100)
end
local function postingPrice(item,price,qty)
    return item.kind==2 and price*qty or price
end
local function evaluate(fresh)
    if not selected or not panel or not panel:IsShown() or not apiReady() or pending or proposal or GetCursorInfo() or addon.globalLock
        or (addon.IsSirusAuctionScanning and addon:IsSirusAuctionScanning()) then return nil,T('Auction unavailable or busy.','Аукцион недоступен или занят.') end
    local item,reason=inspect(selected.bag,selected.slot,fresh)
    if not item and reason then return nil,reasons[reason] or reason end
    if item and blocked[item.id] then return nil,T("Verify auction before retrying.","Проверьте свои лоты перед повтором.") end
    if not same(selected,item) then return nil,T('Item changed. Select it again.','Предмет изменился. Выберите его заново.') end
    local qty=tonumber(panel.qty:GetText())
    local price=priceInCopper(panel.price:GetText())
    if not positive(qty) or qty>item.limit or not positive(price) then return nil,T('Enter valid quantity and price (gold, e.g. 12.50).','Введите количество и цену в золотых, например 12,50.') end
    local total=postingPrice(item,price,qty)
    local maxPrice=call(ah().GetMaxBidPrice)
    if type(maxPrice)~='number' or total>maxPrice then return nil,T('Price exceeds limit or unavailable.','Цена превышает лимит или лимит неизвестен.') end
    local d=deposit(item,qty)
    if not d or GetMoney()<d then return nil,T('Insufficient money or deposit unavailable.','Не хватает денег или не удалось узнать залог.') end
    if not truth(call(ah().IsThrottledMessageSystemReady)) then return nil,T('Wait for auction response.','Дождитесь ответа аукциона.') end
    return {item=item,qty=qty,price=price,total=total,deposit=d,duration=duration}
end
local function update()
    if not panel or not panel.post or not panel:IsShown() then return end
    panel.post:Disable()
    local editable=selected~=nil and not pending and not proposal
    panel.qty:EnableMouse(editable)
    panel.price:EnableMouse(editable)
    if not editable then panel.qty:ClearFocus();panel.price:ClearFocus() end
    if selected then panel.priceButton:SetText(T('Saved price','Цена из базы'))
    else panel.priceButton:SetText(T('Why unavailable?','Почему недоступно?')) end
    if pending then panel.status:SetText(T('Waiting for confirmation. No automatic retry.','Ожидание ответа. Автоповторов нет.')); return end
    if proposal then return end
    if not selected then panel.status:SetText(''); return end
    local p,err=evaluate()
    if not p then panel.status:SetText(err or ''); return end
    panel.status:SetText(T('Total: ','Всего: ')..money(p.total)..T('  Deposit: ','  Залог: ')..money(p.deposit))
    panel.post:Enable()
end
local function selectNext()
    if pending or proposal then return end
    local stacks,units,excluded,eligible,diagnostics
    selected,stacks,units,excluded,eligible,diagnostics=countQueue(true)
    queueCount(stacks,units,excluded,eligible,diagnostics)
    if not selected then
        panel.item:SetText(stacks>0 and T('No eligible lots.','Нет доступных лотов.') or T('No marked items.','Нет отмеченных предметов.'))
        panel.qty:SetText(''); panel.price:SetText(''); panel.priceLabel:SetText(T('Price (gold)','Цена (золото)'))
        local explanation=summary()
        if explanation~='' then panel.info:SetText(explanation..'\n'..T('See why below; refresh to retry.','Нажмите «Почему недоступно?» для подробностей.'))
        elseif excluded>0 then panel.info:SetText(T('Refresh to return skipped; verify rejected lots.','Проверьте пропуски и используйте «Проверить снова».'))
        else panel.info:SetText(T('Mark items in bags with the AH button.','Пометьте вещи кнопкой «А» в сумках.')) end
        panel.refresh:SetText(T('Check again','Проверить снова'))
        update(); return
    end
    panel.refresh:SetText(T('Return skipped','Вернуть пропущенные'))
    panel.item:SetText(selected.link..'  x'..selected.count)
    panel.qty:SetText(tostring(selected.kind==1 and 1 or selected.limit))
    panel.priceLabel:SetText(selected.kind==2 and T('Each (gold)','За штуку (зол.)') or T('Lot (gold)','За лот (зол.)'))
    local ref,stamp,source,quote=addon:GetSirusAuctionPrice(selected.link)
    if ref and ref>0 then
        local amount=math.max(100,math.ceil(ref/100)*100)
        panel.price:SetText(string.format('%.2f',amount/10000))
        panel.info:SetText(T('Saved estimate: ','Цена из базы: ')..money(ref)..' ('..(source or '?')..', '..(stamp and date('%d.%m %H:%M',stamp) or T('age unknown','возраст неизвестен'))..')'
            ..(quote and quote.partial and T(' / Search results',' / Из поиска') or ''))
    else
        panel.price:SetText('')
        panel.info:SetText(T('No saved price. Enter price manually.','Нет цены в базе. Введите цену вручную.'))
    end
    update()
end
local POPUP='ADIBAGS_SIRUS_AUCTION_POST'
local function postConfirmed()
    local old=proposal; proposal=nil
    local p=evaluate(true)
    if not old or not p or not same(old.item,p.item) or p.price~=old.price or p.qty~=old.qty or p.deposit~=old.deposit or p.duration~=old.duration then
        say(T('Posting cancelled: item or price changed.','Выставление отменено: предмет, цена или залог изменились.')); update(); return
    end
    local item=p.item
    pending={id=item.id,before=countID(item.id),qty=p.qty,deadline=GetTime()+12,item=item}
    local a=ah()
    local ok,result
    if item.kind==2 then ok,result=pcall(a.PostCommodity,item.location,p.duration,p.qty,p.price)
    else ok,result=pcall(a.PostItem,item.location,p.duration,p.qty,nil,p.price) end
    if not ok then
        pending=nil
        say(T('Posting failed. Verify the auction before retrying.','Запрос отклонён. Проверьте аукцион перед повтором.'))
        blocked[item.id]=true
        if panel then panel:Hide() end
    end
    update()
end
local function request()
    local p,err=evaluate(true)
    if not p then say(err); return end
    proposal=p
    local text=p.item.link..' ×'..p.qty..'\n'..T('Total price: ','Цена лота: ')..money(p.total)..'\n'..T('Deposit: ','Залог: ')..money(p.deposit)..'\n'..T('Duration: ','Срок: ')..({12,24,48})[p.duration]..T(' h',' ч')
    if not StaticPopup_Show(POPUP,text) then proposal=nil end
    update()
end
local function createPanel()
    if panel then return end
    panel=CreateFrame('Frame',nil,UIParent)
    panel:SetSize(390,285); panel:SetPoint('CENTER'); panel:SetFrameStrata('DIALOG'); panel:EnableMouse(true)
    panel:SetBackdrop({bgFile=[[Interface\Tooltips\UI-Tooltip-Background]],edgeFile=[[Interface\Tooltips\UI-Tooltip-Border]],edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    panel:SetBackdropColor(.08,.09,.12,.98)
    panel:SetMovable(true); panel:RegisterForDrag('LeftButton')
    panel:SetScript('OnDragStart',function(f) f:StartMoving() end); panel:SetScript('OnDragStop',function(f) f:StopMovingOrSizing() end)
    local function label(text,x,y,w)
        local f=panel:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
        f:SetPoint('TOPLEFT',x,y); f:SetWidth(w or 140); f:SetJustifyH('LEFT'); f:SetText(text); return f
    end
    local function button(text,x,y,w,fn)
        local b=CreateFrame('Button',nil,panel,'UIPanelButtonTemplate')
        b:SetSize(w,24); b:SetPoint('TOPLEFT',x,y); b:SetText(text); b:SetScript('OnClick',fn); return b
    end
    local function edit(x,y,w,solid)
        local e
        if solid then e=CreateFrame('EditBox',nil,panel) else e=CreateFrame('EditBox',nil,panel,'InputBoxTemplate') end
        if solid then
            -- Old InputBoxTemplate can lose its middle slice in Sirus.
            -- Draw the entire field as two opaque rectangles, not a sliced texture.
            local border=e:CreateTexture(nil,'BACKGROUND')
            border:SetAllPoints(e);border:SetTexture(.55,.60,.66,1)
            local fill=e:CreateTexture(nil,'BORDER')
            fill:SetPoint('TOPLEFT',e,'TOPLEFT',2,-2)
            fill:SetPoint('BOTTOMRIGHT',e,'BOTTOMRIGHT',-2,2)
            fill:SetTexture(.045,.05,.065,1)
            e:SetFontObject('GameFontHighlight')
            e:SetTextInsets(7,7,0,0)
            e:SetJustifyH('LEFT')
            e:SetMaxLetters(15)
        end
        e:SetSize(w,23); e:SetPoint('TOPLEFT',x,y); e:SetAutoFocus(false)
        e:SetScript('OnEditFocusGained',function(self) if not selected or pending or proposal then self:ClearFocus() end end)
        e:SetScript('OnTextChanged',update); e:SetScript('OnEnterPressed',function(self) self:ClearFocus() end)
        e:SetScript('OnEscapePressed',function(self) self:ClearFocus() end); return e
    end
    label(T('Auction queue','Очередь на аукцион'),12,-13,320)
    panel.count=label('',12,-35,365)
    panel.item=label('',12,-57,365)
    panel.info=label('',12,-85,365)
    label(T('Quantity','Количество'),15,-135,95)
    panel.priceLabel=label('',125,-135,125)
    panel.qty=edit(18,-153,85)
    panel.price=edit(126,-153,125,true)
    local dur=button(({12,24,48})[duration]..' '..T('h','ч'),268,-152,100,function(b)
        duration=duration%3+1; b:SetText(({12,24,48})[duration]..' '..T('h','ч')); update()
    end)
    panel.status=label('',12,-189,365)
    panel.refresh=button(T('Return skipped','Вернуть пропущенные'),12,-218,180,function()
        if pending or proposal then return end
        wipe(skipped); selectNext()
    end)
    panel.priceButton=button(T('Saved price','Цена из базы'),198,-218,181,function()
        if pending or proposal then return end
        if not selected then report();return end
        local ref=addon:GetSirusAuctionPrice(selected.link)
        if ref and ref>0 then panel.price:SetText(string.format('%.2f',math.max(100,math.ceil(ref/100)*100)/10000)) end
        update()
    end)
    panel.post=button(T('Post lot','Выставить лот'),12,-249,156,request)
    panel.skip=button(T('Skip','Пропустить'),174,-249,100,function() if not pending and not proposal and selected then skipped[key(selected)]=true; selectNext() end end)
    button(T('Close','Закрыть'),279,-249,100,function() if proposal then proposal=nil; StaticPopup_Hide(POPUP) end; panel:Hide() end)
    panel:Hide()
    StaticPopupDialogs[POPUP]={text='%s',button1=YES,button2=NO,timeout=0,whileDead=false,hideOnEscape=true,OnAccept=postConfirmed,OnCancel=function() proposal=nil; update() end}
end
function addon:IsSirusAuctionPosting()
    return pending~=nil or proposal~=nil or (addon.IsSirusNativePostPending and addon:IsSirusNativePostPending()) or false
end
-- Native mode uses the same eligibility checks as the legacy queue, but
-- does not send a post request. The stock sell UI handles that itself.
function mod:NextNativeItem(currentBag,currentSlot)
    if not self:IsEnabled() or not open() or type(ah())~='table' or not ItemLocation or pending or proposal or GetCursorInfo() or addon.globalLock
        or (addon.IsSirusAuctionScanning and addon:IsSirusAuctionScanning()) then return nil end
    local first
    for bag=0,4 do for slot=1,GetContainerNumSlots(bag) or 0 do
        local id=GetContainerItemID(bag,slot)
        if self:IsMarked(id) and not blocked[id] and not skipped[bag..':'..slot..':'..id]
            and not (bag==currentBag and slot==currentSlot) then
            local item=inspect(bag,slot,true,true)
            if item then
                first=first or item
                if not currentBag then return first end
                if bag>currentBag or (bag==currentBag and slot>currentSlot) then return item end
            end
        end
    end end
    return first
end
function mod:CloseLegacyPanel()
    if pending or proposal then return false end
    if panel then panel:Hide() end
    selected=nil
    return true
end
function mod:UseNativeSell() return not self.db.profile or self.db.profile.nativeSell~=false end
function mod:OpenQueue()
    if self:IsEnabled() and self:UseNativeSell() and addon.OpenSirusAuctionNativeQueue and addon:OpenSirusAuctionNativeQueue(self) then return end
    self:OpenLegacyQueue()
end
function mod:OpenLegacyQueue()
    if not self:IsEnabled() then say(T('Auction queue disabled.','Модуль очереди аукциона отключён.')); return end
    local ready,missing=apiReady()
    if not ready then
        if missing then say(T('Posting API unavailable: ','Недоступна функция выставления: ')..missing)
        else say(T('Open the auction house out of combat.','Откройте аукцион вне боя.')) end
        return
    end
    if addon.IsSirusAuctionScanning and addon:IsSirusAuctionScanning() then say(T('Wait for the scan to finish.','Дождитесь завершения сканирования.')); return end
    if addon:IsSirusAuctionPosting() then say(T('Posting in progress.','Дождитесь подтверждения лота.'));return end
    if addon.HasSirusNativeSellItem and addon:HasSirusNativeSellItem() then say(T('Clear the native sell slot first.','Сначала освободите штатный слот продажи.'));return end
    if not self.timer then self:AuctionOpen() end
    createPanel(); panel:Show(); selectNext()
end
function mod:QueueChanged() countDirty=true end
function mod:Tick()
    if addon.TickSirusAuctionNative then addon:TickSirusAuctionNative() end
    if countDirty and panel and panel:IsShown() then
        if not selected and not pending and not proposal then selectNext()
        else
            local _,stacks,units,excluded,eligible,diagnostics=countQueue(true)
            queueCount(stacks,units,excluded,eligible,diagnostics)
        end
    end
    if pending then
        local total=countID(pending.id)
        if total<=pending.before-pending.qty then
            pending=nil
            say(T('Item left bags; check your listings.','Предмет покинул сумки. Проверьте свои лоты.'))
            if panel and panel:IsShown() then selectNext() end
        elseif GetTime()>=pending.deadline then
            local item=pending.item; pending=nil; blocked[item.id]=true
            say(T('No posting confirmation. Verify listings before retrying.','Нет подтверждения выставления. Проверьте лоты перед повтором.'))
            if panel and panel:IsShown() then panel:Hide() end
        end
    end
    update()
    if not pending and not open() and self.timer then self:CancelTimer(self.timer,true); self.timer=nil end
end
function mod:AuctionOpen()
    if not self:IsEnabled() then return end
    if not pending and not self.timer then wipe(skipped); wipe(blocked) end
    if not self.timer then self.timer=self:ScheduleRepeatingTimer('Tick',.35) end
    if self:UseNativeSell() and addon.StartSirusAuctionNative then addon:StartSirusAuctionNative() end
end
function mod:AuctionClosed()
    if addon.CloseSirusAuctionNative then addon:CloseSirusAuctionNative() end
    if panel then panel:Hide() end
    selected=nil;lastDiagnostics={};lastEligible=nil
    if proposal then proposal=nil; StaticPopup_Hide(POPUP) end
    -- Keep a pending request until the response/timeout, even if auction closes.
    if not pending and self.timer then self:CancelTimer(self.timer,true); self.timer=nil end
end
function mod:OnEnable()
    if pending and GetTime()>=pending.deadline then blocked[pending.id]=true; pending=nil end
    -- The scanner routes Sirus custom auction events to this module. Native
    -- AceEvent registration does not receive all client custom events.
    self:RegisterEvent('PLAYER_REGEN_DISABLED','AuctionClosed')
    self:RegisterEvent("PLAYER_REGEN_ENABLED",function() if open() then mod:AuctionOpen() end end)
    self:RegisterMessage('AdiBags_UpdateButton','UpdateLabel')
    self:RegisterMessage('AdiBags_BagUpdated','QueueChanged')
    addon:HookBagFrameCreation(self,'OnBagFrameCreated')
    for b in pairs(headerButtons) do b:Show() end
    if open() then self:AuctionOpen() end
    self:SendMessage('AdiBags_FiltersChanged',true)
    self:SendMessage('AdiBags_UpdateAllButtons')
end
function mod:OnDisable()
    self:AuctionClosed()
    if self.timer then self:CancelTimer(self.timer,true); self.timer=nil end
    for b in pairs(headerButtons) do b:Hide() end
    for _,l in pairs(controls) do l:Hide() end
    self:SendMessage('AdiBags_FiltersChanged',true)
end
function mod:GetOptions()
    return {
        note={type='description',order=1,name=mod.uiDesc..' '..T('Drag an item to AH in the inventory. Marks apply to every copy of the item ID.','Перетащите вещь на «А» в сумках. Отметка действует на все экземпляры ID. Клавишу можно назначить в игровых настройках управления.')},
        native={type='toggle',order=5,name=T('Use native sell form','Использовать штатную продажу'),get=function() return mod:UseNativeSell() end,set=function(_,v)
            mod.db.profile=mod.db.profile or {}
            mod.db.profile.nativeSell=v
            if v and open() and mod:IsEnabled() and addon.StartSirusAuctionNative then addon:StartSirusAuctionNative()
            elseif addon.CloseSirusAuctionNative then addon:CloseSirusAuctionNative() end
        end},
        open={type='execute',order=10,name=T('Load next marked item','Загрузить отмеченный предмет'),func=function() mod:OpenQueue() end},
        legacy={type='execute',order=11,name=T('Open legacy queue','Открыть старую очередь'),func=function() mod:OpenLegacyQueue() end},
        remove={type='select',order=20,name=T('Remove mark','Снять отметку'),values=function() local t={} for id in pairs(mod.db.char.marks) do t[id]=GetItemInfo(id) or tostring(id) end return t end,get=function() return nil end,set=function(_,id) mod:Toggle(id) end}
    }
end
