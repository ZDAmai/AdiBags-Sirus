-- Shared read-only predicates for quick search and configurable category rules.
local addonName, addon = ...
local ru = GetLocale()=='ruRU'
local function T(en,ruText) return ru and ruText or en end
function addon.SirusNormalize(text)
    text=tostring(text or ''):lower()
    text=text:gsub('[\208-\209][\128-\191]',function(c)
        local a,b=c:byte(1,2)
        if a==208 and b>=144 and b<=159 then return string.char(208,b+32) end
        if a==208 and b>=160 and b<=175 then return string.char(209,b-32) end
        if a==208 and b==129 then return 'е' end
        return c
    end)
    return (text:gsub('ё','е'))
end
local norm=addon.SirusNormalize
local function contains(text,part) return norm(text):find(norm(part),1,true)~=nil end
local function field(s) return type(s)=='string' and s:match('^%s*(.-)%s*$') or '' end
local function words(text,hay)
    for word in norm(text):gmatch('%S+') do if not contains(hay,word) then return false end end
    return true
end
local function number(v)
    v=tonumber(v)
    return v and v>=0 and v<math.huge and v or nil
end
local function gold(v)
    if type(v)=='string' then v=v:gsub(',','.') end
    local n=number(v)
    if n then return math.floor(n*10000+.5) end
end
local function truth(v) return v and v~=0 end
local function status(slot,cache)
    local k=slot.slotId or tostring(slot.bag)..':'..tostring(slot.slot)
    cache.binding=cache.binding or {}
    if cache.binding[k]==nil then
        cache.binding[k]=addon.GetSirusTradeStatus and addon:GetSirusTradeStatus(slot.bag,slot.slot,slot.link) or 'unknown'
    end
    return cache.binding[k]
end
local function isQuest(slot)
    local q=addon.BI['Quest']
    if q and (slot.class==q or slot.subclass==q) then return true end
    if GetContainerItemQuestInfo then
        local ok,a,b=pcall(GetContainerItemQuestInfo,slot.bag,slot.slot)
        return ok and (truth(a) or truth(b)) or false
    end
    return false
end
local function module(name) return addon:GetModule(name,true) end
local function marked(slot,which)
    if which=='auction' then
        local m=module('SirusAuctionQueue')
        return m and m.IsMarkedSlot and m:IsMarkedSlot(slot.bag,slot.slot,slot.itemId)
    elseif which=='sale' then
        local m=module('SirusVendor')
        return m and m.GetCandidate and slot.bag>=0 and slot.bag<=4 and m:GetCandidate(slot.bag,slot.slot)~=nil
    elseif which=='favorite' then
        local m=module('SirusFavorites')
        return m and m.db and m.db.profile.items[slot.itemId]
    end
end
local types={
    equipment=T('Equipment','Экипировка'), weapon=T('Weapons','Оружие'), armor=T('Armor','Доспехи'),
    consumable=T('Consumables','Расходники'), potion=T('Potions','Зелья'), elixir=T('Elixirs and flasks','Эликсиры и настои'), food=T('Food and drink','Еда и напитки'), bandage=T('Bandages','Бинты'), enhancement=T('Item enhancements','Улучшения предметов'), craft=T('Crafting materials','Ремесло'), recipe=T('Recipes','Рецепты'),
    gem=T('Gems','Самоцветы'), glyph=T('Glyphs','Символы'), quest=T('Quest items','Квестовые'),
    junk=T('Poor quality','Серые предметы'), auction=T('Marked for auction','На аукцион'),
    sale=T('Eligible vendor sale','На продажу торговцу'), favorite=T('Favorites','Избранное'),
}
addon.SirusRuleTypes=types
function addon:SirusMatchesType(slot,kind)
    local BI=addon.BI
    if kind=='equipment' then return slot.class==BI['Weapon'] or slot.class==BI['Armor']
    elseif kind=='weapon' then return slot.class==BI['Weapon']
    elseif kind=='armor' then return slot.class==BI['Armor']
    elseif kind=='consumable' then return slot.class==BI['Consumable']
    elseif kind=='potion' then return slot.class==BI['Consumable'] and slot.subclass==BI['Potion']
    elseif kind=='elixir' then return slot.class==BI['Consumable'] and (slot.subclass==BI['Elixir'] or slot.subclass==BI['Flask'])
    elseif kind=='food' then return slot.class==BI['Consumable'] and (slot.subclass==BI['Food & Drink'] or slot.subclass==BI['Food'])
    elseif kind=='bandage' then return slot.class==BI['Consumable'] and slot.subclass==BI['Bandage']
    elseif kind=='enhancement' then return slot.subclass==BI['Item Enhancement'] and slot.subclass~=nil
    elseif kind=='craft' then return slot.class==BI['Trade Goods']
    elseif kind=='recipe' then return slot.class==BI['Recipe']
    elseif kind=='gem' then return slot.class==BI['Gem']
    elseif kind=='glyph' then return slot.class==BI['Glyph']
    elseif kind=='quest' then return isQuest(slot)
    elseif kind=='junk' then return slot.quality==0
    elseif kind=='auction' or kind=='sale' or kind=='favorite' then return marked(slot,kind)
    end
    return not kind or kind=='any'
