-- AdiBags Sirus Edition 1.4.4: configurable sale-mark binding, quick explicit per-item-type sale rules, immediate vendor batch.
-- Independent implementation using the public pickup APIs observed in SellJunk r117.
local addonName, addon = ...
local mod = addon:NewModule('SirusVendor', 'AceEvent-3.0')
local ru = GetLocale() == 'ruRU'
local function T(en, russian) return ru and russian or en end
mod.uiName = T('Sirus: sell junk', 'Sirus: продажа мусора')
mod.uiDesc = T('Sell grey items and explicitly marked items. Protected and quest items are excluded.', 'Продажа серых и отмеченных вручную предметов. Защищённые и квестовые вещи исключаются.')
local LIMIT, POPUP = 12, 'ADIBAGS_SIRUS_VENDOR_CONFIRM'
local state, proposal, button, driver, autoAt
local captureFrame
local preview, previewItems, previewSelection, previewSession, previewPage
local lastRefresh=0
local markButtons, markLabels, markCoins = {}, {}, {}
local session = 0
function addon:IsSirusVendorBusy() return state~=nil or proposal~=nil end
local function say(s) DEFAULT_CHAT_FRAME:AddMessage('|cffd8ae60AdiBags:|r '..s) end
local function money(n)
    return string.format('%d%s %02d%s %02d%s',math.floor(n/10000),T('g','з'),math.floor(n/100)%100,T('s','с'),n%100,T('c','м'))
end
local function merchantReady()
    return MerchantFrame and MerchantFrame:IsVisible() and (not MerchantFrame.selectedTab or MerchantFrame.selectedTab == 1) and not InCombatLockdown()
end
local function otherSeller()
    local loaded=IsAddOnLoaded and IsAddOnLoaded('SellJunk')
    return loaded and loaded~=0 or false
end
local function protected(id)
    local auction = addon:GetModule('SirusAuctionQueue',true)
    if auction and auction.IsMarked and auction:IsMarked(id) then return true end
    local layout = addon:GetModule('SirusLayout',true)
    local fav = addon:GetModule('SirusFavorites',true)
    local junk = addon:GetModule('Junk',true)
    return id == 6948 or not layout or not layout.db or not fav or not fav.db
        or layout.db.profile.protected[id] or fav.db.profile.items[id]
        or (junk and junk.db and junk.db.profile.exclude[id])
end
function mod:GetMark(id)
    return self.db and self.db.profile.marks[id]
end
function mod:MarkChanged()
    local junk=addon:GetModule('Junk',true)
    if junk and junk.db and junk.Update then junk:Update() else self:SendMessage('AdiBags_FiltersChanged',true) end
    self:SendMessage('AdiBags_UpdateAllButtons')
    local layout=addon:GetModule('SirusLayout',true)
    if layout and layout.RefreshStats then layout:RefreshStats() end
    LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
end
function mod:SetMark(id,mark)
    if not self.db or not self:IsEnabled() or not id or id<=0 or id~=math.floor(id) or InCombatLockdown() or state or proposal then return false end
    if mark=='sell' and protected(id) then
        say(T('Remove favorite/protection or Junk exclusion first.', 'Сначала уберите предмет из избранного, защиты или исключений хлама.')); return false
    end
    self.db.profile.marks[id]=mark
    self:MarkChanged()
    local text=mark=='sell' and T('Marked for sale: ','На продажу: ') or mark=='keep' and T('Do not sell: ','Не продавать: ') or T('Automatic rule restored: ','Обычное правило восстановлено: ')
    say(text..(GetItemInfo(id) or tostring(id)))
    return true
end
-- Read-only check; never pick up, equip or use a marked item.
local function markable(bag,slot)
    if type(bag)~='number' or bag<0 or bag>4 or type(slot)~='number' then return end
    local link=GetContainerItemLink(bag,slot)
    local id=link and tonumber(link:match('item:(%d+)'))
    if not id or protected(id) then return end
    local _,_,quality,_,_,class,subclass,_,_,_,price=GetItemInfo(link)
    local quest=addon.BI['Quest']
    if type(quality)~='number' or quality<0 or not class or not subclass or type(price)~='number' or price<=0
        or not quest or class==quest or subclass==quest or not GetContainerItemQuestInfo then return end
    local ok,isQuest,questID=pcall(GetContainerItemQuestInfo,bag,slot)
    if not ok or (isQuest and isQuest~=0) or (questID and questID~=0) then return end
    return id,quality
end
function mod:IsMarkedSlot(bag,slot)
    if not self.db or not self:IsEnabled() or type(bag)~='number' or bag<0 or bag>4 or type(slot)~='number' then return false end
    local link=GetContainerItemLink(bag,slot)
    local id=link and tonumber(link:match('item:(%d+)'))
    return id and self:GetMark(id)=='sell' and markable(bag,slot)==id or false
end
function mod:ToggleItemButton(b)
    if not self.db or not self:IsEnabled() or not b or not b.sirusJunkTarget or not b.acquired
        or not b:IsVisible() or InCombatLockdown() or addon.globalLock or state or proposal or GetCursorInfo() then return end
    if type(b.bag)~='number' or b.bag<0 or b.bag>4 or not b.slot then return end
    local link=GetContainerItemLink(b.bag,b.slot)
    local id=link and tonumber(link:match('item:(%d+)'))
    if not id or id~=b:GetItemId() then return end
    local mark=self:GetMark(id)
    if mark then return self:SetMark(id,nil) end
    local valid,quality=markable(b.bag,b.slot)
    if not valid then
        say(T('This item is protected, a quest item, not sellable, or its information is unavailable.', 'Предмет защищён, квестовый, не продаётся или данные о нём ещё не получены.'))
        return
    end
    local _,_,locked=GetContainerItemInfo(b.bag,b.slot)
    if locked and locked~=0 then return end
    return self:SetMark(id,(quality==0 and not self.db.profile.manualOnly) and 'keep' or 'sell')
