// nyasm ~ isa-lsp <3
// Copyright (c) 2026 Afonso "anakatt"
// SPDX-License-Identifier: MIT

#+feature dynamic-literals
package isa_lsp

import "core:strings"

keywords :: proc(words: []string, prefix: string) -> (items: Array) {
	for word in words {
		if strings.has_prefix(word, prefix) {
			append(&items, Object{"label" = word, "kind" = i64(14)})
		}
	}
	return
}

prefix_at :: proc(text: string, units: i64) -> (string, bool) {
	column: i64
	for r, offset in text {
		if column == units do return text[:offset], true
		column += 2 if r > 0xffff else 1
	}
	return text, column == units
}

complete :: proc(doc: Document, pos: Object) -> Array {
	line, has_line := pos["line"].(i64)
	column, has_column := pos["character"].(i64)
	lines := strings.split_lines(doc.text)
	if !has_line || !has_column || line < 0 || line >= i64(len(lines)) do return {}
	before, valid := prefix_at(lines[int(line)], column)
	if !valid do return {}
	fragment := strings.trim_left(before, " ")
	indent := len(before) - len(fragment)
	if strings.has_suffix(doc.uri, "/index.isa") && indent == 0 {
		words := strings.fields(fragment)
		if len(words) >= 2 && words[0] == "architecture" {
			if len(words) == 2 && strings.has_suffix(fragment, " ") {
				return keywords({"implemented", "unimplemented"}, "")
			}
			if len(words) == 3 && !strings.has_suffix(fragment, " ") {
				return keywords({"implemented", "unimplemented"}, words[2])
			}
		}
		return keywords({"architecture", "role"}, fragment)
	}
	if strings.contains_any(fragment, " \t#") do return {}
	if indent == 0 && strings.contains(doc.uri, "/instructions/") {
		return keywords({"instruction"}, fragment)
	}
	for i := int(line)-1; i >= 0; i -= 1 {
		raw := lines[i]
		content := strings.trim_space(raw)
		if content == "" || strings.has_prefix(content, "#") do continue
		parent_indent := len(raw) - len(strings.trim_left(raw, " "))
		if parent_indent >= indent do continue
		if parent_indent + 2 != indent do break
		switch strings.fields(content)[0] {
		case "instruction":
			return keywords({"form", "state", "context", "syntax", "on"}, fragment)
		case "form":
			return keywords({"operand", "state", "context", "encoding", "syntax", "alias", "accept", "hint"}, fragment)
		}
		break
	}
	return {}
}