end

function addon:SirusMatchesRule(slot,r,cache)
    if not slot or not slot.itemId or not r then return false end
    cache=cache or {}
    if r.scope=='bags' and slot.isBank or r.scope=='bank' and not slot.isBank then return false end
    if r.kind and r.kind~='any' and not self:SirusMatchesType(slot,r.kind) then return false end
    if field(r.name)~='' and (not slot.name or not words(r.name,slot.name)) then return false end
    if field(r.id)~='' and tonumber(r.id)~=slot.itemId then return false end
    if field(r.class)~='' and not words(r.class,(slot.class or '')..' '..(slot.subclass or '')) then return false end
    if r.equip and r.equip~='any' and slot.equipSlot~=r.equip then return false end
    if r.equipGroup and r.equipGroup~='any' and (not self.SirusMatchesEquipGroup or not self:SirusMatchesEquipGroup(slot,r.equipGroup)) then return false end
    if r.armorType and r.armorType~='any' and (not self.SirusMatchesArmorType or not self:SirusMatchesArmorType(slot,r.armorType)) then return false end
    if r.statKey and r.statKey~='any' then
        local stat=self.GetSirusStatValue and self:GetSirusStatValue(slot.link,r.statKey,cache)
        if not stat or stat<math.max(1,number(r.minStat) or 1) then return false end
    end
    local q=number(r.minQuality)
    if q and (not number(slot.quality) or slot.quality<q) then return false end
    q=number(r.maxQuality)
    if q and (not number(slot.quality) or slot.quality>q) then return false end
    local low,high=number(r.minLevel),number(r.maxLevel)
    if low and (not number(slot.iLevel) or slot.iLevel<low) then return false end
    if high and (not number(slot.iLevel) or slot.iLevel>high) then return false end
    local minCount=number(r.minCount)
    if minCount and (not number(slot.count) or slot.count<minCount) then return false end
    if r.binding and r.binding~='any' and r.binding~=status(slot,cache) then return false end
    low,high=gold(r.minPrice),gold(r.maxPrice)
    if low or high then
        local price
        if r.priceSource=='auction' then
            if status(slot,cache)~='tradeable' then return false end
            cache.prices=cache.prices or {}
            price=addon.GetSirusAuctionPrice and addon:GetSirusAuctionPrice(slot.link,cache.prices)
        else price=slot.vendorPrice end
        if not number(price) or (r.priceSource=='auction' and price<=0) then return false end
        if low and price<low or high and price>high then return false end
    end
    return true
end

