-- Independent, read-only market cache for the Sirus C_AuctionHouse API.
-- Only explicit user requests send browse queries. Passive mode never sends requests.
local addonName, addon = ...
local mod = addon:NewModule('SirusAuctionScan', 'AceEvent-3.0')
local ru = GetLocale() == 'ruRU'
local function T(en, russian) return ru and russian or en end
mod.uiName = T('Sirus: auction prices','Sirus: цены аукциона')
mod.uiDesc = T('Independent auction price cache and manual scan.','Собственная база цен, сканирование аукциона и обновление при обычном поиске.')
mod.cannotDisable = true
local driver, panel, scan, passive, ignoreTail
local updatePanel
local registered, registrationReady = {}, false
local priceCounts=setmetatable({},{__mode='k'})
local lastRequest = -1000
local statusText, statusPercent = '', nil
local function cfg() return addon.db.profile.sirusLayout end
local function auctionatorActive()
    local v = IsAddOnLoaded and IsAddOnLoaded('Auctionator')
    return v and v ~= 0 or false
end
local function ah() return type(C_AuctionHouse)=='table' and C_AuctionHouse or nil end
local function supports()
    local a=ah()
    return a and type(a.SendBrowseQuery)=='function' and type(a.GetBrowseResults)=='function'
        and type(a.HasFullBrowseResults)=='function' and type(a.RequestMoreBrowseResults)=='function'
        and type(a.IsThrottledMessageSystemReady)=='function'
end
local function safe(fn,...)
    if type(fn)~='function' then return false end
    return pcall(fn,...)
end
local function queueModule()
    local q=addon.GetModule and addon:GetModule('SirusAuctionQueue',true)
    return q and q:IsEnabled() and q or nil
end
local function queueEvent(method)
    local q=queueModule()
    if q and q[method] then q[method](q) end
end
local function onAuction()
    local parent = AuctionHouseFrame
    return parent and parent.IsVisible and parent:IsVisible() or false
end
local function number(v)
    return type(v)=='number' and v==v and v<math.huge and v>=0 and v or nil
end
local function realm()
    local name=GetRealmName and GetRealmName()
    if not name or name=='' then return nil end
    -- Sirus proxy names point to the same realm; never mix different realms.
    return (name:gsub('^Proxy%a* ',''))
end
local function db(create)
    local name=realm()
    if not name or not mod.db then return end
    local realms=mod.db.global and mod.db.global.realms
    if type(realms)~='table' then return end
    local d=realms[name]
    if d and (type(d)~='table' or type(d.items)~='table') then return end
    if not d and create then d={items={}}; realms[name]=d end
    return d
end
local function gear(link)
    local name,_,_,level,_,class,_,_,slot=GetItemInfo(link)
    if not name or not class then return nil,nil,false end
    local isGear = (ITEM_CLASS_2 and class==ITEM_CLASS_2) or (ITEM_CLASS_4 and class==ITEM_CLASS_4)
        or (slot and slot~='' and slot~='INVTYPE_BAG' and slot~='INVTYPE_QUIVER' and slot~='INVTYPE_AMMO')
    return isGear, tonumber(level),true
end
function addon:HasSirusLocalPrices()
    local d=db(false)
    return d and d.items and next(d.items)~=nil or false
end
function addon:HasSirusAuctionScanner()
    return not not supports() and registrationReady
end
function addon:GetSirusLocalScanTime()
    local d=db(false); return d and d.lastFull
end
function addon:GetSirusLocalUpdateTime()
    local d=db(false); return d and d.lastUpdate
end
function addon:GetSirusLocalPrice(link)
    if type(link)~='string' then return end
    local id=tonumber(link:match('item:(%d+)'))
    local d=db(false)
    if not id or not d or not d.items then return end
    local isGear,level,known=gear(link)
    if not known then return end
    local item=d.items[id]
    local record
    if type(item)=='table' then
        if isGear and level and level>0 then
            -- A different item level may be much more valuable. Prefer exact match.
            record=type(item.levels)=='table' and item.levels[level]
            if not record and not item.levels then record=item.base end
        elseif isGear then
            -- Do not invent an exact price while equipment metadata is unavailable.
            if not item.levels then record=item.base end
        else record=item.base end
    end
    if type(record)=='table' and number(record.p) and record.p>=1 then
        local stamp=number(record.t) and record.t>0 and record.t<=time() and record.t or nil
        return record.p,stamp,{partial=record.partial,quantity=record.q}
    end
