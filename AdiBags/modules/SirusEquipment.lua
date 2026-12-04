-- Read-only equipment comparison, duplicate detection and stat predicates.
-- Actual equipping, class restrictions, gems, enchants and build suitability are not inferred.
local addonName,addon=...
local ru=GetLocale()=='ruRU'
local function T(en,r) return ru and r or en end
local function positive(v) return type(v)=='number' and v>0 and v<math.huge end
local function safe(fn,...)
    if type(fn)~='function' then return end
    local ok,a,b,c,d,e,f,g,h,i=pcall(fn,...)
    if ok then return a,b,c,d,e,f,g,h,i end
end
-- Compare comparable equipment slots, never choose or equip an item automatically.
local groups={
    head={INVTYPE_HEAD=true}, neck={INVTYPE_NECK=true}, shoulder={INVTYPE_SHOULDER=true},
    chest={INVTYPE_CHEST=true,INVTYPE_ROBE=true}, waist={INVTYPE_WAIST=true}, legs={INVTYPE_LEGS=true},
    feet={INVTYPE_FEET=true}, wrist={INVTYPE_WRIST=true}, hands={INVTYPE_HAND=true},
    back={INVTYPE_CLOAK=true}, ring={INVTYPE_FINGER=true}, trinket={INVTYPE_TRINKET=true},
    onehand={INVTYPE_WEAPON=true,INVTYPE_WEAPONMAINHAND=true,INVTYPE_WEAPONOFFHAND=true},
    twohand={INVTYPE_2HWEAPON=true}, offhand={INVTYPE_SHIELD=true,INVTYPE_HOLDABLE=true},
    ranged={INVTYPE_RANGED=true,INVTYPE_RANGEDRIGHT=true,INVTYPE_THROWN=true,INVTYPE_RELIC=true},
}
addon.SirusEquipGroups={
    head=T('Head','Голова'),neck=T('Neck','Шея'),shoulder=T('Shoulders','Плечи'),
    chest=T('Chest / robe','Грудь / мантия'),waist=T('Waist','Пояс'),legs=T('Legs','Ноги'),
    feet=T('Feet','Ступни'),wrist=T('Wrists','Запястья'),hands=T('Hands','Кисти'),back=T('Back','Спина'),
    ring=T('Rings','Кольца'),trinket=T('Trinkets','Аксессуары'),onehand=T('One-hand weapons','Одноручное оружие'),
    twohand=T('Two-hand weapons','Двуручное оружие'),offhand=T('Shields / held in off-hand','Щиты / предметы левой руки'),ranged=T('Ranged / relic','Дальний бой / реликвии')
}
addon.SirusEquipGroupOrder={'head','neck','shoulder','chest','waist','legs','feet','wrist','hands','back','ring','trinket','onehand','twohand','offhand','ranged'}
local armor={
    cloth={'Cloth','Ткань'},leather={'Leather','Кожа'},mail={'Mail','Кольчуга'},plate={'Plate','Латы'}
}
addon.SirusArmorTypes={}
for k,v in pairs(armor) do addon.SirusArmorTypes[k]=T(v[1],v[2]) end
function addon:SirusMatchesEquipGroup(slot,group)
    return groups[group] and groups[group][slot.equipSlot] or false
end
function addon:SirusMatchesArmorType(slot,kind)
    local names=armor[kind]
    if not names or slot.class~=self.BI['Armor'] or not slot.subclass then return false end
    local sub=self.SirusNormalize(slot.subclass)
    return sub==self.SirusNormalize(names[1]) or sub==self.SirusNormalize(names[2]) or sub==self.SirusNormalize(self.BI[names[1]])
end
local locations={
    INVTYPE_HEAD={1},INVTYPE_NECK={2},INVTYPE_SHOULDER={3},INVTYPE_CHEST={5},INVTYPE_ROBE={5},
    INVTYPE_WAIST={6},INVTYPE_LEGS={7},INVTYPE_FEET={8},INVTYPE_WRIST={9},INVTYPE_HAND={10},
    INVTYPE_FINGER={11,12},INVTYPE_TRINKET={13,14},INVTYPE_CLOAK={15},
    INVTYPE_WEAPON={16},INVTYPE_WEAPONMAINHAND={16},INVTYPE_WEAPONOFFHAND={17},
    INVTYPE_SHIELD={17},INVTYPE_HOLDABLE={17},INVTYPE_2HWEAPON={16},
    INVTYPE_RANGED={18},INVTYPE_RANGEDRIGHT={18},INVTYPE_THROWN={18},INVTYPE_RELIC={18}
}
local function compatible(a,b)
    if a==b then return true end
    if groups.chest[a] and groups.chest[b] then return true end
    if groups.onehand[a] and groups.onehand[b] then return true end
    if (a=='INVTYPE_RANGED' or a=='INVTYPE_RANGEDRIGHT') and (b=='INVTYPE_RANGED' or b=='INVTYPE_RANGEDRIGHT') then return true end
    return false
