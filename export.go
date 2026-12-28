//go:build !windows || portable

// SPDX-License-Identifier: GPL-2.0-or-later
package main

import (
	"fmt"
	"os"
	"path/filepath"
)

// Only export to a new directory. The native installer also supports upgrades.
func main() {
	if len(os.Args) == 2 && os.Args[1] == "list" {
		for _, f := range features {
			fmt.Println(f.key, f.label, f.needs)
		}
		return
	}
	if len(os.Args) < 2 || len(os.Args) > 3 {
		fmt.Fprintln(os.Stderr, "Usage: export NEW-DIR [component,component] or list")
		os.Exit(2)
	}
	m := defaults()
	var e error
	if len(os.Args) > 2 {
		m, e = parseList(os.Args[2])
		if e != nil {
			panic(e)
		}
	}
	p, e := filepath.Abs(os.Args[1])
	if e != nil {
		panic(e)
	}
	if e = os.Mkdir(p, 0755); e != nil {
		panic(e)
	}
	for _, a := range assets {
		if a.path == profilePath {
			if e = writeNew(filepath.Join(p, a.path), []byte(m.list())); e != nil {
				panic(e)
			}
			continue
		}
		if !include(a, m) {
			continue
		}
		if e = writeNew(filepath.Join(p, a.path), materialize(a, bytesOf(a), m)); e != nil {
			panic(e)
		}
	}
	fmt.Println(product, m.list())
}
