--[[
AdiBags - Adirelle's bag addon.
Copyright 2010-2011 Adirelle (adirelle@tagada-team.net)
All rights reserved.
--]]

local addonName, addon = ...
local L = addon.L

--<GLOBALS
local _G = _G
local assert = _G.assert
local BACKPACK_CONTAINER = _G.BACKPACK_CONTAINER
local band = _G.bit.band
local BANK_CONTAINER = _G.BANK_CONTAINER
local CreateFrame = _G.CreateFrame
local format = _G.format
local GetContainerFreeSlots = _G.GetContainerFreeSlots
local GetContainerItemID = _G.GetContainerItemID
local GetContainerItemInfo = _G.GetContainerItemInfo
local GetContainerItemLink = _G.GetContainerItemLink
local GetContainerNumFreeSlots = _G.GetContainerNumFreeSlots
local GetContainerNumSlots = _G.GetContainerNumSlots
local GetCursorInfo = _G.GetCursorInfo
local GetItemFamily = _G.GetItemFamily
local GetItemInfo = _G.GetItemInfo
local GetMerchantItemLink = _G.GetMerchantItemLink
local ipairs = _G.ipairs
local KEYRING_CONTAINER = _G.KEYRING_CONTAINER
local max = _G.max
local next = _G.next
local NUM_BAG_SLOTS = _G.NUM_BAG_SLOTS
local pairs = _G.pairs
local PlaySound = _G.PlaySound
local select = _G.select
local strjoin = _G.strjoin
local tinsert = _G.tinsert
local tostring = _G.tostring
local tremove = _G.tremove
local tsort = _G.table.sort
local UIParent = _G.UIParent
local unpack = _G.unpack
local wipe = _G.wipe
--GLOBALS>

local GetSlotId = addon.GetSlotId
local GetBagSlotFromId = addon.GetBagSlotFromId

local ITEM_SIZE = addon.ITEM_SIZE
local ITEM_SPACING = addon.ITEM_SPACING
local SECTION_SPACING = addon.SECTION_SPACING
local BAG_INSET = addon.BAG_INSET
local HEADER_SIZE = addon.HEADER_SIZE



local EasyMenu = EasyMenu
local CreateFrame = CreateFrame
local ToggleDropDownMenu = ToggleDropDownMenu


local menuFrame = CreateFrame("Frame", addonName.."SirusBagMenu", UIParent, "UIDropDownMenuTemplate")
local menuList = {
	{text = "|TInterface\\Buttons\\UI-Panel-MinimizeButton-Up:24|t |cffFFA500"..L["Close"].."|r", func = function() CloseMenus() end, 
	fontObject = GameFontNormalLarge},

	{text = "  ", notClickable = true},
	{text = "  |TInterface\\Icons\\INV_Misc_Spyglass_03:20|t    "..L["Reset bag position"], func = function() addon:ResetBagPositions() end},	
	{text = "  |TInterface\\Icons\\INV_Misc_Spyglass_03:20|t    "..L["Unlock Anchor"], func = function() addon:ToggleAnchor() end},
	{text = "  |TInterface\\Icons\\INV_TradeskillItem_03:20|t    "..L["Manual Filtering"], func = function() addon:OpenOptions("filters", "FilterOverride") end},
	{text = "  |TInterface\\Icons\\INV_Misc_Gear_01:20|t    "..L["Settings"], func = function() addon:OpenOptions() end},
}

local menuFrame2 = CreateFrame("Frame", addonName.."SirusBankMenu", UIParent, "UIDropDownMenuTemplate")

local menuList2 = {
	{text = "|TInterface\\Buttons\\UI-Panel-MinimizeButton-Up:24|t |cffFFA500"..L["Close"].."|r", func = function() CloseMenus() end, 
	fontObject = GameFontNormalLarge},

	{text = "  ", notClickable = true},
	{text = "  |TInterface\\Icons\\INV_Misc_Spyglass_03:20|t    "..L["Reset bag position"], func = function() addon:ResetBagPositions() end},
	{text = "  |TInterface\\Icons\\INV_TradeskillItem_03:20|t    "..L["Manual Filtering"], func = function() addon:OpenOptions("filters", "FilterOverride") end},
	{text = "  |TInterface\\Icons\\INV_Misc_Gear_01:20|t    "..L["Settings"], func = function() addon:OpenOptions() end},
	
}

--------------------------------------------------------------------------------
-- Widget scripts
--------------------------------------------------------------------------------

local function BagSlotButton_OnClick(button)
	if button:GetChecked() then
		button.panel:Show()
		CloseMenus()
	else
		button.panel:Hide()
		CloseMenus()
	end
end

--------------------------------------------------------------------------------
-- Bag creation
--------------------------------------------------------------------------------

local containerClass, containerProto, containerParentProto = addon:NewClass("Container", "LayeredRegion", "AceEvent-3.0", "AceBucket-3.0")

function addon:CreateContainerFrame(...) return containerClass:Create(...) end

local SimpleLayeredRegion = addon:GetClass("SimpleLayeredRegion")

