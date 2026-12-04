// Native port of the Iroha formatter. See NOTICE.
// SPDX-License-Identifier: Apache-2.0

package isa_lsp

import "core:slice"
import "core:strings"
import "core:unicode"

Table_Row :: struct {
	kind, value, condition: string,
	words, attrs: Lines,
}

// An attribute can contain a quoted string, including embedded whitespace.
table_tokens :: proc(text: string) -> Table_Row {
	row: Table_Row
	if strings.has_prefix(text, "when ") {
		row.kind, row.condition = "when", strings.trim_space(text[5:])
		return row
	}
	before_guard, _, guard := strings.partition(text, " when ")
	head, _, value := strings.partition(before_guard, " => ")
	row.value, row.condition = strings.trim_space(value), strings.trim_space(guard)
	start, closing := -1, -1
	for r, i in head {
		if i <= closing do continue
		if unicode.is_space(r) {
			if start >= 0 {
				add_table_token(&row, head[start:i])
				start = -1
			}
			continue
		}
		if start < 0 do start = i
		if r == '"' {
			end := strings.index_byte(head[i+1:], '"')
			if end >= 0 do closing = i+1+end
		}
	}
	if start >= 0 do add_table_token(&row, head[start:])
	return row
}

add_table_token :: proc(row: ^Table_Row, word: string) {
	if row.kind == "" {
		row.kind = word
	} else if strings.index_byte(word, '=') > 0 && word[0] != '/' && word[0] != '{' && word[0] != '~' {
		append(&row.attrs, word)
	} else {
		append(&row.words, word)
	}
}

Block :: struct {
	indices: [dynamic]int,
	labelled, listed: bool,
	depth: int,
}

format_table :: proc(rows: []Row) -> Lines {
	parts := make([]Table_Row, len(rows))
	parents := make([]int, len(rows))
	stack: [dynamic]int
	Count_Key :: struct {parent: int, kind: string}
	counts: map[Count_Key]int
	for row, i in rows {
		if row.indent < 0 do continue
		parts[i] = table_tokens(row.text)
		resize(&stack, min(len(stack), row.indent/2))
		parent := stack[len(stack)-1] if len(stack) > 0 else -1
		parents[i] = parent
		counts[{parent, parts[i].kind}] += 1
		append(&stack, i)
	}
	blocks: [dynamic]Block
	open: map[int]int
	for row, i in rows {
		if row.indent < 0 {
			clear(&open)
			continue
		}
		depth := row.indent/2
		for level in open {
			if level > depth do delete_key(&open, level)
		}
		parent := parents[i]
		parent_kind := parts[parent].kind if parent >= 0 else ""
		labelled := parent_kind == "relation" || parent_kind == "convert" || parent_kind == "choice" || parent_kind == "policy"
		block, found := open[depth]
		part := parts[i]
		if !found || !labelled && parts[blocks[block].indices[0]].kind != part.kind {
			listed := part.kind == "features" || part.kind == "lacks" || part.kind == "prefer" || part.kind == "emit" ||
				depth > 0 && !labelled && len(part.attrs) == 0 && part.value == "" && part.condition == "" && counts[{parent, part.kind}] == 1
			block = len(blocks)
			append(&blocks, Block{labelled = labelled, listed = listed, depth = depth})
			open[depth] = block
		}
		append(&blocks[block].indices, i)
	}
	rendered := make([]string, len(rows))
	for row, i in rows do rendered[i] = row.text
	for block in blocks do layout_block(block, parts, rendered)
	out: Lines
	append(&out, ..rendered)
	return out
}

attribute_slots :: proc(block: Block, parts: []Table_Row) -> map[string]int {
	waiting: Lines
	before: map[string][dynamic]string
	for i in block.indices {
		previous := ""
		for attr in parts[i].attrs {
			key, _, _ := strings.partition(attr, "=")
			if key not_in before {
				before[key] = nil
				append(&waiting, key)
			}
			if previous != "" && !slice.contains(before[key][:], previous) do append(&before[key], previous)
			previous = key
		}
	}
	slots: map[string]int
	for len(waiting) > 0 {
		// In a cycle, retain the first outstanding key in source order.
		chosen := 0
		for key, i in waiting {
			ready := true
			for dep in before[key] {
				if dep not_in slots { ready = false; break }
			}
			if ready { chosen = i; break }
		}
		slots[waiting[chosen]] = len(slots)+2
		ordered_remove(&waiting, chosen)
	}
	return slots
}

Cell :: struct {
	slot: int,
	text: string,
	prefix: int, // byte offset of the wrappable part, or -1 for an indivisible cell
}

