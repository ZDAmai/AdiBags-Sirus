--[[
AdiBags - Adirelle's bag addon.
Copyright 2010-2011 Adirelle (adirelle@tagada-team.net)
All rights reserved.
--]]

local addonName, addon = ...

--<GLOBALS
local _G = _G
local BankButtonIDToInvSlotID = _G.BankButtonIDToInvSlotID
local BANK_CONTAINER = _G.BANK_CONTAINER
local ContainerFrame_UpdateCooldown = _G.ContainerFrame_UpdateCooldown
local format = _G.format
local GetContainerItemID = _G.GetContainerItemID
local GetContainerItemInfo = _G.GetContainerItemInfo
local GetContainerItemLink = _G.GetContainerItemLink
local GetContainerItemQuestInfo = _G.GetContainerItemQuestInfo
local GetContainerNumFreeSlots = _G.GetContainerNumFreeSlots
local GetItemInfo = _G.GetItemInfo
local GetItemQualityColor = _G.GetItemQualityColor
local IsInventoryItemLocked = _G.IsInventoryItemLocked
local ITEM_QUALITY_POOR = _G.ITEM_QUALITY_POOR
local KEYRING_CONTAINER = _G.KEYRING_CONTAINER
local next = _G.next
local pairs = _G.pairs
local select = _G.select
local SetItemButtonDesaturated = _G.SetItemButtonDesaturated
local StackSplitFrame = _G.StackSplitFrame
local TEXTURE_ITEM_QUEST_BANG = _G.TEXTURE_ITEM_QUEST_BANG
local TEXTURE_ITEM_QUEST_BORDER = _G.TEXTURE_ITEM_QUEST_BORDER
local tostring = _G.tostring
local wipe = _G.wipe
--GLOBALS>

local GetSlotId = addon.GetSlotId
local GetBagSlotFromId = addon.GetBagSlotFromId

local ITEM_SIZE = addon.ITEM_SIZE

local Masque = LibStub('Masque', true)
local AceTimer = LibStub('AceTimer-3.0')

--------------------------------------------------------------------------------
-- Button initialization
--------------------------------------------------------------------------------

local buttonClass, buttonProto = addon:NewClass("ItemButton", "Button", "ContainerFrameItemButtonTemplate", "AceEvent-3.0")

local childrenNames = { "Cooldown", "IconTexture", "IconQuestTexture", "Count", "Stock", "NormalTexture" }

function buttonProto:OnCreate()
    local name = self:GetName()
    for i, childName in pairs(childrenNames) do
        self[childName] = _G[name .. childName]
    end
    self:RegisterForDrag("LeftButton")
    self:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if not self.sirusJunkTarget then
        self.sirusJunkTarget = true
        self:HookScript("OnMouseUp", function(b, mouseButton)
            if mouseButton ~= "MiddleButton" and mouseButton ~= "Button4" and mouseButton ~= "Button5" then return end
            local vendor = addon:GetModule("SirusVendor", true)
            if vendor and vendor.HandleMarkMouse then vendor:HandleMarkMouse(b, mouseButton) end
        end)
        self:HookScript("OnEnter", function(b)
            local vendor = addon:GetModule("SirusVendor", true)
            if vendor and vendor.AddMarkTooltip then vendor:AddMarkTooltip(b) end
        end)
    end
    self:SetScript("OnShow", self.OnShow)
    self:SetScript("OnHide", self.OnHide)
    self:SetWidth(ITEM_SIZE)
    self:SetHeight(ITEM_SIZE)
end

function buttonProto:OnAcquire(container, bag, slot)
    self.container = container
    self.bag = bag
    self.slot = slot
    self.stack = nil
    self:SetParent(addon.itemParentFrames[bag])
    self:SetID(slot)
    self:FullUpdate()
end

