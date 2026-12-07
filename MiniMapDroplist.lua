-- MiniMap Droplist: other addons' minimap buttons as a list.
-- Header "Minimap Icons": left-click toggles the list, right-click opens options.

local ADDON, ns = ...
ns.ADDON = ADDON
ns.LDB_NAME = "MiniMapDroplist"

local LIST_W = 260
local HEADER_H = 28
local HEADER_PAD_X = 16
local ROW_H = 28
local ICON_SIZE = 18
local MAX_ROWS = 8
local LIST_PAD = 4
local ROW_POOL = 48
-- Bartender SimpleSticky rangeY is 15. Top-of-screen only; owned OnUpdate, not that lib.
local SNAP_TOP = 15
local DROP_IDLE = 10
local DROP_FADE = 1

local probe = CreateFrame("Frame")
local RealSetParent = probe.SetParent
local RealSetPoint = probe.SetPoint
local RealClearAllPoints = probe.ClearAllPoints
local RealSetAlpha = probe.SetAlpha
local RealSetStrata = probe.SetFrameStrata
local RealSetLevel = probe.SetFrameLevel
local function Noop() end

local db
local header, drop, scroll, child, holder, pin
local rows = {}
local collected = {}
local hooked = {}
local entries = {}
local dropOpen = false
local dropIdleAt
local dropFadeAt
local dropCursorX, dropCursorY
local NoteDropActivity, DropIdleUpdate, HideDrop
local ourButton
local parkedClick

local SKIP_EXACT = {
	MiniMapTracking = true,
	MiniMapTrackingButton = true,
	MiniMapTrackingFrame = true,
	MiniMapMailFrame = true,
	MiniMapMailIcon = true,
	GameTimeFrame = true,
	TimeManagerClockButton = true,
	MinimapZoomIn = true,
	MinimapZoomOut = true,
	MiniMapWorldMapButton = true,
	MinimapZoneTextButton = true,
	MiniMapInstanceDifficulty = true,
	GuildInstanceDifficulty = true,
	MiniMapBattlefieldFrame = true,
	MiniMapLFGFrame = true,
	QueueStatusMinimapButton = true,
	GarrisonLandingPageMinimapButton = true,
	ExpansionLandingPageMinimapButton = true,
	AddonCompartmentFrame = true,
	MinimapBackdrop = true,
	MinimapCompassTexture = true,
	MiniMapRecordingButton = true,
	HelpOpenTicketButton = true,
	HelpOpenWebTicketButton = true,
}
local SKIP_PREFIX = {
	"MiniMap",
	"Minimap",
	"GameTime",
	"TimeManager",
	"QueueStatus",
	"GarrisonLandingPage",
	"ExpansionLandingPage",
	"LFGMinimap",
	"BattlefieldMinimap",
	"AddonCompartment",
	"HelpOpenWeb",
	"FeedbackUIButton",
	"MiniMapDroplist",
	"SexyMap",
	"MinimapButtonButton",
	"MBB",
}
local SKIP_FIND = {
	"Pin",
	"Questie",
	"HandyNotes",
	"GatherMate",
	"TomTom",
	"^TTMinimapButton",
	"Arrow",
	"Ping",
	"Blip",
	"Node",
	"Icon%d+$",
}

-- ui/combat_break.txt gate. Secret InCombatLockdown → fail closed.
local function CombatLocked()
	if not InCombatLockdown then
		return false
	end
	local ok, v = pcall(InCombatLockdown)
	if not ok or (issecretvalue and issecretvalue(v)) then
		return true
	end
	return v == true
end

local function FrameProtected(f)
	if not f or not f.IsProtected then
		return false
	end
	local ok, v = pcall(function()
		return f:IsProtected()
	end)
	if not ok or (issecretvalue and issecretvalue(v)) then
		return true
	end
	return v == true
end

local function Plain(v)
	if v == nil then
		return nil
	end
	if issecretvalue and issecretvalue(v) then
		return nil
	end
	return v
end

local function PlainStr(v)
	v = Plain(v)
	if type(v) ~= "string" or v == "" then
		return nil
	end
	return v
end

local function SafeSize(f)
	if not f or not f.GetWidth then
		return 0, 0
	end
	local ok, w, h = pcall(function()
		return f:GetWidth(), f:GetHeight()
	end)
	if not ok then
		return 0, 0
	end
	w, h = Plain(w), Plain(h)
	if type(w) ~= "number" or type(h) ~= "number" then
		return 0, 0
	end
	return w, h
end

local function EnsureDB()
	if type(MiniMapDroplistDB) ~= "table" then
		MiniMapDroplistDB = {}
	end
	db = MiniMapDroplistDB
	if db.hideOnMinimap == nil then
		db.hideOnMinimap = true
	end
	if db.showHeader == nil then
		db.showHeader = true
	end
	if type(db.minimapIcon) ~= "table" then
		db.minimapIcon = { hide = false, minimapPos = 220 }
	end
	if db.fadeHeader == nil then
		db.fadeHeader = true
	end
	if db.lockHeader == nil then
		db.lockHeader = false
	end
	if type(db.headerScale) ~= "number" then
		db.headerScale = 1
	elseif db.headerScale < 0.25 then
		db.headerScale = 0.25
	elseif db.headerScale > 1 then
		db.headerScale = 1
	end
	if db.listAlign ~= "bottomleft" and db.listAlign ~= "topright" and db.listAlign ~= "topleft" then
		db.listAlign = "bottomright"
	end
	ns.db = db
	return db
end

local function IsOurs(f)
	if not f then
		return true
	end
	if collected[f] then
		return false
	end
	if f == header or f == drop or f == scroll or f == child or f == holder or f == pin then
		return true
	end
	if ourButton and f == ourButton then
		return true
	end
	-- Collected buttons belong in the list even if parked on a list row (parent is drop).
	local p = f.GetParent and f:GetParent()
	while p do
		if p == holder then
			return false
		end
		if p == header or p == drop then
			return true
		end
		p = p.GetParent and p:GetParent()
	end
	return false
end

