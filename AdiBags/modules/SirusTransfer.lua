-- Portable, allowlisted settings format. No executable Lua, no loadstring.
local addonName,addon=...
local mod=addon:NewModule('SirusTransfer')
local ru=GetLocale()=='ruRU'
local function T(en,r) return ru and r or en end
mod.uiName=T('Sirus: import and export','Sirus: импорт и экспорт')
mod.uiDesc=T('Transfer appearance, sorting and category settings without trading automation or price databases.','Перенос оформления, сортировки и категорий без торговой автоматизации и базы цен.')
local HEADER='ADIBAGS-SIRUS:1'
local MAX_BYTES=262144
local exported,pasted,preview,backup,feedback='','','','',''
local function textValue(v,max)
    return type(v)=='string' and #v<=(max or 160) and not v:find('[%z\r\n|]')
end
local function keyValue(v) return textValue(v,250) and v~='' end
local function nameValue(v) return textValue(v,80) and v:match('%S') and not v:find('#',1,true) end
local function bool(v) if v=='true' then return true elseif v=='false' then return false end end
local function range(lo,hi,int)
    return function(v)
        local n=tonumber(v)
        if n and n>=lo and n<=hi and n<math.huge and (not int or n==math.floor(n)) then return n end
    end
end
local function enum(...)
    local t={};for i=1,select('#',...) do t[select(i,...)]=true end
    return function(v) if t[v] then return v end end
end
local function stringCheck(v) if textValue(v,160) then return v end end
local function sort(v) local t=addon:GetSirusSortChoices();if t[v] then return v end end
local idValue=range(1,2147483647,true)
local profileFields={sirusSettingsV2=bool,positionMode=enum('anchored','manual'),scale=range(.1,3),maxHeight=range(.3,.9),
    clickMode=range(0,1,true),laxOrdering=range(0,2,true),qualityHighlight=bool,qualityShimmer=bool,qualityOpacity=range(0,1),dimJunk=bool,
    questIndicator=bool,showBagType=bool,sortingOrder=sort,sortAscending=bool,showAnchorHighlight=bool,showAnchorTooltip=bool}
local layoutFields={reference=bool,enabled=bool,fold=bool,reorder=bool,usage=bool,freeSlots=bool,shortMoney=bool,value=bool,
    priceSource=enum('auto','vendor','auction'),auctionTooltip=bool,compact=bool,tooltipDetails=bool,passiveAuctionPrices=bool,
    compare=bool,theme=enum('sirus','custom','dark','classic','minimal')}
local stackFields={freeSpace=bool,others=bool,stackable=bool,incomplete=bool,notWhenTrading=range(1,4,true)}
local skinFields={background=stringCheck,border=stringCheck,borderWidth=range(1,64),insets=range(-16,16)}
local function numString(v,gold)
    if v=='' then return v end
    local n=tonumber(gold and (v:gsub(',','.')) or v)
    if n and n>=0 and n<=1000000000 and (gold or n==math.floor(n)) then return v end
end
local function choice(source)
    return function(v) if v=='any' or (addon[source] and addon[source][v]) then return v end end
end
local ruleFields={
    title=function(v) if nameValue(v) then return v end end,enabled=bool,scope=enum('any','bags','bank'),
    kind=choice('SirusRuleTypes'),name=stringCheck,id=function(v) return numString(v,false) end,class=stringCheck,
    equip=function(v) if v=='any' or v:match('^INVTYPE_[A-Z0-9_]+$') and #v<40 then return v end end,
    equipGroup=choice('SirusEquipGroups'),armorType=choice('SirusArmorTypes'),statKey=choice('SirusStatNames'),
    binding=enum('any','tradeable','bound'),priceSource=enum('vendor','auction'),
    minPrice=function(v) return numString(v,true) end,maxPrice=function(v) return numString(v,true) end
}
for _,k in ipairs({'minQuality','maxQuality','minLevel','maxLevel','minCount','minStat'}) do ruleFields[k]=function(v) return numString(v,false) end end
local fontFields={name=stringCheck,size=range(1,80,true),r=range(0,1),g=range(0,1),b=range(0,1)}
local maps={P=profileFields,L=layoutFields,V=stackFields,K=skinFields,G=fontFields,N=fontFields}
local function encode(v)
    return tostring(v):gsub('%%','%%25'):gsub('|','%%7C'):gsub('\r','%%0D'):gsub('\n','%%0A')
