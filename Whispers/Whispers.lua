-- Whispers (Turkish interface: "Fısıltılar"): Knight Online style private message windows.
--
-- Every whisper, incoming or outgoing, goes to that person's small window; the input box
-- at the bottom whispers back. A minimized window becomes a tab in a strip above the chat
-- box; new messages make the tab blink and show an unread count. Battle.net whispers take
-- the same path.
--
-- Standalone: needs neither AI Chat (ClaudeChat) nor the WoW AI Bridge app. When AI Chat
-- is loaded, incoming lines get a [Translate] link that hands the line to AI Chat.
--
-- Saved data: WhispersDB (account-wide settings and shared conversations), WhispersCharDB
-- (per character: open/minimized window states, positions, the tab strip, and per-character
-- conversations when shared history is off). Lua 5.1 allows 200 locals per file and 60
-- upvalues per function, so features live in tables: PM (people, windows, presence), Strip
-- (tab strip), Alert (sound, toast), Chat (chat frame filter), Tr (AI Chat translation),
-- Copy (text/URL copy and note popups), Menu (player actions menu), Opt (settings window),
-- List (conversation list), UI (look and helpers).
--
-- Interface text: the English text is the key. L"..." returns the Turkish text from
-- Locale_tr.lua when the interface is Turkish.

local ADDON_NAME, ns = ...

local HISTORY = 100 -- lines kept per person
local MAX_PEOPLE = 60 -- beyond this, the oldest unpinned closed conversations are dropped at login
local SOUND_GAP = 5 -- seconds: no repeated sound for messages in a row from one person
local TOAST_TIME = 6 -- seconds
local TR_WAIT = 120 -- seconds to wait for a translation
local DEFAULT_ALPHA = 55 -- % opacity of an unfocused window while the mouse is away
local WIN_W, WIN_H, MIN_W, MIN_H = 320, 260, 220, 150
local PAD_X, PAD_Y, GAP, SIDE = 8, 5, 4, 4 -- bubble padding, space between bubbles, side margin
local TAB_H, TABS_PER_ROW = 22, 6
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = { 0.85, 0.47, 0.34 }
local STATUS_COLOR = {
  online = { 0.2, 0.82, 0.48 },
  away = { 1, 0.75, 0.24 },
  offline = { 0.45, 0.45, 0.5 },
}
local LINK_COLOR = "|cff6fb6ff"
local BN_COLOR = "|cff82c5ff"
local NAME_COLOR = "|cffffb88c"

-- WhispersDB (settings + shared people), WhispersCharDB (per-character states + people)
local DB, CDB
local PM = {
  windows = {}, live = {}, liveID = {}, info = {}, seen = {}, guild = {},
  combatHidden = {}, count = 0, orderSeq = 0, events = {},
}
local UI = {}
local Font = { messages = {} }
local Strip = { tabs = {} }
local Alert = { at = {} }
local Chat = {}
local Tr = {
  wait = {}, -- short name -> asked translation (older AI Chat: matched by the printed name)
  byID = {}, -- chat line ID -> the same asked translation
  ids = setmetatable({}, { __mode = "k" }), -- line -> chat line ID (this session only)
  busy = setmetatable({}, { __mode = "k" }), -- line -> time the translation was asked
  done = setmetatable({}, { __mode = "k" }), -- line -> translated
}
local Copy = {}
local Menu = { rows = {} }
local Opt = { tab = "general", tabButtons = {} }
local List = { rows = {}, ROW_H = 40 }
local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded

-- Language: DB.lang nil = auto (Turkish when the client is trTR or WoWTR, the Turkish
-- patch, is loaded; English otherwise), "tr" or "en". Decided on first use, after the saved
-- variables are loaded, so L is never called at file level.
local L
do
  local TR = ns.TR or {}
  local current
  function UI.autoLang()
    if (GetLocale and GetLocale() == "trTR") or (isLoaded and isLoaded("WoWTR")) then
      return "tr"
    end
    return "en"
  end
  function UI.lang()
    if not current then
      local want = WhispersDB and WhispersDB.lang
      current = (want == "tr" or want == "en") and want or UI.autoLang()
    end
    return current
  end
  function L(text)
    if UI.lang() == "tr" then
      return TR[text] or text
    end
    return text
  end
end -- language

---------------------------------------------------------------------------
-- Look: AI Chat's flat theme (plain fill, 1 px border, orange accent)
---------------------------------------------------------------------------

Font.chat = CreateFont("WhispersFont")
Font.small = CreateFont("WhispersSmallFont")
Font.title = CreateFont("WhispersTitleFont")
Font.button = CreateFont("WhispersButtonFont")
Font.buttonHi = CreateFont("WhispersButtonFontHighlight")

-- Installed on disk (enabled or not).
function UI.installed(name)
  local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
  if not info then
    return false
  end
  local ok, found, _, _, _, reason = pcall(info, name)
  return ok and found ~= nil and reason ~= "MISSING"
end

