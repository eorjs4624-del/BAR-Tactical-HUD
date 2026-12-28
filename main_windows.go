//go:build !portable

// SPDX-License-Identifier: GPL-2.0-or-later
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"unsafe"
)

const title = product + "  |  " + version
const (
	okCancel = 1
	warn     = 0x30
	info     = 0x40
	failure  = 0x10
)

func systemProc(dll, fn string) *syscall.LazyProc {
	return syscall.NewLazyDLL(filepath.Join(os.Getenv("SystemRoot"), "System32", dll)).NewProc(fn)
}

var messageBox = systemProc("user32.dll", "MessageBoxW")
var openFile = systemProc("comdlg32.dll", "GetOpenFileNameW")

func ptr(s string) *uint16 {
	p, e := syscall.UTF16PtrFromString(s)
	if e != nil {
		panic(e)
	}
	return p
}
func message(s string, flags uintptr) uintptr {
	result, _, _ := messageBox.Call(0, uintptr(unsafe.Pointer(ptr(s))), uintptr(unsafe.Pointer(ptr(title))), flags|0x10000)
	return result
}

// Windows SDK OPENFILENAMEW layout. Choose only a known BAR launcher filename.
type ofn struct {
	size                  uint32
	owner, instance       uintptr
	filter, custom        *uint16
	maxCustom, index      uint32
	file                  *uint16
	maxFile               uint32
	fileTitle             *uint16
	maxFileTitle          uint32
	dir, title            *uint16
	flags                 uint32
	offset, extension     uint16
	defaultExt            *uint16
	data, hook            uintptr
	template              *uint16
	reserved              uintptr
	reservedSize, flagsEx uint32
}

func choose() (location, bool) {
	for {
		buf := make([]uint16, 32768)
		filters := append(syscall.StringToUTF16("Beyond All Reason"), syscall.StringToUTF16(strings.Join(launchers, ";"))...)
		filters = append(filters, 0)
		dialog := ofn{filter: &filters[0], index: 1, file: &buf[0], maxFile: uint32(len(buf)), title: ptr("Choose your installed BAR launcher"), flags: 0x00080000 | 0x1000 | 0x800 | 8 | 4}
		dialog.size = uint32(unsafe.Sizeof(dialog))
		result, _, _ := openFile.Call(uintptr(unsafe.Pointer(&dialog)))
		runtime.KeepAlive(dialog)
		if result == 0 {
			return location{}, false
		}
		file := syscall.UTF16ToString(buf)
		if l, ok := detect(filepath.Dir(file)); ok && strings.EqualFold(l.launcher, file) {
			return l, true
		}
		if message("Update BAR once, then choose Beyond-All-Reason.exe beside its data folder.", warn|okCancel) != 1 {
			return location{}, false
		}
	}
}
func main() {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	systemProc("user32.dll", "SetProcessDPIAware").Call()
	l, found := autoFind()
	if len(os.Args) > 1 {
		file, err := filepath.Abs(os.Args[1])
		if err != nil {
			message(err.Error(), failure)
			return
		}
		if !isDir(file) {
			file = filepath.Dir(file)
		}
		l, found = detect(file)
	}
	if !found {
		l, found = choose()
		if !found {
			return
		}
	}
	for {
		s, e := scan(l.data)
		if e != nil {
			if message(e.Error()+"\n\nChoose another location?", failure|4|0x100) != 6 {
				return
			}
			next, ok := choose()
			if !ok {
				return
			}
			l = next
			continue
		}
		selection = s.initial()
		action := prompt(l.data, s)
		if action == browseID {
			if next, ok := choose(); ok {
				l = next
			}
			continue
		}
		if action == cancelID {
			return
		}
		if now, ok := detect(filepath.Dir(l.launcher)); !ok || now != l {
			message("The installation path changed. Verify your launcher.", warn)
			return
		}
		if action == removeID && s.installed {
			if message(t("Uninstall "+product+" from this folder?", "이 위치에서 "+product+" 패치 파일을 모두 제거할까요?"), warn|okCancel|0x100) != 1 {
				return
			}
			if e = syncFiles(l.data, false, s); e != nil {
				message(e.Error(), failure)
				return
			}
			message(t("Removed. You can start BAR.", "제거했습니다. 게임을 실행해도 됩니다."), info)
			return
		}
		if action != installID {
			return
		}
		if !validSelection(selection) {
			message(pickOne, warn)
			continue
		}
		next := s.selectParts(selection).forInstall(false)
		count := 0
		for _, x := range next.files {
			if x.before != nil && x.after == nil {
				count++
			}
		}
		if count > 0 {
			msg := t("Apply these changes? This will remove previously installed files for disabled or retired components.", "이전에 설치한 기능 중 선택을 해제했거나 지원이 끝난 파일을 제거합니다. 계속할까요?")
			if korean {
				for _, x := range next.files {
					if x.a.path == "LuaUI/Widgets/gui_bar_ko_resources.lua" && x.before != nil {
						msg += "\n\n이전 통합판 HUD도 제거됩니다. HUD를 유지하려면 BAR Tactical HUD를 따로 설치하세요."
					}
				}
			}
			if message(msg, warn|okCancel|0x100) != 1 {
				continue
			}
		}
		if e = syncFiles(l.data, true, next); e != nil {
			message(e.Error(), failure)
			return
		}
		msg := t("Installed and verified. Enable user widgets, then type /barui in a match.", "설치 및 파일 검증 완료. 공식 런처에서 게임을 시작하세요.")
		if selection["voice"] {
			msg += "\n알림에서 음성 사용을 켜고 ko/barko를 선택하세요."
		}
		if selection["options"] {
			msg += "\n전투 중 /baroptions 명령으로 설정을 엽니다."
		}
		message(msg, info)
		return
	}
}
