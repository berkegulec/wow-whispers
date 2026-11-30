"""Offline test for the Whispers addon (Whispers/Whispers.lua + Locale_tr.lua).

1. Locale: every interface text (L"..." and the settings table) has a Turkish text in
   Locale_tr.lua, no unused keys, keys are English (no Turkish letters), %s/%d, |c...|r
   and line breaks match.
2. Turkish run (enUS client with WoWTR loaded, AI Chat loaded): loads the addon against a
   mocked WoW UI and drives it like the chat frame would: incoming whisper opens a window
   (hidden from the chat, sound, R target, no keyboard grab), WhatsApp style bubbles
   (theirs left, yours right in another color, width limit, day pill, few messages at the
   bottom), minimize to a tab, message while minimized (count, blink, toast), toast click,
   sending from the window and the server echo, shift-click item link, clickable URLs and
   Discord invites (copy popup, right-click plain copy, Shift+right-click full log),
   presence dot colors (online/away/offline), Battle.net game/zone text, /who update,
   header hover tooltip, header more button and right-click player menu (invite, /who,
   notes, pin/unpin, friend, copy name, ignore, 2-click delete), combat auto-hide and
   restore, stranger filter, idle opacity, keyboard flow (R reply key, Tab/Shift+Tab,
   sent message history), /w from the normal chat, close with and without history, AFK and
   offline notices, GM and secret messages, Battle.net + AI Chat translation, /pm, tab
   rows, /reload restore, shared history across alt characters + legacy migration + 60-cap
   pin survival, the conversation list (pinned first, newest first, unread, note/message
   search without Turkish letters, PM button), 3-tab settings (all 16 rows), wipe, and
   language switch.
3. English run (enUS, no WoWTR): exercises windows, menus, notes, copy popup, list and all
   3 settings tabs, verifying zero Turkish letters anywhere on screen.

python tools/lua/whisperstest.py Whispers/Whispers.lua
"""
import ctypes
import os
import re
import sys

src_path = sys.argv[1]
src = open(src_path, encoding="utf-8").read()
tr_path = os.path.join(os.path.dirname(os.path.abspath(src_path)), "Locale_tr.lua")
tr_src = open(tr_path, encoding="utf-8").read()
sys.stdout.reconfigure(encoding="utf-8")
failed = False

# 1) Locale -----------------------------------------------------------------
LIT = r'"((?:[^"\\\n]|\\.)*)"'
TURKISH = re.compile(r"[çğıöşüÇĞİÖŞÜ]")


def strip_comments(text):
    out = []
    for line in text.split("\n"):
        res, quoted, j = "", False, 0
        while j < len(line):
            c = line[j]
            if c == "\\" and quoted:
                res += line[j:j + 2]
                j += 2
                continue
            if c == '"':
                quoted = not quoted
            if not quoted and line.startswith("--", j):
                break
            res += c
            j += 1
        out.append(res)
    return "\n".join(out)


code = strip_comments(src)
keys = []
for m in re.finditer(r"\bL" + LIT, code):
    keys.append(m.group(1))
a = code.index("Opt.ROWS = {")
rows = code[a:code.index("\n}\n", a)]
for m in re.finditer(r"(?:label|help) = " + LIT, rows):
    keys.append(m.group(1))
for m in re.finditer(r'\{\s*"\w+",\s*' + LIT + r"\s*\}", rows):
    keys.append(m.group(1))
keys = list(dict.fromkeys(keys))

tr = {}
for m in re.finditer(r"^  \[" + LIT + r"\] = " + LIT + r",$", tr_src, re.M):
    tr[m.group(1)] = m.group(2)

FMT = re.compile(r"%[-0-9.]*[sdfx%]")
problems = []
for k in keys:
    if k not in tr:
        problems.append("missing Turkish text: " + k)
    if TURKISH.search(k):
        problems.append("key is not English: " + k)
for k, v in tr.items():
    if k not in keys:
        problems.append("unused: " + k)
    if FMT.findall(k) != FMT.findall(v):
        problems.append(f"format codes differ: {k!r} -> {v!r}")
    if k.count("|c") != v.count("|c") or k.count("|r") != v.count("|r"):
        problems.append(f"color codes differ: {k!r} -> {v!r}")
    if k.count("\\n") != v.count("\\n"):
        problems.append(f"line breaks differ: {k!r} -> {v!r}")
for p in problems:
    print("FAIL  locale: " + p)
print(f"locale: {len(keys)} keys, {len(tr)} Turkish texts, {len(problems)} problems")
failed = failed or bool(problems)

