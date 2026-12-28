// SPDX-License-Identifier: GPL-2.0-or-later
package main

import "unicode/utf16"

const (
	installID = 1
	cancelID  = 2
	removeID  = 101
)

// Standard Windows DLGTEMPLATE, with 4-byte alignment before each DLGITEMTEMPLATE.
type dialogWords []uint16

func (d *dialogWords) words(v ...uint16) { *d = append(*d, v...) }
func (d *dialogWords) long(v uint32)     { d.words(uint16(v), uint16(v>>16)) }
func (d *dialogWords) text(v string) {
	d.words(utf16.Encode([]rune(v))...)
	d.words(0)
}
func (d *dialogWords) control(kind, id, x, y, w, h uint16, style uint32, label string) {
	if len(*d)%2 != 0 {
		d.words(0)
	}
	d.long(0x50000000 | style) // visible child
	d.long(0)
	d.words(x, y, w, h, id, 0xffff, kind)
	d.text(label)
	d.words(0)
	(*d)[4]++
}

const (
	browseID = 102
	version  = "1.24-beta.1"
	// Colors are specified as RGB. The renderer converts to COLORREF.
	midnight  = 0x0b121d
	slate     = 0x172536
	muted     = 0xa8bdd0
	textWhite = 0xf1f6ff
	teal      = 0x55e4c0
	line      = 0x293e52
	darkTeal  = 0x103733
	cream     = 0xffcf82
	coral     = 0xffa6a1
	left      = 0
	center    = 1
	right     = 2
	pathText  = 0x4000
)

type field struct {
	id, x, y, w, h      uint16
	label               string
	fg, bg              uint32
	size, weight, align int
	button              bool
}

var selection choices

func t(en, ko string) string {
	if korean {
		return ko
	}
	return en
}
func toggleField(id, x, y, w uint16, f feature) field {
	label, fg, bg := "[   ]   "+f.label, muted, slate
	if selection[f.key] {
		label, fg, bg = "[ + ]   "+f.label, teal, darkTeal
	}
	return field{id, x, y, w, 19, label, uint32(fg), uint32(bg), 14, 600, pathText, true}
}
func layout(path string, s snapshot) ([]field, uint16) {
	var items []field
	label := func(id, x, y, w, h uint16, v string, fg, bg uint32, size, weight, align int) {
		items = append(items, field{id, x, y, w, h, v, fg, bg, size, weight, align, false})
	}
	button := func(id, x, y, w, h uint16, v string, fg, bg uint32) {
		items = append(items, field{id, x, y, w, h, v, fg, bg, 15, 700, center, true})
	}
	label(201, 14, 7, 240, 20, product, textWhite, midnight, 23, 700, left)
	label(202, 250, 8, 98, 17, "1.24   /   PUBLIC BETA", teal, darkTeal, 12, 700, center)
	label(203, 14, 30, 334, 14, t("Close BAR and its launcher before making changes.", "게임과 공식 런처를 닫은 뒤 적용하세요. 언어는 English로 설정하세요."), muted, midnight, 14, 500, left)
	label(204, 14, 47, 266, 20, path, textWhite, slate, 14, 400, pathText)
	button(browseID, 284, 47, 64, 20, t("Browse", "경로 변경"), teal, darkTeal)
	label(205, 14, 74, 220, 20, t("Select components", "설치할 기능 선택"), textWhite, midnight, 17, 700, left)
	button(110, 226, 74, 58, 19, t("Default", "추천"), teal, slate)
	button(111, 288, 74, 60, 19, t("Clear", "선택 해제"), muted, slate)
	for i, f := range features {
		items = append(items, toggleField(uint16(i+300), uint16(14+i%2*169), uint16(98+i/2*22), 165, f))
	}
	y := uint16(99 + (len(features)+1)/2*22)
	label(206, 14, y, 334, 14, t("Use /barui in a match. Advanced layout uses Korean only.", "음성은 설정 → 알림 → ko/barko   ·   필요한 항목은 함께 선택됩니다."), muted, midnight, 13, 400, left)
	label(207, 14, y+15, 334, 14, t("Unchecked components will be removed from this product.", "선택을 풀면 해당 기능은 제거됩니다. 전술 HUD는 별도 설치입니다."), cream, midnight, 13, 600, left)
	y += 35
	if s.installed {
		button(removeID, 14, y, 74, 23, t("Uninstall", "전체 제거"), coral, 0x2a202b)
	}
	button(cancelID, 160, y, 68, 23, t("Cancel", "취소"), textWhite, slate)
	button(installID, 232, y, 116, 23, t("Apply selection", "선택 항목 적용"), midnight, teal)
	return items, y + 34
}

func template(title, path string, s snapshot) dialogWords {
	var d dialogWords
	items, h := layout(path, s)
	d.long(0x80c808c0)
	d.long(0)
	d.words(0, 0, 0, 362, h, 0, 0)
	d.text(title)
	d.words(10)
	d.text("Segoe UI")
	for _, f := range items {
		if f.button {
			d.control(0x80, f.id, f.x, f.y, f.w, f.h, 0x1000b, f.label) // WS_TABSTOP | BS_OWNERDRAW
		} else {
			d.control(0x82, f.id, f.x, f.y, f.w, f.h, 0x8d, f.label) // SS_NOPREFIX | SS_OWNERDRAW
		}
	}
	return d
}