end
local function countItems(items)
    local n=0; for _ in pairs(items or {}) do n=n+1 end; return n
end
local function cachedCount(d)
    if priceCounts[d]==nil then priceCounts[d]=countItems(d.items) end
    return priceCounts[d]
end
function addon:GetSirusLocalPriceCount()
    local d=db(false)
    return d and cachedCount(d) or 0
end
local function message(s)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage('|cffd8ae60AdiBags:|r '..s) end
end
local function notify()
    mod:SendMessage('AdiBags_AuctionPricesChanged')
end
local function ready()
    local a=ah()
    local ok,v=safe(a and a.IsThrottledMessageSystemReady)
    return ok and (v==true or v==1)
end
local function full()
    local a=ah()
    local ok,v=safe(a and a.HasFullBrowseResults)
    return ok and (v==true or v==1),ok
end
local function collect(results, target, stamp, partial)
    if type(results)~='table' then return nil end
    local touched, added={},0
    for _,r in ipairs(results) do
        local key=type(r)=='table' and r.itemKey
        local id=type(key)=='table' and number(key.itemID)
        local level=type(key)=='table' and number(key.itemLevel)
        local price=type(r)=='table' and number(r.minPrice)
        local qty=type(r)=='table' and number(r.totalQuantity)
        if id and id>0 and id==math.floor(id) and price and price>=1 and qty and qty>0 then
            price=math.floor(price)
            local item=target[id]
            if not item then item={}; target[id]=item; added=added+1 end
            touched[id]=item
            if not item.base or price<item.base.p then
                item.base={p=price,t=stamp,q=qty,partial=partial or nil}
            end
            if level and level>0 and level==math.floor(level) then
                item.levels=item.levels or {}
                local prev=item.levels[level]
                if not prev or price<prev.p then item.levels[level]={p=price,t=stamp,q=qty,partial=partial or nil} end
            end
        end
    end
    return touched,added
end
local function mergePassive(items, stamp)
    if not next(items) then return end
    local d=db(true); if not d then return end
    local n=cachedCount(d)
    for id,item in pairs(items) do
        local old=d.items[id]
        if type(old)~='table' then d.items[id]=item;if old==nil then n=n+1 end
        else
            old.base=item.base
            if item.levels then
                if type(old.levels)~='table' then old.levels={} end
                for level,entry in pairs(item.levels) do old.levels[level]=entry end
            end
        end
    end
    priceCounts[d]=n
    d.lastUpdate=stamp
    if not auctionatorActive() and updatePanel then updatePanel() end
    notify()
end
local function duration(seconds)
    local n=math.max(0,math.floor(seconds or 0))
    return string.format('%d:%02d',math.floor(n/60),n%60)
end
-- Sirus does not report the total in the browse results used by this scanner.
-- Use the previous full scan's unique item count. A legacy DB with a full-scan
-- timestamp is a weaker fallback; explicitly label it as cache size.
function addon:GetSirusAuctionScanProgress()
    if not scan then return end
    local elapsed=math.max(0,GetTime()-scan.started)
    local estimate, remaining
    if scan.baseline and scan.count>0 and scan.count<scan.baseline then
        estimate=math.min(.99,scan.count/scan.baseline)
        if elapsed>=5 and scan.pages>=2 then
            remaining=math.ceil((elapsed/scan.count)*(scan.baseline-scan.count))
        end
    end
    return {count=scan.count,pages=scan.pages,elapsed=elapsed,estimate=estimate,remaining=remaining,baseline=scan.baseline,basis=scan.basis}
