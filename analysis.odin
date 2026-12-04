// nyasm ~ isa-lsp <3
// Copyright (c) 2026 Afonso "anakatt"
// SPDX-License-Identifier: MIT

#+feature dynamic-literals
package isa_lsp

import "core:strings"

position :: proc(line, column: int) -> Object {
	return {"line" = i64(line), "character" = i64(column)}
}

span :: proc(first, last: Object) -> Object {
	return {"start" = first, "end" = last}
}

utf16_width :: proc(text: string) -> int {
	n := 0
	for r in text do n += 2 if r > 0xffff else 1
	return n
}

end_position :: proc(text: string) -> Object {
	lines := strings.split_lines(text)
	return position(len(lines)-1, utf16_width(lines[len(lines)-1]))
}

Row :: struct {
	line, indent, width: int,
	text: string,
	tabbed: bool,
}

// Match source.lines: a gap of more than two spaces continues the preceding
// logical row. Comments and blank lines end a continuation.
logical_rows :: proc(text: string, keep_trivia := false) -> [dynamic]Row {
	rows: [dynamic]Row
	previous := -1
	for raw, line in strings.split_lines(text) {
		content := strings.trim_space(raw)
		if content == "" || strings.has_prefix(content, "#") {
			previous = -1
			if keep_trivia {
				append(&rows, Row{line = line, indent = -1, text = strings.trim_right_space(raw)})
			}
			continue
		}
		indent := len(raw) - len(strings.trim_left(raw, " "))
		tabbed := strings.contains(raw, "\t")
		if previous >= 0 && indent > rows[previous].indent + 2 {
			row := &rows[previous]
			gap := "" if strings.has_prefix(content, ",") else " "
			row.text = strings.concatenate({row.text, gap, content})
			row.tabbed = row.tabbed || tabbed
			continue
		}
		previous = len(rows)
		append(&rows, Row{line, indent, utf16_width(raw), content, tabbed})
	}
	return rows
}

analyze :: proc(doc: Document, outline: bool) -> (diagnostics, symbols: Array) {
	is_index := strings.has_suffix(doc.uri, "/index.isa")
	stack_depth := 0
	for row in logical_rows(doc.text) {
		fields := strings.fields(row.text)
		kind := fields[0]
		depth := row.indent / 2
		message := ""
		if row.tabbed || row.indent % 2 != 0 {
			message = "Indent with pairs of spaces."
		} else if depth > stack_depth {
			message = "Indented too far for this row's parent."
		} else if is_index {
			switch {
			case depth != 0:
				message = "Index declarations start at column one."
			case kind == "architecture":
				if len(fields) != 3 || (fields[2] != "implemented" && fields[2] != "unimplemented") {
					message = "Expected architecture NAME implemented|unimplemented."
				}
			case kind == "role":
				if len(fields) < 3 do message = "Expected role NAME PATH..."
			case:
				message = "Expected an architecture or role declaration."
			}
		} else if depth == 0 && kind == "instruction" && len(fields) < 2 {
			message = "Expected an instruction name."
		}
		stack_depth = depth+1
		if !outline && message != "" {
			text_range := span(position(row.line, 0), position(row.line, row.width))
			append(&diagnostics, Object{"range" = text_range, "severity" = i64(1), "source" = "isa-lsp", "message" = message})
		}
		if outline && depth == 0 {
			name := fields[1] if len(fields) > 1 else kind
			symbol_kind := i64(13) // Variable
			switch kind {
			case "architecture", "role": symbol_kind = 2 // Module
			case "type", "class": symbol_kind = 5 // Class
			case "enum": symbol_kind = 10
			case "instruction": symbol_kind = 12 // Function
			}
			loc := Object{"uri" = doc.uri, "range" = span(position(row.line, 0), position(row.line, row.width))}
			append(&symbols, Object{"name" = name, "kind" = symbol_kind, "containerName" = kind, "location" = loc})
		}
	}
	return
}