end
local ACTION='ADIBAGS_SIRUS_TOGGLE_JUNK'
local function nativeKeys()
    if not GetBindingKey then return {} end
    return {GetBindingKey(ACTION)}
end
local function mouseChoice()
    -- A native binding replaces the local mouse binding, never fires both.
    if nativeKeys()[1] then return 'NONE' end
    return mod.db and mod.db.profile.markMouse or 'MIDDLE'
end
local function canonicalMouse(key)
    return (key:gsub('MIDDLE$', 'BUTTON3'))
end
local function keyName(key)
    if not key or key=='NONE' then return T('Not assigned','Не назначено') end
    key=canonicalMouse(key)
    return (key:gsub('BUTTON3$',T('Middle mouse','СКМ')):gsub('BUTTON4$',T('Mouse 4','Мышь 4')):gsub('BUTTON5$',T('Mouse 5','Мышь 5')))
end
local function chord(base)
    return (IsAltKeyDown() and 'ALT-' or '')..(IsControlKeyDown() and 'CTRL-' or '')..(IsShiftKeyDown() and 'SHIFT-' or '')..base
end
local function mouseChord(button)
    local base=({MiddleButton='BUTTON3',Button4='BUTTON4',Button5='BUTTON5'})[button]
    if base then return chord(base) end
end
function mod:HandleMarkMouse(b,button)
    if captureFrame and captureFrame:IsShown() then return end
    local key=mouseChoice()
    if key~='NONE' and mouseChord(button)==canonicalMouse(key) and b:IsMouseOver() then
        self:ToggleItemButton(b)
    end
end
-- Native binding is saved in WoW's currently selected account/character binding set.
-- Mouse 3-5 are handled only on our item buttons; normal left/right clicks remain untouched.
BINDING_HEADER_ADIBAGSSIRUS=T('AdiBags — Sirus Edition','AdiBags — Sirus Edition')
BINDING_NAME_ADIBAGS_SIRUS_TOGGLE_JUNK=T('Toggle sale mark on hovered item','Пометить предмет на продажу / снять метку')
function _G.AdiBags_SirusToggleJunk()
    if captureFrame and captureFrame:IsShown() then return end
    if GetMouseFocus then mod:ToggleItemButton(GetMouseFocus()) end
end
function mod:CurrentMarkBinding()
    local keys=nativeKeys()
    if keys[1] then return table.concat(keys, ' / ') end
    return mouseChoice()
end
local function bindingError(en,ruText) return false,T(en,ruText) end
function mod:AssignMarkBinding(key,reset)
    if not self.db or not self:IsEnabled() or InCombatLockdown() then return bindingError('Unavailable in combat.','Нельзя менять назначение в бою.') end
    if type(key)~='string' or key=='' then return bindingError('Invalid key.','Недопустимая клавиша.') end
    key=canonicalMouse(key)
    local base=key:match('([^-]+)$')
    if base=='BUTTON1' or base=='BUTTON2' or base=='ESCAPE' then return bindingError('Left/right mouse and Escape are reserved.','ЛКМ, ПКМ и Esc зарезервированы.') end
    local localMouse=base=='BUTTON3' or base=='BUTTON4' or base=='BUTTON5'
    if not GetBindingAction or not GetBindingKey then return bindingError('Binding API unavailable.','API назначения клавиш недоступен.') end
    local current=GetBindingAction(key)
    if current and current~='' and current~=ACTION and not (reset and localMouse) then
        return false,T('Key is already bound: ','Клавиша уже занята: ')..(GetBindingText and GetBindingText(current,'BINDING_NAME_') or current)..T('. Choose another key or unbind it in WoW settings.','. Выберите другую или освободите её в настройках WoW.')
    end
    local old=nativeKeys()
    local changeNative=not localMouse or #old>0
    if changeNative and (not SetBinding or not SaveBindings or not GetCurrentBindingSet) then return bindingError('Binding API unavailable.','API назначения клавиш недоступен.') end
    local function restore()
        if not localMouse and current~=ACTION and GetBindingAction(key)==ACTION then pcall(SetBinding,key) end
        for _,k in ipairs(old) do pcall(SetBinding,k,ACTION) end
    end
    if not localMouse and current~=ACTION then
        local ok=pcall(SetBinding,key,ACTION)
        if not ok or GetBindingAction(key)~=ACTION then restore(); return bindingError('Could not bind this key.','Не удалось назначить эту клавишу.') end
    end
    for _,k in ipairs(old) do
        if localMouse or k~=key then
            if GetBindingAction(k)==ACTION then
                local ok=pcall(SetBinding,k)
                if not ok or GetBindingAction(k)==ACTION then restore(); return bindingError('Could not replace the old binding.','Не удалось заменить прежнее назначение.') end
            end
        end
    end
    if changeNative then
        local set=GetCurrentBindingSet()
        if not set or (set~=1 and set~=2) or not pcall(SaveBindings,set) then
            restore(); return bindingError('Could not save key bindings.','Не удалось сохранить назначение клавиш.')
        end
    end
    self.db.profile.markMouse=localMouse and (key:gsub('BUTTON3$','MIDDLE')) or 'NONE'
    LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
    say(T('Sale mark binding: ','Кнопка метки мусора: ')..keyName(key))
    return true
