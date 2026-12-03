-- Hunter Ammo
-- Hunter ammo tracker (Classic mechanics): movable bar, minimap button,
-- LibDataBroker plugin and optional auto-buy at vendors.

local ADDON_TITLE = "Hunter Ammo"
local ICON_PATH = "Interface\\AddOns\\HunterAmmo\\Media\\icon256.tga"

local S = {
    arrow    = "Arrows",
    bullet   = "Bullets",
    ammo     = "Ammo",
    weapon   = "Ranged weapon",
    none     = "none",
    needs    = "Required ammo",
    equipped = "Loaded in ammo slot",
    total    = "Total",
    space    = "Space in pouch",
    quiver   = "Quiver",
    pouch    = "Ammo pouch",
    nobag    = "no matching bag",
    unknown  = "unknown",
}

local AMMO_SLOT, RANGED_SLOT = 0, 18
local ICON_ARROW  = "Interface\\Icons\\INV_Ammo_Arrow_02"
local ICON_BULLET = "Interface\\Icons\\INV_Ammo_Bullet_02"

local DEFAULTS = {
    autoBuy      = false,
    amount       = "full",
    limitToSpace = true,
    showMinimap  = true,
    minimapAngle = 200,
    showBar      = true,
    lockBar      = false,
    barScale     = 1,
    showIcon     = true,
    showLabel    = true,
    warnEnabled  = false,
    warnThreshold = 200,
    warnCustom   = 300,
    warnWhere    = "both",
    warnX        = 0,
    warnY        = 200,
    amountCustom = 500,
    warnFont     = "default",
    warnSize     = 30,
    warnSoundEnabled = false,
    warnSound    = "Game: Raid Warning",
}

----------------------------------------------------------------------
-- API wrappers
----------------------------------------------------------------------
local GetInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetInfo        = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetNumSlots    = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots

local function ClassOf(itemID)
    local _, _, _, _, _, classID, subID = GetInfoInstant(itemID)
    return classID, subID
end

-- "arrow" / "bullet" for ammo items (class 6), otherwise nil
local function AmmoKind(itemID)
    local c, s = ClassOf(itemID)
    if c == 6 then
        if s == 2 then return "arrow" elseif s == 3 then return "bullet" end
    end
end

-- Bag family bitmask: 1 = arrows (quiver), 2 = bullets (ammo pouch)
local function BagFamily(bag)
    local free, fam
    if C_Container and C_Container.GetContainerNumFreeSlots then
        free, fam = C_Container.GetContainerNumFreeSlots(bag)
    elseif GetContainerNumFreeSlots then
        free, fam = GetContainerNumFreeSlots(bag)
    end
    return fam or 0
end

local function BagInvSlot(bag)
    if C_Container and C_Container.ContainerIDToInventoryID then
        return C_Container.ContainerIDToInventoryID(bag)
    elseif ContainerIDToInventoryID then
        return ContainerIDToInventoryID(bag)
    end
    return 19 + bag
end

-- "arrow" (quiver) / "bullet" (ammo pouch) for bags, otherwise nil
local function BagKind(bag)
    local fam = BagFamily(bag)
    if fam % 2 == 1 then return "arrow" end
    if math.floor(fam / 2) % 2 == 1 then return "bullet" end

    local id = GetInventoryItemID("player", BagInvSlot(bag))
    if id then
        local c, s = ClassOf(id)
        if c == 1 or c == 11 then   -- 11 = quiver / ammo pouch class in Classic
            if s == 2 then return "arrow" elseif s == 3 then return "bullet" end
        end
    end
end

local function SlotItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then return info.itemID, info.stackCount or 1 end
        return
    end
    local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
    if link then
        local id = GetInfoInstant(link)
        return id, count or 1
    end
end

local function StackSize(itemID)
    local v = select(8, GetInfo(itemID))
    return v or 200
end

----------------------------------------------------------------------
-- Scan inventory
----------------------------------------------------------------------
local function Scan()
    local r = { arrow = 0, bullet = 0, space = 0, spaceBags = 0, equipped = 0 }

    -- Ranged weapon -> required ammo
    local need
    local wid = GetInventoryItemID("player", RANGED_SLOT)
    if wid then
        r.weaponName = GetInfo(wid)
        local c, s = ClassOf(wid)
        if c == 2 then
            if s == 3 then need = "bullet"
            elseif s == 2 or s == 18 then need = "arrow" end
        end
    end

    -- Equipped ammo
    local stack = { arrow = 200, bullet = 200 }
    local eid = GetInventoryItemID("player", AMMO_SLOT)
    if eid then
        local k = AmmoKind(eid)
        if k then
            local cnt = GetInventoryItemCount("player", AMMO_SLOT) or 0
            r.equipped = cnt
            r.equippedKind = k
            r.icon = select(5, GetInfoInstant(eid))
            stack[k] = StackSize(eid)
            if not need then need = k end
        end
    end

    -- Scan bags
    local data = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n = GetNumSlots(bag) or 0
        local list = { kind = (bag > 0) and BagKind(bag) or nil, n = n, items = {} }
        for slot = 1, n do
            local id, cnt = SlotItem(bag, slot)
            if id then
                local k = AmmoKind(id)
                if k then
                    r[k] = r[k] + cnt
                    stack[k] = StackSize(id)
                    list.items[slot] = { kind = k, count = cnt }
                end
            end
        end
        data[bag] = list
    end

    -- The ammo slot only references the stack in the bags (its count already
    -- includes the bag stacks), so it is NOT added on top. Use the larger value.
    if r.equippedKind then
        r[r.equippedKind] = math.max(r[r.equippedKind], r.equipped)
    end

    -- Free space in matching ammo bags
    for bag = 1, (NUM_BAG_SLOTS or 4) do
        local list = data[bag]
        if list.kind and (not need or need == list.kind) then
            r.spaceBags = r.spaceBags + 1
            local max = stack[list.kind]
            for slot = 1, list.n do
                local it = list.items[slot]
                if not it then
                    local id = SlotItem(bag, slot)
                    if not id then r.space = r.space + max end
                elseif it.count < max then
                    r.space = r.space + (max - it.count)
                end
            end
        end
    end

    r.need = need
    if not r.icon then
        r.icon = (need == "bullet") and ICON_BULLET or ICON_ARROW
    end
    return r