# 2) and 3) Mocked UI ---------------------------------------------------------
prelude = r'''
local out = {}
local function log(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring((select(i, ...))) end out[#out+1] = table.concat(t, " ") end
local function check(label, ok) log((ok and "OK    " or "FAIL  ") .. label) end
local function noop() end

-- Unknown globals: an object whose fields and calls are all empty.
local loose
loose = setmetatable({}, { __index = function() return loose end, __call = function() return nil end })
local G = _G
setmetatable(G, { __index = function(_, k)
  if type(k) == "string" and k:match("^[A-Z]") and not k:match("^Whispers") then return loose end
end })

function strtrim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
date = os.date
local clock, now = 1800000000, 1000
function time() return clock end
function GetTime() return now end
local function advance(s) clock, now = clock + s, now + s end
local combat = false
function InCombatLockdown() return combat end
function UnitAffectingCombat() return combat end
local shiftDown = false
function IsShiftKeyDown() return shiftDown end
UNKNOWNOBJECT = "Unknown"
local playerName = "Rexxar"
local partyUnits = {}
function UnitName(u)
  if u == "player" then return playerName end
  return partyUnits[u] and partyUnits[u].name or nil
end
function UnitInParty(u) return partyUnits[u] ~= nil end
function UnitInRaid() return false end
function UnitIsConnected(u) return partyUnits[u] and partyUnits[u].connected ~= false or false end
function UnitIsAFK(u) return partyUnits[u] and partyUnits[u].afk == true or false end
function UnitIsDND(u) return partyUnits[u] and partyUnits[u].dnd == true or false end
function UnitLevel(u) return partyUnits[u] and partyUnits[u].level or 0 end
function UnitClass(u)
  local p = partyUnits[u]
  if p then return p.className, p.class end
end
function GetLocale() return LOCALE end
local loaded = { WoWTR = WOWTR, ClaudeChat = true }
C_AddOns = {
  IsAddOnLoaded = function(n) return loaded[n] and true or false end,
  GetAddOnInfo = function(n) if loaded[n] then return n, n, "", true, nil end return nil, nil, nil, false, "MISSING" end,
  GetAddOnMetadata = function(n, key)
    local meta = { Version = "0.2.0", Author = "berkegulec", ["X-Website"] = "https://github.com/berkegulec/wow-whispers" }
    return meta[key]
  end,
}
ClaudeChatDB = {}
function Ambiguate(name) return (tostring(name or ""):gsub("%-Forever$", "")) end
function GetPlayerInfoByGUID(guid)
  if guid == "Player-1-HUNTER" then return "Hunter", "HUNTER" end
  if guid == "Player-1-MAGE" then return "Mage", "MAGE" end
  if guid == "Player-1-WARRIOR" then return "Warrior", "WARRIOR" end
end
RAID_CLASS_COLORS = {
  HUNTER = { r = 0.67, g = 0.83, b = 0.45 },
  MAGE = { r = 0.25, g = 0.78, b = 0.92 },
  WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
}
ChatTypeInfo = {
  WHISPER = { r = 1, g = 0.5, b = 1 }, WHISPER_INFORM = { r = 1, g = 0.5, b = 1 },
  BN_WHISPER = { r = 0, g = 1, b = 0.96 }, BN_WHISPER_INFORM = { r = 0, g = 1, b = 0.96 },
}

-- Friends, /who, ignore, guild and party invites
local friends, friendGUIDs, addedFriends, ignoredPlayers, whoQueries, whoResults = {}, {}, {}, {}, {}, {}
C_FriendList = {
  GetFriendInfo = function(name)
    if not name then return nil end
    return friends[name] or friends[Ambiguate(name)]
  end,
  IsFriend = function(guid) return guid and friendGUIDs[guid] == true or false end,
  AddFriend = function(name) addedFriends[#addedFriends + 1] = name end,
  AddIgnore = function(name) ignoredPlayers[#ignoredPlayers + 1] = name end,
  SendWho = function(q) whoQueries[#whoQueries + 1] = q end,
  GetNumWhoResults = function() return #whoResults, #whoResults end,
  GetWhoInfo = function(i) return whoResults[i] end,
}
AddFriend = C_FriendList.AddFriend
AddIgnore = C_FriendList.AddIgnore
SendWho = C_FriendList.SendWho

local guildName = "Warsong Clan"
local guildMembers = {}
function GetGuildInfo(u) if u == "player" and #guildMembers > 0 then return guildName end end
function GetNumGuildMembers() return #guildMembers, #guildMembers end
function GetGuildRosterInfo(i)
  local m = guildMembers[i]
  if m then
    return m.name, m.rank or "Member", 2, m.level or 80, m.className or "Warrior", m.zone or "", "", "", m.online ~= false, m.status or 0, m.class or "WARRIOR"
  end
end
function IsGuildMember(arg)
  local s = Ambiguate(tostring(arg or "")):lower()
  for _, m in ipairs(guildMembers) do
    if Ambiguate(m.name):lower() == s or m.name:lower() == tostring(arg or ""):lower() then return true end
  end
  return false
end

local invited = {}
local function recordInvite(name) invited[#invited + 1] = name end
InviteUnit = recordInvite
C_PartyInfo = { InviteUnit = recordInvite }
function BNInviteFriend(gameAccountID) invited[#invited + 1] = "bn:" .. tostring(gameAccountID) end

local sent = {}
local function recordSend(msg, kind, _, target) sent[#sent + 1] = { msg = msg, kind = kind, target = target } end
SendChatMessage = recordSend
C_ChatInfo = { SendChatMessage = recordSend }
function BNSendWhisper(id, msg) sent[#sent + 1] = { msg = msg, kind = "BN", target = id } end
local sounds, flashes = 0, 0
function PlaySound() sounds = sounds + 1 end
function FlashClientIcon() flashes = flashes + 1 end
local tell, tellName, tellKind
function ChatEdit_SetLastTellTarget(name, kind) tell, tellName, tellKind = name .. "/" .. kind, name, kind end
function ChatEdit_GetLastTellTarget() return tellName, tellKind end
local function baseInsertLink() return false end
ChatEdit_InsertLink = baseInsertLink
ChatFrameUtil = {
  SetLastTellTarget = ChatEdit_SetLastTellTarget,
  GetLastTellTarget = ChatEdit_GetLastTellTarget,
}
local filters = {}
function ChatFrame_AddMessageEventFilter(event, fn) filters[event] = filters[event] or {} table.insert(filters[event], fn) end
local itemRefs = {}
function SetItemRef(link) itemRefs[#itemRefs + 1] = link end
-- Like Blizzard's CallbackRegistry: with an owner the callback gets the owner first.
EventRegistry = { callbacks = {} }
function EventRegistry:RegisterCallback(event, fn, owner)
  self.callbacks[event] = self.callbacks[event] or {}
  table.insert(self.callbacks[event], { fn = fn, owner = owner })
end
function EventRegistry:TriggerEvent(event, ...)
  for _, c in ipairs(self.callbacks[event] or {}) do
    if c.owner ~= nil then c.fn(c.owner, ...) else c.fn(...) end
  end
end
function issecretvalue(v) return v == "<secret>" end
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
NUM_CHAT_WINDOWS = 1
local reloaded
function ReloadUI() reloaded = true end
local printed = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring((select(i, ...))) end printed[#printed+1] = table.concat(t, " ") end
function hooksecurefunc(a, b, c)
  local t, k, fn = G, a, b
  if type(a) == "table" then t, k, fn = a, b, c end
  local old = t[k]
  t[k] = function(...) local r = { old(...) } fn(...) return unpack(r) end
end
BackdropTemplateMixin = {}
SOUNDKIT = { TELL_MESSAGE = 3081 }
UISpecialFrames = {}
SlashCmdList = {}
local timers, tickers = {}, {}
C_Timer = {
  After = function(_, fn) timers[#timers + 1] = fn end,
  NewTicker = function(_, fn) local t = { fn = fn } function t:Cancel() self.cancelled = true end tickers[#tickers + 1] = t return t end,
}
local function runTimers() local t = timers timers = {} for _, fn in ipairs(t) do fn() end end
local function runTickers() for _, t in ipairs(tickers) do if not t.cancelled then t.fn() end end end
local function activeTicker() for _, t in ipairs(tickers) do if not t.cancelled then return true end end return false end

-- Frames ------------------------------------------------------------------
local M = {}
local W = { __index = function(t, k) local m = M[k] if m then return m end if type(k) == "string" and k:match("^[A-Z]") then return noop end end }
local frames = {}
local function widget(kind, name, parent)
  local w = setmetatable({
    _kind = kind, _name = name, _shown = true, _alpha = 1, _w = 0, _h = 0,
    _scripts = {}, _text = "", _children = {}, _parent = parent,
  }, W)
  if type(parent) == "table" and parent._children then parent._children[#parent._children + 1] = w end
  frames[#frames + 1] = w
  if name then G[name] = w end
  return w
end
local function fire(w, e, ...) local fn = w._scripts[e] if fn then fn(w, ...) end end
local focus
function M:SetScript(e, fn) self._scripts[e] = fn end
function M:GetScript(e) return self._scripts[e] end
function M:HookScript(e, fn) local old = self._scripts[e] self._scripts[e] = old and function(...) old(...) fn(...) end or fn end
function M:Show() if not self._shown then self._shown = true fire(self, "OnShow") end end
function M:Hide() if self._shown then self._shown = false fire(self, "OnHide") end end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:IsShown() return self._shown end
function M:GetParent() return self._parent end
function M:SetAlpha(a) self._alpha = a end
function M:GetAlpha() return self._alpha end
function M:IsMouseOver() return self._over == true end
function M:SetColorTexture(r, g, b, a) self._color = { r, g, b, a } end
function M:SetVertexColor(r, g, b, a) self._color = { r, g, b, a } end
local function sized(self, w, h) if w ~= self._w or h ~= self._h then self._w, self._h = w, h fire(self, "OnSizeChanged", w, h) end end
function M:SetSize(w, h) sized(self, w, h) end
function M:SetWidth(w) sized(self, w, self._h) end
function M:SetHeight(h) sized(self, self._w, h) end
function M:GetWidth() return self._w end
function M:GetHeight() return self._h end
function M:SetFontString(fs) self._fs = fs end
function M:SetText(t) self._text = t or "" self._highlighted = false if self._fs then self._fs._text = self._text end end
function M:GetText() return self._text end
function M:Insert(t) self._text = self._text .. t end
function M:HighlightText() self._highlighted = true end
function M:SetHistoryLines(n) self._maxHistory = n self._history = self._history or {} end
function M:AddHistoryLine(t) self._history = self._history or {} self._history[#self._history + 1] = t end
function M:GetStringWidth() return #tostring(self._text) * 6 end
function M:GetStringHeight() return 14 end
function M:SetPoint(p, a, b, c, d) self._point = { p, a, b, c, d } end
function M:ClearAllPoints() self._point = nil end
function M:GetPoint() local p = self._point or { "CENTER" } return p[1], p[2], p[3], p[4], p[5] end
function M:GetFont() return "font.ttf", 13, "" end
function M:SetFont() return true end
function M:CreateFontString(name) return widget("FontString", name, self) end
function M:CreateTexture(name) return widget("Texture", name, self) end
function M:RegisterEvent(e) self._events = self._events or {} self._events[e] = true end
function M:UnregisterEvent(e) if self._events then self._events[e] = nil end end
function M:Click(button) fire(self, "OnClick", button or "LeftButton") end
function M:AddMessage(t) self._lines = self._lines or {} self._lines[#self._lines + 1] = t end
function M:Clear() self._lines = {} end
function M:SetBackdropColor(r, g, b, a) self._bg = { r, g, b, a } end
function M:SetBackdropBorderColor(r, g, b, a) self._edge = { r, g, b, a } end
function M:SetFocus() if focus ~= self then if focus then local f = focus focus = nil fire(f, "OnEditFocusLost") end focus = self fire(self, "OnEditFocusGained") end end
function M:ClearFocus() if focus == self then focus = nil fire(self, "OnEditFocusLost") end end
function M:HasFocus() return focus == self end

function CreateFrame(kind, name, parent) return widget(kind, name, parent) end
function CreateFont(name) return widget("Font", name) end
UIParent = widget("Frame", "UIParent")
UIParent:SetSize(1920, 1080)
ChatFontNormal = widget("Font", "ChatFontNormal")
ChatFrame1 = widget("ScrollingMessageFrame", "ChatFrame1")
DEFAULT_CHAT_FRAME = ChatFrame1
ChatFrame1EditBox = widget("EditBox", "ChatFrame1EditBox", ChatFrame1)
ChatFrame1EditBox:Hide()
ChatFrame1.editBox = ChatFrame1EditBox
local activeChatEdit
function ChatEdit_GetActiveWindow() return activeChatEdit end
function ChatEdit_DeactivateChat(eb)
  eb = eb or activeChatEdit or ChatFrame1EditBox
  if eb then eb:ClearFocus() eb:Hide() end
  if activeChatEdit == eb then activeChatEdit = nil end
end
ChatFrameUtil.GetActiveWindow = ChatEdit_GetActiveWindow
ChatFrameUtil.DeactivateChat = ChatEdit_DeactivateChat
local function baseReplyTell()
  activeChatEdit = ChatFrame1EditBox
  ChatFrame1EditBox:Show()
  ChatFrame1EditBox:SetFocus()
end
ChatFrame_ReplyTell = baseReplyTell

-- The game's Options panel (Esc > Options > AddOns) and the game menu
SettingsPanel = widget("Frame", "SettingsPanel")
GameMenuFrame = widget("Frame", "GameMenuFrame")
function HideUIPanel(f) f:Hide() end
addonCategories = {}
Settings = {
  RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name, GetID = function() return 1 end } end,
  RegisterAddOnCategory = function(c) addonCategories[#addonCategories + 1] = c end,
}
local function panelButton(text)
  local cat = addonCategories[1]
  for _, c in ipairs(cat and cat.frame._children or {}) do
    if c._kind == "Button" and c._text == text then return c end
  end
end

local function resetUI()
  for _, f in ipairs(frames) do
    f._events = nil
    if f ~= UIParent and f ~= ChatFrame1 and f ~= SettingsPanel and f ~= GameMenuFrame then
      f._shown = false
    end
  end
  focus, activeChatEdit = nil, nil
  for k in pairs(filters) do filters[k] = nil end
  for _, t in ipairs(tickers) do t.cancelled = true end
  timers = {}
  EventRegistry.callbacks = {}
  ChatEdit_InsertLink = baseInsertLink
  ChatFrame_ReplyTell = baseReplyTell
  ChatFrame1.AddMessage = nil
  for _, n in ipairs({ "WhispersStrip", "WhispersToast", "WhispersList", "WhispersSettings", "WhispersMenu", "WhispersNote", "WhispersCopy", "WhispersHint" }) do
    G[n] = nil
  end
  for i = 1, 80 do
    G["WhispersTab" .. i] = nil
    G["WhispersWindow" .. i] = nil
  end
end

local function dispatch(event, ...)
  for _, f in ipairs(frames) do
    if f._events and f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end
-- Like the real chat frame: filters first (true hides the line), then the line in
-- ChatFrame1, then the event reaches the addon's frames. Returns: hidden.
local function chat(event, ...)
  local hidden = false
  for _, fn in ipairs(filters[event] or {}) do
    if fn(ChatFrame1, event, ...) then hidden = true break end
  end
  if not hidden then ChatFrame1:AddMessage(tostring((...))) end
  dispatch(event, ...)
  return hidden
end
-- Whisper event arguments arg1..arg13.
local function W(msg, author, lineID, guid, flags, bnID)
  return msg, author, "", "", author, flags or "", 0, 0, "", 0, lineID or 0, guid or "", bnID or 0
end
local function win(key) -- newest window of a person
  for i = #frames, 1, -1 do local f = frames[i] if f.key == key and f.bubbles then return f end end
end
-- Shown bubbles of a window in order; day pills have no line.
local function bubbles(f)
  local t = {}
  for _, b in ipairs(f.bubbles) do if b:IsShown() then t[#t + 1] = b end end
  return t
end
local function count(f) local n = 0 for _, b in ipairs(bubbles(f)) do if b.line then n = n + 1 end end return n end
local function last(f) local t = bubbles(f) return t[#t] end
local function lastLine(f) local b = last(f) return b and b.text:GetText() or "" end
local function has(f, text) for _, b in ipairs(bubbles(f)) do if b.text:GetText():find(text, 1, true) then return true end end return false end
local function pmButton()
  if not WhispersStrip then return nil end
  for _, c in ipairs(WhispersStrip._children) do if c._kind == "Button" and c._text == "PM" then return c end end
end
local function tabs()
  local t = {}
  for i = 1, 30 do local b = G["WhispersTab" .. i] if b and b:IsShown() then t[#t + 1] = b end end
  return t
end
local function menuItem(label)
  if not (WhispersMenu and WhispersMenu:IsShown()) then return nil end
  for _, b in ipairs(WhispersMenu.rows or {}) do
    if b:IsShown() and b:GetText() == label then return b end
  end
end
local function approx(a, b) return type(a) == "number" and math.abs(a - b) < 0.005 end
local ns = {}
'''

