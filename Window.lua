-- The roll window: a title you can drag, with one card per item below it.

local _, ns = ...;

local DEFAULT_POSITION = { point = "TOP", x = 0, y = -180 };
local WIDTH = 300;
local PAD = 8;
local ICON = 36;
local BUTTON_HEIGHT = 22;
local BAR_HEIGHT = 10;
local CARD_GAP = 4;
local ROW_HEIGHT = 15;
local ICON_BORDER = 2;
local TITLE_HEIGHT = 16;

local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar";

local CHOICES = {
    { key = "need", label = NEED or "Need", color = "ff40c040",
      icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up" },
    { key = "greed", label = GREED or "Greed", color = "ffffd100",
      icon = "Interface\\Buttons\\UI-GroupLoot-Coin-Up" },
    { key = "de", label = ROLL_DISENCHANT or "Disenchant", color = "ffa335ee",
      icon = "Interface\\Buttons\\UI-GroupLoot-DE-Up",
      fallbackIcon = "Interface\\Icons\\INV_Enchant_Disenchant" },
    { key = "pass", label = PASS or "Pass", color = "ff9d9d9d",
      icon = "Interface\\Buttons\\UI-GroupLoot-Pass-Up" },
};

local BUTTON_ICON = 16;

local function Colored(color, text)
    return "|c" .. color .. text .. "|r";
end

local function ClassColored(name, class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class];
    if color then
        local hex = color.colorStr
            or string.format("ff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255);
        return Colored(hex, name);
    end
    return name;
end

-- The item's rarity colour. Clients differ in where they keep it, so each
-- place is tried in turn, and the colour code in the item link last.
local function ItemColor(roll)
    local quality = roll.quality;
    if quality then
        if C_Item and C_Item.GetItemQualityColor then
            local ok, r, g, b = pcall(C_Item.GetItemQualityColor, quality);
            if ok and type(r) == "number" then
                return r, g, b;
            end
        end
        if GetItemQualityColor then
            local ok, r, g, b = pcall(GetItemQualityColor, quality);
            if ok and type(r) == "number" then
                return r, g, b;
            end
        end
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality];
        if color and color.r then
            return color.r, color.g, color.b;
        end
    end
    local hex = roll.link and roll.link:match("^|c%x%x(%x%x%x%x%x%x)");
    if hex then
        return tonumber(hex:sub(1, 2), 16) / 255,
            tonumber(hex:sub(3, 4), 16) / 255,
            tonumber(hex:sub(5, 6), 16) / 255;
    end
    return 1, 1, 1;
end

----------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------

local window = CreateFrame("Frame", "ZartockLootRollsFrame", UIParent);
window:SetSize(WIDTH, TITLE_HEIGHT);
window:SetClampedToScreen(true);
window:SetMovable(true);
window:SetFrameStrata("HIGH");
window:Hide();

local titleBar = CreateFrame("Frame", nil, window);
titleBar:SetPoint("TOPLEFT");
titleBar:SetPoint("TOPRIGHT");
titleBar:SetHeight(TITLE_HEIGHT);
titleBar:EnableMouse(true);
titleBar:RegisterForDrag("LeftButton");

local titleBg = titleBar:CreateTexture(nil, "BACKGROUND");
titleBg:SetAllPoints();
titleBg:SetColorTexture(0, 0, 0, 0.7);

local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall");
title:SetPoint("LEFT", 6, 0);
title:SetText("Loot rolls");

function ns.ApplyPosition()
    local pos = ns.db.position or DEFAULT_POSITION;
    window:ClearAllPoints();
    window:SetPoint(pos.point, UIParent, pos.point, pos.x, pos.y);
end

titleBar:SetScript("OnDragStart", function()
    window:StartMoving();
end);
titleBar:SetScript("OnDragStop", function()
    window:StopMovingOrSizing();
    -- Saved by the top edge, so the window grows downwards from where it
    -- was put.
    local left, top = window:GetLeft(), window:GetTop();
    local uiTop = UIParent:GetTop();
    ns.db.position = { point = "TOPLEFT", x = left, y = top - uiTop };
    ns.ApplyPosition();
end);

----------------------------------------------------------------------------
-- Cards
----------------------------------------------------------------------------

local cards = {};

local function ShowItemTooltip(icon)
    local roll = icon:GetParent().roll;
    if not roll then
        return;
    end
    GameTooltip:SetOwner(icon, "ANCHOR_RIGHT");
    if not roll.preview and not roll.ended and GameTooltip.SetLootRollItem then
        GameTooltip:SetLootRollItem(roll.id);
    elseif roll.link then
        GameTooltip:SetHyperlink(roll.link);
    else
        GameTooltip:SetText(roll.name or "?");
    end
    GameTooltip:Show();
end

local function CreateCard()
    local card = CreateFrame("Frame", nil, window);
    card:SetWidth(WIDTH);

    card.bg = card:CreateTexture(nil, "BACKGROUND");
    card.bg:SetAllPoints();
    card.bg:SetColorTexture(0.05, 0.05, 0.05, 0.85);

    -- A thin strip in the item's quality colour down the left edge.
    card.stripe = card:CreateTexture(nil, "BORDER");
    card.stripe:SetPoint("TOPLEFT");
    card.stripe:SetPoint("BOTTOMLEFT");
    card.stripe:SetWidth(3);

    card.icon = CreateFrame("Button", nil, card);
    card.icon:SetSize(ICON, ICON);
    card.icon:SetPoint("TOPLEFT", PAD, -PAD);
    -- The border is a quality-coloured square just behind the icon.
    card.icon.border = card.icon:CreateTexture(nil, "BACKGROUND");
    card.icon.border:SetAllPoints();
    card.icon.texture = card.icon:CreateTexture(nil, "ARTWORK");
    card.icon.texture:SetPoint("TOPLEFT", ICON_BORDER, -ICON_BORDER);
    card.icon.texture:SetPoint("BOTTOMRIGHT", -ICON_BORDER, ICON_BORDER);
    card.icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92);
    card.icon.count = card.icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal");
    card.icon.count:SetPoint("BOTTOMRIGHT", -2, 2);
    card.icon:SetScript("OnEnter", ShowItemTooltip);
    card.icon:SetScript("OnLeave", GameTooltip_Hide);
    card.icon:SetScript("OnClick", function(self)
        local roll = self:GetParent().roll;
        if roll and roll.link then
            HandleModifiedItemClick(roll.link);
        end
    end);

    card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton");
    card.close:SetSize(22, 22);
    card.close:SetPoint("TOPRIGHT", 2, 2);
    card.close:SetScript("OnClick", function(self)
        local roll = self:GetParent().roll;
        if roll then
            ns.RemoveRoll(roll.id);
        end
    end);

    card.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 6, -2);
    card.name:SetPoint("RIGHT", -22, 0);
    card.name:SetJustifyH("LEFT");
    card.name:SetWordWrap(false);

    card.bar = CreateFrame("StatusBar", nil, card);
    card.bar:SetPoint("BOTTOMLEFT", card.icon, "BOTTOMRIGHT", 6, 2);
    card.bar:SetPoint("RIGHT", -PAD, 0);
    card.bar:SetHeight(BAR_HEIGHT);
    card.bar:SetStatusBarTexture(BAR_TEXTURE);
    card.bar:SetMinMaxValues(0, 1);
    card.bar.bg = card.bar:CreateTexture(nil, "BACKGROUND");
    card.bar.bg:SetAllPoints();
    card.bar.bg:SetColorTexture(0, 0, 0, 0.6);
    card.bar.text = card.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    card.bar.text:SetPoint("CENTER", 0, 1);

    card.buttons = {};
    for _, choice in ipairs(CHOICES) do
        local button = CreateFrame("Button", nil, card, "UIPanelButtonTemplate");
        button:SetHeight(BUTTON_HEIGHT);
        button:SetText(choice.label);
        button.choice = choice.key;

        -- The icon sits left of the label, and the pair is centred together.
        local label = button:GetFontString();
        label:ClearAllPoints();
        label:SetPoint("CENTER", (BUTTON_ICON + 2) / 2, 0);
        button.icon = button:CreateTexture(nil, "OVERLAY");
        button.icon:SetSize(BUTTON_ICON, BUTTON_ICON);
        button.icon:SetPoint("RIGHT", label, "LEFT", -2, 0);
        -- Newer clients return false for a texture file that doesn't exist.
        if button.icon:SetTexture(choice.icon) == false and choice.fallbackIcon then
            button.icon:SetTexture(choice.fallbackIcon);
        end
        button:SetScript("OnClick", function(self)
            local roll = self:GetParent().roll;
            if roll then
                ns.Choose(roll.id, self.choice);
            end
        end);
        card.buttons[choice.key] = button;
    end

    card.result = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    card.result:SetJustifyH("LEFT");

    card.rows = {};

    return card;
