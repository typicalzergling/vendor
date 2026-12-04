-- Disenchant support.
--
-- Disenchanting is a spell cast, and Blizzard only lets *secure* code target a bag item with a spell, and only in
-- response to a hardware event. So unlike Destroy we can't do the work from addon code. Instead this feature owns a
-- small SecureActionButton. Just before each click is processed (PreClick, which runs out of combat) we find the
-- next item matching a Disenchant rule/list, re-validate it, and write a macro into the button that casts Disenchant
-- on that exact bag slot. One item is disenchanted per click (or keybind press).
local AddonName, Addon = ...
local L = Addon:GetLocale()
local MessageType = Addon.Systems.Chat.MessageType
local function debugp(...) Addon:Debug("disenchant", ...) end

local Disenchant = {
    NAME = "Disenchant",
    VERSION = 1,
    DEPENDENCIES = {
        "system:chat",
        "History",
        "Status",
    },
}

local DISENCHANT_START = Addon.Events.DISENCHANT_START
local DISENCHANT_COMPLETE = Addon.Events.DISENCHANT_COMPLETE
local EVALUATION_STATUS_UPDATED = Addon.Events.EVALUATION_STATUS_UPDATED

-- Disenchant is the same spell id in all game versions.
local DISENCHANT_SPELL_ID = 13262
local BUTTON_NAME = "Vendor_DisenchantButton"

-- Label for the keybinding (CLICK bindings are labeled via this global).
_G["BINDING_NAME_CLICK " .. BUTTON_NAME .. ":LeftButton"] = "Vendor: Disenchant Next Item"

local function getSpellName()
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(DISENCHANT_SPELL_ID)
    end
    return (GetSpellInfo(DISENCHANT_SPELL_ID))
end

local function knowsDisenchant()
    if IsPlayerSpell then
        return IsPlayerSpell(DISENCHANT_SPELL_ID)
    end
    return IsSpellKnown(DISENCHANT_SPELL_ID)
end

local function isCasting()
    return (UnitCastingInfo("player") ~= nil) or (UnitChannelInfo("player") ~= nil)
end

--[[ Finds the next bag item that currently matches a Disenchant rule. Returns bag, slot, entry ]]
function Disenchant:FindNextItem()
    for bag = 0, Addon:GetNumTotalEquippedBagSlots() do
        for slot = 1, Addon:GetContainerNumSlots(bag) do
            -- Refresh so we evaluate the item as it is right now, not from a stale cache. Disenchanting is
            -- destructive so we always want the rules to agree immediately prior to casting.
            local _, entry = xpcall(Addon.RefreshBagAndSlot, CallErrorHandler, Addon, bag, slot, true)
            if entry and entry.Result.Action == Addon.ActionType.DISENCHANT then
                local key = entry.Item.GUID or entry.Item.Link
                if not self.skipped[key] then
                    return bag, slot, entry
                end
            end
        end
    end
    return nil
end

--[[ Called by the secure button just before it processes a click (never in combat for us) ]]
function Disenchant:PrepareClick(button)
    -- Secure attributes can't be changed in combat; nothing to do then.
    if InCombatLockdown() then
        Addon:Output(MessageType.Destroy, "Cannot disenchant while in combat.")
        return
    end

    -- Default to doing nothing. A stale macro from a previous click must never run against a different item.
    button:SetAttribute("macrotext", "")
    self.pending = nil

    if isCasting() then
        return
    end

    if not knowsDisenchant() then
        Addon:Output(MessageType.Destroy, "CMD_DISENCHANT_NOENCHANTING")
        return
    end

    Addon:RaiseEvent(DISENCHANT_START)

    -- The cursor holding an item could interfere with the /use.
    if GetCursorInfo() then
        Addon:Output(MessageType.Destroy, "ITEM_DESTROY_CANCELLED_CURSORITEM")
        Addon:RaiseEvent(DISENCHANT_COMPLETE)
        return
    end

    local bag, slot, entry = self:FindNextItem()
    if not bag then
        Addon:Output(MessageType.Destroy, "ITEM_DISENCHANT_NONE_REMAIN")
        Addon:RaiseEvent(DISENCHANT_COMPLETE)
        return
    end

    Addon:Output(MessageType.Destroy, "ITEM_DISENCHANT_CURRENT", tostring(entry.Item.Link), tostring(entry.Result.Rule))

    if Addon.IsDebug and Addon:GetDebugSetting("simulate") then
        Addon:Output(MessageType.Destroy, "Simulating disenchant of: %s", tostring(entry.Item.Link))
        Addon:RaiseEvent(DISENCHANT_COMPLETE, entry.Item.Link)
        return
    end

    self.pending = {
        key = entry.Item.GUID or entry.Item.Link,
        link = entry.Item.Link,
        rule = entry.Result.Rule,
        ruleId = entry.Result.RuleID,
        count = entry.Item.Count or 1,
    }
    button:SetAttribute("macrotext", string.format("/cast %s\n/use %d %d", getSpellName(), bag, slot))
