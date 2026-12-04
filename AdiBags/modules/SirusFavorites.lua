-- Sirus Edition: optional favorites filter. No hooks to item-use handlers.
local addonName, addon = ...
local L = addon.L
local mod = addon:RegisterFilter('SirusFavorites', 99, 'AceEvent-3.0')
local buttons = {}
mod.uiName = L['Favorites']
mod.uiDesc = L['Manage favorite item types. Drag an item onto F to toggle it, or click F to manage the list.']

function mod:OnInitialize()
    self.db = addon.db:RegisterNamespace(self.moduleName, {profile = {items = {}}})
    addon:SetCategoryOrder(L['Favorites'], 110)
end
function mod:Filter(slotData)
    if slotData.itemId and self.db.profile.items[slotData.itemId] then
        return L['Favorites'], L['Favorites']
    end
end
function mod:Changed()
    self:SendMessage('AdiBags_FiltersChanged', true)
    self:SendMessage('AdiBags_UpdateAllButtons')
    LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
end
function mod:Toggle(itemId)
    if not itemId or InCombatLockdown() then return end
    local items = self.db.profile.items
    items[itemId] = not items[itemId] or nil
    self:Changed()
end
function mod:OnEnable()
    addon.filterProto.OnEnable(self)
    addon:HookBagFrameCreation(self, 'OnBagFrameCreated')
    for button in pairs(buttons) do button:Show() end
end
function mod:OnDisable()
    for button in pairs(buttons) do button:Hide() end
    addon.filterProto.OnDisable(self)
end
local function HandleDrop()
    if InCombatLockdown() then return end
    local kind, itemId = GetCursorInfo()
    if kind == 'item' and type(itemId) == 'number' then
        ClearCursor()
        mod:Toggle(itemId)
    end
end
function mod:OnBagFrameCreated(bag)
    local container = bag:GetFrame()
    local button = CreateFrame('Button', nil, container, 'UIPanelButtonTemplate')
    button:SetSize(20, 20)
    button:SetText("")
    local glyph = button:CreateTexture(nil,"OVERLAY")
    glyph:SetSize(15,15); glyph:SetPoint("CENTER")
    glyph:SetTexture([[Interface\AddOns\AdiBags\assets\SirusStar]])
    button:SetScript('OnReceiveDrag', HandleDrop)
    button:SetScript('OnClick', function()
        if GetCursorInfo() == 'item' then HandleDrop()
        else addon:OpenOptions('filters', 'SirusFavorites') end
    end)
    container:AddHeaderWidget(button, 7)
    addon.SetupTooltip(button, {L['Favorites'], mod.uiDesc})
    buttons[button] = true
end
local function ItemID(value)
    return tonumber(value) or tonumber(value:match('item:(%d+)'))
end
function mod:GetOptions()
    return {
        add = {type = 'input', name = L['Add favorite (item ID or link)'], order = 10,
            get = function() return '' end,
            validate = function(_, value)
                local id = ItemID(value)
                return id and id > 0 and id == math.floor(id) or L['Enter an item ID or link.']
            end,
            set = function(_, value)
                local id = ItemID(value)
                if id and id > 0 and id == math.floor(id) and not InCombatLockdown() then
                    self.db.profile.items[id] = true
                    self:Changed()
                end
            end},
        remove = {type = 'select', name = L['Remove favorite'], order = 20,
            values = function()
                local values = {}
                for id in pairs(self.db.profile.items) do
                    values[id] = (GetItemInfo(id) or L['Item']) .. ' (' .. id .. ')'
                end
                return values
            end,
            get = function() return nil end,
            set = function(_, id)
                if not InCombatLockdown() then self.db.profile.items[id] = nil; self:Changed() end
            end},
    }
end
