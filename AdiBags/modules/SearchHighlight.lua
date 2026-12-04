--[[
AdiBags - Adirelle's bag addon.
Copyright 2010-2011 Adirelle (adirelle@tagada-team.net)
All rights reserved.
--]]

if select(4, GetBuildInfo()) == 40300 then
	-- Client 4.3: integrated search box
	return
end

local addonName, addon = ...
local L = addon.L

--<GLOBALS
local _G = _G
local CreateFrame = _G.CreateFrame
local GetItemInfo = _G.GetItemInfo
--GLOBALS>

local overlays=setmetatable({},{__mode="k"})
local widgets={}
local mod = addon:NewModule('SearchHighlight', 'AceEvent-3.0','AceTimer-3.0')
local ru=GetLocale()=="ruRU"
local function T(en,r) return ru and r or en end
mod.uiName = L['Item search']
mod.uiDesc = T('Search by name, stats, equipment or duplicates. Highlight or show matching items.','Поиск по названию, характеристикам, экипировке и дубликатам. Подсветка или только найденные предметы.')
local qualities={ [0]=T('Poor','Серое'),[1]=T('Common','Обычное'),[2]=T('Uncommon','Необычное'),[3]=T('Rare','Редкое'),[4]=T('Epic','Эпическое'),[5]=T('Legendary','Легендарное'),[6]=T('Artifact','Артефакт'),[7]=T('Heirloom','Наследуемое')}
local menu
local function normalize(text)
    if addon.SirusNormalize then return addon.SirusNormalize(text) end
    text=(text or ''):lower()
    text=text:gsub('[\208-\209][\128-\191]',function(c)
        local a,b=c:byte(1,2)
        if a==208 and b>=144 and b<=159 then return string.char(208,b+32) end
        if a==208 and b>=160 and b<=175 then return string.char(209,b-32) end
        if a==208 and b==129 then return 'е' end
        return c
    end)
    return (text:gsub('ё','е'))
end
local function safeToLayout() return not InCombatLockdown() and not GetCursorInfo() and not addon.globalLock end
local function clearOverlay(button)
    local o=overlays[button]; if o then o:Hide() end
end
local function clearFrame(frame)
    frame.sirusSearchView=false
    for _,section in pairs(frame.sections or {}) do
        section.sirusSearchCount=nil
        for b in pairs(section.buttons) do b.sirusSearchHidden=nil end
        section:SetDirtyLevel(2)
    end
end
function mod:OnEnable()
    self:RegisterMessage('AdiBags_UpdateButton','UpdateButton')
    self:RegisterMessage('AdiBags_PostContentUpdate','ContentUpdated')
    self:RegisterMessage('AdiBags_LayoutChanged','LayoutChanged')
    self:RegisterMessage('AdiBags_AuctionPricesChanged','PriceChanged')
    self:RegisterEvent('PLAYER_REGEN_ENABLED','RefreshVisible')
    self:RegisterEvent('PLAYER_REGEN_DISABLED','CombatStarted')
    self:RegisterEvent('PLAYER_EQUIPMENT_CHANGED','EquipmentChanged')
    self:RegisterEvent('PLAYER_LEVEL_UP','EquipmentChanged')
    pcall(self.RegisterEvent,self,'GET_ITEM_INFO_RECEIVED','EquipmentChanged')
    addon:HookBagFrameCreation(self,'OnBagFrameCreated')
    for _,widget in pairs(widgets) do widget:Show() end
    self:SendMessage('AdiBags_UpdateAllButtons')
end
function mod:OnDisable()
    self:CancelAllTimers()
    self.priceTimer=nil
    for _,w in pairs(widgets) do w.searchTimer=nil end
    for _,o in pairs(overlays) do o:Hide() end
    for _,w in pairs(widgets) do
        w:Hide()
        local f=w.sirusFrame
        if safeToLayout() then
            clearFrame(f);f.forceLayout=true
            if f:IsVisible() then f:LayoutSections(-1) end
        else f.sirusPendingSearch=true end
    end
    self:SendMessage('AdiBags_UpdateAllButtons')
end
local function hasQuickFilter(w)
    local q=w.quick
    return q and (q.kind or q.binding or q.minQuality~=nil or q.maxQuality~=nil
        or q.minLevel or q.minPrice or q.maxPrice or q.equipGroup or q.armorType or q.levelReady or q.comparison or q.statKey or q.duplicates)