local mod=addon:RegisterFilter('SirusRules',92,'AceEvent-3.0','AceTimer-3.0')
mod.uiName=T('Custom rules','Правила категорий')
mod.uiDesc=T('First matching enabled rule wins. Explicit marks, new items, favorites and manual categories have higher priority by default. Rules only group items; they never sell anything.','Первое подходящее включённое правило определяет категорию. По умолчанию новые вещи, избранное, ручные категории и явные метки имеют более высокий приоритет. Правила только группируют вещи и ничего не продают.')
local selected
local currentCache={}
local initialized=false
local function rules() return mod.db and mod.db.profile.rules end
local function rule() return rules() and rules()[selected or 0] end
local function active(r)
    return r and r.enabled and field(r.title)~='' and (
        field(r.name)~='' or field(r.id)~='' or field(r.class)~='' or (r.kind and r.kind~='any') or
        (r.binding and r.binding~='any') or (r.equip and r.equip~='any') or
        (r.equipGroup and r.equipGroup~='any') or (r.armorType and r.armorType~='any') or (r.statKey and r.statKey~='any') or
        number(r.minQuality) or number(r.maxQuality) or number(r.minLevel) or number(r.maxLevel) or
        number(r.minCount) or gold(r.minPrice) or gold(r.maxPrice))
end
function mod:OnInitialize()
    self.db=addon.db:RegisterNamespace('SirusRules',{profile={rules={}}})
end
function mod:OnEnable()
    self:RegisterMessage('AdiBags_PreFilter','ResetCache')
    self:RegisterMessage('AdiBags_AuctionPricesChanged','QueuePrices')
    initialized=true
    addon.filterProto.OnEnable(self)
end
function mod:OnDisable()
    initialized=false
    self:CancelAllTimers()
    self.priceTimer=nil
    addon.filterProto.OnDisable(self)
end
function mod:ResetCache() currentCache={} end
function mod:QueuePrices()
    for _,r in ipairs(rules() or {}) do
        if active(r) and r.priceSource=='auction' and (gold(r.minPrice) or gold(r.maxPrice)) then
            if not self.priceTimer then self.priceTimer=self:ScheduleTimer('PricesChanged',.75) end
            return
        end
    end
end
function mod:PricesChanged()
    self.priceTimer=nil
    if initialized then self:Changed() end
end
function mod:Filter(slot)
    for _,r in ipairs(rules() or {}) do
        if active(r) and addon:SirusMatchesRule(slot,r,currentCache) then return r.title,r.title end
    end
end
function mod:Changed()
    self:ResetCache()
    self:SendMessage('AdiBags_FiltersChanged',true)
end
local function notify()
    mod:Changed()
    local lib=LibStub('AceConfigRegistry-3.0',true)
    if lib then lib:NotifyChange(addonName) end
end
local function editable() return not InCombatLockdown() end
local function titleValid(v)
    v=field(v)
    return v~='' and #v<=80 and not v:find('[#|\r\n]') or T('Enter a category name (no # or |).','Введите название категории (без # и |).')
end
local function values()
    local t={}
    for i,r in ipairs(rules() or {}) do t[i]=i..'. '..r.title..(active(r) and '' or T(' (inactive)',' (неактивно)')) end
    return t
end
local function set(k,v)
    local r=rule()
    if r and editable() then r[k]=v; notify() end
end
local function textInput(key,name,order,validate)
    return {type='input',name=name,order=order,disabled=function() return not rule() or not editable() end,
        get=function() return tostring(rule() and rule()[key] or '') end,
        set=function(_,v) set(key,field(v)) end,validate=validate and function(_,v) return validate(v) end or nil}
end
local function selection(key,name,order,choices)
    return {type='select',name=name,order=order,values=choices,disabled=function() return not rule() or not editable() end,
        get=function() return rule() and rule()[key] or 'any' end,set=function(_,v) set(key,v) end}
end
local function validInt(v)
    if v=='' then return true end
    local n=number(v)
    return n and n==math.floor(n) or T('Enter a nonnegative integer.','Введите целое неотрицательное число.')
end
local function validGold(v)
    return v=='' or gold(v)~=nil or T('Enter gold, for example 12.5.','Введите цену в золотых, например 12,5.')
