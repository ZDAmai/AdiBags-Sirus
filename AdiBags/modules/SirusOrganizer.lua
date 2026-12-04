-- Bulk category editor: writes ID->section rules only; never picks up or moves items.
local addonName,addon=...
local mod=addon:NewModule('SirusOrganizer','AceEvent-3.0')
local ru=GetLocale()=='ruRU'
local function T(en,r) return ru and r or en end
mod.uiName=T('Sirus: category organizer','Sirus: редактор категорий')
mod.uiDesc=T('Select item types in bags, assign them to a category or restore automatic filtering.','Выберите виды предметов в сумках, назначьте категорию или верните автоматическое распределение.')
local panel,source,rows,checked,page,targetSection,targetCategory,menu
local PAGE=10
local function safe()
    return not InCombatLockdown() and not GetCursorInfo() and not addon.globalLock and not addon.holdYourBreath
end
local function manual() return addon:GetModule('FilterOverride',true) end
local function validName(s)
    return type(s)=='string' and #s>0 and #s<=80 and not s:find('[#|\r\n%z]') and s:match('%S')~=nil
end
local function reserved(s)
    local key=addon.SirusNormalize(s)
    for _,v in ipairs({addon.L['Free space'],addon.L['Favorites'],addon.BI and addon.BI['Junk'] or 'Junk',T('For auction','На аукцион'),'Free space','Favorites','Junk','For auction'}) do
        if key==addon.SirusNormalize(v) then return true end
    end
    return false