end

local function GetPlayerRow(card, i)
    local row = card.rows[i];
    if row then
        return row;
    end
    row = CreateFrame("Frame", nil, card);
    row:SetSize(WIDTH - 2 * PAD, ROW_HEIGHT);

    -- Lights up the winner's row.
    row.highlight = row:CreateTexture(nil, "BACKGROUND");
    row.highlight:SetAllPoints();
    row.highlight:SetColorTexture(1, 0.82, 0, 0.15);

    row.mark = row:CreateTexture(nil, "ARTWORK");
    row.mark:SetSize(12, 12);
    row.mark:SetPoint("LEFT", 1, 0);
    row.mark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready");

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    row.name:SetPoint("LEFT", 16, 0);
    row.name:SetWidth(150);
    row.name:SetJustifyH("LEFT");
    row.name:SetWordWrap(false);

    row.roll = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    row.roll:SetPoint("RIGHT", -4, 0);
    row.roll:SetJustifyH("RIGHT");

    row.choice = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    row.choice:SetPoint("LEFT", row.name, "RIGHT", 4, 0);
    row.choice:SetPoint("RIGHT", row.roll, "LEFT", -4, 0);
    row.choice:SetJustifyH("LEFT");
    row.choice:SetWordWrap(false);

    card.rows[i] = row;
    return row;
