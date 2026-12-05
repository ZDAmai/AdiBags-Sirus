-- Sirus Edition: visual settings only; preserves native item click paths.
local addonName, addon = ...
local L = addon.L
local mod = addon:NewModule('SirusConvenience', 'AceEvent-3.0')
mod.uiName = L['Inventory shortcuts']
mod.uiDesc = L['Quick empty-slot toggle and section header shortcuts.']
local buttons = {}
local function UpdateButton(button)
    if not button.sirusGlyph then
        button:SetText("")
        button.sirusGlyph = button:CreateTexture(nil,"OVERLAY")
        button.sirusGlyph:SetSize(15,15); button.sirusGlyph:SetPoint("CENTER")
    end
    button.sirusGlyph:SetTexture(addon.db.profile.virtualStacks.freeSpace and [[Interface\AddOns\AdiBags\assets\SirusSingle]] or [[Interface\AddOns\AdiBags\assets\SirusGrid]])
end
function mod:UpdateButtons()
    for button in pairs(buttons) do UpdateButton(button) end
end
function mod:OnEnable()
    addon:HookBagFrameCreation(self, 'OnBagFrameCreated')
    self:RegisterMessage('AdiBags_ConfigChanged', 'UpdateButtons')
    self:RegisterMessage('AdiBags_FiltersChanged', 'UpdateButtons')
    addon.RegisterSectionHeaderScript(self, 'OnClick', 'HeaderClick')
    addon.RegisterSectionHeaderScript(self, 'OnEnter', 'HeaderEnter')
    addon.RegisterSectionHeaderScript(self, 'OnLeave', 'HeaderLeave')
    for button in pairs(buttons) do UpdateButton(button); button:Show() end
end
function mod:OnDisable()
    addon.UnregisterAllSectionHeaderScripts(self)
    for button in pairs(buttons) do button:Hide() end
end
function mod:OnBagFrameCreated(bag)
    local container = bag:GetFrame()
    local button = CreateFrame('Button', nil, container, 'UIPanelButtonTemplate')
    button:SetSize(20, 20)
    button:SetScript('OnClick', function()
        if InCombatLockdown() then return end
        local profile = addon.db.profile
        profile.virtualStacks.freeSpace = not profile.virtualStacks.freeSpace
        mod:SendMessage('AdiBags_FiltersChanged', true)
        LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
    end)
    container:AddHeaderWidget(button, 6)
    addon.SetupTooltip(button, function(_, tooltip)
        tooltip:AddLine(L['Merge free space'])
        tooltip:AddLine(addon.db.profile.virtualStacks.freeSpace and L['Empty slots: merged'] or L['Empty slots: separate'], 1, 1, 1)
        tooltip:AddLine(L['Click to switch empty-slot display.'])
    end)
    buttons[button] = true
    UpdateButton(button)
end
local sortingMenu
function addon:OpenSirusSortMenu(anchor,section)
    if InCombatLockdown() or GetCursorInfo() or not EasyMenu then return end
    if not sortingMenu then sortingMenu=CreateFrame('Frame',addonName..'SirusSortMenu',UIParent,'UIDropDownMenuTemplate') end
    local ru=GetLocale()=='ruRU'
    local p=self.db.profile
    local key=section and section.container.name..':'..section.key
    local order,asc=self:GetSirusSortSpec(section)
    local function set(o,a)
        if InCombatLockdown() or GetCursorInfo() then return end
        if key then p.sirusSectionSort[key]={order=o,ascending=a} else p.sortingOrder=o;p.sortAscending=a end
        addon:SendMessage('AdiBags_OrderChanged')
        LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
    end
    local list={{text=section and section.name or (ru and 'Сортировка' or 'Sorting'),isTitle=true,notCheckable=true}}
    if key then list[#list+1]={text=ru and 'Как в общих настройках' or 'Use global order',checked=not p.sirusSectionSort[key],func=function()
        if InCombatLockdown() or GetCursorInfo() then return end
        p.sirusSectionSort[key]=nil;addon:SendMessage('AdiBags_OrderChanged')
    end} end
    local choices=self:GetSirusSortChoices()
    for _,v in ipairs({'default','byName','byQuality','byQualityAndLevel','byLevel','byCount','byType','byValue','byVendor','byVendorUnit','byAuction','byAuctionUnit'}) do
        local v=v
        list[#list+1]={text=choices[v],checked=order==v,func=function() set(v,asc) end}
    end
    list[#list+1]={text=ru and 'По возрастанию' or 'Ascending',checked=asc,func=function() set(order,not asc) end}
    EasyMenu(list,sortingMenu,anchor,0,0,'MENU',2)
end
function mod:HeaderClick(_, header, mouseButton)
    if GetCursorInfo() or InCombatLockdown() or header.sirusDragging or (header.sirusDragEnded and GetTime()-header.sirusDragEnded < .15) then return end
    if mouseButton=='RightButton' and not IsControlKeyDown() and not IsAltKeyDown() then
        if IsShiftKeyDown() then addon:OpenSirusSortMenu(header,header.section) else header.section:SetCollapsed(true) end
    end
end
function mod:HeaderEnter(_, header)
    if GetCursorInfo() then return end
    GameTooltip:SetOwner(header, 'ANCHOR_TOPLEFT')
    GameTooltip:AddLine(header.section.name, 1, 1, 1)
    local cfg = addon.db.profile.sirusLayout
    if cfg.enabled and cfg.fold then GameTooltip:AddLine(GetLocale() == 'ruRU' and 'ЛКМ: свернуть / развернуть' or 'Left-click: fold / unfold') end
    if cfg.enabled and cfg.reorder then GameTooltip:AddLine(GetLocale() == 'ruRU' and 'Alt + перетаскивание: изменить порядок' or 'Alt + drag: reorder') end
    GameTooltip:AddLine(GetLocale()=='ruRU' and 'Shift + ПКМ: сортировка раздела' or 'Shift + right-click: section sorting')
    GameTooltip:AddLine(L['Right-click to hide. Use V to show again.'])
    local bank = addon:GetModule('BankSwitcher', true)
    if bank and bank:IsEnabled() and addon:GetInteractingWindow() == 'BANKFRAME' then
        GameTooltip:AddLine(GetLocale()=='ruRU' and 'Ctrl + ПКМ: перенос раздела между сумками и банком' or 'Ctrl-right-click: move section items between bags and bank')
    end
    GameTooltip:Show()
end
function mod:HeaderLeave(_, header)
    if GameTooltip:GetOwner() == header then GameTooltip:Hide() end
end