do
    local buttonProtoHook = addon:GetClass("ItemButton").prototype
    local orig_OnAcquire = buttonProtoHook.OnAcquire

    function buttonProtoHook:OnAcquire(container, bag, slot)
        -- 1) vanilla AdiBags acquire
        orig_OnAcquire(self, container, bag, slot)

        -- 2) only if AddOnSkins is present, retrigger OnCreate hooks
        if IsAddOnLoaded("ElvUI") then
            -- safely unpack ElvUI (won't error if ElvUI is nil)
            local E, L, V, P, G = unpack(_G.ElvUI or {})
            local AS = E and E:GetModule("AddOnSkins", true)
            if AS then
                -- this will fire every hooksecurefunc(*, "OnCreate", …)
                self:OnCreate()
            end
        end
    end
end

function buttonProto:OnRelease()
    self.sirusSearchHidden=nil
    self:HideQualityOutline()
    if self.qualityJunkShade then self.qualityJunkShade:Hide() end
    self:SetSection(nil)
    self.container = nil
    self.itemId = nil
    self.itemLink = nil
    self.hasItem = nil
    self.texture = nil
    self.bagFamily = nil
    self.stack = nil
    self.isUpgrade = nil
    self.isDowngrade = nil
    self.beingSold = nil
    -- Reset Masque flags on button release
    self.masqueInitialized = false
    self.cachedNormalRegion = nil
end

function buttonProto:ToString()
    return format("Button-%s-%s", tostring(self.bag), tostring(self.slot))
end

function buttonProto:IsLocked()
    return select(3, GetContainerItemInfo(self.bag, self.slot))
end

--------------------------------------------------------------------------------
-- Generic bank button sub-type
--------------------------------------------------------------------------------

local bankButtonClass, bankButtonProto = addon:NewClass("BankItemButton", "ItemButton")
bankButtonClass.frameTemplate = "BankItemButtonGenericTemplate"

function bankButtonProto:IsLocked()
    return IsInventoryItemLocked(BankButtonIDToInvSlotID(self.slot))
end

--------------------------------------------------------------------------------
-- Pools and acquistion
--------------------------------------------------------------------------------

local containerButtonPool = addon:CreatePool(buttonClass)
local bankButtonPool = addon:CreatePool(bankButtonClass)

function addon:AcquireItemButton(container, bag, slot)
    if bag == BANK_CONTAINER then
        return bankButtonPool:Acquire(container, bag, slot)
    else
        return containerButtonPool:Acquire(container, bag, slot)
    end
end

-- Pre-spawn a bunch of buttons, when we are out of combat
-- because buttons created in combat do not work well
hooksecurefunc(addon, 'OnInitialize', function()
    addon:Debug('Prespawning buttons')
    containerButtonPool:PreSpawn(100)
end)

--------------------------------------------------------------------------------
-- Model data
--------------------------------------------------------------------------------

function buttonProto:SetSection(section)
    local oldSection = self.section
    if oldSection ~= section then
        if oldSection then
            oldSection:RemoveItemButton(self)
        end
        self.section = section
        return true
    end
end

function buttonProto:GetSection()
    return self.section
end

function buttonProto:GetItemId()
    return self.itemId
end

function buttonProto:GetItemLink()
    return self.itemLink
end

function buttonProto:GetCount()
    return select(2, GetContainerItemInfo(self.bag, self.slot)) or 0
end

function buttonProto:GetBagFamily()
    return self.bagFamily
end

local BANK_BAG_IDS = addon.BAG_IDS.BANK
function buttonProto:IsBank()
    return not not BANK_BAG_IDS[self.bag]
end

function buttonProto:IsStack()
    return false
end

function buttonProto:GetRealButton()
    return self
end

function buttonProto:SetStack(stack)
    self.stack = stack
end

function buttonProto:GetStack()
    return self.stack
end

local function SimpleButtonSlotIterator(self, slotId)
    if not slotId and self.bag and self.slot then
        return GetSlotId(self.bag, self.slot), self.bag, self.slot, self.itemId, select(2,GetContainerItemInfo(self.bag,self.slot)) or 0
    end
end

function buttonProto:IterateSlots()
    return SimpleButtonSlotIterator, self
end

--------------------------------------------------------------------------------
-- Scripts & event handlers
--------------------------------------------------------------------------------

function buttonProto:OnShow()
    self:RegisterEvent('BAG_UPDATE_COOLDOWN', 'UpdateCooldown')
    self:RegisterEvent('ITEM_LOCK_CHANGED', 'UpdateLock')
    self:RegisterEvent('QUEST_ACCEPTED', 'UpdateBorder')
    if self.UpdateSearch then
        self:RegisterEvent('INVENTORY_SEARCH_UPDATE', 'UpdateSearch')
    end
    self:RegisterEvent('UNIT_QUEST_LOG_CHANGED')
    self:RegisterMessage('AdiBags_UpdateAllButtons', 'Update')
    self:RegisterMessage('AdiBags_GlobalLockChanged', 'UpdateLock')
    self:FullUpdate()
end

function buttonProto:OnHide()
    self:StopQualityShimmer()
    self:UnregisterAllEvents()
    self:UnregisterAllMessages()
    if self.hasStackSplit and self.hasStackSplit == 1 then
        StackSplitFrame:Hide()
    end
end

function buttonProto:UNIT_QUEST_LOG_CHANGED(event, unit)
    if unit == "player" then
        self:UpdateBorder(event)
    end
end

--------------------------------------------------------------------------------
-- Display updating
--------------------------------------------------------------------------------

function buttonProto:CanUpdate()
    if not self:IsVisible() or addon.holdYourBreath then
        return false
    end
    return true
end

function buttonProto:FullUpdate()
    local bag, slot = self.bag, self.slot
    self.itemId = GetContainerItemID(bag, slot)
    self.itemLink = GetContainerItemLink(bag, slot)
    self.hasItem = not not self.itemId
    self.texture = GetContainerItemInfo(bag, slot)
    self.bagFamily = bag == KEYRING_CONTAINER and 256 or select(2, GetContainerNumFreeSlots(bag))
    self:Update()
end

function buttonProto:Update()
    if not self:CanUpdate() then
        return
    end

    -- icon & empty-slot handling
    local icon = self.IconTexture
    if self.texture then
        icon:SetTexture(self.texture)
        icon:SetTexCoord(0, 1, 0, 1)
    else
        if Masque then
            icon:SetTexCoord(12 / 64, 51 / 64, 12 / 64, 51 / 64)
            icon:SetTexture(nil)
        else
            icon:SetTexture([[Interface\BUTTONS\UI-EmptySlot]])
            icon:SetTexCoord(12 / 64, 51 / 64, 12 / 64, 51 / 64)
        end
    end

    -- bag-type tag
    local tag = (not self.itemId or addon.db.profile.showBagType) and addon:GetFamilyTag(self.bagFamily)
    if tag then
        self.Stock:SetText(tag)
        self.Stock:Show()
    else
        self.Stock:Hide()
    end

    ------------------------------------------------------------
    -- 1) upgrade‐overlay (lazy create + show/hide)
    ------------------------------------------------------------
    if self.isUpgrade then
        if not self.upgradeTexture then
            local t = self:CreateTexture(nil, "OVERLAY")
            t:SetTexture([[Interface\AddOns\AdiBags\assets\UpgradeArrow.tga]])
            t:SetPoint("TOPLEFT", self.IconTexture, 10, -2)
            t:SetSize(18, 18)
            self.upgradeTexture = t
        end
        self.upgradeTexture:Show()
    elseif self.upgradeTexture then
        self.upgradeTexture:Hide()
    end

    ------------------------------------------------------------
    -- 2) sell‐overlay (lazy create + show/hide)
    ------------------------------------------------------------
    if self.beingSold then
        if not self.sellTexture then
            local t = self:CreateTexture(nil, "OVERLAY")
            t:SetTexture("Interface\\Buttons\\UI-GroupLoot-Coin-Up.blp")
            t:SetPoint("TOPRIGHT", self.IconTexture, -10, -1)
            t:SetSize(18, 18)
            self.sellTexture = t
        end
        self.sellTexture:Show()
    elseif self.sellTexture then
        self.sellTexture:Hide()
    end

    -- the rest of your existing update chain
    self:UpdateCount()
    self:UpdateBorder()
    self:UpdateCooldown()
    self:UpdateLock()
    if self.UpdateSearch then
        self:UpdateSearch()
    end

    addon:SendMessage("AdiBags_UpdateButton", self)