end

--[[ The cast went through: the item is gone. Record it. ]]
function Disenchant:OnCastSucceeded(unit, _, spellID)
    if unit ~= "player" or spellID ~= DISENCHANT_SPELL_ID then return end

    local pending = self.pending
    if not pending then return end
    self.pending = nil

    debugp("Disenchanted %s", tostring(pending.link))
    Addon:AddEntryToHistory(pending.link, Addon.ActionType.DISENCHANT, pending.rule, pending.ruleId, pending.count, 0)
    Addon:RaiseEvent(DISENCHANT_COMPLETE, pending.link)
end

--[[ The cast was rejected (e.g. the item can't be disenchanted). Skip it so the next click moves on. ]]
function Disenchant:OnCastFailed(unit, _, spellID)
    if unit ~= "player" or spellID ~= DISENCHANT_SPELL_ID then return end

    local pending = self.pending
    if not pending then return end
    self.pending = nil

    debugp("Disenchant failed for %s, skipping it this session", tostring(pending.link))
    self.skipped[pending.key] = true
    Addon:Output(MessageType.Destroy, "Unable to disenchant %s, skipping it.", tostring(pending.link))
end

--[[ The player cancelled/was interrupted: just forget the pending item, it will be picked up again. ]]
function Disenchant:OnCastInterrupted(unit, _, spellID)
    if unit ~= "player" or spellID ~= DISENCHANT_SPELL_ID then return end
    self.pending = nil
end

function Disenchant:UpdateLabel()
    local button = self.button
    if not button then return end

    local status = { Addon:GetEvaluationStatus() }
    local count = status[8] or 0
    self.count = count
    self.items = status[9] or {}
    self.nextItem = status[10] or ""
    button:SetText(string.format(L["DISENCHANT_BUTTON_LABEL"], tostring(count)))
end

function Disenchant:CreateButton()
    local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    local button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    button:SetSize(160, 28)
    button:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
    button:SetFrameStrata("MEDIUM")
    button:SetMovable(true)
    button:SetClampedToScreen(true)
    button:RegisterForDrag("RightButton")
    button:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    button:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    button:RegisterForClicks(useDown and "LeftButtonDown" or "LeftButtonUp")
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "")
    button:SetText(string.format(L["DISENCHANT_BUTTON_LABEL"], "0"))

    button:SetScript("PreClick", function(self) Disenchant:PrepareClick(self) end)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["DISENCHANT_BUTTON_TOOLTIP_TITLE"], 1, 1, 0, 1, false)
        if (Disenchant.count or 0) > 0 then
            GameTooltip:AddLine(L["DISENCHANT_BUTTON_TOOLTIP_NEXT"] .. tostring(Disenchant.nextItem))
            if Disenchant.count > 1 then
                GameTooltip:AddLine(L["DISENCHANT_BUTTON_TOOLTIP_REMAINING"])
                GameTooltip:AddLine("  " .. table.concat(Disenchant.items, "\n  ", 2))
            end
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button:Hide()
    self.button = button
end

--[[ Shows or hides the button (used by the console command) ]]
function Disenchant:ToggleButton()
    if InCombatLockdown() then return end

    if self.button:IsShown() then
        self.button:Hide()
        Addon:Output(MessageType.Console, "CMD_DISENCHANT_HIDDEN")
    else
        if not knowsDisenchant() then
            Addon:Output(MessageType.Console, "CMD_DISENCHANT_NOENCHANTING")
        end
        self:UpdateLabel()
        self.button:Show()
        Addon:Output(MessageType.Console, "CMD_DISENCHANT_SHOWN")
    end
end

function Disenchant:OnInitialize()
    self.skipped = {}
    self.pending = nil
    self.count = 0
    self.items = {}
    self.nextItem = ""

    self:CreateButton()
    Addon:RegisterCallback(EVALUATION_STATUS_UPDATED, self, self.UpdateLabel)

    Addon:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(...) Disenchant:OnCastSucceeded(...) end)
    Addon:RegisterEvent("UNIT_SPELLCAST_FAILED", function(...) Disenchant:OnCastFailed(...) end)
    Addon:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", function(...) Disenchant:OnCastInterrupted(...) end)
end

function Disenchant:OnTerminate()
    Addon:UnregisterCallback(EVALUATION_STATUS_UPDATED, self)
    if self.button and not InCombatLockdown() then
        self.button:Hide()
    end
end

Addon.Features.Disenchant = Disenchant