end

local function Colored(count)
    local c = (count < 200 and "ff4040") or (count < 500 and "ffd100") or "40ff40"
    return ("|cff%s%d|r"):format(c, count)
end

----------------------------------------------------------------------
-- State / forward declarations
----------------------------------------------------------------------
local db
local dataobj, bar, minimapButton
local pending
local OpenOptions, RefreshOptions
local AmountLabel
local ApplyBar, ApplyMinimap, LayoutBar

local function Say(msg)
    print("|cffffd100" .. ADDON_TITLE .. ":|r " .. msg)
end

----------------------------------------------------------------------
-- Low ammo warning
----------------------------------------------------------------------
local warnFrame, warnToken, warnMoveMode, warnedState = nil, 0, false, nil
local LSM                                  -- LibSharedMedia-3.0 (set on login)
local GAME_SOUND = "Game: Raid Warning"    -- built-in fallback sound
local PREVIEW_TEXT = "|cffff4040Low ammo: only 200 arrows left!|r"

local function WarnThreshold()
    if db.warnThreshold == "custom" then return tonumber(db.warnCustom) or 0 end
    return tonumber(db.warnThreshold) or 200
end

local warnGraceUntil, warnConfirming = 0, false

local function ResetWarnState() warnedState = nil end

-- After a loading screen the bags may be read as empty for a moment: ignore the
-- ammo count for a few seconds and take a fresh baseline afterwards.
local function StartWarnGrace(seconds)
    warnedState = nil
    warnGraceUntil = GetTime() + seconds
end

local function PlaceWarnFrame()
    if not warnFrame then return end
    warnFrame:ClearAllPoints()
    warnFrame:SetPoint("CENTER", UIParent, "CENTER", db.warnX, db.warnY)
end

local function WarnFontPath()
    if db.warnFont and db.warnFont ~= "default" and LSM then
        local path = LSM:Fetch("font", db.warnFont, true)
        if path then return path end
    end
    return STANDARD_TEXT_FONT
end

local function FitWarnFrame()
    if not warnFrame then return end
    warnFrame:SetSize(math.max(240, (warnFrame.text:GetStringWidth() or 0) + 40), db.warnSize + 30)
end

local function ApplyWarnFont()
    if not warnFrame then return end
    local size = db.warnSize
    if not warnFrame.text:SetFont(WarnFontPath(), size, "OUTLINE") then
        warnFrame.text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
    local txt = warnFrame.text:GetText()
    if type(txt) == "string" then warnFrame.text:SetText(txt) end
    FitWarnFrame()
end

local function PlayWarnSound()
    local key = db.warnSound
    if key and key ~= GAME_SOUND and LSM then
        local file = LSM:Fetch("sound", key, true)
        if file then
            PlaySoundFile(file, "Master")
            return
        end
    end
    PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master")
end

local function CreateWarnFrame()
    local f = CreateFrame("Frame", "HunterAmmoWarning", UIParent)
    warnFrame = f
    f:SetSize(520, 60)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0.6, 0, 0.35)
    f.bg:Hide()

    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetPoint("CENTER")
    ApplyWarnFont()

    f:SetScript("OnDragStart", function(self)
        if warnMoveMode then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local cx, cy = self:GetCenter()
        local ux, uy = UIParent:GetCenter()
        if cx and ux then db.warnX, db.warnY = cx - ux, cy - uy end
        PlaceWarnFrame()
    end)
    f:Hide()
    PlaceWarnFrame()
end

local function SetWarnMoveMode(on)
    if not warnFrame then return end
    warnMoveMode = on
    warnToken = warnToken + 1
    if on then
        warnFrame.bg:Show()
        warnFrame.text:SetText("|cff40ff40Low ammo warning - drag to move|r")
        FitWarnFrame()
        warnFrame:EnableMouse(true)
        warnFrame:SetAlpha(1)
        warnFrame:Show()
    else
        warnFrame.bg:Hide()
        warnFrame:EnableMouse(false)
        warnFrame:Hide()
    end
end

local function ShowOnScreen(msg)
    if not warnFrame or warnMoveMode then return end
    warnFrame.text:SetText(msg)
    FitWarnFrame()
    warnFrame:SetAlpha(1)
    warnFrame:Show()
    warnToken = warnToken + 1
    local token = warnToken
    C_Timer.After(5, function()
        if token == warnToken and not warnMoveMode then warnFrame:Hide() end
    end)
end

-- Re-applies font/size and shows a short preview on screen
local function PreviewWarnText()
    ApplyWarnFont()
    if not warnMoveMode then ShowOnScreen(PREVIEW_TEXT) end
end

local function FireWarning(kind, count)
    local msg = ("|cffff4040Low ammo: only %d %s left!|r"):format(count, S[kind]:lower())
    local where = db.warnWhere
    if where == "chat" or where == "both" then Say(msg) end
    if where == "screen" or where == "both" then ShowOnScreen(msg) end
    if db.warnSoundEnabled then PlayWarnSound() end
end

local function TestWarning()
    FireWarning("arrow", WarnThreshold())
end

-- Warns once when the ammo drops to/below the limit; re-arms when above again.
-- A low reading must still be low 1.5 s later, so short glitches (loading
-- screens, moving items between bags) never trigger a warning.
local function CheckWarning(r)
    if not db.warnEnabled then warnedState = nil; return end
    if GetTime() < warnGraceUntil then return end
    local k = r.need
    if not k then return end
    if GetCursorInfo and GetCursorInfo() then return end   -- item on cursor: count is unreliable
    local count = r[k]
    local low = count <= WarnThreshold()
    if warnedState == nil then
        warnedState = low      -- first reading: no message
        return
    end
    if low and not warnedState then
        if warnConfirming then return end
        warnConfirming = true
        C_Timer.After(1.5, function()
            warnConfirming = false
            if not db or not db.warnEnabled or warnedState ~= false then return end
            if GetTime() < warnGraceUntil then return end
            local r2 = Scan()
            local k2 = r2.need
            if k2 and r2[k2] <= WarnThreshold() then
                warnedState = true
                FireWarning(k2, r2[k2])
            end
        end)
    elseif not low then
        warnedState = false
    end
end