end

function buttonProto:UpdateCount()
    local count = self:GetCount() or 0
    self.count = count
    if count > 1 then
        self.Count:SetText(count)
        self.Count:Show()
    else
        self.Count:Hide()
    end
end

function buttonProto:UpdateLock(isolatedEvent)
    if addon.globalLock then
        SetItemButtonDesaturated(self, true)
        self:Disable()
    else
        self:Enable()
        local vendor = addon:GetModule("SirusVendor", true)
        local marked = self.itemId and vendor and vendor.IsMarkedSlot and vendor:IsMarkedSlot(self.bag, self.slot)
        SetItemButtonDesaturated(self, self:IsLocked() or not not marked)
    end
    if isolatedEvent then
        addon:SendMessage('AdiBags_UpdateLock', self)
    end
end

if select(4, GetBuildInfo()) == 40300 then
    function buttonProto:UpdateSearch()
        local _, _, _, _, _, _, _, isFiltered = GetContainerItemInfo(self.bag, self.slot)
        if isFiltered then
            self.searchOverlay:Show();
        else
            self.searchOverlay:Hide();
        end
    end
end

function buttonProto:UpdateCooldown()
    return ContainerFrame_UpdateCooldown(self.bag, self)
end

-- Independent beveled quality rim; never recolor quest or Masque textures.
local QUALITY_RIM = [[Interface\AddOns\AdiBags\assets\SirusQualityRim]]
local QUALITY_WAVE = [[Interface\AddOns\AdiBags\assets\SirusQualityWave]]
local WAVE_FRAMES, WAVE_GRID, WAVE_TILE = 16, 4, 32
local WAVE_DURATION, WAVE_CYCLE, WAVE_TICK = 1.35, 10, 1/12
local shimmerButtons, shimmerDriver = {}, nil
local shimmerElapsed = 0

