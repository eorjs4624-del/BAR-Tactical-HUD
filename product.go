// SPDX-License-Identifier: GPL-2.0-or-later
package main

const (
	product     = "BAR Tactical HUD"
	profilePath = "LuaUI/Widgets/gui_bar_tactical_hud/installed.txt"
	pickOne     = "Choose at least one display component."
	korean      = false
)

var features = []feature{
	{"bars", "Resource bars", true, nil}, {"timers", "Stall timers", true, nil},
	{"mapFrame", "Minimap frame", true, nil}, {"grid", "Build & factory grid", true, nil},
	{"orders", "Orders & hotkeys", true, nil}, {"info", "Selection panel", true, nil},
	{"buildTip", "Build tooltips", true, nil}, {"unitTip", "Map tooltips", true, nil},
	{"detail", "Unit details", true, nil}, {"advanced", "Advanced Korean layout", false, nil},
}

func validSelection(m choices) bool {
	return m.any("bars", "timers", "mapFrame", "grid", "orders", "info", "buildTip", "unitTip", "detail")
}
func include(a asset, m choices) bool {
	return a.source != "" && (a.source != "HangulTactics-Medium.ttf" || m["advanced"])
}
func materialize(a asset, b []byte, m choices) []byte {
	if a.source != "gui_bar_tactical_hud.lua" {
		return b
	}
	if m["advanced"] {
		b = bytesOf(asset{source: "gui_bar_ko_resources.lua"})
	}
	return render(b, m)
}
func isRadio(asset) bool        { return false }
func pairedAudio(string) []byte { panic("HUD contains no audio") }