tests_tr = r'''
local function reloadWith(newDB, newCharDB)
  resetUI()
  WhispersDB, WhispersCharDB = newDB, newCharDB
  chunk("Whispers", ns)
  dispatch("ADDON_LOADED", "Whispers")
  dispatch("PLAYER_LOGIN")
  runTimers()
end

dispatch("ADDON_LOADED", "Whispers")
dispatch("PLAYER_LOGIN")
check("saved data created: shared WhispersDB.people and per-char WhispersCharDB.states",
  WhispersDB and WhispersDB.fontSize == 13 and WhispersDB.idleAlpha == 55
  and type(WhispersDB.people) == "table" and type(WhispersCharDB.people) == "table"
  and type(WhispersCharDB.states) == "table")
check("chat filter waits one frame (AI Chat's own filter first)", filters.CHAT_MSG_WHISPER == nil)
runTimers()
check("chat filter on whispers, Battle.net, AFK/DND, system", filters.CHAT_MSG_WHISPER and filters.CHAT_MSG_BN_WHISPER_INFORM and filters.CHAT_MSG_AFK and filters.CHAT_MSG_SYSTEM)

-- The game's Options > AddOns page: its buttons close the game's menus and open our windows
local cat = addonCategories[1]
check("Options > AddOns: Fısıltılar page registered", #addonCategories == 1 and cat.name == "Fısıltılar" and cat.frame ~= nil)
SettingsPanel:Show() GameMenuFrame:Show()
local open = panelButton("Ayarları aç")
if open then open:Click() end
check("Options > AddOns: Open settings opens the settings window, the game's menus close",
  WhispersSettings and WhispersSettings:IsShown() and not SettingsPanel:IsShown() and not GameMenuFrame:IsShown())
if WhispersSettings then WhispersSettings:Hide() end
local conv = panelButton("Konuşmalar")
if conv then conv:Click() end
check("Options > AddOns: Conversations opens the conversation list", WhispersList and WhispersList:IsShown())
if WhispersList then WhispersList:Hide() end

-- Incoming whisper out of combat
local hidden = chat("CHAT_MSG_WHISPER", W("Selam avcı, grup?", "Thrall-Forever", 501, "Player-1-HUNTER"))
local T = win("c:thrall")
check("incoming: hidden from the normal chat", hidden)
check("incoming: Thrall's window opened, stored in WhispersDB.people", T and T:IsShown() and WhispersDB.people["c:thrall"] ~= nil and WhispersCharDB.states["c:thrall"].state == "open")
check("title in class color with green online presence dot", T.title:GetText():find("|cffaad372Thrall", 1, true) and T.dot and approx(T.dot._color[1], 0.2))
local first, b1 = bubbles(T)[1], last(T)
check("day pill 'Bugün' in the middle first", first.line == nil and first.text:GetText() == "Bugün" and first.side == "center" and first._point[1] == "TOP")
check("their message: left bubble with its time (same character has no alt prefix)",
  lastLine(T) == "Selam avcı, grup?" and b1.side == "left" and b1._point[1] == "TOPLEFT"
  and b1.time:GetText() == date("%H:%M", time()) and WhispersDB.people["c:thrall"].lines[1].by == "Rexxar")
check("Turkish interface (WoWTR loaded): [Çevir] next to their bubble", b1.tr:IsShown() and b1.tr.label:GetText():find("Çevir", 1, true))
check("sound, taskbar flash, R reply target", sounds == 1 and flashes == 1 and tell == "Thrall-Forever/WHISPER")
check("window that opened by itself does not take the keyboard", not T.input:HasFocus())
check("idle opacity: 55% while unfocused and mouse away", approx(T:GetAlpha(), 0.55))
T._scripts.OnEnter(T)
check("idle opacity: 100% on mouse hover", approx(T:GetAlpha(), 1.0))
T._scripts.OnLeave(T)
check("idle opacity: back to 55% on mouse leave", approx(T:GetAlpha(), 0.55))
check("no toast while the window is open", not WhispersToast)
advance(2)
chat("CHAT_MSG_WHISPER", W("Neredesin?", "Thrall-Forever", 502, "Player-1-HUNTER"))
check("same person 2 s later: line added, no second sound", count(T) == 2 and sounds == 1)

-- AI Chat translation
local src = last(T)
src.tr:Click()
check("[Çevir] clicks AI Chat's own link, button says Çevriliyor", itemRefs[#itemRefs] == "addon:claudechat:tr:502:0" and src.tr.label:GetText():find("Çevriliyor", 1, true))
chat("CHAT_MSG_WHISPER", W("Ve?", "Thrall-Forever", 5021, "Player-1-HUNTER"))
ChatFrame1:AddMessage("|cffd97757Claude|r |cff8a8a8aThrall:|r Where are you?")
local list, at = bubbles(T), nil
for i, b in ipairs(list) do if b.text:GetText() == "Where are you?" then at = i end end
check("AI Chat's answer goes right under its original", at and list[at - 1] == src and list[at + 1].text:GetText() == "Ve?" and list[at].time:GetText():find("Çeviri", 1, true) and list[at].side == "left")
check("translated line: no more [Çevir]", not src.tr:IsShown())
ChatFrame1:AddMessage("|cffd97757Claude|r |cff8a8a8aThrall:|r Unasked")
check("only an awaited translation is copied", not has(T, "Unasked"))

-- Minimize to a tab
T.mini:Click()
local tb = tabs()
check("minimize: window hidden, one tab 'Thrall' with online status dot and dark backing",
  not T:IsShown() and #tb == 1 and tb[1].text:GetText() == "Thrall" and WhispersStrip:IsShown()
  and tb[1].dot and tb[1].dotBg and approx(tb[1].dot._color[1], 0.2) and approx(tb[1].dot._color[2], 0.82))
tb[1]._scripts.OnEnter(tb[1])
check("minimized tab hover hint shows Turkish online status", WhispersHint and WhispersHint.text:GetText():find("Çevrimiçi", 1, true))
tb[1]._scripts.OnLeave(tb[1])
check("strip sits above the chat box", WhispersStrip._point[2] == ChatFrame1 and WhispersStrip._point[3] == "TOPLEFT")
check("PM button first on the strip, tabs after it", pmButton() and pmButton():IsShown() and tb[1]._point[4] == 37)
check("state saved in per-character WhispersCharDB.states as minimized", WhispersCharDB.states["c:thrall"].state == "min" and WhispersDB.people["c:thrall"].state == nil)
advance(10)
chat("CHAT_MSG_WHISPER", W("Hadi gel", "Thrall-Forever", 503, "Player-1-HUNTER"))
tb = tabs()
check("message while minimized: stays minimized, tab shows (1)", not T:IsShown() and tb[1].text:GetText():find("(1)", 1, true))
check("toast: who and the line", WhispersToast:IsShown() and WhispersToast.text:GetText():find("Thrall", 1, true) and WhispersToast.text:GetText():find("Hadi gel", 1, true))
check("sound again after the quiet time", sounds == 2)
runTickers()
check("tab blinks: orange", tb[1]._bg[1] == 0.85)
runTickers()
check("tab blinks: dark", tb[1]._bg[1] == 0.1)
WhispersToast:Click("LeftButton")
check("toast click: window open, cursor in its box, 100% alpha when focused, no tabs, PM button stays",
  T:IsShown() and T.input:HasFocus() and approx(T:GetAlpha(), 1.0) and #tabs() == 0 and WhispersStrip:IsShown() and pmButton():IsShown())
check("unread cleared, blinking stopped", WhispersCharDB.states["c:thrall"].unread == 0 and not activeTicker())
check("history redrawn: 4 whispers + 1 translation", count(T) == 5)
ClaudeChatDB.translate = "off"
T.mini:Click()
tabs()[1]:Click("LeftButton")
check("AI Chat translation off: no [Çevir]", not last(T).tr:IsShown())
ClaudeChatDB.translate = nil

-- Sending from the window + input history
check("input history configured to 30 lines", T.input._maxHistory == 30)
T.input:SetText("geliyorum")
T.input._scripts.OnEnterPressed(T.input)
local s = sent[#sent]
check("Enter whispers the text to Thrall, box cleared, AddHistoryLine recorded",
  s and s.msg == "geliyorum" and s.kind == "WHISPER" and s.target == "Thrall-Forever"
  and T.input:GetText() == "" and T.input._history[#T.input._history] == "geliyorum")
hidden = chat("CHAT_MSG_WHISPER_INFORM", W("geliyorum", "Thrall-Forever", 504))
local mine = last(T)
check("server echo: hidden from chat, my bubble on the right", hidden and lastLine(T) == "geliyorum" and mine.side == "right" and mine._point[1] == "TOPRIGHT")
check("my bubble has another color", mine._bg[1] == 0.4 and src._bg[1] == 0.15)
local long = string.rep("uzun mesaj ", 12)
chat("CHAT_MSG_WHISPER_INFORM", W(long, "Thrall-Forever", 5041))
check("long message wraps at 3/4 of the width", last(T)._w <= T.content._w * 0.75 + 0.5 and last(T)._w > 100)
T.scroll:SetSize(302, 600)
runTimers()
check("few messages sit at the bottom of a tall window", bubbles(T)[1]._point[5] < -200)
T.input:SetText("  ")
T.input._scripts.OnEnterPressed(T.input)
check("empty Enter: nothing sent, keyboard released, window fades back to 55%", #sent == 1 and not T.input:HasFocus() and approx(T:GetAlpha(), 0.55))
T.input:SetFocus()
ChatEdit_InsertLink("|cff0070dd|Hitem:2361::::::::9:::::::|h[Battleworn Hammer]|h|r")
check("shift-click puts the item link in the focused box", T.input:GetText():find("[Battleworn Hammer]", 1, true))
T.input:SetText("")
T.input:ClearFocus()

-- URL / Discord linkify and bubble copy popup (WhispersCopy)
local rawUrlMsg = "Bak https://wowhead.com/item=1, discord.gg/raid! ve |cff0070dd|Hitem:2361::::::::9:::::::|h[Battleworn Hammer]|h|r"
chat("CHAT_MSG_WHISPER", W(rawUrlMsg, "Thrall-Forever", 5042, "Player-1-HUNTER"))
local urlBubble = last(T)
local rendered = urlBubble.text:GetText()
check("URL linkify: wraps https and discord.gg without trailing punctuation, preserves |Hitem:...|h, keeps saved line plain",
  WhispersDB.people["c:thrall"].lines[#WhispersDB.people["c:thrall"].lines].m == rawUrlMsg
  and rendered:find("|Hwhispers:url:https://wowhead.com/item=1|hhttps://wowhead.com/item=1|h|r,", 1, true)
  and rendered:find("|Hwhispers:url:discord.gg/raid|hdiscord.gg/raid|h|r!", 1, true)
  and rendered:find("|Hitem:2361::::::::9:::::::|h[Battleworn Hammer]|h", 1, true))
urlBubble._scripts.OnHyperlinkClick(urlBubble, "whispers:url:https://wowhead.com/item=1", "https://wowhead.com/item=1", "LeftButton")
check("URL click opens WhispersCopy focused and highlighted",
  WhispersCopy and WhispersCopy:IsShown() and WhispersCopy.title:GetText() == "Metni kopyala"
  and WhispersCopy.edit:GetText() == "https://wowhead.com/item=1"
  and WhispersCopy.edit:HasFocus() and WhispersCopy.edit._highlighted)
WhispersCopy.edit._scripts.OnEscapePressed(WhispersCopy.edit)
check("Escape closes WhispersCopy", not WhispersCopy:IsShown() and not WhispersCopy.edit:HasFocus())
urlBubble._scripts.OnHyperlinkClick(urlBubble, "item:2361::::::::9:::::::", "[Battleworn Hammer]", "LeftButton")
check("item link click still passes through to SetItemRef", itemRefs[#itemRefs] == "item:2361::::::::9:::::::")
urlBubble._scripts.OnMouseUp(urlBubble, "RightButton")
check("bubble right-click copies plain stripped message",
  WhispersCopy:IsShown() and WhispersCopy.edit:GetText() == "Bak https://wowhead.com/item=1, discord.gg/raid! ve [Battleworn Hammer]")
WhispersCopy:Hide()
shiftDown = true
urlBubble._scripts.OnMouseUp(urlBubble, "RightButton")
shiftDown = false
local fullLog = WhispersCopy.edit:GetText()
check("Shift+right-click copies full formatted conversation log",
  WhispersCopy:IsShown() and fullLog:find("Thrall: Selam avcı, grup?", 1, true)
  and fullLog:find("Rexxar: geliyorum", 1, true))
WhispersCopy.edit:ClearFocus()
WhispersCopy:Hide()

-- Combat auto-hide and incoming whispers in combat
combat = true
dispatch("PLAYER_REGEN_DISABLED")
check("combat start: open PM window auto-hides while keeping state 'open'",
  not T:IsShown() and WhispersCharDB.states["c:thrall"].state == "open")
advance(10)
chat("CHAT_MSG_WHISPER", W("Savaş ortası!", "Thrall-Forever", 5049, "Player-1-HUNTER"))
tb = tabs()
check("incoming for combat-hidden window: stays hidden, blinking tab (1) and toast",
  not T:IsShown() and #tb == 1 and tb[1].key == "c:thrall" and tb[1].text:GetText():find("(1)", 1, true)
  and activeTicker() and WhispersToast:IsShown())
advance(10)
chat("CHAT_MSG_WHISPER", W("Yardım lazım", "Jaina-Forever", 505, "Player-1-MAGE"))
local J = win("c:jaina")
tb = tabs()
check("in combat: new person gets a tab (1), no window",
  not (J and J:IsShown()) and #tb == 2 and tb[2].text:GetText():find("Jaina", 1, true) and tb[2].text:GetText():find("(1)", 1, true))
check("in combat: toast and sound", WhispersToast:IsShown() and WhispersToast.text:GetText():find("Jaina", 1, true) and sounds >= 4)
combat = false
dispatch("PLAYER_REGEN_ENABLED")
tb = tabs()
check("combat end: auto-hidden Thrall window restores without stealing focus, Jaina stays a tab",
  T:IsShown() and not T.input:HasFocus() and WhispersCharDB.states["c:thrall"].unread == 0
  and #tb == 1 and tb[1].key == "c:jaina")
WhispersDB.combatHide = false
combat = true
dispatch("PLAYER_REGEN_DISABLED")
check("combatHide off: open window stays visible in combat", T:IsShown())
combat = false
dispatch("PLAYER_REGEN_ENABLED")
WhispersDB.combatHide = nil

-- /w typed in the normal chat
hidden = chat("CHAT_MSG_WHISPER_INFORM", W("selam", "Sylvanas-Forever", 506))
local S = win("c:sylvanas")
check("/w from the normal chat opens that window, not focused", hidden and S and S:IsShown() and not S.input:HasFocus() and lastLine(S) == "selam" and last(S).side == "right")
WhispersDB.outgoingOpens = false
hidden = chat("CHAT_MSG_WHISPER_INFORM", W("naber", "Anduin-Forever", 507))
check("setting off: /w opens nothing and stays in the chat", not hidden and not win("c:anduin"))
hidden = chat("CHAT_MSG_WHISPER_INFORM", W("ikinci", "Sylvanas-Forever", 508))
check("setting off: an open window still gets it, hidden from chat", hidden and has(S, "ikinci"))
WhispersDB.outgoingOpens = nil

-- Keyboard flow: R reply key (ChatFrame_ReplyTell) and Tab / Shift+Tab cycling
-- Last incoming whisper was Jaina (currently minimized with unread = 1).
ChatFrame_ReplyTell(ChatFrame1)
J = win("c:jaina")
check("R key (ChatFrame_ReplyTell): deactivates normal chat box, opens & focuses last whisperer (Jaina)",
  not ChatFrame1EditBox:IsShown() and not ChatFrame1EditBox:HasFocus()
  and J and J:IsShown() and J.input:HasFocus() and WhispersCharDB.states["c:jaina"].unread == 0)
WhispersDB.replyKey = false
ChatFrame_ReplyTell(ChatFrame1)
check("replyKey off: R leaves normal chat box active", ChatFrame1EditBox:IsShown() and ChatFrame1EditBox:HasFocus())
ChatEdit_DeactivateChat(ChatFrame1EditBox)
WhispersDB.replyKey = nil
-- Minimize Jaina and give her an unread whisper; Tab from Thrall's input opens unread Jaina first
J.mini:Click()
advance(6)
chat("CHAT_MSG_WHISPER", W("Sekmeden aç!", "Jaina-Forever", 5081, "Player-1-MAGE"))
T.input:SetFocus()
T.input._scripts.OnTabPressed(T.input)
check("Tab in input: opens unread minimized tab (Jaina) first", J:IsShown() and J.input:HasFocus() and #tabs() == 0)
-- Now Thrall, Sylvanas and Jaina are all open with 0 unread tabs: Tab cycles forward, Shift+Tab cycles back
J.input._scripts.OnTabPressed(J.input)
local afterTab = focus
check("Tab with no unread tabs: cycles focus to the next open PM window", afterTab == T.input or afterTab == S.input)
shiftDown = true
afterTab._scripts.OnTabPressed(afterTab)
shiftDown = false
check("Shift+Tab cycles focus back to the previous open PM window", J.input:HasFocus())
J.mini:Click() -- put Jaina back on the strip as a tab for later checks
advance(6)
chat("CHAT_MSG_WHISPER", W("Jaina bekliyor", "Jaina-Forever", 5082, "Player-1-MAGE"))

-- Close: history kept unless the setting is off
S.close:Click()
check("close: window gone, no tab for it", not S:IsShown() and #tabs() == 1)
check("close: history kept in WhispersDB.people", #WhispersDB.people["c:sylvanas"].lines == 2)
chat("CHAT_MSG_WHISPER", W("dönüyorum", "Sylvanas-Forever", 509, "Player-1-MAGE"))
check("new message reopens it with the history", S:IsShown() and count(S) == 3)
WhispersDB.keepHistory = false
S.close:Click()
check("history off: closing deletes the conversation lines", #WhispersDB.people["c:sylvanas"].lines == 0)
WhispersDB.keepHistory = nil

-- Stranger filter (strangerTab = true)
WhispersDB.strangerTab = true
advance(6)
chat("CHAT_MSG_WHISPER", W("Kimsin?", "Yabanci-Forever", 5091))
check("strangerTab on: unknown sender goes to a tab only",
  not (win("c:yabanci") and win("c:yabanci"):IsShown()) and WhispersCharDB.states["c:yabanci"].state == "min")
-- Close stranger tab via right-click on its strip tab
for _, b in ipairs(tabs()) do if b.key == "c:yabanci" then b:Click("RightButton") end end
friends["Malfurion"] = { name = "Malfurion-Forever", connected = true, level = 80, className = "Druid", area = "Moonglade" }
chat("CHAT_MSG_WHISPER", W("Selam dostum", "Malfurion-Forever", 5092))
local Mf = win("c:malfurion")
Mf.more:Click()
check("strangerTab on: friend opens window, shows zone in header, and menu omits Add friend",
  Mf and Mf:IsShown() and Mf.title:GetText():find("Moonglade", 1, true) and menuItem("Arkadaş ekle") == nil)
WhispersMenu:Hide()
Mf.close:Click()
guildMembers[1] = { name = "Cairne-Forever", level = 80, className = "Savaşçı", zone = "Mulgore", online = true, status = 0, class = "WARRIOR" }
dispatch("GUILD_ROSTER_UPDATE")
chat("CHAT_MSG_WHISPER", W("Loncadan selam", "Cairne-Forever", 5093))
local Ca = win("c:cairne")
check("strangerTab on: guild member opens window and shows zone",
  Ca and Ca:IsShown() and Ca.title:GetText():find("Mulgore", 1, true))
Ca.close:Click()
chat("CHAT_MSG_WHISPER_INFORM", W("ilk mesaj benden", "Illidan-Forever", 5094))
local Il = win("c:illidan")
if Il then Il.close:Click() end
chat("CHAT_MSG_WHISPER", W("cevap veriyorum", "Illidan-Forever", 5095))
Il = win("c:illidan")
check("strangerTab on: person we whispered before opens window", Il and Il:IsShown())
Il.close:Click()
WhispersDB.strangerTab = nil
-- Clean up extra people before reload count checks
for _, k in ipairs({ "c:yabanci", "c:malfurion", "c:cairne", "c:illidan", "c:anduin" }) do
  WhispersDB.people[k] = nil
  WhispersCharDB.states[k] = nil
end

-- Notices & presence dot transitions (online -> away -> offline) and /who + tooltip
hidden = chat("CHAT_MSG_AFK", "Yemekteyim", "Thrall-Forever")
check("AFK reply: notice in the middle of Thrall's window, hidden, away amber dot",
  hidden and lastLine(T) == "AFK: Yemekteyim" and last(T).side == "center"
  and approx(T.dot._color[1], 1.0) and approx(T.dot._color[2], 0.75))
hidden = chat("CHAT_MSG_SYSTEM", "No player named 'Thrall' is currently playing.")
check("offline notice in the window, hidden, offline grey dot",
  hidden and lastLine(T):find("Çevrimiçi değil", 1, true) and approx(T.dot._color[1], 0.45))
hidden = chat("CHAT_MSG_SYSTEM", "No player named 'Kimse' is currently playing.")
check("offline notice for someone without a window stays in the chat", not hidden)
-- Live presence transitions on a minimized tab (Jaina is minimized on WhispersTab1)
check("minimized tab starts with online green dot", WhispersTab1 and WhispersTab1.key == "c:jaina" and approx(WhispersTab1.dot._color[1], 0.2))
chat("CHAT_MSG_AFK", "Moladayım", "Jaina-Forever")
WhispersTab1._scripts.OnEnter(WhispersTab1)
check("AFK while minimized updates tab dot to away amber and tab hint to Uzakta",
  approx(WhispersTab1.dot._color[1], 1.0) and approx(WhispersTab1.dot._color[2], 0.75)
  and WhispersHint.text:GetText():find("Uzakta", 1, true))
chat("CHAT_MSG_SYSTEM", "No player named 'Jaina' is currently playing.")
WhispersTab1._scripts.OnEnter(WhispersTab1)
check("offline system notice while minimized updates tab dot to grey and tab hint to Çevrimdışı",
  approx(WhispersTab1.dot._color[1], 0.45) and WhispersHint.text:GetText():find("Çevrimdışı", 1, true))
WhispersTab1._scripts.OnLeave(WhispersTab1)

-- Header more button, WhispersMenu actions, /who update, and WhispersNote
T.more:Click()
check("header more button opens WhispersMenu", WhispersMenu and WhispersMenu:IsShown() and WhispersMenu.key == "c:thrall")
T.more:Click()
check("clicking header more again closes WhispersMenu", not WhispersMenu:IsShown())
T.titleBtn:Click("RightButton")
check("right-clicking title bar opens WhispersMenu", WhispersMenu:IsShown() and WhispersMenu.key == "c:thrall")
menuItem("Gruba davet et"):Click()
check("menu Invite to group calls C_PartyInfo.InviteUnit", not WhispersMenu:IsShown() and invited[#invited] == "Thrall-Forever")
T.more:Click()
menuItem("Arkadaş ekle"):Click()
check("menu Add friend calls C_FriendList.AddFriend", addedFriends[#addedFriends] == "Thrall-Forever")
T.more:Click()
menuItem("Oyuncuyu engelle"):Click()
check("menu Ignore player calls C_FriendList.AddIgnore", ignoredPlayers[#ignoredPlayers] == "Thrall-Forever")
T.more:Click()
menuItem("İsmi kopyala"):Click()
check("menu Copy name opens WhispersCopy with full name", WhispersCopy:IsShown() and WhispersCopy.edit:GetText() == "Thrall-Forever")
WhispersCopy.edit:ClearFocus()
WhispersCopy:Hide()
T.more:Click()
menuItem("Oyuncu bilgisi (/who)"):Click()
check("menu /who queries C_FriendList.SendWho", whoQueries[#whoQueries] == "Thrall")
whoResults[1] = { fullName = "Thrall-Forever", fullGuildName = "Savaş Şefleri", level = 80, classStr = "Avcı", area = "Orgrimmar", filename = "HUNTER" }
dispatch("WHO_LIST_UPDATE")
check("WHO_LIST_UPDATE sets dot back to online and shows zone in title",
  approx(T.dot._color[1], 0.2) and T.title:GetText():find("Orgrimmar", 1, true))
T.titleBtn._scripts.OnEnter(T.titleBtn)
local tip = WhispersHint and WhispersHint.text:GetText() or ""
check("header hover tooltip shows status, level/class, guild, zone, and menu hint",
  WhispersHint and WhispersHint:IsShown()
  and tip:find("Çevrimiçi", 1, true) and tip:find("Seviye 80 Avcı", 1, true)
  and tip:find("Lonca: Savaş Şefleri", 1, true) and tip:find("Bölge: Orgrimmar", 1, true)
  and tip:find("Sağ tık: oyuncu menüsü", 1, true))
T.titleBtn._scripts.OnLeave(T.titleBtn)
T.more:Click()
menuItem("Not ekle"):Click()
check("menu Add note opens WhispersNote focused",
  WhispersNote and WhispersNote:IsShown() and WhispersNote.title:GetText() == "Oyuncu notu: Thrall" and WhispersNote.input:HasFocus())
WhispersNote.input:SetText("Şef tank")
WhispersNote.save:Click()
check("saving note stores it, overrides header suffix, and switches menu to Edit note",
  not WhispersNote:IsShown() and WhispersDB.people["c:thrall"].note == "Şef tank"
  and T.title:GetText():find("Şef tank", 1, true) and not T.title:GetText():find("Orgrimmar", 1, true))
T.titleBtn._scripts.OnEnter(T.titleBtn)
check("header tooltip includes player note", WhispersHint.text:GetText():find("Not: Şef tank", 1, true))
T.titleBtn._scripts.OnLeave(T.titleBtn)
T.more:Click()
check("menu shows Edit note when note exists", menuItem("Notu düzenle") ~= nil)
WhispersMenu:Hide()

-- GM, secret values
hidden = chat("CHAT_MSG_WHISPER", W("GM mesajı", "Gamemaster-Forever", 510, "", "GM"))
local GM = win("c:gamemaster")
check("GM whisper: window, and also stays in the chat", not hidden and GM and GM:IsShown())
GM.close:Click()
hidden = chat("CHAT_MSG_WHISPER", W("<secret>", "Gizli", 511))
check("secret message: left to the chat, no window, no error", not hidden and not win("c:gizli"))

-- Battle.net + rich presence / game info / BNet menu
local bnAcct = {
  battleTag = "Kardes#1234", accountName = "|Kq5|k", isAFK = false,
  gameAccountInfo = { isOnline = true, clientProgram = "D4", richPresence = "Sanctuary", gameAccountID = 777 },
}
C_BattleNet = { GetAccountInfoByID = function(id) if id == 77 then return bnAcct end end }
hidden = chat("CHAT_MSG_BN_WHISPER", W("naber kanka", "|Kq5|k", 512, "", "", 77))
local B = win("bn:kardes#1234")
check("Battle.net: own window, BattleTag key, live name + game info in title, online dot",
  hidden and B and B:IsShown() and B.title:GetText():find("|Kq5|k", 1, true)
  and B.title:GetText():find("Sanctuary", 1, true) and approx(B.dot._color[1], 0.2)
  and lastLine(B) == "naber kanka" and last(B)._bg[1] == 0.1)
bnAcct.isAFK = true
dispatch("BN_FRIEND_INFO_CHANGED")
check("BN_FRIEND_INFO_CHANGED updates Battle.net dot to away", approx(B.dot._color[1], 1.0) and approx(B.dot._color[2], 0.75))
bnAcct.isAFK = false
dispatch("BN_FRIEND_INFO_CHANGED")
B.more:Click()
check("Battle.net menu omits /who, Add friend and Ignore, offers Invite and Copy name",
  menuItem("Oyuncu bilgisi (/who)") == nil and menuItem("Arkadaş ekle") == nil and menuItem("Oyuncuyu engelle") == nil
  and menuItem("Gruba davet et") ~= nil)
menuItem("Gruba davet et"):Click()
check("Battle.net Invite calls BNInviteFriend with gameAccountID", invited[#invited] == "bn:777")
B.more:Click()
menuItem("İsmi kopyala"):Click()
check("Battle.net Copy name copies BattleTag", WhispersCopy:IsShown() and WhispersCopy.edit:GetText() == "Kardes#1234")
WhispersCopy.edit:ClearFocus()
WhispersCopy:Hide()
-- Translation for a Battle.net friend: matched by chat line ID.
local bs1 = last(B)
bs1.tr:Click()
check("Battle.net [Çevir] clicks AI Chat's link for that line", itemRefs[#itemRefs] == "addon:claudechat:tr:512:0")
chat("CHAT_MSG_BN_WHISPER", W("geliyomuuuu", "|Kq5|k", 513, "", "", 77))
local bs2 = last(B)
bs2.tr:Click()
check("second line from the same friend asked too", itemRefs[#itemRefs] == "addon:claudechat:tr:513:0" and bs1.tr.label:GetText():find("Çevriliyor", 1, true))
EventRegistry:TriggerEvent("ClaudeChat.Translation", 512, true, "what's up bro")
ChatFrame1:AddMessage("|cffd97757Claude|r |cff8a8a8a|Kq5|k:|r what's up bro")
EventRegistry:TriggerEvent("ClaudeChat.Translation", 513, true, "are you coming")
ChatFrame1:AddMessage("|cffd97757Claude|r |cff8a8a8a|Kq5|k:|r are you coming")
local bl, i1, i2, n2 = bubbles(B), nil, nil, 0
for i, b in ipairs(bl) do
  local t = b.text:GetText()
  if t == "what's up bro" then i1 = i end
  if t == "are you coming" then i2, n2 = i, n2 + 1 end
end
local function textAt(i) return bl[i] and bl[i].text:GetText() end
check("Battle.net: each answer right under its own line, no [Çevir] left",
  i1 and i2 and textAt(i1 - 1) == "naber kanka" and textAt(i2 - 1) == "geliyomuuuu"
  and not bl[i1 - 1].tr:IsShown() and not bl[i2 - 1].tr:IsShown())
check("the printed chat line is not copied a second time", n2 == 1)
EventRegistry:TriggerEvent("ClaudeChat.Translation", 999, true, "someone else's line")
check("an announcement for another line is ignored", not has(B, "someone else's line"))
B.input:SetText("iyi")
B.input._scripts.OnEnterPressed(B.input)
check("Battle.net reply goes through BNSendWhisper", sent[#sent].kind == "BN" and sent[#sent].target == 77)
B.close:Click()

-- /pm
SlashCmdList.WHISPERS("varian merhaba")
local V = win("c:varian")
check("/pm name message: sends and opens the window", sent[#sent].msg == "merhaba" and sent[#sent].target == "Varian" and V and V:IsShown())
V.close:Click()
SlashCmdList.WHISPERS("Garrosh")
local Gr = win("c:garrosh")
check("/pm name: window with the cursor in its box", Gr and Gr:IsShown() and Gr.input:HasFocus())
Gr.close:Click()
check("closing the window released the keyboard", not Gr.input:HasFocus())

-- Many tabs: a second row above
for _, n in ipairs({ "Aa", "Bb", "Cc", "Dd", "Ee", "Ff", "Gg" }) do
  SlashCmdList.WHISPERS(n)
  win("c:" .. n:lower()).mini:Click()
end
tb = tabs()
check("8 tabs: 6 in the first row, the rest above", #tb == 8 and tb[6]._point[5] == 0 and tb[7]._point[5] == 25 and tb[7]._point[4] == 0)
WhispersTab1:Hide() WhispersTab1:Show()
WhispersTab1._scripts.OnDragStop(WhispersTab1)
check("dragging a tab saves the strip's place", WhispersCharDB.stripPos and WhispersCharDB.stripPos[1] == "BOTTOMLEFT")
T:SetSize(360, 240)
T._scripts.OnDragStop(T)
check("window place and size saved in WhispersCharDB.states", WhispersCharDB.states["c:thrall"].pos[5] == 360)

-- /reload: saved data is plain, windows and tabs come back
local bad = false
local function copy(v)
  if type(v) == "function" or type(v) == "userdata" then bad = true end
  if type(v) ~= "table" then return v end
  if getmetatable(v) or v._kind then bad = true end
  local t = {}
  for k, x in pairs(v) do t[copy(k)] = copy(x) end
  return t
end
local savedDB, savedChar = copy(WhispersDB), copy(WhispersCharDB)
check("saved data holds only plain values", not bad)
reloadWith(savedDB, savedChar)
local T2 = win("c:thrall")
check("reload: Thrall's window open again, with history and seeded outgoing input history",
  T2 and T2 ~= T and T2:IsShown() and count(T2) >= 8 and T2.input._history and T2.input._history[1] == "geliyorum")
check("reload: window at its saved place and size", T2._w == 360 and T2._point[1] == "CENTER")
tb = tabs()
check("reload: 8 tabs back, Jaina still (1)", #tb == 8 and tb[1].text:GetText():find("Jaina", 1, true) and tb[1].text:GetText():find("(1)", 1, true))
check("reload: strip at its saved place", WhispersStrip._point[2] == UIParent)
check("reload: whispers still hidden from the chat", chat("CHAT_MSG_WHISPER", W("tekrar", "Thrall-Forever", 600, "Player-1-HUNTER")))

-- Conversation list, note search, pinning, and 2-click menu delete
advance(5)
chat("CHAT_MSG_WHISPER", W("liste testi", "Jaina-Forever", 610, "Player-1-MAGE"))
SlashCmdList.WHISPERS("")
local Ls = WhispersList
check("/pm alone opens the conversation list with updated placeholder",
  Ls and Ls:IsShown() and Ls.title:GetText() == "Konuşmalar" and Ls.placeholder:GetText() == "Ara: isim, not ya da mesaj")
local function rows()
  local t = {}
  for _, c in ipairs(Ls.content._children) do if c:IsShown() and c.key then t[#t + 1] = c end end
  table.sort(t, function(a, b) return a._point[5] > b._point[5] end)
  return t
end
local function rowOf(key) for _, x in ipairs(rows()) do if x.key == key then return x end end end
local total = 0
for key, p in pairs(WhispersDB.people) do
  local st = WhispersCharDB.states[key]
  if #p.lines > 0 or (st and st.state) or p.pinned or p.note then total = total + 1 end
end
local r = rows()
check("list: everyone with history, newest first", #r == total and total >= 8 and r[1].key == "c:jaina")
check("list row: status dot, name with unread count, time, last line",
  r[1].dot and approx(r[1].dot._color[1], 0.2) and r[1].name:GetText():find("Jaina", 1, true)
  and r[1].name:GetText():find("(2)", 1, true) and r[1].preview:GetText() == "liste testi"
  and r[1].time:GetText() == date("%H:%M", time()))
check("list count", Ls.count:GetText() == string.format("Gösterilen: %d / %d", total, total))
Ls.search:SetText("YARDIM")
Ls.search._scripts.OnTextChanged(Ls.search)
r = rows()
check("search ignores case and Turkish letters ('YARDIM' finds 'Yardım')", #r == 1 and r[1].key == "c:jaina" and not Ls.placeholder:IsShown())
Ls.search:SetText("SEF TANK")
Ls.search._scripts.OnTextChanged(Ls.search)
r = rows()
check("search finds player note without Turkish letters ('SEF TANK' finds 'Şef tank')", #r == 1 and r[1].key == "c:thrall")
Ls.search:SetText("hadi")
Ls.search._scripts.OnTextChanged(Ls.search)
r = rows()
check("search looks into the messages", #r == 1 and r[1].key == "c:thrall")
Ls.search:SetText("")
Ls.search._scripts.OnTextChanged(Ls.search)
check("empty search: everyone again, placeholder back", #rows() == total and Ls.placeholder:IsShown())

-- Pin conversation: sorts above newer unpinned rows, shows pinBar and '*' prefix in list and window header
T2.more:Click()
menuItem("Konuşmayı sabitle"):Click()
check("pinning an open window prefixes '*' in its header title", T2.title:GetText():find("|cffd97757* |r", 1, true))
T2.more:Click()
menuItem("Sabitlemeyi kaldır"):Click()
rowOf("c:bb"):Click("RightButton")
check("list right-click opens WhispersMenu for that row", WhispersMenu and WhispersMenu:IsShown() and WhispersMenu.key == "c:bb")
menuItem("Konuşmayı sabitle"):Click()
runTimers()
r = rows()
check("pinned conversation sorts on top with accent pinBar and '*' prefix",
  WhispersDB.people["c:bb"].pinned == true and r[1].key == "c:bb" and r[1].pinBar:IsShown()
  and r[1].name:GetText():find("|cffd97757* |r", 1, true))
-- Clear note on Thrall via Edit note -> Clear
rowOf("c:thrall"):Click("RightButton")
menuItem("Notu düzenle"):Click()
WhispersNote.clear:Click()
runTimers()
check("Clear button in WhispersNote removes the player note", WhispersDB.people["c:thrall"].note == nil)

advance(1)
chat("CHAT_MSG_WHISPER_INFORM", W("son söz", "Thrall-Forever", 611))
runTimers()
r = rows()
check("list updates by itself: pinned stays #1, newest unpinned #2 with 'Sen:'",
  r[1].key == "c:bb" and r[2].key == "c:thrall" and r[2].preview:GetText() == "Sen: son söz")
-- Unpin c:bb and verify order returns to newest-first
rowOf("c:bb"):Click("RightButton")
menuItem("Sabitlemeyi kaldır"):Click()
runTimers()
check("unpin removes '*' prefix and restores newest-first order",
  WhispersDB.people["c:bb"].pinned == nil and rows()[1].key == "c:thrall" and not rowOf("c:bb").pinBar:IsShown())

rowOf("c:jaina"):Click("LeftButton")
runTimers()
local J2 = win("c:jaina")
check("click opens that window with the cursor in it, tab gone",
  J2 and J2:IsShown() and J2.input:HasFocus() and WhispersCharDB.states["c:jaina"].state == "open" and #tabs() == 7)
check("list row: unread count cleared", not rowOf("c:jaina").name:GetText():find("(", 1, true))
J2.input:ClearFocus()
local before = #rows()
rowOf("c:aa"):Click("RightButton")
local delBtn = menuItem("Konuşmayı sil")
delBtn:Click()
check("menu Delete conversation asks first without closing",
  WhispersMenu:IsShown() and delBtn:GetText():find("Emin misin", 1, true) and WhispersDB.people["c:aa"] ~= nil)
delBtn:Click()
check("second click deletes conversation, closes menu, removes tab and list row",
  not WhispersMenu:IsShown() and WhispersDB.people["c:aa"] == nil and #rows() == before - 1 and #tabs() == 6)
pmButton():Click()
check("PM button closes the list", not Ls:IsShown())
pmButton():Click()
check("PM button opens the list", Ls:IsShown())
Ls.settings:Click()
check("Ayarlar button in the list opens the settings", WhispersSettings and WhispersSettings:IsShown())
WhispersSettings:Hide()
Ls:Hide()
chat("CHAT_MSG_WHISPER", W("bb burada", "Bb-Forever", 612)) -- an unread tab, so the blink setting has something to stop
check("unread minimized tab blinks again", activeTicker())

-- Settings: 3 tabs and 16 rows
SlashCmdList.WHISPERS("ayarlar")
local O = WhispersSettings
check("/pm ayarlar opens 3-tab settings with 16 rows",
  O and O:IsShown() and O.title:GetText() == "Fısıltılar: ayarlar" and #O.tabs == 3 and #O.rows == 16
  and O.tabs[1]:GetText() == "Genel" and O.tabs[2]:GetText() == "Pencere ve savaş" and O.tabs[3]:GetText() == "Bildirim ve sohbet")
local function shownInSettings()
  local n = 0
  for _, row in ipairs(O.rows) do if row:IsShown() then n = n + 1 end end
  return n
end
check("General tab active by default showing 5 rows", shownInSettings() == 5)
O.tabs[2]:Click()
check("Windows & combat tab shows 6 rows", shownInSettings() == 6)
O.tabs[3]:Click()
check("Alerts & chat tab shows 5 rows", shownInSettings() == 5)
O.tabs[1]:Click()

local rowByKey = {}
for _, row in ipairs(O.rows) do rowByKey[row.def.key] = row end
check("strangerTab check row defaults to off", WhispersDB.strangerTab == nil and not rowByKey.strangerTab.mark:IsShown())
rowByKey.strangerTab:Click()
check("strangerTab click turns it on", WhispersDB.strangerTab == true and rowByKey.strangerTab.mark:IsShown())
rowByKey.strangerTab:Click()
check("strangerTab second click turns it back off", WhispersDB.strangerTab == nil and not rowByKey.strangerTab.mark:IsShown())

local defaultOnChecks = {
  "sharedHistory", "keepHistory", "listButton", "translate",
  "combatHide", "outgoingOpens", "hideChat", "replyKey", "blink", "sound", "toast",
}
for _, k in ipairs(defaultOnChecks) do rowByKey[k]:Click() end
local off = 0
for _, k in ipairs(defaultOnChecks) do if WhispersDB[k] == false then off = off + 1 end end
check("all 11 default-on check rows turn their setting off", off == #defaultOnChecks)
check("sharedHistory off switches store to per-character WhispersCharDB.people",
  WhispersDB.sharedHistory == false and not T2:IsShown())
check("blink off: tab blinking stopped", not activeTicker())
check("PM button off: gone from the strip", not pmButton():IsShown())
for _, k in ipairs(defaultOnChecks) do rowByKey[k]:Click() end
off = 0
for _, k in ipairs(defaultOnChecks) do if WhispersDB[k] ~= nil then off = off + 1 end end
T2 = win("c:thrall")
check("second click turns all 11 back on and restores shared store",
  off == 0 and T2:IsShown() and activeTicker() and pmButton():IsShown())

O.tabs[2]:Click()
local inc, alphaRow, size, lang = rowByKey.incoming, rowByKey.idleAlpha, rowByKey.fontSize, rowByKey.lang
check("idleAlpha row shows 55% by default", alphaRow.value:GetText() == "55%")
alphaRow:Click("LeftButton")
check("idleAlpha steps up by 15% to 70% and updates window alpha",
  WhispersDB.idleAlpha == 70 and alphaRow.value:GetText() == "70%" and approx(T2:GetAlpha(), 0.70))
alphaRow:Click("LeftButton") alphaRow:Click("LeftButton") alphaRow:Click("LeftButton")
check("idleAlpha clamps at 100% keeping unfocused windows solid",
  WhispersDB.idleAlpha == 100 and alphaRow.value:GetText() == "100%" and approx(T2:GetAlpha(), 1.0))
alphaRow:Click("RightButton") alphaRow:Click("RightButton") alphaRow:Click("RightButton")
check("idleAlpha steps back down to 55%", WhispersDB.idleAlpha == 55 and approx(T2:GetAlpha(), 0.55))

check("incoming row shows the default", inc.control:GetText() == "Pencere açılsın, savaşta sekme")
inc:Click("LeftButton")
check("incoming: always open", WhispersDB.incoming == "always" and inc.control:GetText() == "Pencere hep açılsın")
inc:Click("LeftButton")
check("incoming: only a tab", WhispersDB.incoming == "tab")
advance(10)
chat("CHAT_MSG_WHISPER", W("sekme mi?", "Thrall-Forever", 601, "Player-1-HUNTER"))
check("tab-only mode: an open window still shows the line", has(T2, "sekme mi?"))
T2.close:Click()
chat("CHAT_MSG_WHISPER", W("kapalıyken", "Thrall-Forever", 602, "Player-1-HUNTER"))
check("tab-only mode: closed window comes back as a tab", not T2:IsShown() and WhispersCharDB.states["c:thrall"].state == "min")
inc:Click("RightButton")
inc:Click("LeftButton") inc:Click("LeftButton")
check("incoming cycles back to the default", WhispersDB.incoming == nil)
size:Click("LeftButton")
check("text size up", WhispersDB.fontSize == 14 and size.value:GetText() == "14")
size:Click("RightButton")
check("text size down", WhispersDB.fontSize == 13)
O.tabs[3]:Click()
rowByKey.hideChat._scripts.OnEnter(rowByKey.hideChat)
check("hover shows the row's help in Turkish", O.help:GetText():find("GM fısıltıları", 1, true))
local reset
for _, c in ipairs(O._children) do
  if c._kind == "Button" and c._text == "Şeridi sıfırla" then reset = c end
end
reset:Click()
check("reset strip: back above the chat box", WhispersCharDB.stripPos == nil and WhispersStrip._point[2] == ChatFrame1)

-- Alt character switch: shared history alt stamp, legacy migration, and MAX_PEOPLE pin survival
WhispersDB.people["c:pinnedold"] = {
  key = "c:pinnedold", name = "Uther", display = "Uther", pinned = true,
  last = 10, lines = { { t = 10, d = "i", m = "Kutsal ışık", by = "Rexxar" } },
}
WhispersDB.people["c:unpinnedold"] = {
  key = "c:unpinnedold", name = "Guldan", display = "Guldan",
  last = 20, lines = { { t = 20, d = "i", m = "Gölge", by = "Rexxar" } },
}
for i = 1, 62 do
  local k = string.format("c:filler%02d", i)
  WhispersDB.people[k] = {
    key = k, name = "Filler" .. i, display = "Filler" .. i,
    last = 1000 + i, lines = { { t = 1000 + i, d = "i", m = "merhaba", by = "Rexxar" } },
  }
end
local altCharDB = {
  people = {
    ["c:legacy"] = {
      name = "Medivh-Forever", display = "Medivh", state = "min", unread = 2,
      pos = { "CENTER", "CENTER", 15, 25, 340, 250 }, last = 1799999500,
      lines = { { t = 1799999500, d = "i", m = "Karazhan'dan selam" } },
    },
  },
}
playerName = "Arthas"
reloadWith(copy(WhispersDB), altCharDB)
check("alt login: legacy WhispersCharDB.people migrated to WhispersDB.people and WhispersCharDB.states",
  WhispersCharDB.migratedShared == true
  and WhispersDB.people["c:legacy"] ~= nil and WhispersDB.people["c:legacy"].state == nil
  and WhispersDB.people["c:legacy"].lines[1].m == "Karazhan'dan selam"
  and WhispersCharDB.states["c:legacy"].state == "min" and WhispersCharDB.states["c:legacy"].unread == 2
  and WhispersCharDB.states["c:legacy"].pos[5] == 340)
check("alt login: per-character states stay separate (Rexxar's tabs not opened on Arthas, Medivh tab restored)",
  #tabs() == 1 and tabs()[1].key == "c:legacy")
check("MAX_PEOPLE pruning: oldest unpinned dropped, older pinned conversation survived",
  WhispersDB.people["c:unpinnedold"] == nil and WhispersDB.people["c:pinnedold"] ~= nil)
SlashCmdList.WHISPERS("Thrall")
local TAlt = win("c:thrall")
chat("CHAT_MSG_WHISPER_INFORM", W("Arthas buradayım", "Thrall-Forever", 650))
local altBubbles = bubbles(TAlt)
local foundRexxarTag = false
for _, b in ipairs(altBubbles) do
  if b.line and b.line.by == "Rexxar" and b.time:GetText():find("Rexxar · ", 1, true) then
    foundRexxarTag = true
  end
end
check("shared history on alt: Rexxar's older lines show 'Rexxar · HH:MM', Arthas's own line shows plain HH:MM",
  foundRexxarTag and last(TAlt).time:GetText() == date("%H:%M", time()))

-- Wipe & language change
SlashCmdList.WHISPERS("ayarlar")
O = WhispersSettings
local langRow
for _, row in ipairs(O.rows) do if row.def.key == "lang" then langRow = row end end
O.wipe:Click()
check("delete history asks first", O.wipe:GetText():find("Emin misin", 1, true) and next(WhispersDB.people) ~= nil)
O.wipe:Click()
check("second click deletes everything in shared and per-char stores",
  next(WhispersDB.people) == nil and next(WhispersCharDB.people) == nil and #tabs() == 0)
check("language row: Otomatik (Türkçe)", langRow.control:GetText() == "Otomatik (Türkçe)")
langRow:Click("LeftButton")
check("language change saves and reloads", WhispersDB.lang == "tr" and reloaded)
return table.concat(out, "\n")
'''

