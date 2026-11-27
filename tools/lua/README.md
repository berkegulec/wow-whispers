# Lua checks

The addon runs on WoW's Lua 5.1, which has hard limits: at most 200 active local names in a chunk (a file) and 60 upvalues per function. Going over makes the whole addon fail to load. These scripts catch that before the game does.

They need Python 3 and a Lua 5.1 DLL. By default they use the one that ships with OBS Studio (`C:\Program Files\obs-studio\bin\64bit\lua51.dll`); set `LUA51_DLL` to use another.

| Script | What |
|---|---|
| `luacompile.py <file.lua>` | Real compile with Lua 5.1: syntax errors and the local/upvalue limits. |
| `lualocals.py <file.lua>` | Peak number of active file-level locals (the 200 limit): file level plus each column-0 `do ... end -- comment` block. |
| `luaupval.py <file.lua>` | Functions with the most upvalues (the 60 limit). |
| `luacheck_lite.py <file.lua>` | Block balance and names used without a local declaration (should all be WoW globals). |
| `luaorder.py <file.lua>` | Locals used before they are declared. |
| `whisperstest.py Whispers.lua` | Turkish keys in `Locale_tr.lua` complete, then the whole addon against a mocked WoW UI and chat frame (Turkish and English runs): windows, bubbles (left/right, colors, width, day pill), tabs, blinking, toast, sending, combat, /w, history, notices, GM and secret messages, Battle.net, /pm, AI Chat translation, /reload restore, the conversation list (order, unread, search without Turkish letters, click, delete, PM button), the game's Options panel page, every settings row. |

Run them all after every Lua change:

```powershell
foreach ($t in "luacompile","lualocals","luaupval","luacheck_lite","luaorder") { python tools\lua\$t.py Whispers\Whispers.lua }
python tools\lua\luacompile.py Whispers\Locale_tr.lua
python tools\lua\whisperstest.py Whispers\Whispers.lua
```
