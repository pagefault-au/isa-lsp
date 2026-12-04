// Native port of the Iroha formatter. See NOTICE.
// SPDX-License-Identifier: Apache-2.0

package isa_lsp

import "core:encoding/entity"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:unicode/utf8"

columns :: utf8.rune_count_in_string
concat :: strings.concatenate
Lines :: [dynamic]string

spaces :: proc(n: int) -> string {
	return strings.repeat(" ", max(0, n))
}

padded :: proc(s: string, width: int) -> string {
	return concat({s, spaces(width-columns(s))})
}

first_word :: proc(s: string) -> string {
	rest := s
	word, _ := strings.fields_iterator(&rest)
	return word
}

Format_Mode :: enum {Table, Instructions, Descriptions}

glob_matches :: proc(path, pattern: []string) -> bool {
	if len(pattern) == 0 do return len(path) == 0
	if pattern[0] == "**" {
		for i in 0..=len(path) {
			if glob_matches(path[i:], pattern[1:]) do return true
		}
		return false
	}
	if len(path) == 0 do return false
	matched, _ := filepath.match(pattern[0], path[0])
	return matched && glob_matches(path[1:], pattern[1:])
}

format_mode :: proc(doc: Document) -> Format_Mode {
	path := doc.uri
	local := strings.has_prefix(path, "file:///") || strings.has_prefix(path, "file://localhost/")
	if local {
		path = path[len("file://"):]
		if strings.has_prefix(path, "localhost/") do path = path[len("localhost"):]
		path, _, _ = entity.percent_decode(path)
		when ODIN_OS == .Windows {
			if len(path) > 2 && path[2] == ':' do path = path[1:]
		}
	}
	if filepath.base(path) == "index.isa" do return .Table
	if local {
		for dir := filepath.dir(path); dir != ""; {
			index_path, _ := filepath.join({dir, "index.isa"})
			data, err := os.read_entire_file(index_path, context.allocator)
			if err == nil {
				parts := strings.split(strings.trim_left(path[len(dir):], "/"), "/")
				for row in logical_rows(string(data)) {
					fields := strings.fields(row.text)
					if row.indent != 0 || len(fields) < 3 || fields[0] != "role" do continue
					for pattern in fields[2:] {
						if glob_matches(parts, strings.split(pattern, "/")) {
							switch fields[1] {
							case "instructions": return .Instructions
							case "descriptions": return .Descriptions
							case: return .Table
							}
						}
					}
				}
				break
			}
			parent := filepath.dir(dir)
			if parent == dir do break
			dir = parent
		}
	}
	if filepath.base(path) == "descriptions.isa" do return .Descriptions
	if strings.contains(path, "/instructions/") do return .Instructions
	for line in strings.split_lines(doc.text) {
		if strings.has_prefix(line, "instruction ") do return .Instructions
	}
	return .Table
}

format_buffer :: proc(doc: Document) -> (string, bool) {
	rows := logical_rows(doc.text, true)
	out: Lines
	#partial switch format_mode(doc) {
	case .Instructions:
		ok: bool
		out, ok = format_instructions(rows[:])
		if !ok do return "", false
	case .Descriptions: out = format_descriptions(spaced_rows(rows[:]))
	case .Table: out = format_table(spaced_rows(rows[:]))
	}
	append(&out, "")
	formatted := strings.join(out[:], "\n") if len(out) > 1 else "\n"
	if strings.contains(doc.text, "\r\n") && strings.count(doc.text, "\r\n") == strings.count(doc.text, "\n") {
		formatted, _ = strings.replace_all(formatted, "\n", "\r\n")
	}
	return formatted, true
}

format_document :: proc(id: Value, doc: Document) {
	text, ok := format_buffer(doc)
	if !ok {
		reject(id, -32803, "Incomplete instruction row")
		return
	}
	edits: Array
	if text != doc.text {
		edit := make(Object)
		edit["range"] = span(position(0, 0), end_position(doc.text))
		edit["newText"] = text
		append(&edits, edit)
	}
	reply(id, edits)
}

// Insert blank separators at changes of top-level kind and around parent rows.
spaced_rows :: proc(rows: []Row) -> []Row {
	upcoming := -1
	following := make([]int, len(rows))
	parents := make([]bool, len(rows))
	for i := len(rows)-1; i >= 0; i -= 1 {
		if rows[i].indent >= 0 {
			parents[i] = upcoming >= 0 && rows[upcoming].indent/2 > rows[i].indent/2
			upcoming = i
		}
		following[i] = upcoming
	}
	out: [dynamic]Row
	last := -1
	pending := false
	for row, i in rows {
		if row.indent < 0 && row.text == "" {
			pending = true
			continue
		}
		next := following[i]
		fresh := next >= 0 && rows[next].indent/2 == 0 && last >= 0 &&
			(parents[next] || parents[last] || first_word(rows[next].text) != first_word(rows[last].text))
		if len(out) > 0 && (pending || fresh && out[len(out)-1].indent >= 0) {
			append(&out, Row{indent = -1})
		}
		append(&out, row)
		pending = false
		if row.indent >= 0 && row.indent/2 == 0 do last = i
	}
	return out[:]
}
