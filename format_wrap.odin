// Native port of the Iroha formatter. See NOTICE.
// SPDX-License-Identifier: Apache-2.0

package isa_lsp

import "core:strings"
import "core:unicode/utf8"

LINE_WIDTH :: 150

has_logic :: proc(text: string) -> bool {
	return strings.contains(text, " & ") || strings.contains(text, " | ")
}

Break_Group :: struct { opener: int, alternatives: bool }
Break_Point :: struct { depth, rank, cut, resume, group: int }
Piece :: struct { shift, start: int, text: string }

// Conditions prefer shallow breaks and disjunctions. Retain the enclosing
// opener so nested alternatives can align beneath it on continuation lines.
wrap :: proc(text: string, width, continuation_width: int, prose := false) -> []Piece {
	pieces: [dynamic]Piece
	if columns(text) <= width {
		append(&pieces, Piece{text = text})
		return pieces[:]
	}
	runes := utf8.string_to_runes(text)
	groups: [dynamic]Break_Group
	stack: [dynamic]int
	points: [dynamic]Break_Point
	append(&groups, Break_Group{opener = -1})
	append(&stack, 0)
	expression := !prose && has_logic(text)
	commas := !strings.contains(text, " ")
	for i in 0..<len(runes)-1 {
		c := runes[i]
		group := stack[len(stack)-1]
		switch c {
		case '(', '{', '[':
			append(&stack, len(groups))
			append(&groups, Break_Group{opener = i})
		case ')', '}', ']':
			if len(stack) > 1 do pop(&stack)
		case ',':
			if commas && i > 0 && len(stack) == 1 {
				append(&points, Break_Point{cut = i, resume = i, group = group})
			}
		case ' ':
			if i == 0 || runes[i-1] == ' ' || runes[i+1] == ' ' || runes[i+1] == ',' || runes[i+1] == '#' do continue
			if !expression {
				append(&points, Break_Point{cut = i, resume = i+1, group = 0})
			} else if i >= 2 && runes[i-2] == ' ' && (runes[i-1] == '|' || runes[i-1] == '&') {
				disjunction := runes[i-1] == '|'
				groups[group].alternatives = groups[group].alternatives || disjunction
				append(&points, Break_Point{1-len(stack), int(disjunction), i, i+1, group})
			}
		}
	}
	start, shift, cursor := 0, 0, 0
	available := width
	for len(runes)-start > available {
		for cursor < len(points) && points[cursor].cut <= start do cursor += 1
		if cursor == len(points) do break
		best := points[cursor]
		for point in points[cursor:] {
			if point.cut > start+available do break
			if point.depth > best.depth || point.depth == best.depth && point.rank >= best.rank {
				best = point
			}
		}
		append(&pieces, Piece{shift, start, utf8.runes_to_string(runes[start:best.cut])})
		group := groups[best.group]
		shift = 0
		for i := len(pieces)-1; i >= 0; i -= 1 {
			if pieces[i].start <= group.opener {
				shift = pieces[i].shift + group.opener + 1 - pieces[i].start
				break
			}
		}
		if group.alternatives && best.rank == 0 do shift += 2
		start = best.resume
		available = continuation_width-shift
	}
	append(&pieces, Piece{shift, start, utf8.runes_to_string(runes[start:])})
	return pieces[:]
}

format_descriptions :: proc(rows: []Row) -> Lines {
	out: Lines
	scope_width := make([]int, len(rows))
	run_start, width, previous_indent := 0, 0, -1
	for row, i in rows {
		words := strings.fields(row.text)
		if row.indent > 0 && previous_indent != 0 && len(words) >= 3 && words[0] == "on" {
			width = max(width, columns(words[1]))
		} else {
			for j in run_start..<i do scope_width[j] = width
			run_start, width = i+1, 0
		}
		if row.indent >= 0 do previous_indent = row.indent
	}
	for j in run_start..<len(rows) do scope_width[j] = width
	for row, i in rows {
		if row.indent <= 0 {
			append(&out, row.text)
			continue
		}
		lead := spaces(row.indent/2*2)
		body := row.text
		hang := len(lead)+4
		if scope_width[i] > 0 {
			_, _ = strings.fields_iterator(&body)
			scope, _ := strings.fields_iterator(&body)
			body = strings.trim_left_space(body)
			lead = concat({lead, "on ", padded(scope, scope_width[i]), "  "})
			hang = columns(lead)
		}
		for piece, j in wrap(body, LINE_WIDTH-columns(lead), LINE_WIDTH-hang, true) {
			prefix := lead if j == 0 else spaces(hang+piece.shift)
			append(&out, concat({prefix, piece.text}))
		}
	}
	return out
}
