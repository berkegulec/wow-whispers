# Whispers

> Türkçe açıklama: [README.tr.md](README.tr.md).

A small World of Warcraft: Forever addon with Knight Online style private message windows ("Fısıltılar" in Turkish). One small window per person, minimized to blinking tabs. It works on its own; [AI Chat](https://github.com/berkegulec/wow-ai-bridge) is optional (translation).

## Features

- **One window per person, combat-safe.** An incoming whisper opens that person's small window; in combat only their tab appears so the keyboard is never taken away, and open PM windows automatically hide when combat starts and come back when combat ends. Unfocused windows fade to 55% opacity while the mouse is away and return to 100% on hover or while typing. An optional filter sends whispers from strangers (outside friends, Battle.net, guild, group, pinned people, and past outgoing chats) to a tab only. `/w name ...` in the normal chat opens the window too, and Battle.net whispers work the same way.
- **Bubbles, links, and copying.** Their messages sit on the left in dark grey bubbles, yours on the right in orange-brown ones, each with its time; a day pill (Today, Yesterday, a date) where the day changes, notices (AFK, offline) in the middle. Long messages wrap at three quarters of the width; a few messages sit at the bottom of the window. Web and Discord links (`https://`, `www.`, `discord.gg/`) are clickable and open a copy popup (`Ctrl+C`, `Esc` to close) without breaking WoW item or spell links. Right-click a bubble to copy that message, or `Shift`+right-click to copy the full chat log.
- **Presence, notes, pins, and player menu.** Window headers, minimized tabs, and conversation rows show a live status dot (online, away, offline), with your short note or the player's game/zone next to names in headers and the list; hovering the header shows status, level and class, guild, zone or game, BattleTag, and note. Click `...` in the header, right-click the header, or right-click a row in `/pm` for quick actions: Invite to group, `/who`, Add/Edit note, Pin/Unpin, Add friend, Copy name, Ignore, and 2-click Delete. Pinned conversations (`*`) stay at the top of `/pm` and are never pruned at the 60-person cap.
- **Tabs.** The minimize button turns a window into a tab in a strip above the chat box (drag a tab to move the strip), showing their live status dot and status in the hover tooltip. A new message makes the tab blink and shows the unread count, plays the whisper sound, and shows a short notice at the top of the screen. Click a tab to open it, right-click to close it.
- **Shared history, per-character layout.** Conversations (last 100 lines per person), pins, and player notes are shared across your characters on the account by default (`WhispersDB`), with lines from your other characters marked `CharName · HH:MM`. Open or minimized window states, unread counts, window positions and sizes, and the tab strip stay per character (`WhispersCharDB`) and come back after `/reload` or a relog. Closing a window keeps its history unless you turn that off.
- **Conversation list.** The **PM** button at the start of the strip (or `/pm` alone) lists everyone you whispered with, pinned on top and newest first: status dot, name, note or game/zone, unread count, time, and the last line. Search by name, note, or message (case and Turkish letters ignored, so "yardim" finds "Yardım"). Click a row to open that window; right-click for the player menu.
- **Keyboard flow and normal chat.** Whispers are hidden from the normal chat box by default (GM whispers stay), and AFK/busy replies and "player not found" go into that person's window. Pressing `R` opens and focuses the last whisperer's PM window by default. Inside a PM input box, `Tab` opens unread tabs first or cycles open PM windows (`Shift+Tab` reverses), and `Up`/`Down` recalls sent messages.
- **Optional translation.** When AI Chat is loaded, incoming lines get a [Translate] link; AI Chat translates and the answer is copied into the window.
- **English and Turkish.** The language follows the game (Turkish client or WoWTR installed) and can be changed in the settings.

## Commands and settings

`/pm <name> [message]` opens a window (and sends the message), `/pm` alone opens the conversation list, and `/pm settings` (or the Settings button in the list) opens the 3-tab settings window:

- **General:** language, shared history across characters, keep history on close, PM button, `[Translate]`.
- **Windows & combat:** incoming mode (open window / tab in combat, always open, only a tab), strangers go to a tab only, hide open windows in combat, `/w` opens a window, idle window opacity, text size.
- **Alerts & chat:** hide whispers from chat, reply key (`R`) opens PM window, tab blink, whisper sound, top notice.

`/whispers` and `/fisilti` work the same as `/pm`. The game's Esc > Options > AddOns list has a Whispers page with buttons that open the settings and the conversation list.

## Install

Copy the `Whispers` folder into `World of Warcraft\_forever_\Interface\AddOns` and fully restart the game (a new addon is only seen at startup; `/reload` is not enough the first time).

## Development

The English text is the key in the code; Turkish is in `Whispers/Locale_tr.lua`. Offline checks (Python 3 and a Lua 5.1 DLL, see [tools/lua/README.md](tools/lua/README.md)):

```powershell
foreach ($t in "luacompile","lualocals","luaupval","luacheck_lite","luaorder") { python tools\lua\$t.py Whispers\Whispers.lua }
python tools\lua\luacompile.py Whispers\Locale_tr.lua
python tools\lua\whisperstest.py Whispers\Whispers.lua
```

## License

[MIT](LICENSE). The bundled Noto Sans font is under the SIL Open Font License 1.1: [Whispers/Fonts/OFL.txt](Whispers/Fonts/OFL.txt).
