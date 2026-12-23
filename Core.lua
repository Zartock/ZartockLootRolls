-- Zartock Loot Rolls
--
-- Replaces the default Need/Greed/Pass frames with one window that lists
-- every item being rolled on, with buttons to roll and, under each item,
-- what everyone else in the group picked and rolled.
--
-- The game only tells addons about other people's choices through loot
-- chat messages ("Alice has selected Need for: [item]"), so those are read
-- and matched to the open rolls by item link. When two copies of the same
-- item are up at once, chat can't tell them apart; a choice then goes to
-- the oldest copy that has no choice from that person yet. The player's own
-- choices don't need the guess: the roll calls are hooked and name the roll.

local ADDON_NAME, ns = ...;

local KEEP_AFTER_RESULT = 5;    -- seconds a finished roll stays in the window
local KEEP_AFTER_END = 30;      -- same, when the roll closed but chat named no winner

local ROLL_TYPES = { pass = 0, need = 1, greed = 2, de = 3 };
local CHOICE_BY_TYPE = {};
for choice, rollType in pairs(ROLL_TYPES) do
    CHOICE_BY_TYPE[rollType] = choice;
end

ns.rolls = {};      -- by rollID
ns.order = {};      -- rollIDs, oldest first

local myName;

function ns.Print(msg)
    print("|cff33ff99Loot Rolls|r: " .. msg);
end

local function ItemKey(link)
    return link and link:match("|H(item:[^|]+)|h");
end

