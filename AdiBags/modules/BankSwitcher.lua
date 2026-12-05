--[[
AdiBags - Adirelle's bag addon.
Copyright 2010-2012 Adirelle (adirelle@gmail.com)
All rights reserved.
--]]

local addonName, addon = ...
local L = addon.L

--<GLOBALS
local _G = _G
local GameTooltip = _G.GameTooltip
local UseContainerItem = _G.UseContainerItem
--GLOBALS>

local mod = addon:NewModule('BankSwitcher', 'AceEvent-3.0')
mod.uiName = L['Bank Switcher']
local ru = GetLocale()=="ruRU"
mod.uiDesc = ru and "Ctrl + ПКМ по заголовку раздела при открытом банке: перенос вещей между сумками и банком. Обычный ПКМ скрывает раздел." or "Ctrl-right-click a section with the bank open to move its items. Plain right-click hides the section."

function mod:OnEnable()
    self:RegisterMessage('AdiBags_InteractingWindowChanged')
    self:AdiBags_InteractingWindowChanged('OnEnable', addon:GetInteractingWindow())
end

function mod:OnDisable()
    addon.UnregisterAllSectionHeaderScripts(self)
end

function mod:OnEnterSectionHeader(_, header)
    local convenience = addon:GetModule('SirusConvenience', true)
    if GetCursorInfo() or (convenience and convenience:IsEnabled()) then return end
    GameTooltip:SetOwner(header, 'ANCHOR_RIGHT', 0, 0)
    GameTooltip:AddLine(ru and 'Ctrl + ПКМ: перенос раздела в банк / сумки' or 'Ctrl-right-click: move section items')
    GameTooltip:Show()
end

function mod:OnLeaveSectionHeader(_, header)
    if GameTooltip:GetOwner() == header then
        GameTooltip:Hide()
    end
end

function mod:OnClickSectionHeader(_, header, button)
    if button == "RightButton" and IsControlKeyDown() and not IsShiftKeyDown() and not IsAltKeyDown() and not InCombatLockdown() and not GetCursorInfo() and not addon.globalLock and addon:GetInteractingWindow() == "BANKFRAME" then
        for slotId, bag, slot in header.section:IterateContainerSlots() do
            UseContainerItem(bag, slot)
        end
    end
end

function mod:AdiBags_InteractingWindowChanged(_, new, old)
    if new == "BANKFRAME" then
        addon.RegisterSectionHeaderScript(self, 'OnEnter', 'OnEnterSectionHeader')
        addon.RegisterSectionHeaderScript(self, 'OnLeave', 'OnLeaveSectionHeader')
        addon.RegisterSectionHeaderScript(self, 'OnClick', 'OnClickSectionHeader')
    elseif old == "BANKFRAME" then
        addon.UnregisterAllSectionHeaderScripts(self)
    end
end