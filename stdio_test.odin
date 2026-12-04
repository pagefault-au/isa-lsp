// Copyright (c) 2026 Afonso "anakatt"
// SPDX-License-Identifier: MIT

package isa_lsp

import "core:bufio"
import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"

@(test)
editor_session :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	dir, err := os.make_directory_temp("", "isa-stdio-*", context.allocator)
	if !testing.expect(t, err == nil) do return
	defer os.remove_all(dir)
	input, input_err := os.create_temp_file(dir, "client-*")
	if !testing.expect(t, input_err == nil) do return
	defer os.close(input)
	messages := []string{
		`{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"capabilities":{}}}`,
		`{"jsonrpc":"2.0","method":"initialized","params":{}}`,
		`{"jsonrpc":"2.0","method":"textDocument/didOpen","params":{"textDocument":{"uri":"untitled:/index.isa","text":"architecture arm im","version":1}}}`,
		`{"jsonrpc":"2.0","id":2,"method":"textDocument/completion","params":{"textDocument":{"uri":"untitled:/index.isa"},"position":{"line":0,"character":19}}}`,
		`{"jsonrpc":"2.0","method":"textDocument/didChange","params":{"textDocument":{"uri":"untitled:/index.isa","version":2},"contentChanges":[{"text":"architecture 🌱 implemented"}]}}`,
		`{"jsonrpc":"2.0","id":3,"method":"textDocument/formatting","params":{"textDocument":{"uri":"untitled:/index.isa"}}}`,
		`{"jsonrpc":"2.0","id":4,"method":"textDocument/documentSymbol","params":{"textDocument":{"uri":"untitled:/index.isa"}}}`,
		`{"jsonrpc":"2.0","method":"textDocument/didClose","params":{"textDocument":{"uri":"untitled:/index.isa"}}}`,
		`{"jsonrpc":"2.0","id":5,"method":"shutdown"}`,
		`{"jsonrpc":"2.0","method":"exit"}`,
	}
	for msg in messages do fmt.fprintf(input, "Content-Length: %d\r\n\r\n%s", len(msg), msg)
	_, _ = os.seek(input, 0, .Start)
	exe, _ := filepath.join({dir, "server"})
	cmd := []string{"odin", "run", #directory, fmt.aprintf("-out:%s", exe)}
	state, stdout, stderr, run_err := os.process_exec({command = cmd, stdin = input}, context.allocator)
	if !testing.expect(t, run_err == nil && state.success, string(stderr)) do return
	raw: strings.Reader
	reader: bufio.Reader
	bufio.reader_init(&reader, strings.to_reader(&raw, string(stdout)))
	replies: [8]Object
	for &reply in replies {
		body, ok := read_packet(&reader)
		if !testing.expect(t, ok) do return
		value, parse_err := json.parse(body, .JSON, parse_integers=true)
		if !testing.expect(t, parse_err == nil) do return
		reply = value.(Object)
	}
	testing.expect_value(t, replies[0]["id"].(i64), 1)
	testing.expect_value(t, len(replies[1]["params"].(Object)["diagnostics"].(Array)), 1)
	items := replies[2]["result"].(Array)
	testing.expect_value(t, items[0].(Object)["label"].(string), "implemented")
	testing.expect_value(t, len(replies[3]["params"].(Object)["diagnostics"].(Array)), 0)
	edit := replies[4]["result"].(Array)[0].(Object)
	testing.expect_value(t, edit["newText"].(string), "architecture 🌱  implemented\n")
	end := edit["range"].(Object)["end"].(Object)
	testing.expect_value(t, end["character"].(i64), 27)
	symbol := replies[5]["result"].(Array)[0].(Object)
	testing.expect_value(t, symbol["name"].(string), "🌱")
	testing.expect_value(t, len(replies[6]["params"].(Object)["diagnostics"].(Array)), 0)
	testing.expect_value(t, replies[7]["id"].(i64), 5)
}
