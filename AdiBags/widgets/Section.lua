--[[
AdiBags - Adirelle's bag addon.
Copyright 2010-2011 Adirelle (adirelle@tagada-team.net)
All rights reserved.
--]]

local addonName, addon = ...
local L = addon.L

--<GLOBALS
local _G = _G
local ceil = _G.ceil
local CreateFont = _G.CreateFont
local CreateFrame = _G.CreateFrame
local floor = _G.floor
local format = _G.format
local GetItemInfo = _G.GetItemInfo
local ipairs = _G.ipairs
local max = _G.max
local min = _G.min
local next = _G.next
local pairs = _G.pairs
local setmetatable = _G.setmetatable
local strjoin = _G.strjoin
local strsplit = _G.strsplit
local tinsert = _G.tinsert
local tostring = _G.tostring
local tsort = _G.table.sort
local wipe = _G.wipe
--GLOBALS>

local ITEM_SIZE = addon.ITEM_SIZE
local ITEM_SPACING = addon.ITEM_SPACING
local SECTION_SPACING = addon.SECTION_SPACING
local SLOT_OFFSET = ITEM_SIZE + ITEM_SPACING
local HEADER_SIZE = addon.HEADER_SIZE

--------------------------------------------------------------------------------
-- Section ordering
--------------------------------------------------------------------------------

local categoryOrder = {
	[L["Free space"]] = -100
}

function addon:SetCategoryOrder(name, order)
	categoryOrder[name] = order
end

function addon:SetCategoryOrders(t)
	for name, order in pairs(t) do
		categoryOrder[name] = order
	end
end

function addon:IterateCategories()
	return pairs(categoryOrder)
end

function addon:GetCategoryOrder(name)
	return categoryOrder[name] or 0
end

--------------------------------------------------------------------------------
-- Initialization and release
--------------------------------------------------------------------------------

local sectionClass, sectionProto = addon:NewClass("Section", "Frame", "AceEvent-3.0")
local sectionPool = addon:CreatePool(sectionClass, "AcquireSection")

local sectionFont = CreateFont(addonName.."SectionHeaderNormalFont")
sectionFont:SetFontObject("GameFontNormalLeft")

function sectionProto:OnCreate()
	self.buttons = {}
	self.slots = {}
	self.freeSlots = {}

	local header = CreateFrame("Button", nil, self)
	header.section = self
	header:SetNormalFontObject(addon.sectionFont)
	header:SetPoint("TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", SECTION_SPACING - ITEM_SPACING, 0)
	header:SetHeight(HEADER_SIZE)
	header:EnableMouse(false)
	header:RegisterForClicks()
	header:SetText("DUMMY")
	header:SetHighlightTexture([[Interface\BUTTONS\UI-Panel-Button-Highlight]], "ADD")
	header:GetHighlightTexture():SetTexCoord(4/128, 76/128, 4/32, 18/32)	
	header:GetFontString():SetAllPoints()	
	self.Header = header
	self:SendMessage('AdiBags_SectionCreated', self)

	self:SetScript('OnShow', self.OnShow)
	self:SetScript('OnHide', self.OnHide)
end

function sectionProto:OnShow()
	for button in pairs(self.buttons) do
		if not self:IsSirusFolded() and not button.sirusSearchHidden then button:Show() else button:Hide() end
	end
end

function sectionProto:OnHide()
	for button in pairs(self.buttons) do
		button:Hide()
	end
end

function sectionProto:ToString()
	return format("Section[%q,%q]", tostring(self.name), tostring(self.category))
end

function addon:BuildSectionKey(name, category)
	return strjoin('#', category or name, name)
end

function addon:SplitSectionKey(key)
	local category, name = strsplit('#', key)
	return name, category
end

function sectionProto:OnAcquire(container, name, category)
	self:SetParent(container)
	self.Header:SetText(name)
	self.name = name
	self.category = category or name
	self.key = addon:BuildSectionKey(name, category)
	self.width = 0
	self.height = 0
	self.count = 0
	self.total = 0
	self.dirtyLevel = 0
	self.container = container
    self.sirusGroupHidden = nil
    self.sirusSearchCount = nil
    self.Header.sirusDragging = nil
    self.Header.sirusDragEnded = nil
	self:RegisterMessage('AdiBags_OrderChanged')
	-- self:RegisterMessage('AdiBags_ConfigChanged')
	-- self:UpdateFont()
	self:UpdateHeaderScripts()
	self:UpdateSirusHeader()