end
local function decode(v)
    if v:gsub('%%[%x][%x]',''):find('%%') then return end
    return (v:gsub('%%(%x%x)',function(hex) return string.char(tonumber(hex,16)) end))
end
local function moduleProfile(name)
    local m=addon:GetModule(name,true)
    return m and m.db and m.db.profile
end
local function namespaces()
    return moduleProfile('FilterOverride'),moduleProfile('SirusRules'),moduleProfile('SirusFavorites'),moduleProfile('SirusLayout'),moduleProfile('Junk')
end
function mod:Export()
    local lines={HEADER}
    local function add(...)
        local fields={}
        for i=1,select('#',...) do fields[i]=encode(select(i,...)) end
        lines[#lines+1]=table.concat(fields,'|')
    end
    local function emitMap(tag,source,fields)
        for k in pairs(fields) do if source[k]~=nil then add(tag,k,source[k]) end end
    end
    local p,c=addon.db.profile,addon.db.char
    emitMap('P',p,profileFields);emitMap('L',p.sirusLayout,layoutFields);emitMap('V',p.virtualStacks,stackFields);emitMap('K',p.skin,skinFields)
    emitMap('G',p.bagFont or {},fontFields);emitMap('N',p.sectionFont or {},fontFields)
    for _,bag in ipairs({'Backpack','Bank'}) do
        add('W',bag,p.rowWidth[bag])
        local pos=p.positions[bag]
        if pos then add('B',bag,pos.point,pos.xOffset,pos.yOffset) end
    end
    if p.positions.anchor then local pos=p.positions.anchor;add('B','anchor',pos.point,pos.xOffset,pos.yOffset) end
    for _,bag in ipairs({'BackpackColor','BankColor'}) do
        local color=p.skin[bag]
        if color then add('C',bag,color[1],color[2],color[3],color[4] or 1) end
    end
    for key,r in pairs(p.sirusSectionSort or {}) do add('S',key,r.order,r.ascending==true) end
    for key,v in pairs(c.sirusFolded or {}) do if v then add('D',key) end end
    for key,v in pairs(c.collapsedSections or {}) do if v then add('H',key) end end
    for bag,orders in pairs(c.sirusOrders or {}) do for key,rank in pairs(orders) do add('O',bag,key,rank) end end
    local manual,rules,favorites,layout,junk=namespaces()
    if not manual or not rules or not favorites or not layout or not junk then return nil,T('Settings modules are unavailable.','Модули настроек недоступны.') end
    if manual then for id,v in pairs(manual.overrides) do
        local s,cat=v:match('^([^#]+)#([^#]+)$')
        if not s or not cat then return nil,T('Invalid existing manual category.','Обнаружена некорректная ручная категория.') end
        add('M',id,s,cat)
    end end
    if rules then for i,r in ipairs(rules.rules) do
        for field in pairs(ruleFields) do if r[field]~=nil then add('R',i,field,r[field]) end end
    end end
    if favorites then for id,v in pairs(favorites.items) do if v then add('F',id) end end end
    if layout then for id,v in pairs(layout.protected) do if v then add('X',id) end end end
    if junk then for id,v in pairs(junk.exclude) do if v then add('J',id) end end end
    lines[#lines+1]='END|'..(#lines-1)
    local result=table.concat(lines,'\n')
    local parsed,err=self:Parse(result)
    if not parsed then return nil,err end
    return result
end
local function split(line)
    local t={}
    for raw in (line..'|'):gmatch('(.-)|') do
        local v=decode(raw);if not v then return end
        t[#t+1]=v
        if #t>7 then return end
    end
    return t
end
local lengths={P=3,L=3,V=3,K=3,G=3,N=3,W=3,B=5,C=6,S=4,D=2,H=2,O=4,M=4,R=4,F=2,X=2,J=2}
local points=enum('TOPLEFT','TOP','TOPRIGHT','LEFT','CENTER','RIGHT','BOTTOMLEFT','BOTTOM','BOTTOMRIGHT')
local bagName=enum('Backpack','Bank')
function mod:Parse(input)
    local invalid=T('Invalid or unsupported settings. No changes made.','Настройки повреждены или не поддерживаются. Ничего не изменено.')
    if type(input)~='string' or #input>MAX_BYTES then return nil,invalid end
    input=input:gsub('\r\n','\n'):gsub('%s+$','')
    local data={P={},L={},V={},K={},G={},N={},W={},B={},C={},S={},D={},H={},O={},M={},R={},F={},X={},J={}}
    local seen,count,lineNo,ended,maxRule={},0,0,false,0
    for line in (input..'\n'):gmatch('(.-)\n') do
        lineNo=lineNo+1
        if lineNo==1 then if line~=HEADER then return nil,invalid end
        elseif ended then return nil,invalid
        else
            local t=split(line)
            if not t then return nil,invalid end
            local tag,k,v,w=t[1],t[2],t[3],t[4]
            if tag=='END' then
                if #t~=2 or tonumber(k)~=count then return nil,invalid end
                ended=true
            else
                if not lengths[tag] or #t~=lengths[tag] or count>=12000 or not keyValue(k) then return nil,invalid end
                count=count+1
                local key=tag..':'..k..((tag=='R' or tag=='O') and (':'..v) or '')
                if seen[key] then return nil,invalid end;seen[key]=true
                local dst=data[tag]
                if maps[tag] then
                    local check=maps[tag][k];local result=check and check(v)
                    if result==nil then return nil,invalid end;dst[k]=result
                elseif tag=='W' then
                    local n=range(4,16,true)(v);if not bagName(k) or not n then return nil,invalid end;dst[k]=n
                elseif tag=='B' then
                    local x,y=range(-10000,10000)(w),range(-10000,10000)(t[5])
                    if (k~='anchor' and not bagName(k)) or not points(v) or not x or not y then return nil,invalid end
                    dst[k]={point=v,xOffset=x,yOffset=y}
                elseif tag=='C' then
                    if k~='BackpackColor' and k~='BankColor' then return nil,invalid end
                    local color={};for i=3,6 do local n=range(0,1)(t[i]);if n==nil then return nil,invalid end;color[#color+1]=n end;dst[k]=color
                elseif tag=='S' then
                    local a=bool(w);if not sort(v) or a==nil then return nil,invalid end;dst[k]={order=v,ascending=a}
                elseif tag=='D' or tag=='H' then dst[k]=true
                elseif tag=='O' then
                    local rank=range(1,10000,true)(w);if not bagName(k) or not keyValue(v) or not rank then return nil,invalid end
                    dst[k]=dst[k] or {};dst[k][v]=rank
                elseif tag=='M' then
                    local id=idValue(k);if not id or not nameValue(v) or not nameValue(w) or dst[id] then return nil,invalid end;dst[id]=v..'#'..w
                elseif tag=='R' then
                    local i=range(1,200,true)(k);local check=ruleFields[v];local r=check and check(w)
                    if not i or r==nil then return nil,invalid end
                    dst[i]=dst[i] or {};if dst[i][v]~=nil then return nil,invalid end
                    dst[i][v]=r;maxRule=math.max(maxRule,i)
                else
                    local id=idValue(k);if not id or dst[id] then return nil,invalid end;dst[id]=true
                end
            end
        end
    end
    if not ended or count==0 then return nil,invalid end
    -- Reject incomplete rule arrays and truncated mandatory profile sections.
    for i=1,maxRule do if not data.R[i] or not data.R[i].title or data.R[i].enabled==nil then return nil,invalid end end
    if not data.P.sortingOrder or not data.P.scale or data.L.enabled==nil or data.V.freeSpace==nil or not data.W.Backpack or not data.W.Bank then return nil,invalid end
    -- Old portable profiles called the reference preset 'custom'.
    if not data.P.sirusSettingsV2 and data.L.theme=='custom' and data.L.reference and data.L.enabled then data.L.theme='sirus' end
    data.P.sirusSettingsV2=true
    return data
end
local function count(t) local n=0;for _ in pairs(t) do n=n+1 end;return n end
function mod:Describe(data)
    return T('Rules: ','Правил: ')..#data.R..T('; manual assignments: ','; ручных назначений: ')..count(data.M)..
        T('; favorites: ','; избранных: ')..count(data.F)..T('; protected IDs / exclusions: ','; защищённых ID / исключений: ')..(count(data.X)+count(data.J))
end
local function safe()
    return not InCombatLockdown() and not GetCursorInfo() and not addon.globalLock and not addon.holdYourBreath
        and not (MerchantFrame and MerchantFrame:IsVisible()) and not (AuctionHouseFrame and AuctionHouseFrame:IsVisible())
        and not (AuctionFrame and AuctionFrame:IsVisible()) and not (TradeFrame and TradeFrame:IsVisible())
        and not (addon.IsSirusVendorBusy and addon:IsSirusVendorBusy())
        and not (addon.IsSirusAuctionPosting and addon:IsSirusAuctionPosting())
        and not (addon.IsSirusAuctionScanning and addon:IsSirusAuctionScanning())
end
local function merge(dst,src) for k,v in pairs(src) do dst[k]=v end end
local function replace(dst,src) for k in pairs(dst) do dst[k]=nil end;merge(dst,src) end
function mod:Import(input)
    if not safe() or type(ReloadUI)~='function' then return nil,T('Close merchant, auction and trade, and leave combat first.','Закройте торговца, аукцион и обмен, выйдите из боя.') end
    local data,err=self:Parse(input);if not data then return nil,err end
    local manual,rules,favorites,layout,junk=namespaces()
    if not manual or not rules or not favorites or not layout or not junk then return nil,T('Settings modules are unavailable.','Модули настроек недоступны.') end
    local old,backupError=self:Export()
    if not old then return nil,backupError end
    backup=old
    -- Keep a recovery copy across reload; no execution or automatic restoration.
    addon.db.char.sirusTransferBackup=old
    local p,c=addon.db.profile,addon.db.char
    merge(p,data.P);merge(p.sirusLayout,data.L);merge(p.virtualStacks,data.V);merge(p.skin,data.K);merge(p.skin,data.C)
    merge(p.rowWidth,data.W);merge(p.positions,data.B)
    if p.bagFont then merge(p.bagFont,data.G) end;if p.sectionFont then merge(p.sectionFont,data.N) end
    replace(p.sirusSectionSort,data.S);replace(c.sirusFolded,data.D);replace(c.collapsedSections,data.H);replace(c.sirusOrders,data.O)
    replace(manual.overrides,data.M);replace(rules.rules,data.R)
    -- Never remove existing favorites, protection or junk exclusions through an import.
    merge(favorites.items,data.F);merge(layout.protected,data.X);merge(junk.exclude,data.J)
    ReloadUI()
    return true
end
local function update()
    local lib=LibStub('AceConfigRegistry-3.0',true);if lib then lib:NotifyChange(addonName) end
end
function mod:GetOptions()
    return {
        note={type='description',order=1,name=T('Exports appearance, sort order, category rules/manual assignments, favorites and protections. No auction prices, sale/auction marks, shortcuts or auto-sale settings. Import replaces layout and category rules, merges protections and reloads the UI.','Экспорт оформления, сортировки, правил, ручных категорий, избранного и защиты. Без цен аукциона, меток продажи/аукциона, биндов и настроек автопродажи. Импорт заменяет оформление и правила, объединяет защиту и перезагружает интерфейс.')},
        make={type='execute',order=10,name=T('Generate export','Создать экспорт'),func=function() local s,e=mod:Export();exported=s or '';feedback=e or T('Copy the export text below.','Скопируйте текст экспорта ниже.');update() end},
        output={type='input',order=11,name=T('Export text','Текст экспорта'),width='full',multiline=10,get=function() return exported end,set=function() end},
        input={type='input',order=20,name=T('Paste import text','Вставьте текст импорта'),width='full',multiline=10,get=function() return pasted end,set=function(_,v) pasted=v;preview='';feedback='';update() end},
        inspect={type='execute',order=21,name=T('Check import','Проверить импорт'),func=function()
            local data,err=mod:Parse(pasted);preview=data and pasted or '';feedback=data and mod:Describe(data) or err;update()
        end},
        apply={type='execute',order=22,name=T('Apply and reload','Применить и перезагрузить'),disabled=function() return preview=='' or preview~=pasted or not safe() end,
            confirm=true,confirmText=T('Replace layout and category settings of the current profile? The interface will reload.','Заменить оформление и категории текущего профиля? Интерфейс перезагрузится.'),
            func=function() local ok,err=mod:Import(preview);if not ok then feedback=err;update() end end},
        status={type='description',order=23,name=function() return feedback end},
        recover={type='execute',order=30,name=T('Copy previous settings','Показать резервную копию'),disabled=function() return not addon.db.char.sirusTransferBackup end,
            func=function() exported=addon.db.char.sirusTransferBackup or backup or '';feedback=T('Backup copied into export field.','Резервная копия помещена в поле экспорта.');update() end}
    }
end
