//go:build !portable

// SPDX-License-Identifier: GPL-2.0-or-later
package main

import (
	"runtime"
	"syscall"
	"unsafe"
)

var (
	dialogBox = systemProc("user32.dll", "DialogBoxIndirectParamW")
	endDialog = systemProc("user32.dll", "EndDialog")
	drawText  = systemProc("user32.dll", "DrawTextW")
	drawFocus = systemProc("user32.dll", "DrawFocusRect")
	loadImage = systemProc("user32.dll", "LoadImageW")
	setIcon   = systemProc("user32.dll", "SendMessageW")
	metric    = systemProc("user32.dll", "GetSystemMetrics")
	getModule = systemProc("kernel32.dll", "GetModuleHandleW")
	fillRect  = systemProc("user32.dll", "FillRect")
	newBrush  = systemProc("gdi32.dll", "CreateSolidBrush")
	newFont   = systemProc("gdi32.dll", "CreateFontW")
	selectGDI = systemProc("gdi32.dll", "SelectObject")
	deleteGDI = systemProc("gdi32.dll", "DeleteObject")
	setInk    = systemProc("gdi32.dll", "SetTextColor")
	setMode   = systemProc("gdi32.dll", "SetBkMode")
	callback  = syscall.NewCallback(dialogProc)
)

type rect struct{ left, top, right, bottom int32 }
type drawItem struct {
	kind, id, item, action, state uint32
	window, dc                    uintptr
	bounds                        rect
	data                          uintptr
}

func rgb(v uint32) uintptr { return uintptr((v&255)<<16 | v&0xff00 | (v>>16)&255) }

type dialogStyle struct {
	fields  map[uint16]field
	brushes map[uint32]uintptr
	fonts   map[[2]int]uintptr
}

// At most one modal installer on the locked main OS thread.
var active *dialogStyle

func (d *dialogStyle) brush(color uint32) uintptr {
	if b := d.brushes[color]; b != 0 {
		return b
	}
	b, _, _ := newBrush.Call(rgb(color))
	d.brushes[color] = b
	return b
}
func (d *dialogStyle) font(size, weight int) uintptr {
	key := [2]int{size, weight}
	if h := d.fonts[key]; h != 0 {
		return h
	}
	h, _, _ := newFont.Call(uintptr(-size), 0, 0, 0, uintptr(weight), 0, 0, 0, 1, 0, 0, 5, 0, uintptr(unsafe.Pointer(ptr("Segoe UI"))))
	d.fonts[key] = h
	return h
}
func (d *dialogStyle) close() {
	for _, b := range d.brushes {
		if b != 0 {
			deleteGDI.Call(b)
		}
	}
	for _, f := range d.fonts {
		if f != 0 {
			deleteGDI.Call(f)
		}
	}
}
func (d *dialogStyle) draw(f field, i *drawItem) {
	r := i.bounds
	dc := i.dc
	bg, fg := f.bg, f.fg
	if f.button && i.state&1 != 0 {
		bg, fg = muted, midnight
	}
	if i.state&4 != 0 {
		bg, fg = slate, muted
	}
	fill := func(r rect, c uint32) { fillRect.Call(dc, uintptr(unsafe.Pointer(&r)), d.brush(c)) }
	fill(r, bg)
	if f.label == "" {
		return
	}
	// Scale to the actual dialog units, including the user's font and DPI.
	height := int(r.bottom - r.top)
	size := (f.size*height + int(f.h)) / (int(f.h) * 2)
	if size < 1 {
		return
	}
	if f.id == 200 {
		edge := int32(max(2, height/22))
		for _, x := range []int32{0, r.right - edge} {
			for _, y := range []int32{0, r.bottom - edge} {
				fill(rect{x * 4 / 5, y, x*4/5 + r.right/5 + 1, y + edge}, teal)
				fill(rect{x, y * 4 / 5, x + edge, y*4/5 + r.bottom/5 + 1}, teal)
			}
		}
	}
	if f.align == pathText {
		gap := int32(height / 4)
		r.left += gap
		r.right -= gap
	}
	saved, _, _ := selectGDI.Call(dc, d.font(size, f.weight))
	oldMode, _, _ := setMode.Call(dc, 1)
	oldInk, _, _ := setInk.Call(dc, rgb(fg))
	// DT_NOPREFIX | DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS
	flags := 0x8824 | f.align
	if f.align == pathText {
		flags = 0x4824
	}
	drawText.Call(dc, uintptr(unsafe.Pointer(ptr(f.label))), ^uintptr(0), uintptr(unsafe.Pointer(&r)), uintptr(flags))
	setInk.Call(dc, oldInk)
	setMode.Call(dc, oldMode)
	selectGDI.Call(dc, saved)
	if f.button && i.state&16 != 0 && i.state&0x200 == 0 {
		r.left += 3
		r.top += 3
		r.bottom -= 3
		r.right -= 3
		drawFocus.Call(dc, uintptr(unsafe.Pointer(&r)))
	}
}

