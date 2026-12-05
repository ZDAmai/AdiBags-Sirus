-- Load real core, settings, and every first-party module under minimal 3.3.5 API stubs.
-- This is a structure/dispatch regression test, not a live Sirus client simulation.
local root = arg[1] or "AdiBags"
local function load(name, addon)
    local f=assert(loadfile(root.."/"..name))
    return f("AdiBags",addon)
end
local assertions=0
local function check(v,msg) assert(v,msg); assertions=assertions+1 end
local function equal(a,b,msg) check(a==b,msg.." ("..tostring(a).." vs "..tostring(b)..")") end
unpack=unpack or table.unpack
loadstring=loadstring or _G.load
function wipe(t) for k in pairs(t) do t[k]=nil end return t end
function strjoin(sep,...) return table.concat({...},sep) end
function strsplit(sep,s) local t={};for x in (s..sep):gmatch("(.-)"..sep) do t[#t+1]=x end;return unpack(t) end
strmatch=string.match;format=string.format;tinsert=table.insert;tremove=table.remove
floor=math.floor;ceil=math.ceil;max=math.max;min=math.min
local combat=false
function InCombatLockdown() return combat end
function GetLocale() return arg[2] or "ruRU" end
function GetAddOnMetadata(_,key) if key=="Version" then return "TEST_VERSION" end end
function GetBuildInfo() return "3.3.5","12340","",30300 end
function GetCursorInfo() end
local ctrl,shift,alt=false,false,false
function IsControlKeyDown() return ctrl end
function IsShiftKeyDown() return shift end
function IsAltKeyDown() return alt end
function IsModifierKeyDown() return ctrl or shift or alt end
function GetTime() return 100 end
function IsAddOnLoaded() return false end
function GetRealmName() return "Neverest x3" end
function UnitLevel() return 80 end
function geterrorhandler() return function(e) error(e) end end
function GetInventoryItemID() end
function GetItemInfo(id) return "Test "..tostring(id),"item:"..tostring(id),2,35,20,"Armor","Plate",1,"INVTYPE_HEAD","icon",100 end
local slots={[0]={101,102}}
local counts={[101]=1,[102]=1}
function GetContainerNumSlots(bag) return #(slots[bag] or {}) end
function GetContainerItemID(bag,slot) return slots[bag] and slots[bag][slot] end
function GetItemCount(id, bank) return counts[id] or 0 end
function GetContainerItemLink(bag,slot) local id=GetContainerItemID(bag,slot); return id and "item:"..id end
function GetContainerItemInfo(bag,slot) if GetContainerItemID(bag,slot) then return "icon",1,false,2 end end
function GetContainerItemQuestInfo() end
function GetContainerNumFreeSlots() return 0,0 end
function GetNumEquipmentSets() return 0 end
function GetItemQualityColor() return 1,1,1 end
function GetCurrencyListInfo() end
function GetCurrencyListSize() return 0 end
function hooksecurefunc() end
function IsInventoryItemLocked() return false end
BACKPACK_CONTAINER=0;BANK_CONTAINER=-1;KEYRING_CONTAINER=-2
NUM_BAG_SLOTS=4;NUM_BANKBAGSLOTS=7;NUM_BANKGENERIC_SLOTS=28;NUM_CONTAINER_FRAMES=13
ITEM_QUALITY_POOR=0;ITEM_QUALITY_UNCOMMON=2
bit={band=function() return 0 end}
UIParent={GetWidth=function() return 1100 end,GetHeight=function() return 800 end}
local function font()
    local f={size=12,color={1,1,1},file="font"}
    function f:GetFont() return self.file,self.size end
    function f:SetFont(file,size) self.file,self.size=file,size end
    function f:GetTextColor() return unpack(self.color) end
    function f:SetTextColor(...) self.color={...} end
    function f:SetFontObject(other) if type(other)=="table" then self.file,self.size=other:GetFont(); self.color={other:GetTextColor()} end end
    return f
end
CreateFont=function() return font() end
GameFontNormalLeft=font();GameFontHighlightLarge=font();NumberFontNormalLarge=font()
AceGUIWidgetLSMlists={background={["Blizzard Tooltip"]="Blizzard Tooltip"},border={["Blizzard Tooltip"]="Blizzard Tooltip"}}
local moduleMap, moduleOrder, messages={}, {}, {}
local function noop() end
local function common(o)
    o._enabled=true
    function o:IsEnabled() return self._enabled end
    function o:SetEnabledState(v) self._enabled=not not v end
    function o:Enable() self._enabled=true end
    function o:Disable() self._enabled=false end
    function o:SendMessage(name,...) messages[#messages+1]=name end
    o.RegisterEvent=noop;o.RegisterMessage=noop;o.RegisterBucketEvent=noop;o.RegisterBucketMessage=noop
    o.UnregisterEvent=noop;o.UnregisterMessage=noop;o.UnregisterAllMessages=noop;o.CancelAllTimers=noop
    o.ScheduleTimer=function() return 1 end;o.CancelTimer=noop
    o.Debug=noop
    return o
end
local addon=common({})
function addon:SetDefaultModuleState() end
function addon:SetDefaultModulePrototype() end
function addon:NewModule(name,proto,...)
    local mod=common({name="AdiBags_"..name,moduleName=name})
    if type(proto)=="table" then setmetatable(mod,{__index=proto}) end
    moduleMap[name]=mod;moduleOrder[#moduleOrder+1]=name
    return mod
end
function addon:GetModule(name,silent) if not silent then assert(moduleMap[name],name) end return moduleMap[name] end
function addon:IterateModules()
    local i=0
    return function() i=i+1; local name=moduleOrder[i];if name then return name,moduleMap[name] end end
end
local categories={}
function addon:SetCategoryOrder(name,order) categories[name]=order end
function addon:SetCategoryOrders(values) for k,v in pairs(values) do categories[k]=v end end
function addon:IterateCategories() return pairs(categories) end
function addon:GetCategoryOrder(name) return categories[name] or 0 end
function addon:CreateBagAnchor() self.anchor={IsShown=function() return false end,Hide=noop} end
function addon:GetSirusSortChoices() return {default="Default",byName="Name",byValue="Value"} end
local function defaults(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do if k~="*" then out[k]=defaults(v) end end
    if t["*"]~=nil then setmetatable(out,{__index=function(_,k) if k~="*" then return defaults(t["*"]) end end}) end
    return out
end
local function db(default)
    local d=defaults(default)
    d.profile=d.profile or {};d.char=d.char or {};d.global=d.global or {};d.sv={namespaces={}}
    function d:RegisterNamespace(name,values) return db(values) end
    d.RegisterCallback=noop;d.defaults=default
    return d
end
load("libs/LibStub/LibStub.lua")
local function lib(name,t) local v=LibStub:NewLibrary(name,1);for k,x in pairs(t or {}) do v[k]=x end;return v end
lib("CallbackHandler-1.0",{New=function() return {Fire=noop} end})
load("libs/AceConfig-3.0/AceConfigRegistry-3.0/AceConfigRegistry-3.0.lua")
local registry=LibStub("AceConfigRegistry-3.0")
local dialogs={path={},opened=false}
function dialogs:SetDefaultSize(_,w,h) self.width=w;self.height=h end
function dialogs:Open() self.opened=true end
function dialogs:Close() if self.opened then self.opened=false;return true end end
function dialogs:SelectGroup(_,...) self.path={...} end
dialogs.AddToBlizOptions=noop
dialogs=lib("AceConfigDialog-3.0",dialogs)
-- Use the actual registered table validator (the rest of the dialogue is mocked).
lib("AceConfig-3.0",{RegisterOptionsTable=function(_,name,options) registry:RegisterOptionsTable(name,options) end})
lib("AceDBOptions-3.0",{GetOptionsTable=function() return {type="group",name="Profiles",args={}} end})
lib("AceDB-3.0",{New=function(_,_,d) return db(d) end})
lib("AceAddon-3.0",{NewAddon=function() return addon end,GetAddon=function() end})
lib("AceEvent-3.0",{SendMessage=noop,RegisterMessage=noop})
lib("AceTimer-3.0",{ScheduleTimer=noop})
lib("AceConsole-3.0",{RegisterChatCommand=noop})
lib("LibCompat-1.0",{})
lib("LibItemUpgradeInfo-1.0",{GetUpgradedItemLevel=function() end})
local LSM=lib("LibSharedMedia-3.0",{MediaType={FONT="font",BACKGROUND="background",BORDER="border"},
    HashTable=function() return {Default="font"} end,Fetch=function() return "font" end})
lib("LibBabble-Inventory-3.0",{GetLookupTable=function() return setmetatable({},{__index=function(_,k) return k end}) end})
load("Fonts.lua",addon)
load("Localization.lua",addon)
load("AdiBags.lua",addon)
function addon:CreateBagAnchor() self.anchor={IsShown=function() return false end,Hide=noop} end
load("Options.lua",addon)
-- Only first-party Lua modules, in TOC order (widgets tested separately).
for line in io.lines(root.."/AdiBags.toc") do
    if line:match("^modules\\") or line=="DefaultFilters.lua" then load((line:gsub("\\","/")),addon) end
end
addon:OnInitialize()
for _,mod in addon:IterateModules() do if mod.OnInitialize then mod:OnInitialize() end;mod._enabled=true end
addon._enabled=true
addon:UpdateFilters()
local o=addon:GetOptions()
registry:ValidateOptionsTable(o,"AdiBags")
check(o.name():find("TEST_VERSION",1,true),"version comes from TOC")
for _,p in ipairs({"home","bags","skin","items","filters","controls","info","trade","profiles","transfer"}) do check(o.args[p]~=nil,"page "..p) end
local optionsRoutes={ItemLevel="items",SirusOrganizer="filters",SearchHighlight="controls",SirusConvenience="controls",SectionVisibilityDropdown="controls",BankSwitcher="controls",TidyBags="controls",CurrencyFrame="info",MoneyFrame="info",TooltipInfo="info",DataSource="info",SirusAuctionScan="info",SirusJournal="info",SirusVendor="trade",SirusAuctionQueue="trade",SirusTransfer="transfer"}
for mod,route in pairs(optionsRoutes) do check(o.args[route].args[mod]~=nil,"route "..mod); addon:OpenOptions("modules",mod);equal(dialogs.path[1],route,"legacy module route "..mod);equal(dialogs.path[2],mod,"legacy child "..mod) end
addon:OpenOptions("modules","SirusLayout");equal(dialogs.path[1],"info","layout legacy route")
addon:OpenOptions("nonsense");equal(dialogs.path[1],"home","unknown slash route")
addon:OpenOptions();check(not dialogs.opened,"close switch")
addon:OpenOptions("");equal(dialogs.path[1],"home","empty slash route")
for _,name in ipairs({"NewItem","SirusRules","SirusFavorites","FilterOverride","Junk","Equipment","ItemSets","ItemCategory","Key","Quest"}) do
    check(o.args.filters.args[name]~=nil,"filter page "..name)
    check(o.args.filters.args[name.."Basic"]==nil,"no duplicated old page "..name)
end
-- Walk the exact configuration tree, resolve accessors just like AceConfigDialog.
local function infoAt(path)
    local g=o;local handler=o.handler;local inherited={}
    for _,k in ipairs(path) do
        g=assert(g.args[k],k)
        handler=g.handler or handler
        for _,field in ipairs({"get","set","disabled"}) do if g[field]~=nil then inherited[field]=g[field] end end
    end
    local info={handler=handler,option=g,arg=g.arg,type=g.type}
    for i,k in ipairs(path) do info[i]=k end
    return g,info,inherited
end
local function call(member,info,...)
    if type(member)=="function" then return member(info,...) end
    if type(member)=="string" then return assert(info.handler[member],member)(info.handler,info,...) end
    return member
end
local function write(path,v,...)
    local g,i,inherited=infoAt(path)
    return call(g.set or inherited.set or "Set",i,v,...)
end
local function read(path,...)
    local g,i,inherited=infoAt(path)
    return call(g.get or inherited.get or "Get",i,...)
end
local function disabled(path)
    local g,i,inherited=infoAt(path)
    local value=g.disabled
    if value==nil then value=inherited.disabled end
    return not not call(value,i)
end
local p=addon.db.profile
write({"items","quality","qualityShimmer"},false)
equal(p.qualityShimmer,false,"quality toggle writes correct key")
equal(read({"items","quality","qualityShimmer"}),false,"quality toggle reads correct key")
write({"items","quality","qualityHighlight"},false)
check(disabled({"items","quality","qualityShimmer"}),"disabled shimmer when border off")
check(not disabled({"items","quality","dimJunk"}),"junk shade independent")
write({"items","quality","qualityHighlight"},true)
write({"bags","size","rowWidth","Backpack"},9)
equal(p.rowWidth.Backpack,9,"nested setting path preserved")
write({"bags","windows","bags"},"Bank",false)
equal(p.bags.Bank,false,"multi-select bag config path")
check(disabled({"items","sort","sortAscending"}),"default sort direction not effective")
write({"items","sort","sortingOrder"},"byName")
check(not disabled({"items","sort","sortAscending"}),"named sort direction active")
write({"items","sort","sortAscending"},true)
equal(p.sortAscending,true,"sort direction change")
local layout=moduleMap.SirusLayout
layout.RefreshLayout=noop;layout.RefreshStats=noop
write({"skin","presets","theme"},"sirus")
check(disabled({"skin","background","backpackColor"}),"preset colors guarded")
write({"skin","presets","theme"},"custom")
check(not disabled({"skin","background","backpackColor"}),"custom colors editable")
write({"skin","background","backpackColor"},.2,.3,.4,.5)
equal(p.skin.BackpackColor[3],.4,"custom Blue channel")
check(not disabled({"skin","bagFont","color"}),"font color editable in all themes")
write({"info","footer","usage"},false)
check(disabled({"info","footer","freeSlots"}),"free slots display depends on usage")
write({"info","footer","value"},false)
check(disabled({"info","footer","shortMoney"}),"short money depends on value")
check(not disabled({"info","footer","priceSource"}),"sort price source remains useful")
write({"skin","presets","enabled"},false)
check(disabled({"skin","presets","reference"}),"layout feature dependency")
check(disabled({"bags","layout","compact"}),"compact feature dependency")
write({"skin","presets","enabled"},true)
local itemLevel=moduleMap.ItemLevel
itemLevel._enabled=false;p.modules.ItemLevel=false
check(not disabled({"items","ItemLevel"}),"disabled module page accessible")
check(not disabled({"items","ItemLevel","_enabled"}),"enable toggle accessible")
check(disabled({"items","ItemLevel","minLevel"}),"disabled module settings")
write({"items","ItemLevel","_enabled"},true)
check(itemLevel:IsEnabled() and p.modules.ItemLevel,"enabled module saved + actual")
check(not disabled({"items","ItemLevel","minLevel"}),"enabled module settings")
write({"items","ItemLevel","minLevel"},30)
equal(itemLevel.db.profile.minLevel,30,"namespaced module setting works")
local rules=moduleMap.SirusRules
local ruleBase={"filters","SirusRules","manage"}
write({"filters","SirusRules","manage","create"},"Test")
local r=rules.db.profile.rules[1];check(r~=nil,"rule creation")
check(disabled({"filters","SirusRules","gear","minStat"}),"stat amount dependency")
write({"filters","SirusRules","gear","statKey"},"strength")
check(not disabled({"filters","SirusRules","gear","minStat"}),"stat amount enabled")
write({"filters","SirusRules","match","minQuality"},"3");equal(r.minQuality,"3","named rarity")
write({"filters","SirusRules","match","minQuality"},"any");equal(r.minQuality,"","rarity unconstrained")
check(disabled({"filters","SirusRules","prices","priceSource"}),"price source dependency")
write({"filters","SirusRules","prices","minPrice"},"5")
check(not disabled({"filters","SirusRules","prices","priceSource"}),"price source active")
-- Traverse every option including module pages; evaluate metadata/accessors but never
-- execute trade actions. Covers the actual settings table, not a copied schema.
local leafCount=0
local function walk(group,path)
    for k,g in pairs(group.args or {}) do
        local nextPath={unpack(path)};nextPath[#nextPath+1]=k
        local _,info, inherited=infoAt(nextPath)
        local title=type(g.name)=="function" and g.name(info) or g.name
        check(type(title)=="string" and (g.type=="description" or title~=""),"readable option "..table.concat(nextPath,"/"))
        if type(g.desc)=="function" then g.desc(info) end
        local off=disabled(nextPath)
        if g.type=="group" then walk(g,nextPath)
        else
            leafCount=leafCount+1
            if g.type=="toggle" or g.type=="range" or g.type=="select" or g.type=="input" or g.type=="color" then
                local v=read(nextPath)
                if not off and g.type=="toggle" then check(type(v)=="boolean","boolean setting "..table.concat(nextPath,"/"))
                elseif not off and g.type=="range" then check(type(v)=="number","numeric setting "..table.concat(nextPath,"/")) end
            elseif g.type=="multiselect" then
                local values=call(g.values,info)
                if type(values)=="table" then for item in pairs(values) do read(nextPath,item) end end
            end
            if g.type=="select" then local values=call(g.values, info);check(type(values)=="table","select list "..table.concat(nextPath,"/")) end
        end
    end
end
walk(o,{})
print("Checked option leaves: "..leafCount)
-- Portable settings round-trip preserves new theme, wave, and rule values.
local transfer=moduleMap.SirusTransfer
local exported,err=transfer:Export()
check(type(exported)=="string",err or "exported settings")
local parsed=assert(transfer:Parse(exported))
equal(parsed.P.qualityShimmer,p.qualityShimmer,"export shimmer boolean")
equal(parsed.L.theme,p.sirusLayout.theme,"export actual theme")
equal(parsed.R[1].title,"Test","export category rule")
check(not transfer:Parse(exported.."broken"),"invalid import rejected")
local old=table.concat({"ADIBAGS-SIRUS:1","P|sortingOrder|byName","P|scale|1","L|theme|custom","L|enabled|true","L|reference|true","V|freeSpace|true","W|Backpack|10","W|Bank|10","END|8"},"\n")
local migrated=assert(transfer:Parse(old))
equal(migrated.L.theme,"sirus","legacy portable theme migrated")
check(migrated.P.sirusSettingsV2,"import migration marker")

-- Explicit auction mode never silently substitutes vendor prices.
p.sirusLayout.priceSource="auto";equal(addon:GetSirusValueSource(),"vendor","no cache auto fallback")
p.sirusLayout.priceSource="auction";equal(addon:GetSirusValueSource(),"auction","explicit auction source")
check(not addon:HasSirusAuctionPrices(),"scanner capability is not price data")
-- New item tracking: baseline, unseen closed bag loot, reset, disabled callback.
local new=moduleMap.NewItem
new:OnEnable();new:FirstUpdate()
check(not new:IsNew(101,"Backpack"),"first existing item not new")
check(not new:IsNew(102,"Backpack"),"second existing item not new")
slots[0][3]=103;counts[103]=1;new:UpdateBags({[0]=true},"BAG_UPDATE")
check(new:IsNew(103,"Backpack"),"closed bag receives newly looted item")
counts[103]=0;slots[0][3]=nil;new:UpdateBags({[0]=true},"BAG_UPDATE")
check(not new:IsNew(103,"Backpack"),"removed item clears mark")
new:Reset("Backpack");check(not new:IsNew(101,"Backpack"),"reset baseline")
check(not new:IsNew(101,"Missing"),"unknown bag safe")
new:OnDisable();new._enabled=false
slots[0][3]=104;counts[104]=1;new:UpdateBags({[0]=true},"BAG_UPDATE")
check(not new:IsNew(104,"Backpack"),"disabled tracker ignores events")
-- Bank header right-click conflict: only explicit modifier can transfer.
local moved=0;UseContainerItem=function() moved=moved+1 end
-- BankSwitcher captures native function at load, so re-load for this isolated test.
load("modules/BankSwitcher.lua",addon)
local bank=moduleMap.BankSwitcher
addon:UpdateInteractingWindow("BANKFRAME_OPENED")
local header={section={IterateContainerSlots=function() return ipairs({0}) end}}
-- Real iterator shape: slotId, bag, slot.
header.section.IterateContainerSlots=function() local done=false;return function() if not done then done=true;return 1,0,1 end end end
bank:OnClickSectionHeader(nil,header,"RightButton");equal(moved,0,"ordinary click does not move")
shift=true;bank:OnClickSectionHeader(nil,header,"RightButton");equal(moved,0,"sorting click does not move")
shift=false;ctrl=true;bank:OnClickSectionHeader(nil,header,"RightButton");equal(moved,1,"explicit bank shortcut works")
combat=true;bank:OnClickSectionHeader(nil,header,"RightButton");equal(moved,1,"no movement in combat")
combat=false;ctrl=false
-- Old profile values convert safely; disabled profile stays disabled.
p.enabled=false;addon:Reconfigure();check(not addon:IsEnabled(),"disabled profile remains disabled")
p.enabled=true;addon._enabled=true
p.laxOrdering=false;p.virtualStacks.notWhenTrading=false;p.skin.fontBagColor={.2,.3,.4};p.sirusSettingsV2=nil;p.sirusLayout.theme="custom";p.sirusLayout.reference=true;p.sirusLayout.enabled=true
addon:UpgradeProfile()
equal(p.laxOrdering,1,"invalid layout preference migrated")
equal(p.virtualStacks.notWhenTrading,1,"legacy stacking boolean")
equal(p.bagFont.b,.4,"legacy Blue preserved")
equal(p.sirusLayout.theme,"sirus","preserve legacy reference preset")
p.sirusLayout.theme="custom";addon:UpgradeProfile();equal(p.sirusLayout.theme,"custom","intentional custom theme persists")
p.virtualStacks.stackable=true;p.virtualStacks.incomplete=true;p.virtualStacks.notWhenTrading=4
check(not addon:ShouldStack({link="item:1",count=2,maxStack=20,itemId=1}),"separate stacks at bank")
print("PASS: "..assertions.." assertions (all first-party modules loaded, AceConfig schema, settings, routes, state and bug regressions)")