end

local CHOICE_RANK = {};
for i, choice in ipairs(CHOICES) do
    CHOICE_RANK[choice.key] = i;
end

-- Winner first, then by choice (Need, Greed, Disenchant, Pass, can't loot,
-- waiting), then highest roll, then name.
local function SortedPlayers(roll)
    local list = {};
    for _, name in ipairs(roll.playerOrder) do
        local rec = roll.players[name];
        local rank;
        if rec.cantLoot then
            rank = #CHOICES + 1;
        else
            rank = CHOICE_RANK[rec.choice] or #CHOICES + 2;
        end
        if name == roll.winner then
            rank = 0;
        end
        table.insert(list, { rec = rec, rank = rank });
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then
            return a.rank < b.rank;
        end
        if (a.rec.roll or -1) ~= (b.rec.roll or -1) then
            return (a.rec.roll or -1) > (b.rec.roll or -1);
        end
        return (a.rec.display or a.rec.name) < (b.rec.display or b.rec.name);
    end);
    return list;
end

local CHOICE_BY_KEY = {};
for _, choice in ipairs(CHOICES) do
    CHOICE_BY_KEY[choice.key] = choice;
end

local function ChoiceText(roll, rec)
    if rec.cantLoot then
        return Colored("ff9d9d9d", "Can't loot");
    end
    local choice = CHOICE_BY_KEY[rec.choice];
    if choice then
        return Colored(choice.color, choice.label);
    end
    if roll.restored then
        -- They may have picked before our /reload.
        return Colored("ff808080", "Unknown");
    end
    return Colored("ff808080", roll.ended and "No answer" or "Waiting");
end

-- Fills the result line and one row per player, starting y pixels down the
-- card, and returns where the next thing goes.
local function FillPlayers(card, roll, y)
    local result;
    if roll.winner then
        local rec = roll.players[roll.winner];
        result = "Won by " .. ClassColored(rec and rec.display or roll.winner, rec and rec.class);
    elseif roll.allPassed then
        result = Colored("ff9d9d9d", "Everyone passed");
    end
    card.result:SetShown(result ~= nil);
    if result then
        card.result:ClearAllPoints();
        card.result:SetPoint("TOPLEFT", PAD, -y);
        card.result:SetText(result);
        y = y + ROW_HEIGHT + 2;
    end

    local players = SortedPlayers(roll);
    for i, entry in ipairs(players) do
        local rec = entry.rec;
        local row = GetPlayerRow(card, i);
        local isWinner = rec.name == roll.winner;
        row:ClearAllPoints();
        row:SetPoint("TOPLEFT", PAD, -y);
        row.highlight:SetShown(isWinner);
        row.mark:SetShown(isWinner);
        row.name:SetText(ClassColored(rec.display or rec.name, rec.class));
        row.choice:SetText(ChoiceText(roll, rec));
        row.roll:SetText(rec.roll or "");
        row:Show();
        y = y + ROW_HEIGHT;
    end
    for i = #players + 1, #card.rows do
        card.rows[i]:Hide();
    end
    return y;
end