local function StopQualityShimmer(button)
    shimmerButtons[button] = nil
    if button.qualityWave then button.qualityWave:Hide() end
    button.qualityWaveFrame = nil
    if shimmerDriver and not next(shimmerButtons) then
        shimmerDriver:Hide()
        shimmerElapsed = 0
    end
end

function buttonProto:StopQualityShimmer()
    StopQualityShimmer(self)
end

local function UpdateQualityWaves(_, elapsed)
    shimmerElapsed = shimmerElapsed + elapsed
    if shimmerElapsed < WAVE_TICK then return end
    shimmerElapsed = 0
    local now = GetTime()
    for button in pairs(shimmerButtons) do
        if not button:IsVisible() or not button.hasItem then
            StopQualityShimmer(button)
        else
            local phase = (now + button.qualityWaveOffset) % WAVE_CYCLE
            local wave = button.qualityWave
            if phase < WAVE_DURATION then
                local fraction = phase / WAVE_DURATION
                local frame = math.min(WAVE_FRAMES - 1, math.floor(fraction * WAVE_FRAMES))
                if button.qualityWaveFrame ~= frame then
                    local col, row = frame % WAVE_GRID, math.floor(frame / WAVE_GRID)
                    local size = WAVE_GRID * WAVE_TILE
                    -- Exclude the one-pixel transparent gutters around tiles.
                    wave:SetTexCoord((col*WAVE_TILE+1)/size, ((col+1)*WAVE_TILE-1)/size,
                                     (row*WAVE_TILE+1)/size, ((row+1)*WAVE_TILE-1)/size)
                    button.qualityWaveFrame = frame
                end
                -- Short fades at both ends prevent an abrupt flash.
                local fade = math.min(1, fraction*6, (1-fraction)*6)
                wave:SetAlpha(.38 * button.qualityWaveOpacity * fade)
                wave:Show()
            elseif button.qualityWaveFrame ~= nil then
                wave:Hide()
                button.qualityWaveFrame = nil
            end
        end
    end