end
updatePanel=function()
    if not panel then return end
    local text,percent=statusText,statusPercent
    if scan then
        local p=addon:GetSirusAuctionScanProgress()
        text=T('Read: ','Считано: ')..p.count..T(' items',' предм.')..' / '..p.pages..T(' batches',' порц.')..' / '..duration(p.elapsed)
        if p.estimate then
            percent=p.estimate
            text=text..'\n'..T('Approx. ','Примерно ')..math.floor(percent*100)..'%'..(p.basis=='cache' and T(' of saved cache',' от размера базы') or T(' of previous scan',' от прошлого скана'))
            if p.remaining then text=text..T('; approx. ','; осталось около ')..duration(p.remaining) end
        elseif not p.baseline then
            text=text..'\n'..T('First scan: total and time left unknown','Первый скан: сколько осталось, неизвестно')
            percent=nil
        elseif p.count>=p.baseline then
            text=text..'\n'..T('Estimate reached. Still reading...','Достигнут ориентир. Сканирование продолжается...')
            percent=nil
        else
            text=text..'\n'..T('Waiting for first batch...','Ожидаем первую порцию...')
            percent=nil
        end
        panel.button:SetText(T('Cancel scan','Отменить скан'))
        panel.button:Enable()
    elseif auctionatorActive() then
        panel.button:SetText(T('Scan prices','Сканировать цены'))
        panel.button:Disable()
        text=T('Auctionator active; use its scan.','Auctionator включён: сканируйте через него.')
        percent=nil
    else
        panel.button:SetText(T('Scan prices','Сканировать цены'))
        if supports() and registrationReady and not InCombatLockdown() then panel.button:Enable() else panel.button:Disable() end
        if text=='' then text=addon:GetSirusLocalPriceCount()..T(' saved items',' предметов в базе') end
        if not supports() or not registrationReady then
            text=T('Auction scan API unavailable','API сканирования недоступно')
            percent=nil
        end
    end
    panel.status:SetText(text)
    if percent then panel.progress:SetValue(percent);panel.progress:Show()
    else panel.progress:Hide() end
    -- The button is visible even if posting support is missing. Clicking gives
    -- a diagnostic instead of silently hiding the feature.
    if scan or InCombatLockdown() then panel.queue:Disable() else panel.queue:Enable() end
end
local function stop(reason, silent)
    if not scan then return end
    scan=nil
    ignoreTail=true
    passive=nil
    if driver then driver:SetScript('OnUpdate',nil) end
    statusPercent=nil
    statusText=reason or T('Scan cancelled. Old prices kept.','Сканирование отменено. Старые цены сохранены.')
    updatePanel()
    if not silent then message(statusText) end
end
local function finish()
    if not scan then return end
    local d=db(true)
    local n=countItems(scan.items)
    if not d or n==0 then
        stop(T('No valid prices received; old database kept.','Нет подходящих цен; старая база сохранена.')); return
    end
    -- Commit once, only after all server results have arrived.
    local stamp=time()
    local mergedCount=n
    for id,old in pairs(d.items or {}) do
        local current=scan.items[id]
        if not current then scan.items[id]=old;mergedCount=mergedCount+1
        elseif type(old)=='table' and type(old.levels)=='table' then
            current.levels=current.levels or {}
            for level, record in pairs(old.levels) do
                if not current.levels[level] then current.levels[level]=record end
            end
        end
    end
    d.items=scan.items
    priceCounts[d]=mergedCount
    d.lastFull=stamp
    d.lastFullCount=n
    local elapsed=GetTime()-scan.started
    d.lastFullDuration=math.max(0,elapsed)
    d.lastUpdate=stamp
    scan=nil; passive=nil; ignoreTail=true
    if driver then driver:SetScript('OnUpdate',nil) end
    statusPercent=1
    statusText=T('Scan complete: ','Сканирование завершено: ')..n..T(' items.',' предм.')..' / '..duration(elapsed)
    updatePanel()
    notify()
    message(statusText)
end
local function tick()
    if not scan then return end
    if not onAuction() or InCombatLockdown() or auctionatorActive() then
        stop(T('Scan interrupted; old prices kept.','Сканирование прервано. Старые цены сохранены.')); return
    end
    local now=GetTime()
    if not scan.lastPanelUpdate or now-scan.lastPanelUpdate>=.5 then
        scan.lastPanelUpdate=now;updatePanel()
    end
    if now>scan.deadline or now-scan.started>300 then
        stop(T('Auction response timed out; old prices kept.','Истекло время ожидания аукциона. Старые цены сохранены.')); return
    end
    if scan.phase=='more' and now>=scan.nextAt and ready() then
        scan.phase='waiting'
        scan.deadline=now+30
        local a=ah()
        local ok,response=safe(a and a.RequestMoreBrowseResults)
        if not ok or response==false or response==0 then stop(T('Could not request next page; old prices kept.','Не удалось получить следующую порцию. Старые цены сохранены.')) end
    end
