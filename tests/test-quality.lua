-- Isolated tests of the real ItemButton prototype, with 3.3.5-style API stubs.
local file = arg[1]
local unpackValues = unpack or table.unpack
local tests, messages = 0, {}
local function check(condition, name) assert(condition, name); tests = tests + 1 end
local function equal(a,b,name) check(a==b,name.." ("..tostring(a).." vs "..tostring(b)..")") end
local function texture(layer)
    local t = {layer=layer,visible=false,points={}}
    function t:SetTexture(...) self.tex={...} end
    function t:GetTexture() return self.tex and self.tex[1] end
    function t:SetBlendMode(v) self.blend=v end
    function t:SetVertexColor(...) self.color={...} end
    function t:SetPoint(...) self.points[#self.points+1]={...} end
    function t:SetAllPoints(v) self.all=v end
    function t:SetTexCoord(...) self.coords={...} end
    function t:SetAlpha(v) self.alpha=v end
    function t:SetHeight(v) self.height=v end
    function t:SetWidth(v) self.width=v end
    function t:Show() self.visible=true end
    function t:Hide() self.visible=false end
    function t:IsShown() return self.visible end
    return t
end
local colors={
 [0]={.62,.62,.62},[1]={1,1,1},[2]={.12,1,0},[3]={0,.44,.87},
 [4]={.64,.21,.93},[5]={1,.5,0},[6]={.9,.8,.5},[7]={.9,.8,.5},
 [8]={.9,.1,.2}
}
ITEM_QUALITY_POOR=0
ITEM_QUALITY_UNCOMMON=2
BANK_CONTAINER=-1
KEYRING_CONTAINER=-2
TEXTURE_ITEM_QUEST_BANG="QUEST_BANG"
TEXTURE_ITEM_QUEST_BORDER="QUEST_BORDER"
local q, fallback, isQuestItem, questId, isActive, marked
local calls, lastItemInfo = 0
function GetContainerItemInfo() return "icon",1,false,q end
function GetItemInfo(id) calls=calls+1;lastItemInfo=id;return "name","link",fallback end
function GetItemQualityColor(i) return unpackValues(colors[i] or {}) end
function GetContainerItemQuestInfo() return isQuestItem,questId,isActive end
function GetBuildInfo() return "3.3.5","12340","",30300 end
function hooksecurefunc(obj,k,fn)
    local old=obj[k]
    obj[k]=function(...) local result=old(...);fn(...);return result end
end
function wipe(t) for k in pairs(t) do t[k]=nil end end
local function run(useMasque)
    local clock, drivers = 0, {}
    function GetTime() return clock end
    function CreateFrame(kind)
        equal(kind, "Frame", "shared driver frame")
        local f = {shown=true}
        function f:SetScript(name, script) self[name]=script end
        function f:Show() self.shown=true end
        function f:Hide() self.shown=false end
        function f:IsShown() return self.shown end
        drivers[#drivers+1]=f
        return f
    end
    local function tick(time)
        clock=time
        for _,f in ipairs(drivers) do if f.shown then f.OnUpdate(f,.1) end end
    end
    local classes={}
    local vendor={}
    function vendor:IsMarkedSlot() return marked end
    local addon={ITEM_SIZE=37,BAG_IDS={BANK={[-1]=true}},L={["Backpack button"]="Backpack",["Bank button"]="Bank"},db={profile={qualityHighlight=true,qualityShimmer=true,qualityOpacity=1,dimJunk=true,questIndicator=true}}}
    local groups={}
    local masque={}
    function masque:Group(_,name)
        local g={db={Disabled=false},Buttons={},added=0}
        function g:AddButton(b,d) self.Buttons[b]=d;self.added=self.added+1 end
        function g:RemoveButton(b) self.Buttons[b]=nil end
        function g:ReSkin() end
        function g:__Disable() self.db.Disabled=true end
        groups[name]=g
        return g
    end
    function masque:GetNormal(b) return b.NormalTexture end
    function LibStub(name) if name=="Masque" then return useMasque and masque end return {} end
    function addon:NewClass(name,parent)
        local p={}
        if classes[parent] then setmetatable(p,{__index=classes[parent].prototype}) end
        local c={prototype=p}
        classes[name]=c;return c,p
    end
    function addon:GetClass(n) return classes[n] end
    function addon:GetModule(n) if n=="SirusVendor" then return vendor end end
    function addon:CreatePool() return {} end
    function addon:SendMessage(name) messages[#messages+1]=name end
    function addon:OnInitialize() end
    assert(loadfile(file))("AdiBags",addon)
    local p=classes.ItemButton.prototype
    local function newButton(bank)
        local b=setmetatable({bag=bank and -1 or 0,slot=1,hasItem=true,itemId=7,itemLink="item:7",IconTexture=texture("BORDER"),IconQuestTexture=texture("OVERLAY"),NormalTexture=texture("ARTWORK"),textures=0}, {__index=bank and classes.BankItemButton.prototype or p})
        function b:IsVisible() return self.visible~=false end
        function b:UnregisterAllEvents() end
        function b:UnregisterAllMessages() end
        function b:CreateTexture(_,layer) self.textures=self.textures+1;return texture(layer) end
        return b
    end
    local b=newButton(false)
    local profile=addon.db.profile
    local function assertOutline(button,visible,color,alpha)
        if not visible and not button.qualityOutline then return end
        local rim=button.qualityOutline
        equal(rim:IsShown(),visible,"visibility")
        if visible then
            equal(rim.layer,"OVERLAY","own layer")
            equal(rim.blend,"BLEND","solid blend")
            equal(rim.all,button.IconTexture,"anchored to icon")
            check(rim:GetTexture():find("SirusQualityRim", 1, true),"beveled rim")
            for i=1,3 do equal(rim.color[i],color[i],"quality color") end
            equal(rim.color[4],alpha,"alpha")
        elseif button.qualityWave then
            check(not button.qualityWave:IsShown(),"wave hidden with rim")
        end
    end
    q=3;fallback=nil;isQuestItem=nil;questId=nil;isActive=nil;marked=false
    b:UpdateBorder()
    assertOutline(b,true,colors[3],1)
    equal(b.textures,2,"one rim and one shimmer")
    equal(#drivers,1,"one shared driver")
    equal(b.qualityWave.blend,"ADD","additive wave")
    equal(b.qualityWave.all,b.IconTexture,"wave anchored to icon")
    check(b.qualityWave:GetTexture():find("SirusQualityWave",1,true),"atlas")
    check(not b.qualityWave:IsShown(),"no initial flash")
    local start = 10-b.qualityWaveOffset
    tick(start+.4)
    check(b.qualityWave:IsShown(),"active during wave")
    check(b.qualityWave.alpha>0 and b.qualityWave.alpha<=.38,"subtle alpha")
    local oldFrame = b.qualityWaveFrame
    tick(start+.8)
    check(b.qualityWaveFrame~=oldFrame,"wave travels")
    for _,v in ipairs(b.qualityWave.coords) do check(v>=0 and v<=1,"valid UV") end
    tick(start+2)
    check(not b.qualityWave:IsShown(),"long idle with no glow")
    profile.qualityShimmer=false;b:UpdateBorder()
    check(not drivers[1]:IsShown(),"driver stops when disabled")
    assertOutline(b,true,colors[3],1)
    profile.qualityShimmer=true;b:UpdateBorder()
    tick(start+10+.5);check(b.qualityWave:IsShown(),"wave restarts")
    local second=newButton(false);second.slot=2;second:UpdateBorder()
    equal(#drivers,1,"driver shared")
    check(second.qualityWaveOffset~=b.qualityWaveOffset,"stagger adjacent slots")
    second:OnHide();check(not second.qualityWave:IsShown(),"hide stops second wave")
    b:OnHide();check(not drivers[1]:IsShown(),"driver sleeps with closed bag")
    b:UpdateBorder()
    b.visible=false;tick(start+11)
    check(not drivers[1]:IsShown(),"invisible parent cleanup")
    b.visible=true;b:UpdateBorder()
    q=2;b:UpdateBorder();check(not b.qualityWave:IsShown(),"green static")
    check(not drivers[1]:IsShown(),"no animations for green")
    local before=calls
    for i=0,8 do
        q=i;b:UpdateBorder();assertOutline(b,true,colors[i],1)
        if i==0 then check(b.qualityJunkShade:IsShown(),"dim junk");equal(b.qualityJunkShade.layer,"ARTWORK","shade below overlays") else if b.qualityJunkShade then check(not b.qualityJunkShade:IsShown(),"clear shade") end end
    end
    equal(calls,before,"no GetItemInfo call for known slot quality")
    equal(b.textures,3,"no extra textures after repeated updates")
    profile.qualityOpacity=.45;b:UpdateBorder();assertOutline(b,true,colors[8],.45)
    tick(start+20+.5);check(b.qualityWave.alpha<=.38*.45,"shimmer respects opacity")
    profile.qualityOpacity=0;b:UpdateBorder();assertOutline(b,false)
    profile.qualityOpacity=1;profile.qualityHighlight=false;b:UpdateBorder();assertOutline(b,false)
    profile.qualityHighlight=true;q=0;profile.dimJunk=false;b:UpdateBorder();assertOutline(b,true,colors[0],1);check(not b.qualityJunkShade:IsShown(),"shade disabled")
    profile.dimJunk=true;q=2;questId=42;isActive=false;b:UpdateBorder("QUEST_ACCEPTED");check(b.IconQuestTexture:IsShown(),"quest bang visible");equal(b.IconQuestTexture:GetTexture(),TEXTURE_ITEM_QUEST_BANG,"quest glyph unchanged");assertOutline(b,true,colors[2],1);equal(messages[#messages],"AdiBags_UpdateBorder","event notification")
    profile.questIndicator=false;b:UpdateBorder();check(not b.IconQuestTexture:IsShown(),"quest off");assertOutline(b,true,colors[2],1)
    profile.questIndicator=true;questId=nil;isQuestItem=true;b:UpdateBorder();assertOutline(b,true,colors[2],1)
    if useMasque then
        check(not b.IconQuestTexture:IsShown() or b.IconQuestTexture:GetTexture()==TEXTURE_ITEM_QUEST_BORDER,"skin quest texture")
        equal(b.NormalTexture.color[1],.9,"quest gold normal")
        groups.Backpack:ReSkin();assertOutline(b,true,colors[2],1)
        groups.Backpack:__Disable();assertOutline(b,true,colors[2],1)
        groups.Backpack.db.Disabled=false
    else
        check(b.IconQuestTexture:IsShown(),"active quest border")
    end
    isQuestItem=nil;marked=true;q=4;b:UpdateBorder();assertOutline(b,true,colors[4],1)
    profile.qualityHighlight=false;b:UpdateBorder();assertOutline(b,false)
    if not useMasque then check(b.IconQuestTexture:IsShown(),"old marked glow without outline") end
    marked=false;profile.qualityHighlight=true
    q=-1;fallback=nil;b:UpdateBorder();assertOutline(b,false)
    fallback=5;b:UpdateBorder();assertOutline(b,true,colors[5],1);equal(lastItemInfo,"item:7","fallback uses instance link")
    q=99;b:UpdateBorder();assertOutline(b,false)
    q=0;b:UpdateBorder();b.hasItem=false;b.itemId=nil;b:UpdateBorder()
    assertOutline(b,false);check(not b.qualityJunkShade:IsShown(),"empty slot shade cleared")
    b.hasItem=true;b.itemId=7;q=3;b:UpdateBorder();b:OnRelease();assertOutline(b,false);check(not b.qualityJunkShade:IsShown(),"release clears shade");check(not drivers[1]:IsShown(),"release stops ticker")
    local empty=newButton(false);empty.hasItem=false;empty.itemId=nil;empty:UpdateBorder();equal(empty.textures,0,"empty slots allocate no outline")
    local bank=newButton(true);q=5;bank:UpdateBorder();assertOutline(bank,true,colors[5],1)
    profile.qualityHighlight=false;bank:UpdateBorder();assertOutline(bank,false)
end
run(false)
run(true)
print("PASS: "..tests.." assertions (native and mocked Masque, item/bank/pool/quality and settings)")