end
local function hasFilter(w)
    return (w:GetText() or ''):match('%S')~=nil or hasQuickFilter(w)
end
local function updateControls(w)
    if w.clearButton then
        if hasFilter(w) then w.clearButton:Show() else w.clearButton:Hide() end
    end
    local quick=hasQuickFilter(w)
    if w.filterButton then w.filterButton:SetText(quick and T('F*','Ф*') or T('F','Ф')) end
    if w.hint then
        w.hint:SetText(quick and T('Filters active','Фильтры включены') or T('Search items...','Поиск предметов...'))
        if w:GetText()=='' then w.hint:Show() else w.hint:Hide() end
    end
end
local function reset(w)
    w.quick={}
    w:SetText('')
    w:ClearFocus()
    mod:Apply(w)
end
local function SearchEditBox_OnTextChanged(w)
    updateControls(w)
    mod:QueueApply(w)
end
local function SearchEditBox_OnEnterPressed(w) w:ClearFocus(); mod:Apply(w) end
local function SearchEditBox_OnEscapePressed(w) reset(w) end
-- Parse once per search pass; name words and stat terms are combined with AND.
local function parseText(text)
    text=text or ''
    local id=text:match('item:(%d+)')
    if id then return {id=tonumber(id),words={},stats={}} end
    local q={words={},stats={}}
    for word in normalize(text):gmatch('%S+') do
        local name,value=word:match('^([^:]+):(%d+)$')
        if not name then name,value=word:match('^([^>=]+)>=(%d+)$') end
        local key=name and addon.SirusStatAlias and addon:SirusStatAlias(name)
        local n=tonumber(value)
        if key and n and n>0 and n<math.huge then q.stats[#q.stats+1]={key=key,min=n}
        else q.words[#q.words+1]=word end
    end
    return q
end
local function matchText(w,slot,cache)
    if not slot or not slot.itemId then return false end
    cache.query=cache.query or parseText(w:GetText())
    local q=cache.query
    if q.id then return q.id==slot.itemId end
    local hay=normalize(slot.name or GetItemInfo(slot.link or slot.itemId) or '')
    for _,word in ipairs(q.words) do if not hay:find(word,1,true) then return false end end
    for _,condition in ipairs(q.stats) do
        local value=addon:GetSirusStatValue(slot.link,condition.key,cache)
        if not value or value<condition.min then return false end
    end
    return true
end
local function match(w,slot,cache)
    if not matchText(w,slot,cache) then return false end
    local q=w.quick
    if not q or not next(q) then return true end
    if not addon:SirusMatchesRule(slot,q,cache) then return false end
    if q.levelReady and not addon:SirusMeetsRequiredLevel(slot) then return false end
    if q.comparison then
        local _,state=addon:GetSirusGearComparison(slot.link,cache)
        if state~=q.comparison then return false end
    end
    if q.duplicates then
        cache.duplicates=cache.duplicates or addon:SirusDuplicateIndex(w.sirusFrame)
        if not addon:SirusMatchesDuplicate(slot,q.duplicates,cache.duplicates) then return false end
    end
    return true
end
local function menuFor(w,button)
    if not safeToLayout() then return end
    if not menu then menu=CreateFrame('Frame',addonName..'SirusSearchMenu',UIParent,'UIDropDownMenuTemplate') end
    local q=w.quick or {}; w.quick=q
    local function opt(text,key,value)
        return {text=text,checked=q[key]==value,keepShownOnClick=false,func=function()
            if q[key]==value then q[key]=nil else q[key]=value end
            mod:Apply(w)
        end}
    end
    local list={
        {text=T('Quick filters','Быстрые фильтры'),isTitle=true,notCheckable=true},
        {text=T('Show matches only','Только найденные'),checked=w.mode=='hide',func=function() w.mode=w.mode=='hide' and 'highlight' or 'hide';mod:Apply(w) end},
        {text=T('Clear all filters','Сбросить поиск и фильтры'),notCheckable=true,func=function() reset(w) end},
    }
    local types={}
    for _,k in ipairs({'equipment','weapon','armor','consumable','potion','elixir','food','bandage','enhancement','craft','recipe','gem','glyph','quest','junk','auction','sale','favorite'}) do
        types[#types+1]=opt(addon.SirusRuleTypes[k],'kind',k)
    end
    list[#list+1]={text=T('Item type','Тип предмета'),hasArrow=true,notCheckable=true,menuList=types}
    if addon.SirusEquipGroups then
        local equipment={}
        local slots={}
        for _,key in ipairs(addon.SirusEquipGroupOrder) do slots[#slots+1]=opt(addon.SirusEquipGroups[key],'equipGroup',key) end
        equipment[#equipment+1]={text=T('Equipment slot','Ячейка экипировки'),hasArrow=true,notCheckable=true,menuList=slots}
        local armor={}
        for _,key in ipairs({'cloth','leather','mail','plate'}) do armor[#armor+1]=opt(addon.SirusArmorTypes[key],'armorType',key) end
        equipment[#equipment+1]={text=T('Armor type','Тип брони'),hasArrow=true,notCheckable=true,menuList=armor}
        equipment[#equipment+1]=opt(T('Required level met','Подходит по требуемому уровню'),'levelReady',true)
        equipment[#equipment+1]={text=T('Compare item level','Сравнение уровня предмета'),hasArrow=true,notCheckable=true,menuList={
            opt(T('Higher than equipped','Выше надетого'),'comparison','higher'),
            opt(T('Equal to equipped','Равен надетому'),'comparison','equal'),
            opt(T('Lower than equipped','Ниже надетого'),'comparison','lower'),
            opt(T('Empty equipment slot','Свободная ячейка экипировки'),'comparison','empty')}}
        list[#list+1]={text=T('Equipment filters','Фильтры экипировки'),hasArrow=true,notCheckable=true,menuList=equipment}
        local core,other={},{}
        for i,key in ipairs(addon.SirusStatOrder) do
            local target=i<=10 and core or other
            target[#target+1]=opt(addon.SirusStatNames[key],'statKey',key)
        end
        local statMenu={
            {text=T('Base and damage stats','Основные и атакующие'),notCheckable=true,hasArrow=true,menuList=core},
            {text=T('Other stats','Другие характеристики'),notCheckable=true,hasArrow=true,menuList=other},
            {text=T('Search example: crit:20','Пример поиска: крит:20'),isTitle=true,notCheckable=true}
        }
        list[#list+1]={text=T('Contains stat','Есть характеристика'),hasArrow=true,notCheckable=true,menuList=statMenu}
        list[#list+1]={text=T('Duplicates','Дубликаты'),hasArrow=true,notCheckable=true,menuList={
            opt(T('Repeated equipment (same ID)','Повторяющаяся экипировка (ID)'),'duplicates','equipment'),
            opt(T('Multiple physical stacks','Несколько физических стопок'),'duplicates','stacks'),
            opt(T('More than one copy total','Несколько экземпляров всего'),'duplicates','copies')}}
    end
    local quality={}
    for n=0,7 do
        local n=n
        quality[#quality+1]={text=qualities[n],checked=q.minQuality==n and q.maxQuality==n,func=function()
            if q.minQuality==n and q.maxQuality==n then q.minQuality=nil;q.maxQuality=nil else q.minQuality=n;q.maxQuality=n end
            mod:Apply(w)
        end}
    end
    list[#list+1]={text=T('Quality','Качество'),hasArrow=true,notCheckable=true,menuList=quality}
    list[#list+1]={text=T('Binding','Привязка'),hasArrow=true,notCheckable=true,menuList={
        opt(T('Tradeable','Можно передать'),'binding','tradeable'),opt(T('Bound / quest','Привязанные / квестовые'),'binding','bound')}}
    local levels={}
    for _,n in ipairs({1,50,100,150,200,232,251,264,277,300}) do levels[#levels+1]=opt(T('From ','От ')..n,'minLevel',n) end
    levels[#levels+1]={text=T('Any level','Любой уровень'),notCheckable=true,func=function() q.minLevel=nil;mod:Apply(w) end}
    list[#list+1]={text=T('Item level','Уровень предмета'),hasArrow=true,notCheckable=true,menuList=levels}
    local prices={opt(T('Vendor','Торговец'),'priceSource','vendor'),opt(T('Auction','Аукцион'),'priceSource','auction')}
    for _,n in ipairs({1,5,10,50,100,500,1000}) do
        prices[#prices+1]=opt(T('From ','От ')..n..T(' gold',' зол.'),'minPrice',tostring(n))
    end
    prices[#prices+1]={text=T('Any price','Любая цена'),notCheckable=true,func=function() q.minPrice=nil;q.maxPrice=nil;q.priceSource=nil;mod:Apply(w) end}
    list[#list+1]={text=T('Price per item','Цена за штуку'),hasArrow=true,notCheckable=true,menuList=prices}
    if addon.OpenSirusSortMenu then
        list[#list+1]={text=T('Sort inventory','Сортировка инвентаря'),notCheckable=true,func=function() addon:OpenSirusSortMenu(button) end}
    end
    if addon.OpenSirusOrganizer then list[#list+1]={text=T('Category organizer','Редактор категорий'),notCheckable=true,func=function() addon:OpenSirusOrganizer(w.sirusFrame) end} end
    if addon.OpenSirusJournal then list[#list+1]={text=T('Session journal','Журнал сессии'),notCheckable=true,func=function() addon:OpenSirusJournal() end} end
    list[#list+1]={text=T('Custom category rules','Правила категорий'),notCheckable=true,func=function() addon:OpenOptions('filters','SirusRules') end}
    EasyMenu(list,menu,button,0,0,'MENU',2)
end
function mod:QueueApply(w)
    if not w.sirusFrame or not self:IsEnabled() then return end
    if w.searchTimer then self:CancelTimer(w.searchTimer,true) end
    w.searchTimer=self:ScheduleTimer(function()
        w.searchTimer=nil; self:Apply(w)
    end,.10)
end
function mod:Apply(w)
    if not w or not w.sirusFrame or not self:IsEnabled() then return end
    if w.searchTimer then self:CancelTimer(w.searchTimer,true);w.searchTimer=nil end
    updateControls(w)
    local f=w.sirusFrame
    w.sirusMatchBySlot=nil; w.sirusMatchByButton=nil
    if not f:IsVisible() then return end
    if not safeToLayout() then
        f.sirusPendingSearch=true
        if InCombatLockdown() then self:FlushPending(f) end
        self:SendMessage('AdiBags_UpdateAllButtons')
        return
    end
    self:PrepareView(f,true)
    if f.forceLayout then f:LayoutSections(-1) end
    self:SendMessage('AdiBags_UpdateAllButtons')
end
function mod:RefreshVisible()
    for _,w in pairs(widgets) do if w.sirusFrame:IsVisible() then self:Apply(w) end end
end
function mod:EquipmentChanged(event)
    for _,w in pairs(widgets) do
        local q=w.quick or {}
        if hasFilter(w) and (event=='GET_ITEM_INFO_RECEIVED' or q.comparison or q.levelReady) then
            w.sirusFrame.sirusSearchDirty=true
            w.sirusMatchBySlot=nil; w.sirusMatchByButton=nil
            if w.sirusFrame:IsVisible() then self:QueueApply(w) end
        end
    end
end
function mod:CombatStarted()
    for _,w in pairs(widgets) do
        local f=w.sirusFrame
        f.sirusPendingSearch=true
        if f:IsVisible() then self:FlushPending(f) end
    end
end
function mod:FlushPending(f)
    if GetCursorInfo() or addon.globalLock or not f:IsVisible() then return end
    if InCombatLockdown() then
        if f.sirusSearchView then
            clearFrame(f)
            f.sirusPendingSearch=nil
            f:LayoutSections(-1)
            f.sirusPendingSearch=nil; f.sirusSearchDirty=true
            local w=f.SirusSearch; if w then w.sirusMatchBySlot=nil; w.sirusMatchByButton=nil end
        else f.sirusPendingSearch=nil end
    else
        f.sirusPendingSearch=nil
        self:PrepareView(f,true)
        f:LayoutSections(-1)
        if self:IsEnabled() then self:SendMessage('AdiBags_UpdateAllButtons') end
    end
end
function mod:ContentUpdated(_,f)
    if f.SirusSearch then f.sirusSearchDirty=true; f.SirusSearch.sirusMatchBySlot=nil; f.SirusSearch.sirusMatchByButton=nil end
end
function mod:LayoutChanged()
    -- Data changes are picked up by Container:LayoutSections; do not recursively send layout messages.
end
function mod:PriceChanged()
    if self.priceTimer then return end
    for _,w in pairs(widgets) do
        if w.quick and (w.quick.minPrice or w.quick.maxPrice) and w.sirusFrame:IsVisible() then
            self.priceTimer=self:ScheduleTimer(function()
                self.priceTimer=nil
                for _,widget in pairs(widgets) do
                    if widget.quick and (widget.quick.minPrice or widget.quick.maxPrice) then self:Apply(widget) end
                end
            end,.75)
            return
        end
    end
end
function mod:PrepareView(frame,force)
    local w=frame.SirusSearch
    if not w then return end
    if not safeToLayout() then
        if InCombatLockdown() and not GetCursorInfo() and not addon.globalLock and frame.sirusSearchView then
            clearFrame(frame)
            frame.forceLayout=true
            frame.sirusSearchDirty=true
        end
        frame.sirusPendingSearch=true
        return
    end
    if not force and not frame.sirusSearchDirty and not frame.sirusPendingSearch then return end
    frame.sirusSearchDirty=nil;frame.sirusPendingSearch=nil
    local active=self:IsEnabled() and w:IsShown() and hasFilter(w)
    local hide=active and w.mode=='hide'
    local previous=frame.sirusSearchView
    frame.sirusSearchView=hide and true or false
    local count,units=0,0
    local cache={}
    local matchBySlot={}
    local matchByButton={}
    for _,section in pairs(frame.sections) do
        local shown=0
        local changed=previous~=frame.sirusSearchView
        for b in pairs(section.buttons) do
            local matches=false
            if active then
                for slotId,bag,slot in b:IterateSlots() do
                    local data=frame.content[bag] and frame.content[bag][slot]
                    local slotMatches=match(w,data,cache)
                    matchBySlot[slotId]=slotMatches and true or false
                    if slotMatches then
                        matches=true
                        units=units+(data.count or 0)
                    end
                end
                if matches then count=count+1 end
                matchByButton[b]=matches
            end
            local hidden=hide and not matches or nil
            if b.sirusSearchHidden~=hidden then b.sirusSearchHidden=hidden;changed=true end
            if not hidden then shown=shown+1 end
        end
        local n=hide and shown or nil
        if section.sirusSearchCount~=n then section.sirusSearchCount=n;changed=true end
        if changed then section:SetDirtyLevel(2);frame.forceLayout=true end
    end
    w.sirusMatchBySlot=active and matchBySlot or nil
    w.sirusMatchByButton=active and matchByButton or nil
    if active then w.sirusMatches=count else w.sirusMatches=nil end
    if w.result then
        w.result:SetText(active and tostring(count) or '')
        w.result:SetWidth(active and math.max(22,w.result:GetStringWidth()+4) or 1)
        w:SetTextInsets(14,active and (47+math.max(22,w.result:GetStringWidth()+4)) or 29,0,0)
    end
    w.sirusUnits=units
end
function mod:OnBagFrameCreated(bag)
	local frame = bag:GetFrame()
    if widgets[bag.bagName] then return end

	local searchEditBox = CreateFrame("EditBox", addonName.."SearchFrame"..bag.bagName, frame, "InputBoxTemplate")
	searchEditBox:SetSize(100, 18)
	searchEditBox:SetAutoFocus(false)
    searchEditBox:SetFrameLevel(frame.ClickReceiver:GetFrameLevel()+2)
	searchEditBox:SetPoint("TOPLEFT", frame, "TOPLEFT", 13, -frame:GetSirusSearchY())
	searchEditBox:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -13, -frame:GetSirusSearchY())
	searchEditBox:SetTextInsets(14, 20, 0, 0)
	searchEditBox:SetScript("OnEnterPressed", SearchEditBox_OnEnterPressed)
	searchEditBox:SetScript("OnEscapePressed", SearchEditBox_OnEscapePressed)
	searchEditBox:SetScript("OnTextChanged", SearchEditBox_OnTextChanged)
	widgets[bag.bagName] = searchEditBox
    searchEditBox.sirusFrame=frame
    searchEditBox.quick={}
    searchEditBox.mode="highlight"

	local searchIcon = searchEditBox:CreateTexture(nil, "OVERLAY")
	searchIcon:SetPoint("LEFT", 0, -2)
	searchIcon:SetSize(14, 14)
	searchIcon:SetTexture([[Interface\Common\UI-Searchbox-Icon]])
	searchIcon:SetVertexColor(0.6, 0.6, 0.6)

	local searchClearButton = CreateFrame("Button", nil, searchEditBox, "UIPanelButtonTemplate")
	searchClearButton:SetPoint("RIGHT",-24,0)
	searchClearButton:SetSize(20, 20)
	searchClearButton:SetText("X")
	searchClearButton:Hide()
	searchClearButton:SetScript('OnClick', function() SearchEditBox_OnEscapePressed(searchEditBox) end)

	searchEditBox.clearButton = searchClearButton
    local filter=CreateFrame('Button',nil,searchEditBox,'UIPanelButtonTemplate')
    filter:SetSize(24,20);filter:SetPoint('RIGHT');filter:SetText(T('F','Ф'))
    searchEditBox.filterButton=filter
    filter:SetScript('OnClick',function() menuFor(searchEditBox,filter) end)
    addon.SetupTooltip(filter,{T('Quick filters','Быстрые фильтры'),T('Equipment, stats, duplicates, quality and display mode.','Экипировка, характеристики, дубликаты, качество и режим отображения.')})
    local result=searchEditBox:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
    result:SetPoint('RIGHT',searchEditBox,'RIGHT',-47,0)
    result:SetText('');result:SetWidth(1);searchEditBox.result=result
    searchEditBox:SetTextInsets(14,29,0,0)

	addon.SetupTooltip(searchEditBox,function(_,tip)
        tip:AddLine(T('Item search','Поиск предметов'))
        tip:AddLine(T('Enter a name, several words or an item link.','Введите название, несколько слов или ссылку предмета.'),1,1,1)
        if addon.SirusStatNames then
            tip:AddLine(T('Stats: crit:20 stamina:50 (minimum values).','Характеристики: сила:20 крит:30 (от указанного значения).'),.8,.8,.8,true)
            tip:AddLine(T('Combine with a name, e.g. sword crit:10.','Можно вместе с названием: меч крит:10.'),.8,.8,.8,true)
        end
        if searchEditBox.quick and next(searchEditBox.quick) then tip:AddLine(T('Quick filters are active. X resets all.','Активны быстрые фильтры. X сбрасывает всё.'),.9,.8,.3) end
        if searchEditBox.sirusMatches then tip:AddLine(T('Found stacks: ','Найдено ячеек: ')..searchEditBox.sirusMatches..T(', items: ',', предметов: ')..searchEditBox.sirusUnits) end
    end,"ANCHOR_TOPLEFT",0,8)

	frame.SirusSearch = searchEditBox
    local hint = searchEditBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 18, 0)
    hint:SetPoint("RIGHT",searchEditBox,"RIGHT",-29,0)
    hint:SetJustifyH("LEFT")
    hint:SetText(GetLocale() == "ruRU" and "Поиск предметов..." or "Search items...")
    searchEditBox.hint=hint
    updateControls(searchEditBox)
    searchEditBox:HookScript("OnShow", function() frame:UpdateSirusChrome() end)
    searchEditBox:HookScript("OnHide", function() frame:UpdateSirusChrome() end)
    frame:UpdateSirusChrome()
end

function mod:UpdateButton(event,button)
    local f=button.container
    local w=f and f.SirusSearch
    local overlay=overlays[button]
    local active=w and w:IsShown() and hasFilter(w)
    local ok=true
    if active and button.itemId then
        local visual=button.GetStack and button:GetStack() or button
        local cached=w.sirusMatchByButton and w.sirusMatchByButton[visual]
        if cached~=nil then ok=cached
        elseif visual.IterateSlots and f.content then
            ok=false
            local cache={}
            for slotId,bag,slot in visual:IterateSlots() do
                local data=f.content[bag] and f.content[bag][slot]
                local slotMatch=w.sirusMatchBySlot and w.sirusMatchBySlot[slotId]
                if slotMatch==nil then slotMatch=match(w,data,cache) end
                if slotMatch then ok=true;break end
            end
        else
            local data=f.content and f.content[button.bag] and f.content[button.bag][button.slot]
            if data then ok=match(w,data,{})
            else ok=match(w,{itemId=button.itemId,link=button.itemLink,name=GetItemInfo(button.itemLink or button.itemId)}, {}) end
        end
    end
    if active and button.itemId and not ok then
        if not overlay then
            overlay=button:CreateTexture(nil,'OVERLAY')
            overlay:SetAllPoints(button.IconTexture);overlay:SetTexture(0,0,0,.72)
            overlays[button]=overlay
        end
        overlay:Show()
    elseif overlay then overlay:Hide() end
end