end
local ignoredKeys={UNKNOWN=true,LSHIFT=true,RSHIFT=true,LCTRL=true,RCTRL=true,LALT=true,RALT=true,SHIFT=true,CTRL=true,ALT=true,LMETA=true,RMETA=true,META=true}
function mod:OpenMarkCapture()
    if InCombatLockdown() then return end
    if not captureFrame then
        local f=CreateFrame('Frame',nil,UIParent)
        captureFrame=f
        f:SetSize(420,160); f:SetPoint('CENTER'); f:SetFrameStrata('FULLSCREEN_DIALOG'); f:SetToplevel(true)
        f:SetBackdrop({bgFile=[[Interface\DialogFrame\UI-DialogBox-Background]],edgeFile=[[Interface\DialogFrame\UI-DialogBox-Border]],tile=true,tileSize=32,edgeSize=24,insets={left=8,right=8,top=8,bottom=8}})
        f:EnableMouse(true); f:Hide()
        local title=f:CreateFontString(nil,'OVERLAY','GameFontNormalLarge'); title:SetPoint('TOP',0,-18); title:SetText(T('Sale mark shortcut','Кнопка отметки мусора'))
        local msg=f:CreateFontString(nil,'OVERLAY','GameFontHighlight'); msg:SetPoint('TOPLEFT',22,-45); msg:SetPoint('TOPRIGHT',-22,-45); msg:SetJustifyH('CENTER')
        local cancel=CreateFrame('Button',nil,f,'UIPanelButtonTemplate'); cancel:SetSize(110,24); cancel:SetPoint('BOTTOM',0,17); cancel:SetText(T('Cancel','Отмена')); cancel:SetScript('OnClick',function() f:Hide() end)
        local instruction=T('Press a key or click a mouse button inside this window. Modifiers are supported. Escape cancels.','Нажмите клавишу или кнопку мыши внутри этого окна. Можно использовать Ctrl, Shift и Alt. Esc — отмена.')
        f:SetScript('OnShow',function() msg:SetText(instruction); f:EnableKeyboard(true) end)
        f:SetScript('OnHide',function() f:EnableKeyboard(false) end)
        local function accept(baseKey)
            if not baseKey or ignoredKeys[baseKey] then return end
            if baseKey=='ESCAPE' then f:Hide(); return end
            local ok,err=mod:AssignMarkBinding(chord(baseKey))
            if ok then f:Hide() else msg:SetText(err) end
        end
        f:SetScript('OnKeyDown',function(_,key) accept(key) end)
        f:SetScript('OnMouseDown',function(_,mouse)
            local baseKey=({LeftButton='BUTTON1',RightButton='BUTTON2',MiddleButton='BUTTON3',Button4='BUTTON4',Button5='BUTTON5'})[mouse]
            if not baseKey and mouse then baseKey=mouse:upper():match('^BUTTON%d+$') end
            accept(baseKey)
        end)
        f:EnableMouseWheel(true)
        f:SetScript('OnMouseWheel',function(_,delta) accept(delta>0 and 'MOUSEWHEELUP' or 'MOUSEWHEELDOWN') end)
    end
    captureFrame:Show()
end
function mod:AddMarkTooltip(b)
    if not self.db or not self:IsEnabled() or not b.acquired or not b.itemId or not b.bag or b.bag<0 or b.bag>4 then return end
    if not GameTooltip or GameTooltip:GetOwner()~=b or not GameTooltip:IsShown() then return end
    local chord=mouseChoice()
    if IsShiftKeyDown() and chord~='NONE' then
        local name=keyName(chord)
        GameTooltip:AddLine(name..T(': toggle sale mark',': пометить на продажу / снять метку'),.95,.8,.4)
    end
    local key=nativeKeys()[1]
    if key and IsShiftKeyDown() then GameTooltip:AddLine(keyName(key)..T(': toggle sale mark',': пометить на продажу / снять метку'),.95,.8,.4) end
    local mark=self:GetMark(b.itemId)
    if mark=='sell' then
        if self:IsMarkedSlot(b.bag,b.slot) then GameTooltip:AddLine(T('Marked for sale (all copies of item ID)','На продажу (все экземпляры этого ID)'),1,.75,.2)
        else GameTooltip:AddLine(T('Sale mark inactive: protected or unavailable','Метка продажи неактивна: защита или нет данных'),.35,1,.5) end
    elseif mark=='keep' then GameTooltip:AddLine(T('Do not sell (all copies of item ID)','Не продавать (все экземпляры этого ID)'),.35,1,.5) end
    GameTooltip:Show()
end
local function candidate(bag,slot,automatic)
    local link = GetContainerItemLink(bag,slot)
    if not link then return end
    local id = tonumber(link:match('item:(%d+)'))
    if not id or protected(id) then return end
    local _, count, locked = GetContainerItemInfo(bag,slot)
    if (locked and locked~=0) or type(count) ~= 'number' or count < 1 then return end
    local name,_,quality,_,_,class,subclass,_,_,_,price = GetItemInfo(link)
    local mark=mod:GetMark(id)
    if mark=='keep' or type(quality)~='number' or quality<0 or not class or not subclass or type(price)~='number' or price<=0 then return end
    -- Non-grey items require an explicit rule and a manual, confirmed vendor request.
    if quality~=0 then
        if automatic or mark~='sell' then return end
    elseif mark~='sell' then
        if mod.db.profile.manualOnly then return end
        local section=addon.GetSirusManualCategory and addon:GetSirusManualCategory(id)
        if section and section~=addon.BI['Junk'] then return end
    end
    local quest = addon.BI['Quest']
    if not quest or class == quest or subclass == quest or not GetContainerItemQuestInfo then return end
    local ok,isQuest,questID = pcall(GetContainerItemQuestInfo,bag,slot)
    if not ok or (isQuest and isQuest ~= 0) or (questID and questID ~= 0) then return end
    return {bag=bag,slot=slot,id=id,link=link,count=count,value=price*count,name=name or link,quality=quality}
