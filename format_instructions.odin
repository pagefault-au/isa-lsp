// Native port of the Iroha formatter. See NOTICE.
// SPDX-License-Identifier: Apache-2.0

package isa_lsp

import "core:strings"

Instruction_Row :: struct {
	cells: [2]string,
	rest, children: Lines,
}

flush_instructions :: proc(out: ^Lines, block: []Instruction_Row, kind: string, indent: int) {
	widths: [2]int
	n := 2 if kind == "operand" else 1
	for row in block {
		for i in 0..<n do widths[i] = max(widths[i], columns(row.cells[i]))
	}
	lead := concat({spaces(indent), padded(kind, 9), " "})
	for row in block {
		parts: Lines
		for i in 0..<n do append(&parts, padded(row.cells[i], widths[i]))
		append(&parts, ..row.rest[:])
		append(out, strings.trim_right_space(concat({lead, strings.join(parts[:], "  ")})))
		append(out, ..row.children[:])
	}
}

format_instructions :: proc(rows: []Row) -> (Lines, bool) {
	out: Lines
	block: [dynamic]Instruction_Row
	last_kind := ""
	level := 0
	for row in rows {
		if row.text == "" do continue
		indent := max(0, row.indent)
		line := concat({spaces(indent), row.text})
		head, sep, condition := strings.partition(strings.trim_space(row.text), " when ")
		tokens := strings.fields(head)
		kind := tokens[0]
		guard := ""
		if sep != "" do guard = concat({"when ", strings.trim_space(condition)})
		if len(block) > 0 && kind == "when" && indent > level {
			append(&block[len(block)-1].children, line)
			continue
		}
		if len(block) > 0 && (kind != last_kind || indent != level) {
			flush_instructions(&out, block[:], last_kind, level)
			clear(&block)
		}
		switch kind {
		case "instruction", "form":
			if kind == "form" || len(out) > 0 do append(&out, "")
			if kind == "instruction" && len(out) > 0 do append(&out, "")
			n := 2 if len(tokens) > 1 && !strings.contains(tokens[1], "=") else 1
			parts: Lines
			append(&parts, strings.join(tokens[:n], " "))
			append(&parts, ..tokens[n:])
			if guard != "" do append(&parts, guard)
			prefix := spaces(indent) if kind == "form" else ""
			append(&out, concat({prefix, strings.join(parts[:], "  ")}))
		case "operand", "encoding", "state", "context":
			parsed: Instruction_Row
			args := tokens[1:]
			switch kind {
			case "operand":
				if len(args) < 2 do return nil, false
				parsed.cells = {args[0], args[1]}
				append(&parsed.rest, ..args[2:])
			case "encoding":
				n := 0
				for n < len(args) && !strings.contains(args[n], "=") && args[n] != "alternate" do n += 1
				parsed.cells[0] = strings.join(args[:n], " ")
				append(&parsed.rest, ..args[n:])
			case:
				if len(args) == 0 do return nil, false
				parsed.cells[0] = args[0]
				append(&parsed.rest, strings.join(args[1:], " "))
			}
			if guard != "" do append(&parsed.rest, guard)
			append(&block, parsed)
			last_kind, level = kind, indent
		case:
			append(&out, line)
		}
	}
	flush_instructions(&out, block[:], last_kind, level)
	return out, true
}