end

local function StartQualityShimmer(button, r, g, b, opacity)
    if not button:IsVisible() then
        StopQualityShimmer(button)
        return
    end
    local wave = button.qualityWave
    if not wave then
        wave = button:CreateTexture(nil, "OVERLAY")
        wave:SetAllPoints(button.IconTexture)
        wave:SetTexture(QUALITY_WAVE)
        wave:SetBlendMode("ADD")
        wave:Hide()
        button.qualityWave = wave
    end
    -- A softly colored reflection, rather than a saturated neon outline.
    wave:SetVertexColor(.65 + .35*r, .65 + .35*g, .65 + .35*b)
    button.qualityWaveOpacity = opacity
    -- Offset by slot and bag so nearby items do not flash in unison.
    local offset = ((button.bag or 0)*31 + (button.slot or 0)*17) % 101 / 101 * WAVE_CYCLE
    if button.qualityWaveOffset ~= offset then
        wave:Hide()
        button.qualityWaveFrame = nil
        button.qualityWaveOffset = offset
    end
    if not shimmerDriver then
        shimmerDriver = CreateFrame("Frame")
        shimmerDriver:SetScript("OnUpdate", UpdateQualityWaves)
    end
    shimmerButtons[button] = true
    if not shimmerDriver:IsShown() then shimmerDriver:Show() end
end

local function CreateQualityOutline(button)
    local rim = button:CreateTexture(nil, "OVERLAY")
    rim:SetAllPoints(button.IconTexture)
    rim:SetTexture(QUALITY_RIM)
    rim:SetBlendMode("BLEND")
    button.qualityOutline = rim
    return rim
end

function buttonProto:HideQualityOutline()
    if self.qualityOutline then self.qualityOutline:Hide() end
    StopQualityShimmer(self)
end

local function GetSlotQuality(button)
    if not button.hasItem or not button.itemId then return end
    local quality = select(4, GetContainerItemInfo(button.bag, button.slot))
    if type(quality) ~= "number" or quality < 0 then
        quality = select(3, GetItemInfo(button.itemLink or button.itemId))
    end
    if type(quality) == "number" and quality >= 0 then return quality end
end

function buttonProto:UpdateQualityOutline(quality)
    local profile = addon.db.profile
    if not self.hasItem or not profile.qualityHighlight or quality == nil then
        self:HideQualityOutline()
        return
    end
    local r, g, b = GetItemQualityColor(quality)
    local opacity = profile.qualityOpacity or 1
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" or opacity <= 0 then
        self:HideQualityOutline()
        return
    end
    local rim = self.qualityOutline or CreateQualityOutline(self)
    rim:SetVertexColor(r, g, b, opacity)
    rim:Show()
    -- Common/uncommon items stay still. Rare and better only shimmer briefly.
    if profile.qualityShimmer and quality >= 3 then
        StartQualityShimmer(self, r, g, b, opacity)
    else
        StopQualityShimmer(self)
    end
end