end

-- function sectionProto:UpdateFont()
-- 	local font, size = addon:GetFont()
-- 	local fontstring = self.Header:GetFontString()
-- 	local width = fontstring:GetStringWidth()
-- 	sectionFont:SetFont(font, size-4)
-- 	if self:IsShown() and fontstring:GetStringWidth() ~= width then
-- 		self:SetDirtyLevel(2)
-- 	end
-- end

function sectionProto:OnRelease()
	wipe(self.freeSlots)
	wipe(self.slots)
	wipe(self.buttons)
	self.name = nil
	self.category = nil
	self.container = nil
    self.sirusGroupHidden = nil
    self.sirusSearchCount = nil
end

-- function sectionProto:AdiBags_ConfigChanged(_, name)
-- 	if name == 'skin.font' or name == 'skin.fontSize' then
-- 		return self:UpdateFont()
-- 	end
-- end

function sectionProto:AdiBags_OrderChanged()
    if InCombatLockdown() or (GetCursorInfo and GetCursorInfo()) or addon.globalLock then
        self:SetDirtyLevel(2)
        if self.container then self.container.sirusPendingCompact = true end
        return
    end
	self:ReorderButtons()
end

function sectionProto:GetOrder()
	return self.category and categoryOrder[self.category] or 0
end

function sectionProto:GetKey()
	return self.key
end

function sectionProto:IsSirusFolded()
    if self.container and self.container.sirusSearchView then return false end
    local cfg = addon.db.profile.sirusLayout
    return self.container and cfg.enabled and cfg.fold and addon.db.char.sirusFolded[self.container.name .. ':' .. self.key]
end

function sectionProto:UpdateSirusHeader()
    local cfg = addon.db.profile.sirusLayout
    local folded = self:IsSirusFolded()
    local label = self.name
    if cfg.enabled and cfg.fold then
        if not (self.container and self.container:IsSirusReference()) then
            label = (folded and '+ ' or '- ') .. label
        elseif folded then
            label = '+ ' .. label
        end
        if folded then label = label .. ' (' .. self.count .. ')' end
    end
    self.Header:SetText(label)
    if self.container and self.container:IsSirusReference() then
        self.Header:GetFontString():SetTextColor(1,.82,.20)
    else
        self.Header:GetFontString():SetTextColor(addon.sectionFont:GetTextColor())
    end
end

function sectionProto:ToggleSirusFold()
    if self:IsCollapsed() or GetCursorInfo() or (self.container and self.container.sirusSearchView) then return end
    local key = self.container.name .. ':' .. self.key
    addon.db.char.sirusFolded[key] = not self:IsSirusFolded() or nil
    self:SetDirtyLevel(2)
    self:UpdateSirusHeader()
    self:SendMessage('AdiBags_LayoutChanged')
end

function sectionProto:IsCollapsed()
    if self.container and self.container.sirusSearchView then return false end
	return addon.db.char.collapsedSections[self.key]
end

function sectionProto:SetCollapsed(collapsed)
    if self.container and self.container.sirusSearchView then return end
	collapsed = not not collapsed
	if addon.db.char.collapsedSections[self.key] ~= collapsed then
		addon.db.char.collapsedSections[self.key] = collapsed
		if collapsed then
			self:Hide()
		else
			self:Show()
		end
		self:SendMessage('AdiBags_LayoutChanged')
	end
end

function sectionProto:SetDirtyLevel(level)
	if level > self.dirtyLevel then
		self.dirtyLevel = level
	end
end

function sectionProto:GetDirtyLevel()
	return self.dirtyLevel
end

function sectionProto:ClearDirtyLevel()
	self.dirtyLevel = 0
end

--------------------------------------------------------------------------------
-- Section hooks
--------------------------------------------------------------------------------

local scriptDispatcher = LibStub('CallbackHandler-1.0'):New(addon, 'RegisterSectionHeaderScript', 'UnregisterSectionHeaderScript', 'UnregisterAllSectionHeaderScripts')