-- Characters here have a first and a last name. Unit names only give the
-- first one ("Zartock") while roll results in chat give both ("Zartock
-- Yso"), so players are keyed by the first name and the full name is kept
-- for display. Returns the key and the full name.
local function PlainName(name)
    if not name or name == "" then
        return nil;
    end
    name = name:match("|Hplayer:[^|]*|h%[?([^%]|]+)%]?|h") or name;
    name = Ambiguate(strtrim(name), "none");
    if name == "" then
        return nil;
    end
    return name:match("^%S+"), name;
end

-- Our own full name, once chat has shown it.
local myFullName;

local function ForEachGroupUnit(callback)
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            callback("raid" .. i);
        end
    else
        callback("player");
        for i = 1, GetNumSubgroupMembers() do
            callback("party" .. i);
        end
    end
end

local function GetPlayer(roll, name, class, fullName)
    local rec = roll.players[name];
    if not rec then
        rec = { name = name, display = name == myName and myFullName or name };
        roll.players[name] = rec;
        table.insert(roll.playerOrder, name);
    end
    if fullName and #fullName > #rec.display then
        rec.display = fullName;
        if name == myName then
            myFullName = fullName;
        end
    end
    if class then
        rec.class = class;
    elseif not rec.class then
        local _, unitClass = UnitClass(name);
        rec.class = unitClass;
    end
    return rec;
end

local function AddRoll(roll)
    ns.rolls[roll.id] = roll;
    table.insert(ns.order, roll.id);
end

function ns.RemoveRoll(rollID)
    ns.rolls[rollID] = nil;
    for i, id in ipairs(ns.order) do
        if id == rollID then
            table.remove(ns.order, i);
            break;
        end
    end
    ns.Refresh();
end

----------------------------------------------------------------------------
-- Rolls
----------------------------------------------------------------------------

local function StartRoll(rollID, rollTime)
    local old = ns.rolls[rollID];
    if old then
        if not old.ended then
            return;
        end
        -- A finished roll that is only still on display; its ID is in use again.
        ns.RemoveRoll(rollID);
    end
    local texture, name, count, quality, bindOnPickUp, canNeed, canGreed, canDisenchant = GetLootRollItemInfo(rollID);
    local link = GetLootRollItemLink(rollID);
    local duration = (rollTime or 60000) / 1000;

    local roll = {
        id = rollID,
        link = link,
        key = ItemKey(link),
        texture = texture,
        name = name,
        count = count or 1,
        quality = quality,
        bindOnPickUp = bindOnPickUp,
        -- Older clients don't return these; everyone could need and greed then.
        canNeed = canNeed ~= false,
        canGreed = canGreed ~= false,
        canDisenchant = canDisenchant == true,
        duration = duration,
        endsAt = GetTime() + duration,
        players = {},
        playerOrder = {},
    };

    -- Everyone in the group starts as "waiting", so people who haven't
    -- picked yet show up too.
    ForEachGroupUnit(function(unit)
        local unitName, fullName = PlainName(GetUnitName(unit, true));
        if unitName then
            local _, class = UnitClass(unit);
            GetPlayer(roll, unitName, class, fullName);
        end
    end);
    GetPlayer(roll, myName);

    AddRoll(roll);
    ns.Refresh();
end

-- Rolls that were already going when the UI loaded: the game doesn't announce
-- those again after a /reload, but it can list them.
local function RestoreRolls()
    if not GetActiveLootRollIDs or not GetLootRollTimeLeft then
        return;
    end
    for _, rollID in ipairs(GetActiveLootRollIDs() or {}) do
        local left = GetLootRollTimeLeft(rollID) or 0;
        if left > 0 and not ns.rolls[rollID] then
            StartRoll(rollID, left);
            local roll = ns.rolls[rollID];
            -- What others picked before the reload can't be looked up.
            roll.restored = true;
            -- The timer bar continues from where it was instead of starting full.
            local total = C_Loot and C_Loot.GetLootRollDuration and C_Loot.GetLootRollDuration(rollID);
            roll.duration = math.max(left, total or 0) / 1000;
        end
    end
    ns.Refresh();
end

-- The roll is over for this client: everyone picked or time ran out.
local function EndRoll(rollID)
    local roll = ns.rolls[rollID];
    if roll and not roll.ended then
        roll.ended = true;
        roll.endedAt = GetTime();
        ns.Refresh();
    end
end

local function Finish(roll)
    roll.ended = true;
    roll.endedAt = roll.endedAt or GetTime();
    roll.finishedAt = GetTime();
end

-- Notes our own choice on the exact roll it was made for. Chat repeats it a
-- moment later; awaitingChat lets that message be matched to this roll and
-- not to another copy of the same item.
local function RecordMyChoice(rollID, rollType)
    local roll = ns.rolls[rollID];
    local choice = CHOICE_BY_TYPE[rollType];
    -- The roll may already count as ended: the game can close it on our side
    -- as soon as we choose.
    if not roll or not choice or roll.myChoice then
        return;
    end
    roll.myChoice = choice;
    roll.awaitingChat = true;
    GetPlayer(roll, myName).choice = choice;
    ns.Refresh();
end

-- Hooked so that choices made in the default roll frames count too.
hooksecurefunc("RollOnLoot", function(rollID, rollType)
    -- Bind-on-pickup items get the game's usual "are you sure" popup first;
    -- accepting it calls ConfirmLootRoll.
    local roll = ns.rolls[rollID];
    if roll and (not roll.bindOnPickUp or rollType == ROLL_TYPES.pass) then
        RecordMyChoice(rollID, rollType);
    elseif roll then
        roll.unconfirmed = rollType;
    end
end);
if ConfirmLootRoll then
    hooksecurefunc("ConfirmLootRoll", RecordMyChoice);
end

function ns.Choose(rollID, choice)
    local roll = ns.rolls[rollID];
    if not roll or roll.ended or roll.myChoice then
        return;
    end
    if roll.preview then
        roll.myChoice = choice;
        GetPlayer(roll, myName).choice = choice;
        ns.Refresh();
    else
        RollOnLoot(rollID, ROLL_TYPES[choice]);
    end
end

----------------------------------------------------------------------------
-- Loot chat
----------------------------------------------------------------------------

-- Global string name, what it means, and whether it's about the player.
local MESSAGES = {
    { "LOOT_ROLL_NEED_SELF", "need", true },
    { "LOOT_ROLL_GREED_SELF", "greed", true },
    { "LOOT_ROLL_DISENCHANT_SELF", "de", true },
    { "LOOT_ROLL_PASSED_SELF", "pass", true },
    { "LOOT_ROLL_PASSED_SELF_AUTO", "autopass", true },
    { "LOOT_ROLL_NEED", "need" },
    { "LOOT_ROLL_GREED", "greed" },
    { "LOOT_ROLL_DISENCHANT", "de" },
    { "LOOT_ROLL_PASSED", "pass" },
    { "LOOT_ROLL_PASSED_AUTO", "autopass" },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE", "autopass" },
    { "LOOT_ROLL_ROLLED_NEED", "rolled" },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "rolled" },
    { "LOOT_ROLL_ROLLED_GREED", "rolled" },
    { "LOOT_ROLL_ROLLED_DE", "rolled" },
    { "LOOT_ROLL_YOU_WON", "won", true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "won", true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "won", true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_DE", "won", true },
    { "LOOT_ROLL_WON", "won" },
    { "LOOT_ROLL_WON_NO_SPAM_NEED", "won" },
    { "LOOT_ROLL_WON_NO_SPAM_GREED", "won" },
    { "LOOT_ROLL_WON_NO_SPAM_DE", "won" },
    { "LOOT_ROLL_ALL_PASSED", "allpassed" },
};

local ROLLED_CHOICE = {
    LOOT_ROLL_ROLLED_NEED = "need",
    LOOT_ROLL_ROLLED_NEED_ROLE_BONUS = "need",
    LOOT_ROLL_ROLLED_GREED = "greed",
    LOOT_ROLL_ROLLED_DE = "de",
};

-- Some clients put a clickable "[Loot]" tag in front of these messages.
local function StripHistoryTag(text)
    return (text:gsub("|HlootHistory:.-|h.-|h:?%s*", ""));
end

-- Turns "%s has selected Need for: %s" into a Lua pattern. Arguments can
-- come in a different order in other languages ("%2$s"), so the captures
-- are later sorted out by what they look like rather than by position.
local function FormatToPattern(fmt)
    fmt = StripHistoryTag(fmt);
    local out = {};
    local i = 1;
    while i <= #fmt do
        local c = fmt:sub(i, i);
        if c == "%" then
            local spec = fmt:match("^%%%d%$[sd]", i) or fmt:match("^%%[sd]", i);
            if spec then
                table.insert(out, spec:sub(-1) == "d" and "(%d+)" or "(.-)");
                i = i + #spec;
            else
                table.insert(out, "%%");
                i = i + (fmt:sub(i + 1, i + 1) == "%" and 2 or 1);
            end
        elseif c:find("[%^%$%(%)%.%[%]%*%+%-%?]") then
            table.insert(out, "%" .. c);
            i = i + 1;
        else
            table.insert(out, c);
            i = i + 1;
        end
    end
    return "^" .. table.concat(out) .. "$";
end

local patterns;

local function BuildPatterns()
    patterns = {};
    for _, def in ipairs(MESSAGES) do
        local fmt = _G[def[1]];
        if type(fmt) == "string" and fmt ~= "" then
            table.insert(patterns, {
                pattern = FormatToPattern(fmt),
                kind = def[2],
                self = def[3],
                choice = ROLLED_CHOICE[def[1]],
                -- How much fixed text it has, so "%s passed on: %s" is tried
                -- after "%s automatically passed on: %s because ...".
                weight = #StripHistoryTag(fmt):gsub("%%%d?%$?[sd]", ""),
            });
        end
    end
    table.sort(patterns, function(a, b)
        return a.weight > b.weight;
    end);
end

local function ParseMessage(msg)
    msg = StripHistoryTag(msg);
    for _, p in ipairs(patterns) do
        local captures = { msg:match(p.pattern) };
        if #captures > 0 then
            local link, number, name;
            for _, cap in ipairs(captures) do
                local capLink = cap:match("|c%x+|Hitem:.-|h.-|h|r") or cap:match("|Hitem:.-|h.-|h");
                if capLink then
                    link = link or capLink;
                elseif cap:match("^%d+$") then
                    number = number or tonumber(cap);
                else
                    name = name or cap;
                end
            end
            if link then
                if p.self then
                    return p, ItemKey(link), number, myName;
                end
                return p, ItemKey(link), number, PlainName(name);
            end
        end
    end
end

-- The oldest unfinished roll for this item that passes the first test; if
-- none does, the second test is tried, and so on.
local function FindRoll(key, ...)
    for i = 1, select("#", ...) do
        local test = select(i, ...);
        for _, id in ipairs(ns.order) do
            local roll = ns.rolls[id];
            if roll.key == key and not roll.finishedAt and not roll.preview and test(roll) then
                return roll;
            end
        end
    end
end

local function AnyRoll()
    return true;
end

-- Whether the game can have a result for this roll. While we still have to
-- pick and there is time left it can't, so a result in chat is about another
-- copy of the item and must not close this one. The few seconds of slack are
-- for results that arrive just before our own timer runs out.
local function CanHaveResult(roll)
    return roll.ended or roll.myChoice ~= nil or GetTime() > roll.endsAt - 3;
end

-- Chat reports a choice of ours. The hooks normally noted it already, on the
-- right roll. If they didn't, it is only used when there is no doubt which
-- copy it is about: a wrong guess takes the buttons off a roll that is still
-- open.
local function OnMyChoiceMessage(key, choice)
    local noted = FindRoll(key, function(r)
        return r.awaitingChat and r.myChoice == choice;
    end);
    if noted then
        noted.awaitingChat = nil;
        return;
    end

    local roll = FindRoll(key, function(r)
        return not r.myChoice and CHOICE_BY_TYPE[r.unconfirmed] == choice;
    end);
    if not roll then
        local copies = 0;
        for _, id in ipairs(ns.order) do
            if ns.rolls[id].key == key then
                copies = copies + 1;
            end
        end
        roll = copies == 1 and FindRoll(key, AnyRoll);
    end
    if roll and not roll.myChoice then
        roll.myChoice = choice;
        GetPlayer(roll, myName).choice = choice;
    end
end

local function OnLootMessage(msg)
    if not patterns or type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then
        return;
    end
    local p, key, number, name, fullName = ParseMessage(msg);
    if not p or not key then
        return;
    end
    local kind = p.kind;

    if kind == "allpassed" then
        local roll = FindRoll(key, function(r)
            return r.myChoice == "pass";
        end, CanHaveResult);
        if roll then
            roll.allPassed = true;
            Finish(roll);
        end
    elseif not name then
        return;
    elseif kind == "won" then
        local roll = FindRoll(key, function(r)
            local rec = r.players[name];
            return CanHaveResult(r) and number and rec and rec.roll == number;
        end, CanHaveResult);
        if roll then
            local rec = GetPlayer(roll, name, nil, fullName);
            rec.roll = rec.roll or number;
            roll.winner = name;
            Finish(roll);
        end
    elseif kind == "rolled" then
        local roll = FindRoll(key, function(r)
            local rec = r.players[name];
            return CanHaveResult(r) and rec and rec.choice == p.choice and not rec.roll;
        end, function(r)
            local rec = r.players[name];
            return CanHaveResult(r) and not (rec and rec.roll);
        end);
        if roll then
            local rec = GetPlayer(roll, name, nil, fullName);
            rec.roll = number;
            rec.choice = rec.choice or p.choice;
        end
    elseif name == myName and kind ~= "autopass" then
        OnMyChoiceMessage(key, kind);
    else
        local roll = FindRoll(key, function(r)
            local rec = r.players[name];
            return not (rec and rec.choice);
        end, AnyRoll);
        if roll then
            local rec = GetPlayer(roll, name, nil, fullName);
            if kind == "autopass" then
                rec.choice = "pass";
                rec.cantLoot = true;
            else
                rec.choice = kind;
            end
            if name == myName then
                roll.myChoice = rec.choice;
            end
        end
    end
    ns.Refresh();
end

----------------------------------------------------------------------------
-- Preview
----------------------------------------------------------------------------

local function PreviewRoll(id, name, quality, texture, players, extra)
    local roll = {
        id = id,
        preview = true,
        name = name,
        quality = quality,
        texture = texture,
        count = 1,
        canNeed = true,
        canGreed = true,
        duration = 60,
        endsAt = GetTime() + 60,
        players = {},
        playerOrder = {},
    };
    for _, p in ipairs(players) do
        local rec = GetPlayer(roll, p[1], p[2]);
        rec.choice, rec.roll, rec.cantLoot = p[3], p[4], p[5];
    end
    for k, v in pairs(extra or {}) do
        roll[k] = v;
    end
    AddRoll(roll);
end

function ns.TogglePreview()
    local had = false;
    for i = #ns.order, 1, -1 do
        local id = ns.order[i];
        if ns.rolls[id].preview then
            ns.rolls[id] = nil;
            table.remove(ns.order, i);
            had = true;
        end
    end
    if had then
        ns.Refresh();
        return false;
    end

    local _, myClass = UnitClass("player");
    PreviewRoll(-1, "Gloves of the Restless Tide", 3, "Interface\\Icons\\INV_Gauntlets_05", {
        { myName, myClass },
        { "Barkskin", "DRUID", "need" },
        { "Holypriest", "PRIEST", "greed" },
        { "Stabbity", "ROGUE", "pass", nil, true },
        { "Tankard", "WARRIOR" },
    });
    PreviewRoll(-2, "Bracers of the Old Watch", 3, "Interface\\Icons\\INV_Bracer_07", {
        { myName, myClass, "greed", 34 },
        { "Barkskin", "DRUID", "need", 87 },
        { "Holypriest", "PRIEST", "need", 42 },
        { "Stabbity", "ROGUE", "pass" },
        { "Tankard", "WARRIOR", "greed", 71 },
    }, { myChoice = "greed", ended = true, endedAt = GetTime(), winner = "Barkskin", keep = true });
    ns.Refresh();
    return true;
end

----------------------------------------------------------------------------
-- Cleanup
----------------------------------------------------------------------------

local function Cleanup()
    local now = GetTime();
    local changed = false;
    for i = #ns.order, 1, -1 do
        local roll = ns.rolls[ns.order[i]];
        if not roll.ended and now > roll.endsAt + 5 then
            -- The game didn't say the roll closed; time is up anyway.
            roll.ended = true;
            roll.endedAt = now;
            changed = true;
        end
        local expired = not roll.keep and (
            (roll.finishedAt and now - roll.finishedAt > KEEP_AFTER_RESULT)
            or (not roll.finishedAt and roll.endedAt and now - roll.endedAt > KEEP_AFTER_END));
        if expired then
            ns.rolls[roll.id] = nil;
            table.remove(ns.order, i);
            changed = true;
        end
    end
    if changed then
        ns.Refresh();
    end
end

----------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------

local events = CreateFrame("Frame");
events:RegisterEvent("ADDON_LOADED");
events:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then
            return;
        end
        ZartockLootRollsDB = ZartockLootRollsDB or {};
        ns.db = ZartockLootRollsDB;
        if ns.db.hideBlizzard == nil then
            ns.db.hideBlizzard = true;
        end
        myName = UnitName("player");
        BuildPatterns();
        ns.InitWindow();
        C_Timer.NewTicker(1, Cleanup);

        self:UnregisterEvent("ADDON_LOADED");
        self:RegisterEvent("PLAYER_ENTERING_WORLD");
        self:RegisterEvent("START_LOOT_ROLL");
        self:RegisterEvent("CANCEL_LOOT_ROLL");
        self:RegisterEvent("CHAT_MSG_LOOT");
    elseif event == "PLAYER_ENTERING_WORLD" then
        RestoreRolls();
    elseif event == "START_LOOT_ROLL" then
        StartRoll(...);
    elseif event == "CANCEL_LOOT_ROLL" then
        EndRoll(...);
    elseif event == "CHAT_MSG_LOOT" then
        OnLootMessage(...);
    end
end);

----------------------------------------------------------------------------
-- Slash command
----------------------------------------------------------------------------

SLASH_ZARTOCKLOOTROLLS1 = "/zlr";
SlashCmdList.ZARTOCKLOOTROLLS = function(msg)
    msg = strlower(strtrim(msg or ""));
    if msg == "reset" then
        ns.db.position = nil;
        ns.ApplyPosition();
        ns.Print("window position reset.");
    elseif msg == "blizzard" then
        ns.db.hideBlizzard = not ns.db.hideBlizzard;
        if ns.db.hideBlizzard then
            ns.Print("the default roll frames are hidden now.");
        else
            ns.Print("the default roll frames show again, next to this window.");
        end
    elseif msg == "test" then
        if ns.TogglePreview() then
            ns.Print("showing two sample rolls. Drag the window by its title, then type /zlr test again.");
        end
    else
        ns.Print("/zlr test shows sample rolls, /zlr reset moves the window back, "
            .. "/zlr blizzard turns the default roll frames on or off.");
    end
end;