----------------------------------------------------------------------
-- Display update (bar + broker)
----------------------------------------------------------------------
local function BuildText(r)
    local label = db.showLabel
    local k = r.need
    if k then
        return Colored(r[k]) .. (label and (" " .. S[k]) or "")
    elseif (r.arrow + r.bullet) > 0 then
        return Colored(r.arrow + r.bullet) .. (label and (" " .. S.ammo) or "")
    end
    return "|cff9d9d9d0" .. (label and (" " .. S.ammo) or "") .. "|r"
end

local function Update()
    pending = false
    if not db then return end
    local r = Scan()
    local text = BuildText(r)
    if dataobj then
        dataobj.text = text
        dataobj.icon = db.showIcon and r.icon or nil
    end
    if bar then
        bar.text:SetText(text)
        bar.icon:SetTexture(r.icon)
        LayoutBar()
    end
    CheckWarning(r)
end

local function QueueUpdate()
    if pending then return end
    pending = true
    if C_Timer and C_Timer.After then C_Timer.After(0.2, Update) else Update() end
end

local function OnTooltip(tt)
    local r = Scan()
    tt:AddLine(ADDON_TITLE, 1, 0.82, 0)
    tt:AddDoubleLine(S.weapon, r.weaponName or S.none, 1, 1, 1, 1, 1, 1)
    tt:AddDoubleLine(S.needs, r.need and S[r.need] or S.unknown, 1, 1, 1, 1, 1, 1)
    tt:AddLine(" ")
    tt:AddDoubleLine(S.arrow, tostring(r.arrow), 1, 1, 1, 1, 1, 1)
    tt:AddDoubleLine(S.bullet, tostring(r.bullet), 1, 1, 1, 1, 1, 1)
    tt:AddLine(" ")
    tt:AddDoubleLine(S.equipped, tostring(r.equipped), 0.8, 0.8, 0.8, 1, 1, 1)
    if r.need then
        local total = r[r.need]
        tt:AddDoubleLine(S.total, tostring(total), 1, 0.82, 0, 1, 1, 1)
        tt:AddLine(" ")
        local label = (r.need == "arrow") and S.quiver or S.pouch
        if r.spaceBags > 0 then
            tt:AddDoubleLine(S.space .. " (" .. label .. ")", tostring(r.space), 1, 1, 1, 0.4, 1, 0.4)
        else
            tt:AddDoubleLine(S.space, S.nobag, 1, 1, 1, 0.6, 0.6, 0.6)
        end
    end
    tt:AddLine(" ")
    if db and db.autoBuy then
        tt:AddDoubleLine("Auto-buy", "ON (" .. AmountLabel(db.amount) .. ")", 1, 1, 1, 0.4, 1, 0.4)
    else
        tt:AddDoubleLine("Auto-buy", "OFF", 1, 1, 1, 0.6, 0.6, 0.6)
    end
end

----------------------------------------------------------------------
-- Standalone bar
----------------------------------------------------------------------
local function SaveBarPos()
    if not bar then return end
    local s = bar:GetScale()
    local l, t = bar:GetLeft(), bar:GetTop()
    if l and t then
        db.barX, db.barY = l * s, t * s
    end
end

local function ApplyBarPos()
    bar:ClearAllPoints()
    local s = db.barScale
    if db.barX and db.barY then
        bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.barX / s, db.barY / s)
    else
        bar:SetPoint("CENTER", UIParent, "CENTER", 0, -200 / s)
    end
end

-- Icon on/off and automatic width (fits icon + text)
function LayoutBar()
    if not bar then return end
    bar.text:ClearAllPoints()
    local w = bar.text:GetStringWidth() or 0
    if db.showIcon then
        bar.icon:Show()
        bar.text:SetPoint("LEFT", bar.icon, "RIGHT", 6, 0)
        bar:SetWidth(math.max(40, w + 7 + 18 + 6 + 8))
    else
        bar.icon:Hide()
        bar.text:SetPoint("LEFT", bar, "LEFT", 8, 0)
        bar:SetWidth(math.max(30, w + 16))
    end
end

function ApplyBar()
    if not bar then return end
    bar:SetScale(db.barScale)
    ApplyBarPos()
    LayoutBar()
    bar:SetShown(db.showBar)
end

local function SetBarScale(v)
    SaveBarPos()
    db.barScale = v
    ApplyBar()
end

local function ToggleBar()
    db.showBar = not db.showBar
    ApplyBar()
    RefreshOptions()
end