local scripts = {
	OnClick = {
		Enable = function(self)
			self:RegisterForClicks("AnyUp")
		end,
		Disable = function(self)
			self:RegisterForClicks()
		end,
		Handler = function(...) return scriptDispatcher:Fire('OnClick', ...) end
	},
	OnEnter = {
		Handler = function(...) return scriptDispatcher:Fire('OnEnter', ...) end
	},
	OnLeave = {
		Handler = function(...) return scriptDispatcher:Fire('OnLeave', ...) end
	},
	OnReceiveDrag = {
		Handler = function(...) return scriptDispatcher:Fire('OnReceiveDrag', ...) end
	}
}

local usedScripts = {}

function sectionProto:UpdateHeaderScripts()
	local header = self.Header
	for name, funcs in pairs(scripts) do
		if not usedScripts[name] and header:GetScript(name) then
			header:SetScript(name, nil)
			if funcs.Disable then
				funcs.Disable(header)
			end
		elseif usedScripts[name] and not header:GetScript(name) then
			header:SetScript(name, funcs.Handler)
			if funcs.Enable then
				funcs.Enable(header)
			end
		end
	end
	header:EnableMouse(not not next(usedScripts))
end

function scriptDispatcher:OnUsed(_, script)
	if not scripts[script] then return end
	addon:Debug('Used SectionHeaderScript', script)
	usedScripts[script] = true
	for section in sectionPool:IterateActiveObjects() do
		section:UpdateHeaderScripts()
	end
end

function scriptDispatcher:OnUnused(_, script)
	if scripts[script] == nil then return end
	addon:Debug('Unused SectionHeaderScript', script)
	usedScripts[script] = nil
	for section in sectionPool:IterateActiveObjects() do
		section:UpdateHeaderScripts()
	end
end

--------------------------------------------------------------------------------
-- Button handling
--------------------------------------------------------------------------------

function sectionProto:AddItemButton(slotId, button)
	if not self.buttons[button] then
		button:SetSection(self)
		self.count = self.count + 1
		self.buttons[button] = slotId
		if self:IsCollapsed() or self:IsSirusFolded() or self.sirusGroupHidden then
			button:Hide()
		else
			button:Show()
			if self.count <= self.total then
				local freeSlots = self.freeSlots
				for index = 1, self.total do
					if freeSlots[index] then
						freeSlots[index] = nil
						self:PutButtonAt(button, index)
                        if addon.db.profile.sirusLayout.compact and not InCombatLockdown() and not GetCursorInfo() then self:SetDirtyLevel(2) end
						return
					end
				end
			end
		end
		self:SetDirtyLevel(2)
	end
end

function sectionProto:RemoveItemButton(button)
	if self.buttons[button] then
		local index = self.slots[button]
		if index and index <= self.total then
			self.freeSlots[index] = true
		end
		self.count = self.count - 1
		self:SetDirtyLevel((self:IsSirusFolded() or self.sirusGroupHidden) and 2 or 1)
		self.slots[button] = nil
		self.buttons[button] = nil
	end
end

function sectionProto:IsEmpty()
    return self.count == 0
end
function sectionProto:GetDisplayCount()
    return self.sirusSearchCount or self.count
end
function sectionProto:IsDisplayEmpty()
    return self:GetDisplayCount()==0
end

--------------------------------------------------------------------------------
-- Iterating
--------------------------------------------------------------------------------
function sectionProto:IterateContainerSlots()
	local button, iter, data
	return function(_, previous)
		while true do
			if not iter then
				button = next(self.buttons, button)
				if not button then
					return
				end
				iter, data, previous = button:IterateSlots()
			end
			local slotId, bag, slot, itemId, count = iter(data, previous)
			if slotId then
				return slotId, bag, slot, itemId, count
			end
			iter, data, previous = nil
		end
	end
end

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------

function sectionProto:PutButtonAt(button, index)
	if self.slots[button] ~= index then
		self:SetDirtyLevel(1)
		self.slots[button] = index
	end
	local row, col = floor((index-1) / self.width), (index-1) % self.width
	button:SetPoint("TOPLEFT", self, "TOPLEFT", col * SLOT_OFFSET, - HEADER_SIZE - row * SLOT_OFFSET)