function buttonProto:UpdateBorder(isolatedEvent)
    local profile = addon.db.profile
    local quality = GetSlotQuality(self)
    local opacity = profile.qualityOpacity or 1

    -- A separate shade below the outline and overlays preserves junk dimming
    -- without changing the icon color or the button alpha used by other modules.
    if self.hasItem and profile.qualityHighlight and profile.dimJunk and quality == ITEM_QUALITY_POOR and opacity > 0 then
        if not self.qualityJunkShade then
            local shade = self:CreateTexture(nil, "ARTWORK")
            shade:SetAllPoints(self.IconTexture)
            shade:SetBlendMode("BLEND")
            self.qualityJunkShade = shade
        end
        self.qualityJunkShade:SetTexture(0, 0, 0, 0.5 * opacity)
        self.qualityJunkShade:Show()
    elseif self.qualityJunkShade then
        self.qualityJunkShade:Hide()
    end

    local border = self.IconQuestTexture
    local texture, r, g, b, a, x1, x2, y1, y2, blendMode = nil, 1, 1, 1, 1, 0, 1, 0, 1, "BLEND"
    if self.hasItem then
        local isQuestItem, questId, isActive = GetContainerItemQuestInfo(self.bag, self.slot)
        local vendor = addon:GetModule("SirusVendor", true)
        if profile.questIndicator and questId and not isActive then
            texture = TEXTURE_ITEM_QUEST_BANG
        elseif profile.questIndicator and (questId or isQuestItem) then
            texture = TEXTURE_ITEM_QUEST_BORDER
        elseif self.itemId and vendor and vendor:IsMarkedSlot(self.bag, self.slot) then
            -- Marked items keep their existing coin and icon desaturation.
            -- Only use the old grey glow when quality outlines are unavailable.
            if not profile.qualityHighlight or quality == nil or opacity <= 0 then
                r, g, b, a = .48, .48, .48, .8
                texture, x1, x2, y1, y2 = [[Interface\Buttons\UI-ActionButton-Border]], 14/64, 49/64, 15/64, 50/64
                blendMode = "ADD"
            end
        end
    end
    if texture then
        border:SetTexture(texture)
        border:SetVertexColor(r, g, b, a)
        border:SetTexCoord(x1, x2, y1, y2)
        border:SetBlendMode(blendMode)
        border:Show()
    else
        border:Hide()
    end

    self:UpdateQualityOutline(quality)
    if isolatedEvent then
        addon:SendMessage('AdiBags_UpdateBorder', self)
    end
end

--------------------------------------------------------------------------------
-- Masque Support
--------------------------------------------------------------------------------

