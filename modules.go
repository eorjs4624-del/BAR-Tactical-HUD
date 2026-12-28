// SPDX-License-Identifier: GPL-2.0-or-later
package main

import (
	"bytes"
	"fmt"
	"strconv"
	"strings"
)

type feature struct {
	key, label string
	on         bool
	needs      []string
}
type choices map[string]bool

func (m choices) any(keys ...string) bool {
	for _, k := range keys {
		if m[k] {
			return true
		}
	}
	return false
}
func defaults() choices {
	m := choices{}
	for _, f := range features {
		m[f.key] = f.on
	}
	return m
}
func (m choices) copy() choices {
	n := choices{}
	for k, v := range m {
		n[k] = v
	}
	return n
}
func (m choices) enable(key string, on bool) {
	m[key] = on
	for _, f := range features {
		if on && f.key == key {
			for _, dep := range f.needs {
				if !m[dep] {
					m.enable(dep, true)
				}
			}
		}
		if !on && m[f.key] {
			for _, dep := range f.needs {
				if dep == key {
					m.enable(f.key, false)
				}
			}
		}
	}
}
func (m choices) list() string {
	out := []string{}
	for _, f := range features {
		if m[f.key] {
			out = append(out, f.key)
		}
	}
	return strings.Join(out, ",")
}
func parseList(s string) (choices, error) {
	m := choices{}
	for _, key := range strings.Split(s, ",") {
		valid := false
		for _, f := range features {
			if f.key == key {
				valid = true
				m.enable(key, true)
				break
			}
		}
		if !valid {
			return nil, fmt.Errorf("Unknown component %q", key)
		}
	}
	if !validSelection(m) {
		return nil, fmt.Errorf("%s", pickOne)
	}
	return m, nil
}

// The header is data only. Accept only a canonical list, and only if the entire
// installed script matches one that can be generated from this source.
const header = "-- BAR components 1.24-beta.1 "
const token = "-- @installed-components"

func render(src []byte, m choices) []byte {
	if !bytes.Contains(src, []byte(token)) {
		return src
	}
	var b strings.Builder
	b.WriteString(header + m.list() + "\nlocal parts = {")
	for _, f := range features {
		b.WriteString(f.key + "=" + strconv.FormatBool(m[f.key]) + ",")
	}
	b.WriteString("}")
	return bytes.Replace(src, []byte(token), []byte(b.String()), 1)
}
func knownGenerated(a asset, b []byte) bool {
	if a.path == profilePath {
		m, e := parseList(string(b))
		return e == nil && m.list() == string(b)
	}
	if !strings.HasSuffix(a.path, ".lua") {
		return false
	}
	_, tail, ok := bytes.Cut(b, []byte(header))
	if !ok {
		return false
	}
	line, _, _ := bytes.Cut(tail, []byte("\n"))
	if len(line) > 480 {
		return false
	}
	m, e := parseList(string(line))
	if e != nil {
		return false
	}
	return bytes.Equal(b, materialize(a, bytesOf(a), m))
}
func (s snapshot) initial() choices {
	for _, x := range s.files {
		if x.a.path == profilePath && x.before != nil {
			if m, e := parseList(string(x.before)); e == nil {
				return m
			}
		}
	}
	return defaults()
}
func (s snapshot) selectParts(m choices) snapshot {
	files := make([]step, 0, len(s.files))
	for _, x := range s.files {
		if x.a.path == profilePath {
			x.after = []byte(m.list())
		} else if !include(x.a, m) {
			x.after = nil
		} else if !isRadio(x.a) {
			x.after = materialize(x.a, x.after, m)
		}
		if x.before != nil || x.after != nil {
			files = append(files, x)
		}
	}
	s.files = files
	return s
}
func init() { assets = append(assets, asset{"", profilePath}) }
