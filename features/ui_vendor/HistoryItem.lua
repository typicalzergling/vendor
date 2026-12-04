local _, Addon = ...
local Vendor = Addon.Features.Vendor
local locale = Addon:GetLocale()
local HistoryItem = {}
local ActionType = Addon.ActionType
local Colors = Addon.CommonUI.Colors

function HistoryItem:OnLoad()
    Addon.CommonUI.DialogBox.Colorize(self)
end

function HistoryItem:OnUpdate()
    if (self:IsMouseOver()) then
        self.hilite:Show()
    else
        self.hilite:Hide()
    end
end

function HistoryItem:OnEnter()
    local model = self:GetModel()
    local text = Colors.TEXT
    local secondary = GRAY_FONT_COLOR

    local actionText = locale.OPTIONS_AUDIT_TT_SOLD
    if (model.Action == ActionType.DESTROY) then
        actionText = locale.OPTIONS_AUDIT_TT_DESTROYED
    elseif (model.Action == ActionType.DISENCHANT) then
        actionText = locale.OPTIONS_AUDIT_TT_DISENCHANTED
    end

    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)

    GameTooltip:AddDoubleLine(actionText, date(locale.OPTIONS_AUDIT_TT_DATESTR, model.TimeStamp),
        text.r, text.g, text.b, secondary.r, secondary.g, secondary.b)

    GameTooltip:AddDoubleLine(locale.OPTIONS_AUDIT_TT_PROFILE, model.ProfileName,
        text.r, text.g, text.b, secondary.r, secondary.g, secondary.b)
    GameTooltip:AddDoubleLine(locale.OPTIONS_AUDIT_TT_RULE, model.RuleName,
        text.r, text.g, text.b, secondary.r, secondary.g, secondary.b)

    if (Addon.IsDebug) then
        GameTooltip:AddDoubleLine("ProfileId:", model.ProfileName,
            text.r, text.g, text.b, secondary.r, secondary.g, secondary.b)
        GameTooltip:AddDoubleLine("RuleId:", model.RuleId,
            text.r, text.g, text.b, secondary.r, secondary.g, secondary.b)
    end

    GameTooltip:Show()
end

function HistoryItem:OnLeave()
    if (GameTooltip:GetOwner() == self) then
        GameTooltip:Hide()
    end
end

function HistoryItem:OnModelChange(model)
    self.value:SetText(Addon:GetPriceString(model.Value, true))
	self.date:SetText(date("%m/%d %I:%M %p", model.TimeStamp))

    local type = self.type
    if (model.Action == ActionType.SELL) then
        type:SetTextColor(GREEN_FONT_COLOR:GetRGBA())
        type:SetText("S")
    elseif (model.Action == ActionType.DESTROY) then
        type:SetText("D")
        type:SetTextColor(RED_FONT_COLOR:GetRGBA())
    elseif (model.Action == ActionType.DISENCHANT) then
        type:SetText("E")
        type:SetTextColor(Addon.RARE_BLUE_COLOR:GetRGBA())
    else
        type:SetText(nil)
    end

    self:SetItemID(model.Id)
	self:ContinueOnItemLoad(function()
		local color = self:GetItemQualityColor() or GRAY_FONT_COLOR
        if (model.Count ~= 1) then
		    self.item:SetFormattedText("%s (%d)", self:GetItemName(), model.Count)
        else
		    self.item:SetText(self:GetItemName())
        end
		self.item:SetTextColor(color.r, color.g, color.b)
	end)
end

Vendor.HistoryItem = HistoryItem