tests_en = r'''
local TR_LETTERS = { "ç", "ğ", "ı", "ö", "ş", "ü", "Ç", "Ğ", "İ", "Ö", "Ş", "Ü" }
local function turkishLeft()
  local found = {}
  for _, f in ipairs(frames) do
    for _, t in ipairs({ f._text, unpack(f._lines or {}) }) do
      if type(t) == "string" then
        for _, c in ipairs(TR_LETTERS) do
          if t:find(c, 1, true) then found[#found + 1] = t break end
        end
      end
    end
  end
  return found
end
dispatch("ADDON_LOADED", "Whispers")
dispatch("PLAYER_LOGIN")
runTimers()
check("EN: Options > AddOns page named Whispers, button Open settings",
  addonCategories[1] and addonCategories[1].name == "Whispers" and panelButton("Open settings") ~= nil)
chat("CHAT_MSG_WHISPER", W("Hello hunter, see https://example.com", "Thrall-Forever", 701, "Player-1-HUNTER"))
local T = win("c:thrall")
local theirs = last(T)
check("EN: window opened, Translate next to their bubble", T and T:IsShown() and theirs.tr:IsShown() and theirs.tr.label:GetText():find("Translate", 1, true))
check("EN: day pill says Today", bubbles(T)[1].text:GetText() == "Today")
chat("CHAT_MSG_WHISPER_INFORM", W("on my way", "Thrall-Forever", 702))
check("EN: own message on the right", lastLine(T) == "on my way" and last(T).side == "right")

-- Exercise URL copy, menu, note popup, pin, and tooltips in English
theirs._scripts.OnHyperlinkClick(theirs, "whispers:url:https://example.com", "https://example.com", "LeftButton")
check("EN: WhispersCopy in English",
  WhispersCopy and WhispersCopy:IsShown() and WhispersCopy.title:GetText() == "Copy text"
  and WhispersCopy.hint:GetText() == "Press Ctrl+C to copy, Esc to close")
WhispersCopy.edit:ClearFocus()
WhispersCopy:Hide()
T.more:GetScript("OnEnter")(T.more)
check("EN: more button hint in English", WhispersHint and WhispersHint.text:GetText() == "Player actions")
T.more:Click()
check("EN: player menu items in English",
  menuItem("Invite to group") ~= nil and menuItem("Player info (/who)") ~= nil
  and menuItem("Add note") ~= nil and menuItem("Pin conversation") ~= nil and menuItem("Delete conversation") ~= nil)
menuItem("Add note"):Click()
check("EN: WhispersNote in English",
  WhispersNote and WhispersNote:IsShown() and WhispersNote.title:GetText() == "Player note: Thrall"
  and WhispersNote.save:GetText() == "Save" and WhispersNote.clear:GetText() == "Clear")
WhispersNote.input:SetText("Main tank")
WhispersNote.save:Click()
T.more:Click()
menuItem("Pin conversation"):Click()
T.more:Click()
check("EN: Edit note and Unpin conversation in English", menuItem("Edit note") ~= nil and menuItem("Unpin conversation") ~= nil)
WhispersMenu:Hide()
T.titleBtn._scripts.OnEnter(T.titleBtn)
check("EN: header tooltip in English",
  WhispersHint.text:GetText():find("Online", 1, true) and WhispersHint.text:GetText():find("Note: Main tank", 1, true)
  and WhispersHint.text:GetText():find("Right-click: player menu", 1, true))
T.titleBtn._scripts.OnLeave(T.titleBtn)

theirs.tr:Click()
T.mini:Click()
chat("CHAT_MSG_WHISPER", W("hurry", "Thrall-Forever", 703, "Player-1-HUNTER"))
check("EN: toast in English and minimized tab dot online",
  WhispersToast:IsShown() and WhispersToast.text:GetText():find("Click: open, right-click: close", 1, true)
  and approx(WhispersTab1.dot._color[1], 0.2))
WhispersTab1._scripts.OnEnter(WhispersTab1)
check("EN: tab hint shows Online, note, and instructions in English",
  WhispersHint and WhispersHint.text:GetText():find("Online", 1, true)
  and WhispersHint.text:GetText():find("Main tank", 1, true)
  and WhispersHint.text:GetText():find("Drag: move the strip", 1, true))
chat("CHAT_MSG_AFK", "brb", "Thrall-Forever")
WhispersTab1._scripts.OnEnter(WhispersTab1)
check("EN: minimized tab transitions to Away in dot and hint",
  approx(WhispersTab1.dot._color[1], 1.0) and WhispersHint.text:GetText():find("Away", 1, true))
T.mini:GetScript("OnEnter")(T.mini)
chat("CHAT_MSG_SYSTEM", "No player named 'Thrall' is currently playing.")
WhispersTab1._scripts.OnEnter(WhispersTab1)
check("EN: minimized tab transitions to Offline in dot and hint",
  approx(WhispersTab1.dot._color[1], 0.45) and WhispersHint.text:GetText():find("Offline", 1, true))
WhispersTab1._scripts.OnLeave(WhispersTab1)
SlashCmdList.WHISPERS("help")
SlashCmdList.WHISPERS("settings")
local O = WhispersSettings
check("EN: /pm settings opens 3-tab settings in English",
  O and O:IsShown() and O.title:GetText() == "Whispers: settings"
  and O.tabs[1]:GetText() == "General" and O.tabs[2]:GetText() == "Windows & combat" and O.tabs[3]:GetText() == "Alerts & chat")
for _, tabBtn in ipairs(O.tabs) do
  tabBtn:Click()
  for _, row in ipairs(O.rows) do
    if row:IsShown() then row._scripts.OnEnter(row) end
  end
end
O.tabs[1]:Click()
local lang
for _, row in ipairs(O.rows) do if row.def.key == "lang" then lang = row end end
check("EN: language row says Auto (English)", lang.control:GetText() == "Auto (English)")
SlashCmdList.WHISPERS("")
check("EN: /pm alone opens Conversations",
  WhispersList and WhispersList:IsShown() and WhispersList.title:GetText() == "Conversations"
  and WhispersList.placeholder:GetText() == "Search: name, note or message"
  and WhispersList.count:GetText():find("Shown:", 1, true))
local bad = turkishLeft()
check("EN: no Turkish letters on screen (" .. #bad .. ")", #bad == 0)
for i = 1, math.min(#bad, 10) do log("  Turkish left: " .. bad[i]) end
lang:Click("LeftButton")
check("EN: language switch to Turkish reloads", WhispersDB.lang == "tr" and reloaded)
return table.concat(out, "\n")
'''

