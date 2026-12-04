-- Read-only session journal. Money observations are not estimates of auction value.
local addonName,addon=...
local mod=addon:NewModule('SirusJournal','AceEvent-3.0')
local ru=GetLocale()=='ruRU'
local function T(en,r) return ru and r or en end
mod.uiName=T('Sirus: session journal','Sirus: журнал сессии')
mod.uiDesc=T('Observed loot, confirmed vendor batches and changes in money since login or reload.','Полученные предметы, подтверждённые продажи и изменение золота с входа или /reload.')
local LIMIT,PAGE=180,12
local journal,view,page,filter,templates
local function money(n)
    n=math.floor(math.abs(n or 0))
    return string.format(T('%dg %02ds %02dc','%dз %02dс %02dм'),math.floor(n/10000),math.floor(n/100)%100,n%100)
end
local function signed(n) return (n<0 and '-' or '+')..money(n) end
local function balance()
    local n=GetMoney and GetMoney()
    return type(n)=='number' and n>=0 and n<math.huge and n or nil
end
local function reset()
    local n=balance()
    journal={start=time(),initial=n,last=n,positive=0,negative=0,items=0,sold=0,vendor=0,rows={}}
    page=1
end
local function push(kind,text)
    local rows=journal.rows
    rows[#rows+1]={kind=kind,text=text,stamp=time()}
    if #rows>LIMIT then table.remove(rows,1) end
end
local function refresh() if view and view:IsShown() then mod:Render() end end
function mod:MoneyChanged()
    if not journal then reset() end
    local n=balance()
    if not n then return end
    if not journal.last then journal.last=n;journal.initial=n;return end
    local delta=n-journal.last
    journal.last=n
    if delta==0 then return end
    if delta>0 then journal.positive=journal.positive+delta else journal.negative=journal.negative-delta end
    push('money',signed(delta)..T('  Balance: ','  Баланс: ')..money(n))
    refresh()
end
local function literal(s) return (s:gsub('([%(%)%.%%%+%-%*%?%[%]%^%$])','%%%1')) end
-- Parse only the client's localized SELF message formats, including position specifiers.
local function compile(fmt,multiple)
    if type(fmt)~='string' then return end
    local pattern,positions,i,implicit={}, {},1,0
    while i<=#fmt do
        local c=fmt:sub(i,i)
        if c=='%' then
            local tail=fmt:sub(i)
            local pos,kind=tail:match('^%%(%d+)%$([sd])')
            local len
            if pos then len=#pos+3;pos=tonumber(pos)
            else
                kind=tail:match('^%%([sd])')
                if kind then implicit=implicit+1;pos=implicit;len=2 end
            end
            if kind then
                pattern[#pattern+1]=kind=='d' and '(%d+)' or '(.-)'
                positions[#positions+1]=pos;i=i+len
            elseif tail:sub(1,2)=='%%' then pattern[#pattern+1]='%%';i=i+2
            else return end
        else pattern[#pattern+1]=literal(c);i=i+1 end
    end
    if #positions==0 then return end
    return {pattern='^'..table.concat(pattern)..'$',positions=positions,multiple=multiple}
end
local function buildTemplates()
    local result={}
    for _,entry in ipairs({
        {'LOOT_ITEM_SELF_MULTIPLE',true},{'LOOT_ITEM_PUSHED_SELF_MULTIPLE',true},{'LOOT_ITEM_CREATED_SELF_MULTIPLE',true},
        {'LOOT_ITEM_SELF',false},{'LOOT_ITEM_PUSHED_SELF',false},{'LOOT_ITEM_CREATED_SELF',false}
    }) do
        local p=compile(_G[entry[1]],entry[2])
        if p then result[#result+1]=p end
    end
    return result
end
local function validLink(s)
    if type(s)~='string' or #s>600 then return end
    local link=s:match('(|c%x%x%x%x%x%x%x%x|Hitem:%d+[^|]*|h%[[^|\r\n]+%]|h|r)') or s:match('(|Hitem:%d+[^|]*|h%[[^|\r\n]+%]|h)')
    return link
end
function mod:Loot(_,message)
    if not journal or type(message)~='string' then return end
    templates=templates or buildTemplates()
    for _,p in ipairs(templates) do
        local captures={message:match(p.pattern)}
        if #captures==#p.positions then
            local args={}
            for i,pos in ipairs(p.positions) do args[pos]=captures[i] end
            local link=validLink(args[1])
            local count=1
            if p.multiple then count=tonumber(args[2]) end
            if link and count and count>=1 and count==math.floor(count) and count<1000000 then
                journal.items=journal.items+count
                push('loot',link..' ×'..count)
                refresh();return
            end
        end
    end
end
function mod:VendorVerified(_,items,value)
    if not journal or type(items)~='table' or type(value)~='number' or value<=0 then return end
    for _,item in ipairs(items) do
        local link=validLink(item.link)
        if link then
            journal.sold=journal.sold+(item.count or 0)
            push('vendor',link..' ×'..item.count..'  '..money(item.value))
        end
    end
    journal.vendor=journal.vendor+value
    self:MoneyChanged();refresh()
end
function mod:Summary()
    if not journal then reset() end
    return journal
end
function mod:Render()
    if not view or not journal then return end
    local j=journal
    local elapsed=math.max(0,time()-j.start)
    view.summary:SetText(T('Session: ','Сессия: ')..string.format('%02d:%02d',math.floor(elapsed/3600),math.floor(elapsed/60)%60)..
        T('   Net: ','   Изменение: ')..signed((j.last or 0)-(j.initial or 0))..'\n'..
        T('Money in: ','Приход: ')..money(j.positive)..T('   Out: ','   Расход: ')..money(j.negative)..'\n'..
        T('Received items: ','Получено предметов: ')..j.items..T('   AdiBags vendor: ','   Продано AdiBags: ')..j.sold..' ('..money(j.vendor)..')')
    local entries={}
    for i=#j.rows,1,-1 do
        local row=j.rows[i]
        if not filter or row.kind==filter then entries[#entries+1]=row end
    end
    local pages=math.max(1,math.ceil(#entries/PAGE));page=math.max(1,math.min(pages,page or 1))
    view.page:SetText(page..'/'..pages)
    for i,row in ipairs(view.rows) do
        local e=entries[(page-1)*PAGE+i]
        local label=e and (e.kind=='loot' and T('Loot','Получено') or e.kind=='vendor' and T('Sold','Продано') or T('Money','Золото'))
        row:SetText(e and date('%H:%M:%S',e.stamp)..'  '..label..': '..e.text or '')
    end
end
function mod:OpenJournal()
    if InCombatLockdown() then return end
    if not journal then reset() end
    self:MoneyChanged()
    if not view then
        view=CreateFrame('Frame',nil,UIParent)
        view:SetSize(590,442);view:SetPoint('CENTER');view:SetFrameStrata('DIALOG');view:EnableMouse(true)
        view:SetBackdrop({bgFile=[[Interface\Tooltips\UI-Tooltip-Background]],edgeFile=[[Interface\Tooltips\UI-Tooltip-Border]],edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
        view:SetBackdropColor(.08,.09,.12,.98);view:SetMovable(true);view:RegisterForDrag('LeftButton')
        view:SetScript('OnDragStart',function(f) f:StartMoving() end);view:SetScript('OnDragStop',function(f) f:StopMovingOrSizing() end)
        local function label(text,x,y,w)
            local f=view:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');f:SetPoint('TOPLEFT',x,y);f:SetWidth(w);f:SetJustifyH('LEFT');f:SetText(text);return f
        end
        local function button(text,x,y,w,fn)
            local b=CreateFrame('Button',nil,view,'UIPanelButtonTemplate');b:SetSize(w,24);b:SetPoint('TOPLEFT',x,y);b:SetText(text);b:SetScript('OnClick',fn);return b
        end
        label(T('Session journal','Журнал сессии'),14,-13,560)
        view.summary=label('',14,-35,560)
        local function choose(kind) return function() filter=kind;page=1;mod:Render() end end
        button(T('All','Все'),14,-92,125,choose(nil))
        button(T('Items','Получено'),145,-92,140,choose('loot'))
        button(T('Vendor','Продано'),291,-92,140,choose('vendor'))
        button(T('Money','Золото'),437,-92,139,choose('money'))
        view.rows={}
        for i=1,PAGE do
            local row=label('',14,-128-(i-1)*20,562);row:SetHeight(19)
            if row.SetWordWrap then row:SetWordWrap(false) end;view.rows[i]=row
        end
        button('<',14,-375,34,function() page=page-1;mod:Render() end)
        view.page=label('',54,-380,60)
        button('>',115,-375,34,function() page=page+1;mod:Render() end)
        button(T('Reset session','Сбросить сессию'),170,-375,215,function() StaticPopup_Show('ADIBAGS_SIRUS_RESET_JOURNAL') end)
        button(T('Close','Закрыть'),408,-375,168,function() view:Hide() end)
        label(T('Last 180 entries. Money totals are observed changes, not sales estimates.','Последние 180 записей. Золото — наблюдаемые изменения, не оценка стоимости.'),14,-408,560)
        StaticPopupDialogs.ADIBAGS_SIRUS_RESET_JOURNAL={text=T('Reset this session journal?','Очистить журнал текущей сессии?'),button1=YES,button2=NO,timeout=0,whileDead=true,hideOnEscape=true,OnAccept=function() reset();refresh() end}
    end
    view:Show();self:Render()
end
function mod:OnEnable()
    if not journal then reset() end
    templates=buildTemplates()
    self:RegisterEvent('PLAYER_MONEY','MoneyChanged')
    self:RegisterEvent('CHAT_MSG_LOOT','Loot')
    self:RegisterMessage('AdiBags_SirusVendorVerified','VendorVerified')
    self:RegisterEvent('PLAYER_REGEN_DISABLED',function() if view then view:Hide() end end)
    self:MoneyChanged()
end
function mod:OnDisable() if view then view:Hide() end end
function mod:GetOptions()
    return {
        open={type='execute',name=T('Open session journal','Открыть журнал сессии'),order=10,func=function() mod:OpenJournal() end},
        note={type='description',order=20,name=T('Session data is reset on login or reload. Only self loot messages and AdiBags verified sales are recorded. Money changes include all causes.','Журнал обнуляется при входе или /reload. Получение — сообщения о вашей добыче/создании; продажи — подтверждённые партии AdiBags. Изменение золота учитывает все причины.')}
    }
end
function addon:OpenSirusJournal()
    if mod:IsEnabled() then mod:OpenJournal() else addon:OpenOptions('modules','SirusJournal') end
end