end
function mod:GetCandidate(bag,slot)
    if not self.db or not self:IsEnabled() then return end
    return candidate(bag,slot,false)
end
local function scan(automatic,all)
    local list,total,n = {},0,0
    for bag=0,4 do
        for slot=1,(GetContainerNumSlots(bag) or 0) do
            local item = candidate(bag,slot,automatic)
            if item then
                n=n+1
                if all or not mod.db.profile.limit12 or #list < LIMIT then list[#list+1]=item; total=total+item.value end
            end
        end
    end
    return list,total,n
end
local function same(a,b)
    return a and b and a.id==b.id and a.link==b.link and a.count==b.count and a.value==b.value and a.quality==b.quality
end
local function cursorIs(item)
    local kind,id,link = GetCursorInfo()
    return kind == 'item' and tonumber(id) == item.id and (not link or link == item.link)
end
local function refresh()
    if not button then return end
    if merchantReady() and not otherSeller() then
        button:Show()
        if state or proposal then button:Disable() else button:Enable() end
    else button:Hide() end
end
local function finish(reason)
    local s=state
    state=nil
    if not s then refresh(); return end
    if s.owned and cursorIs(s.owned) then pcall(ClearCursor) end
    local emptied=0
    for _,item in ipairs(s.attempted) do
        if not GetContainerItemLink(item.bag,item.slot) then emptied=emptied+1 end
    end
    local delta=GetMoney()-s.before
    if #s.attempted>0 and emptied==#s.attempted and delta==s.value then
        mod:SendMessage('AdiBags_SirusVendorVerified',s.attempted,delta)
        say(T('Sold stacks: ','Продано стопок: ')..emptied..' / '..#s.list..T('. Received: ','. Получено: ')..money(delta)..'.')
    elseif #s.attempted>0 then
        say(T('Requests / empty slots: ','Запросов / опустевших ячеек: ')..#s.attempted..' / '..emptied..T('. Money change: ','. Изменение денег: ')..(delta<0 and '-' or '+')..money(math.abs(delta))..'.')
        say(T('Not all sales could be verified. Check bags and buyback; no automatic retry.', 'Не все продажи удалось подтвердить. Проверьте сумки и выкуп; автоматического повтора нет.'))
    end
    if reason then say(reason) end
    if GetCursorInfo() then say(T('Check the item on the cursor before continuing.', 'Проверьте предмет на курсоре перед продолжением.')) end
    refresh()
end
local function abort(reason)
    if state then state.abort=reason end
end
local function runBatch(s)
    for _,item in ipairs(s.list) do
        if state~=s then return end
        if s.abort then break end
        if not merchantReady() or s.session~=session or otherSeller() then
            s.abort=T('Merchant unavailable. Stopped.', 'Торговец недоступен. Продажа остановлена.'); break
        end
        if GetCursorInfo() then s.abort=T('Cursor occupied. Stopped.', 'Курсор занят. Продажа остановлена.'); break end
        if not same(item,candidate(item.bag,item.slot,s.automatic)) then
            s.abort=T('Item changed or protected. Stopped.', 'Предмет изменился или защищён. Продажа остановлена.'); break
        end
        local ok=pcall(PickupContainerItem,item.bag,item.slot)
        if state~=s then return end
        if cursorIs(item) then s.owned=item end
        if not ok or not s.owned or s.abort or not merchantReady() then
            s.abort=s.abort or T('Could not pick up the expected item. Stopped.', 'Не удалось взять ожидаемый предмет. Продажа остановлена.'); break
        end
        -- Count issued requests, not assumed successful sales.
        s.attempted[#s.attempted+1]=item; s.value=s.value+item.value
        ok=pcall(PickupMerchantItem,0)
        if state~=s then return end
        if not GetCursorInfo() then s.owned=nil end
        if not ok or s.abort or GetCursorInfo() then
            s.abort=s.abort or T('Vendor call failed or cursor remained occupied. Stopped.', 'Ошибка продажи или курсор остался занят. Продажа остановлена.'); break
        end
    end
    -- This observation window comes AFTER the entire batch, never between sales.
    if s.owned and cursorIs(s.owned) then pcall(ClearCursor); s.owned=nil end
    s.reportAt=GetTime()+2
    if #s.attempted==0 then finish(s.abort) end
end
local function step()
    local s=state
    if not s or not s.reportAt then return end
    local allEmpty=true
    for _,item in ipairs(s.attempted) do
        if GetContainerItemLink(item.bag,item.slot) then allEmpty=false; break end
    end
    if (allEmpty and GetMoney()-s.before==s.value) or GetTime()>=s.reportAt or s.abort then finish(s.abort) end
end
local function begin(p)
    if not mod:IsEnabled() or addon.globalLock or addon.holdYourBreath or state or not p or p.session~=session or not merchantReady() or otherSeller() or GetCursorInfo() then refresh(); return end
    -- Validate the entire selected batch before touching any item; runBatch also checks each slot.
    for _,item in ipairs(p.list) do
        if not same(item,candidate(item.bag,item.slot,p.automatic)) then
            say(T('Items changed. Open a new preview.','Предметы изменились. Откройте новый список продажи.')); refresh(); return
        end
    end
    state={list=p.list,session=session,attempted={},before=GetMoney(),value=0,automatic=p.automatic}
    refresh()
    runBatch(state)
end
local function cancelProposal()
    proposal=nil
    if StaticPopup_Hide then StaticPopup_Hide(POPUP) end
    refresh()
end
function mod:RequestSale(automatic,selection)
    if not self:IsEnabled() or state or proposal or not merchantReady() or addon.globalLock or addon.holdYourBreath then return end
    if otherSeller() then say(T('Disable SellJunk first to avoid overlapping sales.', 'Отключите SellJunk, чтобы два аддона не продавали одновременно.')); return end
    if GetCursorInfo() then say(T('Clear the cursor first.', 'Сначала освободите курсор.')); return end
    if type(PickupContainerItem)~='function' or type(PickupMerchantItem)~='function' then say(T('Vendor API unavailable.', 'API продажи недоступен.')); return end
    if preview and preview:IsShown() and not selection then return end
    local list,total,n
    if selection then
        list,total,n={},0,#selection
        if self.db.profile.limit12 and #selection>LIMIT then say(T('Select up to 12 stacks.','Выберите не больше 12 стопок.')); return end
        for _,item in ipairs(selection) do
            if not same(item,candidate(item.bag,item.slot,false)) then
                say(T('Items changed. Refresh the preview.','Предметы изменились. Обновите список.')); return
            end
            list[#list+1]=item; total=total+item.value
        end
    else list,total,n=scan(automatic) end
    if #list==0 then say(T('No eligible items.', 'Нет подходящих предметов для продажи.')); return end
    local p={list=list,session=session,automatic=automatic}
    local nonGrey=0
    for _,item in ipairs(list) do if item.quality~=0 then nonGrey=nonGrey+1 end end
    if self.db.profile.confirm or nonGrey>0 or selection then
        proposal=p; refresh()
        local names={}
        for i,item in ipairs(list) do if i<=12 then names[#names+1]=item.name..' ×'..item.count end end
        if #list>12 then names[#names+1]=T('... and ', '... и ещё ')..(#list-12) end
        local text=T('Sell stacks: ', 'Продать стопок: ')..#list..'/'..n..'\n'..T('Estimated value: ', 'Ожидаемая сумма: ')..money(total)..'\n\n'..table.concat(names,'\n')
        if nonGrey>0 then text=text..'\n'..T('Manually marked non-grey stacks: ', 'Отмеченных вручную несерых стопок: ')..nonGrey end
        if n>#list then text=text..'\n'..T('Repeat for remaining items.', 'Для остальных повторите продажу.') end
        local dialog=StaticPopup_Show(POPUP,text)
        if not dialog then proposal=nil; refresh(); say(T('Confirmation unavailable.', 'Не удалось открыть подтверждение.')) end
    else begin(p) end
end
local PAGE_SIZE=8
local function checkedItems()
    local list,total={},0
    for i,item in ipairs(previewItems or {}) do
        if previewSelection[i] then list[#list+1]=item; total=total+item.value end
    end
    return list,total
end
local function renderPreview()
    local list,total=checkedItems()
    local pages=math.max(1,math.ceil(#previewItems/PAGE_SIZE))
    previewPage=math.min(pages,math.max(1,previewPage))
    preview.summary:SetText(T('Selected: ','Выбрано: ')..#list..'/'..#previewItems..'  •  '..money(total))
    preview.page:SetText(previewPage..'/'..pages)
    if #list>0 then preview.sell:Enable() else preview.sell:Disable() end
    for i,row in ipairs(preview.rows) do
        local idx=(previewPage-1)*PAGE_SIZE+i
        local item=previewItems[idx]
        row.index=idx
        if item then
            row:SetChecked(previewSelection[idx] and true or false)
            row.label:SetText(item.link..' ×'..item.count)
            row.value:SetText(money(item.value))
            row:Show(); row.label:Show(); row.value:Show()
        else row:Hide(); row.label:Hide(); row.value:Hide() end
    end
end
local function loadPreview()
    previewItems=scan(false,true)
    previewSelection={}
    for i=1,math.min(#previewItems,mod.db.profile.limit12 and LIMIT or #previewItems) do previewSelection[i]=true end
    previewPage=1; previewSession=session
    renderPreview()
end
function mod:OpenPreview()
    if state or proposal or otherSeller() or not merchantReady() or GetCursorInfo() then return end
    autoAt=nil
    if not preview then
        preview=CreateFrame('Frame',nil,UIParent)
        preview:SetSize(495,340); preview:SetPoint('CENTER'); preview:SetFrameStrata('DIALOG'); preview:EnableMouse(true)
        preview:SetBackdrop({bgFile=[[Interface\Tooltips\UI-Tooltip-Background]],edgeFile=[[Interface\Tooltips\UI-Tooltip-Border]],edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
        preview:SetBackdropColor(.08,.09,.12,.98)
        preview:SetMovable(true); preview:RegisterForDrag('LeftButton')
        preview:SetScript('OnDragStart',function(f) f:StartMoving() end); preview:SetScript('OnDragStop',function(f) f:StopMovingOrSizing() end)
        local function label(text,x,y,w)
            local f=preview:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
            f:SetPoint('TOPLEFT',x,y); f:SetWidth(w); f:SetJustifyH('LEFT'); f:SetText(text); return f
        end
        local function makeButton(text,x,y,w,fn)
            local b=CreateFrame('Button',nil,preview,'UIPanelButtonTemplate')
            b:SetSize(w,24); b:SetPoint('TOPLEFT',x,y); b:SetText(text); b:SetScript('OnClick',fn); return b
        end
        label(T('Vendor sale preview','Предпросмотр продажи'),13,-13,450)
        preview.summary=label('',13,-35,450)
        preview.rows={}
        for i=1,PAGE_SIZE do
            local y=-59-(i-1)*25
            local row=CreateFrame('CheckButton',nil,preview,'UICheckButtonTemplate')
            row:SetSize(24,24); row:SetPoint('TOPLEFT',10,y)
            row.label=label('',38,y-5,310); row.value=label('',365,y-5,118)
            row:SetScript('OnClick',function(r)
                if not previewItems[r.index] then return end
                if r:GetChecked() then
                    local list=checkedItems()
                    if mod.db.profile.limit12 and #list>=LIMIT then
                        say(T('Select up to 12 stacks.','Выберите не больше 12 стопок.'))
                    else previewSelection[r.index]=true end
                else previewSelection[r.index]=nil end
                renderPreview()
            end)
            preview.rows[i]=row
        end
        makeButton('<',12,-264,36,function() previewPage=previewPage-1; renderPreview() end)
        preview.page=label('',56,-269,57)
        makeButton('>',112,-264,36,function() previewPage=previewPage+1; renderPreview() end)
        makeButton(T('Clear','Снять все'),159,-264,145,function() previewSelection={}; renderPreview() end)
        makeButton(T('Refresh','Обновить'),313,-264,170,loadPreview)
        preview.sell=makeButton(T('Sell selected','Продать выбранное'),12,-302,270,function()
            if previewSession~=session or not merchantReady() then preview:Hide(); return end
            local list=checkedItems()
            if #list>0 then
                preview:Hide()
                mod:RequestSale(false,list)
            end
        end)
        makeButton(T('Close','Закрыть'),292,-302,191,function() preview:Hide() end)
        preview:SetScript('OnHide',function()
            previewItems=nil;previewSelection=nil;previewSession=nil
            for _,row in ipairs(preview.rows) do row.index=nil end
        end)
    end
    loadPreview(); preview:Show()
end
function mod:OnInitialize()
    self.db=addon.db:RegisterNamespace(self.moduleName,{profile={confirm=true,auto=false,limit12=true,manualOnly=false,markMouse='MIDDLE',marks={}}})
end
function mod:OnEnable()
    if not button then
        button=CreateFrame('Button',nil,MerchantFrame,'UIPanelButtonTemplate')
        button:SetSize(150,22); button:SetPoint('BOTTOMLEFT',MerchantFrame,'TOPLEFT',4,2)
        button:SetText(T('Sell junk','Продать мусор'))
        button:RegisterForClicks('LeftButtonUp','RightButtonUp')
        button:SetScript('OnClick',function(_,mouse) if mouse=='RightButton' then mod:OpenPreview() else mod:RequestSale() end end)
        button:SetScript('OnEnter',function(self)
            GameTooltip:SetOwner(self,'ANCHOR_RIGHT')
            GameTooltip:AddLine(T('Sell junk','Продать мусор'))
            GameTooltip:AddLine(T('Left click: quick sale','ЛКМ: быстрая продажа'),1,1,1)
            GameTooltip:AddLine(T('Right click: select stacks','ПКМ: выбрать стопки'),1,1,1)
            GameTooltip:Show()
        end)
        button:SetScript('OnLeave',function() if GameTooltip:GetOwner()==button then GameTooltip:Hide() end end)
        button:Hide()
        driver=CreateFrame('Frame')
        driver:SetScript('OnUpdate',function()
            if GetTime()-lastRefresh>.25 then lastRefresh=GetTime(); refresh() end
            if autoAt and GetTime()>=autoAt then autoAt=nil; if merchantReady() then mod:RequestSale(true) end end
            if state then step() end
        end)
        StaticPopupDialogs[POPUP]={text='%s',button1=YES,button2=NO,timeout=0,whileDead=false,hideOnEscape=true,
            OnAccept=function() local p=proposal; proposal=nil; begin(p) end,
            OnCancel=function() proposal=nil; refresh() end}
    end
    addon:HookBagFrameCreation(self,'OnBagFrameCreated')
    self:RegisterMessage('AdiBags_UpdateButton','UpdateMarkLabel')
    for b in pairs(markButtons) do b:Show() end
    local junk=addon:GetModule('Junk',true)
    if junk and junk.InvalidateCache then junk:InvalidateCache() end
    self:SendMessage('AdiBags_FiltersChanged',true)
    self:SendMessage('AdiBags_UpdateAllButtons')
    if merchantReady() then driver:Show() else driver:Hide() end
    self:RegisterEvent('MERCHANT_SHOW'); self:RegisterEvent('MERCHANT_CLOSED')
    self:RegisterEvent('UI_ERROR_MESSAGE','VendorError')
    self:RegisterEvent('PLAYER_REGEN_DISABLED','VendorError')
    pcall(self.RegisterEvent,self,'ADDON_ACTION_BLOCKED','VendorError')
    pcall(self.RegisterEvent,self,'ADDON_ACTION_FORBIDDEN','VendorError')
    refresh()
end
function mod:MERCHANT_SHOW()
    if preview then preview:Hide() end
    session=session+1; cancelProposal(); refresh()
    if driver then driver:Show() end
    if otherSeller() then say(T('SellJunk active; AdiBags selling disabled.', 'SellJunk активен; продажа AdiBags отключена.')); return end
    if self.db.profile.auto then autoAt=GetTime()+.3 end
end
function mod:MERCHANT_CLOSED()
    if preview then preview:Hide() end
    session=session+1; autoAt=nil; cancelProposal()
    if state then finish(T('Merchant closed. Stopped.', 'Окно торговца закрыто. Продажа остановлена.')) end
    if button then button:Hide() end
    if driver then driver:Hide() end
end
function mod:VendorError()
    if preview and InCombatLockdown() then preview:Hide() end
    if captureFrame and InCombatLockdown() then captureFrame:Hide() end
    abort(T('Client reported an error or combat started. Stopped.', 'Клиент сообщил об ошибке или начался бой. Продажа остановлена.'))
end
function mod:OnDisable()
    if preview then preview:Hide() end
    if captureFrame then captureFrame:Hide() end
    for b in pairs(markButtons) do b:Hide() end
    for _,label in pairs(markLabels) do label:Hide() end
    for _,coin in pairs(markCoins) do coin:Hide() end
    local junk=addon:GetModule('Junk',true)
    if junk and junk.InvalidateCache then junk:InvalidateCache() end
    self:SendMessage('AdiBags_FiltersChanged',true)
    self:SendMessage('AdiBags_UpdateAllButtons')
    autoAt=nil; session=session+1; cancelProposal()
    if state then finish(T('Module disabled. Stopped.', 'Модуль отключён. Продажа остановлена.')) end
    if button then button:Hide() end
    if driver then driver:Hide() end
end
local function HandleMark(mouseButton)
    if InCombatLockdown() or state or proposal then return end
    local kind,id=GetCursorInfo()
    if kind~='item' or type(id)~='number' then return end
    local mark=(mouseButton=='RightButton' or IsShiftKeyDown()) and 'keep' or 'sell'
    if IsAltKeyDown() or mod:GetMark(id)==mark then mark=nil end
    -- Return the held item to its original slot before changing filters.
    ClearCursor()
    if GetCursorInfo() then return end
    mod:SetMark(id,mark)
end
function mod:OnBagFrameCreated(bag)
    local frame=bag:GetFrame()
    if frame.isBank then return end
    local b=CreateFrame('Button',nil,frame,'UIPanelButtonTemplate')
    b:SetSize(20,20); b:SetText('')
    local glyph=b:CreateTexture(nil,'OVERLAY'); glyph:SetSize(15,15); glyph:SetPoint('CENTER')
    glyph:SetTexture([[Interface\Buttons\UI-GroupLoot-Coin-Up]])
    b:RegisterForClicks('LeftButtonUp','RightButtonUp')
    b:SetScript('OnReceiveDrag',function() HandleMark() end)
    b:SetScript('OnClick',function(_,mouseButton)
        if GetCursorInfo()=='item' then HandleMark(mouseButton)
        elseif not GetCursorInfo() then addon:OpenOptions('modules','SirusVendor') end
    end)
    addon.SetupTooltip(b,{T('Sale rules','Правила продажи'),T('Drag an item here: sell / reset.','Перетащите предмет сюда: на продажу / сброс.'),T('Shift + drag or right-click with item: keep / reset.','Shift + перенос или ПКМ с предметом на курсоре: не продавать / сброс.'),T('Alt + drag: reset. Click empty-handed: settings.','Alt + перенос: сброс. Клик без предмета: настройки.'),T('Rules apply to every copy of that item ID.','Правило действует на все экземпляры этого ID.')})
    frame:AddHeaderWidget(b,8)
    markButtons[b]=true
end
function mod:UpdateMarkLabel(_,b)
    local label,coin=markLabels[b],markCoins[b]
    local id=b:GetItemId()
    local mark=id and self:GetMark(id)
    local sale=mark=='sell' and self:IsMarkedSlot(b.bag,b.slot)
    if sale then
        if label then label:Hide() end
        if not coin then
            coin=b:CreateTexture(nil,'OVERLAY')
            coin:SetPoint('TOPRIGHT',b,'TOPRIGHT',-2,-2); coin:SetSize(13,13)
            coin:SetTexture([[Interface\Buttons\UI-GroupLoot-Coin-Up]])
            markCoins[b]=coin
        end
        coin:Show()
    else
        if coin then coin:Hide() end
        if mark=='keep' or (mark=='sell' and id and protected(id)) then
            if not label then
                label=b:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
                label:SetPoint('TOP',b,'TOP',0,-1); markLabels[b]=label
            end
            label:SetText(T('K','З')); label:SetTextColor(.35,1,.5); label:Show()
        elseif label then label:Hide() end
    end
end
local function markedValues(mark)
    local t={}
    for id,v in pairs(mod.db.profile.marks) do if v==mark then t[id]=(GetItemInfo(id) or tostring(id))..' ('..id..')' end end
    return t
end
local function inputMark(mark)
    return function(_,v) local id=tonumber(v) or tonumber(v:match('item:(%d+)')); mod:SetMark(id,mark) end
end
function mod:GetOptions()
    local opts = {
        manualOnly={type='toggle',name=T('Sell only manually marked items','Продавать только отмеченные вручную'),desc=T('Unmarked grey items are also skipped.','Неотмеченные серые предметы тоже не продаются.'),order=5,get=function() return mod.db.profile.manualOnly end,set=function(_,v) mod.db.profile.manualOnly=v; mod:MarkChanged() end},
        currentBinding={type='description',name=function() return T('Current shortcut: ','Текущая кнопка: ')..keyName(mod:CurrentMarkBinding()) end,order=31},
        assignBinding={type='execute',name=T('Assign a key','Назначить клавишу'),order=32,disabled=function() return InCombatLockdown() end,func=function() mod:OpenMarkCapture() end},
        resetBinding={type='execute',name=T('Reset to middle mouse','Сбросить на СКМ'),order=33,disabled=function() return InCombatLockdown() end,func=function() local ok,err=mod:AssignMarkBinding('BUTTON3',true); if not ok then say(err) end end},
        bindHelp={type='description',name=T('Click Assign a key, then press a free keyboard or mouse button. Escape cancels. Left and right mouse buttons are reserved. Keyboard shortcuts use the active WoW binding set (global, not only in bags); other actions are never overwritten. Mouse buttons 3–5 work only on our items.','Нажмите «Назначить клавишу», затем нужную свободную клавишу или кнопку мыши. Esc — отмена. ЛКМ и ПКМ зарезервированы. Клавиатурные сочетания сохраняются в активном наборе клавиш WoW и заняты во всей игре, а не только в сумках. Другие назначения не перезаписываются. СКМ и боковые кнопки 4–5 действуют только на предметах нашего инвентаря.'),order=34},
        manualHelp={type='description',name=T('Use the assigned key over a bag item to mark it for sale; repeat to reset. Normally grey junk toggles a keep rule. You can also drag onto the header coin. Non-grey items require manual confirmed sale. Rules apply to all copies of the item ID.','Нажмите назначенную клавишу над предметом: он станет серым и попадёт в Мусор. Повтор снимет метку. Для обычного серого мусора метка запрещает продажу. Можно также перетащить предмет на монету в заголовке. Несерые вещи продаются только вручную с подтверждением. Правило действует на все экземпляры ID.'),order=35},
        addSell={type='input',name=T('Mark for sale (ID or link)','На продажу (ID или ссылка)'),order=40,get=function() return '' end,set=inputMark('sell')},
        addKeep={type='input',name=T('Do not sell (ID or link)','Не продавать (ID или ссылка)'),order=50,get=function() return '' end,set=inputMark('keep')},
        removeSell={type='select',name=T('Remove sale mark','Снять метку продажи'),order=60,values=function() return markedValues('sell') end,get=function() return nil end,set=function(_,id) mod:SetMark(id,nil) end},
        removeKeep={type='select',name=T('Remove keep mark','Снять метку защиты'),order=70,values=function() return markedValues('keep') end,get=function() return nil end,set=function(_,id) mod:SetMark(id,nil) end},
        confirm={type='toggle',name=T('Confirm before selling','Подтверждать продажу'),order=10,get=function() return mod.db.profile.confirm end,set=function(_,v) mod.db.profile.confirm=v end},
        auto={type='toggle',name=T('Start when opening a merchant','Начинать при открытии торговца'),desc=T('Off by default. Automatic sales are limited to grey items.','Выключено по умолчанию. Автопродажа только серых предметов.'),order=20,get=function() return mod.db.profile.auto end,set=function(_,v) mod.db.profile.auto=v; if not v then autoAt=nil end end},
        limit12={type='toggle',name=T('Limit to 12 stacks per sale','Ограничивать продажу 12 стопками'),desc=T('Keep the last 12 stacks within the usual buyback capacity. Turn off to send all eligible stacks in one batch.','Оставляет максимум 12 стопок за проход для возможности выкупа. Отключите, чтобы отправлять весь подходящий мусор за один раз. Выкуп всех предметов не гарантирован.'),order=25,get=function() return mod.db.profile.limit12 end,set=function(_,v) mod.db.profile.limit12=v end},
        preview={type='execute',name=T('Preview vendor sale (merchant open)','Предпросмотр продажи (открытый торговец)'),order=26,
            disabled=function() return not merchantReady() or state~=nil or proposal~=nil end,func=function() mod:OpenPreview() end},
        safety={type='description',name=T('No delay between requests. Favorites, protected IDs, quest items and Junk exclusions are skipped. No deletion or automatic retries. Server errors can arrive after requests were sent.','Без пауз между запросами. Избранное, защищённые и квестовые предметы, исключения фильтра Хлам не продаются. Без уничтожения и автоповторов. Ошибки сервера могут поступить после отправки запросов.'),order=30},
    }
    opts.auto.name=T("Automatic grey-item selling (not recommended)","Автопродажа серых предметов (не рекомендуется)")
    opts.auto.desc=T("Disabled by default. Automatic gameplay actions can violate realm rules. Prefer manual confirmation.","По умолчанию выключено. Автоматические действия могут нарушать правила сервера. Используй ручную продажу с подтверждением.")
    opts.auto.confirm=function(_,v) return v==true end
    opts.auto.confirmText=T("Automatic selling may violate server rules. Enable anyway?","Автопродажа может нарушать правила сервера. Всё равно включить?")
    opts.confirm.desc=T("Applies to normal vendor batches; non-grey items always require confirmation.","Для обычных партий торговцу. Несерые вещи всегда требуют подтверждения.")
    opts.preview.desc=T("Open a merchant and choose the exact stacks before selling.","Открой торговца и выбери конкретные стопки перед продажей.")
    local function group(name,order,keys)
        local args={}
        for i,k in ipairs(keys) do local opt=opts[k];opt.order=i;opt.width="full";args[k]=opt end
        return {type="group",inline=true,name=name,order=order,args=args}
    end
    return {
        sale=group(T("How to sell","Как продавать"),10,{"manualOnly","confirm","limit12","preview","safety","auto"}),
        shortcut=group(T("Mark items using a shortcut","Как помечать предметы"),20,{"currentBinding","assignBinding","resetBinding","bindHelp","manualHelp"}),
        marks=group(T("Sale and keep lists","Списки: продать / не продавать"),30,{"addSell","removeSell","addKeep","removeKeep"}),
    }
end