-- WoW's default fonts lack ğ, ş and ı. Order: the Turkish font AI Chat copies at install,
-- WoWTR's own copy, the Noto Sans that ships with this addon (OFL), the game's chat font.
function UI.fontPaths()
  if not UI.paths then
    local base, _, flags = ChatFontNormal:GetFont()
    local paths = {}
    if UI.installed("ClaudeChat") then
      paths[#paths + 1] = "Interface\\AddOns\\ClaudeChat\\Fonts\\frizquadrata_tr.ttf"
    end
    if UI.installed("WoWTR") then
      paths[#paths + 1] = "Interface\\AddOns\\WoWTR\\Assets\\Fonts\\frizquadrata_tr.ttf"
    end
    paths[#paths + 1] = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\NotoSans-Regular.ttf"
    paths[#paths + 1] = base
    UI.paths, UI.flags = paths, flags or ""
  end
  return UI.paths
end

function UI.applyFont(object, size)
  for _, path in ipairs(UI.fontPaths()) do
    if object:SetFont(path, size, UI.flags) ~= false and object:GetFont() then
      return
    end
  end
end

function UI.setupFonts()
  UI.applyFont(Font.chat, DB.fontSize)
  UI.applyFont(Font.small, math.max(9, DB.fontSize - 2))
  Font.small:SetTextColor(0.6, 0.6, 0.6)
  UI.applyFont(Font.title, 13)
  Font.title:SetTextColor(1, 1, 1)
  UI.applyFont(Font.button, 12)
  Font.button:SetTextColor(1, 0.82, 0)
  UI.applyFont(Font.buttonHi, 12)
  Font.buttonHi:SetTextColor(1, 1, 1)
end

-- A message frame does not redraw its lines when its font object changes: one font object
-- per size, and the window is redrawn when the size changes.
function UI.messageFont()
  local size = DB.fontSize
  local f = Font.messages[size]
  if not f then
    f = CreateFont("WhispersMessageFont" .. size)
    Font.messages[size] = f
  end
  UI.applyFont(f, size)
  return f
end

function UI.backdrop(f, alpha)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(0.06, 0.06, 0.07, alpha)
    f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.7)
  end
end

-- Dark box with a grey border (input fields, check boxes).
function UI.box(parent, w, h)
  local box = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  box:SetSize(w, h)
  if box.SetBackdrop then
    box:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    box:SetBackdropColor(0.03, 0.03, 0.04, 0.9)
    box:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
  else
    box.SetBackdropBorderColor = function() end
  end
  return box
end

-- Flat button that turns orange on hover, like AI Chat's.
function UI.button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetSize(width, 20)
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    b:SetBackdropColor(0.14, 0.14, 0.16, 0.95)
    b:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
  local pushed = b:CreateTexture(nil, "ARTWORK")
  pushed:SetPoint("TOPLEFT", 1, -1)
  pushed:SetPoint("BOTTOMRIGHT", -1, 1)
  pushed:SetColorTexture(0, 0, 0, 0.35)
  b:SetPushedTexture(pushed)
  local label = b:CreateFontString(nil, "OVERLAY")
  label:SetPoint("CENTER")
  b:SetFontString(label)
  b:SetNormalFontObject(Font.button)
  b:SetHighlightFontObject(Font.buttonHi)
  b:SetPushedTextOffset(0, -1)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

-- Single-line input on a flat box; the border turns orange while it has focus.
function UI.input(parent)
  local bg = UI.box(parent, 10, 22)
  bg:EnableMouse(true)
  local edit = CreateFrame("EditBox", nil, bg)
  edit:SetPoint("TOPLEFT", 6, -2)
  edit:SetPoint("BOTTOMRIGHT", -4, 2)
  edit:SetFontObject(Font.chat)
  edit:SetAutoFocus(false)
  edit:EnableMouse(true)
  edit:SetMaxLetters(255)
  edit:SetHistoryLines(30)
  edit:SetAltArrowKeyMode(false)
  bg:SetScript("OnMouseDown", function()
    edit:SetFocus()
  end)
  edit:HookScript("OnEditFocusGained", function()
    bg:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
  end)
  edit:HookScript("OnEditFocusLost", function()
    bg:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
  end)
  edit.bg = bg
  return edit
end

-- Small draggable panel; its position is kept in DB[posKey]. Escape closes it.
function UI.panel(name, w, h, posKey, point)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  local pos = DB[posKey]
  if type(pos) == "table" and pos[1] then
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    f:SetPoint(point[1], UIParent, point[2], point[3], point[4])
  end
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self:SetUserPlaced(false)
    local p, _, rel, x, y = self:GetPoint(1)
    DB[posKey] = { p, rel, x, y }
  end)
  UI.backdrop(f, 0.92)
  f.title = f:CreateFontString(nil, "OVERLAY")
  f.title:SetFontObject(Font.buttonHi)
  f.title:SetPoint("TOPLEFT", 12, -11)
  f.title:SetJustifyH("LEFT")
  f.close = UI.button(f, "x", 22, function()
    f:Hide()
  end)
  f.close:SetPoint("TOPRIGHT", -6, -6)
  tinsert(UISpecialFrames, name)
  return f
end

-- Hover help in our own frame: GameTooltip's font has no Turkish letters without WoWTR.
function UI.hint(owner, text)
  local h = UI.hintFrame
  if not h then
    h = CreateFrame("Frame", "WhispersHint", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    h:SetFrameStrata("TOOLTIP")
    UI.backdrop(h, 0.95)
    h.text = h:CreateFontString(nil, "OVERLAY")
    h.text:SetFontObject(Font.chat)
    h.text:SetPoint("TOPLEFT", 8, -8)
    h.text:SetWidth(234)
    h.text:SetJustifyH("LEFT")
    UI.hintFrame = h
  end
  h.text:SetText(text)
  h:SetSize(250, h.text:GetStringHeight() + 16)
  h:ClearAllPoints()
  h:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 4)
  h:Show()
end

function UI.unhint()
  if UI.hintFrame then
    UI.hintFrame:Hide()
  end
end

function UI.hover(widget, text)
  widget:HookScript("OnEnter", function(self)
    UI.hint(self, text)
  end)
  widget:HookScript("OnLeave", UI.unhint)
end

-- Plain text: strips color codes, unwraps links, strips textures, unescapes ||.
function UI.plain(text)
  text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
  return (text:gsub("|T.-|t", ""):gsub("||", "|"))
end

-- Plain text (no color codes, links or textures) cut to n characters, UTF-8 safe.
function UI.preview(text, n)
  text = UI.plain(text)
  local count, i, len = 0, 1, #text
  while i <= len do
    count = count + 1
    if count > n then
      return text:sub(1, i - 1) .. "..."
    end
    local c = text:byte(i)
    i = i + ((c >= 240 and 4) or (c >= 224 and 3) or (c >= 192 and 2) or 1)
  end
  return text
end

function UI.linkifySegment(seg)
  return (seg:gsub("[^%s|]+", function(tok)
    local lead, rest = tok:match("^([%(%[<\"']*)(.-)$")
    local rlow = rest:lower()
    if not (rlow:find("^https?://") or rlow:find("^www%.") or rlow:find("^discord%.gg/") or rlow:find("^discord%.com/invite/")) then
      return tok
    end
    local url, tail = rest:match("^(.-)([.,;:!?)%]>]*)$")
    local ulow = url:lower()
    if ulow:match("^https?://%S") or ulow:match("^www%.%S") or ulow:match("^discord%.gg/%S") or ulow:match("^discord%.com/invite/%S") then
      return lead .. LINK_COLOR .. "|Hwhispers:url:" .. url .. "|h" .. url .. "|h|r" .. tail
    end
    return tok
  end))
end

-- Wraps bare URLs and Discord invites into clickable whispers:url links while keeping
-- existing |H...|h...|h and |T...|t spans untouched.
function UI.linkify(text)
  if type(text) ~= "string" or text == "" then
    return text or ""
  end
  local low = text:lower()
  if not (low:find("http://", 1, true) or low:find("https://", 1, true)
    or low:find("www.", 1, true) or low:find("discord.gg/", 1, true)
    or low:find("discord.com/invite/", 1, true)) then
    return text
  end
  local out, pos, len = {}, 1, #text
  while pos <= len do
    local h1, h2 = text:find("|H.-|h.-|h", pos)
    local t1, t2 = text:find("|T.-|t", pos)
    local s1, s2 = h1, h2
    if t1 and (not s1 or t1 < s1) then
      s1, s2 = t1, t2
    end
    if not s1 then
      out[#out + 1] = UI.linkifySegment(text:sub(pos))
      break
    end
    if s1 > pos then
      out[#out + 1] = UI.linkifySegment(text:sub(pos, s1 - 1))
    end
    out[#out + 1] = text:sub(s1, s2)
    pos = s2 + 1
  end
  return table.concat(out)
end

-- For search: lower case, and Turkish letters as their plain Latin pair, so "yardim"
-- finds "Yardım" (people often type without Turkish letters).
UI.FOLD = {
  ["ç"] = "c", ["Ç"] = "c", ["ğ"] = "g", ["Ğ"] = "g", ["ı"] = "i", ["İ"] = "i",
  ["ö"] = "o", ["Ö"] = "o", ["ş"] = "s", ["Ş"] = "s", ["ü"] = "u", ["Ü"] = "u",
}

function UI.fold(text)
  text = tostring(text or ""):lower()
  for from, to in pairs(UI.FOLD) do
    text = text:gsub(from, to)
  end
  return text
end

-- In newer clients some chat values are "secret" during combat: they cannot be compared
-- or read by addons. Such messages are left to the normal chat.
function UI.secret(...)
  if not issecretvalue then
    return false
  end
  for i = 1, select("#", ...) do
    if issecretvalue((select(i, ...))) then
      return true
    end
  end
  return false
end

function UI.say(text)
  local f = DEFAULT_CHAT_FRAME or ChatFrame1
  if f then
    f:AddMessage("|cffd97757" .. L"Whispers" .. ":|r " .. text)
  end
end

---------------------------------------------------------------------------
-- People, per-character states, and presence
--
-- Store (WhispersDB.people when sharedHistory is on, else WhispersCharDB.people):
--   people[key] = { key, name (to whisper), display, class, bn, tag, pinned, note,
--     lines = { { t = time, d = kind, m = text, by = char } }, last }
-- Per-character states:
--   WhispersCharDB.states[key] = { state = "open" | "min" | nil, unread = 0,
--     pos = { point, relPoint, x, y, w, h } }
-- Line kinds: i incoming, o outgoing, s notice (AFK, offline), t translation.
-- Battle.net names (|K...|k) and IDs change between sessions: the saved key is the
-- BattleTag; the live name and ID are kept only in PM.live and PM.liveID.
---------------------------------------------------------------------------

function PM.store()
  return (DB.sharedHistory ~= false) and DB.people or CDB.people
end

function PM.get(key)
  return key and PM.store()[key]
end

function PM.stateOf(key)
  return key and CDB and CDB.states and CDB.states[key]
end

function PM.ensureState(key)
  local st = CDB.states[key]
  if type(st) ~= "table" then
    st = { unread = 0 }
    CDB.states[key] = st
  elseif type(st.unread) ~= "number" then
    st.unread = 0
  end
  return st
end

function PM.openState(key)
  local st = PM.stateOf(key)
  return st and st.state
end

function PM.unreadOf(key)
  local st = PM.stateOf(key)
  return (st and tonumber(st.unread)) or 0
end

-- Name without our own realm (cross-realm names keep theirs).
function PM.short(name)
  local ok, short = pcall(Ambiguate or tostring, name, "none")
  if ok and type(short) == "string" and short ~= "" then
    return short
  end
  return name
end

function PM.myName()
  if type(UnitName) ~= "function" then
    return nil
  end
  local ok, name = pcall(UnitName, "player")
  if not ok or type(name) ~= "string" or UI.secret(name) then
    return nil
  end
  name = strtrim(PM.short(name))
  if name == "" or (type(UNKNOWNOBJECT) == "string" and name == UNKNOWNOBJECT) then
    return nil
  end
  return name
end

function PM.charKey(name)
  return "c:" .. PM.short(name):lower()
end

-- canonical: the name comes from the server (an event), so its spelling wins over a name
-- typed by the player (/pm thrall).
function PM.person(name, guid, canonical)
  if type(name) ~= "string" then
    return
  end
  name = strtrim(name)
  if name == "" then
    return
  end
  local short = PM.short(name)
  local key = "c:" .. short:lower()
  local store = PM.store()
  local p = store[key]
  if not p then
    p = { key = key, lines = {}, name = name, display = short }
    store[key] = p
  elseif canonical then
    p.name, p.display = name, short
  end
  if guid and type(GetPlayerInfoByGUID) == "function" then
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    if ok and type(class) == "string" then
      p.class = class
    end
  end
  return p
end

function PM.bnInfo(id)
  if C_BattleNet and type(C_BattleNet.GetAccountInfoByID) == "function" then
    local ok, info = pcall(C_BattleNet.GetAccountInfoByID, id)
    if ok and type(info) == "table" then
      return info.battleTag, info.accountName, info
    end
  end
  if type(BNGetFriendInfoByID) == "function" then
    local ok, _, account, tag = pcall(BNGetFriendInfoByID, id)
    if ok and type(tag) == "string" then
      return tag, account
    end
  end
end

function PM.bnKey(id)
  local tag = PM.bnInfo(id)
  return "bn:" .. (tag and tag:lower() or tostring(id))
end

function PM.bnPerson(id, liveName)
  id = tonumber(id)
  if not id then
    return
  end
  local tag, account = PM.bnInfo(id)
  local key = "bn:" .. (tag and tag:lower() or tostring(id))
  local store = PM.store()
  local p = store[key]
  if not p then
    p = { key = key, lines = {} }
    store[key] = p
  end
  p.bn, p.tag = true, tag or p.tag
  p.display = (tag and tag:match("^[^#]+")) or p.display or "Battle.net"
  PM.live[key] = account or liveName
  PM.liveID[key] = id
  return p
end

-- Battle.net ID for sending: this session's, or found by BattleTag in the friend list.
function PM.bnSendID(p)
  local id = PM.liveID[p.key]
  if id or not p.tag then
    return id
  end
  local count = (type(BNGetNumFriends) == "function" and BNGetNumFriends()) or 0
  for i = 1, count do
    local info = C_BattleNet and type(C_BattleNet.GetFriendAccountInfo) == "function" and C_BattleNet.GetFriendAccountInfo(i)
    if type(info) == "table" and info.battleTag == p.tag then
      PM.liveID[p.key] = info.bnetAccountID
      return info.bnetAccountID
    end
  end
end

-- Existing person for a chat event, without creating one.
function PM.lookup(event, author, bnID)
  local store = PM.store()
  if event:find("BN_", 1, true) then
    return bnID and store[PM.bnKey(bnID)]
  end
  return type(author) == "string" and store[PM.charKey(author)]
end

function PM.shortName(p)
  return p.display or p.name or "?"
end

function PM.nonEmpty(s)
  return (type(s) == "string" and s ~= "") and s or nil
end

function PM.inGroup(u)
  if type(u) ~= "string" or u == "" then
    return false
  end
  if type(UnitInParty) == "function" then
    local ok, v = pcall(UnitInParty, u)
    if ok and (v == true or type(v) == "number") then
      return true
    end
  end
  if type(UnitInRaid) == "function" then
    local ok, v = pcall(UnitInRaid, u)
    if ok and (v == true or type(v) == "number") then
      return true
    end
  end
  return false
end

function PM.friendInfo(p)
  if not (C_FriendList and type(C_FriendList.GetFriendInfo) == "function") then
    return nil
  end
  local ok, fi = pcall(C_FriendList.GetFriendInfo, p.name)
  if not (ok and type(fi) == "table" and (fi.name or fi.connected ~= nil)) and p.display and p.display ~= p.name then
    ok, fi = pcall(C_FriendList.GetFriendInfo, p.display)
  end
  if ok and type(fi) == "table" and (fi.name or fi.connected ~= nil) then
    return fi
  end
  return nil
end

function PM.isFriend(p, guid)
  if not p or p.bn then
    return false
  end
  if guid and guid ~= "" and C_FriendList and type(C_FriendList.IsFriend) == "function" then
    local ok, v = pcall(C_FriendList.IsFriend, guid)
    if ok and v == true then
      return true
    end
  end
  return PM.friendInfo(p) ~= nil
end

function PM.isGuild(p, guid)
  if not p or p.bn then
    return false
  end
  if PM.guild[PM.shortName(p):lower()] then
    return true
  end
  if type(IsGuildMember) == "function" then
    for _, arg in ipairs({ guid, p.name, p.display }) do
      if type(arg) == "string" and arg ~= "" then
        local ok, v = pcall(IsGuildMember, arg)
        if ok and v == true then
          return true
        end
      end
    end
  end
  return false
end

function PM.isKnown(p, guid)
  if not p then
    return false
  end
  if p.bn or p.pinned then
    return true
  end
  for _, l in ipairs(p.lines) do
    if l.d == "o" then
      return true
    end
  end
  if PM.isFriend(p, guid) or PM.isGuild(p, guid) then
    return true
  end
  return PM.inGroup(p.name) or PM.inGroup(p.display)
end

function PM.scanGuild()
  wipe(PM.guild)
  if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then
    return
  end
  local ok, count = pcall(GetNumGuildMembers)
  count = ok and tonumber(count) or 0
  if count <= 0 then
    return
  end
  local guildName
  if type(GetGuildInfo) == "function" then
    local gOk, gName = pcall(GetGuildInfo, "player")
    guildName = gOk and PM.nonEmpty(gName) or nil
  end
  for i = 1, count do
    local rOk, name, _, _, level, classDisp, zone, _, _, isOnline, st, classFile = pcall(GetGuildRosterInfo, i)
    if rOk and type(name) == "string" and name ~= "" then
      local short = PM.short(name):lower()
      PM.guild[short] = {
        status = isOnline and ((st == 1 or st == 2) and "away" or "online") or "offline",
        level = tonumber(level),
        className = PM.nonEmpty(classDisp),
        classFile = PM.nonEmpty(classFile),
        zone = isOnline and PM.nonEmpty(zone) or nil,
        guild = guildName,
      }
    end
  end
end

function PM.presence(p)
  local info = PM.info[p.key]
  if not info then
    info = {}
    PM.info[p.key] = info
  end
  if p.bn then
    local id = PM.bnSendID(p)
    local _, _, acct = nil, nil, nil
    if id then
      _, _, acct = PM.bnInfo(id)
    end
    info.guild = nil
    local g = type(acct) == "table" and type(acct.gameAccountInfo) == "table" and acct.gameAccountInfo or nil
    if g then
      info.gameAccountID = g.gameAccountID
      if g.isOnline then
        info.status = (acct.isAFK or acct.isDND or g.isGameAFK or g.isGameBusy) and "away" or "online"
        local lv = tonumber(g.characterLevel)
        info.level = (lv and lv > 0) and lv or nil
        info.className = PM.nonEmpty(g.className)
        local client = PM.nonEmpty(g.clientProgram)
        local area = PM.nonEmpty(g.areaName)
        local rich = PM.nonEmpty(g.richPresence)
        if client == "WoW" or (not client and area) then
          info.zone = area
          info.game = (not area) and rich or nil
        else
          info.zone = area
          if rich then
            info.game = rich
          elseif client == "App" or client == "BSAp" then
            info.game = "Battle.net"
          else
            info.game = client
          end
        end
      else
        info.status, info.level, info.className, info.zone, info.game, info.gameAccountID = "offline", nil, nil, nil, nil, nil
      end
    else
      info.status = PM.seen[p.key] or "offline"
      info.gameAccountID = nil
    end
    return info
  end

  info.game, info.gameAccountID = nil, nil
  local status
  local fi = PM.friendInfo(p)
  if fi then
    status = fi.connected and ((fi.afk or fi.dnd) and "away" or "online") or "offline"
    local lv = tonumber(fi.level)
    if lv and lv > 0 then
      info.level = lv
    end
    info.className = PM.nonEmpty(fi.className) or info.className
    info.zone = fi.connected and PM.nonEmpty(fi.area) or nil
  end
  local unit = (PM.inGroup(p.name) and p.name) or (PM.inGroup(p.display) and p.display) or nil
  if unit then
    local conn = true
    if type(UnitIsConnected) == "function" then
      local cOk, cVal = pcall(UnitIsConnected, unit)
      if cOk and cVal == false then
        conn = false
      end
    end
    if not conn then
      status = "offline"
    elseif (type(UnitIsAFK) == "function" and UnitIsAFK(unit) == true)
      or (type(UnitIsDND) == "function" and UnitIsDND(unit) == true) then
      status = "away"
    else
      status = "online"
    end
    if type(UnitLevel) == "function" then
      local lOk, lv = pcall(UnitLevel, unit)
      if lOk and type(lv) == "number" and lv > 0 then
        info.level = lv
      end
    end
    if type(UnitClass) == "function" then
      local uOk, cDisp, cFile = pcall(UnitClass, unit)
      if uOk then
        info.className = PM.nonEmpty(cDisp) or info.className
        p.class = p.class or PM.nonEmpty(cFile)
      end
    end
  end
  local gi = PM.guild[PM.shortName(p):lower()]
  if gi then
    info.guild = gi.guild or info.guild
    if gi.level and gi.level > 0 then
      info.level = info.level or gi.level
    end
    info.className = info.className or gi.className
    p.class = p.class or gi.classFile
    status = status or gi.status
    if gi.status ~= "offline" and gi.zone then
      info.zone = info.zone or gi.zone
    end
  end
  info.status = status or PM.seen[p.key] or "offline"
  if info.status == "offline" then
    info.zone = nil
  end
  return info
end

function PM.refreshPresence()
  for key, f in pairs(PM.windows) do
    local p = PM.get(key)
    if p and f:IsShown() then
      PM.title(f, p)
    end
  end
  if Strip.frame and Strip.frame:IsShown() then
    Strip.refresh()
  end
  List.changed()
end

function PM.setNote(p, text)
  text = strtrim(tostring(text or ""))
  p.note = text ~= "" and text or nil
  local f = PM.windows[p.key]
  if f and f:IsShown() then
    PM.title(f, p)
  end
  List.changed()
end

function PM.togglePin(p)
  p.pinned = (not p.pinned) and true or nil
  local f = PM.windows[p.key]
  if f and f:IsShown() then
    PM.title(f, p)
  end
  List.changed()
end

function PM.subText(p, info)
  if p.note and p.note ~= "" then
    return "  |cff8a8a8a" .. p.note .. "|r"
  end
  local sub = info.game or info.zone or (p.bn and "Battle.net") or nil
  if sub and sub ~= "" then
    return "  |cff8a8a8a" .. sub .. "|r"
  end
  return ""
end

function PM.combat()
  return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
end

function PM.nameColor(p)
  if p.bn then
    return BN_COLOR
  end
  local c = p.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class]
  if type(c) == "table" and type(c.r) == "number" then
    return string.format("|cff%02x%02x%02x", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255))
  end
  return NAME_COLOR
end

-- Bubbles like a phone chat: theirs on the left, yours on the right in another color,
-- notices and day changes in the middle.
PM.STYLE = {
  i = { side = "left", bg = { 0.15, 0.16, 0.19, 0.96 }, edge = { 0.3, 0.32, 0.37, 1 }, color = { 0.95, 0.95, 0.95 } },
  bn = { side = "left", bg = { 0.1, 0.17, 0.24, 0.96 }, edge = { 0.2, 0.36, 0.5, 1 }, color = { 0.95, 0.95, 0.95 } },
  o = { side = "right", bg = { 0.4, 0.22, 0.14, 0.96 }, edge = { ACCENT[1], ACCENT[2], ACCENT[3], 0.9 }, color = { 1, 1, 1 } },
  t = { side = "left", bg = { 0.1, 0.11, 0.13, 0.92 }, edge = { 0.24, 0.25, 0.28, 1 }, color = { 0.78, 0.8, 0.84 } },
  s = { side = "center", bg = { 0.1, 0.1, 0.11, 0.85 }, edge = { 0.1, 0.1, 0.11, 0 }, color = { 1, 0.82, 0 }, small = true },
  day = { side = "center", bg = { 0.12, 0.12, 0.14, 0.85 }, edge = { 0.12, 0.12, 0.14, 0 }, color = { 0.65, 0.65, 0.68 }, small = true },
}

function PM.clock(t)
  return date("%H:%M", t)
end

function PM.dayLabel(t)
  local day = date("%Y%m%d", t)
  if day == date("%Y%m%d", time()) then
    return L"Today"
  end
  if day == date("%Y%m%d", time() - 86400) then
    return L"Yesterday"
  end
  return date("%d.%m.%Y", t)
end

-- after: put the new line right after this one (a translation under its original).
-- lineID: the chat line ID of an incoming whisper (for AI Chat's translation; this
-- session only, so it is not saved).
function PM.add(p, d, m, lineID, after)
  local l = { t = time(), d = d, m = tostring(m or ""), by = PM.myName() }
  local lines = p.lines
  local at = #lines + 1
  if after then
    for i = #lines, 1, -1 do
      if lines[i] == after then
        at = i + 1
        break
      end
    end
  end
  table.insert(lines, at, l)
  while #lines > HISTORY do
    table.remove(lines, 1)
  end
  p.last = l.t
  if lineID and d == "i" and l.m:find("%a%a") then
    Tr.ids[l] = lineID
  end
  PM.refresh(p.key, d == "o")
  List.changed()
  return l
end

---------------------------------------------------------------------------
-- Windows: one per person, created on first use and reused after that
---------------------------------------------------------------------------

function PM.place(f, p)
  f:ClearAllPoints()
  local st = PM.stateOf(p.key)
  local pos = st and st.pos
  if type(pos) == "table" and pos[1] then
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    f:SetSize(pos[5] or WIN_W, pos[6] or WIN_H)
    return
  end
  -- First time: a little cascade so new windows do not cover each other exactly.
  local n = 0
  for _, w in pairs(PM.windows) do
    if w:IsShown() then
      n = n + 1
    end
  end
  n = n % 6
  f:SetPoint("CENTER", UIParent, "CENTER", -260 + n * 26, 140 - n * 26)
  f:SetSize(WIN_W, WIN_H)
end

function PM.dropped(f)
  f:StopMovingOrSizing()
  f:SetUserPlaced(false)
  if not f.key or not PM.get(f.key) then
    return
  end
  local point, _, rel, x, y = f:GetPoint(1)
  local st = PM.ensureState(f.key)
  st.pos = {
    point, rel, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5),
    math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5),
  }
end

function PM.updateAlpha(f)
  local idle = tonumber(DB and DB.idleAlpha) or DEFAULT_ALPHA
  if idle >= 100 or f.input:HasFocus() or f._hovered or (f.IsMouseOver and f:IsMouseOver() == true) then
    f:SetAlpha(1)
  else
    f:SetAlpha(idle / 100)
  end
end

function PM.refreshAlphas()
  for _, f in pairs(PM.windows) do
    if f:IsShown() then
      PM.updateAlpha(f)
    end
  end
end

function PM.watchHover(f, w)
  w:HookScript("OnEnter", function()
    f._hovered = true
    PM.updateAlpha(f)
  end)
  w:HookScript("OnLeave", function()
    f._hovered = false
    PM.updateAlpha(f)
  end)
end

function PM.wheel(scroll, delta)
  local range = scroll:GetVerticalScrollRange() or 0
  local value = (scroll:GetVerticalScroll() or 0) - delta * 40
  scroll:SetVerticalScroll(math.max(0, math.min(range, value)))
end

PM.TOOLTIP_LINKS = { item = true, spell = true, enchant = true, quest = true, achievement = true, talent = true }

function PM.onLink(_, link, text, button)
  local url = type(link) == "string" and link:match("^whispers:url:(.+)$")
  if url then
    Copy.open(url)
    return
  end
  if SetItemRef then
    pcall(SetItemRef, link, text, button, DEFAULT_CHAT_FRAME)
  end
end

function PM.onLinkEnter(self, link)
  local kind = tostring(link or ""):match("^(%a+):")
  if kind and PM.TOOLTIP_LINKS[kind] and GameTooltip then
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
      GameTooltip:Show()
    else
      GameTooltip:Hide()
    end
  end
end

function PM.onLinkLeave()
  if GameTooltip then
    GameTooltip:Hide()
  end
end

function PM.enter(input)
  local text = strtrim(input:GetText() or "")
  if text == "" then
    input:ClearFocus()
    return
  end
  local p = PM.get(input.win.key)
  if p and PM.send(p, text) then
    input:AddHistoryLine(text)
    input:SetText("") -- the line itself is written when the server confirms it (INFORM)
  end
end

function PM.tabPressed(input)
  for _, key in ipairs(CDB.tabs) do
    if PM.unreadOf(key) > 0 then
      local p = PM.get(key)
      if p then
        PM.open(p, true)
        return
      end
    end
  end
  local shown = {}
  for _, w in pairs(PM.windows) do
    if w:IsShown() then
      shown[#shown + 1] = w
    end
  end
  if #shown <= 1 then
    return
  end
  table.sort(shown, function(a, b)
    return (a.id or 0) < (b.id or 0)
  end)
  local cur = 1
  for i, w in ipairs(shown) do
    if w == input.win then
      cur = i
      break
    end
  end
  local rev = type(IsShiftKeyDown) == "function" and IsShiftKeyDown() == true
  local step = rev and -1 or 1
  local nxt = shown[(cur - 1 + step) % #shown + 1]
  if nxt then
    nxt:Raise()
    nxt.input:SetFocus()
  end
end

function PM.titleHint(owner, key)
  local p = PM.get(key)
  if not p then
    return
  end
  local info = PM.presence(p)
  local name = PM.live[p.key] or PM.shortName(p)
  local lines = { PM.nameColor(p) .. name .. "|r" }
  local stLabel = (info.status == "online" and L"Online") or (info.status == "away" and L"Away") or L"Offline"
  local stHex = (info.status == "online" and "|cff33d17a") or (info.status == "away" and "|cffffbf3d") or "|cff8a8a8a"
  lines[#lines + 1] = stHex .. stLabel .. "|r"
  if info.level and info.level > 0 then
    local cls = info.className
      or (type(LOCALIZED_CLASS_NAMES_MALE) == "table" and p.class and PM.nonEmpty(LOCALIZED_CLASS_NAMES_MALE[p.class]))
      or p.class or ""
    lines[#lines + 1] = strtrim(string.format(L"Level %d %s", info.level, cls))
  end
  if info.guild then
    lines[#lines + 1] = string.format(L"Guild: %s", info.guild)
  end
  if info.game then
    lines[#lines + 1] = string.format(L"Game: %s", info.game)
  end
  if info.zone then
    lines[#lines + 1] = string.format(L"Zone: %s", info.zone)
  end
  if p.tag then
    lines[#lines + 1] = BN_COLOR .. p.tag .. "|r"
  end
  if p.note then
    lines[#lines + 1] = string.format(L"Note: %s", p.note)
  end
  lines[#lines + 1] = "|cff8a8a8a" .. L"Right-click: player menu" .. "|r"
  UI.hint(owner, table.concat(lines, "\n"))
end

function PM.window(p)
  local f = PM.windows[p.key]
  if f then
    return f
  end
  PM.count = PM.count + 1
  f = CreateFrame("Frame", "WhispersWindow" .. PM.count, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f.id = PM.count
  f.key = p.key
  PM.windows[p.key] = f
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(MIN_W, MIN_H, 800, 700)
  elseif f.SetMinResize then
    f:SetMinResize(MIN_W, MIN_H)
  end
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", PM.dropped)
  UI.backdrop(f, 0.9)
  PM.place(f, p)

  f.dot = f:CreateTexture(nil, "OVERLAY")
  f.dot:SetSize(6, 6)
  f.dot:SetPoint("LEFT", f, "TOPLEFT", 10, -15)
  f.close = UI.button(f, "x", 22, function()
    PM.close(f.key)
  end)
  f.close:SetPoint("TOPRIGHT", -5, -5)
  UI.hover(f.close, L"Close")
  f.mini = UI.button(f, "", 22, function()
    PM.minimize(f.key)
  end)
  f.mini:SetPoint("RIGHT", f.close, "LEFT", -3, 0)
  local bar = f.mini:CreateTexture(nil, "OVERLAY")
  bar:SetSize(9, 2)
  bar:SetPoint("CENTER", 0, -3)
  bar:SetColorTexture(1, 0.82, 0, 1)
  UI.hover(f.mini, L"Minimize to a tab")
  f.more = UI.button(f, "", 22, function()
    UI.unhint()
    Menu.open(f.key, f.more)
  end)
  f.more:SetPoint("RIGHT", f.mini, "LEFT", -3, 0)
  for _, dx in ipairs({ -4, 0, 4 }) do
    local dot = f.more:CreateTexture(nil, "OVERLAY")
    dot:SetSize(2, 2)
    dot:SetPoint("CENTER", dx, 0)
    dot:SetColorTexture(1, 0.82, 0, 1)
  end
  UI.hover(f.more, L"Player actions")

  f.title = f:CreateFontString(nil, "OVERLAY")
  f.title:SetFontObject(Font.title)
  f.title:SetPoint("LEFT", f.dot, "RIGHT", 6, 0)
  f.title:SetPoint("RIGHT", f.more, "LEFT", -6, 0)
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)

  local titleBtn = CreateFrame("Button", nil, f)
  titleBtn:SetPoint("TOPLEFT", 6, -4)
  titleBtn:SetPoint("BOTTOMRIGHT", f.more, "BOTTOMLEFT", -4, 0)
  titleBtn:RegisterForClicks("RightButtonUp")
  titleBtn:RegisterForDrag("LeftButton")
  titleBtn:SetScript("OnDragStart", function()
    UI.unhint()
    f:StartMoving()
  end)
  titleBtn:SetScript("OnDragStop", function()
    PM.dropped(f)
  end)
  titleBtn:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      UI.unhint()
      Menu.open(f.key, self)
    end
  end)
  titleBtn:SetScript("OnEnter", function(self)
    PM.titleHint(self, f.key)
  end)
  titleBtn:SetScript("OnLeave", UI.unhint)
  f.titleBtn = titleBtn

  local line = f:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 6, -30)
  line:SetPoint("TOPRIGHT", -6, -30)
  line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.45)

  local input = UI.input(f)
  input.bg:SetPoint("BOTTOMLEFT", 8, 8)
  input.bg:SetPoint("BOTTOMRIGHT", -24, 8)
  input:SetScript("OnEnterPressed", PM.enter)
  input:SetScript("OnEscapePressed", input.ClearFocus)
  input:SetScript("OnTabPressed", PM.tabPressed)
  input.win = f
  f.input = input
  local outs = {}
  for _, l in ipairs(p.lines) do
    if l.d == "o" and l.m and l.m ~= "" then
      outs[#outs + 1] = l.m
    end
  end
  for i = math.max(1, #outs - 29), #outs do
    input:AddHistoryLine(outs[i])
  end

  -- Message area: a scrolling list of bubbles (a message frame cannot align lines
  -- left and right).
  local scroll = CreateFrame("ScrollFrame", nil, f)
  scroll:SetPoint("TOPLEFT", 6, -34)
  scroll:SetPoint("BOTTOMRIGHT", input.bg, "TOPRIGHT", 18, 4)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(10, 10)
  scroll:SetScrollChild(content)
  scroll:EnableMouse(true)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", PM.wheel)
  scroll:RegisterForDrag("LeftButton") -- dragging the text moves the window
  scroll:SetScript("OnDragStart", function()
    f:StartMoving()
  end)
  scroll:SetScript("OnDragStop", function()
    PM.dropped(f)
  end)
  scroll:SetScript("OnSizeChanged", function()
    PM.resized(f)
  end)
  f.scroll, f.content, f.bubbles = scroll, content, {}

  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function()
    f:StartSizing("BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    PM.dropped(f)
  end)

  for _, w in ipairs({ f, titleBtn, f.more, f.mini, f.close, scroll, input, input.bg, grip }) do
    PM.watchHover(f, w)
  end
  input:HookScript("OnEditFocusGained", function()
    PM.updateAlpha(f)
  end)
  input:HookScript("OnEditFocusLost", function()
    PM.updateAlpha(f)
  end)
  f:Hide()
  return f
end

function PM.title(f, p)
  local info = PM.presence(p)
  local col = STATUS_COLOR[info.status or "offline"] or STATUS_COLOR.offline
  f.dot:SetColorTexture(col[1], col[2], col[3], 1)
  local pin = p.pinned and "|cffd97757* |r" or ""
  local name = PM.live[p.key] or PM.shortName(p)
  f.title:SetText(pin .. PM.nameColor(p) .. name .. "|r" .. PM.subText(p, info))
end

function PM.formatLog(p)
  local out = {}
  local meFallback = (L"You:":gsub(":$", ""))
  for _, l in ipairs(p.lines) do
    local clock = "[" .. PM.clock(tonumber(l.t) or time()) .. "]"
    local plain = UI.plain(l.m)
    if l.d == "s" then
      out[#out + 1] = clock .. " " .. plain
    else
      local who
      if l.d == "o" then
        who = (type(l.by) == "string" and l.by ~= "" and l.by) or PM.myName() or meFallback
      elseif l.d == "t" then
        who = L"Translation"
      else
        who = PM.shortName(p)
      end
      out[#out + 1] = clock .. " " .. who .. ": " .. plain
    end
  end
  return table.concat(out, "\n")
end

function PM.bubble(f, i)
  local b = f.bubbles[i]
  if b then
    return b
  end
  b = CreateFrame("Frame", nil, f.content, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b.win = f
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  end
  b.text = b:CreateFontString(nil, "OVERLAY")
  b.text:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
  b.text:SetJustifyV("TOP")
  b.text:SetWordWrap(true)
  if b.text.SetNonSpaceWrap then
    b.text:SetNonSpaceWrap(true)
  end
  b.time = b:CreateFontString(nil, "OVERLAY")
  b.time:SetFontObject(Font.small)
  b.time:SetPoint("BOTTOMRIGHT", -PAD_X + 2, 3)
  -- Item and URL links in the text: tooltip on hover, click like in the chat.
  b:EnableMouse(true)
  if b.SetHyperlinksEnabled then
    b:SetHyperlinksEnabled(true)
  end
  b:SetScript("OnHyperlinkClick", PM.onLink)
  b:SetScript("OnHyperlinkEnter", PM.onLinkEnter)
  b:SetScript("OnHyperlinkLeave", PM.onLinkLeave)
  b:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" and self.line then
      local shift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown() == true
      if shift then
        local p = PM.get(f.key)
        if p then
          Copy.open(PM.formatLog(p))
        end
      else
        Copy.open(UI.plain(self.line.m))
      end
    end
  end)
  b:SetScript("OnMouseWheel", function(_, delta)
    PM.wheel(f.scroll, delta)
  end)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function()
    f:StartMoving()
  end)
  b:SetScript("OnDragStop", function()
    PM.dropped(f)
  end)
  -- [Translate] next to their bubble (AI Chat).
  b.tr = CreateFrame("Button", nil, b)
  b.tr:SetHeight(14)
  b.tr:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 4, 1)
  b.tr.label = b.tr:CreateFontString(nil, "OVERLAY")
  b.tr.label:SetFontObject(Font.small)
  b.tr.label:SetPoint("LEFT")
  b.tr:SetScript("OnClick", function(self)
    Tr.request(f.key, self:GetParent().line)
  end)
  b.tr:Hide()
  PM.watchHover(f, b)
  PM.watchHover(f, b.tr)
  f.bubbles[i] = b
  return b
end

-- Colors, text and size of one bubble; stamp is the small text at its bottom right.
function PM.fill(b, kind, text, stamp, maxText, font)
  local st = PM.STYLE[kind]
  b.side = st.side
  if b.SetBackdropColor then
    b:SetBackdropColor(st.bg[1], st.bg[2], st.bg[3], st.bg[4])
    b:SetBackdropBorderColor(st.edge[1], st.edge[2], st.edge[3], st.edge[4])
  end
  local fs = b.text
  fs:SetFontObject(st.small and Font.small or font)
  fs:SetTextColor(st.color[1], st.color[2], st.color[3])
  fs:SetJustifyH(st.side == "center" and "CENTER" or "LEFT")
  fs:SetWidth(0) -- natural width first, then wrap at maxText
  fs:SetText(text)
  local natural = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
  local w = math.min(math.ceil(natural) + 2, maxText)
  fs:SetWidth(w)
  local h = fs:GetStringHeight() or 14
  b.time:SetText(stamp or "")
  b.time:SetShown(stamp ~= nil)
  local stampW = stamp and (b.time:GetStringWidth() or 0) or 0
  local pad = st.small and 6 or PAD_X
  b:SetSize(math.floor(math.max(w, stampW) + pad * 2 + 0.5),
    math.floor(h + (st.small and 6 or PAD_Y * 2) + (stamp and 11 or 0) + 0.5))
  b:Show()
end

function PM.trButton(b, l)
  local tr = b.tr
  if l.d == "i" and Tr.ids[l] and not Tr.done[l] and Tr.on() then
    local busy = Tr.busy[l] and GetTime() - Tr.busy[l] < TR_WAIT
    tr.label:SetText(LINK_COLOR .. (busy and L"Translating..." or L"Translate") .. "|r")
    tr:SetWidth((tr.label:GetStringWidth() or 40) + 2)
    tr:Show()
  else
    tr:Hide()
  end
end

-- All bubbles from the saved lines, a day pill where the day changes.
function PM.layout(f, p)
  local scroll, content = f.scroll, f.content
  local width = scroll:GetWidth() or 0
  if width < 50 then
    width = f:GetWidth() - 18
  end
  content:SetWidth(width)
  local maxText = math.floor(width * 0.75) - PAD_X * 2
  local font = UI.messageFont()
  local me = (DB.sharedHistory ~= false) and PM.myName() or nil
  local n, total, prevDay = 0, GAP, nil
  for _, l in ipairs(p.lines) do
    local t = tonumber(l.t) or time()
    local day = date("%Y%m%d", t)
    if day ~= prevDay then
      prevDay = day
      n = n + 1
      local pill = PM.bubble(f, n)
      pill.line = nil
      PM.fill(pill, "day", PM.dayLabel(t), nil, maxText, font)
      pill.tr:Hide()
      total = total + pill:GetHeight() + GAP
    end
    n = n + 1
    local b = PM.bubble(f, n)
    b.line = l
    local kind = (l.d == "i" and p.bn) and "bn" or l.d
    local who = (me and type(l.by) == "string" and l.by ~= "" and l.by ~= me) and (l.by .. " · ") or ""
    local stamp = nil
    if l.d == "t" then
      stamp = L"Translation" .. "  " .. who .. PM.clock(t)
    elseif l.d ~= "s" then
      stamp = who .. PM.clock(t)
    end
    PM.fill(b, PM.STYLE[kind] and kind or "s", UI.linkify(l.m), stamp, maxText, font)
    PM.trButton(b, l)
    total = total + b:GetHeight() + GAP
  end
  for i = n + 1, #f.bubbles do
    f.bubbles[i]:Hide()
  end
  -- Few messages sit at the bottom, like a phone chat.
  local y = math.max(0, (scroll:GetHeight() or 0) - total) + GAP
  for i = 1, n do
    local b = f.bubbles[i]
    b:ClearAllPoints()
    if b.side == "right" then
      b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -SIDE, -y)
    elseif b.side == "left" then
      b:SetPoint("TOPLEFT", content, "TOPLEFT", SIDE, -y)
    else
      b:SetPoint("TOP", content, "TOP", 0, -y)
    end
    y = y + b:GetHeight() + GAP
  end
  content:SetHeight(math.max(1, y))
end

function PM.atBottom(f)
  local scroll = f.scroll
  return (scroll:GetVerticalScrollRange() or 0) - (scroll:GetVerticalScroll() or 0) < 6
end

function PM.toBottom(f)
  local scroll = f.scroll
  if scroll.UpdateScrollChildRect then
    scroll:UpdateScrollChildRect()
  end
  scroll:SetVerticalScroll(scroll:GetVerticalScrollRange() or 0)
  -- The scroll range can update one frame later.
  C_Timer.After(0, function()
    if f:IsShown() then
      scroll:SetVerticalScroll(scroll:GetVerticalScrollRange() or 0)
    end
  end)
end

-- Redraw an open window; it stays where the player scrolled unless it was at the
-- bottom (or stick: our own message).
function PM.refresh(key, stick)
  local f = PM.windows[key]
  local p = PM.get(key)
  if not (f and p and f:IsShown()) then
    return
  end
  stick = stick or PM.atBottom(f)
  PM.layout(f, p)
  if stick then
    PM.toBottom(f)
  end
end

function PM.resized(f)
  if f.layoutQueued then
    return
  end
  f.layoutQueued = true
  C_Timer.After(0, function()
    f.layoutQueued = nil
    PM.refresh(f.key)
  end)
end

function PM.redraw(f, p)
  f.input:SetFontObject(Font.chat)
  f.input.bg:SetHeight(math.max(22, DB.fontSize + 9))
  PM.title(f, p)
  PM.layout(f, p)
  PM.toBottom(f)
end

function PM.redrawAll()
  for key, f in pairs(PM.windows) do
    local p = PM.get(key)
    if p and f:IsShown() then
      PM.redraw(f, p)
    end
  end
end

-- focus: put the cursor in the input box (only when the player asked for the window;
-- a window that opens by itself must not take the keyboard while they are moving).
function PM.open(p, focus)
  local f = PM.window(p)
  PM.combatHidden[p.key] = nil
  local st = PM.ensureState(p.key)
  st.state, st.unread = "open", 0
  Strip.remove(p.key)
  Alert.dismiss(p.key)
  f:Show()
  PM.redraw(f, p)
  f:Raise()
  if focus then
    f.input:SetFocus()
  end
  PM.updateAlpha(f)
end

function PM.toTab(p)
  PM.combatHidden[p.key] = nil
  local st = PM.ensureState(p.key)
  st.state = "min"
  local f = PM.windows[p.key]
  if f and f:IsShown() then
    f._hovered = false
    f.input:ClearFocus()
    f:Hide()
  end
  Strip.add(p.key)
end

function PM.minimize(key)
  local p = PM.get(key)
  if p then
    PM.toTab(p)
  end
end

function PM.close(key)
  PM.combatHidden[key] = nil
  local f = PM.windows[key]
  if f then
    f._hovered = false
    f.input:ClearFocus()
    f:Hide()
  end
  local st = PM.stateOf(key)
  if st then
    st.state, st.unread = nil, 0
  end
  local p = PM.get(key)
  Alert.dismiss(key)
  if p and DB.keepHistory == false then
    wipe(p.lines)
  end
  Strip.remove(key)
end

-- Delete a conversation for good (from the conversation list or player menu).
function PM.forget(key)
  PM.combatHidden[key] = nil
  local f = PM.windows[key]
  if f then
    f._hovered = false
    f.input:ClearFocus()
    f:Hide()
  end
  PM.store()[key] = nil
  CDB.states[key] = nil
  Alert.dismiss(key)
  Strip.remove(key)
end

---------------------------------------------------------------------------
-- Sending and receiving
---------------------------------------------------------------------------

function PM.send(p, text)
  local ok, err
  if p.bn then
    local id = PM.bnSendID(p)
    if not id or type(BNSendWhisper) ~= "function" then
      PM.add(p, "s", L"This Battle.net friend is not online right now.")
      return false
    end
    ok, err = pcall(BNSendWhisper, id, text)
  else
    local send = (C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" and C_ChatInfo.SendChatMessage) or SendChatMessage
    ok, err = pcall(send, text, "WHISPER", nil, p.name)
  end
  if not ok then
    PM.add(p, "s", L"Couldn't send:" .. " " .. tostring(err))
  end
  return ok
end

-- Incoming mode: nil = open the window unless in combat (then only the tab), "always",
-- "tab" (never open by itself). When strangerTab is on, unknown senders go to a tab.
function PM.autoOpen(p, guid)
  local mode = DB.incoming
  if mode == "tab" then
    return false
  end
  if DB.strangerTab == true and p and not PM.isKnown(p, guid) then
    return false
  end
  return mode == "always" or not PM.combat()
end

function PM.incoming(p, l, guid)
  PM.lastReplyKey = p.key
  local f = PM.windows[p.key]
  local st = PM.ensureState(p.key)
  if f and f:IsShown() then
    st.unread = 0
  elseif PM.combatHidden[p.key] then
    st.unread = (st.unread or 0) + 1
    Strip.add(p.key)
    Alert.toast(p, l)
  elseif st.state ~= "min" and PM.autoOpen(p, guid) then
    PM.open(p)
  else
    st.unread = (st.unread or 0) + 1
    PM.toTab(p)
    Alert.toast(p, l)
  end
  Alert.sound(p)
  Alert.flash()
end

function PM.outgoing(p)
  PM.lastSentKey = p.key
  local f = PM.windows[p.key]
  if (f and f:IsShown()) or PM.openState(p.key) == "min" or DB.outgoingOpens == false then
    return
  end
  if DB.incoming ~= "always" and PM.combat() then
    PM.toTab(p)
  else
    PM.open(p)
  end
end

-- With whispers hidden from the chat frame, the game no longer sets the reply target
-- for the R key (it does that while showing the line): set it here.
function PM.replyTarget(author, chatType)
  if DB.hideChat == false then
    return
  end
  local set = (type(ChatEdit_SetLastTellTarget) == "function" and ChatEdit_SetLastTellTarget)
    or (ChatFrameUtil and type(ChatFrameUtil.SetLastTellTarget) == "function" and ChatFrameUtil.SetLastTellTarget)
  if set then
    pcall(set, author, chatType)
  end
end

-- Chat event arguments after msg and author: ... = arg3..; arg6 flags = select(4),
-- arg11 lineID = select(9), arg12 guid = select(10), arg13 bnSenderID = select(11).
function PM.onWhisper(event, msg, author, ...)
  if type(msg) ~= "string" or type(author) ~= "string" or UI.secret(msg, author) then
    return
  end
  local lineID, guid, bnID = select(9, ...), select(10, ...), select(11, ...)
  if UI.secret(lineID, guid, bnID) then
    lineID, guid, bnID = nil, nil, nil
  end
  local bn = event == "CHAT_MSG_BN_WHISPER" or event == "CHAT_MSG_BN_WHISPER_INFORM"
  local p
  if bn then
    p = PM.bnPerson(bnID, author)
  else
    p = PM.person(author, guid, true)
  end
  if not p then
    return
  end
  local out = event == "CHAT_MSG_WHISPER_INFORM" or event == "CHAT_MSG_BN_WHISPER_INFORM"
  if not out then
    PM.seen[p.key] = "online"
  end
  local l = PM.add(p, out and "o" or "i", msg, tonumber(lineID))
  if out then
    PM.outgoing(p)
    return
  end
  local f = PM.windows[p.key]
  if f and f:IsShown() then
    PM.title(f, p)
  end
  PM.replyTarget(author, bn and "BN_WHISPER" or "WHISPER")
  PM.incoming(p, l, guid)
  if Strip.frame and Strip.frame:IsShown() then
    Strip.refresh()
  end
end

for _, event in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM" }) do
  PM.events[event] = PM.onWhisper
end

-- Automatic replies (AFK, busy) to a whisper we sent: a notice in that person's window.
function PM.notice(event, author, label, msg)
  if UI.secret(msg, author) then
    return
  end
  local p = PM.lookup(event, author)
  if p then
    PM.seen[p.key] = "away"
    if PM.openState(p.key) or PM.combatHidden[p.key] then
      PM.add(p, "s", label .. ": " .. tostring(msg or ""))
    end
    local f = PM.windows[p.key]
    if f and f:IsShown() then
      PM.title(f, p)
    end
    if Strip.frame and Strip.frame:IsShown() then
      Strip.refresh()
    end
    List.changed()
  end
end

function PM.events.CHAT_MSG_AFK(event, msg, author)
  PM.notice(event, author, L"AFK", msg)
end

function PM.events.CHAT_MSG_DND(event, msg, author)
  PM.notice(event, author, L"Do not disturb", msg)
end

function PM.events.CHAT_MSG_SYSTEM(_, msg)
  local name = Chat.notFound(msg)
  local key = name and PM.charKey(name)
  if not key then
    return
  end
  PM.seen[key] = "offline"
  local p = PM.get(key)
  if p then
    if PM.openState(key) or PM.combatHidden[key] then
      PM.add(p, "s", L"Not online, or nobody has this name.")
    end
    local f = PM.windows[key]
    if f and f:IsShown() then
      PM.title(f, p)
    end
    if Strip.frame and Strip.frame:IsShown() then
      Strip.refresh()
    end
    List.changed()
  end
end

function PM.events.PLAYER_REGEN_DISABLED()
  if DB.combatHide == false then
    return
  end
  for key, f in pairs(PM.windows) do
    if f:IsShown() then
      PM.combatHidden[key] = true
      f._hovered = false
      f.input:ClearFocus()
      f:Hide()
    end
  end
end

function PM.events.PLAYER_REGEN_ENABLED()
  local keys = {}
  for key in pairs(PM.combatHidden) do
    keys[#keys + 1] = key
  end
  wipe(PM.combatHidden)
  for _, key in ipairs(keys) do
    local p = PM.get(key)
    if p then
      PM.open(p, false)
    end
  end
end

function PM.events.BN_FRIEND_INFO_CHANGED()
  PM.refreshPresence()
end

function PM.events.FRIENDLIST_UPDATE()
  PM.refreshPresence()
end

function PM.events.GUILD_ROSTER_UPDATE()
  PM.scanGuild()
  PM.refreshPresence()
end

function PM.events.WHO_LIST_UPDATE()
  if not PM.whoKey then
    return
  end
  local target = PM.get(PM.whoKey)
  PM.whoKey = nil
  local getNum = (C_FriendList and type(C_FriendList.GetNumWhoResults) == "function" and C_FriendList.GetNumWhoResults)
    or (type(GetNumWhoResults) == "function" and GetNumWhoResults)
  if not getNum then
    PM.refreshPresence()
    return
  end
  local ok, num = pcall(getNum)
  num = ok and tonumber(num) or 0
  for i = 1, num do
    local name, guild, level, classDisp, zone, classFile
    if C_FriendList and type(C_FriendList.GetWhoInfo) == "function" then
      local wOk, w = pcall(C_FriendList.GetWhoInfo, i)
      if wOk and type(w) == "table" then
        name = w.fullName or w.name
        guild = w.fullGuildName or w.guild
        level = w.level
        classDisp = w.classStr or w.className
        zone = w.area or w.zone
        classFile = w.filename or w.classFileName
      end
    elseif type(GetWhoInfo) == "function" then
      local wOk, n, g, lv, _, c, z, cf = pcall(GetWhoInfo, i)
      if wOk then
        name, guild, level, classDisp, zone, classFile = n, g, lv, c, z, cf
      end
    end
    if type(name) == "string" and name ~= "" then
      local key = PM.charKey(name)
      if not target or key == target.key or PM.get(key) then
        local p = PM.get(key)
        local info = PM.info[key] or {}
        PM.info[key] = info
        PM.seen[key] = "online"
        info.status = "online"
        if tonumber(level) and tonumber(level) > 0 then
          info.level = tonumber(level)
        end
        info.className = PM.nonEmpty(classDisp) or info.className
        info.zone = PM.nonEmpty(zone) or info.zone
        info.guild = PM.nonEmpty(guild) or info.guild
        if p and PM.nonEmpty(classFile) then
          p.class = classFile
        end
      end
    end
  end
  PM.refreshPresence()
end

-- Shift-click on an item while our input box has focus puts the link there. Newer
-- clients moved the function to ChatFrameUtil; both hooks may fire for one click.
function PM.insertLink(text)
  if type(text) ~= "string" then
    return
  end
  for _, f in pairs(PM.windows) do
    if f:IsShown() and f.input:HasFocus() then
      local now = GetTime()
      if PM.lastInsert == text and PM.lastInsertAt == now then
        return
      end
      PM.lastInsert, PM.lastInsertAt = text, now
      f.input:Insert(text)
      return
    end
  end
end

function PM.onReplyTell(chatFrame, reTell)
  if not DB or DB.replyKey == false or PM.inReply then
    return
  end
  local key = reTell and (PM.lastSentKey or PM.lastReplyKey) or PM.lastReplyKey
  local p = key and PM.get(key)
  if not p then
    local getLast = reTell
      and ((type(ChatEdit_GetLastToldTarget) == "function" and ChatEdit_GetLastToldTarget)
        or (ChatFrameUtil and type(ChatFrameUtil.GetLastToldTarget) == "function" and ChatFrameUtil.GetLastToldTarget))
      or ((type(ChatEdit_GetLastTellTarget) == "function" and ChatEdit_GetLastTellTarget)
        or (ChatFrameUtil and type(ChatFrameUtil.GetLastTellTarget) == "function" and ChatFrameUtil.GetLastTellTarget))
    if getLast then
      local ok, target, chatType = pcall(getLast)
      if ok and type(target) == "string" and target ~= "" and chatType ~= "BN_WHISPER" then
        p = PM.person(target)
      end
    end
  end
  if not p then
    return
  end
  PM.inReply = true
  local box = (type(ChatEdit_GetActiveWindow) == "function" and ChatEdit_GetActiveWindow())
    or (ChatFrameUtil and type(ChatFrameUtil.GetActiveWindow) == "function" and ChatFrameUtil.GetActiveWindow())
    or (type(chatFrame) == "table" and rawget(chatFrame, "editBox"))
    or rawget(_G, "ChatFrame1EditBox")
  local deact = (type(ChatEdit_DeactivateChat) == "function" and ChatEdit_DeactivateChat)
    or (ChatFrameUtil and type(ChatFrameUtil.DeactivateChat) == "function" and ChatFrameUtil.DeactivateChat)
  if deact and box then
    pcall(deact, box)
  end
  if type(box) == "table" then
    if type(box.ClearFocus) == "function" then
      box:ClearFocus()
    end
    if type(box.Hide) == "function" then
      box:Hide()
    end
  end
  PM.combatHidden[p.key] = nil
  PM.open(p, true)
  PM.inReply = nil
end

function PM.hookLinks()
  if type(ChatEdit_InsertLink) == "function" then
    hooksecurefunc("ChatEdit_InsertLink", PM.insertLink)
  end
  if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then
    hooksecurefunc(ChatFrameUtil, "InsertLink", PM.insertLink)
  end
  if type(ChatFrame_ReplyTell) == "function" then
    hooksecurefunc("ChatFrame_ReplyTell", function(cf)
      PM.onReplyTell(cf, false)
    end)
  end
  if type(ChatFrame_ReplyTell2) == "function" then
    hooksecurefunc("ChatFrame_ReplyTell2", function(cf)
      PM.onReplyTell(cf, true)
    end)
  end
  if ChatFrameUtil and type(ChatFrameUtil.ReplyTell) == "function" then
    hooksecurefunc(ChatFrameUtil, "ReplyTell", function(cf)
      PM.onReplyTell(cf, false)
    end)
  end
  if ChatFrameUtil and type(ChatFrameUtil.ReplyTell2) == "function" then
    hooksecurefunc(ChatFrameUtil, "ReplyTell2", function(cf)
      PM.onReplyTell(cf, true)
    end)
  end
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

function PM.cleanPeople(tbl)
  for key, p in pairs(tbl) do
    if type(p) ~= "table" or type(p.lines) ~= "table" then
      tbl[key] = nil
    else
      p.key = key
      if type(p.note) == "string" then
        p.note = strtrim(p.note)
        if p.note == "" then
          p.note = nil
        end
      else
        p.note = nil
      end
      p.pinned = p.pinned and true or nil
      if p.state ~= nil or p.unread ~= nil or p.pos ~= nil then
        local st = PM.ensureState(key)
        if st.state == nil and (p.state == "open" or p.state == "min") then
          st.state = p.state
        end
        if (st.unread == nil or st.unread == 0) and type(p.unread) == "number" and p.unread > 0 then
          st.unread = p.unread
        end
        if st.pos == nil and type(p.pos) == "table" and p.pos[1] then
          st.pos = p.pos
        end
        p.state, p.unread, p.pos = nil, nil, nil
      end
    end
  end
end

function PM.mergePerson(dst, src)
  dst.name = dst.name or src.name
  dst.display = dst.display or src.display
  dst.class = dst.class or src.class
  dst.bn = dst.bn or src.bn
  dst.tag = dst.tag or src.tag
  dst.pinned = (dst.pinned or src.pinned) and true or nil
  dst.note = dst.note or src.note
  local combined, seen, seq = {}, {}, 0
  for _, list in ipairs({ dst.lines, src.lines }) do
    for _, l in ipairs(list) do
      if type(l) == "table" then
        local t = tonumber(l.t) or 0
        local d = tostring(l.d or "i")
        local m = tostring(l.m or "")
        local by = PM.nonEmpty(l.by)
        local sig = t .. "\31" .. d .. "\31" .. m .. "\31" .. (by or "")
        if not seen[sig] then
          seen[sig] = true
          seq = seq + 1
          combined[#combined + 1] = { t = t, d = d, m = m, by = by, _seq = seq }
        end
      end
    end
  end
  table.sort(combined, function(a, b)
    if a.t == b.t then
      return a._seq < b._seq
    end
    return a.t < b.t
  end)
  local lines = {}
  local start = math.max(1, #combined - HISTORY + 1)
  for i = start, #combined do
    local e = combined[i]
    lines[#lines + 1] = { t = e.t, d = e.d, m = e.m, by = e.by }
  end
  dst.lines = lines
  local lastT = math.max(tonumber(dst.last) or 0, tonumber(src.last) or 0, lines[#lines] and lines[#lines].t or 0)
  dst.last = lastT > 0 and lastT or nil
end

function PM.loadDB()
  if type(WhispersDB) ~= "table" then
    WhispersDB = {}
  end
  if type(WhispersCharDB) ~= "table" then
    WhispersCharDB = {}
  end
  DB, CDB = WhispersDB, WhispersCharDB
  DB.fontSize = math.max(10, math.min(18, tonumber(DB.fontSize) or 13))
  DB.idleAlpha = math.max(25, math.min(100, tonumber(DB.idleAlpha) or DEFAULT_ALPHA))
  if type(DB.people) ~= "table" then
    DB.people = {}
  end
  if type(CDB.people) ~= "table" then
    CDB.people = {}
  end
  if type(CDB.states) ~= "table" then
    CDB.states = {}
  end
  if type(CDB.tabs) ~= "table" then
    CDB.tabs = {}
  end
  for key, st in pairs(CDB.states) do
    if type(st) ~= "table" then
      CDB.states[key] = nil
    else
      if st.state ~= "open" and st.state ~= "min" then
        st.state = nil
      end
      st.unread = math.max(0, tonumber(st.unread) or 0)
      if type(st.pos) ~= "table" or not st.pos[1] then
        st.pos = nil
      end
    end
  end
  PM.cleanPeople(CDB.people)
  PM.cleanPeople(DB.people)
  if not CDB.migratedShared then
    for key, src in pairs(CDB.people) do
      local dst = DB.people[key]
      if not dst then
        dst = { key = key, lines = {} }
        DB.people[key] = dst
      end
      PM.mergePerson(dst, src)
    end
    CDB.migratedShared = true
  end
end

-- Empty unpinned closed conversations go; above MAX_PEOPLE the oldest unpinned closed ones go too.
function PM.prune()
  local store = PM.store()
  local closed, total = {}, 0
  for key, p in pairs(store) do
    local st = PM.openState(key)
    if #p.lines == 0 and not st and not p.pinned and not p.note then
      store[key] = nil
    else
      total = total + 1
      if not st and not p.pinned then
        closed[#closed + 1] = p
      end
    end
  end
  table.sort(closed, function(a, b)
    return (a.last or 0) < (b.last or 0)
  end)
  for i = 1, total - MAX_PEOPLE do
    local p = closed[i]
    if not p then
      break
    end
    store[p.key] = nil
  end
end

-- After a login or /reload: open windows come back open, minimized ones as tabs.
function PM.restore()
  for key, p in pairs(PM.store()) do
    local st = PM.openState(key)
    if st == "open" then
      PM.open(p)
    elseif st == "min" then
      Strip.add(key)
    end
  end
  Strip.refresh()
end

---------------------------------------------------------------------------
-- Tab strip: one tab per minimized window, above the chat box unless the player moved it
---------------------------------------------------------------------------

function Strip.create()
  local s = CreateFrame("Frame", "WhispersStrip", UIParent)
  s:SetSize(10, TAB_H)
  s:SetFrameStrata("MEDIUM")
  s:SetClampedToScreen(true)
  s:SetMovable(true)
  Strip.frame = s
  Strip.place()
  return s
end

function Strip.place()
  local s = Strip.frame
  if not s then
    return
  end
  s:ClearAllPoints()
  local pos = CDB.stripPos
  if type(pos) == "table" and pos[1] then
    s:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  elseif ChatFrame1 then
    s:SetPoint("BOTTOMLEFT", ChatFrame1, "TOPLEFT", -2, 30) -- above the chat tabs
  else
    s:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 20, 260)
  end
end

-- lit: the bright half of a blink. Unread tabs keep an orange border.
function Strip.paint(b, lit)
  if not b.SetBackdropColor then
    return
  end
  if lit then
    b:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.85)
  else
    b:SetBackdropColor(0.1, 0.1, 0.12, 0.95)
  end
  if b.unread then
    b:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
  else
    b:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
  end
end

function Strip.hint(b)
  local p = PM.get(b.key)
  if not p then
    return
  end
  local info = PM.presence(p)
  local stLabel = (info.status == "online" and L"Online") or (info.status == "away" and L"Away") or L"Offline"
  local stHex = (info.status == "online" and "|cff33d17a") or (info.status == "away" and "|cffffbf3d") or "|cff8a8a8a"
  local extra = (p.note and p.note ~= "" and p.note) or info.game or info.zone or nil
  local statusLine = stHex .. stLabel .. "|r" .. (extra and ("  |cff8a8a8a" .. extra .. "|r") or "")
  local last = p.lines[#p.lines]
  local text = PM.nameColor(p) .. (PM.live[p.key] or PM.shortName(p)) .. "|r\n" .. statusLine
  if last then
    text = text .. "\n" .. UI.preview(last.m, 70)
  end
  UI.hint(b, text .. "\n|cff8a8a8a" .. L"Click: open\nRight-click: close\nDrag: move the strip" .. "|r")
end

function Strip.dragStop()
  local s = Strip.frame
  s:StopMovingOrSizing()
  s:SetUserPlaced(false)
  local p, _, rel, x, y = s:GetPoint(1)
  CDB.stripPos = { p, rel, x, y }
end

function Strip.tab(i)
  local b = Strip.tabs[i]
  if b then
    return b
  end
  b = CreateFrame("Button", "WhispersTab" .. i, Strip.frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetHeight(TAB_H)
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.22)
  b.dotBg = b:CreateTexture(nil, "OVERLAY", nil, -1)
  b.dotBg:SetSize(8, 8)
  b.dotBg:SetColorTexture(0, 0, 0, 0.65)
  b.dot = b:CreateTexture(nil, "OVERLAY", nil, 1)
  b.dot:SetSize(6, 6)
  b.dot:SetPoint("LEFT", 7, 0)
  b.dotBg:SetPoint("CENTER", b.dot, "CENTER", 0, 0)
  b.text = b:CreateFontString(nil, "OVERLAY")
  b.text:SetFontObject(Font.buttonHi)
  b.text:SetPoint("LEFT", b.dot, "RIGHT", 5, 0)
  b.text:SetPoint("RIGHT", -6, 0)
  b.text:SetJustifyH("CENTER")
  b.text:SetWordWrap(false)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnClick", function(self, mouse)
    UI.unhint()
    if mouse == "RightButton" then
      PM.close(self.key)
    else
      local p = PM.get(self.key)
      if p then
        PM.open(p, true)
      end
    end
  end)
  b:SetScript("OnDragStart", function()
    UI.unhint()
    Strip.frame:StartMoving()
  end)
  b:SetScript("OnDragStop", Strip.dragStop)
  b:SetScript("OnEnter", Strip.hint)
  b:SetScript("OnLeave", UI.unhint)
  Strip.tabs[i] = b
  return b
end

function Strip.add(key)
  for _, k in ipairs(CDB.tabs) do
    if k == key then
      Strip.refresh()
      return
    end
  end
  CDB.tabs[#CDB.tabs + 1] = key
  Strip.refresh()
end

function Strip.remove(key)
  local keys = CDB.tabs
  for i = #keys, 1, -1 do
    if keys[i] == key then
      table.remove(keys, i)
    end
  end
  Strip.refresh()
end

-- The PM button at the start of the strip opens the conversation list.
function Strip.listButton()
  local b = Strip.pm
  if not b then
    b = UI.button(Strip.frame, "PM", 34, function()
      UI.unhint()
      List.toggle()
    end)
    b:SetHeight(TAB_H)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function()
      UI.unhint()
      Strip.frame:StartMoving()
    end)
    b:SetScript("OnDragStop", Strip.dragStop)
    UI.hover(b, L"Conversations: every saved whisper\nDrag: move the strip")
    Strip.pm = b
  end
  return b
end

-- PM button, then tabs left to right, a new row above after TABS_PER_ROW.
function Strip.refresh()
  local keys = CDB.tabs
  for i = #keys, 1, -1 do
    local key = keys[i]
    local p = PM.get(key)
    if not p or (PM.openState(key) ~= "min" and not PM.combatHidden[key]) then
      table.remove(keys, i)
    end
  end
  local button = DB.listButton ~= false
  if #keys == 0 and not button and not Strip.frame then
    return
  end
  local s = Strip.frame or Strip.create()
  local x, row, width = 0, 0, 0
  if button then
    local b = Strip.listButton()
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0)
    b:Show()
    x, width = 37, 37
  elseif Strip.pm then
    Strip.pm:Hide()
  end
  for i, key in ipairs(keys) do
    local p = PM.get(key)
    local b = Strip.tab(i)
    b.key = key
    local info = PM.presence(p)
    local col = STATUS_COLOR[info.status or "offline"] or STATUS_COLOR.offline
    b.dot:SetColorTexture(col[1], col[2], col[3], 1)
    local unread = PM.unreadOf(key)
    local text = PM.shortName(p)
    if unread > 0 then
      text = text .. " |cffffd200(" .. unread .. ")|r"
    end
    b.text:SetText(text)
    local w = math.min(170, math.max(68, math.floor(b.text:GetStringWidth() + 28)))
    b:SetWidth(w)
    if i > 1 and (i - 1) % TABS_PER_ROW == 0 then
      row, x = row + 1, 0
    end
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", x, row * (TAB_H + 3))
    x = x + w + 3
    width = math.max(width, x)
    b.unread = unread > 0
    Strip.paint(b, b.unread and Strip.phase)
    b:Show()
  end
  for i = #keys + 1, #Strip.tabs do
    Strip.tabs[i]:Hide()
  end
  s:SetSize(math.max(10, width), (row + 1) * (TAB_H + 3))
  s:SetShown(#keys > 0 or button)
  Strip.blink()
  List.changed()
end

function Strip.pulse()
  Strip.phase = not Strip.phase
  for _, b in ipairs(Strip.tabs) do
    if b:IsShown() and b.unread then
      Strip.paint(b, Strip.phase)
    end
  end
end

-- One shared ticker while any tab has unread messages (and blinking is on).
function Strip.blink()
  local any = false
  for _, b in ipairs(Strip.tabs) do
    if b:IsShown() and b.unread then
      any = true
    end
  end
  if any and DB.blink ~= false then
    if not Strip.ticker then
      Strip.ticker = C_Timer.NewTicker(0.5, Strip.pulse)
    end
  elseif Strip.ticker then
    Strip.ticker:Cancel()
    Strip.ticker, Strip.phase = nil, nil
    for _, b in ipairs(Strip.tabs) do
      Strip.paint(b, false)
    end
  end
end

---------------------------------------------------------------------------
-- Alerts: sound, the short notice (toast), the taskbar icon
---------------------------------------------------------------------------

function Alert.sound(p)
  if DB.sound == false then
    return
  end
  local now = GetTime()
  if now - (Alert.at[p.key] or -1000) < SOUND_GAP then
    return
  end
  Alert.at[p.key] = now
  PlaySound((SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081)
end

-- The chat frame flashes the client's taskbar icon only for whispers it shows.
function Alert.flash()
  if DB.hideChat ~= false and FlashClientIcon then
    FlashClientIcon()
  end
end

function Alert.create()
  local t = CreateFrame("Button", "WhispersToast", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  t:SetSize(300, 44)
  t:SetFrameStrata("HIGH")
  t:SetClampedToScreen(true)
  t:SetPoint("TOP", UIParent, "TOP", 0, -150)
  UI.backdrop(t, 0.92)
  t.text = t:CreateFontString(nil, "OVERLAY")
  t.text:SetFontObject(Font.chat)
  t.text:SetPoint("TOPLEFT", 10, -9)
  t.text:SetPoint("RIGHT", -10, 0)
  t.text:SetJustifyH("LEFT")
  t.text:SetJustifyV("TOP")
  t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  t:SetScript("OnClick", function(self, mouse)
    self:Hide()
    local p = PM.get(self.key)
    if mouse == "LeftButton" and p then
      PM.open(p, true)
    end
  end)
  Alert.frame = t
  return t
end

function Alert.dismiss(key)
  local t = Alert.frame
  if t and t.key == key then
    t:Hide()
  end
end

-- Shown when a message went to a tab (window minimized, in combat, or tab-only mode).
function Alert.toast(p, l)
  if DB.toast == false then
    return
  end
  local t = Alert.frame or Alert.create()
  t.key = p.key
  t.text:SetText("|cffd97757" .. PM.shortName(p) .. "|r: " .. UI.preview(l.m, 70)
    .. "\n|cff8a8a8a" .. L"Click: open, right-click: close" .. "|r")
  t:SetHeight(math.max(40, t.text:GetStringHeight() + 18))
  t:Show()
  local token = {}
  t.token = token
  C_Timer.After(TOAST_TIME, function()
    if t.token == token then
      t:Hide()
    end
  end)
end

---------------------------------------------------------------------------
-- Chat frame filter: whispers shown in our windows are hidden from the normal chat
---------------------------------------------------------------------------

Chat.HIDE = {
  CHAT_MSG_WHISPER = true,
  CHAT_MSG_WHISPER_INFORM = true,
  CHAT_MSG_BN_WHISPER = true,
  CHAT_MSG_BN_WHISPER_INFORM = true,
  CHAT_MSG_AFK = true,
  CHAT_MSG_DND = true,
}

-- true = hide the line. Runs for every chat frame that shows the event, before our own
-- event handler, so it only decides and never records.
function Chat.filter(_, event, msg, author, ...)
  if not DB or DB.hideChat == false then
    return false
  end
  local flags = select(4, ...)
  if UI.secret(msg, author, flags) then
    return false
  end
  if flags == "GM" or flags == "DEV" then
    return false -- Game Masters stay in the chat too
  end
  if event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER" then
    return true -- always lands in a window or a tab
  end
  local p = PM.lookup(event, author, select(11, ...))
  local shown = (p and (PM.openState(p.key) or PM.combatHidden[p.key])) and true or false
  if event == "CHAT_MSG_AFK" or event == "CHAT_MSG_DND" then
    return shown
  end
  -- Outgoing: hidden when it opens a window, or the person already has one.
  return DB.outgoingOpens ~= false or shown
end

-- "No player named '%s' is currently playing." -> the name, in the client's language.
function Chat.notFound(msg)
  if type(msg) ~= "string" or UI.secret(msg) or type(ERR_CHAT_PLAYER_NOT_FOUND_S) ~= "string" then
    return
  end
  if not Chat.pattern then
    local pattern = ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
    Chat.pattern = "^" .. pattern:gsub("%%s", "(.+)") .. "$"
  end
  return msg:match(Chat.pattern)
end

function Chat.systemFilter(_, _, msg)
  if not DB or DB.hideChat == false then
    return false
  end
  local name = Chat.notFound(msg)
  local p = name and PM.get(PM.charKey(name))
  return (p and (PM.openState(p.key) or PM.combatHidden[p.key])) and true or false
end

function Chat.install()
  if Chat.installed then
    return
  end
  Chat.installed = true
  local add = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
  if not add then
    return
  end
  for event in pairs(Chat.HIDE) do
    add(event, Chat.filter)
  end
  add("CHAT_MSG_SYSTEM", Chat.systemFilter)
end

---------------------------------------------------------------------------
-- AI Chat translation (optional)
--
-- AI Chat adds its own chat filter at login and remembers each incoming line by its line
-- ID; its link "addon:claudechat:tr:<id>" asks for a translation. We click that link for
-- the player. AI Chat announces the answer with the same line ID (EventRegistry
-- "ClaudeChat.Translation": id, ok, text) and also prints it to the chat frame as
-- "Claude <name>: <text>". The ID is what we match: Battle.net friends' names reach
-- addons only as |K...|k codes, so the printed name cannot be matched to the window.
-- Older AI Chat versions only print: then the printed name is matched (character names).
---------------------------------------------------------------------------

function Tr.on()
  if DB.translate == false or not (isLoaded and isLoaded("ClaudeChat")) then
    return false
  end
  return not (type(ClaudeChatDB) == "table" and ClaudeChatDB.translate == "off")
end

function Tr.short(p)
  return ((PM.shortName(p):match("^[^%-]+")) or ""):lower()
end

function Tr.request(key, l)
  local p = PM.get(key)
  local id = l and Tr.ids[l]
  if not p or not id or (Tr.busy[l] and GetTime() - Tr.busy[l] < TR_WAIT) then
    return
  end
  Tr.busy[l] = GetTime()
  local wait = { key = key, at = GetTime(), line = l, id = id }
  Tr.wait[Tr.short(p)] = wait
  Tr.byID[id] = wait
  PM.refresh(key)
  if SetItemRef then
    pcall(SetItemRef, "addon:claudechat:tr:" .. id .. ":0", "[" .. L"Translate" .. "]", "LeftButton", DEFAULT_CHAT_FRAME)
  end
end

-- The answer goes right under its original line; without one [Translate] comes back.
function Tr.finish(wait, ok, text)
  Tr.busy[wait.line] = nil
  Tr.byID[wait.id] = nil
  for name, w in pairs(Tr.wait) do
    if w == wait then
      Tr.wait[name] = nil
    end
  end
  local p = PM.get(wait.key)
  if p and ok and type(text) == "string" and text ~= "" then
    Tr.done[wait.line] = true
    PM.add(p, "t", text, nil, wait.line)
  elseif p then
    PM.refresh(wait.key)
  end
end

-- AI Chat's announcement (see above). From the first one on, the chat line is not parsed.
function Tr.answer(id, ok, text)
  Tr.events = true
  local wait = Tr.byID[tonumber(id)]
  if wait then
    Tr.finish(wait, ok, text)
  end
end

function Tr.mirror(_, text)
  if Tr.events or not next(Tr.wait) or type(text) ~= "string" or UI.secret(text) then
    return
  end
  local who, body = text:match("^|cffd97757Claude|r |cff8a8a8a(.-):|r (.*)$")
  local wait = who and Tr.wait[who:lower()]
  if wait then
    Tr.finish(wait, GetTime() - wait.at <= TR_WAIT, body)
  end
end

function Tr.hook()
  if Tr.hooked or not (isLoaded and isLoaded("ClaudeChat")) then
    return
  end
  Tr.hooked = true
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local frame = _G["ChatFrame" .. i]
    if frame and frame.AddMessage then
      hooksecurefunc(frame, "AddMessage", Tr.mirror)
    end
  end
  if EventRegistry and EventRegistry.RegisterCallback then
    -- Registered with an owner, the callback gets the owner first: accept it with or without.
    pcall(EventRegistry.RegisterCallback, EventRegistry, "ClaudeChat.Translation", function(first, ...)
      if first == Tr then
        Tr.answer(...)
      else
        Tr.answer(first, ...)
      end
    end, Tr)
  end
end

---------------------------------------------------------------------------
-- Copy popup (WhispersCopy), player note popup (WhispersNote), and quick menu (WhispersMenu)
---------------------------------------------------------------------------

function Copy.create()
  local f = UI.panel("WhispersCopy", 360, 140, "copyPos", { "CENTER", "CENTER", 0, 110 })
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f.title:SetText(L"Copy text")
  local box = UI.box(f, 336, 72)
  box:SetPoint("TOPLEFT", 12, -34)
  box:SetPoint("BOTTOMRIGHT", -12, 28)
  box:EnableMouse(true)
  local scroll = CreateFrame("ScrollFrame", nil, box)
  scroll:SetPoint("TOPLEFT", 6, -5)
  scroll:SetPoint("BOTTOMRIGHT", -6, 5)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", PM.wheel)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetAutoFocus(false)
  edit:SetFontObject(Font.chat)
  edit:SetWidth(320)
  scroll:SetScrollChild(edit)
  box:SetScript("OnMouseDown", function()
    edit:SetFocus()
  end)
  edit:HookScript("OnEditFocusGained", function()
    box:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
  end)
  edit:HookScript("OnEditFocusLost", function()
    box:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
  end)
  edit:SetScript("OnEscapePressed", function()
    edit:ClearFocus()
    f:Hide()
  end)
  f.edit = edit
  f.hint = f:CreateFontString(nil, "OVERLAY")
  f.hint:SetFontObject(Font.small)
  f.hint:SetPoint("BOTTOMLEFT", 12, 10)
  f.hint:SetText(L"Press Ctrl+C to copy, Esc to close")
  Copy.frame = f
  f:Hide()
  return f
end

function Copy.open(text)
  local f = Copy.frame or Copy.create()
  f.edit:SetText(tostring(text or ""))
  f:Show()
  f:Raise()
  f.edit:SetFocus()
  if f.edit.SetCursorPosition then
    f.edit:SetCursorPosition(0)
  end
  if f.edit.HighlightText then
    f.edit:HighlightText()
  end
end

function Copy.noteCreate()
  local f = UI.panel("WhispersNote", 300, 108, "notePos", { "CENTER", "CENTER", 0, 120 })
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f.input = UI.input(f)
  f.input:SetMaxLetters(80)
  f.input.bg:SetPoint("TOPLEFT", 12, -38)
  f.input.bg:SetPoint("TOPRIGHT", -12, -38)
  f.save = UI.button(f, L"Save", 80, function()
    local p = PM.get(f.key)
    if p then
      PM.setNote(p, f.input:GetText())
    end
    f.input:ClearFocus()
    f:Hide()
  end)
  f.save:SetPoint("BOTTOMRIGHT", -12, 10)
  f.clear = UI.button(f, L"Clear", 80, function()
    local p = PM.get(f.key)
    if p then
      PM.setNote(p, "")
    end
    f.input:SetText("")
    f.input:ClearFocus()
    f:Hide()
  end)
  f.clear:SetPoint("RIGHT", f.save, "LEFT", -6, 0)
  f.input:SetScript("OnEnterPressed", function()
    f.save:Click()
  end)
  f.input:SetScript("OnEscapePressed", function()
    f.input:ClearFocus()
    f:Hide()
  end)
  Copy.note = f
  f:Hide()
  return f
end

function Copy.openNote(key)
  local p = PM.get(key)
  if not p then
    return
  end
  local f = Copy.note or Copy.noteCreate()
  f.key = key
  f.title:SetText(string.format(L"Player note: %s", PM.shortName(p)))
  f.input:SetText(p.note or "")
  f:Show()
  f:Raise()
  f.input:SetFocus()
  if f.input.HighlightText then
    f.input:HighlightText()
  end
end

function Menu.setRowText(b, text)
  b:SetText(text)
  b.label:SetText(text)
end

function Menu.create()
  local catcher = CreateFrame("Button", nil, UIParent)
  catcher:SetFrameStrata("FULLSCREEN_DIALOG")
  catcher:SetAllPoints(UIParent)
  catcher:Hide()
  local m = CreateFrame("Frame", "WhispersMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  m:SetFrameStrata("TOOLTIP")
  m:SetClampedToScreen(true)
  m:EnableMouse(true)
  UI.backdrop(m, 0.96)
  m.rows = Menu.rows
  catcher:SetScript("OnClick", function()
    m:Hide()
  end)
  m:SetScript("OnShow", function()
    catcher:Show()
  end)
  m:SetScript("OnHide", function()
    catcher:Hide()
    Menu.confirmKey, Menu.confirmAt = nil, nil
  end)
  tinsert(UISpecialFrames, "WhispersMenu")
  Menu.frame, Menu.catcher = m, catcher
  m:Hide()
  return m
end

function Menu.row(i)
  local b = Menu.rows[i]
  if b then
    return b
  end
  local m = Menu.frame or Menu.create()
  b = CreateFrame("Button", nil, m)
  b:SetHeight(22)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.22)
  local label = b:CreateFontString(nil, "OVERLAY")
  label:SetFontObject(Font.chat)
  label:SetPoint("LEFT", 8, 0)
  label:SetPoint("RIGHT", -8, 0)
  label:SetJustifyH("LEFT")
  label:SetWordWrap(false)
  b:SetFontString(label)
  b.label = label
  Menu.rows[i] = b
  return b
end

function Menu.open(key, owner)
  local p = PM.get(key)
  if not p then
    return
  end
  local m = Menu.frame or Menu.create()
  if m:IsShown() and m.key == key and Menu.owner == owner then
    m:Hide()
    return
  end
  m.key = key
  Menu.owner = owner
  Menu.confirmKey, Menu.confirmAt = nil, nil
  local info = PM.presence(p)
  local items = {}

  if not p.bn or info.gameAccountID then
    items[#items + 1] = { L"Invite to group", function()
      m:Hide()
      if p.bn then
        local bnInv = (type(BNInviteFriend) == "function" and BNInviteFriend)
          or (C_BattleNet and type(C_BattleNet.InviteFriend) == "function" and C_BattleNet.InviteFriend)
        if bnInv and info.gameAccountID then
          pcall(bnInv, info.gameAccountID)
        end
      else
        local inv = (C_PartyInfo and type(C_PartyInfo.InviteUnit) == "function" and C_PartyInfo.InviteUnit)
          or (type(InviteUnit) == "function" and InviteUnit)
        if inv then
          pcall(inv, p.name)
        end
      end
    end }
  end

  if not p.bn then
    items[#items + 1] = { L"Player info (/who)", function()
      m:Hide()
      PM.whoKey = p.key
      local sendWho = (C_FriendList and type(C_FriendList.SendWho) == "function" and C_FriendList.SendWho)
        or (type(SendWho) == "function" and SendWho)
      if sendWho then
        pcall(sendWho, PM.shortName(p))
      end
    end }
  end

  items[#items + 1] = { p.note and L"Edit note" or L"Add note", function()
    m:Hide()
    Copy.openNote(key)
  end }

  items[#items + 1] = { p.pinned and L"Unpin conversation" or L"Pin conversation", function()
    m:Hide()
    PM.togglePin(p)
  end }

  if not p.bn and not PM.isFriend(p) then
    items[#items + 1] = { L"Add friend", function()
      m:Hide()
      local add = (C_FriendList and type(C_FriendList.AddFriend) == "function" and C_FriendList.AddFriend)
        or (type(AddFriend) == "function" and AddFriend)
      if add then
        pcall(add, p.name)
      end
    end }
  end

  items[#items + 1] = { L"Copy name", function()
    m:Hide()
    Copy.open(p.bn and (p.tag or PM.shortName(p)) or p.name)
  end }

  if not p.bn then
    items[#items + 1] = { L"Ignore player", function()
      m:Hide()
      local ign = (C_FriendList and type(C_FriendList.AddIgnore) == "function" and C_FriendList.AddIgnore)
        or (type(AddIgnore) == "function" and AddIgnore)
      if ign then
        pcall(ign, p.name)
      end
    end }
  end

  items[#items + 1] = { L"Delete conversation", function(row)
    local now = GetTime()
    if Menu.confirmKey == key and now - (Menu.confirmAt or 0) < 4 then
      Menu.confirmKey, Menu.confirmAt = nil, nil
      PM.forget(key)
      m:Hide()
      List.refresh()
      return
    end
    Menu.confirmKey, Menu.confirmAt = key, now
    Menu.setRowText(row, L"|cffff6060Sure? Click again|r")
    C_Timer.After(4, function()
      if Menu.confirmAt == now and m:IsShown() and m.key == key then
        Menu.confirmKey, Menu.confirmAt = nil, nil
        Menu.setRowText(row, L"Delete conversation")
      end
    end)
  end }

  local maxW = 150
  for i, item in ipairs(items) do
    local b = Menu.row(i)
    Menu.setRowText(b, item[1])
    b:SetScript("OnClick", item[2])
    maxW = math.max(maxW, math.ceil((b.label:GetStringWidth() or 0) + 22))
    b:Show()
  end
  for i = #items + 1, #Menu.rows do
    Menu.rows[i]:Hide()
  end
  for i = 1, #items do
    local b = Menu.rows[i]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
    b:SetWidth(maxW - 8)
  end
  m:SetSize(maxW, #items * 22 + 8)
  m:ClearAllPoints()
  if owner then
    m:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  else
    m:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
  m:Show()
  m:Raise()
end

---------------------------------------------------------------------------
-- Conversation list: everyone with saved history, pinned on top, newest first (/pm
-- alone, the PM button on the strip, the addon compartment). Right-click: player menu.
---------------------------------------------------------------------------

function List.when(t)
  t = tonumber(t) or time()
  local day = date("%Y%m%d", t)
  if day == date("%Y%m%d", time()) then
    return PM.clock(t)
  end
  if day == date("%Y%m%d", time() - 86400) then
    return L"Yesterday"
  end
  return date("%d.%m", t)
end

function List.matches(p, query)
  if UI.fold(PM.shortName(p)):find(query, 1, true) then
    return true
  end
  if p.note and UI.fold(p.note):find(query, 1, true) then
    return true
  end
  for _, l in ipairs(p.lines) do
    if UI.fold(l.m):find(query, 1, true) then
      return true
    end
  end
  return false
end

function List.click(r, mouse)
  local p = PM.get(r.key)
  if not p then
    return
  end
  if mouse == "RightButton" then
    Menu.open(r.key, r)
    return
  end
  PM.open(p, true)
end

function List.row(i)
  local r = List.rows[i]
  if r then
    return r
  end
  local f = List.frame
  r = CreateFrame("Button", nil, f.content)
  r:SetHeight(List.ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.16)
  local sep = r:CreateTexture(nil, "ARTWORK")
  sep:SetHeight(1)
  sep:SetPoint("BOTTOMLEFT", 4, 0)
  sep:SetPoint("BOTTOMRIGHT", -4, 0)
  sep:SetColorTexture(1, 1, 1, 0.06)
  r.pinBar = r:CreateTexture(nil, "OVERLAY")
  r.pinBar:SetWidth(2)
  r.pinBar:SetPoint("TOPLEFT", 0, -2)
  r.pinBar:SetPoint("BOTTOMLEFT", 0, 2)
  r.pinBar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
  r.pinBar:Hide()
  r.dot = r:CreateTexture(nil, "OVERLAY")
  r.dot:SetSize(6, 6)
  r.dot:SetPoint("LEFT", r, "TOPLEFT", 6, -12)
  r.time = r:CreateFontString(nil, "OVERLAY")
  r.time:SetFontObject(Font.small)
  r.time:SetPoint("TOPRIGHT", -6, -6)
  r.name = r:CreateFontString(nil, "OVERLAY")
  r.name:SetFontObject(Font.buttonHi)
  r.name:SetPoint("LEFT", r.dot, "RIGHT", 5, 0)
  r.name:SetPoint("RIGHT", r.time, "LEFT", -6, 0)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.preview = r:CreateFontString(nil, "OVERLAY")
  r.preview:SetFontObject(Font.small)
  r.preview:SetPoint("TOPLEFT", 6, -22)
  r.preview:SetPoint("RIGHT", -6, 0)
  r.preview:SetJustifyH("LEFT")
  r.preview:SetWordWrap(false)
  r:SetScript("OnClick", List.click)
  r:SetScript("OnMouseWheel", function(_, delta)
    PM.wheel(f.scroll, delta)
  end)
  List.rows[i] = r
  return r
end

function List.refresh()
  local f = List.frame
  if not (f and f:IsShown()) then
    return
  end
  local query = UI.fold(strtrim(f.search:GetText() or ""))
  f.placeholder:SetShown(query == "")
  local people, total = {}, 0
  for _, p in pairs(PM.store()) do
    if #p.lines > 0 or PM.openState(p.key) or p.pinned or p.note then
      total = total + 1
      if query == "" or List.matches(p, query) then
        people[#people + 1] = p
      end
    end
  end
  table.sort(people, function(a, b)
    if (a.pinned and true or false) ~= (b.pinned and true or false) then
      return a.pinned and true or false
    end
    return (a.last or 0) > (b.last or 0)
  end)
  local width = f.scroll:GetWidth() or 0
  if width < 50 then
    width = f:GetWidth() - 16
  end
  f.content:SetWidth(width)
  for i, p in ipairs(people) do
    local r = List.row(i)
    r.key = p.key
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -(i - 1) * List.ROW_H)
    r:SetWidth(width)
    r.pinBar:SetShown(p.pinned and true or false)
    local info = PM.presence(p)
    local col = STATUS_COLOR[info.status or "offline"] or STATUS_COLOR.offline
    r.dot:SetColorTexture(col[1], col[2], col[3], 1)
    local unread = PM.unreadOf(p.key)
    local pin = p.pinned and "|cffd97757* |r" or ""
    r.name:SetText(pin .. PM.nameColor(p) .. (PM.live[p.key] or PM.shortName(p)) .. "|r"
      .. (unread > 0 and (" |cffffd200(" .. unread .. ")|r") or "")
      .. PM.subText(p, info))
    local last = p.lines[#p.lines]
    r.time:SetText(last and List.when(last.t) or "")
    if last then
      r.preview:SetText((last.d == "o" and (L"You:" .. " ") or "") .. UI.preview(last.m, 60))
    else
      r.preview:SetText("")
    end
    r:Show()
  end
  for i = #people + 1, #List.rows do
    List.rows[i]:Hide()
  end
  f.content:SetHeight(math.max(1, #people * List.ROW_H))
  f.count:SetText(string.format(L"Shown: %d / %d", #people, total))
end

-- Several changes in one frame (a whisper, its tab, its window) give one refresh.
function List.changed()
  local f = List.frame
  if not (f and f:IsShown()) or List.queued then
    return
  end
  List.queued = true
  C_Timer.After(0, function()
    List.queued = nil
    List.refresh()
  end)
end

function List.create()
  local f = UI.panel("WhispersList", 320, 400, "listPos", { "CENTER", "CENTER", 280, 40 })
  List.frame = f
  f.title:SetText(L"Conversations")
  f.search = UI.input(f)
  f.search.bg:SetPoint("TOPLEFT", 10, -34)
  f.search.bg:SetPoint("TOPRIGHT", -10, -34)
  f.search:SetScript("OnTextChanged", List.refresh)
  f.search:SetScript("OnEnterPressed", f.search.ClearFocus)
  f.search:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  f.placeholder = f.search.bg:CreateFontString(nil, "OVERLAY")
  f.placeholder:SetFontObject(Font.small)
  f.placeholder:SetPoint("LEFT", 7, 0)
  f.placeholder:SetText(L"Search: name, note or message")
  f.scroll = CreateFrame("ScrollFrame", nil, f)
  f.scroll:SetPoint("TOPLEFT", 8, -64)
  f.scroll:SetPoint("BOTTOMRIGHT", -8, 38)
  f.content = CreateFrame("Frame", nil, f.scroll)
  f.content:SetSize(10, 10)
  f.scroll:SetScrollChild(f.content)
  f.scroll:EnableMouseWheel(true)
  f.scroll:SetScript("OnMouseWheel", PM.wheel)
  f.count = f:CreateFontString(nil, "OVERLAY")
  f.count:SetFontObject(Font.small)
  f.count:SetPoint("BOTTOMLEFT", 12, 16)
  f.settings = UI.button(f, L"Settings", 90, function()
    Opt.toggle()
  end)
  f.settings:SetPoint("BOTTOMRIGHT", -10, 10)
  f:Hide()
  return f
end

function List.toggle()
  local f = List.frame or List.create()
  if f:IsShown() then
    f:Hide()
  else
    f:Show()
    List.refresh()
  end
end

---------------------------------------------------------------------------
-- Settings window (/pm settings, the button in the conversation list)
---------------------------------------------------------------------------

Opt.LANGS = { "auto", "tr", "en" }
Opt.LANG_NAMES = { tr = "Türkçe", en = "English" }
Opt.WORDS = { settings = true, options = true, config = true, ayarlar = true, ayar = true }
Opt.ROWS = {
  { tab = "general", kind = "cycle", key = "lang", label = "Language / Dil",
    help = "Interface language. Auto: Turkish when the game is in Turkish or WoWTR is loaded, otherwise English. Changing it reloads the interface." },
  { tab = "general", kind = "check", key = "sharedHistory", label = "Shared history across characters",
    help = "Keep conversations, pins and player notes shared across all characters on this account. Open windows and tabs stay per character." },
  { tab = "general", kind = "check", key = "keepHistory", label = "Keep history after closing",
    help = "Closing a window keeps the last 100 lines with that person; they show again when the window opens. When off, closing the window deletes the conversation." },
  { tab = "general", kind = "check", key = "listButton", label = "PM button above the chat box",
    help = "A small PM button at the start of the tab strip opens the conversation list: everyone you whispered with, newest first, with search. Drag it to move the strip." },
  { tab = "general", kind = "check", key = "translate", label = "[Translate] on incoming lines (AI Chat)",
    help = "When the AI Chat addon is loaded, incoming lines get a [Translate] link and AI Chat does the translation (the WoW AI Bridge app must be running). Without AI Chat this setting does nothing." },
  { tab = "windows", kind = "cycle", key = "incoming", label = "Incoming whisper",
    help = "When someone writes to you: open their window, or only show their tab in the strip. A window you minimized stays minimized and its tab blinks.",
    options = {
      { "combat", "Open window, tab in combat" },
      { "always", "Always open window" },
      { "tab", "Only show a tab" },
    } },
  { tab = "windows", kind = "check", key = "strangerTab", default = false, label = "Strangers go to a tab only",
    help = "Whispers from people outside your friends, Battle.net, guild, group and past conversations only create a tab instead of opening a window." },
  { tab = "windows", kind = "check", key = "combatHide", label = "Hide open windows in combat",
    help = "Temporarily hides open PM windows when combat starts and brings them back as soon as combat ends." },
  { tab = "windows", kind = "check", key = "outgoingOpens", label = "Open a window for /w too",
    help = "When you type /w name message in the normal chat box, that person's PM window opens too (in combat, only its tab)." },
  { tab = "windows", kind = "step", key = "idleAlpha", label = "Idle window opacity",
    help = "Opacity of a PM window while the mouse is away and you are not typing in it. 100% keeps windows solid." },
  { tab = "windows", kind = "step", key = "fontSize", label = "Text size",
    help = "Text size in PM windows. Left-click makes it bigger, right-click smaller." },
  { tab = "alerts", kind = "check", key = "hideChat", label = "Hide whispers from the normal chat",
    help = "Whispers show only in PM windows. GM whispers stay in the chat too, and the reply key (R) still answers the last person." },
  { tab = "alerts", kind = "check", key = "replyKey", label = "Reply key (R) opens PM window",
    help = "Pressing R opens and focuses the last person's PM window instead of typing in the normal chat box." },
  { tab = "alerts", kind = "check", key = "blink", label = "Blink the tab on new messages",
    help = "A message from someone whose window is minimized makes their tab blink orange; the number is the unread count." },
  { tab = "alerts", kind = "check", key = "sound", label = "Play a sound on new messages",
    help = "The game's whisper sound. Quiet for 5 seconds when one person sends several messages in a row." },
  { tab = "alerts", kind = "check", key = "toast", label = "Short notice when a message goes to a tab",
    help = "A message that arrives while its window is not open (minimized or in combat) shows at the top of the screen for a few seconds: who and the first line. Click it to open the window." },
}

function Opt.value(r)
  if r.kind == "check" then
    if r.default == false then
      return DB[r.key] == true
    end
    return DB[r.key] ~= false
  end
  if r.kind == "step" then
    if r.key == "idleAlpha" then
      return (DB.idleAlpha or DEFAULT_ALPHA) .. "%"
    end
    return DB.fontSize
  end
  if r.key == "lang" then
    if DB.lang == "tr" or DB.lang == "en" then
      return Opt.LANG_NAMES[DB.lang]
    end
    return L"Auto" .. " (" .. Opt.LANG_NAMES[UI.autoLang()] .. ")"
  end
  local want = DB[r.key] or r.options[1][1]
  for _, o in ipairs(r.options) do
    if o[1] == want then
      return L(o[2])
    end
  end
  return L(r.options[1][2])
end

-- Index of the current value in a list; step moves forward (1) or back (-1).
function Opt.next(list, current, step, field)
  local index = 1
  for i, v in ipairs(list) do
    if (field and v[field] or v) == current then
      index = i
    end
  end
  return list[(index - 1 + step) % #list + 1]
end

-- Check rows default to on unless default == false.
function Opt.change(r, step)
  if r.kind == "check" then
    if r.default == false then
      if DB[r.key] == true then
        DB[r.key] = nil
      else
        DB[r.key] = true
      end
    elseif DB[r.key] == false then
      DB[r.key] = nil
    else
      DB[r.key] = false
    end
    if r.key == "blink" or r.key == "listButton" then
      Strip.refresh()
    elseif r.key == "translate" then
      PM.redrawAll()
    elseif r.key == "sharedHistory" then
      for key, w in pairs(PM.windows) do
        if w:IsShown() and not PM.get(key) then
          w._hovered = false
          w.input:ClearFocus()
          w:Hide()
        end
      end
      PM.restore()
      PM.redrawAll()
      List.refresh()
    end
  elseif r.kind == "step" then
    if r.key == "idleAlpha" then
      DB.idleAlpha = math.max(25, math.min(100, (DB.idleAlpha or DEFAULT_ALPHA) + step * 15))
      PM.refreshAlphas()
    else
      DB.fontSize = math.max(10, math.min(18, DB.fontSize + step))
      UI.setupFonts()
      PM.redrawAll()
    end
  elseif r.key == "lang" then
    local want = Opt.next(Opt.LANGS, DB.lang or "auto", step)
    if want == "auto" then
      DB.lang = nil
    else
      DB.lang = want
    end
    ReloadUI()
    return
  else
    local want = Opt.next(r.options, DB[r.key] or r.options[1][1], step, 1)[1]
    if want == r.options[1][1] then
      DB[r.key] = nil
    else
      DB[r.key] = want
    end
  end
  Opt.refresh()
end

function Opt.selectTab(tabId)
  Opt.tab = tabId
  Opt.setHelp(nil)
  Opt.refresh()
end

function Opt.refresh()
  local f = Opt.frame
  if not f then
    return
  end
  for _, b in ipairs(f.tabs) do
    local active = b.tab == Opt.tab
    if b.SetBackdropColor then
      if active then
        b:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.3)
        b:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
      else
        b:SetBackdropColor(0.12, 0.12, 0.14, 0.95)
        b:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
      end
    end
  end
  local y = -68
  for _, row in ipairs(f.rows) do
    local r = row.def
    local value = Opt.value(r)
    if r.kind == "check" then
      row.mark:SetShown(value)
    elseif r.kind == "step" then
      row.value:SetText(tostring(value))
    else
      row.control:SetText(value)
    end
    if r.tab == Opt.tab then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 10, y)
      row:SetPoint("RIGHT", f, "RIGHT", -10, 0)
      row:Show()
      y = y - 26
    else
      row:Hide()
    end
  end
  f.help:ClearAllPoints()
  f.help:SetPoint("TOPLEFT", 14, y - 6)
  f.help:SetPoint("RIGHT", f, "RIGHT", -14, 0)
  f:SetHeight(-y + 6 + 48 + 44)
end

function Opt.setHelp(text)
  local f = Opt.frame
  if f then
    f.help:SetText(text and L(text) or L"Commands: /pm <name> [message] opens that person's window, /pm alone the conversation list, /whispers settings this window. Tabs: click to open, right-click to close, drag to move the strip.")
  end
end

function Opt.row(f, r)
  local row = CreateFrame("Button", nil, f)
  row.def = r
  row:SetHeight(24)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.05)
  row.label = row:CreateFontString(nil, "OVERLAY")
  row.label:SetFontObject(Font.buttonHi)
  row.label:SetJustifyH("LEFT")
  row.label:SetWordWrap(false)
  row.label:SetText(L(r.label))
  local onRowClick = function(_, mouse)
    Opt.change(r, mouse == "RightButton" and -1 or 1)
  end
  if r.kind == "check" then
    row.box = UI.box(row, 14, 14)
    row.box:SetPoint("LEFT", 4, 0)
    row.mark = row.box:CreateTexture(nil, "OVERLAY")
    row.mark:SetPoint("TOPLEFT", 3, -3)
    row.mark:SetPoint("BOTTOMRIGHT", -3, 3)
    row.mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    row.label:SetPoint("LEFT", row.box, "RIGHT", 8, 0)
    row.label:SetPoint("RIGHT", -4, 0)
  elseif r.kind == "step" then
    row.control = CreateFrame("Frame", nil, row)
    row.control:SetSize(90, 20)
    local minus = UI.button(row.control, "-", 22, function()
      Opt.change(r, -1)
    end)
    minus:SetPoint("LEFT")
    local plus = UI.button(row.control, "+", 22, function()
      Opt.change(r, 1)
    end)
    plus:SetPoint("RIGHT")
    row.value = row.control:CreateFontString(nil, "OVERLAY")
    row.value:SetFontObject(Font.buttonHi)
    row.value:SetPoint("CENTER")
  else
    row.control = UI.button(row, "", 200, onRowClick)
    row.control:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.control:HookScript("OnEnter", function()
      Opt.setHelp(r.help)
    end)
  end
  if row.control then
    row.control:SetPoint("RIGHT", -4, 0)
    row.label:SetPoint("LEFT", 4, 0)
    row.label:SetPoint("RIGHT", row.control, "LEFT", -8, 0)
  end
  row:SetScript("OnClick", onRowClick)
  row:SetScript("OnEnter", function()
    Opt.setHelp(r.help)
  end)
  row:SetScript("OnLeave", function()
    Opt.setHelp(nil)
  end)
  return row
end

-- Two clicks within 4 seconds delete every conversation in the active store.
function Opt.wipeClick()
  local f = Opt.frame
  local now = GetTime()
  if Opt.confirmAt and now - Opt.confirmAt < 4 then
    Opt.confirmAt = nil
    for _, w in pairs(PM.windows) do
      w._hovered = false
      w.input:ClearFocus()
      w:Hide()
    end
    wipe(PM.store())
    if DB.sharedHistory ~= false then
      wipe(CDB.people)
    end
    wipe(CDB.states)
    wipe(CDB.tabs)
    wipe(PM.combatHidden)
    Strip.refresh()
    List.refresh()
    f.wipe:SetText(L"Delete all history")
    UI.say(L"All whisper history deleted.")
    return
  end
  Opt.confirmAt = now
  f.wipe:SetText(L"|cffff6060Sure? Click again|r")
  C_Timer.After(4, function()
    if Opt.confirmAt == now then
      Opt.confirmAt = nil
      f.wipe:SetText(L"Delete all history")
    end
  end)
end

function Opt.create()
  local f = UI.panel("WhispersSettings", 460, 100, "optPos", { "CENTER", "CENTER", 0, 80 })
  Opt.frame = f
  f.title:SetText(L"Whispers: settings")
  f.tabs = {}
  local tabDefs = {
    { "general", L"General" },
    { "windows", L"Windows & combat" },
    { "alerts", L"Alerts & chat" },
  }
  local tabW = math.floor((460 - 24 - 12) / 3)
  for i, td in ipairs(tabDefs) do
    local b = UI.button(f, td[2], tabW, function()
      Opt.selectTab(td[1])
    end)
    b:SetHeight(22)
    b.tab = td[1]
    if i == 1 then
      b:SetPoint("TOPLEFT", 12, -36)
    else
      b:SetPoint("LEFT", f.tabs[i - 1], "RIGHT", 6, 0)
    end
    f.tabs[i] = b
    Opt.tabButtons[i] = b
  end
  f.rows = {}
  for _, r in ipairs(Opt.ROWS) do
    f.rows[#f.rows + 1] = Opt.row(f, r)
  end
  f.help = f:CreateFontString(nil, "OVERLAY")
  f.help:SetFontObject(Font.small)
  f.help:SetHeight(48)
  f.help:SetJustifyH("LEFT")
  f.help:SetJustifyV("TOP")
  local reset = UI.button(f, L"Reset strip", 120, function()
    CDB.stripPos = nil
    Strip.place()
  end)
  reset:SetPoint("BOTTOMLEFT", 12, 12)
  f.wipe = UI.button(f, L"Delete all history", 150, Opt.wipeClick)
  f.wipe:SetPoint("LEFT", reset, "RIGHT", 6, 0)
  local list = UI.button(f, L"Conversations", 120, function()
    List.toggle()
  end)
  list:SetPoint("BOTTOMRIGHT", -12, 12)
  Opt.setHelp(nil)
  Opt.refresh()
  f:Hide()
  return f
end

function Opt.toggle()
  local f = Opt.frame or Opt.create()
  if f:IsShown() then
    f:Hide()
  else
    Opt.refresh()
    f:Show()
  end
end

---------------------------------------------------------------------------
-- Page in the game's Options > AddOns list (like WoWTR's): a short intro and buttons
-- that close the game's menus and open the addon's own windows. The settings themselves
-- stay in the Whispers settings window.
---------------------------------------------------------------------------

function Opt.closeGameMenus()
  for _, f in ipairs({ SettingsPanel, InterfaceOptionsFrame, GameMenuFrame }) do
    if f and f.IsShown and f:IsShown() then
      pcall(HideUIPanel, f)
    end
  end
end

function Opt.panelText(parent, font, anchor, y)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFontObject(font)
  fs:SetPoint("TOPLEFT", anchor, anchor == parent and "TOPLEFT" or "BOTTOMLEFT", anchor == parent and 20 or 0, y)
  fs:SetPoint("RIGHT", parent, "RIGHT", -20, 0)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(true)
  return fs
end

function Opt.gamePanel()
  local modern = Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
  if Opt.category or not (modern or InterfaceOptions_AddCategory) then
    return
  end
  local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local version = (meta and meta(ADDON_NAME, "Version")) or ""
  local author = (meta and meta(ADDON_NAME, "Author")) or "berkegulec"
  local site = (meta and meta(ADDON_NAME, "X-Website")) or "https://github.com/berkegulec/wow-whispers"
  local name = L"Whispers"
  local p = CreateFrame("Frame")
  p.name = name
  p:Hide()
  local title = Opt.panelText(p, Font.title, p, -20)
  title:SetText("|cffd97757" .. name .. "|r  |cff8a8a8a" .. version .. "|r")
  local intro = Opt.panelText(p, Font.chat, title, -12)
  intro:SetText(L"Knight Online style private message windows: one small window per person, minimized to blinking tabs above the chat box. The settings are in the addon's own window.")
  local prev
  for _, b in ipairs({
    { L"Open settings", 130, function()
      if not (Opt.frame and Opt.frame:IsShown()) then
        Opt.toggle()
      end
    end },
    { L"Conversations", 130, function()
      if not (List.frame and List.frame:IsShown()) then
        List.toggle()
      end
    end },
  }) do
    local button = UI.button(p, b[1], b[2], function()
      Opt.closeGameMenus()
      b[3]()
    end)
    button:SetHeight(26)
    if prev then
      button:SetPoint("LEFT", prev, "RIGHT", 8, 0)
    else
      button:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -16)
    end
    prev = button
  end
  local hint = Opt.panelText(p, Font.small, intro, -58)
  hint:SetText(L"Shortcuts: /pm settings, /pm alone for the conversation list, /pm <name> for that person's window.")
  local credit = Opt.panelText(p, Font.small, hint, -10)
  credit:SetText("|cff8a8a8a" .. L"Made by: " .. "|r" .. author .. "  ·  " .. site:gsub("^https?://", ""))
  if modern then
    local category = Settings.RegisterCanvasLayoutCategory(p, name)
    Settings.RegisterAddOnCategory(category)
    Opt.category = category
  else
    InterfaceOptions_AddCategory(p)
    Opt.category = p
  end
end

---------------------------------------------------------------------------
-- Commands and loading
---------------------------------------------------------------------------

function PM.help()
  UI.say(L"/pm <name> [message]: opens that person's PM window; sends the message if you write one.")
  UI.say(L"/pm alone: the conversation list (every saved whisper). /whispers settings: settings. Tabs: click to open, right-click to close, drag to move the strip.")
end

-- /pm, /whispers, /fisilti: no word opens the conversation list, "settings" the settings;
-- otherwise the first word is a name, and the rest (if any) is whispered to them.
function PM.slash(msg)
  msg = strtrim(msg or "")
  local word, rest = msg:match("^(%S+)%s*(.-)$")
  local low = word and word:lower()
  if not word or low == "list" or low == "liste" then
    List.toggle()
    return
  end
  if Opt.WORDS[low] then
    Opt.toggle()
    return
  end
  if low == "help" or low == "yardim" or low == "yardım" then
    PM.help()
    return
  end
  local p = PM.person((word:gsub("^%l", string.upper)))
  if not p then
    return
  end
  if rest ~= "" then
    PM.send(p, rest)
  end
  PM.open(p, rest == "")
end

SLASH_WHISPERS1 = "/pm"
SLASH_WHISPERS2 = "/whispers"
SLASH_WHISPERS3 = "/fisilti"
SlashCmdList.WHISPERS = function(msg)
  if DB then
    PM.slash(msg)
  end
end

function Whispers_Compartment()
  if DB then
    List.toggle()
  end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, ...)
  local handler = PM.events[event]
  if handler then
    handler(event, ...)
  elseif event == "ADDON_LOADED" and ... == ADDON_NAME then
    self:UnregisterEvent("ADDON_LOADED")
    PM.loadDB()
    UI.setupFonts()
    PM.prune()
    pcall(Opt.gamePanel) -- Esc > Options > AddOns: Whispers page
  elseif event == "PLAYER_LOGIN" then
    self:UnregisterEvent("PLAYER_LOGIN")
    if not DB then
      return
    end
    for name in pairs(PM.events) do
      self:RegisterEvent(name)
    end
    PM.scanGuild()
    PM.restore()
    PM.hookLinks()
    Tr.hook()
    -- One frame later, after every addon's PLAYER_LOGIN: AI Chat's own filter (which
    -- remembers lines for [Translate]) must come before ours in the chain.
    C_Timer.After(0, Chat.install)
  end
end)
