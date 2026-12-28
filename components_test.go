// SPDX-License-Identifier: GPL-2.0-or-later
package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func check(t *testing.T, e error) {
	t.Helper()
	if e != nil {
		t.Fatal(e)
	}
}
func TestChoices(t *testing.T) {
	for mask := 0; mask < 1<<len(features); mask++ {
		m := choices{}
		for i, f := range features {
			if mask&(1<<i) != 0 {
				m.enable(f.key, true)
			}
		}
		if !validSelection(m) {
			continue
		}
		n, e := parseList(m.list())
		check(t, e)
		if n.list() != m.list() {
			t.Fatal(m)
		}
		for _, f := range features {
			if n[f.key] {
				for _, k := range f.needs {
					if !m[k] {
						t.Fatal(f.key, k)
					}
				}
			}
		}
	}
	var names = map[string]bool{}
	for _, a := range assets {
		if names[a.path] || strings.Contains(a.path, "..") || filepath.IsAbs(a.path) {
			t.Fatal(a.path)
		}
		names[a.path] = true
		if a.source != "" && !isRadio(a) && len(bytesOf(a)) == 0 {
			t.Fatal(a.path)
		}
	}
	selection = defaults()
	v, h := layout("Example folder", snapshot{installed: true})
	for _, f := range v {
		if f.y+f.h > h || f.x+f.w > 362 {
			t.Fatal(f.label)
		}
	}
}
func TestEveryFeature(t *testing.T) {
	for _, f := range features {
		m := choices{}
		m.enable(f.key, true)
		if !validSelection(m) {
			m.enable("timers", true)
		}
		for _, a := range assets {
			if !include(a, m) || !strings.HasSuffix(a.path, ".lua") {
				continue
			}
			data := materialize(a, bytesOf(a), m)
			if bytes.Contains(data, []byte(token)) {
				t.Fatal(a.path)
			}
			if bytes.Contains(data, []byte(header)) && !knownGenerated(a, data) {
				t.Fatal(f.key, a.path)
			}
			if knownGenerated(a, append(data, 10)) {
				t.Fatal("undetected local modification")
			}
		}
	}
}
func TestApplyChangeRemove(t *testing.T) {
	root := t.TempDir()
	keep := filepath.Join(root, "unrelated.txt")
	check(t, os.WriteFile(keep, []byte("keep"), 0600))
	s, e := scan(root)
	check(t, e)
	m := defaults()
	if korean {
		m.enable("named", false)
	}
	check(t, syncFiles(root, true, s.selectParts(m).forInstall(false)))
	s, e = scan(root)
	check(t, e)
	if s.initial().list() != m.list() {
		t.Fatal("profile lost")
	}
	single := "timers"
	if korean {
		single = "units"
	}
	n, e := parseList(single)
	check(t, e)
	check(t, syncFiles(root, true, s.selectParts(n).forInstall(false)))
	s, e = scan(root)
	check(t, e)
	for _, x := range s.files {
		if x.a.path != profilePath && (x.before != nil) != include(x.a, n) {
			t.Fatal(x.a.path)
		}
	}
	check(t, syncFiles(root, false, s))
	if !regular(keep) {
		t.Fatal("unrelated file removed")
	}
	s, e = scan(root)
	check(t, e)
	if s.installed {
		t.Fatal("files left behind")
	}
}
func TestRollback(t *testing.T) {
	root := t.TempDir()
	m := defaults()
	if korean {
		m.enable("voice", false)
	}
	s, e := scan(root)
	check(t, e)
	p := s.selectParts(m).forInstall(false)
	conflict := p.files[len(p.files)-1].a.path
	check(t, writeNew(filepath.Join(root, conflict), []byte("local edit")))
	if syncFiles(root, true, p) == nil {
		t.Fatal("expected conflict")
	}
	if regular(filepath.Join(root, p.files[0].a.path)) {
		t.Fatal("rollback failed")
	}
	if _, e = scan(root); e == nil {
		t.Fatal("local edit accepted")
	}
}