end
local function gearInfo(link,cache)
    if not link then return end
    cache.gear=cache.gear or {}
    if cache.gear[link]~=nil then return cache.gear[link] or nil end
    local name,_,_,level,req,_,_,_,loc=safe(GetItemInfo,link)
    if not name or not positive(level) or not locations[loc] then cache.gear[link]=false; return end
    local lib=LibStub and LibStub('LibItemUpgradeInfo-1.0',true)
    local upgraded=lib and safe(lib.GetUpgradedItemLevel,lib,link)
    if positive(upgraded) then level=upgraded end
    local info={level=level,loc=loc,req=req}
    cache.gear[link]=info
    return info
end
function addon:GetSirusGearComparison(link,cache)
    cache=cache or {}
    local info=gearInfo(link,cache)
    if not info or type(GetInventoryItemLink)~='function' then return nil,'unknown' end
    cache.equipped=cache.equipped or {}
    local best,bestSlot,empty,unknown
    for _,id in ipairs(locations[info.loc]) do
        local item=cache.equipped[id]
        if not item then
            local ok,equippedLink=pcall(GetInventoryItemLink,'player',id)
            if not ok then item={unknown=true}
            elseif equippedLink then item=gearInfo(equippedLink,cache) or {unknown=true}
            else
                local idOK,itemID=true,nil
                local texOK,texture=true,nil
                if GetInventoryItemID then idOK,itemID=pcall(GetInventoryItemID,'player',id) end
                if GetInventoryItemTexture then texOK,texture=pcall(GetInventoryItemTexture,'player',id) end
                if not idOK or not texOK or (itemID and itemID~=0) or (texture and texture~=0) then item={unknown=true}
                else item={empty=true} end
            end
            cache.equipped[id]=item
        end
        if item.empty then empty=id
        elseif item.unknown or not compatible(info.loc,item.loc) then unknown=true
        elseif not best or item.level<best then best=item.level;bestSlot=id end
    end
    if empty then return nil,'empty',empty end
    -- Do not guess a baseline when an equipped item is missing from the client cache.
    if unknown or not best then return nil,'unknown' end
    local delta=info.level-best
    return delta,delta>0 and 'higher' or delta<0 and 'lower' or 'equal',bestSlot
end
function addon:SirusMeetsRequiredLevel(slot)
    local current=safe(UnitLevel,'player')
    return locations[slot.equipSlot] and type(slot.reqLevel)=='number' and slot.reqLevel>=0 and positive(current) and slot.reqLevel<=current or false