end

function sectionProto:FitInSpace(maxWidth, maxHeight, xOffset, rowHeight)
    self:UpdateSirusHeader()
    local displayCount=self:GetDisplayCount()
    if displayCount==0 then return false end
	local maxColumns = floor((ceil(maxWidth) + ITEM_SPACING) / SLOT_OFFSET)
    if self:IsSirusFolded() then
        if maxColumns < 1 or maxHeight < HEADER_SIZE then return false end
        local preferred = min(addon.db.profile.rowWidth[self.container.name], max(1, ceil((self.Header:GetFontString():GetStringWidth() + ITEM_SPACING + 4) / SLOT_OFFSET)))
        if maxColumns < preferred and xOffset > 0 then return false end
        local columns = min(maxColumns, preferred)
        return true, columns, 0, maxWidth * maxHeight - columns * SLOT_OFFSET * HEADER_SIZE, HEADER_SIZE
    end
	local maxRows = floor((ceil(maxHeight) - HEADER_SIZE + ITEM_SPACING) / SLOT_OFFSET)
	if maxColumns * maxRows < displayCount then
		return false
	end
	local numColumns, numRows
	if maxColumns >= displayCount then
		numColumns, numRows = displayCount, 1
	else
		numColumns, numRows = maxColumns, ceil(displayCount / maxColumns)
	end
	-- Reserve enough columns for the header when possible. Keep the normal
	-- row limit and fall back to the full-name tooltip for very long labels.
	local preferred = min(addon.db.profile.rowWidth[self.container.name],
		max(1, ceil((self.Header:GetFontString():GetStringWidth() + ITEM_SPACING + 4) / SLOT_OFFSET)))
	if maxColumns < preferred and xOffset > 0 then return false end
	numColumns = max(numColumns, min(maxColumns, preferred))
	numRows = ceil(displayCount / numColumns)
	local height = HEADER_SIZE + ITEM_SIZE * numRows + ITEM_SPACING * max(numRows - 1, 0)
	local available = maxWidth * maxHeight
	local gap = max(0, height - rowHeight) * xOffset
	local occupation = displayCount * SLOT_OFFSET * SLOT_OFFSET + numColumns * SLOT_OFFSET * HEADER_SIZE

	local wasted = available + gap - occupation
	if gap < occupation / 2 then
		return true, numColumns, numRows, wasted, height
	end
end

function sectionProto:SetSizeInSlots(width, height)
	if self.width ~= width or self.height ~= height then
		self.width = width
		self.height = height
		self.total = width * height
		self:SetWidth(ITEM_SIZE * width + ITEM_SPACING * max(width - 1 ,0))
		self:SetHeight(HEADER_SIZE + ITEM_SIZE * height + ITEM_SPACING * max(height - 1, 0))
		self:SetDirtyLevel(2)
	end
end

function sectionProto:SetHeaderOverflow(overflow)
	if self.headerOverflow ~= overflow then
		self.headerOverflow = overflow
		if overflow then
			self.Header:SetPoint("TOPRIGHT", SECTION_SPACING, 0)
		else
			self.Header:SetPoint("TOPRIGHT", 0, 0)
		end
	end
end

function sectionProto:Layout(cleanLevel)
	if self.dirtyLevel > cleanLevel  then
		self:Debug('Layout, cleanLevel=', cleanLevel, 'dirtyLevel=', self.dirtyLevel, '=> reordering buttons')
		self:ReorderButtons()
	end
end