local function NameLooksStock(name)
	if SKIP_EXACT[name] then
		return true
	end
	if name == "LibDBIcon10_MiniMapDroplist" then
		return true
	end
	if name == "OneForAllMinimapCollector" or name == "OneForAllMinimapCollectorBar" then
		return true
	end
	if name == "MinimapButtonButtonButton" then
		return true
	end
	if name:find("^MinimapButton_") and name:find("LibDBIcon", 1, true) then
		return false
	end
	if name:find("^LibDBIcon10_") then
		return false
	end
	for i = 1, #SKIP_PREFIX do
		local p = SKIP_PREFIX[i]
		if name:sub(1, #p) == p then
			return true
		end
	end
	for i = 1, #SKIP_FIND do
		if name:find(SKIP_FIND[i]) then
			return true
		end
	end
	return false
end

local function AddonInstalled(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	if C_AddOns and C_AddOns.GetAddOnInfo then
		local ok, addonName = pcall(C_AddOns.GetAddOnInfo, name)
		if ok and type(addonName) == "string" and addonName ~= "" then
			return true
		end
	end
	if GetAddOnInfo then
		local ok, addonName = pcall(GetAddOnInfo, name)
		if ok and type(addonName) == "string" and addonName ~= "" then
			return true
		end
	end
	return false
end

local function AddonLoaded(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	if C_AddOns and C_AddOns.IsAddOnLoaded then
		local ok, v = pcall(C_AddOns.IsAddOnLoaded, name)
		if ok then
			return v and true or false
		end
	end
	if IsAddOnLoaded then
		local ok, v = pcall(IsAddOnLoaded, name)
		if ok then
			return v and true or false
		end
	end
	return false
end

-- OneForAll QoL mmCollect. Writes their SV so the next login is already off.
local function DisableOneForAllCollector()
	if not AddonInstalled("OneForAll") then
		return
	end
	if not AddonLoaded("OneForAll") then
		return
	end
	local qol = _G.FLT and _G.FLT.QoL
	local on = false
	if qol and type(qol.Get) == "function" then
		on = qol.Get("mmCollect") and true or false
	else
		local d = type(_G.OneForAllDB) == "table" and OneForAllDB.qol
		on = type(d) == "table" and d.mmCollect and true or false
	end
	if not on then
		return
	end
	if qol and type(qol.Set) == "function" then
		qol.Set("mmCollect", false)
	elseif type(_G.OneForAllDB) == "table" then
		OneForAllDB.qol = OneForAllDB.qol or {}
		OneForAllDB.qol.mmCollect = false
		if _G.FLT and type(FLT.MinimapCollectorRefresh) == "function" then
			pcall(FLT.MinimapCollectorRefresh)
		end
	end
end

local function OtherCollectorActive()
	local ofa = _G.OneForAllMinimapCollector
	if ofa and ofa.IsShown and ofa:IsShown() then
		return true
	end
	local ofaDB = _G.OneForAllDB
	if type(ofaDB) == "table" and type(ofaDB.qol) == "table" and ofaDB.qol.mmCollect then
		return true
	end
	if _G.MinimapButtonButtonButton then
		return true
	end
	return false
end

local function OtherCollectorOwns(f)
	local p = f
	for _ = 1, 10 do
		p = p.GetParent and p:GetParent()
		if not p then
			return false
		end
		local n = p.GetName and PlainStr(p:GetName())
		if n == "OneForAllMinimapCollectorBar" or n == "OneForAllMinimapCollector" then
			return true
		end
		if n and (n:find("MinimapButtonButton", 1, true) or n:find("^MBB")) then
			return true
		end
	end
	return false
end

-- Do not steal frames if OneForAll / MinimapButtonButton already noops SetPoint and re-parents.
local function ShouldSteal(f)
	if not db or not db.hideOnMinimap then
		return false
	end
	if OtherCollectorActive() or OtherCollectorOwns(f) then
		return false
	end
	return true
end

local function IsCandidate(f)
	if not f or collected[f] or IsOurs(f) then
		return false
	end
	if f.IsForbidden and f:IsForbidden() then
		return false
	end
	local name = f.GetName and PlainStr(f:GetName())
	if not name then
		return false
	end
	if NameLooksStock(name) then
		return false
	end
	local clickable = (f.IsObjectType and f:IsObjectType("Button"))
		or (f.HasScript and f:HasScript("OnClick") and f:GetScript("OnClick"))
		or (f.HasScript and f:HasScript("OnMouseUp") and f:GetScript("OnMouseUp"))
	if not clickable then
		return false
	end
	local w, h = SafeSize(f)
	if w < 16 or w > 64 or h < 16 or h > 64 then
		return false
	end
	return true
end

-- info.md is a Google dump, not a Cursor rule. C_AddOns Title + folder guess only.
local function CleanTitle(str)
	str = PlainStr(str)
	if not str then
		return nil
	end
	str = str:gsub("|c%x%x%x%x%x%x%x%x", "")
	str = str:gsub("|r", "")
	str = str:gsub("|T.-|t", "")
	str = str:match("^%s*(.-)%s*$")
	if not str or str == "" then
		return nil
	end
	return str
end

local function PrettyFromName(name)
	name = name:gsub("^LibDBIcon10_", "")
	name = name:gsub("^MinimapButton_D4Lib_LibDBIcon_", "")
	name = name:gsub("^MinimapButton_", "")
	name = name:gsub("Frame$", "")
	name = name:gsub("Button$", "")
	name = name:gsub("MinimapIcon$", "")
	name = name:gsub("Minimap$", "")
	name = name:gsub("_", " ")
	name = name:gsub("(%l)(%u)", "%1 %2")
	return name
end

local function FolderGuess(btn)
	local raw = btn and btn.GetName and PlainStr(btn:GetName())
	if not raw then
		return nil
	end
	raw = raw:gsub("^LibDBIcon10_", "")
	raw = raw:gsub("^MinimapButton_D4Lib_LibDBIcon_", "")
	raw = raw:gsub("^MinimapButton_", "")
	raw = raw:gsub("Frame$", "")
	raw = raw:gsub("Button$", "")
	raw = raw:gsub("MinimapIcon$", "")
	raw = raw:gsub("Minimap$", "")
	if raw == "" then
		return nil
	end
	return raw
end

local titleByFolder
local nameByBtn
local nameTip

local function WipeNameCache()
	titleByFolder = nil
	nameByBtn = {}
end

local function TitleMap()
	if titleByFolder then
		return titleByFolder
	end
	titleByFolder = {}
	if not C_AddOns or not C_AddOns.GetNumAddOns or not C_AddOns.GetAddOnInfo then
		return titleByFolder
	end
	local ok, n = pcall(C_AddOns.GetNumAddOns)
	if not ok or type(n) ~= "number" then
		return titleByFolder
	end
	for i = 1, n do
		local iok, folder, tocTitle = pcall(C_AddOns.GetAddOnInfo, i)
		folder = iok and PlainStr(folder)
		if folder then
			titleByFolder[folder:lower()] = CleanTitle(tocTitle) or folder
		end
	end
	return titleByFolder
end

local function TitleForGuess(guess)
	guess = PlainStr(guess)
	if not guess then
		return nil
	end
	if C_AddOns and C_AddOns.GetAddOnMetadata then
		local ok, title = pcall(C_AddOns.GetAddOnMetadata, guess, "Title")
		title = ok and CleanTitle(title)
		if title then
			return title
		end
	end
	local map = TitleMap()
	local lower = guess:lower()
	local direct = map[lower]
	if direct then
		return direct
	end
	for folder, title in pairs(map) do
		-- Same as info.md: guess starts with the addon folder name.
		if lower:find(folder, 1, true) == 1 then
			return title
		end
	end
end

local function DataObject(btn)
	if type(btn) == "table" and type(btn.dataObject) == "table" then
		return btn.dataObject
	end
	local name = btn.GetName and PlainStr(btn:GetName())
	if not name then
		return nil
	end
	local key = name:match("^LibDBIcon10_(.+)$")
	if not key then
		return nil
	end
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	if ldb and ldb.GetDataObjectByName then
		return ldb:GetDataObjectByName(key)
	end
end

local function TooltipTitle(btn)
	local obj = DataObject(btn)
	if not obj or type(obj.OnTooltipShow) ~= "function" then
		return nil
	end
	if not nameTip then
		nameTip = CreateFrame("GameTooltip", "MiniMapDroplistNameTip", UIParent, "GameTooltipTemplate")
	end
	nameTip:Hide()
	nameTip:SetOwner(UIParent, "ANCHOR_NONE")
	nameTip:ClearLines()
	local ok = pcall(obj.OnTooltipShow, nameTip)
	local fs = _G.MiniMapDroplistNameTipTextLeft1
	local text
	if ok and fs and fs.GetText then
		text = CleanTitle(fs:GetText())
	end
	nameTip:Hide()
	return text
end

local function IsBugSack(btn)
	local name = btn and btn.GetName and PlainStr(btn:GetName())
	return name == "LibDBIcon10_BugSack"
end

local function BugSackCount(obj)
	if not obj then
		return "0"
	end
	local t = obj.text
	if t == nil or (issecretvalue and issecretvalue(t)) then
		return "0"
	end
	if type(t) == "number" then
		return tostring(t)
	end
	if type(t) == "string" and t ~= "" then
		return t
	end
	return "0"
end

local function DisplayName(btn)
	if not btn then
		return "Addon"
	end
	if nameByBtn and nameByBtn[btn] then
		return nameByBtn[btn]
	end
	local obj = DataObject(btn)
	local shown
	if IsBugSack(btn) then
		shown = "BugSack (" .. BugSackCount(obj) .. ")"
	else
		local raw = btn.GetName and PlainStr(btn:GetName())
		if raw == "OneForAllMinimapButton" or raw == "LibDBIcon10_OneForAll" then
			shown = "OneForAll"
		else
			-- Do not use LDB .label / .text (GRM overwrites those with "Online").
			shown = TitleForGuess(FolderGuess(btn))
			if not shown then
				shown = TooltipTitle(btn)
			end
			if not shown and raw then
				shown = PrettyFromName(raw)
			end
			shown = shown or "Addon"
		end
	end
	nameByBtn = nameByBtn or {}
	nameByBtn[btn] = shown
	return shown
end

local function IsMinimapChromeTex(path)
	path = Plain(path)
	if path == nil then
		return true
	end
	if path == 136430 or path == 136467 then
		return true
	end
	if type(path) ~= "string" then
		return false
	end
	local low = path:lower()
	return low:find("minimap-trackingborder", 1, true) ~= nil
		or low:find("ui-minimap-background", 1, true) ~= nil
		or low:find("minimap\\minimap", 1, true) ~= nil
		or low:find("tempportraitalphamask", 1, true) ~= nil
end

local function TexturePath(tex)
	if not tex or not tex.GetTexture then
		return nil
	end
	local path = Plain(tex:GetTexture())
	if path == nil or IsMinimapChromeTex(path) then
		return nil
	end
	return path
end

-- Artwork only. Do not copy widget GetTexCoord (8-value coords + LibDBIcon circle inset
-- squash into a thin bar). Do not use MiniMap-TrackingBorder.
local function IconForRow(btn)
	if type(btn) ~= "table" then
		return nil
	end
	local obj = DataObject(btn)
	if obj then
		local path = Plain(obj.icon)
		if path and not IsMinimapChromeTex(path) then
			return path
		end
	end
	local path = TexturePath(btn.icon) or TexturePath(btn.Icon) or TexturePath(btn.texture) or TexturePath(btn.Texture)
	if path then
		return path
	end
	local name = btn.GetName and PlainStr(btn:GetName())
	if name then
		path = TexturePath(_G[name .. "Icon"]) or TexturePath(_G[name .. "IconTexture"])
		if path then
			return path
		end
	end
	if btn.GetRegions then
		local regs = { btn:GetRegions() }
		for i = 1, #regs do
			local r = regs[i]
			if r and r.GetObjectType and r:GetObjectType() == "Texture" then
				local draw = r.GetDrawLayer and r:GetDrawLayer()
				if draw == "ARTWORK" then
					path = TexturePath(r)
					if path then
						return path
					end
				end
			end
		end
	end
end

-- Rare Stalker Forever paints a tinted mask + "RS" (not a file that changes by mode).
local function ApplyRareStalkerIcon(row, btn)
	row.icon:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	row.icon:SetTexCoord(0, 1, 0, 1)
	row.icon:SetVertexColor(0.05, 0.10, 0.35)
	row.badge:SetTextColor(0.85, 0.92, 1)
	local rs = "RS"
	if btn.GetRegions then
		local regs = { btn:GetRegions() }
		for i = 1, #regs do
			local r = regs[i]
			if r and r.GetObjectType and r:GetObjectType() == "Texture" and r.GetTexture then
				local path = r:GetTexture()
				if type(path) == "string" and path:lower():find("tempportraitalphamask", 1, true) and r.GetVertexColor then
					local cr, cg, cb = r:GetVertexColor()
					if type(cr) == "number" then
						row.icon:SetVertexColor(cr, cg, cb)
					end
				end
			elseif r and r.GetObjectType and r:GetObjectType() == "FontString" and r.GetText then
				local t = PlainStr(r:GetText())
				if t then
					rs = t
				end
				if r.GetTextColor then
					local tr, tg, tb = r:GetTextColor()
					if type(tr) == "number" then
						row.badge:SetTextColor(tr, tg, tb)
					end
				end
			end
		end
	end
	row.badge:SetText(rs)
	row.badge:Show()
end

local function ApplyRowIcon(row, btn)
	row.badge:Hide()
	row.icon:SetVertexColor(1, 1, 1, 1)
	row.icon:SetTexCoord(0, 1, 0, 1)
	local name = btn.GetName and PlainStr(btn:GetName())
	if name == "RareStalkerForeverMinimapButton" then
		ApplyRareStalkerIcon(row, btn)
		return
	end
	local path = IconForRow(btn)
	if path then
		row.icon:SetTexture(path)
		local src = btn.icon or btn.Icon
		if src and src.GetVertexColor then
			local cr, cg, cb = src:GetVertexColor()
			if type(cr) == "number" then
				row.icon:SetVertexColor(cr, cg, cb)
			end
		end
	else
		row.icon:SetTexture(237381)
	end
end

local function PinCollected(f)
	if parkedClick == f then
		return
	end
	if not collected[f] or not holder then
		return
	end
	RealSetParent(f, holder)
	RealClearAllPoints(f)
	RealSetPoint(f, "CENTER", holder, "CENTER", 0, 0)
	RealSetAlpha(f, 0)
end

-- FojjiGames Kit.Menu SetPoints to this button and HookScript OnHide → CloseMenu.
-- Park on the visible list row for Click so the menu sits on the list, not the hidden holder.
local function ParkForMenuClick(btn, row)
	local raw = btn and btn.GetName and PlainStr(btn:GetName())
	if raw ~= "FojjiGamesMinimapButton" then
		return
	end
	if not btn or not row or not collected[btn] then
		return
	end
	if parkedClick and parkedClick ~= btn then
		local prev = parkedClick
		parkedClick = nil
		PinCollected(prev)
	end
	parkedClick = btn
	RealSetParent(btn, row)
	RealClearAllPoints(btn)
	RealSetPoint(btn, "CENTER", row, "CENTER", 0, 0)
	RealSetAlpha(btn, 0)
end

local function UnparkClick()
	local f = parkedClick
	parkedClick = nil
	if not f then
		return
	end
	-- Kit.Menu closes when the minimap button hides.
	if f.Hide and f.Show then
		pcall(f.Hide, f)
		pcall(f.Show, f)
	end
	PinCollected(f)
end

local function HookKeepCollected(f)
	if hooked[f] then
		return
	end
	hooked[f] = true
	if f.HookScript then
		f:HookScript("OnShow", function()
			if collected[f] and db and db.hideOnMinimap then
				PinCollected(f)
			end
		end)
	end
	if hooksecurefunc then
		pcall(hooksecurefunc, f, "Show", function(self)
			if collected[self] and db and db.hideOnMinimap then
				PinCollected(self)
			end
		end)
		pcall(hooksecurefunc, f, "SetParent", function(self)
			if collected[self] and db and db.hideOnMinimap then
				PinCollected(self)
			end
		end)
	end
end

local function Collect(f)
	if collected[f] or CombatLocked() or FrameProtected(f) then
		return
	end
	local s = {
		parent = f:GetParent(),
		scale = f:GetScale(),
		strata = f:GetFrameStrata(),
		level = f:GetFrameLevel(),
		alpha = f.GetAlpha and f:GetAlpha() or 1,
		points = {},
	}
	if f.IsFrameStrataFixed and f.SetFixedFrameStrata then
		s.fixedStrata = f:IsFrameStrataFixed()
		f:SetFixedFrameStrata(false)
	end
	if f.IsFrameLevelFixed and f.SetFixedFrameLevel then
		s.fixedLevel = f:IsFrameLevelFixed()
		f:SetFixedFrameLevel(false)
	end
	local n = f.GetNumPoints and f:GetNumPoints() or 0
	for i = 1, n do
		local ok, p = pcall(function()
			return { f:GetPoint(i) }
		end)
		if ok then
			s.points[i] = p
		end
	end
	collected[f] = s
	f.SetPoint, f.ClearAllPoints = Noop, Noop
	f.SetParent, f.SetFrameStrata, f.SetFrameLevel, f.SetAlpha = Noop, Noop, Noop, Noop
	if f.SetShown then
		f.SetShown = function(self)
			if collected[self] then
				PinCollected(self)
			end
		end
	end
	PinCollected(f)
	HookKeepCollected(f)
end

local function Release(f)
	local s = collected[f]
	if not s or CombatLocked() or FrameProtected(f) then
		return
	end
	collected[f] = nil
	f.SetPoint, f.ClearAllPoints = nil, nil
	f.SetParent, f.SetFrameStrata, f.SetFrameLevel, f.SetAlpha, f.SetShown = nil, nil, nil, nil, nil
	f:SetParent(s.parent or Minimap)
	f:SetScale(s.scale or 1)
	f:SetAlpha(s.alpha or 1)
	if s.strata then
		f:SetFrameStrata(s.strata)
	end
	if s.level then
		f:SetFrameLevel(s.level)
	end
	if s.fixedStrata then
		f:SetFixedFrameStrata(true)
	end
	if s.fixedLevel then
		f:SetFixedFrameLevel(true)
	end
	f:ClearAllPoints()
	if s.points then
		for i = 1, #s.points do
			pcall(f.SetPoint, f, unpack(s.points[i]))
		end
	end
end

local function ReleaseAll()
	local list = {}
	for f in pairs(collected) do
		list[#list + 1] = f
	end
	for i = 1, #list do
		Release(list[i])
	end
end

local function ScanParents()
	local out = { Minimap, MinimapBackdrop, MinimapCluster }
	if MiniMapTracking then
		out[#out + 1] = MiniMapTracking
	end
	return out
end

local function Scan()
	EnsureDB()
	if not holder or CombatLocked() then
		return
	end
	-- OneForAll mmCollect and MinimapButtonButton parent + noop SetPoint.
	-- Stealing those buttons fights their layout (they SetPoint via the real method).
	if OtherCollectorActive() then
		if next(collected) then
			ReleaseAll()
		end
		return
	end
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if icon and icon.GetButtonList then
		local names = icon:GetButtonList()
		for i = 1, #names do
			local name = names[i]
			if name ~= ns.LDB_NAME then
				local btn = icon:GetMinimapButton(name)
				if btn and IsCandidate(btn) and ShouldSteal(btn) then
					Collect(btn)
				end
			end
		end
	end
	for _, parent in ipairs(ScanParents()) do
		if type(parent) == "table" and parent.GetChildren then
			local kids = { parent:GetChildren() }
			for i = 1, #kids do
				local f = kids[i]
				if IsCandidate(f) and ShouldSteal(f) then
					Collect(f)
				end
			end
		end
	end
	-- OneForAll uses a custom OneForAllMinimapButton (not LibDBIcon unless Leatrix Plus)
	-- and PositionMinimapButton re-anchors it. Grab it by name.
	local named = { _G.OneForAllMinimapButton, _G.LibDBIcon10_OneForAll }
	for i = 1, #named do
		local f = named[i]
		if f then
			if collected[f] then
				PinCollected(f)
			elseif IsCandidate(f) and ShouldSteal(f) then
				Collect(f)
			end
		end
	end
end

-- Addons (OneForAll PositionMinimapButton, LibDBIcon updatePosition) call the
-- real SetPoint/SetParent from another frame. Pull them back off the minimap.
local function ReclaimEscaped()
	if CombatLocked() or not db or not db.hideOnMinimap or OtherCollectorActive() then
		return
	end
	for f in pairs(collected) do
		PinCollected(f)
	end
	Scan()
end

local function BuildEntries()
	WipeNameCache()
	wipe(entries)
	local seen = {}
	local function add(f)
		if not f or seen[f] or IsOurs(f) then
			return
		end
		seen[f] = true
		entries[#entries + 1] = f
	end
	for f in pairs(collected) do
		add(f)
	end
	local ofaBar = _G.OneForAllMinimapCollectorBar
	if type(ofaBar) == "table" and ofaBar.GetChildren then
		local kids = { ofaBar:GetChildren() }
		for i = 1, #kids do
			if IsCandidate(kids[i]) or (kids[i] and not IsOurs(kids[i])) then
				local name = kids[i].GetName and PlainStr(kids[i]:GetName())
				if name and not NameLooksStock(name) then
					add(kids[i])
				end
			end
		end
	end
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if icon and icon.GetButtonList then
		local names = icon:GetButtonList()
		for i = 1, #names do
			local name = names[i]
			if name ~= ns.LDB_NAME then
				add(icon:GetMinimapButton(name))
			end
		end
	end
	table.sort(entries, function(a, b)
		local sackA, sackB = IsBugSack(a), IsBugSack(b)
		if sackA ~= sackB then
			return sackA
		end
		return DisplayName(a) < DisplayName(b)
	end)
end

local function HideTooltip()
	if GameTooltip then
		GameTooltip:Hide()
	end
	local ldbTip = _G.LibDBIconTooltip
	if ldbTip and ldbTip.Hide then
		ldbTip:Hide()
	end
end

local function ShowButtonTooltip(row, btn)
	if not btn then
		return
	end
	local obj = DataObject(btn)
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	if obj and obj.OnTooltipShow then
		obj.OnTooltipShow(GameTooltip)
		GameTooltip:Show()
		return
	end
	if obj and obj.OnEnter then
		obj.OnEnter(row)
		return
	end
	if btn.HasScript and btn:HasScript("OnEnter") then
		local fn = btn:GetScript("OnEnter")
		if fn then
			pcall(fn, btn)
			if GameTooltip:IsShown() then
				GameTooltip:ClearAllPoints()
				GameTooltip:SetPoint("RIGHT", row, "LEFT", -4, 0)
			end
		end
	end
end

local function LeaveButton(btn)
	if btn and btn.HasScript and btn:HasScript("OnLeave") then
		local fn = btn:GetScript("OnLeave")
		if fn then
			pcall(fn, btn)
		end
	end
	local obj = DataObject(btn)
	if obj and obj.OnLeave then
		pcall(obj.OnLeave, btn)
	end
	HideTooltip()
end

local function FireClick(btn, mouseButton, row)
	if not btn then
		return
	end
	if row then
		ParkForMenuClick(btn, row)
	end
	-- Protected minimap chrome: Lua Click/Show is blocked. LDB OnClick is plain Lua.
	if CombatLocked() and FrameProtected(btn) then
		local obj = DataObject(btn)
		if obj and obj.OnClick then
			pcall(obj.OnClick, btn, mouseButton)
		end
		return
	end
	if btn.Click then
		pcall(function()
			btn:Click(mouseButton)
		end)
		return
	end
	if btn.HasScript and btn:HasScript("OnMouseDown") then
		local down = btn:GetScript("OnMouseDown")
		if down then
			pcall(down, btn, mouseButton)
		end
	end
	if btn.HasScript and btn:HasScript("OnClick") then
		local click = btn:GetScript("OnClick")
		if click then
			pcall(click, btn, mouseButton, true)
		end
	end
	if btn.HasScript and btn:HasScript("OnMouseUp") then
		local up = btn:GetScript("OnMouseUp")
		if up then
			pcall(up, btn, mouseButton)
		end
	end
	local obj = DataObject(btn)
	if obj and obj.OnClick then
		pcall(obj.OnClick, btn, mouseButton)
	end
end

local function EnsureRow(i)
	if rows[i] then
		return rows[i]
	end
	if CombatLocked() then
		return nil
	end
	local row = CreateFrame("Button", "MiniMapDroplistRow" .. i, child)
	row:SetHeight(ROW_H)
	row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
	row:SetPoint("RIGHT", 0, 0)
	row:RegisterForClicks("AnyUp")
	local hi = row:CreateTexture(nil, "BACKGROUND")
	hi:SetAllPoints()
	hi:SetColorTexture(1, 1, 1, 0.12)
	hi:Hide()
	row.hi = hi
	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ICON_SIZE, ICON_SIZE)
	icon:SetPoint("LEFT", 8, 0)
	row.icon = icon
	local badge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	badge:SetPoint("CENTER", icon, "CENTER", 0, 0)
	badge:Hide()
	row.badge = badge
	local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
	fs:SetPoint("RIGHT", -8, 0)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	row.label = fs
	row:SetScript("OnEnter", function(self)
		NoteDropActivity()
		self.hi:Show()
		ShowButtonTooltip(self, self.btn)
	end)
	row:SetScript("OnLeave", function(self)
		self.hi:Hide()
		LeaveButton(self.btn)
	end)
	row:SetScript("OnClick", function(self, mouseButton)
		NoteDropActivity()
		FireClick(self.btn, mouseButton, self)
	end)
	rows[i] = row
	return row
end

local function LayoutRows()
	if not child then
		return
	end
	BuildEntries()
	local n = #entries
	for i = 1, math.max(n, #rows) do
		local row = EnsureRow(i)
		if not row then
			-- lockdown: only the out-of-combat pool is used
		else
		local btn = entries[i]
		if btn then
			row.btn = btn
			row.label:SetText(DisplayName(btn))
			ApplyRowIcon(row, btn)
			row:Show()
		else
			row.btn = nil
			row:Hide()
		end
		end
	end
	local h = math.max(ROW_H, n * ROW_H)
	child:SetHeight(h)
	local vis = math.min(MAX_ROWS, math.max(1, n))
	drop:SetHeight(LIST_PAD * 2 + vis * ROW_H)
	if scroll.ScrollBar then
		scroll.ScrollBar:SetShown(n > MAX_ROWS)
	end
end

local function UpdateHeaderFade()
	if not header then
		return
	end
	EnsureDB()
	if dropOpen or not db.fadeHeader then
		header:SetAlpha(1)
		return
	end
	if header.IsMouseOver and header:IsMouseOver() then
		header:SetAlpha(1)
	else
		header:SetAlpha(0.2)
	end
end

NoteDropActivity = function()
	dropIdleAt = GetTime()
	dropFadeAt = nil
	dropCursorX, dropCursorY = nil, nil
	if drop then
		drop:SetAlpha(1)
	end
end

local function MouseOverHeaderOrDrop()
	local overHeader = header and header.IsMouseOver and header:IsMouseOver()
	local overDrop = drop and drop.IsMouseOver and drop:IsMouseOver()
	return overHeader or overDrop
end

local function CursorMoved()
	local ok, x, y = pcall(GetCursorPosition)
	if not ok then
		return false
	end
	x, y = Plain(x), Plain(y)
	if type(x) ~= "number" or type(y) ~= "number" then
		return false
	end
	if dropCursorX == nil then
		dropCursorX, dropCursorY = x, y
		return false
	end
	if x ~= dropCursorX or y ~= dropCursorY then
		dropCursorX, dropCursorY = x, y
		return true
	end
	return false
end

DropIdleUpdate = function()
	if not dropOpen or not drop then
		return
	end
	local now = GetTime()
	now = Plain(now)
	if type(now) ~= "number" then
		return
	end
	local moved = CursorMoved()
	if dropFadeAt then
		if moved and MouseOverHeaderOrDrop() then
			NoteDropActivity()
			return
		end
		local t = (now - dropFadeAt) / DROP_FADE
		if t >= 1 then
			HideDrop()
			return
		end
		if t < 0 then
			t = 0
		end
		drop:SetAlpha(1 - t)
		return
	end
	if moved and drop.IsMouseOver and drop:IsMouseOver() then
		dropIdleAt = now
	end
	if not dropIdleAt then
		dropIdleAt = now
	end
	if now - dropIdleAt >= DROP_IDLE then
		dropFadeAt = now
	end
end

HideDrop = function()
	dropOpen = false
	dropFadeAt = nil
	dropIdleAt = nil
	UnparkClick()
	if drop then
		drop:SetScript("OnUpdate", nil)
		drop:SetAlpha(1)
		drop:Hide()
	end
	HideTooltip()
	UpdateHeaderFade()
end

local function PlaceDrop()
	if not header or not drop then
		return
	end
	EnsureDB()
	drop:ClearAllPoints()
	drop:SetWidth(LIST_W)
	local align = db.listAlign or "bottomright"
	if align == "bottomleft" then
		drop:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
	elseif align == "topright" then
		drop:SetPoint("BOTTOMRIGHT", header, "TOPRIGHT", 0, 2)
	elseif align == "topleft" then
		drop:SetPoint("BOTTOMLEFT", header, "TOPLEFT", 0, 2)
	else
		drop:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -2)
	end
end

local function ShowDrop()
	EnsureDB()
	if not CombatLocked() then
		Scan()
	end
	LayoutRows()
	PlaceDrop()
	dropOpen = true
	-- Class 1 BackdropTemplate: real Show in combat (ui/frame_combat_check.txt).
	drop:SetFrameStrata("FULLSCREEN_DIALOG")
	if header then
		header:SetAlpha(1)
	end
	NoteDropActivity()
	drop:SetScript("OnUpdate", DropIdleUpdate)
	drop:Show()
end

local function ToggleDrop()
	if dropOpen then
		HideDrop()
	else
		ShowDrop()
	end
end

local function PinCenter()
	if not pin then
		return
	end
	local ok, cx, cy = pcall(function()
		return pin:GetCenter()
	end)
	if not ok then
		return
	end
	cx, cy = Plain(cx), Plain(cy)
	if type(cx) ~= "number" or type(cy) ~= "number" then
		return
	end
	return cx, cy
end

local function UIParentCursor()
	local ok, x, y = pcall(GetCursorPosition)
	if not ok then
		return
	end
	x, y = Plain(x), Plain(y)
	local s = Plain(UIParent:GetEffectiveScale())
	if type(x) ~= "number" or type(y) ~= "number" or type(s) ~= "number" or s == 0 then
		return
	end
	return x / s, y / s
end

local function ApplyTopSnap()
	if not pin then
		return
	end
	local cx, cy = PinCenter()
	local ok, uiTop, uiCx = pcall(function()
		return UIParent:GetTop(), select(1, UIParent:GetCenter())
	end)
	if not cx or not ok then
		return
	end
	uiTop, uiCx = Plain(uiTop), Plain(uiCx)
	if type(uiTop) ~= "number" then
		return
	end
	if math.abs(cy - uiTop) > SNAP_TOP then
		return
	end
	pin:ClearAllPoints()
	pin:SetPoint("CENTER", UIParent, "TOP", cx - (uiCx or 0), 0)
end

local function SaveHeaderPos()
	EnsureDB()
	if not pin or CombatLocked() then
		return
	end
	local cx, cy = PinCenter()
	if not cx then
		return
	end
	db.headerPos = { "CENTER", "BOTTOMLEFT", cx, cy }
end

local function PlacePin()
	EnsureDB()
	if not pin then
		return
	end
	pin:ClearAllPoints()
	local pos = db.headerPos
	-- Pin only. Never SetPoint the header to UIParent or Minimap (scale origin + frame_combat_check).
	if type(pos) == "table" and (pos[1] == "CENTER" or pos[1] == "TOP") and pos[2] == "BOTTOMLEFT" then
		pin:SetPoint("CENTER", UIParent, "BOTTOMLEFT", pos[3] or 0, pos[4] or 0)
	elseif type(pos) == "table" and pos[1] then
		pin:SetPoint("CENTER", UIParent, pos[2] or "TOP", pos[3] or 0, pos[4] or 0)
	else
		pin:SetPoint("CENTER", UIParent, "TOP", 0, 0)
	end
end

local function ApplyHeaderScale()
	if not header then
		return
	end
	EnsureDB()
	local s = db.headerScale or 1
	if s < 0.25 then
		s = 0.25
	elseif s > 1 then
		s = 1
	end
	header:SetScale(s)
end

function ns.ResetHeaderPos()
	EnsureDB()
	db.headerPos = nil
	if pin then
		PlacePin()
	end
	ApplyHeaderScale()
	UpdateHeaderFade()
end

function ns.SetFadeHeader(on)
	EnsureDB()
	db.fadeHeader = on and true or false
	UpdateHeaderFade()
end

function ns.SetLockHeader(on)
	EnsureDB()
	db.lockHeader = on and true or false
end

ns.LIST_ALIGN_LABEL = {
	bottomright = "Bottom right",
	bottomleft = "Bottom left",
	topright = "Top right",
	topleft = "Top left",
}

function ns.SetListAlign(v)
	EnsureDB()
	if v ~= "bottomleft" and v ~= "topright" and v ~= "topleft" then
		v = "bottomright"
	end
	db.listAlign = v
	if dropOpen then
		PlaceDrop()
	end
end

function ns.ListAlign()
	EnsureDB()
	return db.listAlign or "bottomright"
end

function ns.SetHeaderScale(v)
	EnsureDB()
	v = tonumber(v) or 1
	if v < 0.25 then
		v = 0.25
	elseif v > 1 then
		v = 1
	end
	db.headerScale = v
	ApplyHeaderScale()
end

function ns.FadeHeaderOn()
	EnsureDB()
	return db.fadeHeader and true or false
end

function ns.LockHeaderOn()
	EnsureDB()
	return db.lockHeader and true or false
end

function ns.HeaderScale()
	EnsureDB()
	return db.headerScale or 1
end

function ns.SetHeaderShown(on)
	EnsureDB()
	db.showHeader = on and true or false
	if pin then
		pin:SetShown(db.showHeader)
	end
	if not db.showHeader then
		HideDrop()
	else
		UpdateHeaderFade()
	end
end

function ns.SetHideOnMinimap(on)
	EnsureDB()
	db.hideOnMinimap = on and true or false
	if CombatLocked() then
		return
	end
	if db.hideOnMinimap then
		Scan()
	else
		ReleaseAll()
	end
	if dropOpen then
		LayoutRows()
	end
end

function ns.RefreshList()
	Scan()
	if dropOpen then
		LayoutRows()
	end
end

local function Skin(frame)
	if not frame.SetBackdrop then
		Mixin(frame, BackdropTemplateMixin or {})
	end
	frame:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(0.07, 0.07, 0.07, 0.94)
	frame:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
end

local function BuildUI()
	if header then
		return
	end
	holder = CreateFrame("Frame", "MiniMapDroplistHolder", UIParent)
	-- Stay shown (alpha 0, off-screen). A hidden holder makes collected buttons
	-- OnHide; FojjiGames Kit.Menu treats that as close.
	holder:SetSize(1, 1)
	holder:EnableMouse(false)
	holder:SetAlpha(0)
	holder:SetPoint("CENTER", UIParent, "CENTER", 0, 20000)
	holder:Show()

	pin = CreateFrame("Frame", "MiniMapDroplistPin", UIParent)
	pin:SetSize(1, 1)
	pin:SetFrameStrata("DIALOG")
	pin:SetClampedToScreen(true)
	pin:EnableMouse(false)

	header = CreateFrame("Button", "MiniMapDroplistHeader", pin, "BackdropTemplate")
	header:SetHeight(HEADER_H)
	header:SetFrameStrata("DIALOG")
	header:SetMovable(true)
	header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	header:RegisterForDrag("LeftButton")
	header:ClearAllPoints()
	header:SetPoint("TOP", pin, "CENTER", 0, 0)
	Skin(header)
	local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("CENTER")
	title:SetText("Minimap Icons")
	local titleW
	pcall(function()
		titleW = title:GetStringWidth()
	end)
	titleW = Plain(titleW)
	if type(titleW) ~= "number" then
		titleW = 110
	end
	header:SetWidth(titleW + HEADER_PAD_X * 2)
	local headerMoved
	local draggingHeader
	local dragOffX, dragOffY
	local hoveringHeader
	local function ShiftHeld()
		if not IsShiftKeyDown then
			return false
		end
		local ok, v = pcall(IsShiftKeyDown)
		if not ok or (issecretvalue and issecretvalue(v)) then
			return false
		end
		return v == true
	end
	local function ShowHeaderTip(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Minimap Icons", 1, 1, 1)
		GameTooltip:AddLine("Left-click opens or closes the list. The list stays open until you left-click this header again, so addon icon clicks and modifiers still work.", nil, nil, nil, true)
		GameTooltip:AddLine("Right-click opens MiniMap Droplist options.", nil, nil, nil, true)
		if not (db and db.lockHeader) then
			GameTooltip:AddLine("Drag the header to move it. It snaps to the top of the screen when you get close.", nil, nil, nil, true)
		end
		GameTooltip:AddLine("Hold Shift on the bar to see this tip.", nil, nil, nil, true)
		GameTooltip:Show()
	end
	local function TipIsOurs(self)
		if GameTooltip.IsOwned then
			return GameTooltip:IsOwned(self)
		end
		return GameTooltip:GetOwner() == self
	end
	local function HeaderHoverUpdate(self)
		if hoveringHeader and ShiftHeld() then
			if not TipIsOurs(self) then
				ShowHeaderTip(self)
			end
		elseif TipIsOurs(self) then
			GameTooltip:Hide()
		end
	end
	header:SetScript("OnClick", function(_, mouseButton)
		if headerMoved then
			headerMoved = nil
			return
		end
		if mouseButton == "RightButton" then
			if ns.OpenOptions then
				ns.OpenOptions()
			end
			return
		end
		ToggleDrop()
	end)
	header:SetScript("OnDragStart", function(self)
		if CombatLocked() or (db and db.lockHeader) then
			return
		end
		headerMoved = true
		draggingHeader = true
		local cx, cy = UIParentCursor()
		local px, py = PinCenter()
		if not cx or not px then
			return
		end
		dragOffX, dragOffY = px - cx, py - cy
		self:SetScript("OnUpdate", function()
			if CombatLocked() then
				return
			end
			local x, y = UIParentCursor()
			if not x then
				return
			end
			pin:ClearAllPoints()
			pin:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x + dragOffX, y + dragOffY)
			ApplyTopSnap()
		end)
	end)
	header:SetScript("OnDragStop", function(self)
		draggingHeader = false
		self:SetScript("OnUpdate", hoveringHeader and HeaderHoverUpdate or nil)
		ApplyTopSnap()
		SaveHeaderPos()
	end)
	header:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		hoveringHeader = true
		if not draggingHeader then
			self:SetScript("OnUpdate", HeaderHoverUpdate)
			HeaderHoverUpdate(self)
		end
	end)
	header:SetScript("OnLeave", function(self)
		hoveringHeader = false
		if TipIsOurs(self) then
			GameTooltip:Hide()
		end
		if not draggingHeader then
			self:SetScript("OnUpdate", nil)
		end
		UpdateHeaderFade()
	end)
	PlacePin()
	ApplyHeaderScale()
	pin:SetShown(EnsureDB().showHeader)
	UpdateHeaderFade()

	drop = CreateFrame("Frame", "MiniMapDroplistMenu", header, "BackdropTemplate")
	drop:SetFrameStrata("FULLSCREEN_DIALOG")
	drop:SetWidth(LIST_W)
	Skin(drop)
	drop:Hide()
	drop:EnableMouse(true)
	drop:EnableMouseWheel(true)
	drop:SetScript("OnMouseWheel", function()
		NoteDropActivity()
	end)

	scroll = CreateFrame("ScrollFrame", "MiniMapDroplistScroll", drop, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", LIST_PAD, -LIST_PAD)
	scroll:SetPoint("BOTTOMRIGHT", -22, LIST_PAD)
	child = CreateFrame("Frame", "MiniMapDroplistScrollChild", scroll)
	child:SetSize(LIST_W - 28, ROW_H)
	scroll:SetScrollChild(child)
	for i = 1, ROW_POOL do
		EnsureRow(i)
		rows[i]:Hide()
	end
end

local function RegisterOurIcon()
	EnsureDB()
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if not ldb or not icon then
		return
	end
	if CombatLocked() then
		return
	end
	if not ldb:GetDataObjectByName(ns.LDB_NAME) then
		ldb:NewDataObject(ns.LDB_NAME, {
			type = "launcher",
			label = "Minimap Icons",
			icon = 237381,
			OnClick = function(_, button)
				if button == "RightButton" then
					if ns.OpenOptions then
						ns.OpenOptions()
					end
					return
				end
				ShowDrop()
			end,
			OnTooltipShow = function(tt)
				tt:AddLine("Minimap Icons")
				tt:AddLine("Left-click opens the list. Left-click the Minimap Icons header to close it.", 1, 1, 1, true)
				tt:AddLine("Right-click opens MiniMap Droplist options.", 1, 1, 1, true)
			end,
		})
	end
	if not icon:IsRegistered(ns.LDB_NAME) then
		icon:Register(ns.LDB_NAME, ldb:GetDataObjectByName(ns.LDB_NAME), db.minimapIcon)
	end
	ourButton = icon:GetMinimapButton(ns.LDB_NAME)
	if db.minimapIcon.hide then
		icon:Hide(ns.LDB_NAME)
	else
		icon:Show(ns.LDB_NAME)
	end
end

function ns.SetMinimapShown(on)
	EnsureDB()
	db.minimapIcon.hide = not on
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if CombatLocked() then
		return
	end
	if icon and icon.IsRegistered and icon:IsRegistered(ns.LDB_NAME) then
		if on then
			icon:Show(ns.LDB_NAME)
		else
			icon:Hide(ns.LDB_NAME)
		end
	end
end

function ns.MinimapShown()
	EnsureDB()
	return not db.minimapIcon.hide
end

local function Start()
	EnsureDB()
	DisableOneForAllCollector()
	BuildUI()
	RegisterOurIcon()
	Scan()
	if ns.BuildOptions then
		ns.BuildOptions()
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(2, function()
			RegisterOurIcon()
			Scan()
		end)
		C_Timer.After(8, Scan)
		C_Timer.After(16, Scan)
	end
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if icon and icon.RegisterCallback then
		icon.RegisterCallback(ns, "LibDBIcon_IconCreated", function()
			if C_Timer and C_Timer.After then
				C_Timer.After(0, Scan)
			else
				Scan()
			end
		end)
	end
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	if ldb and ldb.RegisterCallback then
		ldb.RegisterCallback(ns, "LibDataBroker_AttributeChanged_BugSack", function()
			if dropOpen then
				LayoutRows()
			end
		end)
	end
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(1, ReclaimEscaped)
	end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_REGEN_ENABLED")
boot:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
	elseif event == "ADDON_LOADED" and arg1 == "OneForAll" then
		DisableOneForAllCollector()
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function()
				DisableOneForAllCollector()
				Scan()
			end)
			C_Timer.After(4, Scan)
		else
			Scan()
		end
	elseif event == "PLAYER_LOGIN" then
		Start()
	elseif event == "PLAYER_REGEN_ENABLED" then
		RegisterOurIcon()
		Scan()
		if dropOpen then
			LayoutRows()
		end
	end
end)

SLASH_MINIMAPDROPLIST1 = "/mmdl"
SLASH_MINIMAPDROPLIST2 = "/minimapdroplist"
SlashCmdList.MINIMAPDROPLIST = function(msg)
	msg = strtrim(strlower(msg or ""))
	EnsureDB()
	if msg == "options" or msg == "opt" or msg == "config" then
		if ns.OpenOptions then
			ns.OpenOptions()
		end
		return
	end
	if msg == "scan" then
		Scan()
		print("MiniMap Droplist: refreshed the button list.")
		return
	end
	if msg == "header" then
		ns.SetHeaderShown(not db.showHeader)
		print("MiniMap Droplist: header " .. (db.showHeader and "shown." or "hidden."))
		return
	end
	if msg == "reset" then
		ns.ResetHeaderPos()
		print("MiniMap Droplist: header moved to the top of the screen.")
		return
	end
	if msg == "help" then
		print("MiniMap Droplist: /mmdl toggles the list. /mmdl options  /mmdl header  /mmdl scan  /mmdl reset")
		return
	end
	if not header then
		Start()
	end
	ToggleDrop()
end
