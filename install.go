// SPDX-License-Identifier: GPL-2.0-or-later
package main

import (
	"bytes"
	"crypto/sha256"
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

//go:embed payload/*
var content embed.FS

type asset struct{ source, path string }

var assets = []asset{
	{"gui_bar_tactical_hud.lua", "LuaUI/Widgets/gui_bar_tactical_hud/gui_bar_tactical_hud.lua"},
	{"manifest.json", "LuaUI/Widgets/gui_bar_tactical_hud/manifest.json"},
	{"cover.png", "LuaUI/Widgets/gui_bar_tactical_hud/cover.png"},
	{"Pretendard-SemiBold.ttf", "LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-SemiBold.ttf"},
	{"HangulTactics-Medium.ttf", "LuaUI/Widgets/gui_bar_tactical_hud/HangulTactics-Medium.ttf"},
	{"Pretendard-OFL.txt", "LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-OFL.txt"},
	{"GPL-2.0-or-later.txt", "LuaUI/Widgets/gui_bar_tactical_hud/GPL-2.0-or-later.txt"},
}
var prior = map[string][]string{
	"LuaUI/Widgets/gui_bar_tactical_hud/GPL-2.0-or-later.txt":     {"aaf135472f81c5b4a0dca9367e5bb5e9750032b5bebe5442b36e4c0a47430df3"},
	"LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-OFL.txt":       {"b04538c9abec39a3db75108cf0af0fd9c77032fe8aa2cf38345b4d250e98e38e"},
	"LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-SemiBold.ttf":  {"5e1c548732af70873103066c16e1369b9a8a871f0b38c321a1d5bc73e43cea2d"},
	"LuaUI/Widgets/gui_bar_tactical_hud/cover.png":                {"d18c16fcaabffc1d52af84bcd713a4322ab89e019a6f04345df613750908b6fc"},
	"LuaUI/Widgets/gui_bar_tactical_hud/gui_bar_tactical_hud.lua": {"7f9326a6d120262118ed5974596f8f5355df38d322ea97a8bd2b50a988a21721"},
	"LuaUI/Widgets/gui_bar_tactical_hud/manifest.json":            {"90170550b800409fc0621ab2a439b1a4366c1aab53331384aa82af174edb6385"},
}
var launchers = []string{"Beyond-All-Reason.exe", "Beyond All Reason.exe", "BeyondAllReason.exe"}

type location struct{ launcher, data string }

func isDir(p string) bool   { s, e := os.Stat(p); return e == nil && s.IsDir() }
func regular(p string) bool { s, e := os.Lstat(p); return e == nil && s.Mode().IsRegular() }

func detect(dir string) (location, bool) {
	dir = filepath.Clean(dir)
	if strings.EqualFold(filepath.Base(dir), "data") {
		dir = filepath.Dir(dir)
	}
	data := filepath.Join(dir, "data")
	initialized := isDir(filepath.Join(data, "engine")) && (isDir(filepath.Join(data, "pool")) || isDir(filepath.Join(data, "packages")))
	packaged := regular(filepath.Join(dir, "resources", "app.asar")) && regular(filepath.Join(dir, "bin", "pr-downloader.exe"))
	// Leave the directory empty if an old Windows launcher installation needs migration.
	pendingMigration := !regular(filepath.Join(data, "springsettings.cfg")) && regular(filepath.Join(data, "..", "..", "data", "springsettings.cfg"))
	if (!initialized && !packaged) || pendingMigration {
		return location{}, false
	}
	for _, n := range launchers {
		p := filepath.Join(dir, n)
		if regular(p) {
			return location{p, data}, true
		}
	}
	return location{}, false
}
func autoFind() (location, bool) {
	for _, key := range []string{"LOCALAPPDATA", "ProgramFiles", "ProgramFiles(x86)"} {
		root := os.Getenv(key)
		if root == "" || !filepath.IsAbs(root) {
			continue
		}
		for _, parent := range []string{"Programs", ""} {
			for _, name := range launchers {
				if l, ok := detect(filepath.Join(root, parent, strings.TrimSuffix(name, ".exe"))); ok {
					return l, true
				}
			}
		}
	}
	return location{}, false
}
func bytesOf(a asset) []byte {
	if isRadio(a) {
		return pairedAudio(strings.TrimPrefix(a.source, "radio/"))
	}
	if a.source == "" {
		return nil
	}
	b, e := content.ReadFile("payload/" + a.source)
	if e != nil {
		panic(e)
	}
	return b
}

func writeNew(p string, b []byte) error {
	if e := os.MkdirAll(filepath.Dir(p), 0755); e != nil {
		return e
	}
	f, e := os.OpenFile(p, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0644)
	if e != nil {
		return e
	}
	_, e = f.Write(b)
	if e == nil {
		e = f.Sync()
	}
	closeErr := f.Close()
	if e == nil {
		e = closeErr
	}
	if e != nil {
		e = errors.Join(e, os.Remove(p))
	}
	return e
}

type step struct {
	a             asset
	before, after []byte
}
type snapshot struct {
	files             []step
	installed, legacy bool
	repair            *step
	particleValue     string
	cfgErr            error
}

func readExisting(root string, a asset) ([]byte, error) {
	p := filepath.Clean(root)
	for _, part := range append([]string{""}, strings.Split(a.path, "/")...) {
		p = filepath.Join(p, part)
		st, err := os.Lstat(p)
		if errors.Is(err, fs.ErrNotExist) {
			return nil, nil
		}
		if err != nil {
			return nil, err
		}
		if st.Mode()&os.ModeSymlink != 0 {
			return nil, fmt.Errorf("Cannot modify a link.\n%s", p)
		}
		if p == filepath.Join(root, a.path) && (!st.Mode().IsRegular() || st.Size() > 12<<20) {
			return nil, fmt.Errorf("Unable to inspect existing file.\n%s", p)
		}
	}
	return os.ReadFile(p)
}
func same(a, b []byte) bool { return (a == nil) == (b == nil) && bytes.Equal(a, b) }

// A non-nil, zero-length placeholder is reserved for a complete paired WAV.
// Missing files are nil. An empty existing file always fails validation below.
// Keep the real previous bytes for legacy clips so rollback restores them exactly.
var embeddedPair = []byte{}

func expand(a asset, data []byte) []byte {
	if data != nil && len(data) == 0 && isRadio(a) {
		return bytesOf(a)
	}
	return data
}
func scan(root string) (s snapshot, err error) {
	for _, a := range assets {
		var want []byte
		old, e := readExisting(root, a)
		if e != nil {
			return s, e
		}
		if isRadio(a) && old == nil {
			want = embeddedPair
		} else {
			want = bytesOf(a)
		}
		if old != nil {
			if same(old, want) {
				if isRadio(a) {
					want = embeddedPair
				}
				old = want // Share immutable bytes in the transaction snapshot.
			} else {
				h := fmt.Sprintf("%x", sha256.Sum256(old))
				found := knownGenerated(a, old)
				for _, known := range prior[a.path] {
					if h == known {
						found = true
						break
					}
				}
				if !found {
					return s, fmt.Errorf("Another version or local edit was found.\nBack up the indicated file and move it aside first.\n\n%s", filepath.Join(root, a.path))
				}
				s.legacy = true
			}
			s.installed = true
		}
		if isRadio(a) {
			want = embeddedPair
		}
		s.files = append(s.files, step{a, old, want})
	}

	// A fully installed 1.2 also has the same core language files.
	if s.installed {
		for _, x := range s.files {
			if x.before == nil && x.after != nil {
				s.legacy = true
				break
			}
		}
	}

	return s, nil
}
func replace(root string, x step) error {
	x.before = expand(x.a, x.before)
	x.after = expand(x.a, x.after)
	current, e := readExisting(root, x.a)
	if e != nil {
		return e
	}
	if !same(current, x.before) {
		return fmt.Errorf("File changed during setup.\n%s", x.a.path)
	}
	p := filepath.Join(root, x.a.path)
	if x.after == nil {
		return os.Remove(p)
	}
	if x.before == nil {
		return writeNew(p, x.after)
	}
	f, e := os.CreateTemp(filepath.Dir(p), ".bar-ko-*.tmp")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	if _, e = f.Write(x.after); e == nil {
		e = f.Sync()
	}
	if closeErr := f.Close(); e == nil {
		e = closeErr
	}
	if e != nil {
		return e
	}
	current, e = readExisting(root, x.a)
	if e != nil {
		return e
	}
	if !same(current, x.before) {
		return fmt.Errorf("Concurrent change detected.\n%s", x.a.path)
	}
	return os.Rename(f.Name(), p)
}

// The dialog offers repair separately. When skipped, do not read, back
// up or change the settings as part of the patch transaction.
func (s snapshot) forInstall(repair bool) snapshot {
	if !repair {
		s.cfgErr = nil
		s.repair = nil
	}
	return s
}

func syncFiles(root string, install bool, s snapshot) (err error) {
	changes := make([]step, 0, len(s.files))
	defer func() {
		if err == nil {
			return
		}
		for i := len(changes) - 1; i >= 0; i-- {
			x := changes[i]
			e := replace(root, step{x.a, x.after, x.before})
			if e != nil {
				err = errors.Join(err, fmt.Errorf("Rollback error  %w", e))
			}
		}
	}()
	for i := 0; i < len(s.files); i++ {
		idx := i
		if !install {
			idx = len(s.files) - 1 - i
		}
		x := s.files[idx]
		if !install {
			x.after = nil
		}
		if same(x.before, x.after) {
			continue
		}
		if err = replace(root, x); err != nil {
			return err
		}
		changes = append(changes, x)
	}
	for _, x := range s.files {
		a := x.a
		var want []byte
		if install {
			want = expand(a, x.after)
		}
		actual, e := readExisting(root, a)
		if e != nil {
			return e
		}
		if !same(actual, want) {
			return fmt.Errorf("Verification failed\n%s", a.path)
		}
	}
	return nil
}