local CompareButtons, PrepareSort, ClearSort
local sortOrder, sortAscending
local buttonOrder = {}
local sortPrices = {}
function sectionProto:ReorderButtons()
	if not self:IsVisible() then return end
	--self:Debug('ReorderButtons, count=', self.count)

	if self:IsCollapsed() then
		return self:Hide()
	else
		self:Show()
	end

    self:UpdateSirusHeader()
    if self:IsSirusFolded() then
        for button in pairs(self.buttons) do button:Hide() end
        wipe(self.slots)
        wipe(self.freeSlots)
        self:ClearDirtyLevel()
        return
    end

	-- Use L["Free space"] to build the locale-independent section key for comparison
	local isFreeSpaceSection = self.key == addon:BuildSectionKey(L["Free space"], L["Free space"])

	for button in pairs(self.buttons) do
		local buttonFamilyIsKeyChain = button.bagFamily == 256 or (button:IsStack() and button:GetBagFamily() == 256)
		local shouldShow = not button.sirusSearchHidden and not (isFreeSpaceSection and buttonFamilyIsKeyChain)

		if shouldShow then
			button:Show()
			tinsert(buttonOrder, button)
		else
			button:Hide()
		end
	end
    sortOrder,sortAscending=addon:GetSirusSortSpec(self)
    PrepareSort(buttonOrder)
    local source,unit=addon:GetSirusPriceSort(sortOrder)
    if source and not InCombatLockdown() then
        local cache={}
        for _,button in ipairs(buttonOrder) do
            local total,priced=addon:GetSirusButtonValue(button,source,cache)
            if unit and total and priced and priced>0 then total=total/priced end
            sortPrices[button]=total
        end
        tsort(buttonOrder,function(a,b)
            local pa,pb=sortPrices[a],sortPrices[b]
            if pa~=pb then
                if pa==nil then return false end
                if pb==nil then return true end
                if sortAscending then return pa<pb end
                return pa>pb
            end
            return CompareButtons(a,b)
        end)
        wipe(sortPrices)
    else tsort(buttonOrder,CompareButtons) end

	local slots, freeSlots = self.slots, self.freeSlots
	wipe(freeSlots)
	wipe(slots)
	for index, button in ipairs(buttonOrder) do
		self:PutButtonAt(button, index)
	end
	for index = #buttonOrder + 1, self.total do
		freeSlots[index] = true
	end

	self:ClearDirtyLevel()
	wipe(buttonOrder)
    ClearSort()
end

--------------------------------------------------------------------------------
-- Item sorting
--------------------------------------------------------------------------------

local EQUIP_LOCS = {
	INVTYPE_AMMO = 0,
	INVTYPE_HEAD = 1,
	INVTYPE_NECK = 2,
	INVTYPE_SHOULDER = 3,
	INVTYPE_BODY = 4,
	INVTYPE_CHEST = 5,
	INVTYPE_ROBE = 5,
	INVTYPE_WAIST = 6,
	INVTYPE_LEGS = 7,
	INVTYPE_FEET = 8,
	INVTYPE_WRIST = 9,
	INVTYPE_HAND = 10,
	INVTYPE_FINGER = 11,
	INVTYPE_TRINKET = 13,
	INVTYPE_CLOAK = 15,
	INVTYPE_WEAPON = 16,
	INVTYPE_SHIELD = 17,
	INVTYPE_2HWEAPON = 16,
	INVTYPE_WEAPONMAINHAND = 16,
	INVTYPE_WEAPONOFFHAND = 17,
	INVTYPE_HOLDABLE = 17,
	INVTYPE_RANGED = 18,
	INVTYPE_THROWN = 18,
	INVTYPE_RANGEDRIGHT = 18,
	INVTYPE_RELIC = 18,
	INVTYPE_TABARD = 19,
	INVTYPE_BAG = 20,
}

-- Stable total order, based on the actual item link rather than a cached ID pair.
local sortData = {}
function ClearSort() wipe(sortData) end
local function stableSlot(button)
    local best
    if button.IterateSlots then
        for slotId in button:IterateSlots() do
            if type(slotId)=='number' and (not best or slotId<best) then best=slotId end
        end
    end
    return best or 0
end
function PrepareSort(buttons)
    wipe(sortData)
    for _,button in ipairs(buttons) do
        local id=button:GetItemId()
        local link=button.GetItemLink and button:GetItemLink() or id
        local name,quality,level,class,subclass,equip
        if id then
            local n,_,q,l,_,c,sub,_,loc=GetItemInfo(link or id)
            name,quality,level,class,subclass,equip=n,q,l,c,sub,loc
        end
        local loc=EQUIP_LOCS[equip or '']
        sortData[button]={id=id,name=addon.SirusNormalize and addon.SirusNormalize(name) or (name or ''),known=name~=nil and type(quality)=='number' and quality>=0,quality=quality or -1,level=level or -1,
            class=class or '',subclass=subclass or '',equip=loc or 999,count=button:GetCount() or 0,
            slot=stableSlot(button),family=not id and (button:GetBagFamily() or 0) or 0,link=tostring(link or '')}
    end