end
function addon:IsSirusAuctionScanning() return scan~=nil end
function addon:StartSirusAuctionScan()
    if scan then stop(); return false end
    if addon.IsSirusAuctionPosting and addon:IsSirusAuctionPosting() then message(T("Auction posting in progress.","Дождитесь завершения выставления лота.")); return false end
    if addon.HasSirusNativeSellItem and addon:HasSirusNativeSellItem() then message(T('Clear the native sell slot before scanning.','Уберите предмет из окна продажи перед сканированием.')); return false end
    if auctionatorActive() then message(T('Auctionator active. Run its scan or disable it.','Auctionator включён. Запустите его сканирование либо отключите его.')); return false end
    if not onAuction() then message(T('Open the auction house first.','Сначала откройте аукцион у аукциониста.')); return false end
    if not supports() or not registrationReady then message(T('Auction API unavailable.','API аукциона недоступно.')); return false end
    if InCombatLockdown() or not ready() then message(T('Auction is busy. Try again shortly.','Аукцион занят. Попробуйте чуть позже.')); return false end
    local now=GetTime()
    if now-lastRequest<5 then message(T('Wait before restarting the scan.','Подождите несколько секунд перед повторным сканированием.')); return false end
    local d=db(true)
    if not d then return false end
    local previous=number(d.lastFullCount)
    local basis='full'
    if not previous or previous<=0 then
        previous=nil
        if number(d.lastFull) and d.lastFull>0 then
            local count=cachedCount(d)
            if count>0 then previous=count;basis='cache' end
        end
    end
    lastRequest=now
    scan={items={},phase='initial',started=now,deadline=now+30,pages=0,count=0,stamp=time(),baseline=previous,basis=basis}
    passive=nil; ignoreTail=false
    statusText='';statusPercent=nil
    updatePanel()
    driver:SetScript('OnUpdate',tick)
    -- The Sirus build requires the default quality/availability filters on an empty query.
    local ok,response=safe(ah().SendBrowseQuery,{searchString='',sorts={},filters={5,6,7,9,8,4},itemClassFilters={}})
    if not ok or response==false or response==0 then stop(T('Could not start scan; old prices kept.','Не удалось запустить сканирование. Старые цены сохранены.')); return false end
    return true
end
local function browse(event,...)
    if not onAuction() or not supports() then return end
    local isNew=event=='AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'
    local results
    if isNew then
        local ok,r=safe(ah().GetBrowseResults)
        if not ok then if scan then stop(T('Could not read auction results.','Не удалось прочитать результаты аукциона.')) end; return end
        results=r
    else
        results=...
        if type(results)~='table' then
            local ok,r=safe(ah().GetBrowseResults)
            if not ok then if scan then stop(T('Could not read auction results.','Не удалось прочитать результаты аукциона.')) end; return end
            results=r
        end
    end
    if scan then
        if (isNew and scan.phase~='initial') or (not isNew and scan.phase=='initial') then
            stop(T('Another search interrupted the scan. Old prices kept.','Другой поиск прервал сканирование. Старые цены сохранены.'))
            return
        end
        local touched,added=collect(results,scan.items,scan.stamp)
        if not touched then
            stop(T('Unexpected auction response; old prices kept.','Неожиданный ответ аукциона. Старые цены сохранены.')); return
        end
        scan.pages=scan.pages+1
        scan.count=scan.count+added
        local done,ok=full()
        if not ok then stop(T('Could not verify scan completion.','Не удалось проверить завершение сканирования.')); return end
        if done then finish()
        else
            scan.phase='more'
            scan.nextAt=GetTime()+.20
            scan.deadline=GetTime()+30
            updatePanel()
        end
        return
    end
    if not cfg().passiveAuctionPrices then return end
    if isNew then passive={}; ignoreTail=false; statusText='';statusPercent=nil end
    if ignoreTail then return end
    if not passive then passive={} end
    local stamp=time()
    local touched=collect(results,passive,stamp,true)
    if touched then
        mergePassive(touched,stamp)
        if full() then passive=nil end
    end