end
-- Exact stat keys from GetItemStats, never parse numbers from arbitrary tooltip text.
-- Several client builds expose different aliases. Use max, not sum, to avoid double-counting aliases.
local stats={
    strength={'Strength','Сила',{'ITEM_MOD_STRENGTH_SHORT'},{'strength','str','сила','сил'}},
    agility={'Agility','Ловкость',{'ITEM_MOD_AGILITY_SHORT'},{'agility','agi','ловкость','ловк'}},
    stamina={'Stamina','Выносливость',{'ITEM_MOD_STAMINA_SHORT'},{'stamina','sta','выносливость','вынос'}},
    intellect={'Intellect','Интеллект',{'ITEM_MOD_INTELLECT_SHORT'},{'intellect','int','интеллект','инт'}},
    spirit={'Spirit','Дух',{'ITEM_MOD_SPIRIT_SHORT'},{'spirit','spi','дух'}},
    attackpower={'Attack power','Сила атаки',{'ITEM_MOD_ATTACK_POWER_SHORT'},{'ap','attackpower','са','силаатаки'}},
    spellpower={'Spell power','Сила заклинаний',{'ITEM_MOD_SPELL_POWER_SHORT'},{'sp','spellpower','спд','силазаклинаний'}},
    crit={'Critical strike','Критический удар',{'ITEM_MOD_CRIT_RATING_SHORT','ITEM_MOD_CRIT_MELEE_RATING_SHORT','ITEM_MOD_CRIT_RANGED_RATING_SHORT','ITEM_MOD_CRIT_SPELL_RATING_SHORT'},{'crit','крит'}},
    haste={'Haste','Скорость',{'ITEM_MOD_HASTE_RATING_SHORT','ITEM_MOD_HASTE_MELEE_RATING_SHORT','ITEM_MOD_HASTE_RANGED_RATING_SHORT','ITEM_MOD_HASTE_SPELL_RATING_SHORT'},{'haste','хаст','скорость'}},
    hit={'Hit','Меткость',{'ITEM_MOD_HIT_RATING_SHORT','ITEM_MOD_HIT_MELEE_RATING_SHORT','ITEM_MOD_HIT_RANGED_RATING_SHORT','ITEM_MOD_HIT_SPELL_RATING_SHORT'},{'hit','меткость','хит'}},
    expertise={'Expertise','Мастерство',{'ITEM_MOD_EXPERTISE_RATING_SHORT'},{'expertise','мастерство'}},
    armorpen={'Armor penetration','Пробивание брони',{'ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT'},{'arp','armorpen','арп','пробивание'}},
    defense={'Defense','Защита',{'ITEM_MOD_DEFENSE_SKILL_RATING_SHORT'},{'defense','def','защита'}},
    dodge={'Dodge','Уклонение',{'ITEM_MOD_DODGE_RATING_SHORT'},{'dodge','уклонение'}},
    parry={'Parry','Парирование',{'ITEM_MOD_PARRY_RATING_SHORT'},{'parry','парирование'}},
    block={'Block rating','Рейтинг блока',{'ITEM_MOD_BLOCK_RATING_SHORT'},{'block','блок'}},
    resilience={'Resilience','Устойчивость',{'ITEM_MOD_RESILIENCE_RATING_SHORT'},{'resilience','resil','устойчивость','рес'}},
    armor={'Armor','Броня',{'RESISTANCE0_NAME','ITEM_MOD_ARMOR_SHORT'},{'armor','броня'}},
}
addon.SirusStatNames={}
addon.SirusStatOrder={'strength','agility','stamina','intellect','spirit','attackpower','spellpower','crit','haste','hit','expertise','armorpen','defense','dodge','parry','block','resilience','armor'}
local aliases={}
for k,v in pairs(stats) do
    addon.SirusStatNames[k]=T(v[1],v[2])
    for _,alias in ipairs(v[4]) do aliases[alias]=k end
end
function addon:SirusStatAlias(word)
    return aliases[self.SirusNormalize(word)]
end
function addon:GetSirusStatValue(link,key,cache)
    if not link or not stats[key] or type(GetItemStats)~='function' then return end
    cache=cache or {};cache.stats=cache.stats or {}
    local data=cache.stats[link]
    if data==nil then
        data=safe(GetItemStats,link)
        if type(data)~='table' then data=false end
        cache.stats[link]=data
    end
    if not data then return end
    local best
    for _,stat in ipairs(stats[key][3]) do
        local v=data[stat]
        if type(v)=='number' and v>=0 and v<math.huge and (not best or v>best) then best=v end
    end
    return best
end
-- Count the current container's physical slots, not visual merged stacks or account-wide storage.
function addon:SirusDuplicateIndex(frame)
    local index={}
    for _,bag in pairs(frame.content or {}) do
        if type(bag)=='table' then
            for _,slot in pairs(bag) do
                if type(slot)=='table' and slot.itemId and positive(slot.count) then
                    local row=index[slot.itemId] or {slots=0,units=0}
                    row.slots=row.slots+1;row.units=row.units+slot.count
                    index[slot.itemId]=row
                end
            end
        end
    end
    return index
end
function addon:SirusMatchesDuplicate(slot,mode,index)
    local row=index and index[slot.itemId]
    if not row then return false end
    if mode=='equipment' then return row.slots>1 and self:SirusMatchesType(slot,'equipment') end
    if mode=='stacks' then return row.slots>1 end
    if mode=='copies' then return row.units>1 end
    return false
end
