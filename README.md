# Whispers

> Türkçe açıklama: [README.tr.md](README.tr.md).

A small World of Warcraft: Forever addon with Knight Online style private message windows ("Fısıltılar" in Turkish). One small window per person, minimized to blinking tabs. It works on its own; [AI Chat](https://github.com/berkegulec/wow-ai-bridge) is optional (translation).

## Features

- **One window per person.** An incoming whisper opens that person's small window (in combat only their tab appears, so the keyboard is never taken away). Type in the box at the bottom and press Enter to whisper back. `/w name ...` in the normal chat opens the window too. Battle.net whispers work the same way.
- **Bubbles, like a phone chat.** Their messages sit on the left in dark grey bubbles, yours on the right in orange-brown ones, each with its time; a day pill (Today, Yesterday, a date) where the day changes, notices (AFK, offline) in the middle. Long messages wrap at three quarters of the width; a few messages sit at the bottom of the window.
- **Tabs.** The minimize button turns a window into a tab in a strip above the chat box (drag a tab to move the strip). A new message makes the tab blink and shows the unread count, plays the whisper sound and shows a short notice at the top of the screen. Click a tab to open it, right-click to close it.
- **History and places.** The last 100 lines per person, window positions and sizes, the strip and which windows were open or minimized are saved per character (`WhispersCharDB`) and come back after `/reload` or a relog. Closing a window keeps its history unless you turn that off.
- **Conversation list.** The **PM** button at the start of the strip (or `/pm` alone) lists everyone you whispered with, newest first: name, unread count, time and the last line. Search by name or message (case and Turkish letters ignored, so "yardim" finds "Yardım"). Click a row to open that window; right-click twice to delete that conversation.
- **Normal chat.** Whispers are hidden from the normal chat box by default (GM whispers stay; R still replies to the last person). AFK/busy replies and "player not found" go into that person's window.
- **Optional translation.** When AI Chat is loaded, incoming lines get a [Translate] link; AI Chat translates and the answer is copied into the window.
- **English and Turkish.** The language follows the game (Turkish client or WoWTR installed) and can be changed in the settings.

## Commands and settings

`/pm <name> [message]` opens a window (and sends the message), `/pm` alone opens the conversation list, `/pm settings` (or the Settings button in the list) opens the settings: incoming mode (open window / tab in combat / always open / only a tab), /w opens a window, hide from chat, blink, sound, notice, keep history, PM button, [Translate], text size, language. `/whispers` and `/fisilti` work the same as `/pm`. The game's Esc > Options > AddOns list has a Whispers page with buttons that open the settings and the conversation list.

## Install

Copy the `Whispers` folder into `World of Warcraft\_forever_\Interface\AddOns` and fully restart the game (a new addon is only seen at startup; `/reload` is not enough the first time).

## Development

The English text is the key in the code; Turkish is in `Whispers/Locale_tr.lua`. Offline checks (Python 3 and a Lua 5.1 DLL, see [tools/lua/README.md](tools/lua/README.md)):

```powershell
foreach ($t in "luacompile","lualocals","luaupval","luacheck_lite","luaorder") { python tools\lua\$t.py Whispers\Whispers.lua }
python tools\lua\whisperstest.py Whispers\Whispers.lua
```

## License

[MIT](LICENSE). The bundled Noto Sans font is under the SIL Open Font License 1.1: [Whispers/Fonts/OFL.txt](Whispers/Fonts/OFL.txt).
