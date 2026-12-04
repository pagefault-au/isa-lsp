// Copyright (c) 2026 Afonso "anakatt"
// SPDX-License-Identifier: MIT

package isa_lsp

import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"

@(test)
formatter_buffers :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	Case :: struct {uri, input, expected: string}
	cases := []Case{
		{"untitled:/index.isa", "architecture arm implemented\narchitecture riscv unimplemented", "architecture arm    implemented\narchitecture riscv  unimplemented\n"},
		{"untitled:/types.isa", "type i8 bits=8\ntype i16 bits=16", "type i8   bits=8\ntype i16  bits=16\n"},
		{"untitled:/descriptions.isa", "ADD\n  Adds 🌱.\n\nSUB\n  Subtracts.", "ADD\n  Adds 🌱.\n\nSUB\n  Subtracts.\n"},
		{"untitled:/instructions/new.isa", "instruction ADD\r\n  form\r\n    operand r i8 value\r\n", "instruction ADD\r\n\r\n  form\r\n    operand   r  i8  value\r\n"},
		{"untitled:/empty.isa", "", "\n"},
	}
	for example in cases {
		text, ok := format_buffer({uri = example.uri, text = example.input})
		testing.expect(t, ok)
		testing.expect_value(t, text, example.expected)
	}
	_, ok := format_buffer({uri = "untitled:/instructions/new.isa", text = "instruction A\n  form\n    operand r"})
	testing.expect(t, !ok)
}

@(test)
manifest_glob_for_unsaved_file :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	dir, err := os.make_directory_temp("", "isa-roles-*", context.allocator)
	if !testing.expect(t, err == nil) do return
	defer os.remove_all(dir)
	path, _ := filepath.join({dir, "index.isa"})
	testing.expect(t, os.write_entire_file(path, "role descriptions notes/**/*.isa\n") == nil)
	path, _ = strings.replace_all(dir, "\\", "/")
	prefix := "file://" if strings.has_prefix(path, "/") else "file:///"
	uri := concat({prefix, path, "/notes/new%20file.isa"})
	testing.expect_value(t, format_mode({uri = uri}), Format_Mode.Descriptions)
}