end
local function name(s) return type(s)=='string' and s:match('^%s*(.-)%s*$') or '' end
local function say(s) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage('|cffd8ae60AdiBags:|r '..s) end end
function mod:Collect(frame,onlyMatched)
    local index={}
    local search=frame.SirusSearch
    local matches=onlyMatched and search and search.sirusMatchBySlot
    local m=manual()
    local overrides=m and m.db and m.db.profile.overrides or {}
    for bag,content in pairs(frame.content or {}) do
        if type(content)=='table' and (not frame.bagIds or frame.bagIds[bag]) then
            for _,item in pairs(content) do
                if type(item)=='table' and type(item.itemId)=='number' and item.itemId>0 and (item.count or 0)>0 then
                    local id=item.itemId
                    local r=index[id]
                    if not r then
                        r={id=id,name=item.name or GetItemInfo(id) or tostring(id),link=item.link,count=0,matched=false,override=overrides[id]}
                        index[id]=r
                    end
                    r.count=r.count+item.count
                    if matches and matches[item.slotId] then r.matched=true end
                end
            end
        end
    end
    local list={}
    for _,r in pairs(index) do list[#list+1]=r end
    table.sort(list,function(a,b)
        local an,bn=addon.SirusNormalize(a.name),addon.SirusNormalize(b.name)
        return an<bn or (an==bn and a.id<b.id)
    end)
    return list
end
local function selectedCount()
    local n=0;for _ in pairs(checked or {}) do n=n+1 end;return n
end
local function visibleRows()
    local result={}
    local q=addon.SirusNormalize(panel.search:GetText())
    for _,r in ipairs(rows or {}) do
        local hay=addon.SirusNormalize(r.name..' '..r.id)
        local match=true
        for word in q:gmatch('%S+') do if not hay:find(word,1,true) then match=false;break end end
        if match then result[#result+1]=r end
    end
    return result
end
function mod:Render()
    if not panel or not source then return end
    local list=visibleRows()
    local pages=math.max(1,math.ceil(#list/PAGE))
    page=math.max(1,math.min(pages,page or 1))
    panel.counter:SetText(T('Selected item IDs: ','Выбрано видов: ')..selectedCount()..T('  Matching list: ','  В списке: ')..#list)
    panel.page:SetText(page..'/'..pages)
    if selectedCount()>0 then panel.assign:Enable();panel.restore:Enable() else panel.assign:Disable();panel.restore:Disable() end
    for i,check in ipairs(panel.rows) do
        local r=list[(page-1)*PAGE+i]
        check.item=r
        if r then
            check:SetChecked(checked[r.id] and true or false)
            check.label:SetText((r.link or r.name)..' ×'..r.count)
            check.category:SetText(r.override and r.override:match('^([^#]+)') or T('Auto','Авто'))
            check:Show();check.label:Show();check.category:Show()
        else check:Hide();check.label:Hide();check.category:Hide() end
    end
end
function mod:Targets(frame)
    local results,seen={},{}
    local function add(s,c)
        if not validName(s) or not validName(c) or reserved(s) or reserved(c) then return end
        local k=s..'#'..c
        if not seen[k] then results[#results+1]={section=s,category=c};seen[k]=true end
    end
    for _,section in pairs(frame.sections or {}) do
        if not section.isFreeSpace and section.name and section.category and section.category~='Free space'
            and section.name~=addon.L['Free space'] then add(section.name,section.category) end
    end
    local m=manual()
    for _,override in pairs(m and m.db and m.db.profile.overrides or {}) do
        if type(override)=='string' then local s,c=override:match('^([^#]+)#([^#]+)$');add(s,c) end
    end
    table.sort(results,function(a,b) return a.category..a.section<b.category..b.section end)
    return results
end
local function targetMenu(button)
    if not safe() then return end
    if not menu then menu=CreateFrame('Frame',addonName..'SirusOrganizerMenu',UIParent,'UIDropDownMenuTemplate') end
    local list={}
    local targets=mod:Targets(source)
    -- Chunk long lists into pages so the old dropdown never exceeds its entry limit.
    local function entry(r)
        return {text=r.section..(r.section~=r.category and ' ('..r.category..')' or ''),notCheckable=true,func=function()
            targetSection=r.section;targetCategory=r.category
            panel.target:SetText(r.section)
            -- OnTextChanged clears a manual target; preserve the chosen exact pair.
            targetSection=r.section;targetCategory=r.category
        end}
    end
    if #targets<=18 then for _,r in ipairs(targets) do list[#list+1]=entry(r) end
    else
        for first=1,#targets,16 do
            local chunk={}
            for i=first,math.min(first+15,#targets) do chunk[#chunk+1]=entry(targets[i]) end
            list[#list+1]={text=first..'–'..math.min(first+15,#targets),notCheckable=true,hasArrow=true,menuList=chunk}
        end
    end
    if #list==0 then list[1]={text=T('No categories','Нет категорий'),disabled=true,notCheckable=true} end
    EasyMenu(list,menu,button,0,0,'MENU',2)
end
-- Exact selected IDs only; no changes to favorites, sale/auction marks or item positions.
function mod:Assign(frame,ids,section,category)
    if not safe() or not frame or not frame:IsVisible() then return nil,T('Open bags outside combat.','Откройте сумки вне боя.') end
    local m=manual()
    if not m or not m.db or not m:IsEnabled() then return nil,T('Enable manual filtering first.','Сначала включите ручную фильтрацию.') end
    if section and (not validName(section) or not validName(category) or reserved(section) or reserved(category)) then return nil,T('Invalid category name.','Недопустимое название категории.') end
    local available={}
    for bag,content in pairs(frame.content or {}) do
        if type(content)=='table' and (not frame.bagIds or frame.bagIds[bag]) then
            for _,slot in pairs(content) do
                if type(slot)=='table' and slot.itemId and slot.slot and GetContainerItemID(bag,slot.slot)==slot.itemId then
                    available[slot.itemId]=true
                end
            end
        end
    end
    local list={}
    for id in pairs(ids) do if available[id] then list[#list+1]=id end end
    if #list==0 then return nil,T('No selected items remain in the bags.','Выбранных предметов больше нет в сумках.') end
    table.sort(list)
    -- Classic inventory sizes are far below the Lua vararg limit.
    if #list>300 then return nil,T('Select up to 300 types at a time.','Выберите не больше 300 видов за раз.') end
    local ok=m:AssignItems(section,category,unpack(list))
    if ok==false then return nil,T('Category change unavailable.','Не удалось изменить категорию.') end
    m:UpdateOptions()
    return #list
end
local function reload(preselect)
    rows=mod:Collect(source,preselect)
    checked={}
    if preselect then for _,r in ipairs(rows) do if r.matched then checked[r.id]=true end end end
    page=1;mod:Render()
end
local function apply(restore)
    local section,category
    if not restore then
        section=name(panel.target:GetText());category=(targetSection==section and targetCategory) or section
        if not validName(section) or reserved(section) then say(T('Enter a category name.','Введите название категории.'));return end
    end
    local n,err=mod:Assign(source,checked,section,category)
    if not n then say(err);return end
    say(T('Updated item types: ','Обновлено видов предметов: ')..n)
    reload(false)
end
function mod:OpenOrganizer(frame)
    if not safe() or not frame or not frame:IsVisible() then return end
    local m=manual()
    if not m or not m:IsEnabled() then say(T('Enable manual filtering first.','Сначала включите ручную фильтрацию.'));return end
    source=frame
    if not panel then
        panel=CreateFrame('Frame',nil,UIParent)
        panel:SetSize(550,454);panel:SetPoint('CENTER');panel:SetFrameStrata('DIALOG');panel:EnableMouse(true)
        panel:SetBackdrop({bgFile=[[Interface\Tooltips\UI-Tooltip-Background]],edgeFile=[[Interface\Tooltips\UI-Tooltip-Border]],edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
        panel:SetBackdropColor(.08,.09,.12,.98);panel:SetMovable(true);panel:RegisterForDrag('LeftButton')
        panel:SetScript('OnDragStart',function(f) f:StartMoving() end);panel:SetScript('OnDragStop',function(f) f:StopMovingOrSizing() end)
        local function label(text,x,y,w)
            local f=panel:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');f:SetPoint('TOPLEFT',x,y);f:SetWidth(w);f:SetJustifyH('LEFT');f:SetText(text);return f
        end
        local function button(text,x,y,w,fn)
            local b=CreateFrame('Button',nil,panel,'UIPanelButtonTemplate');b:SetSize(w,24);b:SetPoint('TOPLEFT',x,y);b:SetText(text);b:SetScript('OnClick',fn);return b
        end
        local function edit(x,y,w)
            local e=CreateFrame('EditBox',nil,panel,'InputBoxTemplate')
            e:SetSize(w,23);e:SetPoint('TOPLEFT',x,y);e:SetAutoFocus(false);e:SetMaxLetters(80)
            e:SetScript('OnEnterPressed',function(f) f:ClearFocus() end);e:SetScript('OnEscapePressed',function(f) f:ClearFocus() end);return e
        end
        label(T('Category organizer (all copies of selected IDs)','Редактор категорий (все экземпляры выбранных ID)'),14,-13,520)
        label(T('Search:','Поиск:'),14,-43,65)
        panel.search=edit(80,-36,274)
        panel.search:SetScript('OnTextChanged',function() page=1;mod:Render() end)
        button(T('Refresh','Обновить'),364,-36,170,function() reload(true) end)
        panel.counter=label('',14,-68,520)
        panel.rows={}
        for i=1,PAGE do
            local y=-88-(i-1)*24
            local check=CreateFrame('CheckButton',nil,panel,'UICheckButtonTemplate')
            check:SetSize(22,22);check:SetPoint('TOPLEFT',12,y)
            check.label=label('',37,y-4,332);check.category=label('',378,y-4,155)
            check.label:SetHeight(19);check.category:SetHeight(19)
            if check.label.SetWordWrap then check.label:SetWordWrap(false);check.category:SetWordWrap(false) end
            check:SetScript('OnClick',function(f) if f.item then checked[f.item.id]=f:GetChecked() and true or nil;mod:Render() end end)
            panel.rows[i]=check
        end
        button('<',14,-333,32,function() page=page-1;mod:Render() end)
        panel.page=label('',50,-338,47)
        button('>',99,-333,32,function() page=page+1;mod:Render() end)
        button(T('Select found','Выбрать найденные'),141,-333,196,function() for _,r in ipairs(visibleRows()) do checked[r.id]=true end;mod:Render() end)
        button(T('Clear selection','Снять выбор'),344,-333,190,function() checked={};mod:Render() end)
        panel.target=edit(19,-366,328);panel.target:SetScript('OnTextChanged',function() targetSection=nil;targetCategory=nil end)
        button(T('Existing category','Существующая'),357,-366,177,targetMenu)
        panel.assign=button(T('Assign category','Назначить'),14,-400,168,function() apply(false) end)
        panel.restore=button(T('Restore auto','Вернуть авто'),190,-400,166,function() apply(true) end)
        button(T('Close','Закрыть'),364,-400,170,function() panel:Hide() end)
        label(T('Enter a new name or select an existing category.','Введите новое название или выберите существующую категорию.'),14,-433,520)
        panel:SetScript('OnHide',function()
            panel.search:ClearFocus();panel.target:ClearFocus()
            rows=nil;checked=nil;source=nil;targetSection=nil;targetCategory=nil
            for _,row in ipairs(panel.rows) do row.item=nil end
        end)
        -- A newly constructed frame can run OnHide immediately.
        panel:Hide()
    end
    source=frame
    panel.search:SetText('');panel.target:SetText('');targetSection=nil;targetCategory=nil
    reload(true);panel:Show()
end
function mod:OnEnable()
    self:RegisterEvent('PLAYER_REGEN_DISABLED',function() if panel then panel:Hide() end end)
    self:RegisterMessage('AdiBags_BagClosed',function() if panel and source and not source:IsVisible() then panel:Hide() end end)
end
function mod:OnDisable() if panel then panel:Hide() end end
function mod:GetOptions()
    return {note={type='description',order=10,name=T('Open bags, use the quick filter menu and choose Category organizer. Marks and protection remain unchanged.','Откройте сумки, меню «Ф» и выберите «Редактор категорий». Метки и защита сохраняются.')}}
end
function addon:OpenSirusOrganizer(frame)
    if mod:IsEnabled() then mod:OpenOrganizer(frame) else addon:OpenOptions('modules','SirusOrganizer') end
end