make_cells :: proc(row: Table_Row, slots: map[string]int, listed: bool) -> (cells: [dynamic]Cell) {
	if row.kind == "when" && len(row.words) == 0 && len(row.attrs) == 0 && row.value == "" do return
	if len(row.words) > 0 {
		if listed {
			append(&cells, Cell{0, strings.join(row.words[:], " "), 0})
		} else {
			append(&cells, Cell{0, row.words[0], -1})
			if len(row.words) > 1 do append(&cells, Cell{1, strings.join(row.words[1:], " "), 0})
		}
	}
	for attr in row.attrs {
		key, _, _ := strings.partition(attr, "=")
		slot := slots[key]
		if len(cells) > 0 && slot <= cells[len(cells)-1].slot {
			cell := &cells[len(cells)-1]
			cell.text, cell.prefix = concat({cell.text, "  ", attr}), -1
		} else {
			prefix := len(key)+1 if strings.contains(attr, ",") else -1
			append(&cells, Cell{slot, attr, prefix})
		}
	}
	arrow := len(slots)+2
	if row.value != "" do append(&cells, Cell{arrow, concat({"=> ", row.value}), 3})
	if row.condition != "" {
		prefix := 5 if has_logic(row.condition) else -1
		append(&cells, Cell{arrow+1, concat({"when ", row.condition}), prefix})
	}
	return
}

widest :: proc(sizes: []int) -> int {
	if len(sizes) == 0 do return 0
	slice.sort(sizes)
	last := len(sizes)-1
	if last > 1 && sizes[last]-sizes[last-1] > 16 do return sizes[last-1]
	return sizes[last]
}

least_width :: proc(cell: Cell) -> int {
	if cell.prefix < 0 do return columns(cell.text)
	w := 0
	for p in wrap(cell.text[cell.prefix:], 0, 0) do w = max(w, p.shift+columns(p.text))
	return columns(cell.text[:cell.prefix])+w
}

cell_positions :: proc(grid: [][dynamic]Cell, count, start: int) -> []int {
	Entry :: struct {cell: Cell, previous, next_width: int}
	by_slot := make([][dynamic]Entry, count)
	for cells in grid {
		for cell, i in cells {
			prev := cells[i-1].slot if i > 0 else -1
			next := columns(cells[i+1].text) if i+1 < len(cells) else -1
			append(&by_slot[cell.slot], Entry{cell, prev, next})
		}
	}
	x, widths := make([]int, count), make([]int, count)
	first_attr := max(int)
	for entries, slot in by_slot {
		if len(entries) == 0 do continue
		reach, longest := -1, 0
		for entry in entries {
			p := entry.previous
			if p >= 0 && widths[p] > 0 do reach = max(reach, x[p]+widths[p]+2)
			longest = max(longest, columns(entry.cell.text))
		}
		if reach < 0 do reach = first_attr if first_attr < max(int) else start
		if slot > 0 && reach+longest > LINE_WIDTH {
			sizes: [dynamic]int
			for entry in entries do append(&sizes, least_width(entry.cell))
			reach = min(reach, LINE_WIDTH-widest(sizes[:]))
		}
		x[slot] = max(start, reach)
		if slot > 1 do first_attr = min(first_attr, x[slot])
		sizes: [dynamic]int
		for entry in entries {
			room := 2+entry.next_width if entry.next_width >= 0 else 0
			w := columns(entry.cell.text)
			if (entry.next_width >= 0 || slot < 2) && x[slot]+w+room <= LINE_WIDTH do append(&sizes, w)
		}
		widths[slot] = widest(sizes[:])
	}
	return x
}

emit_cells :: proc(lead: string, cells: []Cell, positions: []int, depth: int) -> string {
	lines: Lines
	line := lead
	deep := 2*depth+3
	for cell, i in cells {
		x := positions[cell.slot]
		if i > 0 && columns(line)+2 > x {
			if strings.has_prefix(cell.text, "#") || strings.has_prefix(cell.text, ",") {
				x = columns(line)+2
			} else {
				append(&lines, strings.trim_right_space(line))
				line, x = "", max(x, deep)
			}
		}
		if cell.prefix < 0 || x+columns(cell.text) <= LINE_WIDTH {
			line = concat({padded(line, x), cell.text})
			continue
		}
		prefix := cell.text[:cell.prefix]
		hang := x+columns(prefix)
		pieces := wrap(cell.text[cell.prefix:], LINE_WIDTH-hang, LINE_WIDTH-hang)
		line = concat({padded(line, x), prefix, pieces[0].text})
		for p in pieces[1:] {
			append(&lines, strings.trim_right_space(line))
			line = concat({spaces(max(hang+p.shift, deep)), p.text})
		}
	}
	append(&lines, strings.trim_right_space(line))
	return strings.join(lines[:], "\n")
}

layout_block :: proc(block: Block, parts: []Table_Row, output: []string) {
	slots := attribute_slots(block, parts)
	grid := make([][dynamic]Cell, len(block.indices))
	width := 0
	for i, j in block.indices {
		width = max(width, columns(parts[i].kind))
		grid[j] = make_cells(parts[i], slots, block.listed)
	}
	indent := spaces(2*block.depth)
	gap := "  " if block.labelled else " "
	x := cell_positions(grid, len(slots)+4, len(indent)+width+len(gap))
	for i, j in block.indices {
		part := parts[i]
		if len(grid[j]) == 0 {
			if part.kind == "when" {
				lead := concat({indent, "when "})
				prefix := 0 if has_logic(part.condition) else -1
				output[i] = emit_cells(lead, {Cell{0, part.condition, prefix}}, {len(lead)}, block.depth)
			} else {
				output[i] = concat({indent, part.kind})
			}
		} else {
			lead := concat({indent, padded(part.kind, width), gap})
			output[i] = emit_cells(lead, grid[j][:], x, block.depth)
		}
	}
}