local function CreateBar()
    local tmpl = BackdropTemplateMixin and "BackdropTemplate" or nil
    bar = CreateFrame("Frame", "HunterAmmoBar", UIParent, tmpl)
    bar:SetSize(120, 28)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")

    if bar.SetBackdrop then
        bar:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        bar:SetBackdropColor(0, 0, 0, 0.6)
        bar:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    end

    bar.icon = bar:CreateTexture(nil, "ARTWORK")
    bar.icon:SetSize(18, 18)
    bar.icon:SetPoint("LEFT", 7, 0)
    bar.icon:SetTexture(ICON_ARROW)

    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    bar.text:SetJustifyH("LEFT")
    bar.text:SetWordWrap(false)
    bar.text:SetText("...")

    bar:SetScript("OnDragStart", function(self)
        if not db.lockBar then self:StartMoving() end
    end)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveBarPos()
        ApplyBarPos()
    end)
    bar:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then OpenOptions() end
    end)
    bar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        OnTooltip(GameTooltip)
        GameTooltip:AddLine("Right-click: options", 0.6, 0.6, 0.6)
        if not db.lockBar then GameTooltip:AddLine("Drag: move bar", 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    LayoutBar()
end

----------------------------------------------------------------------
-- Minimap button
----------------------------------------------------------------------
local function PlaceMinimapButton()
    if not minimapButton then return end
    local a = math.rad(db.minimapAngle or 200)
    local radius = (Minimap:GetWidth() / 2) + 5
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
end

function ApplyMinimap()
    if not minimapButton then return end
    minimapButton:SetShown(db.showMinimap)
    PlaceMinimapButton()
end

local function CreateMinimapButton()
    local b = CreateFrame("Button", "HunterAmmoMinimapButton", Minimap)
    minimapButton = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture(ICON_PATH)
    icon:SetPoint("TOPLEFT", 7, -5)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ToggleBar() else OpenOptions() end
    end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            db.minimapAngle = math.deg((math.atan2 or math.atan)(cy - my, cx - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        OnTooltip(GameTooltip)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: options", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Right-click: show/hide bar", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Drag: move button", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

----------------------------------------------------------------------
-- Auto-buy
----------------------------------------------------------------------
local AMOUNTS = {
    { value = 200,      label = "200 pieces" },
    { value = 400,      label = "400 pieces" },
    { value = 600,      label = "600 pieces" },
    { value = 800,      label = "800 pieces" },
    { value = "full",   label = "Fill quiver / ammo pouch" },
    { value = "custom", label = "Custom amount" },
}

AmountLabel = function(v)
    if v == "custom" then
        return "Custom (" .. tostring(db and db.amountCustom or "?") .. ")"
    end
    for _, o in ipairs(AMOUNTS) do
        if o.value == v then return o.label end
    end
    return tostring(v)
end

local function MoneyText(copper)
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    return copper .. " copper"
end

-- Merchant API wrappers (12.0 removed some globals)
local function MAPI(cname, gname)
    return (C_MerchantFrame and C_MerchantFrame[cname]) or _G[gname]
end

local function MerchantItemInfo(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local t = C_MerchantFrame.GetItemInfo(i)
        if t then
            return t.price, t.stackCount or t.quantity or 1, t.numAvailable,
                   t.isPurchasable, (t.hasExtendedCost or t.extendedCost)
        end
        return
    end
    if GetMerchantItemInfo then
        local _, _, price, qty, avail, purch, _, ext = GetMerchantItemInfo(i)
        return price, qty, avail, purch, ext
    end
end

-- Exact room for ONE specific ammo item in the matching quiver / ammo pouch:
-- empty slots plus partial stacks of that same item (other ammo cannot be topped up).
local function SpaceFor(kind, itemID, stackSize)
    local space, bags = 0, 0
    for bag = 1, (NUM_BAG_SLOTS or 4) do
        if BagKind(bag) == kind then
            bags = bags + 1
            for slot = 1, (GetNumSlots(bag) or 0) do
                local id, cnt = SlotItem(bag, slot)
                if not id then
                    space = space + stackSize
                elseif id == itemID and cnt < stackSize then
                    space = space + (stackSize - cnt)
                end
            end
        end
    end
    return space, bags
end

local merchantOpen, buying = false, false

local function TryAutoBuy(attempt)
    if not (db and db.autoBuy) or not merchantOpen or buying then return end

    local numItems = MAPI("GetNumItems", "GetMerchantNumItems")
    local getLink  = MAPI("GetItemLink", "GetMerchantItemLink")
    local maxStack = MAPI("GetItemMaxStack", "GetMerchantItemMaxStack")
    local buyItem  = BuyMerchantItem or (C_MerchantFrame and C_MerchantFrame.BuyItem)
    if not (numItems and getLink and buyItem) then return end

    local r = Scan()
    local kind = r.need
    if not kind then return end

    local level = UnitLevel("player")
    local best, missing, sawAmmo
    for i = 1, (numItems() or 0) do
        local link = getLink(i)
        local id = link and GetInfoInstant(link)
        if id and AmmoKind(id) == kind then
            local price, batch, avail, purchasable, ext = MerchantItemInfo(i)
            if price and purchasable ~= false and not ext and avail ~= 0 then
                sawAmmo = true
                local _, _, _, ilvl, minLevel = GetInfo(link)
                if not minLevel then
                    missing = true
                elseif minLevel <= level then
                    if not best or minLevel > best.minLevel
                       or (minLevel == best.minLevel and (ilvl or 0) > best.ilvl) then
                        best = { index = i, link = link, price = price,
                                 batch = math.max(batch or 1, 1), avail = avail,
                                 minLevel = minLevel, ilvl = ilvl or 0 }
                    end
                end
            end
        end
    end

    if missing and attempt < 3 then
        C_Timer.After(0.5, function() TryAutoBuy(attempt + 1) end)
        return
    end
    if not best then
        if sawAmmo then Say("This vendor has no " .. S[kind]:lower() .. " usable at your level.") end
        return
    end

    -- Room for exactly this ammo item, counted with the vendor item's real stack size
    local itemID = GetInfoInstant(best.link)
    local limit = (maxStack and maxStack(best.index)) or StackSize(itemID) or 200
    local space, spaceBags = SpaceFor(kind, itemID, limit)
    local bagName = (kind == "arrow") and S.quiver or S.pouch

    -- how many?
    local want
    if db.amount == "full" then
        if spaceBags == 0 then
            Say("No matching " .. bagName:lower() .. " equipped - nothing bought.")
            return
        end
        want = space
    else
        if db.amount == "custom" then
            want = tonumber(db.amountCustom) or 0
        else
            want = tonumber(db.amount) or 0
        end
        if db.limitToSpace then
            if spaceBags == 0 then
                Say("No matching " .. bagName:lower() .. " equipped - nothing bought. (Untick the free-space option to buy into your normal bags.)")
                return
            end
            want = math.min(want, space)
        end
    end
    if want <= 0 then
        if db.amount == "full" or db.limitToSpace then
            Say(bagName .. " is full - nothing bought.")
        end
        return
    end

    -- Vendors may sell ammo in stacks ("batch"); price is per batch.
    local batch = best.batch
    local limited = (db.amount == "full") or db.limitToSpace
    local units = math.floor(want / batch)
    if units == 0 then
        if limited then
            Say(("Only %d free space left, but this vendor sells %s in stacks of %d - nothing bought."):format(want, S[kind]:lower(), batch))
            return
        end
        units = 1
    end
    if best.avail and best.avail >= 0 then units = math.min(units, best.avail) end
    if best.price > 0 then
        local affordable = math.floor(GetMoney() / best.price)
        if affordable <= 0 then
            Say("Not enough gold to buy " .. S[kind]:lower() .. ".")
            return
        end
        units = math.min(units, affordable)
    end
    if units <= 0 then
        Say("This vendor has no " .. S[kind]:lower() .. " in stock.")
        return
    end
    want = units * batch
    local unit = best.price / batch   -- price per piece (for the chat summary)

    local chunks, remaining = {}, want
    while remaining > 0 do
        local q = math.min(remaining, limit)
        if batch > 1 then q = math.max(batch, math.floor(q / batch) * batch) end
        chunks[#chunks + 1] = q
        remaining = remaining - q
    end

    buying = true
    local idx, bought = 0, 0
    C_Timer.NewTicker(0.2, function(ticker)
        idx = idx + 1
        local q = chunks[idx]
        if not q or not merchantOpen then
            ticker:Cancel()
            buying = false
            if bought > 0 then
                Say(("Bought %d x %s for %s."):format(bought, best.link, MoneyText(math.floor(bought * unit))))
            end
            return
        end
        buyItem(best.index, q)
        bought = bought + q
    end, #chunks + 1)
end

-- /ha buy : explains what the auto-buy sees at the open vendor
local function DebugMerchant()
    if not merchantOpen then
        Say("Open a vendor window first, then type /ha buy.")
        return
    end
    local numItems = MAPI("GetNumItems", "GetMerchantNumItems")
    local getLink  = MAPI("GetItemLink", "GetMerchantItemLink")
    local maxStack = MAPI("GetItemMaxStack", "GetMerchantItemMaxStack")
    if not (numItems and getLink) then Say("Vendor API not available.") return end
    local r = Scan()
    print(("|cffffd100%s buy debug:|r need=%s space=%d spaceBags=%d money=%d level=%d amount=%s limit=%s"):format(
        ADDON_TITLE, tostring(r.need), r.space, r.spaceBags, GetMoney(), UnitLevel("player"),
        tostring(db.amount), tostring(db.limitToSpace)))
    for i = 1, (numItems() or 0) do
        local link = getLink(i)
        local id = link and GetInfoInstant(link)
        local kind = id and AmmoKind(id)
        if kind then
            local price, batch, avail, purchasable, ext = MerchantItemInfo(i)
            local _, _, _, ilvl, minLevel = GetInfo(link)
            print(("%d: %s kind=%s minLevel=%s ilvl=%s price=%s batch=%s avail=%s purchasable=%s ext=%s maxStack=%s"):format(
                i, tostring(link), kind, tostring(minLevel), tostring(ilvl), tostring(price), tostring(batch),
                tostring(avail), tostring(purchasable), tostring(ext), tostring(maxStack and maxStack(i))))
            local ms = (maxStack and maxStack(i)) or StackSize(id)
            local sp, sb = SpaceFor(kind, id, ms)
            print(("   room for this item: %d (in %d matching bag(s))"):format(sp, sb))
        end
    end
end

----------------------------------------------------------------------
-- Options (Options -> AddOns, with sub pages)
----------------------------------------------------------------------
local settingsCategory, mainPanel
local panels = {}

local function NewPanel(name)
    local panel = CreateFrame("Frame")
    panel.name = name
    panel.refreshers = {}
    panel:SetScript("OnShow", function(self)
        for _, fn in ipairs(self.refreshers) do fn() end
    end)
    panels[#panels + 1] = panel
    return panel
end

local function AddRefresh(panel, fn)
    panel.refreshers[#panel.refreshers + 1] = fn
end

local function MakeTitle(panel, text)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", 16, -16)
    fs:SetText(text)
    return fs
end

local function MakeHeader(panel, y, text)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", 16, y)
    fs:SetText(text)
    return fs
end

local function MakeLabel(panel, x, y, text)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(text)
    return fs
end

local function MakeNote(panel, x, y, text)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetWidth(540)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function MakeCheckbox(panel, y, text, get, set)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", 14, y)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetText(text)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    AddRefresh(panel, function() cb:SetChecked(get()) end)
    return cb, fs
end

local function MakeSlider(panel, y, label, minV, maxV, step, fmt, get, set, mult)
    local function Round(v) return math.floor(v / step + 0.5) * step end
    local function Show(v) return fmt:format(v * (mult or 1)) end

    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", 20, y)
    fs:SetText(label)

    -- Preferred: Blizzard's own slider (same look as Master Volume / Music)
    local M = MinimalSliderWithSteppersMixin
    if M and M.Label and M.Event and CreateMinimalSliderFormatter then
        local ok, s = pcall(CreateFrame, "Frame", nil, panel, "MinimalSliderWithSteppersTemplate")
        if ok and s and s.Init and s.RegisterCallback then
            local steps = math.floor((maxV - minV) / step + 0.5)
            local formatters = {}
            formatters[M.Label.Right] = CreateMinimalSliderFormatter(M.Label.Right, Show)
            s:SetPoint("TOPLEFT", 20, y - 22)
            s:SetWidth(300)
            s.silent = true
            local okInit = pcall(s.Init, s, get(), minV, maxV, steps, formatters)
            if okInit then
                s:RegisterCallback(M.Event.OnValueChanged, function(_, v)
                    if s.silent then return end
                    set(Round(v))
                end, s)
                s.silent = false
                AddRefresh(panel, function()
                    s.silent = true
                    pcall(s.Init, s, get(), minV, maxV, steps, formatters)
                    s.silent = false
                end)
                return s
            end
            s:Hide()
        end
    end

    -- Fallback: simple slider with the value shown in the label
    local s = CreateFrame("Slider", nil, panel)
    s:SetPoint("TOPLEFT", 20, y - 24)
    s:SetSize(220, 16)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    track:SetColorTexture(0.35, 0.35, 0.35, 0.9)

    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local thumb = s:GetThumbTexture()
    if thumb then thumb:SetSize(20, 20) end

    local function SetLabel(v) fs:SetText(label .. ": " .. Show(v)) end
    s:SetScript("OnValueChanged", function(self, v)
        v = Round(v)
        SetLabel(v)
        if self.silent then return end
        set(v)
    end)
    AddRefresh(panel, function()
        s.silent = true
        s:SetValue(get())
        s.silent = false
        SetLabel(get())
    end)
    return s
end

local function MakeButton(panel, x, y, w, text, onClick)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", x, y)
    b:SetSize(w, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- Simple scrollable list picker (used where the modern dropdown does not exist,
-- e.g. Classic clients). Works for long lists such as fonts and sounds.
local PICKER_ROWS = 15
local picker

local function ClosePicker()
    if picker then
        picker:Hide()
        picker.catcher:Hide()
    end
end

local function OpenPicker(anchor, items, get, set)
    if not picker then
        local tmpl = BackdropTemplateMixin and "BackdropTemplate" or nil
        picker = CreateFrame("Frame", "HunterAmmoPicker", UIParent, tmpl)
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker:SetFrameLevel(50)
        picker:EnableMouse(true)
        picker:EnableMouseWheel(true)
        if picker.SetBackdrop then
            picker:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            picker:SetBackdropColor(0, 0, 0, 0.95)
        end

        -- invisible full-screen button: clicking anywhere else closes the list
        picker.catcher = CreateFrame("Button", nil, UIParent)
        picker.catcher:SetAllPoints(UIParent)
        picker.catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        picker.catcher:SetFrameLevel(40)
        picker.catcher:SetScript("OnClick", ClosePicker)
        picker.catcher:Hide()

        picker.rows = {}
        for i = 1, PICKER_ROWS do
            local b = CreateFrame("Button", nil, picker)
            b:SetSize(284, 20)
            b:SetPoint("TOPLEFT", 8, -6 - (i - 1) * 20)
            b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
            b.item = false
            b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 6, 0)
            b.text:SetJustifyH("LEFT")
            b:SetScript("OnClick", function(self)
                if self.item then
                    picker.onSelect(self.item.value)
                    ClosePicker()
                end
            end)
            picker.rows[i] = b
        end

        picker.hint = picker:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        picker.hint:SetPoint("BOTTOMLEFT", 12, 6)

        function picker:Refresh()
            local cur = self.get()
            for i, b in ipairs(self.rows) do
                local it = self.items[self.offset + i]
                b.item = it or false
                if it then
                    b.text:SetText(it.label)
                    if it.value == cur then b.text:SetTextColor(1, 0.82, 0) else b.text:SetTextColor(1, 1, 1) end
                    b:Show()
                else
                    b:Hide()
                end
            end
        end

        picker:SetScript("OnMouseWheel", function(self, delta)
            self.offset = math.max(0, math.min(self.maxOffset, self.offset - delta * 3))
            self:Refresh()
        end)
    end

    picker.items, picker.get, picker.onSelect = items, get, set
    picker.maxOffset = math.max(0, #items - PICKER_ROWS)
    picker.offset = 0
    local cur = get()
    for i, it in ipairs(items) do
        if it.value == cur then
            picker.offset = math.max(0, math.min(picker.maxOffset, i - 4))
            break
        end
    end
    local shown = math.min(#items, PICKER_ROWS)
    local scroll = #items > PICKER_ROWS
    picker:SetSize(300, shown * 20 + 12 + (scroll and 16 or 0))
    picker.hint:SetText(scroll and ("Mouse wheel: scroll (" .. #items .. " entries)") or "")
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    picker.catcher:Show()
    picker:Show()
    picker:Refresh()
end

-- Dropdown (modern menu if available, otherwise a button that opens the list picker).
-- "list" is a table of {value,label} or a function returning one (evaluated when opened).
local function ListOf(list)
    if type(list) == "function" then return list() end
    return list
end

local function MakeDropdown(panel, x, y, width, list, get, set)
    local dd
    local ok, d = pcall(CreateFrame, "DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    if ok and d and d.SetupMenu then
        dd = d
        dd:SetPoint("TOPLEFT", x, y)
        dd:SetWidth(width)
        dd:SetupMenu(function(_, root)
            local items = ListOf(list)
            if #items > 14 and root.SetScrollMode then root:SetScrollMode(320) end
            for _, o in ipairs(items) do
                root:CreateRadio(o.label,
                    function() return get() == o.value end,
                    function() set(o.value) end,
                    o.value)
            end
        end)
        AddRefresh(panel, function()
            if dd.GenerateMenu then dd:GenerateMenu() end
        end)
    else
        dd = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        dd:SetPoint("TOPLEFT", x, y)
        dd:SetSize(width, 24)
        local function LabelFor(v)
            for _, o in ipairs(ListOf(list)) do
                if o.value == v then return o.label end
            end
            return tostring(v)
        end
        local function Refresh() dd:SetText(LabelFor(get()) .. "  v") end
        dd:SetScript("OnClick", function(self)
            OpenPicker(self, ListOf(list), get, function(v) set(v); Refresh() end)
        end)
        AddRefresh(panel, Refresh)
    end
    return dd
end

local function MakeNumberBox(panel, x, y, w, get, set)
    local tmpl = BackdropTemplateMixin and "BackdropTemplate" or nil
    local eb = CreateFrame("EditBox", nil, panel, tmpl)
    eb:SetPoint("TOPLEFT", x, y)
    eb:SetSize(w, 24)
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(5)
    eb:SetFontObject("ChatFontNormal")
    eb:SetTextInsets(6, 6, 0, 0)
    if eb.SetBackdrop then
        eb:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        eb:SetBackdropColor(0, 0, 0, 0.7)
    end
    local function Commit(self)
        local v = tonumber(self:GetText())
        if v and v >= 1 then set(v) else self:SetText(tostring(get())) end
    end
    eb:SetScript("OnEnterPressed", function(self) Commit(self); self:ClearFocus() end)
    eb:SetScript("OnEditFocusLost", Commit)
    eb:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(get()))
        self:ClearFocus()
    end)
    AddRefresh(panel, function() eb:SetText(tostring(get())) end)
    return eb
end

-- Page 1: Display ------------------------------------------------------
local function BuildDisplayPanel()
    local panel = NewPanel(ADDON_TITLE)

    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetSize(56, 56)
    logo:SetPoint("TOPLEFT", 16, -12)
    logo:SetTexture(ICON_PATH)

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", logo, "RIGHT", 12, 0)
    title:SetText(ADDON_TITLE)

    MakeHeader(panel, -84, "Display")
    MakeCheckbox(panel, -102, "Show minimap button",
        function() return db.showMinimap end,
        function(v) db.showMinimap = v; ApplyMinimap() end)
    MakeCheckbox(panel, -130, "Show bar",
        function() return db.showBar end,
        function(v) db.showBar = v; ApplyBar() end)
    MakeCheckbox(panel, -158, "Lock bar position",
        function() return db.lockBar end,
        function(v) db.lockBar = v end)
    MakeCheckbox(panel, -186, "Show ammo icon",
        function() return db.showIcon end,
        function(v) db.showIcon = v; Update(); ApplyBar() end)
    MakeCheckbox(panel, -214, "Show ammo type (Arrows / Bullets)",
        function() return db.showLabel end,
        function(v) db.showLabel = v; Update() end)
    MakeNote(panel, 20, -242, "Icon and type apply to the bar and to the Broker / Bazooka text. With both off, only the number is shown.")
    MakeSlider(panel, -282, "Bar size", 0.5, 2, 0.05, "%.0f%%",
        function() return db.barScale end,
        function(v) if math.abs(v - db.barScale) > 0.001 then SetBarScale(v) end end,
        100)
    return panel
end

-- Page 2: Low ammo warning ---------------------------------------------
local THRESHOLDS = {
    { value = 200,      label = "200" },
    { value = 400,      label = "400" },
    { value = 600,      label = "600" },
    { value = "custom", label = "Custom amount" },
}
local WHERES = {
    { value = "chat",   label = "Chat" },
    { value = "screen", label = "Center of screen" },
    { value = "both",   label = "Chat and screen" },
}

local function SoundList()
    local list = { { value = GAME_SOUND, label = GAME_SOUND } }
    if LSM then
        for _, name in ipairs(LSM:List("sound")) do
            if name ~= "None" then list[#list + 1] = { value = name, label = name } end
        end
    end
    return list
end

local function FontList()
    local list = { { value = "default", label = "Default (game font)" } }
    if LSM then
        for _, name in ipairs(LSM:List("font")) do
            list[#list + 1] = { value = name, label = name }
        end
    end
    return list
end

local function BuildWarningPanel()
    local panel = NewPanel("Low Ammo Warning")
    MakeTitle(panel, "Low Ammo Warning")

    local controls, soundControls = {}, {}
    local eb
    local function SetOn(list, on)
        for _, c in ipairs(list) do
            if c.SetEnabled then c:SetEnabled(on) end
            c:SetAlpha(on and 1 or 0.5)
        end
    end
    local function UpdateControls()
        local on = db.warnEnabled
        SetOn(controls, on)
        SetOn(soundControls, on and db.warnSoundEnabled)
        if eb then
            local e = on and db.warnThreshold == "custom"
            if eb.SetEnabled then eb:SetEnabled(e) end
            eb:SetAlpha(e and 1 or 0.5)
        end
    end

    MakeCheckbox(panel, -50, "Warn me when ammo is running low",
        function() return db.warnEnabled end,
        function(v) db.warnEnabled = v; ResetWarnState(); UpdateControls() end)

    controls[#controls + 1] = MakeLabel(panel, 20, -92, "Warn when ammo drops to:")
    controls[#controls + 1] = MakeDropdown(panel, 20, -112, 170, THRESHOLDS,
        function() return db.warnThreshold end,
        function(v) db.warnThreshold = v; ResetWarnState(); UpdateControls() end)
    eb = MakeNumberBox(panel, 206, -112, 80,
        function() return db.warnCustom end,
        function(v) db.warnCustom = v; ResetWarnState() end)

    controls[#controls + 1] = MakeLabel(panel, 20, -156, "Show message in:")
    controls[#controls + 1] = MakeDropdown(panel, 20, -176, 220, WHERES,
        function() return db.warnWhere end,
        function(v) db.warnWhere = v end)

    controls[#controls + 1] = MakeHeader(panel, -222, "Sound")
    local cbSound, cbSoundText = MakeCheckbox(panel, -240, "Play a sound with the warning",
        function() return db.warnSoundEnabled end,
        function(v) db.warnSoundEnabled = v; UpdateControls() end)
    controls[#controls + 1] = cbSound
    controls[#controls + 1] = cbSoundText

    soundControls[#soundControls + 1] = MakeLabel(panel, 20, -276, "Sound:")
    soundControls[#soundControls + 1] = MakeDropdown(panel, 20, -296, 270, SoundList,
        function() return db.warnSound end,
        function(v) db.warnSound = v; PlayWarnSound() end)
    soundControls[#soundControls + 1] = MakeButton(panel, 302, -296, 70, "Play", PlayWarnSound)
    MakeNote(panel, 20, -330, "The list is filled by LibSharedMedia, just like in WeakAuras: sounds from addons such as SharedMedia or BigWigs show up here automatically.")

    controls[#controls + 1] = MakeButton(panel, 20, -376, 120, "Test message", TestWarning)
    MakeNote(panel, 20, -410, "The warning appears once when your ammo drops to the chosen amount, and again after you refill above it. Font, size and position of the on-screen message are on the 'Screen Message' page.")

    AddRefresh(panel, UpdateControls)
    return panel
end

-- Page 3: Screen message -------------------------------------------------
local function BuildScreenPanel()
    local panel = NewPanel("Screen Message")
    MakeTitle(panel, "Screen Message")

    MakeLabel(panel, 20, -54, "Font:")
    MakeDropdown(panel, 20, -74, 280, FontList,
        function() return db.warnFont end,
        function(v) db.warnFont = v; PreviewWarnText() end)

    MakeSlider(panel, -122, "Message size", 12, 72, 1, "%d",
        function() return db.warnSize end,
        function(v) db.warnSize = v; PreviewWarnText() end)

    MakeButton(panel, 20, -184, 120, "Test message", TestWarning)
    local moveBtn
    moveBtn = MakeButton(panel, 150, -184, 150, "Move message", function()
        SetWarnMoveMode(not warnMoveMode)
        moveBtn:SetText(warnMoveMode and "Lock position" or "Move message")
    end)
    MakeNote(panel, 20, -220, "Changing font or size shows a short preview. 'Move message' shows a green box on screen: drag it where you want the message, then click 'Lock position'. Where the message is shown (chat, screen or both) is set on the 'Low Ammo Warning' page.")

    AddRefresh(panel, function()
        moveBtn:SetText(warnMoveMode and "Lock position" or "Move message")
    end)
    panel:SetScript("OnHide", function()
        SetWarnMoveMode(false)
        moveBtn:SetText("Move message")
    end)
    return panel
end

-- Page 4: Auto-buy -------------------------------------------------------
local function BuildAutoBuyPanel()
    local panel = NewPanel("Auto-Buy")
    MakeTitle(panel, "Auto-Buy")

    local controls = {}
    local eb
    local function UpdateAuto()
        local on = db.autoBuy
        for _, c in ipairs(controls) do
            if c.SetEnabled then c:SetEnabled(on) end
            c:SetAlpha(on and 1 or 0.5)
        end
        if eb then
            local e = on and db.amount == "custom"
            if eb.SetEnabled then eb:SetEnabled(e) end
            eb:SetAlpha(e and 1 or 0.5)
        end
    end

    MakeCheckbox(panel, -50, "Auto-buy ammo at vendors",
        function() return db.autoBuy end,
        function(v) db.autoBuy = v; UpdateAuto() end)
    MakeNote(panel, 20, -78, "When a vendor window opens, buy the best ammo your ranged weapon and level allow.")

    controls[#controls + 1] = MakeLabel(panel, 20, -108, "Amount to buy:")
    controls[#controls + 1] = MakeDropdown(panel, 20, -128, 220, AMOUNTS,
        function() return db.amount end,
        function(v) db.amount = v; UpdateAuto() end)
    eb = MakeNumberBox(panel, 252, -128, 80,
        function() return db.amountCustom end,
        function(v) db.amountCustom = v end)

    local cbLimit, cbLimitText = MakeCheckbox(panel, -166,
        "Only buy while the quiver / ammo pouch has free space",
        function() return db.limitToSpace end,
        function(v) db.limitToSpace = v end)
    controls[#controls + 1] = cbLimit
    controls[#controls + 1] = cbLimitText
    MakeNote(panel, 20, -194, "Never buys more than fits. Uncheck to always buy the full amount, even if the bag is full.")

    AddRefresh(panel, UpdateAuto)
    return panel
end

local function BuildOptions()
    local main   = BuildDisplayPanel()
    mainPanel = main
    local warn   = BuildWarningPanel()
    local screen = BuildScreenPanel()
    local buy    = BuildAutoBuyPanel()
    local subs = { warn, screen, buy }

    if Settings and Settings.RegisterCanvasLayoutCategory then
        settingsCategory = Settings.RegisterCanvasLayoutCategory(main, main.name)
        Settings.RegisterAddOnCategory(settingsCategory)
        for _, p in ipairs(subs) do
            if Settings.RegisterCanvasLayoutSubcategory then
                Settings.RegisterCanvasLayoutSubcategory(settingsCategory, p, p.name)
            else
                Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(p, p.name))
            end
        end
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(main)
        for _, p in ipairs(subs) do
            p.parent = main.name
            InterfaceOptions_AddCategory(p)
        end
    end
end

function RefreshOptions()
    for _, p in ipairs(panels) do
        if p:IsShown() then
            for _, fn in ipairs(p.refreshers) do fn() end
        end
    end
end

function OpenOptions()
    if Settings and Settings.OpenToCategory and settingsCategory then
        local id = (settingsCategory.GetID and settingsCategory:GetID()) or settingsCategory.ID
        pcall(Settings.OpenToCategory, id)
    elseif InterfaceOptionsFrame_OpenToCategory and mainPanel then
        -- older clients: has to be called twice to open the right page
        InterfaceOptionsFrame_OpenToCategory(mainPanel)
        InterfaceOptionsFrame_OpenToCategory(mainPanel)
    end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(self, event, unit)
    if event == "PLAYER_LOGIN" then
        -- a character's class never changes, so check once; non-Hunters get nothing
        if select(2, UnitClass("player")) ~= "HUNTER" then
            self:UnregisterAllEvents()
            self:SetScript("OnEvent", nil)
            SlashCmdList["HUNTERAMMO"] = nil
            return
        end

        HunterAmmoDB = HunterAmmoDB or {}
        db = HunterAmmoDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end

        LSM = LibStub and LibStub:GetLibrary("LibSharedMedia-3.0", true)
        CreateBar()
        CreateWarnFrame()
        CreateMinimapButton()
        BuildOptions()
        ApplyBar()
        ApplyMinimap()

        local ldb = LibStub and LibStub:GetLibrary("LibDataBroker-1.1", true)
        if ldb then
            dataobj = ldb:NewDataObject(ADDON_TITLE, {
                type = "data source",
                label = S.ammo,
                text = "...",
                icon = ICON_ARROW,
                OnTooltipShow = OnTooltip,
                OnClick = function() OpenOptions() end,
            })
        end

        self:RegisterEvent("BAG_UPDATE_DELAYED")
        self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("UNIT_INVENTORY_CHANGED")
        self:RegisterEvent("MERCHANT_SHOW")
        self:RegisterEvent("MERCHANT_CLOSED")
        Update()
    elseif event == "MERCHANT_SHOW" then
        merchantOpen = true
        if C_Timer and C_Timer.After then C_Timer.After(0.3, function() TryAutoBuy(1) end) end
    elseif event == "MERCHANT_CLOSED" then
        merchantOpen = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        StartWarnGrace(5)
        if C_Timer and C_Timer.After then C_Timer.After(5.5, QueueUpdate) end
        QueueUpdate()
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if unit == "player" then QueueUpdate() end
    else
        QueueUpdate()
    end
end)

----------------------------------------------------------------------
-- Slash commands: /ha (or /hammo) opens options; "bar", "test", "buy", "debug"
----------------------------------------------------------------------
SLASH_HUNTERAMMO1 = "/ha"
SLASH_HUNTERAMMO2 = "/hammo"
SlashCmdList["HUNTERAMMO"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "debug" then
        print("|cffffd100" .. ADDON_TITLE .. " debug:|r")
        for bag = 1, (NUM_BAG_SLOTS or 4) do
            local inv = BagInvSlot(bag)
            local id = GetInventoryItemID("player", inv)
            local c, s
            if id then c, s = ClassOf(id) end
            print(("bag %d: inv=%s item=%s name=%s class=%s sub=%s family=%s kind=%s"):format(
                bag, tostring(inv), tostring(id), tostring(id and GetInfo(id)),
                tostring(c), tostring(s), tostring(BagFamily(bag)), tostring((BagKind(bag)))))
        end
    elseif msg == "bar" then
        ToggleBar()
    elseif msg == "test" then
        TestWarning()
    elseif msg == "buy" then
        DebugMerchant()
    else
        OpenOptions()
    end
end