end
function mod:GetOptions()
    local kinds={any=T('Any','Любой')}
    for k,v in pairs(types) do kinds[k]=v end
    local eq={any=T('Any','Любая'),INVTYPE_HEAD=T('Head','Голова'),INVTYPE_CHEST=T('Chest','Грудь'),INVTYPE_ROBE=T('Robe','Мантия'),INVTYPE_FINGER=T('Ring','Кольцо'),INVTYPE_TRINKET=T('Trinket','Аксессуар'),INVTYPE_WEAPON=T('One-hand','Одноручное'),INVTYPE_2HWEAPON=T('Two-hand','Двуручное'),INVTYPE_WEAPONMAINHAND=T('Main hand','Правая рука'),INVTYPE_WEAPONOFFHAND=T('Off hand','Левая рука'),INVTYPE_SHIELD=T('Shield','Щит'),INVTYPE_RANGED=T('Ranged','Дальнее'),INVTYPE_LEGS=T('Legs','Ноги'),INVTYPE_FEET=T('Feet','Ступни'),INVTYPE_HAND=T('Hands','Кисти'),INVTYPE_SHOULDER=T('Shoulders','Плечи'),INVTYPE_WRIST=T('Wrist','Запястья'),INVTYPE_WAIST=T('Waist','Пояс'),INVTYPE_CLOAK=T('Back','Спина'),INVTYPE_NECK=T('Neck','Шея')}
    local function choices(source)
        local t={any=T('Any','Любая')}
        for k,v in pairs(source or {}) do t[k]=v end
        return t
    end
    local function move(delta) return function()
        local list=rules();local i=selected
        if editable() and i and list[i] and list[i+delta] then list[i],list[i+delta]=list[i+delta],list[i];selected=i+delta;notify() end
    end end
    local opts = {
        create={type='input',order=10,name=T('Create category rule','Создать правило категории'),get=function() return '' end,validate=function(_,v) return titleValid(v) end,set=function(_,v)
            if not editable() or titleValid(v)~=true then return end
            local list=rules();list[#list+1]={title=field(v),enabled=false,scope='any',priceSource='vendor'}
            selected=#list;notify()
        end},
        select={type='select',order=12,name=T('Edit rule','Редактировать правило'),values=values,get=function() return selected end,set=function(_,v) selected=v;LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName) end},
        up={type='execute',order=13,name=T('Move up','Выше'),func=move(-1),disabled=function() return not editable() or not selected or selected<=1 end},
        down={type='execute',order=14,name=T('Move down','Ниже'),func=move(1),disabled=function() return not editable() or not selected or not rules() or selected>=#rules() end},
        remove={type='execute',order=15,name=T('Delete rule','Удалить правило'),disabled=function() return not editable() or not rule() end,func=function()
            if editable() and rule() then table.remove(rules(),selected);selected=nil;notify() end
        end,confirm=true},
        title=textInput('title',T('Category name','Название категории'),20,titleValid),
        enabled={type='toggle',order=21,name=T('Enable rule','Включить правило'),disabled=function() return not rule() or not editable() end,get=function() return rule() and rule().enabled or false end,set=function(_,v) set('enabled',v) end},
        note={type='description',order=22,name=T('Conditions are combined with AND. Blank means no restriction. Empty rules do not match. Prices are per item.','Условия объединяются через «И». Пустое поле не ограничивает выбор. Правило без условий не действует. Цены за штуку.')},
        scope=selection('scope',T('Location','Где применять'),23,{any=T('Bags and bank','Сумки и банк'),bags=T('Bags only','Только сумки'),bank=T('Bank only','Только банк')}),
        kind=selection('kind',T('Item group','Тип предмета'),24,kinds),
        name=textInput('name',T('Name contains','Слова в названии'),25),
        id=textInput('id',T('Item ID','ID предмета'),26,validInt),
        class=textInput('class',T('Class / subclass contains','Тип / подтип содержит'),27),
        equip=selection('equip',T('Equipment slot','Ячейка экипировки'),28,eq),
        equipGroup=selection('equipGroup',T('Equipment group','Группа экипировки'),28.2,choices(addon.SirusEquipGroups)),
        armorType=selection('armorType',T('Armor type','Тип брони'),28.4,choices(addon.SirusArmorTypes)),
        statKey=selection('statKey',T('Required stat','Характеристика'),28.6,choices(addon.SirusStatNames)),
        minStat=textInput('minStat',T('Stat amount from (choose stat above)','Значение характеристики от (выберите выше)'),28.8,validInt),
        minQuality=textInput('minQuality',T('Minimum quality (0–7)','Качество от (0–7)'),30,validInt),
        maxQuality=textInput('maxQuality',T('Maximum quality','Качество до'),31,validInt),
        minLevel=textInput('minLevel',T('Item level from','Уровень предмета от'),32,validInt),
        maxLevel=textInput('maxLevel',T('Item level to','Уровень предмета до'),33,validInt),
        minCount=textInput('minCount',T('Minimum physical stack','Количество в физической стопке от'),34,validInt),
        binding=selection('binding',T('Binding','Привязка'),35,{any=T('Any','Любая'),tradeable=T('Tradeable','Можно передать'),bound=T('Bound / quest','Привязанные / квестовые')}),
        priceSource=selection('priceSource',T('Price source','Источник цены'),36,{vendor=T('Vendor','Торговец'),auction=T('Auction','Аукцион')}),
        minPrice=textInput('minPrice',T('Minimum price (gold)','Цена от (зол.)'),37,validGold),
        maxPrice=textInput('maxPrice',T('Maximum price (gold)','Цена до (зол.)'),38,validGold),
    }
    local qualities = {any=T("Any", "Любое"),["0"]=T("Poor (gray)","Серое"),["1"]=T("Common (white)","Белое"),["2"]=T("Uncommon (green)","Зелёное"),["3"]=T("Rare (blue)","Синее"),["4"]=T("Epic (purple)","Фиолетовое"),["5"]=T("Legendary (orange)","Оранжевое"),["6"]=T("Artifact","Артефакт"),["7"]=T("Heirloom","Наследуемое")}
    local function quality(key, name, order)
        return {type="select", name=name, order=order, width="full",
            values=function()
                local t={};for k,v in pairs(qualities) do t[k]=v end
                local existing=rule() and tostring(rule()[key] or "")
                if existing and existing~="" and not t[existing] then t[existing]=T("Existing quality: ","Сохранённое качество: ")..existing end
                return t
            end,
            get=function() local v=rule() and tostring(rule()[key] or ""); return v and v~="" and v or "any" end,
            set=function(_,v) set(key,v=="any" and "" or v) end,
            disabled=function() return not rule() or not editable() end}
    end
    opts.minQuality=quality("minQuality",T("Minimum rarity","Качество не ниже"),30)
    opts.maxQuality=quality("maxQuality",T("Maximum rarity","Качество не выше"),31)
    opts.minStat.disabled=function()
        local r=rule();return not r or not editable() or not r.statKey or r.statKey=="any"
    end
    opts.minStat.desc=T("Select a required stat above first.","Сначала выбери характеристику выше.")
    opts.priceSource.get=function() local r=rule(); return r and r.priceSource or 'vendor' end
    opts.priceSource.disabled=function()
        local r=rule();return not r or not editable() or not (gold(r.minPrice) or gold(r.maxPrice))
    end
    opts.priceSource.desc=T("Used only when a minimum or maximum price is entered.","Работает, только когда указана минимальная или максимальная цена.")
    local function group(name, order, keys)
        local args={}
        for i,key in ipairs(keys) do
            local opt=opts[key];opts[key]=nil;opt.order=i;opt.width="full";args[key]=opt
        end
        return {type="group",inline=true,name=name,order=order,args=args}
    end
    return {
        manage=group(T("1. Choose or create a rule","1. Выбери или создай правило"),10,{"create","select","up","down","remove","title","enabled","note"}),
        match=group(T("2. What belongs in the category","2. Какие предметы сюда попадут"),20,{"scope","kind","name","id","class","minQuality","maxQuality","minLevel","maxLevel","minCount","binding"}),
        gear=group(T("3. Equipment and stats (optional)","3. Экипировка и характеристики (необязательно)"),30,{"equip","equipGroup","armorType","statKey","minStat"}),
        prices=group(T("4. Price limits (optional)","4. Ограничения по цене (необязательно)"),40,{"minPrice","maxPrice","priceSource"}),
    }
end