local bagSlots = {}
function containerProto:OnCreate(name, bagIds, isBank)
	self:SetParent(UIParent)
	containerParentProto.OnCreate(self)

	--self:EnableMouse(true)
	self:SetFrameStrata("HIGH")

	self:SetBackdrop(addon.BACKDROP)

	self:SetScript('OnShow', self.OnShow)
	self:SetScript('OnHide', self.OnHide)
    self:SetScript('OnUpdate', self.FlushSirusLayout)

	self.name = name
	self.bagIds = bagIds
	self.isBank = isBank

	self.buttons = {}
	self.dirtyButtons = {}
	self.content = {}
	self.stacks = {}
	self.sections = {}

	self.added = {}
	self.removed = {}
	self.changed = {}

	for bagId in pairs(self.bagIds) do
		self.content[bagId] = { size = 0 }
		tinsert(bagSlots, bagId)
		if not addon.itemParentFrames[bagId] then
			local f = CreateFrame("Frame", addonName..'ItemContainer'..bagId, self)
			f.isBank = isBank
			f:SetID(bagId)
			addon.itemParentFrames[bagId] = f
		end
	end

	local button = CreateFrame("Button", nil, self)
	button:SetAllPoints(self)
	button:RegisterForClicks("AnyUp")
	button:SetScript('OnClick', function(_, ...) return self:OnClick(...) end)
	button:SetScript('OnReceiveDrag', function() return self:OnClick("LeftButton") end)
	self.ClickReceiver = button
	local minFrameLevel = button:GetFrameLevel() + 1

	local headerLeftRegion = SimpleLayeredRegion:Create(self, "TOPLEFT", "RIGHT", 4)
	headerLeftRegion:SetPoint("TOPLEFT", BAG_INSET, -BAG_INSET)
	self.HeaderLeftRegion = headerLeftRegion
	self:AddWidget(headerLeftRegion)
	headerLeftRegion:SetFrameLevel(minFrameLevel)

	local headerRightRegion = SimpleLayeredRegion:Create(self, "TOPRIGHT", "LEFT", 4)
	headerRightRegion:SetPoint("TOPRIGHT", -32, -BAG_INSET)
	self.HeaderRightRegion = headerRightRegion
	self:AddWidget(headerRightRegion)
	headerRightRegion:SetFrameLevel(minFrameLevel)

	local bottomLeftRegion = SimpleLayeredRegion:Create(self, "BOTTOMLEFT", "UP", 4)
	bottomLeftRegion:SetPoint("BOTTOMLEFT", BAG_INSET, BAG_INSET)
	self.BottomLeftRegion = bottomLeftRegion
	self:AddWidget(bottomLeftRegion)
	bottomLeftRegion:SetFrameLevel(minFrameLevel)

	local bottomRightRegion = SimpleLayeredRegion:Create(self, "BOTTOMRIGHT", "UP", 4)
	bottomRightRegion:SetPoint("BOTTOMRIGHT", -BAG_INSET, BAG_INSET)
	self.BottomRightRegion = bottomRightRegion
	self:AddWidget(bottomRightRegion)
	bottomRightRegion:SetFrameLevel(minFrameLevel)

	local bagSlotPanel = addon:CreateBagSlotPanel(self, name, bagSlots, isBank)
	bagSlotPanel:Hide()
	self.BagSlotPanel = bagSlotPanel
	wipe(bagSlots)

	local closeButton = CreateFrame("Button", nil, self, "UIPanelCloseButton")
	self.CloseButton = closeButton
	closeButton:SetPoint("TOPRIGHT", -2, -2)
	addon.SetupTooltip(closeButton, L["Close"])
	closeButton:SetFrameLevel(minFrameLevel)

	local bagSlotButton = CreateFrame("CheckButton", nil, self)
	bagSlotButton:SetNormalTexture([[Interface\Buttons\Button-Backpack-Up]])
	bagSlotButton:SetCheckedTexture([[Interface\Buttons\CheckButtonHilight]])
	bagSlotButton:GetCheckedTexture():SetBlendMode("ADD")
	bagSlotButton:SetScript('OnClick', BagSlotButton_OnClick)
	bagSlotButton.panel = bagSlotPanel
    self.SirusBagToggle = bagSlotButton
	bagSlotButton:SetWidth(18)
	bagSlotButton:SetHeight(18)
	addon.SetupTooltip(bagSlotButton, {
		L["Equipped bags"],
		L["Click to toggle the equipped bag panel, so you can change them."]
	}, "ANCHOR_BOTTOMLEFT", -8, 0)
	headerLeftRegion:AddWidget(bagSlotButton, 50)
    local settings = CreateFrame("Button", nil, self, "UIPanelButtonTemplate")
    settings:SetSize(23, 20)
    settings:SetText("")
    local gear = settings:CreateTexture(nil,"OVERLAY")
    gear:SetSize(15,15); gear:SetPoint("CENTER")
    gear:SetTexture([[Interface\AddOns\AdiBags\assets\SirusGear]])
    settings:SetScript("OnClick", function() addon:OpenOptions() end)
    addon.SetupTooltip(settings, L["Settings"])
    headerLeftRegion:AddWidget(settings, 40)

	if select(4, GetBuildInfo()) == 40300 then
		-- Search boxes are provided by the 4.3 client
		local searchBox = CreateFrame("EditBox", self:GetName().."SearchBox", self, "BagSearchBoxTemplate")
		searchBox:SetSize(130, 20)
		searchBox:SetFrameLevel(minFrameLevel)
		headerRightRegion:AddWidget(searchBox, -10, 130, 0, -1)
		tinsert(_G.ITEM_SEARCHBAR_LIST, searchBox:GetName())
	end

	local title = self:CreateFontString(self:GetName().."Title","OVERLAY")
	self.Title = title
	title:SetFontObject(addon.bagFont)
	title:SetText(L[name])
	title:SetHeight(18)
	title:SetJustifyH("CENTER")
	title:SetPoint("LEFT", headerLeftRegion, "RIGHT", 4, 0)
	title:SetPoint("RIGHT", headerRightRegion, "LEFT", -4, 0)


	--------------------------------------------------------------------------------
	-- Create Anchored Bag Menu
	--------------------------------------------------------------------------------

		-- create the frame
		local AdiBagsBagMenu = CreateFrame("Frame", "AdiBagsBagMenu", self)
		AdiBagsBagMenu:SetHeight(18)
		AdiBagsBagMenu:SetPoint("LEFT", headerLeftRegion, "RIGHT", 4, 0)
		AdiBagsBagMenu:SetPoint("RIGHT", headerRightRegion, "LEFT", -4, 0)


		--===== Create Tooltip for Anchored Bag Menu =====--
		local function ShowTooltipAnchored()
			GameTooltip:SetOwner(AdiBagsBagMenu, "ANCHOR_TOPLEFT", -25, 8)
			GameTooltip:SetText("\124cFF00FF00"..L["Anchored"].."\124r\124cff00bfff "..L["Mode"].."\124r")
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("|cffeda55f"..L["Click"].."|r |cff99ff00"..L["to toggle the anchor."].."|r")
			GameTooltip:AddLine("|cffeda55f"..L["Shift-Click"].."|r |cff99ff00"..L["to open bag menu."].."|r")			
			GameTooltip:AddLine("|cffeda55f"..L["Right-Click"].."|r |cff99ff00"..L["to open AdiBags options."].."|r")
			GameTooltip:AddLine("|cffeda55f"..L["Alt-Left-Click"].."|r |cff99ff00"..L["to toggle anchor mode."].."|r")				
			GameTooltip:SetBackdropColor(0, 0, 0, 1) -- Change the alpha value here
			GameTooltip:Show()
		end


		-- create the texture for the background
		local background = AdiBagsBagMenu:CreateTexture(nil, "BACKGROUND")
		background:SetAllPoints()
		background:SetTexture(0, 1, 0, 0) -- green background with 60% opacity

		-- set the size of the background texture to match the size of the clickable frame
		background:SetSize(AdiBagsBagMenu:GetSize())

		-- create the texture for the border
		local border = AdiBagsBagMenu:CreateTexture(nil, "BORDER")
		border:SetAllPoints()
		border:SetTexture(0.4, 0.4, 0.4, 0) -- gray border

		-- set the frame strata to be higher than the title text's strata
		AdiBagsBagMenu:SetFrameStrata("HIGH")
		AdiBagsBagMenu:SetFrameLevel(100)

		-- add function to hide tooltip
		local function HideTooltip()
			GameTooltip:Hide()
		end



		-- set the frame to be clickable
		AdiBagsBagMenu:SetScript("OnMouseUp", function(self, button)

			local position = self:GetPoint()
			HideTooltip() -- Call the hide tooltip function here

			if button == "RightButton" then -- check if right button was clicked

			addon:OpenOptions()
			self.lastClickTime = 0
			CloseMenus()

			elseif button == "LeftButton" then -- check if left button was clicked

				--===== Create a menu  =====--
				--===== And adjust its position if bag is too close to top edge of screen. =====--
				local x, y = GetCursorPosition()
				local screenHeight = UIParent:GetTop()
				local threshold = 200 -- adjust this value to change the distance from the top edge


				if y > screenHeight - threshold and not IsAltKeyDown() and IsShiftKeyDown() and GetTime() - (self.lastClickTime or 0) < 1 then

    				CloseMenus()
   					self.lastClickTime = 0
   					if addon.db.profile.showAnchorTooltip then
   						ShowTooltipAnchored()
   					end


				elseif y > screenHeight - threshold and not IsAltKeyDown() and IsShiftKeyDown() then -- if the cursor is within the "threshold" distance

					self.lastClickTime = GetTime()
					EasyMenu(menuList, menuFrame, "AdiBagsBagMenu", 0, 0, "MENU", 2)


				elseif not IsShiftKeyDown() and not IsAltKeyDown() then

					addon:ToggleAnchor()
					CloseMenus()
					self.lastClickTime = 0

				elseif IsAltKeyDown() then

					addon:ToggleCurrentLayout()
					self.lastClickTime = 0


				elseif button == "LeftButton" and IsShiftKeyDown() and GetTime() - (self.lastClickTime or 0) < 1 then

    				CloseMenus()
   					self.lastClickTime = 0
   					if addon.db.profile.showAnchorTooltip then
   						ShowTooltipAnchored()
   					end

				elseif button == "LeftButton" and IsShiftKeyDown() then

					self.lastClickTime = GetTime()
					EasyMenu(menuList, menuFrame, "AdiBagsBagMenu", -23, 146, "MENU", 2)

				end

			end

		end)


		AdiBagsBagMenu:SetScript("OnEnter", function()
			if addon.db.profile.showAnchorHighlight then
				background:SetTexture(0, 1, 0, 0.5)
			end
			if addon.db.profile.showAnchorTooltip then
				ShowTooltipAnchored()
			end
		end)


		AdiBagsBagMenu:SetScript("OnLeave", function()
			if addon.db.profile.showAnchorHighlight then
				background:SetTexture(0, 1, 0, 0)
			end
			if addon.db.profile.showAnchorTooltip then
				GameTooltip:Hide()
			end
		end)

		AdiBagsBagMenu:EnableMouse(true)


	--------------------------------------------------------------------------------
	-- Create Anchor to move bag in Manual Mode and add bag menu to it.
	--------------------------------------------------------------------------------

		self.isMovingContainer = false
		local anchor = addon:CreateAnchorWidget(self, name, L[name], self)
		anchor:SetAllPoints(title)
		anchor:EnableMouse(true)
		anchor:SetFrameLevel(self:GetFrameLevel() + 10)



		local function ShowTooltipManual()
			GameTooltip:SetOwner(anchor, "ANCHOR_TOPLEFT", -25, 8)
			GameTooltip:SetText("\124cFFFFA500"..L["Manual"].."\124r \124cff00bfff"..L["Mode"].."\124r")
			GameTooltip:AddLine(" ")
			if addon.db.profile.clickMode == 0 then
			GameTooltip:AddLine("|cffeda55f"..L["Click"].."|r |cff99ff00"..L["to open bag menu."].."|r")
			GameTooltip:AddLine("|cffeda55f"..L["Shift-Click"].."|r |cff99ff00"..L["to move bag container."].."|r")
			else

			GameTooltip:AddLine("|cffeda55f"..L["Click"].."|r |cff99ff00"..L["to move bag container."].."|r")
			GameTooltip:AddLine("|cffeda55f"..L["Shift-Click"].."|r |cff99ff00"..L["to open bag menu."].."|r")
			end

			GameTooltip:AddLine("|cffeda55f"..L["Right-Click"].."|r |cff99ff00"..L["to open AdiBags options."].."|r")
			GameTooltip:AddLine("|cffeda55f"..L["Alt-Left-Click"].."|r |cff99ff00"..L["to toggle anchor mode."].."|r")	
			GameTooltip:SetBackdropColor(0, 0, 0, 1) -- Change the alpha value here
			GameTooltip:Show()
		end

		-- create the texture for the background
		local background = anchor:CreateTexture(nil, "BACKGROUND")
		background:SetAllPoints()
		background:SetTexture(0, 1, 0, 0) -- green background with 60% opacity

		-- set the size of the background texture to match the size of the clickable frame
		background:SetSize(anchor:GetSize())

		-- create the texture for the border
		local border = anchor:CreateTexture(nil, "BORDER")
		border:SetAllPoints()
		border:SetTexture(0.4, 0.4, 0.4, 0) -- gray border

		-- set the frame strata to be higher than the title text's strata
		anchor:SetFrameStrata("HIGH")
		anchor:SetFrameLevel(100)

		-- add function to hide tooltip
		local function HideTooltip()
			GameTooltip:Hide()
		end





		anchor:SetScript('OnMouseDown', function(self, button, ...)
			if button == 'LeftButton' then

				if IsAltKeyDown() then

					addon:ToggleCurrentLayout()
					
				elseif addon.db.profile.clickMode == 0 and IsShiftKeyDown() then

					self:StartMoving()
					GameTooltip:Hide()
					CloseMenus()
					self.isMovingContainer = true
				elseif addon.db.profile.clickMode == 1 and not IsShiftKeyDown() then
					self:StartMoving()
					GameTooltip:Hide()
					CloseMenus()
					self.isMovingContainer = true


				-- else
				-- CloseMenus()


				end
		end

			if button == 'RightButton' then

				addon:OpenOptions()
				GameTooltip:Hide()
				CloseMenus()
				self.lastClickTime = 0

		    end
		end)


		anchor:SetScript('OnMouseUp', function(self, button, ...)
			if button == 'LeftButton' and self.isMovingContainer then

				self:StopMoving()
				self.isMovingContainer = false
				if not self.isMovingContainer then 

					CloseMenus()
					if addon.db.profile.showAnchorTooltip then
						ShowTooltipManual()
					end

				end

			elseif addon.db.profile.clickMode == 0 and button == 'LeftButton' and not IsShiftKeyDown() then

				GameTooltip:Hide()

				-- create a menu and adjust its position if dropdown is too close to top edge of screen.  
				local x, y = GetCursorPosition()
				local screenHeight = UIParent:GetTop()
				local threshold = 200

				if y > screenHeight - threshold and not IsAltKeyDown() and not IsShiftKeyDown() and GetTime() - (self.lastClickTime or 0) < 1 then

    				CloseMenus()
   					self.lastClickTime = 0
   					if addon.db.profile.showAnchorTooltip then
   						ShowTooltipManual()
   					end


				elseif y > screenHeight - threshold and not IsAltKeyDown() and not IsShiftKeyDown() then 

					self.lastClickTime = GetTime()
					EasyMenu(menuList2, menuFrame2, background, 0, 0, "MENU", 2)

				elseif button == "LeftButton" and GetTime() - (self.lastClickTime or 0) < 1 then

    				CloseMenus()
   					self.lastClickTime = 0
   					if addon.db.profile.showAnchorTooltip then
   						ShowTooltipManual()
   					end

				elseif button == "LeftButton" then

					self.lastClickTime = GetTime()
					EasyMenu(menuList2, menuFrame2, background, -23, 130, "MENU", 2) -- default position
				end

			elseif addon.db.profile.clickMode == 1 and button == 'LeftButton' and IsShiftKeyDown() then


				GameTooltip:Hide()

				-- create a menu and adjust its position if dropdown is too close to top edge of screen.  
				local x, y = GetCursorPosition()
				local screenHeight = UIParent:GetTop()
				local threshold = 200

				if addon.db.profile.clickMode == 1 and y > screenHeight - threshold and not IsAltKeyDown() and not IsShiftKeyDown() and GetTime() - (self.lastClickTime or 0) < 1 then

    				CloseMenus()
   					self.lastClickTime = 0
   					if addon.db.profile.showAnchorTooltip then
   						ShowTooltipManual()
   					end


				elseif addon.db.profile.clickMode == 1 and y > screenHeight - threshold and not IsAltKeyDown() and IsShiftKeyDown() then 

					self.lastClickTime = GetTime()
					EasyMenu(menuList2, menuFrame2, background, 0, 0, "MENU", 2)

				elseif addon.db.profile.clickMode == 1 and button == "LeftButton" and GetTime() - (self.lastClickTime or 0) < 1 then

    				CloseMenus()
   					self.lastClickTime = 0
   					if addon.db.profile.showAnchorTooltip then
   						ShowTooltipManual()
   					end

				elseif addon.db.profile.clickMode == 1 and button == "LeftButton" and IsShiftKeyDown() then

					self.lastClickTime = GetTime()
					EasyMenu(menuList2, menuFrame2, background, -23, 130, "MENU", 2) -- default position
				end


			end
		end)


		anchor:SetScript("OnEnter", function()
			if addon.db.profile.showAnchorHighlight then
				background:SetTexture(1, 0.5, 0, 0.5)
			end
			if addon.db.profile.showAnchorTooltip then
				ShowTooltipManual()
			end
		end)


		anchor:SetScript("OnLeave", function()
			if addon.db.profile.showAnchorHighlight then
				background:SetTexture(0, 1, 0, 0)
			end
			if addon.db.profile.showAnchorTooltip then
				GameTooltip:Hide()
			end
		end)


		-- print("Anchor created for frame:", self:GetName())
		if addon.db.profile.positionMode == 'manual' then
			anchor:Show()
		end

		self.Anchor = anchor






	--------------------------------------------------------------------------------
	-- Show or Hide the title frames depending on current positionmode setting.
	--------------------------------------------------------------------------------

	local RegisterMessage = LibStub('AceEvent-3.0').RegisterMessage

	self.RegisterMessage(anchor, "AdiBags_ManualLayout", function()
		if addon.db.profile.positionMode == 'manual' then
			-- If positionMode is 'anchored', show the frame
			AdiBagsBagMenu:Hide()
			anchor:Show()

		else
			-- If positionMode is NOT 'anchored', hide the frame
			AdiBagsBagMenu:Show()
			anchor:Hide()
		end
	end)


	self.RegisterMessage(AdiBagsBagMenu, "AdiBags_AnchoredLayout", function()
		if addon.db.profile.positionMode == 'anchored' then
			-- If positionMode is 'manual', show the frame
			anchor:Hide()
			AdiBagsBagMenu:Show()
		else
			-- If positionMode is NOT 'manual', hide the frame
			anchor:Show()
			AdiBagsBagMenu:Hide()
		end
	end)



	self.RegisterMessage(anchor, "AdiBags_TimeToCheckAnchorMode", function()
		if addon.db.profile.positionMode == 'manual' then
			-- If positionMode is 'anchored', show the frame
			AdiBagsBagMenu:Hide()
			anchor:Show()

		else
			-- If positionMode is NOT 'anchored', hide the frame
			AdiBagsBagMenu:Show()
			anchor:Hide()
		end
	end)



		self.RegisterMessage(AdiBagsBagMenu, "AdiBags_TimeToCheckAnchorMode", function()
		if addon.db.profile.positionMode == 'anchored' then
			-- If positionMode is 'manual', show the frame
			anchor:Hide()
			AdiBagsBagMenu:Show()
		else
			-- If positionMode is NOT 'manual', hide the frame
			anchor:Show()
			AdiBagsBagMenu:Hide()
		end
	end)



	--------------------------------------------------------------------------------
	-- Some Updating Bag Slots Stuff
	--------------------------------------------------------------------------------


	local content = CreateFrame("Frame", nil, self)
	content:SetPoint("TOPLEFT", BAG_INSET, -addon.TOP_PADDING)
	self.Content = content
	self:AddWidget(content)
    self.SirusGroupHeaders = {}
    self:CreateSirusChrome()

	-- self:UpdateBackgroundColor()
	self:UpdateSkin()
	self.paused = true
	self.forceLayout = true

		-- Register persitent listeners
		local name = self:GetName()
		local RegisterMessage = LibStub('AceEvent-3.0').RegisterMessage
		RegisterMessage(name, 'AdiBags_FiltersChanged', self.FiltersChanged, self)
		RegisterMessage(name, 'AdiBags_LayoutChanged', self.LayoutChanged, self)
		RegisterMessage(name, 'AdiBags_ConfigChanged', self.ConfigChanged, self)