lua = ctypes.CDLL(os.environ.get("LUA51_DLL", r"C:\Program Files\obs-studio\bin\64bit\lua51.dll"))
lua.luaL_newstate.restype = ctypes.c_void_p
lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
lua.luaL_loadbuffer.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p]
lua.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
lua.lua_tolstring.restype = ctypes.c_char_p
lua.lua_close.argtypes = [ctypes.c_void_p]


def run(name, locale, wowtr, tests):
    head = f'LOCALE = "{locale}"\nWOWTR = {"true" if wowtr else "false"}\n'
    body = (head + prelude
            + "\n(function(...)\n" + tr_src + "\nend)(\"Whispers\", ns)\n"
            + "local chunk = function(...)\n" + src + "\nend\nchunk(\"Whispers\", ns)\n"
            + tests).encode("utf-8")
    L = lua.luaL_newstate()
    lua.luaL_openlibs(L)
    r = lua.luaL_loadbuffer(L, body, len(body), ("=" + name).encode())
    if r == 0:
        r = lua.lua_pcall(L, 0, 1, 0)
    text = (lua.lua_tolstring(L, -1, None) or b"").decode("utf-8", "replace")
    lua.lua_close(L)
    print(f"--- {name}")
    print(text if r == 0 else "FAIL  Lua error: " + text)
    return r == 0 and "FAIL  " not in text


ok_tr = run("turkish", "enUS", True, tests_tr)
ok_en = run("english", "enUS", False, tests_en)
failed = failed or not ok_tr or not ok_en
print("all passed" if not failed else "SOME CHECKS FAILED")
sys.exit(1 if failed else 0)
