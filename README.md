# BAR Tactical HUD · 1.24 beta 1

A local interface widget for [Beyond All Reason](https://www.beyondallreason.info/). Read build costs at the cursor, see your command keys, and check when your metal or energy will run out. BAR supplies the unit art from your installation. Unofficial community build.

[Download the public beta](https://github.com/eorjs4624-del/BAR-Tactical-HUD/releases/tag/v1.24.0-beta.1) · [Report a problem](https://github.com/eorjs4624-del/BAR-Tactical-HUD/issues)

![Tactical interface in a local skirmish](docs/game.png)

## Install

Close the game and launcher first. Choose one method.

* **Windows x64** · Use `BAR-Tactical-HUD-1.24-beta.1-Windows.exe`. Check the detected folder or browse to the official launcher. Click Clear to start with a single feature. Apply selection saves your choices. Open the same installer again to change or remove them. The executable is unsigned.
* **Manual** · Extract `BAR-Tactical-HUD-1.24-beta.1-Widget.zip` to `Beyond-All-Reason/data/LuaUI/Widgets/`. Keep the folder and font together. The final path must end with `gui_bar_tactical_hud/gui_bar_tactical_hud.lua`. Remove that folder to uninstall. The automatic source archives are for developers.

Enable user widgets where room rules allow them. In a skirmish, check **BAR Tactical HUD** in F11, then select a commander. Keep Info, Grid Menu, Order Menu and the top bar enabled. The widget draws over compatible stock layouts. It stays inactive during spectating and replays. It does not issue unit orders.

![Windows component picker](docs/setup.png)

## Pick a layout

* The default layout supports English and Korean. Use `/barui`, `/barui auto`, `/barui en` or `/barui ko`. Auto follows Korean or BAR-KO battle text when detected, and otherwise uses English. Unit names follow the installed game catalog.
* Installation lets you choose the resource bars, stall timers, minimap frame, build grid, command strip, selection panel, build tooltips, map tooltips and detailed stats separately. The optional **Advanced Korean layout** switches the renderer for those components to the Korean 1.24 design with forecasts and tactical notes. It uses Korean only.
* In-game options tune the installed features. A feature left out during setup stays off even if BAR has a saved preference for it. Reopen the installer to add it. Use **Full HUD** for the map, bars, orders and grid. Hold Alt to see the stock display.
* Stall timers use the current stock and net drain in **game seconds**. A changing build queue, sharing or pausing can change the estimate. Amber starts at 30 seconds and red at 10. With just timers selected they sit below the stock bars. Hover over the bars to reach BAR's sliders.

## Upgrading and coexistence

BAR-KO is optional. For the older integrated version, update BAR-KO first or remove its old HUD using its installer. Avoid duplicate copies of `gui_bar_ko_resources.lua` or `gui_bar_ko_tactics`. The HUD checks for them at startup. Each player installs locally. Follow the [BAR code of conduct](https://www.beyondallreason.info/code-of-conduct) and your room's widget policy. No certification is claimed.

한국어 사용자는 설치기에서 원하는 기능만 고른 뒤 **Apply selection**을 누르세요. 기본 화면에서 `/barui ko`를 입력하면 한국어로 바뀝니다. 기존 1.24 한국어 전술 화면은 **Advanced Korean layout**을 선택하세요. 게임 본문과 음성은 [BAR-KO](https://github.com/eorjs4624-del/BAR-KO)에서 제공합니다.

## Build and test

Use Go 1.26.12 or a compatible newer release. Run `go test ./...`. On Linux or macOS run `go run . list`, then `go run . output timers,orders` to export those components into a new directory. On Windows use `go run -tags portable . output timers,orders`. Copy the exported LuaUI tree into the BAR data directory. The installer compiles the feature table into the Lua file. Raw templates in `payload` require this export step.

To build the native dialog on Linux with MinGW binutils installed, run `sh build.sh`. The files are local overlays. Unknown edits abort an update. Please include BAR version, UI scale, layout, resolution, installed components and a screenshot when reporting overlap. Remove names and chat first.

Tested with BAR test-32368-452d1d6, Recoil 2026.09.03, Linux skirmish and Windows installer under Wine. Performance on native Windows and compatibility with every server configuration remain unverified.

Code under [GPL-2.0-or-later](LICENSE). Fonts under [SIL OFL 1.1](payload/Pretendard-OFL.txt). Screenshots show BAR in use. The game and its unit art are separate.