end

function containerProto:ToString() return self.name or self:GetName() end

--------------------------------------------------------------------------------
-- Scripts & event handlers
--------------------------------------------------------------------------------

function containerProto:BagsUpdated(bagIds)
    local relevant = false
	for bag in pairs(bagIds) do
		if self.bagIds[bag] then
            relevant = true
			self:UpdateContent(bag)
		end
	end
    if not relevant then return end
    if self:IsSirusReference() then self:RefreshSirusBagIcons() end
    if not self:HasContentChanged() then return end
	self:UpdateButtons()
    if addon.db.profile.sirusLayout.compact then
        if not InCombatLockdown() and not GetCursorInfo() and not addon.globalLock then
            self:LayoutSections(0)
        else
            self.sirusPendingCompact = true
            self:LayoutSections(1)
        end
    else self:LayoutSections(1) end
end

-- A visual reflow never moves physical items. Flush deferred work when safe.
function containerProto:FlushSirusLayout(elapsed)
    self.sirusElapsed = (self.sirusElapsed or 0) + elapsed
    if self.sirusElapsed < .15 then return end
    self.sirusElapsed = 0
    if not self:CanUpdate() or GetCursorInfo() then return end
    if self.sirusPendingSearch then
        local search=addon:GetModule('SearchHighlight',true)
        if search and search.FlushPending then search:FlushPending(self) end
    end
    if InCombatLockdown() then return end
    if self.sirusPendingInfo then
        self.sirusPendingInfo = nil
        for bag in pairs(self.bagIds) do self:UpdateContent(bag) end
        if self.filtersChanged then self:RedispatchAllItems() else self:UpdateButtons() end
    end
    if self.sirusPendingCompact then
        self.sirusPendingCompact = nil
        self:LayoutSections(0)
    end