func dialogProc(hwnd, msg, wparam uintptr, lparam unsafe.Pointer) uintptr {
	switch msg {
	case 0x110: // WM_INITDIALOG
		module, _, _ := getModule.Call(0)
		for kind, metricID := range []uintptr{49, 11} { // SM_CXSMICON, SM_CXICON
			size, _, _ := metric.Call(metricID)
			icon, _, _ := loadImage.Call(module, 101, 1, size, size, 0x8000) // IMAGE_ICON | LR_SHARED
			if icon != 0 {
				setIcon.Call(hwnd, 0x80, uintptr(kind), icon)
			}
		}
		return 1
	case 0x136:
		return active.brush(midnight) // WM_CTLCOLORDLG
	case 0x2b: // WM_DRAWITEM
		if f, ok := active.fields[uint16(wparam)]; ok && lparam != nil {
			active.draw(f, (*drawItem)(lparam))
			return 1
		}
	case 0x111: // WM_COMMAND
		id := wparam & 0xffff
		if id == cancelID {
			endDialog.Call(hwnd, id)
			return 1
		}
		if wparam>>16 != 0 {
			return 0
		}
		if id == 110 || id == 111 || (id >= 300 && id < 300+uintptr(len(features))) {
			if id == 110 {
				selection = defaults()
			} else if id == 111 {
				selection = choices{}
			} else {
				key := features[id-300].key
				selection.enable(key, !selection[key])
			}
			for j, v := range features {
				n := uint16(300 + j)
				f := active.fields[n]
				f = toggleField(n, f.x, f.y, f.w, v)
				active.fields[n] = f
				handle, _, _ := systemProc("user32.dll", "GetDlgItem").Call(hwnd, uintptr(n))
				systemProc("user32.dll", "SetWindowTextW").Call(handle, uintptr(unsafe.Pointer(ptr(f.label))))
				systemProc("user32.dll", "InvalidateRect").Call(handle, 0, 1)
			}
			return 1
		}
		if wparam>>16 == 0 && active.fields[uint16(id)].button {
			endDialog.Call(hwnd, id)
			return 1
		}
	case 0x10:
		endDialog.Call(hwnd, cancelID)
		return 1
	}
	return 0
}
func prompt(path string, s snapshot) uintptr {
	style := &dialogStyle{map[uint16]field{}, map[uint32]uintptr{}, map[[2]int]uintptr{}}
	list, _ := layout(path, s)
	for _, f := range list {
		style.fields[f.id] = f
	}
	active = style
	defer func() { active = nil; style.close() }()
	d := template(title, path, s)
	module, _, _ := getModule.Call(0)
	result, _, e := dialogBox.Call(module, uintptr(unsafe.Pointer(&d[0])), 0, callback, 0)
	runtime.KeepAlive(d)
	if result == ^uintptr(0) || result == 0 {
		message("설치 창을 열지 못했습니다. 변경된 파일은 없습니다.\n"+e.Error(), failure)
		return cancelID
	}
	return result
}
