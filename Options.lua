--[[ Esc > Options > AddOns > MiniMap Droplist ]]

local _, ns = ...

local category
local panel
local INSET_X = 16

local function MakeCheck(parent, label, tooltip, getter, setter)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	local fs = cb.Text or cb.text
	if not fs then
		fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		cb.Text = fs
	end
	fs:ClearAllPoints()
	fs:SetPoint("LEFT", cb, "RIGHT", 8, 0)
	fs:SetJustifyH("LEFT")
	fs:SetText(label)
	cb:SetHitRectInsets(0, -(fs:GetStringWidth() + 8), 0, 0)
	cb:SetScript("OnClick", function(self)
		setter(self:GetChecked() and true or false)
	end)
	if tooltip then
		cb:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(label, 1, 1, 1)
			GameTooltip:AddLine(tooltip, nil, nil, nil, true)
			GameTooltip:Show()
		end)
		cb:SetScript("OnLeave", GameTooltip_Hide)
	end
	cb.Refresh = function(self)
		self:SetChecked(getter() and true or false)
	end
	return cb
end

function ns.BuildOptions()
	if panel then
		return
	end
	panel = CreateFrame("Frame")
	panel.name = "MiniMap Droplist"

	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", INSET_X, -16)
	title:SetText("MiniMap Droplist")

	local blurb = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	blurb:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	blurb:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	blurb:SetJustifyH("LEFT")
	blurb:SetText("Left-click the Minimap Icons header to open or close the list. The list does not close on row clicks, outside clicks, or Escape, so left/right/modifier clicks on addon icons still work. Right-click the header for this page. First login puts the bar at the top of the screen, above the buffs. Drag it; it snaps to the top edge when you get close. If OneForAll is installed with Collect minimap buttons on, this addon turns that switch off and saves it.")

	local hideMm = MakeCheck(panel, "Hide addon buttons on the minimap", "On: those addon icons leave the minimap and only show in the list. Off: they stay around the minimap and still appear in the list. If OneForAll (collect minimap buttons) or Minimap Button Button is on, this list still shows the icons but does not move them — those addons already hold the buttons.", function()
		return ns.db and ns.db.hideOnMinimap
	end, function(v)
		ns.SetHideOnMinimap(v)
	end)
	hideMm:SetPoint("TOPLEFT", blurb, "BOTTOMLEFT", -4, -16)

	local showHeader = MakeCheck(panel, "Show Minimap Icons header", "The titled bar. Left-click opens or closes the list. Right-click opens this page. Off: the minimap button or /mmdl still opens the list; you need the header to close it.", function()
		return ns.db and ns.db.showHeader
	end, function(v)
		ns.SetHeaderShown(v)
	end)
	showHeader:SetPoint("TOPLEFT", hideMm, "BOTTOMLEFT", 0, -4)

	local mini = MakeCheck(panel, "Show minimap button", "A map icon on the minimap. Left-click opens the list (does not close it). Right-click opens this page.", function()
		return ns.MinimapShown()
	end, function(v)
		ns.SetMinimapShown(v)
	end)
	mini:SetPoint("TOPLEFT", showHeader, "BOTTOMLEFT", 0, -4)

	local fade = MakeCheck(panel, "Fade header", "On: when the list is closed, the Minimap Icons bar sits at 20% until you point at it. Off: it stays fully visible.", function()
		return ns.FadeHeaderOn()
	end, function(v)
		ns.SetFadeHeader(v)
	end)
	fade:SetPoint("TOPLEFT", mini, "BOTTOMLEFT", 0, -4)

	local lock = MakeCheck(panel, "Lock header", "On: you cannot drag the bar. Off: drag to move it; it still snaps to the top of the screen.", function()
		return ns.LockHeaderOn()
	end, function(v)
		ns.SetLockHeader(v)
	end)
	lock:SetPoint("TOPLEFT", fade, "BOTTOMLEFT", 0, -4)

	local ALIGN_ORDER = { "bottomright", "bottomleft", "topright", "topleft" }
	local alignLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	alignLabel:SetPoint("TOPLEFT", lock, "BOTTOMLEFT", 8, -14)
	alignLabel:SetText("List alignment")

	local function AlignText()
		local id = ns.ListAlign and ns.ListAlign() or "bottomright"
		return (ns.LIST_ALIGN_LABEL and ns.LIST_ALIGN_LABEL[id]) or "Bottom right"
	end

	local alignDrop
	local okDrop, dropFrame = pcall(CreateFrame, "DropdownButton", "MiniMapDroplistAlignDrop", panel, "WowStyle1DropdownTemplate")
	if okDrop then
		alignDrop = dropFrame
	end
	if alignDrop and alignDrop.SetupMenu then
		alignDrop:SetPoint("LEFT", alignLabel, "RIGHT", 8, 0)
		alignDrop:SetWidth(180)
		alignDrop:SetupMenu(function(_, root)
			local function IsSelected(id)
				return ns.ListAlign() == id
			end
			local function SetSelected(id)
				ns.SetListAlign(id)
				if alignDrop.SetDefaultText then
					alignDrop:SetDefaultText(AlignText())
				end
			end
			for i = 1, #ALIGN_ORDER do
				local id = ALIGN_ORDER[i]
				root:CreateRadio(ns.LIST_ALIGN_LABEL[id], IsSelected, SetSelected, id)
			end
		end)
		alignDrop.Refresh = function(self)
			if self.SetDefaultText then
				self:SetDefaultText(AlignText())
			end
		end
	elseif UIDropDownMenu_Initialize then
		alignDrop = CreateFrame("Frame", "MiniMapDroplistAlignDrop", panel, "UIDropDownMenuTemplate")
		alignDrop:SetPoint("LEFT", alignLabel, "RIGHT", -12, -2)
		UIDropDownMenu_SetWidth(alignDrop, 140)
		UIDropDownMenu_Initialize(alignDrop, function()
			for i = 1, #ALIGN_ORDER do
				local id = ALIGN_ORDER[i]
				local info = UIDropDownMenu_CreateInfo()
				info.text = ns.LIST_ALIGN_LABEL[id]
				info.checked = ns.ListAlign() == id
				info.func = function()
					ns.SetListAlign(id)
					UIDropDownMenu_SetText(alignDrop, ns.LIST_ALIGN_LABEL[id])
				end
				UIDropDownMenu_AddButton(info)
			end
		end)
		alignDrop.Refresh = function()
			UIDropDownMenu_SetText(alignDrop, AlignText())
		end
	else
		alignDrop = CreateFrame("Button", "MiniMapDroplistAlignDrop", panel, "UIPanelButtonTemplate")
		alignDrop:SetSize(160, 22)
		alignDrop:SetPoint("LEFT", alignLabel, "RIGHT", 8, 0)
		alignDrop:SetScript("OnClick", function(self)
			local cur = ns.ListAlign()
			local n = 1
			for i = 1, #ALIGN_ORDER do
				if ALIGN_ORDER[i] == cur then
					n = i
					break
				end
			end
			n = n + 1
			if n > #ALIGN_ORDER then
				n = 1
			end
			ns.SetListAlign(ALIGN_ORDER[n])
			self:SetText(AlignText())
		end)
		alignDrop.Refresh = function(self)
			self:SetText(AlignText())
		end
	end
	alignDrop:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("List alignment", 1, 1, 1)
		GameTooltip:AddLine("Where the icon list sits on the Minimap Icons bar. Bottom opens down; top opens up. Right hangs from the right end of the bar; left hangs from the left end.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	alignDrop:SetScript("OnLeave", GameTooltip_Hide)

	local scaleWrap = CreateFrame("Frame", nil, panel)
	scaleWrap:SetSize(280, 48)
	scaleWrap:SetPoint("TOPLEFT", alignLabel, "BOTTOMLEFT", 0, -28)
	local scaleName = "MiniMapDroplistScaleSlider"
	local slider = CreateFrame("Slider", scaleName, scaleWrap, "OptionsSliderTemplate")
	if not slider or not slider.SetMinMaxValues then
		slider = CreateFrame("Slider", scaleName, scaleWrap, "UISliderTemplate")
	end
	slider:SetPoint("TOPLEFT", scaleWrap, "TOPLEFT", 0, -16)
	slider:SetWidth(220)
	slider:SetMinMaxValues(0.25, 1)
	slider:SetValueStep(0.05)
	if slider.SetObeyStepOnDrag then
		slider:SetObeyStepOnDrag(true)
	end
	local cap = _G[scaleName .. "Text"] or slider.Text
	if not cap then
		cap = scaleWrap:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	end
	cap:ClearAllPoints()
	cap:SetPoint("BOTTOMLEFT", slider, "TOPLEFT", 0, 2)
	cap:SetJustifyH("LEFT")
	local function ScaleCap(v)
		cap:SetText(string.format("Header size  %d%%", math.floor((v or 1) * 100 + 0.5)))
	end
	local low = _G[scaleName .. "Low"]
	local high = _G[scaleName .. "High"]
	if low then
		low:SetText("25%")
	end
	if high then
		high:SetText("100%")
	end
	slider:SetScript("OnValueChanged", function(self, value)
		if self._silent then
			return
		end
		ns.SetHeaderScale(value)
		ScaleCap(value)
	end)
	slider.Refresh = function(self)
		local v = ns.HeaderScale()
		self._silent = true
		self:SetValue(v)
		self._silent = false
		ScaleCap(v)
	end

	local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", scaleWrap, "BOTTOMLEFT", 0, -16)
	hint:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	hint:SetJustifyH("LEFT")
	hint:SetText("Slash: /mmdl or /minimapdroplist  —  /mmdl options. /mmdl header hides or shows the bar. /mmdl scan refreshes the list after a late-loading addon. /mmdl reset puts the bar back at the top of the screen.")

	panel:SetScript("OnShow", function()
		hideMm:Refresh()
		showHeader:Refresh()
		mini:Refresh()
		fade:Refresh()
		lock:Refresh()
		alignDrop:Refresh()
		slider:Refresh()
	end)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
		Settings.RegisterAddOnCategory(category)
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(panel)
	end
end

function ns.OpenOptions()
	if not panel then
		ns.BuildOptions()
	end
	if category and Settings and Settings.OpenToCategory then
		local ok = pcall(Settings.OpenToCategory, category:GetID())
		if ok then
			return
		end
		ok = pcall(Settings.OpenToCategory, panel.name)
		if ok then
			return
		end
	end
	if InterfaceOptionsFrame_OpenToCategory then
		InterfaceOptionsFrame_OpenToCategory(panel)
		InterfaceOptionsFrame_OpenToCategory(panel)
	end
end
