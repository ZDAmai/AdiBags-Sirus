--[[
AdiBags - Adirelle's bag addon.
Copyright 2010-2011 Adirelle (adirelle@tagada-team.net)
All rights reserved.
--]]

local addonName, addon = ...
local L = addon.L
local ru = GetLocale() == "ruRU"
local function T(en, russian) return ru and russian or en end
local function version()
    return GetAddOnMetadata and GetAddOnMetadata(addonName, "Version") or ""
end
local function notify()
    LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
end
local function inCombat() return InCombatLockdown and InCombatLockdown() end
local function masterOff() return not addon.db.profile.enabled end

--<GLOBALS
local _G = _G
local HideUIPanel = _G.HideUIPanel
local InterfaceOptionsFrame = _G.InterfaceOptionsFrame
local setmetatable = _G.setmetatable
local strjoin = _G.strjoin
local type = _G.type
local unpack = _G.unpack
--GLOBALS>

local AceConfigDialog = LibStub('AceConfigDialog-3.0')
local LSM = LibStub('LibSharedMedia-3.0')

local options

--------------------------------------------------------------------------------
-- Option handler prototype
--------------------------------------------------------------------------------

local handlerProto = {}
local handlerMeta = { __index = handlerProto }

function handlerProto:ResolvePath(info)
	local db = self.dbHolder.db.profile
	local path = info.arg or info[#info]
	if type(path) == "string" then
		return db, path, path
	elseif type(path) == "table" then
		local n = #path
		for i = 1, n-1 do
			db = db[path[i]]
		end
		return db, path[n], strjoin('.', unpack(path))
	end
end

function handlerProto:Get(info, ...)
	local db, key = self:ResolvePath(info)
	if info.type == "multiselect" then
		local subKey = ...
		return db[key] and db[key][subKey]
	elseif info.type == 'color' then
		return unpack(db[key], 1, 4)
	else
		return db[key]
	end
end

function handlerProto:Set(info, value, ...)
	local db, key, path = self:ResolvePath(info)
	if info.type == 'multiselect' then
		local subKey, value = value, ...
		db[key][subKey] = value
		path = strjoin('.', path, subKey)
	elseif info.type == 'color' then
		if db[key] then
			local color = db[key]
			color[1], color[2], color[3], color[4] = value, ...
		else
			db[key] = { value, ... }
		end
	else
		db[key] = value
	end
	self.dbHolder:Debug('ConfigSet', path, value, ...)
	if self.isFilter then
		self.dbHolder:SendMessage('AdiBags_ConfigChanged', 'filter')
	else
		self.dbHolder:SendMessage('AdiBags_ConfigChanged', path)
	end
	if type(self.PostSet) == "function" then
		self:PostSet(path, value, ...)
	end	
end

function handlerProto:IsDisabled(info)
	return masterOff() or (self.dbHolder ~= addon and not self.dbHolder:IsEnabled())
end

local handlers = {}
function addon:GetOptionHandler(dbHolder, isFilter, postSet)
	if not handlers[dbHolder] then
		handlers[dbHolder] = setmetatable({dbHolder = dbHolder, isFilter = isFilter, PostSet = postSet}, handlerMeta)
		if not dbHolder.SendMessage then dbHolder.SendMessage = LibStub('AceEvent-3.0').SendMessage end
	end
	return handlers[dbHolder]
end

--------------------------------------------------------------------------------
-- Filter & plugin options
--------------------------------------------------------------------------------

local filterOptions, moduleOptions = {}, {}
local moduleRoutes = {}
local pageByModule = {
    ItemLevel = "items",
    SirusOrganizer = "filters",
    SearchHighlight = "controls",
    SirusConvenience = "controls",
    SectionVisibilityDropdown = "controls",
    BankSwitcher = "controls",
    TidyBags = "controls",
    CurrencyFrame = "info",
    MoneyFrame = "info",
    TooltipInfo = "info",
    DataSource = "info",
    SirusAuctionScan = "info",
    SirusJournal = "info",
    SirusVendor = "trade",
    SirusAuctionQueue = "trade",
    SirusTransfer = "transfer",
}
local prettyNames = {
    ItemLevel = T("Item level on icons", "Уровень предметов на иконках"),
    NewItem = T("New items and glow", "Новые предметы и подсветка"),
    Equipment = T("Equipment categories", "Разделы экипировки"),
    ItemCategory = T("Automatic categories", "Автоматические категории"),
    FilterOverride = T("Manual item categories", "Ручные категории"),
    SirusFavorites = T("Favorites", "Избранное"),
    Junk = T("Junk category", "Раздел «Мусор»"),
    SirusRules = T("Custom category rules", "Свои правила категорий"),
    SirusOrganizer = T("Category organizer", "Редактор категорий"),
    SearchHighlight = T("Search and quick filters", "Поиск и быстрые фильтры"),
    SirusConvenience = T("Section shortcuts", "Клики по разделам и свободные ячейки"),
    SectionVisibilityDropdown = T("Show hidden sections", "Меню скрытых разделов"),
    BankSwitcher = T("Bank transfer shortcut", "Перенос разделов в банк"),
    TidyBags = T("Physical bag tidying", "Упорядочивание содержимого сумок"),
    CurrencyFrame = T("Currencies", "Валюты"),
    MoneyFrame = T("Gold balance", "Количество золота"),
    TooltipInfo = T("Extra tooltip information", "Дополнительные подсказки"),
    DataSource = T("External display / LDB", "Счётчик для других аддонов (LDB)"),
    SirusAuctionScan = T("Auction price database", "База цен аукциона"),
    SirusJournal = T("Session journal", "Журнал игровой сессии"),
    SirusVendor = T("Vendor sale settings", "Продажа торговцу и защита"),
    SirusAuctionQueue = T("Auction marks and sale form", "Метки на аукцион и форма продажи"),
    SirusTransfer = T("Import / export", "Импорт и экспорт"),
}
local moduleNumber = 0

-- Respect every option's existing guard, including font and metatable-based options.
local function addModuleGuard(args, guard)
    for _, opt in pairs(args) do
        if type(opt) == "table" then
            local old = opt.disabled
            if opt.type ~= "description" and opt.type ~= "header" then
                opt.disabled = function(info)
                    if guard() then return true end
                    if type(old) == "function" then return old(info) end
                    if type(old) == "string" then
                        return info.handler and info.handler[old] and info.handler[old](info.handler, info)
                    end
                    return old
                end
            end
            if opt.args then addModuleGuard(opt.args, guard) end
        end
    end
end
local function OnModuleCreated(self, module)
    if module.isBag and not module.isFilter and not module.GetOptions then return end
    local name = module.isFilter and (module.filterName or module.moduleName) or module.moduleName
    if not name or name == "SirusLayout" then return end -- layout controls live on relevant pages
    local page = module.isFilter and "filters" or pageByModule[name] or "modules"
    local target = options.args[page] and options.args[page].args or moduleOptions
    if target[name] then return end
    local title = prettyNames[name] or module.uiName or L[name] or name
    local args, handler
    if module.GetOptions then args, handler = module:GetOptions()
    elseif module.GetFilterOptions then args, handler = module:GetFilterOptions() end
    args = args or {}
    local function moduleOff()
        return masterOff() or not module:IsEnabled()
    end
    addModuleGuard(args, moduleOff)
    local flag = module.isFilter and "filters" or "modules"
    args._about = {
        type = "description", order = -30, width = "full",
        name = module.uiDesc or T("Enable or disable this feature.", "Включите или выключите эту функцию."),
        disabled = false,
    }
    if module.cannotDisable then
        args._required = {type="description",order=-20,width="full",disabled=false,
            name=T("Required internal component; individual features can be configured below.", "Служебный модуль. Отдельные функции настраиваются ниже.")}
    else
        args._enabled = {type="toggle",order=-20,width="full",name=T("Enable "..title, "Включить: "..title),
            get=function() return addon.db.profile[flag][name] end,
            set=function(_, value)
                if inCombat() or masterOff() then return end
                addon.db.profile[flag][name] = value
                if addon:IsEnabled() then
                    if value then module:Enable() else module:Disable() end
                end
                addon:SendMessage("AdiBags_UpdateAllButtons")
                notify()
            end,
            disabled=function() return masterOff() or inCombat() end}
    end
    if module.isFilter then
        args._priority = {type="range",order=-10,width="full",
            name=T("Category priority (advanced)", "Приоритет категории (расширенная настройка)"),
            desc=T("Higher priority is evaluated first. The first matching filter wins. Explicit sale/auction marks are handled separately.", "Большее число проверяется раньше. Побеждает первый подходящий фильтр. Явные метки продажи и аукциона обрабатываются отдельно."),
            min=0,max=100,step=1,bigStep=1,
            get=function() return module:GetPriority() end,
            set=function(_, v) if not inCombat() then module:SetPriority(v); notify() end end,
            disabled=function() return moduleOff() or inCombat() end}
    end
    moduleNumber = moduleNumber + 1
    target[name] = {type="group", order=100+moduleNumber, name=title, desc=module.uiDesc, handler=handler,
        disabled=false, args=args}
    moduleRoutes[name] = page
end

local function UpdateFilterOrder()
    for index, filter in addon:IterateFilters() do
        if filterOptions[filter.filterName] then
            filterOptions[filter.filterName].order = 100 + index
        end
    end
end

--------------------------------------------------------------------------------
-- Core options
--------------------------------------------------------------------------------

local lockOption = {
	name = function()
		return addon.anchor:IsShown() and L["Lock anchor"] or L["Unlock anchor"]
	end,
	desc = L["Click to toggle the bag anchor."],
	type = 'execute',
	order = 110,
	func = function()
		addon:ToggleAnchor()
	end,
	disabled = function(info) return (info.handler and info.handler:IsDisabled(info)) or addon.db.profile.positionMode ~= 'anchored' end,
}

local function section(name, order, args)
    return {type="group", inline=true, name=name, order=order, args=args}
end
local function page(name, order, args)
    return {type="group", name=name, order=order, args=args or {}}
end
local function textLine(name, order)
    return {type="description", width="full", name=name, order=order, disabled=false}
end
local function go(name, order, path, child)
    return {type="execute", width="full", name=name, order=order, disabled=false,
        func=function()
            if child then AceConfigDialog:SelectGroup(addonName, path, child)
            else AceConfigDialog:SelectGroup(addonName, path) end
        end}
end
local function label(opt, name, desc)
    opt.name = name
    if desc then opt.desc = desc end
    opt.width = "full"
    return opt
end
local function setDisabled(opt, test)
    local old = opt.disabled
    opt.disabled = function(info)
        if test() then return true end
        if type(old) == "function" then return old(info) end
        if type(old) == "string" then return info.handler and info.handler[old] and info.handler[old](info.handler, info) end
        return old
    end
end

-- Keep saved-variable paths unchanged while making categories task-oriented.
local function OrganizeCoreOptions(o)
    local root = o.args
    local b, skin, items = root.bags.args, root.skin.args, root.items.args
    local lc = addon:GetModule("SirusLayout", true)
    local lo = lc and lc:GetOptions() or {}
    local function layout() return addon.db.profile.sirusLayout end
    local function off() return masterOff() or not layout().enabled or inCombat() end
    local function paused() return masterOff() or inCombat() end
    -- All layout settings use an explicit accessor, independent of their UI path.
    for k,opt in pairs(lo) do
        if k ~= "protection" and k ~= "auctionStatus" then setDisabled(opt, paused) end
    end
    for _,k in ipairs({"reference","compact","fold","reorder","usage","value","auctionTooltip","compare","theme"}) do
        if lo[k] then setDisabled(lo[k],off) end
    end
    if lo.freeSlots then setDisabled(lo.freeSlots,function() return off() or not layout().usage end) end
    if lo.shortMoney then setDisabled(lo.shortMoney,function() return off() or not layout().value end) end
    if lo.tooltipDetails then setDisabled(lo.tooltipDetails,function() return off() or not layout().auctionTooltip end) end
    -- Price source also controls sorting by value, even with the footer hidden.
    if lo.priceSource then
        lo.priceSource.desc=T("Used for the bag value and the sorting mode 'Stack value'. Explicit auction mode shows unknown estimates until prices exist.", "Определяет оценку сумок и сортировку «По цене стопки». Если выбран аукцион, но цен нет, показывается неизвестная цена, а не цена торговца.")
        lo.priceSource.width="full"
    end
    local master = root.enabled
    master.name=T("Use AdiBags instead of standard bags", "Использовать AdiBags вместо стандартных сумок")
    master.desc=T("Turn off to restore the default inventory. Your settings are saved.", "Отключение возвращает стандартные сумки. Настройки сохраняются.")
    master.width="full";master.disabled=inCombat
    root.enabled=nil
    root.home=page(T("Overview", "Главная"), 1, {
        intro=textLine(T("Choose what you want to configure. Changes apply immediately unless specified; your profile is saved.", "Выбери, что хочешь настроить. Изменения применяются сразу, профиль сохраняется. Для некоторых действий нужно выйти из боя."),1),
        enabled=master,
        status=textLine(function() return T("Version: ", "Версия: ")..version().."  |  "..(addon:IsEnabled() and T("Active","Включён") or T("Inactive","Выключен")) end, 101),
        nav1=go(T("Size and position", "Размер и расположение окон"),110,"bags"),
        nav2=go(T("Appearance and themes", "Внешний вид и темы"),120,"skin"),
        nav3=go(T("Item borders, levels and sorting", "Предметы: рамки, уровни, сортировка"),130,"items"),
        nav4=go(T("Categories, favorites and rules", "Категории, избранное и правила"),140,"filters"),
        nav5=go(T("Search, clicks and shortcuts", "Поиск, клики и управление"),150,"controls"),
        nav6=go(T("Prices, currency and tooltips", "Цены, валюты и подсказки"),160,"info"),
        nav7=go(T("Vendor and auction marks", "Продажа торговцу и метки аукциона"),170,"trade"),
        nav8=go(T("Profiles and backup", "Профили и перенос настроек"),180,"profiles"),
        help=textLine(T("Tip: /ab opens settings. The gear button in the inventory opens the same window.", "Подсказка: /ab или шестерёнка в рюкзаке открывают это меню."),190),
    })
    root.home.disabled=false
    root.home.args.enabled.order=10
    root.bags.name=T("Size and position","Размер и расположение")
    root.bags.order=10
    root.bags.args={
        about=textLine(T("Choose which windows AdiBags replaces and how they fit on screen.", "Выбери, какие окна заменяет аддон, их размер и положение."),1),
        windows=section(T("Windows", "Окна"),10,{bags=label(b.bags,T("Replace standard windows","Заменять стандартные окна"),T("Uncheck a window to use the original client version.","Сними галочку, чтобы вернуть стандартное окно игры."))}),
        size=section(T("Size on screen","Размер на экране"),20,{scale=label(b.scale,T("Overall scale","Масштаб"),T("Changes all UI elements of the bag proportionally.","Масштаб всего окна рюкзака и банка.")),
            rowWidth=b.rowWidth,maxHeight=label(b.maxHeight,T("Maximum height (% of screen)","Максимальная высота (% экрана)"),T("When items do not fit, the layout adds columns.","Если содержимое не помещается, добавляются колонки."))}),
        position=section(T("Position and moving","Положение и перемещение"),30,{positionMode=label(b.positionMode,T("Moving mode","Режим перемещения"),T("Anchored: windows follow the shared anchor. Manual: move each window separately.","С привязкой: окна располагаются у общей точки. Вручную: двигай каждое окно отдельно.")),
            toggleAnchor=b.toggleAnchor,reset=b.reset,
            clickMode=label(b.clickMode,T("Mouse clicks in manual mode","Клики в ручном режиме"),T("Choose whether left click moves the window or opens its menu.","Выбери: ЛКМ двигает окно или открывает его меню.")),
            showAnchorHighlight=label(b.showAnchorHighlight,T("Highlight the move handle","Подсвечивать область перемещения")),
            showAnchorTooltip=label(b.showAnchorTooltip,T("Explain controls on hover","Подсказка при наведении на заголовок"))}),
        layout=section(T("Placement of sections","Размещение разделов"),40,{
            laxOrdering=label(b.laxOrdering,T("Packing preference (classic layout)","Приоритет раскладки (классический вид)"),T("Used in the classic fallback layout; a custom section order takes priority.","Для классической раскладки. Ручной порядок разделов имеет приоритет.")),
            compact=lo.compact,
        }),
    }
    setDisabled(b.showAnchorHighlight,function() return masterOff() or addon.db.profile.positionMode~="manual" end)
    b.clickMode.values={[0]=T("Left: menu, Shift+left: move","ЛКМ: меню, Shift+ЛКМ: двигать"),[1]=T("Left: move, Shift+left: menu","ЛКМ: двигать, Shift+ЛКМ: меню")}
    b.reset.confirm=true
    b.reset.confirmText=T("Reset bag positions and scale? Other settings will not change.","Сбросить положение окон и масштаб? Остальные настройки сохранятся.")

    root.skin.name=T("Appearance","Внешний вид")
    root.skin.order=20
    root.skin.args={
        presets=section(T("Style and theme","Стиль и тема"),1,{
            enabled=lo.enabled and label(lo.enabled,T("Enable Sirus visual and information features","Включить дополнения Sirus"),T("Controls the Sirus layout, folding, footer, price tooltips and gear overlays. Core bag features remain available.","Управляет оформлением Sirus, сворачиванием, нижней строкой, ценами в подсказках и сравнением экипировки. Основные возможности сумок сохраняются.")),
            reference=lo.reference and label(lo.reference,T("Grouped inventory layout","Группировать разделы как в WoW"),T("Show bag strip and grouped category headers.","Показывает панель сумок и общие заголовки категорий.")),
            theme=lo.theme and label(lo.theme,T("Color and texture preset","Тема оформления"),T("Sirus and minimal presets override background/border controls. Custom uses your selections below.","Темы Sirus и минимализм задают свой фон и рамку. «Своя тема» использует параметры ниже.")),
        }),
        help=textLine(T("For custom background colors select Custom. Font settings apply to all themes.", "Для настройки цвета фона выбери «Своя тема». Шрифты работают во всех темах."),5),
        background=skin.background,bagFont=skin.bagFont,sectionFont=skin.sectionFont,
    }
    skin.background.order=10;skin.bagFont.order=20;skin.sectionFont.order=30
    local function theme() return layout().enabled and layout().theme or "custom" end
    for _,k in ipairs({"texture","insets","border","borderWidth"}) do
        setDisabled(skin.background.args[k],function() return masterOff() or theme()=="sirus" or theme()=="minimal" end)
    end
    for _,k in ipairs({"backpackColor","bankColor"}) do
        setDisabled(skin.background.args[k],function() return masterOff() or theme()~="custom" end)
    end
    for _,font in ipairs({skin.bagFont,skin.sectionFont}) do
        setDisabled(font,masterOff)
        if font.args.size then font.args.size.min=math.max(6,font.args.size.min) end
    end
    root.items.name=T("Items and highlights","Предметы и подсветка")
    root.items.order=30
    local quality = items.quality.args
    quality.qualityHighlight.name=T("Color rim by item rarity","Цветная рамка качества")
    quality.qualityHighlight.width="full"
    quality.qualityOpacity.name=T("Rim opacity","Непрозрачность рамки")
    quality.qualityShimmer.width="full"
    quality.dimJunk.disabled=masterOff
    quality.dimJunk.desc=T("Darkens gray items independently of rarity rims.","Затемняет серые предметы независимо от цветной рамки.")
    quality.dimJunk.width="full"
    items.quality.name=T("Rarity rim and glint","Рамка качества и перелив")
    items.quality.order=20
    items.virtualStacks.order=40
    items.sortAscending.desc=T("Ascending applies to the selected sort mode; Default has its own fixed order.","Работает для выбранного способа сортировки. У стандартной сортировки свой фиксированный порядок.")
    setDisabled(items.sortAscending,function() return masterOff() or addon.db.profile.sortingOrder=="default" end)
    root.items.args={
        sort=section(T("Sorting inside categories","Сортировка внутри разделов"),10,{sortingOrder=label(items.sortingOrder,T("Sort method","Способ сортировки")),sortAscending=items.sortAscending,
            sortHelp=textLine(T("Shift-right-click a section to override its sorting. The selected sort below is used by sections without an override.","Shift + ПКМ по заголовку — своя сортировка конкретного раздела. Общая настройка действует там, где отдельный порядок не задан."),105),
            resetSort={type="execute",order=110,width="full",name=T("Reset all section sorting overrides","Вернуть всем разделам общую сортировку"),confirm=true,
                disabled=function() return paused() or not next(addon.db.profile.sirusSectionSort) end,
                func=function() wipe(addon.db.profile.sirusSectionSort);addon:SendMessage("AdiBags_OrderChanged");notify() end}}),
        quality=items.quality,
        indicators=section(T("Indicators on icons","Значки на предметах"),30,{
            questIndicator=label(items.questIndicator,T("Quest item marker","Метка квестовых предметов")),
            showBagType=label(items.showBagType,T("Special bag type label","Обозначение специальных сумок")),
            compare=lo.compare and label(lo.compare,T("Compare item level with equipped item","Сравнивать уровень с надетой вещью"),T("Displays a difference on the icon, not a build recommendation. Shift tooltip gives details.","Показывает разницу уровня, а не рекомендацию по экипировке. Подробности при Shift.")),
            newItems=go(T("Configure new item tracking","Настроить подсветку новых предметов"),260,"filters","NewItem"),
        }),
        virtualStacks=items.virtualStacks,
    }
    root.filters.name=T("Categories and favorites","Категории и избранное")
    root.filters.order=40
    filterOptions._desc=textLine(T("Select a category or rule on the left. A higher filter priority is evaluated first. Items may belong to one section only.", "Выбери раздел слева. Чем выше приоритет фильтра, тем раньше он проверяется. Предмет попадает только в один раздел."),1)
    filterOptions.layout=section(T("Section behavior","Управление разделами"),10,{
        fold=lo.fold,reorder=lo.reorder,resetFold=lo.resetFold,resetOrder=lo.resetOrder
    })
    root.controls=page(T("Search and controls","Поиск и управление"),50,{
        about=textLine(T("Search by names and properties. Left-click folds sections, right-click hides them, Shift-right-click sorts, Alt-drag reorders. Ctrl-right-click moves a section at an open bank only if Bank transfer is enabled.", "Поиск по названию и характеристикам. ЛКМ — свернуть, ПКМ — скрыть, Shift + ПКМ — сортировка, Alt + перетаскивание — порядок. Ctrl + ПКМ — перенос раздела при открытом банке, если включена эта функция."),1),
    })
    root.info=page(T("Prices and information","Цены и информация"),60,{
        footer=section(T("Bottom status line","Нижняя строка рюкзака"),10,{usage=lo.usage,freeSlots=lo.freeSlots,value=lo.value,priceSource=lo.priceSource,shortMoney=lo.shortMoney}),
        tooltip=section(T("Prices in tooltips","Цены в подсказках"),20,{auctionTooltip=lo.auctionTooltip,tooltipDetails=lo.tooltipDetails,auctionStatus=lo.auctionStatus}),
    })
    root.trade=page(T("Vendor and auction","Продажа и аукцион"),70,{
        about=textLine(T("Marks are not a sale. Always check the list before confirming. The auction post button belongs to the game client.", "Метка — ещё не продажа. Проверяй список предметов перед подтверждением. Выставление лота — штатной кнопкой клиента."),1),
        protection=section(T("Protected items (all copies of an item ID)","Защита предметов (все экземпляры ID)"),10,{protection=lo.protection,protect=lo.protect,unprotect=lo.unprotect}),
    })
    root.profiles.name=T("Profiles","Профили")
    root.profiles.order=80
    root.profiles.args._transfer=go(T("Open import / export","Открыть импорт и экспорт"),-10,"transfer")
    root.transfer=page(T("Import and export","Перенос настроек"),90,{})
    root.modules.name=T("Other extensions","Прочие модули")
    root.modules.order=100
    root.modules.hidden=function() return not next(moduleOptions) end
    -- Map old paths used by bag buttons and existing macros.
    moduleRoutes.SirusLayout="info"
    -- Mandatory controls are not silently skipped in combat.
    for _,group in ipairs({root.bags,root.skin,root.items}) do
        addModuleGuard(group.args,paused)
        group.disabled=paused
    end
end

function addon:GetOptions()
	if options then return options end
	filterOptions._desc = {
		name = L['Filters are used to dispatch items in bag sections. One item can only appear in one section. If the same item is selected by several filters, the one with the highest priority wins.'],
		type = 'description',
		order = 1,
	}
	local profiles = LibStub('AceDBOptions-3.0'):GetOptionsTable(self.db)
	profiles.order = 600
	profiles.disabled = false
	local bagList = {}
	for name, module in self:IterateModules() do
		if module.isBag then
			bagList[module.bagName] = L[module.bagName]
		end
	end

	options = {
		--[===[@debug@
		name = addonName..' DEV',
		--@end-debug@]===]
		--@non-debug@
		name = function() return addonName..' — Sirus Edition '..version() end,
		--@end-non-debug@
		type = 'group',
		handler = addon:GetOptionHandler(addon),
		get = 'Get',
		set = 'Set',
		disabled = 'IsDisabled',
		args = {
			enabled = {
				name = L['Enabled'],
				desc = L['Uncheck this to disable AdiBags.'],
				type = 'toggle',
				order = 100,
				disabled = false,
			},
			bags = {
				name = L['Bags'],
				type = 'group',
				order = 100,
				args = {
					bags = {
						name = L['Bags'],
						desc = L['Bags'],
						type = 'multiselect',
						order = 90,
						values = bagList,
					},
					positionMode = {
						name = L['Position mode'],
						desc = L['Select how the bag are positionned.'],
						type = 'select',
						order = 100,
						values = {
							anchored = L['Anchored'],
							manual = L['Manual'],
						}
					},
					toggleAnchor = lockOption,
					reset = {
						name = L['Reset position'],
						desc = L['Click there to reset the bag positions and sizes.'],
						type = 'execute',
						order = 120,
						func = function() addon:ResetBagPositions() end,
					},
					scale = {
						name = L['Scale'],
						desc = L['Use this to adjust the bag scale.'],
						type = 'range',
						order = 130,
						isPercent = true,
						min = 0.1,
						max = 3.0,
						step = 0.1,
						set = function(info, newScale)
							self.db.profile.scale = newScale
							self:LayoutBags()
							self:SendMessage('AdiBags_LayoutChanged')
						end,
					},
					rowWidth = {
						name = L['Maximum row width'],
						desc = L['Adjust the maximum number of items per row.'],
						type = 'group',
						inline = true,
						order = 146,
						args = {
							Backpack = {
								name = L['Backpack'],
								type = 'range',
								min = 4,
								max = 16,
								step = 1,
								arg = { "rowWidth", "Backpack" },
							},
							Bank = {
								name = L['Bank'],
								type = 'range',
								min = 4,
								max = 16,
								step = 1,
								arg = { "rowWidth", "Bank" },
							},
						},
					},
					maxHeight = {
						name = L['Maximum bag height'],
						desc = L['Adjust the maximum height of the bags, relative to screen size.'],
						type = 'range',
						order = 145,
						isPercent = true,
						min = 0.30,
						max = 0.90,
						step = 0.01,
					},
					clickMode = {
						name = L["Manual mode click behavior"],
						desc = L["Choose how mouse clicks work in manual mode:\n\nNormal: Left-click opens menu, Shift+Left-click moves bag\nSwapped: Left-click moves bag, Shift+Left-click opens menu"],
						type = 'select',
						-- width = "half",
						order = 145,
						values = {
							[0] = L["Normal"],
							[1] = L["Swapped"],
						},
							disabled = function(info) return (info.handler and info.handler:IsDisabled(info)) or addon.db.profile.positionMode == 'anchored' end,
					},
					showAnchorHighlight = {
						name = L["Show anchor highlight"],
						desc = L["Show green/orange highlight when hovering over bag anchors in manual mode"],
						type = 'toggle',
						order = 145.1,
						disabled = function(info) return (info.handler and info.handler:IsDisabled(info)) end,
					},
					showAnchorTooltip = {
						name = L["Show anchor tooltip"],
						desc = L["Show tooltip when hovering over bag anchors in both modes"],
						type = 'toggle',
						order = 145.2,
						disabled = function(info) return (info.handler and info.handler:IsDisabled(info)) end,
					},					
					laxOrdering = {
						name = L['Layout priority'],
						type = 'select',
						width = 'double',
						order = 149,
						values = {
							[0] = L['Strictly keep ordering'],
							[1] = L['Group sections of same category'],
							[2] = L['Fill lines at most'],
						}
					},
				},
			},
			skin = {
				name = L['Skin'],
				type = 'group',
				order = 150,
				args = {
					bagFont = addon:CreateFontOptions(addon.bagFont, L["Bag title"], 10),
					sectionFont = addon:CreateFontOptions(addon.sectionFont, L["Section header"], 15),
					background = {
						name = L['Bag background'],
						type = 'group',
						inline = true,
						order = 20,
						args = {
							texture = {
								name = L['Texture'],
								type = 'select',
								dialogControl = 'AdiBags_LSM30_Background',
								values = AceGUIWidgetLSMlists.background,
								order = 10,
								arg = { "skin", "background" },
							},
							insets = {
								name = L['Insets'],
								type = 'range',
								order = 20,
								arg = { "skin", "insets" },
								min = -16,
								max = 16,
								step = 1,
							},
							border = {
								name = L['Border'],
								type = 'select',
								dialogControl = 'AdiBags_LSM30_Border',
								values = AceGUIWidgetLSMlists.border,
								order = 30,
								arg = { "skin", "border" },
							},
							borderWidth = {
								name = L['Border width'],
								type = 'range',
								order = 40,
								arg = { "skin", "borderWidth" },
								min = 1,
								max = 64,
								step = 1,
							},
							backpackColor = {
								name = L['Backpack color'],
								type = 'color',
								order = 50,
								hasAlpha = true,
								arg = { "skin", "BackpackColor" },
							},
							bankColor = {
								name = L['Bank color'],
								type = 'color',
								order = 60,
								hasAlpha = true,
								arg = { "skin", "BankColor" },
							},
						},
					}
				},
			},
			items = {
				name = L['Items'],
				type = 'group',
				order = 200,
				args = {
					sortingOrder = {
						name = L['Sorting order'],
						desc = L['Select how items should be sorted within each section.'],
						width = 'double',
						type = 'select',
						order = 100,
                        values = function() return addon:GetSirusSortChoices() end
					},
                    sortAscending = {type="toggle", order=101, name=GetLocale()=="ruRU" and "По возрастанию" or "Ascending"},
					quality = {
						name = L['Quality highlight'],
						type = 'group',
						inline = true,
						order = 100,
						args = {
							qualityHighlight = {
								name = L['Enabled'],
								desc = L['Check this to display a colored border around items, based on item quality.'],
								type = 'toggle',
								order = 210,
							},
							qualityOpacity = {
								name = L['Opacity'],
								desc = L['Use this to adjust the quality-based border opacity. 100% means fully opaque.'],
								type = 'range',
								order = 220,
								isPercent = true,
								min = 0.05,
								max = 1.0,
								step = 0.05,
								disabled = function(info)
									return info.handler:IsDisabled(info) or not addon.db.profile.qualityHighlight
								end,
							},
							qualityShimmer = {
								name = GetLocale()=="ruRU" and "Мягкий перелив" or "Soft shimmer",
								desc = GetLocale()=="ruRU" and "Короткий блик по рамке редких и более ценных предметов. Обычные и зелёные предметы не светятся." or "A brief glint along rare and better item rims. Common and uncommon items stay still.",
								type = 'toggle',
								order = 223,
								disabled = function(info)
									return info.handler:IsDisabled(info) or not addon.db.profile.qualityHighlight
								end,
							},
							dimJunk = {
								name = L['Dim junk'],
								desc = L['Check this to have poor quality items dimmed.'],
								type = 'toggle',
								order = 225,
								disabled = function(info)
									return info.handler:IsDisabled(info) or not addon.db.profile.qualityHighlight
								end,
							},
						},
					},
					questIndicator = {
						name = L['Quest indicator'],
						desc = L['Check this to display an indicator on quest items.'],
						type = 'toggle',
						order = 230,
					},
					showBagType = {
						name = L['Bag type'],
						desc = L['Check this to display a bag type tag in the top left corner of items.'],
						type = 'toggle',
						order = 240,
					},
					virtualStacks = {
						name = L['Virtual stacks'],
						type = 'group',
						inline = true,
						order = 300,
						args = {
							_desc = {
								name = L['Virtual stacks display in one place items that actually spread over several bag slots.'],
								type = 'description',
								order = 1,
							},
							freeSpace = {
								name = L['Merge free space'],
								desc = L['Show only one free slot for each kind of bags.'],
								order = 10,
								type = 'toggle',
								arg = {'virtualStacks', 'freeSpace'},
							},
							others = {
								name = L['Merge unstackable items'],
								desc = L['Show only one slot of items that cannot be stacked.'],
								order = 15,
								width = 'double',
								type = 'toggle',
								arg = {'virtualStacks', 'others'},
							},
							stackable = {
								name = L['Merge stackable items'],
								desc = L['Show only one slot of items that can be stacked.'],
								order = 20,
								width = 'double',
								type = 'toggle',
								arg = {'virtualStacks', 'stackable'},
							},
							incomplete = {
								name = L['... including incomplete stacks'],
								desc= L['Merge incomplete stacks with complete ones.'],
								order = 30,
								width = 'double',
								type = 'toggle',
								arg = {'virtualStacks', 'incomplete'},
								disabled = function(info)
									return info.handler:IsDisabled(info) or not addon.db.profile.virtualStacks.stackable
								end
							},
							notWhenTrading = {
								name = L['When trading:'],
								desc = L["Change stacking at merchants', auction house, bank, mailboxes or when trading."],
								order = 40,
								width = 'double',
								type = 'select',
								arg = {'virtualStacks', 'notWhenTrading'},
								values = {
									L['Keep all stacks together.'],
									L['Separate unstackable items.'],
									L['Separate incomplete stacks.'],
									L['Show every distinct item stacks.'],
								},
								disabled = function(info)
									return info.handler:IsDisabled(info) or not (addon.db.profile.virtualStacks.stackable or addon.db.profile.virtualStacks.others)
								end
							},
						}
					},
				},
			},
			filters = {
				name = L['Filters'],
				desc = L['Toggle and configure item filters.'],
				type = 'group',
				order = 400,
				args = filterOptions,
			},
			modules = {
				name = L['Plugins'],
				desc = L['Toggle and configure plugins.'],
				type = 'group',
				order = 500,
				args = moduleOptions,
			},
			profiles = profiles,
		},
		plugins = {}
	}
	options.args.skin.args.bagFont.args.size.step = 1
	options.args.skin.args.sectionFont.args.size.step = 1
	OrganizeCoreOptions(options)
	addon.OnModuleCreated = OnModuleCreated
	for name, module in addon:IterateModules() do
		addon:OnModuleCreated(module)
	end
	UpdateFilterOrder()

	LibStub('AceEvent-3.0').RegisterMessage(addonName.."Options", 'AdiBags_FiltersChanged', UpdateFilterOrder)

	return options
end

--------------------------------------------------------------------------------
-- Setup
--------------------------------------------------------------------------------

function addon:InitializeOptions()
	local AceConfig = LibStub('AceConfig-3.0')

	AceConfig:RegisterOptionsTable(addonName.."BlizzOptions", {
		name = addonName,
		type = 'group',
		args = {
			configure = {
				name = L['Configure'],
				type = 'execute',
				order = 100,
				func = function()
					-- Close all UIPanels
					-- Doing InterfaceOptionsFrame.lastFrame = nil here taints the thing, causing weird issues
					local currentFrame = InterfaceOptionsFrame
					while currentFrame do
						local lastFrame = currentFrame.lastFrame
						HideUIPanel(currentFrame)
						currentFrame = lastFrame
					end
					-- Open the option pane on next update, hopefully after AceConfigDialog tried to close all its windows
					LibStub('AceTimer-3.0').ScheduleTimer(addonName, function() addon:OpenOptions('home') end, 0)
				end,
			},
			lock = lockOption,
		},
	})
	AceConfigDialog:AddToBlizOptions(addonName.."BlizzOptions", addonName)

	AceConfig:RegisterOptionsTable(addonName, function() return self:GetOptions() end)

	LibStub('AceConsole-3.0'):RegisterChatCommand("ab", function(cmd)
		addon:OpenOptions(strsplit(' ', cmd or ""))
	end, true)
	LibStub('AceConsole-3.0'):RegisterChatCommand("adibags", function(cmd)
		addon:OpenOptions(strsplit(' ', cmd or ""))
	end, true)
end

-- Open Options Function with ability to open certain tab. Usage: addon:OpenOptions("module name") or ("module name", "submodule name")
function addon:OpenOptions(...)
    local o = self:GetOptions()
    local path = {...}
    if path[1] == "modules" and path[2] and moduleRoutes[path[2]] then
        if path[2] == "SirusLayout" then path = {"info"}
        else path[1] = moduleRoutes[path[2]] end
    end
    if path[1] == "" then path = {} end
    local target = o
    for _, key in ipairs(path) do
        target = target.args and target.args[key]
        if not target then path = {"home"}; break end
    end
    local width = UIParent and UIParent:GetWidth() or 1024
    local height = UIParent and UIParent:GetHeight() or 768
    AceConfigDialog:SetDefaultSize(addonName, math.min(760, width*.92), math.min(610, height*.92))
    if #path == 0 then
        if AceConfigDialog:Close(addonName) then return end
        path = {"home"}
    end
    AceConfigDialog:Open(addonName)
    AceConfigDialog:SelectGroup(addonName, unpack(path))
end

-- Close Options Function
function addon:CloseOptions()
	AceConfigDialog:Close(addonName)
end