end

function containerProto:SirusCombatEnded()
    self.sirusPendingInfo = true
    self.sirusPendingCompact = true
    self.filtersChanged = true
end

function containerProto:SirusItemInfoReceived()
    self.sirusPendingInfo = true
    self.sirusPendingCompact = true
end

function containerProto:CanUpdate()
	return not addon.holdYourBreath and not addon.globalLock and not self.paused and self:IsVisible()
end

function containerProto:FiltersChanged(event, forceLayout)
	if forceLayout then
		self.forceLayout = true
	end
	self.filtersChanged = true
    if GetCursorInfo() or InCombatLockdown() then self.sirusPendingInfo=true; self.sirusPendingCompact=true; return end
	if self:CanUpdate() then
		self:RedispatchAllItems()
		self:LayoutSections(1)
	end
end

function containerProto:LayoutChanged()
	self.forceLayout = true
	if self:CanUpdate() then
		self:LayoutSections()
	end
end

function containerProto:ConfigChanged(event, name)
	if strsplit('.', name) == 'skin' then
		return self:UpdateSkin()
	end
end

function containerProto:OnShow()
    self:RefreshSirusBagIcons()
	PlaySound(self.isBank and "igMainMenuOpen" or "igBackPackOpen")
	pcall(self.RegisterEvent,self,'GET_ITEM_INFO_RECEIVED','SirusItemInfoReceived')
	self:RegisterEvent('EQUIPMENT_SWAP_PENDING', "PauseUpdates")
	self:RegisterEvent('EQUIPMENT_SWAP_FINISHED', "ResumeUpdates")
    self:RegisterEvent('PLAYER_REGEN_ENABLED','SirusCombatEnded')
	self:ResumeUpdates()
	containerParentProto.OnShow(self)
end

function containerProto:OnHide()
	containerParentProto.OnHide(self)
	PlaySound(self.isBank and "igMainMenuClose" or "igBackPackClose")
	self:PauseUpdates()
	self:UnregisterAllEvents()
	self:UnregisterAllMessages()
	self:UnregisterAllBuckets()
end

function containerProto:ResumeUpdates()
	if not self.paused then return end
	self.paused = false
	self.bagUpdateBucket = self:RegisterBucketMessage('AdiBags_BagUpdated', 0.2, "BagsUpdated")
	self:Debug('ResumeUpdates')
	for bag in pairs(self.bagIds) do
		self:UpdateContent(bag)
	end
	if self.filtersChanged  then
		self:RedispatchAllItems()
	else
		self:UpdateButtons()
	end
	self.sirusSearchDirty=true
    self:LayoutSections(0)
end

function containerProto:PauseUpdates()
	if self.paused then return end
	self:Debug('PauseUpdates')
	self:UnregisterBucket(self.bagUpdateBucket, true)
	self.paused = true
end

--------------------------------------------------------------------------------
-- Backdrop click handler
--------------------------------------------------------------------------------

local function FindBagWithRoom(self, itemFamily)
	local fallback
	for bag in pairs(self.bagIds) do
		local numFree, family = GetContainerNumFreeSlots(bag)
		if numFree and numFree > 0 then
			if band(bag == KEYRING_CONTAINER and 256 or family, itemFamily) ~= 0 then
				return bag
			elseif not fallback then
				fallback = bag
			end
		end
	end
	return fallback
end

local FindFreeSlot
do
	local slots = {}
	FindFreeSlot = function(self, item)
		local bag = FindBagWithRoom(self, GetItemFamily(item))
		if not bag then return end
		wipe(slots)
		GetContainerFreeSlots(bag, slots)
		return GetSlotId(bag, slots[1])
	end
end

function containerProto:OnClick(...)
	local kind, data1, data2 = GetCursorInfo()
	local itemLink
	if kind == "item" then
		itemLink = data2
	elseif kind == "merchant" then
		itemLink = GetMerchantItemLink(data1)
	else
		return
	end
	self:Debug('OnClick', kind, data1, data2, '=>', itemLink)
	if itemLink then
		local slotId = FindFreeSlot(self, itemLink)
		if slotId then
			local button = self.buttons[slotId]
			if button then
				local button = button:GetRealButton()
				self:Debug('Redirecting click to', button)
				return button:GetScript('OnClick')(button, ...)
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Regions and global layout
--------------------------------------------------------------------------------

function containerProto:AddHeaderWidget(widget, order, width, yOffset, side)
	local region = (side == "LEFT") and self.HeaderLeftRegion or self.HeaderRightRegion
	region:AddWidget(widget, order, width, 0, yOffset)
end

function containerProto:AddBottomWidget(widget, side, order, height, xOffset, yOffset)
	local region = (side == "RIGHT") and self.BottomRightRegion or self.BottomLeftRegion
	region:AddWidget(widget, order, height, xOffset, yOffset)
end

function containerProto:GetContentMinWidth()
	return max(
        self:IsSirusReference() and self.SirusBagStrip and self.SirusBagStrip:GetWidth() or 0,
		(self.BottomLeftRegion:IsShown() and self.BottomLeftRegion:GetWidth() or 0) +
		(self.BottomRightRegion:IsShown() and self.BottomRightRegion:GetWidth() or 0),
		self.Title:GetStringWidth() + 40 +
		(self.HeaderLeftRegion:IsShown() and (self.HeaderLeftRegion:GetWidth() + 4) or 0) +
		(self.HeaderRightRegion:IsShown() and (self.HeaderRightRegion:GetWidth() + 4) or 0)
		)
end

function containerProto:IsSirusReference()
    local cfg = addon.db.profile.sirusLayout
    return cfg.enabled and cfg.reference