local function UpdateBar(card)
    local roll = card.roll;
    if roll.ended then
        card.bar:SetValue(0);
        card.bar.text:SetText(roll.finishedAt and "" or "Waiting for result");
        return;
    end
    local left = math.max(0, roll.endsAt - GetTime());
    card.bar:SetValue(left / roll.duration);
    card.bar.text:SetText(string.format("%d", math.ceil(left)));
    local fraction = left / roll.duration;
    card.bar:SetStatusBarColor(1 - fraction, 0.2 + 0.6 * fraction, 0.1);
end

-- Fills a card and returns its height.
local function FillCard(card, roll)
    card.roll = roll;

    local r, g, b = ItemColor(roll);
    card.stripe:SetColorTexture(r, g, b, 1);
    card.icon.border:SetColorTexture(r, g, b, 1);
    card.name:SetText(roll.name or "?");
    card.name:SetTextColor(r, g, b);
    card.icon.texture:SetTexture(roll.texture or "Interface\\Icons\\INV_Misc_QuestionMark");
    card.icon.count:SetText((roll.count or 1) > 1 and roll.count or "");

    -- Closing a card is only offered once nothing is lost by it.
    card.close:SetShown(roll.ended or roll.myChoice ~= nil);
    UpdateBar(card);

    local y = PAD + ICON + 6;

    local showButtons = not roll.ended and not roll.myChoice;
    local visible = {};
    for _, choice in ipairs(CHOICES) do
        local button = card.buttons[choice.key];
        local show = showButtons and (choice.key ~= "de" or roll.canDisenchant);
        button:SetShown(show);
        if show then
            table.insert(visible, button);
            if choice.key == "need" then
                button:SetEnabled(roll.canNeed);
            elseif choice.key == "greed" then
                button:SetEnabled(roll.canGreed);
            end
            button.icon:SetDesaturated(not button:IsEnabled());
        end
    end
    if #visible > 0 then
        local gap = 4;
        local width = (WIDTH - 2 * PAD - gap * (#visible - 1)) / #visible;
        for i, button in ipairs(visible) do
            button:SetWidth(width);
            button:ClearAllPoints();
            button:SetPoint("TOPLEFT", PAD + (i - 1) * (width + gap), -y);
        end
        y = y + BUTTON_HEIGHT + 6;
    end

    y = FillPlayers(card, roll, y) + PAD;

    card:SetHeight(y);
    card:Show();
    return y;
end

function ns.Refresh()
    -- Cards sit side by side, oldest on the left; the window is as tall as
    -- the tallest one.
    local top = TITLE_HEIGHT + 2;
    local count = 0;
    local tallest = 0;
    for _, id in ipairs(ns.order) do
        local roll = ns.rolls[id];
        count = count + 1;
        local card = cards[count] or CreateCard();
        cards[count] = card;
        card:ClearAllPoints();
        card:SetPoint("TOPLEFT", (count - 1) * (WIDTH + CARD_GAP), -top);
        tallest = math.max(tallest, FillCard(card, roll));
    end
    for i = count + 1, #cards do
        cards[i]:Hide();
        cards[i].roll = nil;
    end

    if count == 0 then
        window:Hide();
        return;
    end
    title:SetText(count == 1 and "Loot roll" or string.format("Loot rolls (%d)", count));
    window:SetSize(count * WIDTH + (count - 1) * CARD_GAP, top + tallest);
    window:Show();
end

local sinceUpdate = 0;
window:SetScript("OnUpdate", function(_, elapsed)
    sinceUpdate = sinceUpdate + elapsed;
    if sinceUpdate < 0.1 then
        return;
    end
    sinceUpdate = 0;
    for _, card in ipairs(cards) do
        if card:IsShown() and card.roll then
            UpdateBar(card);
        end
    end
end);

----------------------------------------------------------------------------
-- The default roll frames
----------------------------------------------------------------------------

local function HideIfWanted(frame)
    if ns.db.hideBlizzard then
        frame:Hide();
    end
end

function ns.InitWindow()
    ns.ApplyPosition();
    -- The game's holder for its roll frames catches clicks across its whole
    -- area. With its roll frames hidden it can stay on screen, empty, and
    -- stop right-click drags there from turning the camera. The roll frames
    -- take their own clicks, so the holder doesn't need to.
    if GroupLootContainer then
        GroupLootContainer:EnableMouse(false);
    end
    for i = 1, NUM_GROUP_LOOT_FRAMES or 4 do
        local frame = _G["GroupLootFrame" .. i];
        if frame then
            frame:HookScript("OnShow", HideIfWanted);
        end
    end
end