if Masque then
    hooksecurefunc(buttonProto, "OnCreate", function(self)
        self.masqueData = {
            FloatingBG = false,
            Icon = self.IconTexture,
            Cooldown = self.Cooldown,
            Flash = false,
            Pushed = false,
            Normal = self.NormalTexture,
            Disabled = false,
            Checked = false,
            Border = self.IconQuestTexture,
            AutoCastable = false,
            --Highlight = false,
            HotKey = self.Stock,
            Count = self.Count,
            Name = false,
            Duration = false,
            AutoCast = false,
        }
        -- Optimization flags
        self.masqueInitialized = false
        self.cachedNormalRegion = nil
    end)

    hooksecurefunc(buttonProto, "UpdateBorder", function(self)
        if not (self.masqueGroup and self.masqueGroup.AddButton) then
            return
        end

        -- If the AdiBags group is disabled in Masque, don't run the hook
        if self.masqueGroup.db and self.masqueGroup.db.Disabled then
            return
        end

        -- Optimization: AddButton only once
        if not self.masqueInitialized then
            if self.masqueGroup.RemoveButton then
                self.masqueGroup:RemoveButton(self)
            end
            self.masqueGroup:AddButton(self, self.masqueData)
            self.masqueInitialized = true
        end

        -- Hide the default AdiBags border when Masque is active
        local iqTex = self.IconQuestTexture
        local iqTexPath = iqTex:GetTexture()
        local isAdiBagsQuestBang = (iqTexPath == TEXTURE_ITEM_QUEST_BANG)
        local isAdiBagsDefaultBorder = (iqTexPath == [[Interface\ContainerFrame\UI-Icon-QuestBorder]] or iqTexPath == [[Interface\Buttons\UI-ActionButton-Border]])

        if iqTex:IsShown() and isAdiBagsDefaultBorder and not isAdiBagsQuestBang then
            iqTex:Hide()
        elseif iqTex:IsShown() and isAdiBagsQuestBang then
            -- Quest Bang remains visible
        else
            if iqTex then
                iqTex:Hide()
            end
        end

        -- Quality outlines are independent of skins. Preserve the existing
        -- gold quest indicator on the Normal region; otherwise reset the skin
        -- color, including on empty/reused slots and when toggling options.
        local msqAPI = LibStub("Masque", true)
        if msqAPI and msqAPI.GetNormal then
            local normalRegion = msqAPI:GetNormal(self)
            if normalRegion then
                local isQuestItem, questId
                if self.hasItem then
                    isQuestItem, questId = GetContainerItemQuestInfo(self.bag, self.slot)
                end
                if addon.db.profile.questIndicator and (isQuestItem or questId) then
                    normalRegion:SetVertexColor(0.9, 0.7, 0.2, 1)
                    normalRegion:SetBlendMode("BLEND")
                    normalRegion:Show()
                else
                    local defaultColor = (self.__MSQ_NormalSkin and self.__MSQ_NormalSkin.Color) or {1,1,1,1}
                    normalRegion:SetVertexColor(defaultColor[1], defaultColor[2], defaultColor[3], defaultColor[4])
                end
            end
        end
    end)

    buttonProto.masqueGroup = Masque:Group(addonName, addon.L["Backpack button"])
    bankButtonProto.masqueGroup = Masque:Group(addonName, addon.L["Bank button"])

    -- Hook for ReSkin
    local function HookMasqueReSkin(masqueGroup)
        if masqueGroup and masqueGroup.ReSkin and not masqueGroup._AdiBagsReSkinHooked then
            hooksecurefunc(masqueGroup, "ReSkin", function(self_group)
                if self_group.Buttons then
                    for buttonInstance, _ in pairs(self_group.Buttons) do
                        if buttonInstance and buttonInstance.UpdateBorder then
                            buttonInstance.masqueInitialized = false
                            buttonInstance.cachedNormalRegion = nil
                            buttonInstance:UpdateBorder()
                        end
                    end
                end
            end)
            masqueGroup._AdiBagsReSkinHooked = true
        end
    end

    -- Hook for Disable
    local function HookMasqueDisable(masqueGroup)
        if masqueGroup and masqueGroup.__Disable and not masqueGroup._AdiBagsDisableHooked then
            hooksecurefunc(masqueGroup, "__Disable", function(self_group)
                if self_group.Buttons then
                    for buttonInstance, _ in pairs(self_group.Buttons) do
                        if buttonInstance and buttonInstance.UpdateBorder then
                            buttonInstance.masqueInitialized = false
                            buttonInstance.cachedNormalRegion = nil
                            buttonInstance:UpdateBorder()
                        end
                    end
                end
            end)
            masqueGroup._AdiBagsDisableHooked = true
        end
    end

    HookMasqueReSkin(buttonProto.masqueGroup)
    HookMasqueReSkin(bankButtonProto.masqueGroup)
    HookMasqueDisable(buttonProto.masqueGroup)
    HookMasqueDisable(bankButtonProto.masqueGroup)
end


--------------------------------------------------------------------------------
-- Item stack button
--------------------------------------------------------------------------------

local stackClass, stackProto = addon:NewClass("StackButton", "Frame", "AceEvent-3.0")
addon:CreatePool(stackClass, "AcquireStackButton")

function stackProto:OnCreate()
    self:SetWidth(ITEM_SIZE)
    self:SetHeight(ITEM_SIZE)
    self.slots = {}
    self:SetScript('OnShow', self.OnShow)
    self:SetScript('OnHide', self.OnHide)
    self.GetCountHook = function()
        return self.count
    end
end

function stackProto:OnAcquire(container, key)
    self.container = container
    self.key = key
    self.count = 0
    self.dirtyCount = true
    self:SetParent(container)
end

function stackProto:OnRelease()
    self.sirusSearchHidden=nil
    self:SetVisibleSlot(nil)
    self:SetSection(nil)
    self.key = nil
    self.container = nil
    wipe(self.slots)
end

function stackProto:GetCount()
    return self.count
end

function stackProto:IsStack()
    return true
end

function stackProto:GetRealButton()
    return self.button
end

function stackProto:GetKey()
    return self.key
end