end

function containerProto:GetSirusSearchY()
    return self:IsSirusReference() and 63 or 31
end

function containerProto:GetSirusTopPadding()
    return self:GetSirusSearchY() + ((self.SirusSearch and self.SirusSearch:IsShown()) and 27 or 4)
end

function containerProto:CreateSirusChrome()
    local body = CreateFrame("Frame", nil, self)
    body:SetFrameLevel(max(0,self:GetFrameLevel()-1))
    body:EnableMouse(false)
    body:SetPoint("TOPLEFT",self,"TOPLEFT",0,-32)
    body:SetPoint("BOTTOMRIGHT",self,"BOTTOMRIGHT",0,0)
    self.SirusBody = body
    local bar = body:CreateTexture(nil, "BACKGROUND")
    bar:SetTexture(.105, .095, .08, 1)
    self.SirusTitleBar = bar
    local line = body:CreateTexture(nil, "ARTWORK")
    line:SetTexture(.55, .49, .37, .8)
    self.SirusTitleLine = line
    local footer = body:CreateTexture(nil, "BACKGROUND")
    footer:SetTexture(.10, .09, .075, .95)
    footer:SetPoint("BOTTOMLEFT", 4, 4)
    footer:SetPoint("BOTTOMRIGHT", -4, 4)
    footer:SetHeight(25)
    self.SirusFooter = footer
    self.SirusBagStrip = CreateFrame("Frame", nil, self)
    self.SirusBagStrip:SetPoint("TOPLEFT", 2, -1)
    self.SirusBagStrip:SetSize(1, 31)
    self.SirusBagStrip:SetFrameLevel(self.ClickReceiver:GetFrameLevel()+1)
    local ids = {}
    for id in pairs(self.bagIds) do if id ~= KEYRING_CONTAINER then ids[#ids+1] = id end end
    tsort(ids)
    self.SirusBagIcons = {}
    for i,id in ipairs(ids) do
        local cell = CreateFrame("Button", nil, self.SirusBagStrip)
        cell:SetSize(29,29)
        cell:SetPoint("LEFT", (i-1)*30, 0)
        local bg = cell:CreateTexture(nil,"BACKGROUND")
        bg:SetAllPoints()
        bg:SetTexture(.10,.10,.09,1)
        cell.icon = cell:CreateTexture(nil,"ARTWORK")
        cell.icon:SetPoint("TOPLEFT",2,-2)
        cell.icon:SetPoint("BOTTOMRIGHT",-2,2)
        local border = cell:CreateTexture(nil,"OVERLAY")
        border:SetAllPoints()
        border:SetTexture([[Interface\AddOns\AdiBags\assets\SirusSlotBorder]])
        cell.border = border
        cell:SetHighlightTexture([[Interface\Buttons\ButtonHilight-Square]],"ADD")
        cell.count = cell:CreateFontString(nil,"OVERLAY","NumberFontNormalSmall")
        cell.count:SetPoint("BOTTOMRIGHT",-3,3)
        cell.bagId = id
        -- Read-only overview: original equipped-bags toggle remains responsible for bag management.
        -- Use the original toggle's state, not a new bag-action implementation.
        cell:SetScript("OnClick",function()
            if InCombatLockdown() then return end
            local toggle = self.SirusBagToggle
            toggle:SetChecked(not toggle:GetChecked())
            BagSlotButton_OnClick(toggle)
        end)
        addon.SetupTooltip(cell,function(_,tip)
            local total = GetContainerNumSlots(id) or 0
            local free = GetContainerNumFreeSlots(id) or 0
            tip:AddLine(id == BACKPACK_CONTAINER and L["Backpack"] or (id == BANK_CONTAINER and L["Bank"] or L["Equipped bags"]))
            tip:AddLine((GetLocale()=="ruRU" and "Свободно: " or "Free: ")..free.." / "..total,1,1,1)
        end)
        self.SirusBagIcons[#self.SirusBagIcons+1] = cell
    end
    self.SirusBagStrip:SetWidth(max(1,#ids*30))
end

function containerProto:RefreshSirusBagIcons()
    if not self.SirusBagIcons then return end
    for _,cell in ipairs(self.SirusBagIcons) do
        local id = cell.bagId
        local texture
        if id == BACKPACK_CONTAINER then texture = [[Interface\Buttons\Button-Backpack-Up]]
        elseif id == BANK_CONTAINER then texture = [[Interface\Icons\INV_Misc_Bag_10]]
        else
            local inv = ContainerIDToInventoryID and ContainerIDToInventoryID(id)
            if inv then
                texture = GetInventoryItemTexture("player", inv)
                if not texture and GetInventoryItemLink then
                    local link = GetInventoryItemLink("player",inv)
                    if link then texture = select(10,GetItemInfo(link)) end
                end
            end
            if not texture and not self.isBank and id >= 1 and id <= 4 then
                local button = _G["CharacterBag"..(id-1).."Slot"]
                if button then
                    local icon = _G[button:GetName().."IconTexture"] or button.icon
                    if icon and icon.GetTexture then texture = icon:GetTexture() end
                end
            end
        end
        cell.icon:SetTexture(texture or [[Interface\PaperDoll\UI-PaperDoll-Slot-Bag]])
        cell.icon:SetTexCoord(.07,.93,.07,.93)
        cell.border:SetVertexColor(texture and .65 or .38, texture and .78 or .38, texture and .43 or .38)
        local total = GetContainerNumSlots(id) or 0
        local free = GetContainerNumFreeSlots(id) or 0
        cell.count:SetText(total > 0 and tostring(free) or "")
    end
end

function containerProto:UpdateSirusChrome()
    if not self.SirusTitleBar then return end
    local ref = self:IsSirusReference()
    local y = ref and 36 or BAG_INSET
    self.HeaderLeftRegion:ClearAllPoints()
    self.HeaderLeftRegion:SetPoint("TOPLEFT", BAG_INSET, -y)
    self.HeaderRightRegion:ClearAllPoints()
    self.HeaderRightRegion:SetPoint("TOPRIGHT", -32, -y)
    self.CloseButton:ClearAllPoints()
    self.CloseButton:SetPoint("TOPRIGHT", -2, -(y-6))
    self.SirusTitleBar:ClearAllPoints()
    self.SirusTitleBar:SetPoint("TOPLEFT",self,"TOPLEFT",4,-(y-3))
    self.SirusTitleBar:SetPoint("TOPRIGHT",self,"TOPRIGHT",-4,-(y-3))
    self.SirusTitleBar:SetHeight(24)
    self.SirusTitleLine:ClearAllPoints()
    self.SirusTitleLine:SetPoint("TOPLEFT",self,"TOPLEFT",6,-(y+22))
    self.SirusTitleLine:SetPoint("TOPRIGHT",self,"TOPRIGHT",-6,-(y+22))
    self.SirusTitleLine:SetHeight(1)
    if ref then
        self.SirusBody:Show(); self.SirusTitleBar:Show(); self.SirusTitleLine:Show(); self.SirusFooter:Show(); self.SirusBagStrip:Show()
        self.Title:SetTextColor(1,.82,.20)
    else
        self.SirusBody:Hide(); self.SirusTitleBar:Hide(); self.SirusTitleLine:Hide(); self.SirusFooter:Hide(); self.SirusBagStrip:Hide()
        self.Title:SetTextColor(addon.bagFont:GetTextColor())
    end
    if self.SirusSearch then
        self.SirusSearch:ClearAllPoints()
        self.SirusSearch:SetPoint("TOPLEFT",self,"TOPLEFT",13,-self:GetSirusSearchY())
        self.SirusSearch:SetPoint("TOPRIGHT",self,"TOPRIGHT",-13,-self:GetSirusSearchY())
    end
    self.Content:ClearAllPoints()
    self.Content:SetPoint("TOPLEFT",BAG_INSET,-self:GetSirusTopPadding())
    self:RefreshSirusBagIcons()
    self:RequestLayout()
end

function containerProto:OnLayout()
	local bottomHeight = 0
	if self.BottomLeftRegion:IsShown() then
		bottomHeight = self.BottomLeftRegion:GetHeight() + BAG_INSET
	end
	if self.BottomRightRegion:IsShown() then
		bottomHeight = max(bottomHeight, self.BottomRightRegion:GetHeight() + BAG_INSET)
	end
	self:SetWidth(BAG_INSET * 2 + max(self:GetContentMinWidth(), self.Content:GetWidth()))
	self:SetHeight(self:GetSirusTopPadding() + BAG_INSET + bottomHeight + self.Content:GetHeight())
end

--------------------------------------------------------------------------------
-- Miscellaneous
--------------------------------------------------------------------------------

function containerProto:UpdateSkin()
	local backdrop, r, g, b, a = addon:GetContainerSkin(self.name)
    local cfg = addon.db.profile.sirusLayout
    local theme = cfg.enabled and cfg.theme or 'custom'
    if self:IsSirusReference() and theme == 'custom' then
        backdrop = {bgFile = [[Interface\AddOns\AdiBags\assets\SirusPanel]], edgeFile = [[Interface\Tooltips\UI-Tooltip-Border]], edgeSize=14, insets={left=3,right=3,top=3,bottom=3}}
        r,g,b,a = 1,1,1,1
    elseif theme == 'dark' then r,g,b,a = .07,.09,.13,.97
    elseif theme == 'classic' then r,g,b,a = .18,.13,.08,.97
    elseif theme == 'minimal' then
        backdrop = {bgFile = [[Interface\Buttons\WHITE8X8]], edgeFile = [[Interface\Buttons\WHITE8X8]], edgeSize = 1, insets = {left=1,right=1,top=1,bottom=1}}
        r,g,b,a = .045,.045,.045,.97
    end
	local target = self
    if self:IsSirusReference() and self.SirusBody then
        self:SetBackdrop(nil)
        target = self.SirusBody
    end
    target:SetBackdrop(backdrop)
    target:SetBackdropColor(r, g, b, a)
	local m = max(r, g, b)
	if m == 0 then
		target:SetBackdropBorderColor(0.5, 0.5, 0.5, a)
	else
		target:SetBackdropBorderColor(.68,.64,.56,a)
	end
    self:UpdateSirusChrome()
end

--------------------------------------------------------------------------------
-- Bag content scanning
--------------------------------------------------------------------------------

local IsValidItemLink = addon.IsValidItemLink

function containerProto:UpdateContent(bag)
	self:Debug('UpdateContent', bag)
	local added, removed, changed = self.added, self.removed, self.changed
	local content = self.content[bag]
	local newSize = GetContainerNumSlots(bag)
	local _, bagFamily = GetContainerNumFreeSlots(bag)
	bagFamily = bag == KEYRING_CONTAINER and 256 or bagFamily
	content.family = bagFamily
	for slot = 1, newSize do
		local itemId = GetContainerItemID(bag, slot)
		-- Explicitly clear empty keyring slots to remove ghost buttons
		if bag == KEYRING_CONTAINER and not itemId then
			if content[slot] then
				removed[content[slot].slotId] = content[slot].link or true
				content[slot] = nil
			end

		else
			-- ✅ Normal item handling logic
			local link = GetContainerItemLink(bag, slot)
			do
				local slotData = content[slot]
				if not slotData then
					slotData = {
						bag = bag,
						slot = slot,
						slotId = GetSlotId(bag, slot),
						bagFamily = bagFamily,
						count = 0,
						isBank = self.isBank,
					}
					content[slot] = slotData
				end

				local name, _, count, quality, iLevel, reqLevel, class, subclass, maxStack, equipSlot, texture, vendorPrice
				if itemId then
                    if not link or not IsValidItemLink(link) then link = nil end
					name, _, quality, iLevel, reqLevel, class, subclass, maxStack, equipSlot, texture, vendorPrice = GetItemInfo(link or itemId)
					count = select(2, GetContainerItemInfo(bag, slot)) or 0
				else
					link, count = false, 0
				end

                local maxStackSize = maxStack or (link and 1 or 0)
                local identityChanged = slotData.link ~= link or slotData.itemId ~= itemId or slotData.bagFamily ~= bagFamily
                local dataChanged = slotData.count ~= count or slotData.name ~= name or slotData.quality ~= quality
                    or slotData.iLevel ~= iLevel or slotData.reqLevel ~= reqLevel or slotData.class ~= class
                    or slotData.subclass ~= subclass or slotData.equipSlot ~= equipSlot or slotData.maxStack ~= maxStackSize
                    or slotData.vendorPrice ~= vendorPrice or slotData.texture ~= texture
                if identityChanged then
                    removed[slotData.slotId] = slotData.link or true
                    added[slotData.slotId] = slotData
                elseif dataChanged then
                    changed[slotData.slotId] = slotData
                end
                slotData.count, slotData.link, slotData.itemId, slotData.bagFamily = count, link, itemId, bagFamily
                slotData.name, slotData.quality, slotData.iLevel, slotData.reqLevel, slotData.class, slotData.subclass, slotData.equipSlot, slotData.texture, slotData.vendorPrice = name, quality, iLevel, reqLevel, class, subclass, equipSlot, texture, vendorPrice
                slotData.maxStack = maxStackSize

			end -- slot data
		end -- skip empty keyring
	end
	for slot = content.size, newSize + 1, -1 do
		local slotData = content[slot]
		if slotData then
			removed[slotData.slotId] = slotData.link or true
			content[slot] = nil
		end
	end
	content.size = newSize
end

function containerProto:HasContentChanged()
	return not not (next(self.added) or next(self.removed) or next(self.changed))
end

--------------------------------------------------------------------------------
-- Item dispatching
--------------------------------------------------------------------------------

function containerProto:GetStackButton(key)
	local stack = self.stacks[key]
	if not stack then
		stack = addon:AcquireStackButton(self, key)
		self.stacks[key] = stack
	end
	return stack
end

function containerProto:GetSection(name, category)
	local key = addon:BuildSectionKey(name, category)
	local section = self.sections[key]
	if not section then
		section = addon:AcquireSection(self, name, category)
		self.sections[key] = section
	end
	return section
end

local function FilterByBag(slotData)
	local bag = slotData.bag
	local name
	if bag == KEYRING_CONTAINER then
		name = L['Keyring']
	elseif bag == BACKPACK_CONTAINER then
		name = L['Backpack']
	elseif bag == BANK_CONTAINER then
		name = L['Bank']
	elseif bag <= NUM_BAG_SLOTS then
		name = format(L["Bag #%d"], bag)
	else
		name = format(L["Bank bag #%d"], bag - NUM_BAG_SLOTS)
	end
	if slotData.itemId and not slotData.link then
        return name, nil, nil, false
	elseif slotData.link then
		local shouldStack, stackHint = addon:ShouldStack(slotData)
		return name, nil, nil, shouldStack, stackHint and strjoin('#', tostring(stackHint), name)
	else
		return name, nil, nil, addon.db.profile.virtualStacks.freeSpace, name
	end
end

local MISCELLANEOUS = addon.BI['Miscellaneous']
local FREE_SPACE = L["Free space"]
function containerProto:FilterSlot(slotData)
	if self.BagSlotPanel:IsShown() then
		return FilterByBag(slotData)
	elseif slotData.itemId and not slotData.link then
        return MISCELLANEOUS, MISCELLANEOUS, nil, false
	elseif slotData.link then
		local section, category, filterName = addon:Filter(slotData, MISCELLANEOUS)
		return section, category, filterName, addon:ShouldStack(slotData)
	else
		return FREE_SPACE, nil, nil, addon:ShouldStack(slotData)
	end
end

function containerProto:DispatchItem(slotData)
	local slotId = slotData.slotId
	local sectionName, category, filterName, shouldStack, stackHint = self:FilterSlot(slotData)
	assert(sectionName, "sectionName is nil, item: "..(slotData.link or "none"))
	local stackKey
    if shouldStack then
        -- Do not merge across sections or variants. Unknown binding is kept separate.
        local binding = ''
        if slotData.itemId and addon.GetSirusTradeStatus then
            binding = addon:GetSirusTradeStatus(slotData.bag,slotData.slot,slotData.link)
            if binding == 'unknown' then binding = 'slot:'..slotId end
        end
        stackKey = strjoin('#', tostring(stackHint), tostring(slotData.bagFamily), sectionName, category or sectionName, tostring(slotData.link or ''), binding)
    end
	local button = self.buttons[slotId]
	if button then
		if shouldStack then
			if not button:IsStack() or button:GetKey() ~= stackKey then
				self:RemoveSlot(slotId)
				button = nil
			end
		elseif button:IsStack() then
			self:RemoveSlot(slotId)
			button = nil
		end
	end
	if not button then
		if shouldStack then
			button = self:GetStackButton(stackKey)
			button:AddSlot(slotId)
		else
			button = addon:AcquireItemButton(self, slotData.bag, slotData.slot)
		end
	else
		button:FullUpdate()
	end
	local section = self:GetSection(sectionName, category or sectionName)
	if button:GetSection() ~= section then
		section:AddItemButton(slotId, button)
	end
	button.filterName = filterName
	self.buttons[slotId] = button
end

function containerProto:RemoveSlot(slotId)
	local button = self.buttons[slotId]
	if button then
		self.buttons[slotId] = nil
		if button:IsStack() then
			button:RemoveSlot(slotId)
			if button:IsEmpty() then
				self.stacks[button:GetKey()] = nil
				button:Release()
			end
		else
			button:Release()
		end
	end
end

function containerProto:UpdateButtons()
	if not self:HasContentChanged() then return end
	self:Debug('UpdateButtons')

	local added, removed, changed = self.added, self.removed, self.changed
	self:SendMessage('AdiBags_PreContentUpdate', self, added, removed, changed)

	--[===[@debug@
	local numAdded, numRemoved, numChanged = 0, 0, 0
	--@end-debug@]===]

	for slotId in pairs(removed) do
		self:RemoveSlot(slotId)
		--[===[@debug@
		numRemoved = numRemoved + 1
		--@end-debug@]===]
	end

	if next(added) then
		self:SendMessage('AdiBags_PreFilter', self)
		for slotId, slotData in pairs(added) do
			self:DispatchItem(slotData)
			--[===[@debug@
			numAdded = numAdded + 1
			--@end-debug@]===]
		end
		self:SendMessage('AdiBags_PostFilter', self)
	end

    if next(changed) then
        self:SendMessage('AdiBags_PreFilter', self)
        for slotId, slotData in pairs(changed) do
            self:DispatchItem(slotData)
            local button = self.buttons[slotId]
            local section = button and button:GetSection()
            if section then section:SetDirtyLevel((InCombatLockdown() or GetCursorInfo()) and 1 or 2) end
        end
        self:SendMessage('AdiBags_PostFilter', self)
    end

	self.sirusSearchDirty=true
    self:SendMessage('AdiBags_PostContentUpdate', self, added, removed, changed)

	--[===[@debug@
	self:Debug(numRemoved, 'slot(s) removed', numAdded, 'slot(s) added and', numChanged, 'slot(s) changed')
	--@end-debug@]===]

	wipe(added)
	wipe(removed)
	wipe(changed)
end

function containerProto:RedispatchAllItems()
	self:UpdateButtons()
	if self.filtersChanged then
		self:Debug('RedispatchAllItems')
		self:SendMessage('AdiBags_PreFilter', self)
		for bag, content in pairs(self.content) do
			for slot=1,content.size do
                local slotData=content[slot]
                if slotData then self:DispatchItem(slotData) end
            end
		end
		self:SendMessage('AdiBags_PostFilter', self)
        self.sirusSearchDirty=true
		self.filtersChanged = nil
	end
end

--------------------------------------------------------------------------------
-- Section layout
--------------------------------------------------------------------------------

local function CompareSections(a, b)
    local cfg = addon.db.profile.sirusLayout
    local order = addon.db.char.sirusOrders[a.container.name]
    if cfg.enabled and cfg.reorder and order then
        local ra, rb = order[a.key] or math.huge, order[b.key] or math.huge
        if ra ~= rb then return ra < rb end
    end
	local orderA, orderB = a:GetOrder(), b:GetOrder()
	if orderA == orderB then
		if a.category == b.category then
			return a.name < b.name
		else
			return a.category < b.category
		end
	else
		return orderA > orderB
	end
end

local sections = {}

local function GetBestSection(maxWidth, maxHeight, xOffset, rowHeight, category)
	local bestIndex, leastWasted, bestWidth, bestHeight
	for index, section in ipairs(sections) do
		if category and section.category ~= category then
			break
		end
		local fit, width, height, wasted = section:FitInSpace(maxWidth, maxHeight, xOffset, rowHeight)
		if fit then
			if not leastWasted or wasted < leastWasted then
				bestIndex, bestWidth, bestHeight, leastWasted = index, width, height, wasted
			end
		end
	end
	return bestIndex, bestWidth, bestHeight
end

local getNextSection = {
	-- 0: keep section of the same category together and in the right order
	[0] = function(maxWidth, maxHeight, xOffset, rowHeight)
	local fit, width, height = sections[1]:FitInSpace(maxWidth, maxHeight, xOffset, rowHeight)
	if fit then
		return 1, width, height
	end
end,
	-- 1: keep categories together
	[1] = function(maxWidth, maxHeight, xOffset, rowHeight)
	return GetBestSection(maxWidth, maxHeight, xOffset, rowHeight, sections[1].category)
end,
	-- 2: do not care about ordering
	[2] = function(maxWidth, maxHeight, xOffset, rowHeight)
	return GetBestSection(maxWidth, maxHeight, xOffset, rowHeight)
end
}

local function DoLayoutSections(self, rowWidth, maxHeight)
	rowWidth = rowWidth + ITEM_SIZE - SECTION_SPACING

	local minHeight = 0
	for key, section in pairs(self.sections) do
		if not section:IsCollapsed() and not section:IsDisplayEmpty() then
			local fit, _, _, _, height = section:FitInSpace(rowWidth, 10000, 0, 0)
			if fit and height > minHeight then
				minHeight = height
			end
			tinsert(sections, section)
		end
	end
	tsort(sections, CompareSections)
	if minHeight > maxHeight then
		maxHeight = minHeight
	end

	local content = self.Content
    local cfg = addon.db.profile.sirusLayout
    local custom = cfg.enabled and cfg.reorder and addon.db.char.sirusOrders[self.name]
	local getNext = getNextSection[custom and 0 or addon.db.profile.laxOrdering]

	local wasted = 0
	local contentWidth, contentHeight = 0, 0
	local columnX, numColumns = 0, 0
	local section
	local num = #sections
	while num > 0 do
		local columnWidth, y = 0, 0
		while num > 0 and y < maxHeight do
			local rowHeight, x = 0, 0
			while num > 0 and x < rowWidth do
				local index, width, height = getNext(rowWidth - x, maxHeight - y, x, rowHeight)
				if not index then
					break
				end
				section = tremove(sections, index)
				num = num - 1
				section:SetPoint("TOPLEFT", content, columnX + x, -y)
				section:SetSizeInSlots(width, height)
				section:SetHeaderOverflow(true)
				x = x + section:GetWidth() + SECTION_SPACING
				rowHeight = max(rowHeight, section:GetHeight())
			end
			if section then
				section:SetHeaderOverflow(false)
			end			
			if x > 0 then
				y = y + rowHeight + ITEM_SPACING
				columnWidth = max(columnWidth, x)
				contentHeight = max(contentHeight, y)
			else
				break
			end
		end
		wasted = max(wasted, contentHeight - y)
		if y > 0 then
			numColumns = numColumns + 1
			columnX = columnX + columnWidth
			contentWidth = max(contentWidth, columnX)
		else
			break
		end
	end
	return contentWidth - SECTION_SPACING, contentHeight - ITEM_SPACING, numColumns, wasted, minHeight
end

local function HideSirusGroups(self)
    for _,header in pairs(self.SirusGroupHeaders or {}) do header:Hide() end
end

local function GroupTitle(category)
    if category == L['Equipment'] then return L['Equipment'] end
    if category == addon.BI['Trade Goods'] then return GetLocale()=="ruRU" and "Ремесло" or "Crafting" end
end

local function ShowSirusGroup(self, group, x, y, width)
    local header = self.SirusGroupHeaders[group.category]
    if not header then
        header = CreateFrame("Button",nil,self.Content)
        header:SetFrameLevel(self.ClickReceiver:GetFrameLevel()+2)
        header:SetHeight(25)
        header:SetNormalFontObject(GameFontNormal)
        header.label = header:GetFontString()
        if not header.label then header:SetText(" "); header.label = header:GetFontString() end
        header.label:SetJustifyH("LEFT")
        header.label:ClearAllPoints()
        header.label:SetPoint("LEFT",17,-2)
        header.arrow = header:CreateTexture(nil,"OVERLAY")
        header.arrow:SetSize(12,12)
        header.arrow:SetPoint("LEFT",2,-2)
        local line = header:CreateTexture(nil,"ARTWORK")
        line:SetTexture(.50,.45,.36,.6)
        line:SetPoint("TOPLEFT",0,0); line:SetPoint("TOPRIGHT",0,0); line:SetHeight(1)
        header:SetScript("OnClick",function()
            local cfg = addon.db.profile.sirusLayout
            if GetCursorInfo() or not cfg.fold or self.sirusSearchView then return end
            local key = self.name..':group:'..header.category
            local folded = addon.db.char.sirusFolded
            folded[key] = not folded[key] or nil
            for _,section in pairs(self.sections) do if section.category == header.category then section:SetDirtyLevel(2) end end
            addon:SendMessage('AdiBags_LayoutChanged')
        end)
        self.SirusGroupHeaders[group.category] = header
    end
    header.category = group.category
    header:SetText(group.title..(group.folded and (" ("..group.count..")") or ""))
    header.arrow:SetTexture(group.folded and [[Interface\AddOns\AdiBags\assets\SirusArrowRight]] or [[Interface\AddOns\AdiBags\assets\SirusArrowDown]])
    header.label:SetTextColor(1,.82,.2)
    header:ClearAllPoints(); header:SetPoint("TOPLEFT",self.Content,x,-y); header:SetWidth(width); header:Show()
end

local function DoSirusGroupedLayout(self, rowWidth, maxHeight)
    if not self:IsSirusReference() or self.BagSlotPanel:IsShown() then return end
    local ordered, groups, byCategory = {}, {}, {}
    local free = L['Free space']
    for _,section in pairs(self.sections) do if not section:IsCollapsed() and not section:IsDisplayEmpty() then ordered[#ordered+1] = section end end
    tsort(ordered,function(a,b)
        if (a.category==free) ~= (b.category==free) then return b.category==free end
        return CompareSections(a,b)
    end)
    for _,section in ipairs(ordered) do
        local cat = section.category
        local group = byCategory[cat]
        if not group then
            group={category=cat,title=GroupTitle(cat),sections={},count=0}
            group.folded = not self.sirusSearchView and group.title and addon.db.profile.sirusLayout.fold and addon.db.char.sirusFolded[self.name..':group:'..cat]
            byCategory[cat]=group; groups[#groups+1]=group
        end
        group.sections[#group.sections+1]=section; group.count=group.count+section:GetDisplayCount()
    end
    local width = max(rowWidth,self:GetContentMinWidth())
    local x,y,rh=0,0,0
    local plan, headers, hidden = {}, {}, {}
    local function nextRow(gap)
        if rh>0 then y=y+rh+(gap or ITEM_SPACING); x=0; rh=0 end
    end
    for _,group in ipairs(groups) do
        if group.title or group.category==free then nextRow(7) end
        if group.title then headers[#headers+1]={group=group,y=y}; y=y+25 end
        if group.folded then
            for _,section in ipairs(group.sections) do hidden[#hidden+1]=section end
        else
            for _,section in ipairs(group.sections) do
                local fit,cols,rows,_,h=section:FitInSpace(width-x,10000,x,10000)
                if not fit then nextRow(); fit,cols,rows,_,h=section:FitInSpace(width,10000,0,0) end
                if not fit then return end
                plan[#plan+1]={section=section,x=x,y=y,cols=cols,rows=rows}
                x=x+cols*(ITEM_SIZE+ITEM_SPACING)-ITEM_SPACING+SECTION_SPACING
                rh=max(rh,h)
            end
        end
        if group.title then nextRow(7) end
    end
    nextRow(0)
    if y>maxHeight then return end -- compact multi-column legacy layout on short screens
    for _,entry in ipairs(plan) do
        local section=entry.section
        if section.sirusGroupHidden then
            section.sirusGroupHidden = nil
            section:Show()
            section:SetDirtyLevel(2)
        end
        section:ClearAllPoints(); section:SetPoint("TOPLEFT",self.Content,entry.x,-entry.y)
        section:SetSizeInSlots(entry.cols,entry.rows); section:SetHeaderOverflow(false)
    end
    for _,section in ipairs(hidden) do
        section.sirusGroupHidden = true
        if section:IsShown() then section:Hide() end
        -- The group header now reflects the current count. Reorder on reveal.
        section:ClearDirtyLevel()
    end
    for _,entry in ipairs(headers) do ShowSirusGroup(self,entry.group,0,entry.y,width) end
    return width,max(1,y)
end

function containerProto:LayoutSections(cleanLevel)
    local search=addon:GetModule('SearchHighlight',true)
    if search and search.PrepareView then search:PrepareView(self) end

	local num = 0
	local dirtyLevel = self.dirtyLevel or 0
	local stickyDirty = 0
	for key, section in pairs(self.sections) do
		if section:IsEmpty() then
            local groupHidden = section.sirusGroupHidden
			section:Release()
			self.sections[key] = nil
			dirtyLevel = max(dirtyLevel, groupHidden and 2 or 1)
		elseif section:IsCollapsed() or section:IsDisplayEmpty() then
			if section:IsShown() then
				section:Hide()
				dirtyLevel = max(dirtyLevel, 1)
			end
		else
			num = num + 1
            if section.sirusGroupHidden then
                if section:IsShown() then section:Hide() end
                if section:GetDirtyLevel() > 0 then dirtyLevel = max(dirtyLevel, 2) end
			elseif not section:IsShown() then
				section:Show()
				dirtyLevel = max(dirtyLevel, 2, section:GetDirtyLevel())
			else
				dirtyLevel = max(dirtyLevel, section:GetDirtyLevel())
			end
		end
	end

	if self.forceLayout then
		cleanLevel = -1
		self.forceLayout = nil
	elseif cleanLevel == true then
		cleanLevel = 0
	elseif not cleanLevel then
		cleanLevel = 1
	end

	self:Debug('LayoutSections: #sections=', num, 'cleanLevel=', cleanLevel, 'dirtyLevel=', dirtyLevel, '=>', (dirtyLevel > cleanLevel) and "cleanup required" or "NO-OP")

	if dirtyLevel > cleanLevel then
        HideSirusGroups(self)

		if num == 0 then
			self.Content:SetSize(0.5, 0.5)

		else
			local rowWidth = (ITEM_SIZE + ITEM_SPACING) * addon.db.profile.rowWidth[self.name] - ITEM_SPACING
			local maxHeight = addon.db.profile.maxHeight * UIParent:GetHeight() * UIParent:GetEffectiveScale() / self:GetEffectiveScale()
			local contentWidth, contentHeight = DoSirusGroupedLayout(self,rowWidth,maxHeight)
            if not contentWidth then
                -- The compact fallback does not have group headers.
                for _,section in pairs(self.sections) do
                    if section.sirusGroupHidden then
                        section.sirusGroupHidden = nil
                        if not section:IsCollapsed() and not section:IsDisplayEmpty() then section:Show(); section:SetDirtyLevel(2) end
                    end
                end
            local numColumns, wastedHeight, minHeight
            contentWidth, contentHeight, numColumns, wastedHeight, minHeight = DoLayoutSections(self, rowWidth, maxHeight)
			if numColumns > 1 and wastedHeight / contentHeight > 0.1 then
				local totalHeight = contentHeight * numColumns - wastedHeight
				if totalHeight / numColumns < minHeight then
					numColumns = numColumns - 1
				end
				maxHeight = totalHeight / numColumns + (ITEM_SIZE + ITEM_SPACING)
				contentWidth, contentHeight, numColumns, wastedHeight = DoLayoutSections(self, rowWidth, maxHeight)
			elseif numColumns == 1 and contentWidth < self:GetContentMinWidth()  then
				contentWidth, contentHeight, numColumns, wastedHeight = DoLayoutSections(self, self:GetContentMinWidth(), maxHeight)
			end

            end
			self.Content:SetSize(contentWidth, contentHeight)
		end

		dirtyLevel = 0
	end

	for key, section in pairs(self.sections) do
		if section:IsShown() then
			section:Layout(cleanLevel)
			dirtyLevel = max(dirtyLevel, section:GetDirtyLevel())
		end
	end

	self.dirtyLevel = dirtyLevel
	local dirtyLayout = dirtyLevel > 0
	self:Debug('LayoutSections: done, layout is', dirtyLayout and "dirty" or "clean")
	if self.dirtyLayout ~= dirtyLayout then
		self.dirtyLayout = dirtyLayout
		self:SendMessage('AdiBags_ContainerLayoutDirty', self, dirtyLayout)
	end
end