end
-- Record exact buyouts from the native buy/sell result lists too. The
-- client's ordinary interaction supplies the results; never send a query
-- from fishing, bag events or tooltip hooks.
local detailEvents={
    COMMODITY_SEARCH_RESULTS_UPDATED=true,COMMODITY_SEARCH_RESULTS_ADDED=true,
    ITEM_SEARCH_RESULTS_UPDATED=true,ITEM_SEARCH_RESULTS_ADDED=true,
}
local function detailResults(event,ref)
    if scan or not onAuction() or InCombatLockdown() or not cfg().passiveAuctionPrices then return end
    local a=ah()
    if not a then return end
    local commodity=event=='COMMODITY_SEARCH_RESULTS_UPDATED' or event=='COMMODITY_SEARCH_RESULTS_ADDED'
    local id,countFn,readFn
    if commodity then
        id=number(ref);countFn=a.GetNumCommoditySearchResults;readFn=a.GetCommoditySearchResultInfo
    elseif type(ref)=='table' then
        id=number(ref.itemID);countFn=a.GetNumItemSearchResults;readFn=a.GetItemSearchResultInfo
    end
    if not id or id<=0 or id~=math.floor(id) then return end
    local ok,n=safe(countFn,ref)
    if not ok or not number(n) or n~=math.floor(n) or n<1 or type(readFn)~='function' then return end
    local rows={}
    for i=1,n do
        local success,r=safe(readFn,ref,i)
        if success and type(r)=='table' then
            local key,price
            if commodity then key={itemID=id};price=r.unitPrice
            else key=r.itemKey;price=r.buyoutAmount end
            if type(key)=='table' and key.itemID==id then
                rows[#rows+1]={itemKey=key,minPrice=price,totalQuantity=r.quantity}
            end
        end
    end
    local stamp=time()
    local touched=collect(rows,{},stamp,true)
    if touched then mergePassive(touched,stamp) end
end
-- A single movable toolbar outside the tab strip, for both scan and posting.
local function positionPanel(reset)
    local saved=mod.db.profile and mod.db.profile.toolbarPosition
    if reset and saved then saved.x=nil;saved.y=nil end
    if not panel or not AuctionHouseFrame then return end
    local p=AuctionHouseFrame
    local ps,us,bs=p:GetEffectiveScale(),UIParent:GetEffectiveScale(),panel:GetEffectiveScale()
    local screenW,screenH=UIParent:GetWidth()*us,UIParent:GetHeight()*us
    panel:ClearAllPoints()
    if saved and number(saved.x) and number(saved.y) and saved.x<=1 and saved.y<=1 and screenW>0 and screenH>0 then
        panel:SetPoint('CENTER',UIParent,'CENTER',(saved.x-.5)*screenW/bs,(saved.y-.5)*screenH/bs)
        return
    end
    local l,r,b,t=p:GetLeft(),p:GetRight(),p:GetBottom(),p:GetTop()
    local w,h=panel:GetWidth()*bs,panel:GetHeight()*bs
    if l and r and b and t then
        if screenW-r*ps>=w+12*bs and t*ps>=h then
            panel:SetPoint('TOPLEFT',p,'TOPRIGHT',12,0)
        elseif l*ps>=w+12*bs and t*ps>=h then
            panel:SetPoint('TOPRIGHT',p,'TOPLEFT',-12,0)
        elseif screenH-t*ps>=h+12*bs then
            panel:SetPoint('BOTTOMLEFT',p,'TOPLEFT',0,12)
        elseif b*ps>=h+48*bs then
            -- Sirus tabs are below the main outer border.
            panel:SetPoint('TOPLEFT',p,'BOTTOMLEFT',0,-48)
        else
            -- No external side fits; keep the toolbar away from the tabs;
            -- the user can drag it, and the position is remembered.
            panel:SetPoint('TOPRIGHT',UIParent,'TOPRIGHT',-16,-55)
        end
    else
        panel:SetPoint('TOPRIGHT',UIParent,'TOPRIGHT',-16,-55)
    end
end
local function createPanel()
    if panel or not AuctionHouseFrame then return end
    panel=CreateFrame('Frame',nil,AuctionHouseFrame)
    panel:SetSize(362,120)
    panel:SetFrameStrata('DIALOG')
    panel:SetClampedToScreen(true)
    panel:SetBackdrop({bgFile=[[Interface\Tooltips\UI-Tooltip-Background]],edgeFile=[[Interface\Tooltips\UI-Tooltip-Border]],edgeSize=13,insets={left=3,right=3,top=3,bottom=3}})
    panel:SetBackdropColor(.07,.08,.10,.97)
    panel:EnableMouse(true)
    panel:SetMovable(true)
    panel:RegisterForDrag('LeftButton')
    panel:SetScript('OnDragStart',function(f) f:StartMoving() end)
    panel:SetScript('OnDragStop',function(f)
        f:StopMovingOrSizing()
        local x,y=f:GetCenter()
        local scale=f:GetEffectiveScale()
        local sw,sh=UIParent:GetWidth()*UIParent:GetEffectiveScale(),UIParent:GetHeight()*UIParent:GetEffectiveScale()
        local saved=mod.db.profile and mod.db.profile.toolbarPosition
        if saved and x and y and sw>0 and sh>0 then
            saved.x=math.max(0,math.min(1,x*scale/sw))
            saved.y=math.max(0,math.min(1,y*scale/sh))
        end
    end)
    local title=panel:CreateFontString(nil,'OVERLAY','GameFontNormalSmall')
    title:SetPoint('TOPLEFT',panel,'TOPLEFT',12,-9)
    title:SetText(T('AdiBags - auction (drag to move)','AdiBags - аукцион (перетащите)'))
    panel.button=CreateFrame('Button',nil,panel,'UIPanelButtonTemplate')
    panel.button:SetSize(148,24)
    panel.button:SetPoint('TOPLEFT',panel,'TOPLEFT',10,-27)
    panel.button:SetScript('OnClick',function() addon:StartSirusAuctionScan() end)
    panel.queue=CreateFrame('Button',nil,panel,'UIPanelButtonTemplate')
    panel.queue:SetSize(190,24)
    panel.queue:SetPoint('LEFT',panel.button,'RIGHT',4,0)
    panel.queue:SetText(T('Post marked items','Выставить отмеченные'))
    panel.queue:SetScript('OnClick',function()
        local q=queueModule()
        if not q then message(T('Enable Sirus: auction queue in AdiBags options.','Включите модуль «Sirus: очередь аукциона» в настройках AdiBags.'))
        elseif scan then message(T('Wait for the scan to finish.','Дождитесь завершения сканирования.'))
        else q:OpenQueue() end
    end)
    panel.status=panel:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
    panel.status:SetPoint('TOPLEFT',panel,'TOPLEFT',12,-57)
    panel.status:SetWidth(338)
    panel.status:SetHeight(39)
    panel.status:SetJustifyH('LEFT')
    panel.status:SetJustifyV('TOP')
    panel.progress=CreateFrame('StatusBar',nil,panel)
    panel.progress:SetSize(338,8)
    panel.progress:SetPoint('TOPLEFT',panel,'TOPLEFT',12,-102)
    panel.progress:SetStatusBarTexture([[Interface\TargetingFrame\UI-StatusBar]])
    panel.progress:SetStatusBarColor(.24,.69,.86)
    panel.progress:SetMinMaxValues(0,1)
    positionPanel()
    panel:Show()
    updatePanel()
end
-- Extend the existing toolbar rather than spawning a separate posting window.
function addon:GetSirusAuctionToolbar() return panel end
function addon:SetSirusAuctionToolbarMarketVisible(visible)
    if not panel then return end
    local height=visible and 194 or 120
    if panel:GetHeight()~=height then
        panel:SetSize(362,height)
        positionPanel()
    end
end
local function showPanel()
    createPanel()
    if panel then positionPanel();panel:Show();updatePanel() end
end
local events={'AUCTION_HOUSE_SHOW','AUCTION_HOUSE_CLOSED','AUCTION_HOUSE_BROWSE_RESULTS_UPDATED','AUCTION_HOUSE_BROWSE_RESULTS_ADDED','AUCTION_HOUSE_BROWSE_FAILURE','AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED',
    'COMMODITY_SEARCH_RESULTS_UPDATED','COMMODITY_SEARCH_RESULTS_ADDED','ITEM_SEARCH_RESULTS_UPDATED','ITEM_SEARCH_RESULTS_ADDED'}
local function register()
    if not driver then return end
    for _,event in ipairs(events) do
        if not registered[event] then
            local ok=false
            if FrameUtil and type(FrameUtil.RegisterFrameForCustomEvents)=='function' then
                local success,value=pcall(FrameUtil.RegisterFrameForCustomEvents,driver,{event})
                ok=success and value~=false
                if ok then registered[event]='custom' end
            end
            if not ok then
                local success,value=pcall(driver.RegisterEvent,driver,event)
                ok=success and value~=false
                if ok then registered[event]='native' end
            end
        end
    end
    registrationReady=not not (registered.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED and registered.AUCTION_HOUSE_BROWSE_RESULTS_ADDED)
end
local function unregister()
    if not driver then return end
    for event,kind in pairs(registered) do
        if kind=='custom' and FrameUtil and FrameUtil.UnregisterFrameForCustomEvents then
            pcall(FrameUtil.UnregisterFrameForCustomEvents,driver,{event})
        else pcall(driver.UnregisterEvent,driver,event) end
    end
    registered={}; registrationReady=false
end
function mod:OnInitialize()
    self.db=addon.db:RegisterNamespace(self.moduleName,{global={realms={}},profile={toolbarPosition={}}})
end
function mod:OnEnable()
    if not driver then driver=CreateFrame('Frame',nil,UIParent) end
    driver:SetScript('OnEvent',function(_,event,...)
        if event=='AUCTION_HOUSE_SHOW' then
            register(); ignoreTail=false; passive=nil; statusText='';statusPercent=nil
            showPanel();queueEvent('AuctionOpen')
        elseif event=='AUCTION_HOUSE_CLOSED' then
            stop(T('Auction closed. Old prices kept.','Аукцион закрыт. Старые цены сохранены.'),true)
            passive=nil; ignoreTail=false
            if panel then panel:Hide() end
            queueEvent('AuctionClosed')
        elseif event=='AUCTION_HOUSE_BROWSE_RESULTS_UPDATED' or event=='AUCTION_HOUSE_BROWSE_RESULTS_ADDED' then
            browse(event,...)
        elseif detailEvents[event] then
            detailResults(event,...)
        elseif scan then
            stop(T('Auction query failed; old prices kept.','Запрос аукциона не выполнен. Старые цены сохранены.'))
        end
    end)
    register()
    self:RegisterEvent('ADDON_LOADED','AddonLoaded')
    self:RegisterEvent('PLAYER_REGEN_DISABLED','Combat')
    self:RegisterEvent('PLAYER_REGEN_ENABLED','RefreshPanel')
    if onAuction() then showPanel();queueEvent('AuctionOpen') end
end
function mod:AddonLoaded()
    register()
    if auctionatorActive() and scan then stop() end
    if onAuction() then showPanel();queueEvent('AuctionOpen') end
    updatePanel()
end
function mod:Combat() if scan then stop() end; updatePanel() end
function mod:RefreshPanel() updatePanel() end
function mod:OnDisable()
    stop(nil,true); unregister(); passive=nil; ignoreTail=false
    if driver then driver:SetScript('OnUpdate',nil) end
    if panel then panel:Hide() end
    queueEvent('AuctionClosed')
end
function mod:GetOptions()
    return {
        info={type='description',order=10,name=function()
            return T('Saved auction items: ','Предметов в собственной базе: ')..addon:GetSirusLocalPriceCount()
        end},
        passive={type='toggle',order=20,name=T('Save prices from ordinary auction searches','Сохранять цены при обычном поиске на аукционе'),desc=T('Uses results of searches you make yourself; does not launch queries.','Сохраняет результаты поиска, который ты выполняешь сам. Не запускает запросы.'),
            get=function() return cfg().passiveAuctionPrices end,
            set=function(_,v) cfg().passiveAuctionPrices=v; passive=nil end},
        scan={type='execute',order=30,name=function() return scan and T('Cancel scan','Отменить скан') or T('Scan auction prices','Сканировать цены аукциона') end,
            disabled=function() return not scan and (not onAuction() or not supports() or not registrationReady or auctionatorActive() or InCombatLockdown()) end,
            func=function() addon:StartSirusAuctionScan() end},
        resetPanel={type='execute',order=35,name=T('Reset auction toolbar position','Вернуть панель аукциона на место'),func=function() positionPanel(true) end},
        note={type='description',order=40,name=T('Open the auction house and press Scan prices. The scanner does not buy or sell. Auctionator can be used instead.','Откройте аукцион и нажмите «Сканировать цены». Сканер ничего не покупает и не продаёт. При включённом Auctionator используйте его сканирование.')},
    }
end