end
local function cmp(a,b,descending)
    if a==b then return nil end
    if descending then return a>b end
    return a<b
end
function addon:GetSirusSortChoices()
    local ru=GetLocale()=='ruRU'
    return {
        default=ru and 'Стандартная' or 'Default',
        byName=ru and 'По названию' or 'Name',
        byQualityAndLevel=ru and 'По качеству и уровню' or 'Quality and level',
        byQuality=ru and 'По качеству' or 'Quality',
        byLevel=ru and 'По уровню предмета' or 'Item level',
        byCount=ru and 'По количеству' or 'Count',
        byType=ru and 'По типу предмета' or 'Item type',
        byValue=ru and 'По цене стопки (выбранный источник)' or 'Stack value (selected source)',
        byVendor=ru and 'Торговец: за стопку' or 'Vendor: stack',
        byVendorUnit=ru and 'Торговец: за штуку' or 'Vendor: unit',
        byAuction=ru and 'Аукцион: за стопку' or 'Auction: stack',
        byAuctionUnit=ru and 'Аукцион: за штуку' or 'Auction: unit'
    }
end
function addon:GetSirusSortSpec(section)
    local p=self.db.profile
    local key=section and section.container and section.container.name..':'..section.key
    local override=key and p.sirusSectionSort and p.sirusSectionSort[key]
    if override then return override.order or p.sortingOrder,override.ascending==true end
    return p.sortingOrder,p.sortAscending==true
end
function addon:GetSirusPriceSort(order)
    if order=='byValue' then return self:GetSirusValueSource(),false end
    if order=='byVendor' or order=='byVendorUnit' then return 'vendor',order=='byVendorUnit' end
    if order=='byAuction' or order=='byAuctionUnit' then return 'auction',order=='byAuctionUnit' end
end
function addon:HasSirusPriceSort()
    local p=self.db.profile
    if self:GetSirusPriceSort(p.sortingOrder) then return true end
    for _,spec in pairs(p.sirusSectionSort or {}) do if self:GetSirusPriceSort(spec.order) then return true end end
    return false
end
function addon:SetSortingOrder(order)
    self:SendMessage('AdiBags_OrderChanged')
end
function CompareButtons(a,b)
    local x,y=sortData[a],sortData[b]
    if not x.id or not y.id then
        if x.id~=y.id then return x.id~=nil end
        if x.family~=y.family then return x.family<y.family end
        return x.slot<y.slot
    end
    if x.known~=y.known then return x.known end
    local order,asc=sortOrder,sortAscending
    local r
    if order=='byName' then r=cmp(x.name,y.name,not asc)
    elseif order=='byCount' then r=cmp(x.count,y.count,not asc)
    elseif order=='byQuality' then r=cmp(x.quality,y.quality,not asc)
    elseif order=='byLevel' then r=cmp(x.level,y.level,not asc)
    elseif order=='byQualityAndLevel' then
        r=cmp(x.quality,y.quality,not asc)
        if r==nil then r=cmp(x.level,y.level,not asc) end
    elseif order=='byType' then
        r=cmp(x.class,y.class,not asc)
        if r==nil then r=cmp(x.subclass,y.subclass,not asc) end
        if r==nil then r=cmp(x.equip,y.equip,not asc) end
    elseif order=='default' or not order then
        r=cmp(x.equip,y.equip,false)
        if r==nil then r=cmp(x.class,y.class,false) end
        if r==nil then r=cmp(x.subclass,y.subclass,false) end
        if r==nil then r=cmp(x.quality,y.quality,true) end
        if r==nil then r=cmp(x.level,y.level,true) end
    end
    if r~=nil then return r end
    if x.name~=y.name then return x.name<y.name end
    if x.id~=y.id then return x.id<y.id end
    if x.link~=y.link then return x.link<y.link end
    if x.count~=y.count then return x.count>y.count end
    return x.slot<y.slot
end