function stackProto:UpdateVisibleSlot()
    local bestLockedId, bestLockedCount
    local bestUnlockedId, bestUnlockedCount
    if self.slotId and self.slots[self.slotId] then
        local _, count, locked = GetContainerItemInfo(GetBagSlotFromId(self.slotId))
        count = count or 1
        if locked then
            bestLockedId, bestLockedCount = self.slotId, count
        else
            bestUnlockedId, bestUnlockedCount = self.slotId, count
        end
    end
    for slotId in pairs(self.slots) do
        local _, count, locked = GetContainerItemInfo(GetBagSlotFromId(slotId))
        count = count or 1
        if locked then
            if not bestLockedId or count > bestLockedCount then
                bestLockedId, bestLockedCount = slotId, count
            end
        else
            if not bestUnlockedId or count > bestUnlockedCount then
                bestUnlockedId, bestUnlockedCount = slotId, count
            end
        end
    end
    return self:SetVisibleSlot(bestUnlockedId or bestLockedId)
end

function stackProto:ITEM_LOCK_CHANGED()
    return self:Update()
end

function stackProto:AddSlot(slotId)
    local slots = self.slots
    if not slots[slotId] then
        slots[slotId] = true
        self.dirtyCount = true
        self:Update()
    end
end

function stackProto:RemoveSlot(slotId)
    local slots = self.slots
    if slots[slotId] then
        slots[slotId] = nil
        self.dirtyCount = true
        self:Update()
    end
end

function stackProto:IsEmpty()
    return not next(self.slots)
end

function stackProto:OnShow()
    self:RegisterMessage('AdiBags_UpdateAllButtons', 'Update')
    self:RegisterMessage('AdiBags_PostContentUpdate')
    self:RegisterEvent('ITEM_LOCK_CHANGED')
    if self.button then
        self.button:Show()
    end
    self:Update()
end

function stackProto:OnHide()
    if self.button then
        self.button:Hide()
    end
    self:UnregisterAllEvents()
    self:UnregisterAllMessages()
end

function stackProto:SetVisibleSlot(slotId)
    if slotId == self.slotId then
        return
    end
    self.slotId = slotId
    local button = self.button
    if button then
        button.GetCount = nil
        button:Release()
    end
    if slotId then
        button = addon:AcquireItemButton(self.container, GetBagSlotFromId(slotId))
        button.GetCount = self.GetCountHook
        button:SetAllPoints(self)
        button:SetStack(self)
        button:Show()
    else
        button = nil
    end
    self.button = button
    return true
end

function stackProto:Update()
    if not self:CanUpdate() then
        return
    end
    self:UpdateVisibleSlot()
    self:UpdateCount()
    if self.button then
        self.button:Update()
    end
end

stackProto.FullUpdate = stackProto.Update

function stackProto:UpdateCount()
    local count = 0
    for slotId in pairs(self.slots) do
        local bag,slot=GetBagSlotFromId(slotId)
        local n=select(2, GetContainerItemInfo(bag,slot))
        count = count + (n or (not GetContainerItemID(bag,slot) and 1 or 0))
    end
    self.count = count
    self.dirtyCount = nil
end

function stackProto:AdiBags_PostContentUpdate()
    if self.dirtyCount then
        self:UpdateCount()
    end
end

function stackProto:GetItemId()
    return self.button and self.button:GetItemId()
end

function stackProto:GetItemLink()
    return self.button and self.button:GetItemLink()
end

function stackProto:IsBank()
    return self.button and self.button:IsBank()
end

function stackProto:GetBagFamily()
    return self.button and self.button:GetBagFamily()
end

local function StackSlotIterator(self, previous)
    local slotId = next(self.slots, previous)
    if slotId then
        local bag, slot = GetBagSlotFromId(slotId)
        local _, count = GetContainerItemInfo(bag, slot)
        return slotId, bag, slot, self:GetItemId(), count
    end
end
function stackProto:IterateSlots()
    return StackSlotIterator, self
end

-- Reuse button methods
stackProto.CanUpdate = buttonProto.CanUpdate
stackProto.SetSection = buttonProto.SetSection
stackProto.GetSection = buttonProto.GetSection
