-- Merchant event handling.
local AddonName, Addon = ...
local L = Addon:GetLocale()
local MessageType = Addon.Systems.Chat.MessageType

local Destroy = {
    NAME = "Destroy",
    VERSION = 1,
    DEPENDENCIES = {
        "system:chat"
    },
}

local DESTROY_START = Addon.Events.DESTROY_START
local DESTROY_COMPLETE = Addon.Events.DESTROY_COMPLETE

function Destroy:OnInitialize()
end

function Destroy:OnTerminate()
end

-- Blizzard Protected DeleteCursorItem() in 9.0.2, which means we can't auto-delete items anymore.
-- So this will Find items and destroy them, and then report how many more items remain to be destroyed.
-- There's 1 destroy per event. RIP. Thx Blizzard.
-- Since destruction is quite serious we want to make sure any item we are destroying matches a destroy rule immediately prior
-- to destroying it. This is not as performant as it could be, but lets be real, destruction is a rare thing, so lets err on
-- the side of safety rather than performance.

-- Attempts to destroy the first matching item. Returns a status and, on success, the item link.
-- Statuses: "destroyed", "simulated", "cursor", "failed", "none"
local function destroyFirstMatch()
    -- If the cursor is holding anything then we can't pick it up to delete.
    if GetCursorInfo() then
        Addon:Output(MessageType.Destroy, "ITEM_DESTROY_CANCELLED_CURSORITEM")
        return "cursor"
    end

    for bag=0, Addon:GetNumTotalEquippedBagSlots()  do
        for slot=1, Addon:GetContainerNumSlots(bag) do

            -- Refresh and get the data entry for this slot.
            local _, entry =  xpcall(Addon.RefreshBagAndSlot, CallErrorHandler, Addon, bag, slot, true)
            if entry and entry.Result.Action == Addon.ActionType.DESTROY then
                Addon:Output(MessageType.Destroy,"ITEM_DESTROY_CURRENT", tostring(entry.Item.Link), tostring(entry.Result.Rule))
                if Addon.IsDebug and Addon:GetDebugSetting("simulate") then
                    Addon:Output(MessageType.Destroy, "Simulating deletion of: %s", tostring(entry.Item.Link))
                    return "simulated"
                end

                -- Only one attempt per hardware event, so every outcome has to return here
                Addon:PickupContainerItem(bag, slot)
                if GetCursorInfo() ~= "item" then
                    -- Pickup failed for some reason
                    Addon:Output(MessageType.Destroy, "ITEM_DESTROY_FAILED", tostring(entry.Item.Link))
                    return "failed"
                end

                DeleteCursorItem()
                if GetCursorInfo() then
                    -- Still holding it, so it could not be destroyed
                    ClearCursor()
                    Addon:Output(MessageType.Destroy, "ITEM_DESTROY_FAILED", tostring(entry.Item.Link))
                    return "failed"
                end

                Addon:AddEntryToHistory(entry.Item.Link, Addon.ActionType.DESTROY, entry.Result.Rule, entry.Result.RuleID, entry.Item.Count, 0)
                return "destroyed", entry.Item.Link
            end
        end
    end
    return "none"
end

-- DESTROY_COMPLETE always follows DESTROY_START, even if the attempt errors.
-- It carries the item link only if an item was actually destroyed.
function Destroy:DestroyNextItem()
    Addon:RaiseEvent(DESTROY_START)
    local ok, status, link = xpcall(destroyFirstMatch, CallErrorHandler)
    Addon:RaiseEvent(DESTROY_COMPLETE, link)
    return ok and status or "error"
end

-- Wrapper for item destruction
function Destroy:DestroyItems()
    if Destroy:DestroyNextItem() == "none" then
        Addon:Output(MessageType.Destroy, "ITEM_DESTROY_NONE_REMAIN")
    end
end


Addon.Features.Destroy = Destroy