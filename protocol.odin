// nyasm ~ isa-lsp <3
// Copyright (c) 2026 Afonso "anakatt"
// SPDX-License-Identifier: MIT

#+feature dynamic-literals
package isa_lsp

import "core:bufio"
import "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:os"
import "core:strconv"
import "core:strings"

Object :: json.Object
Array :: json.Array
Value :: json.Value

read_packet :: proc(reader: ^bufio.Reader) -> ([]byte, bool) {
	size := -1
	for {
		line, err := bufio.reader_read_slice(reader, '\n')
		if err != nil do return nil, false
		header := strings.trim_space(string(line))
		if header == "" do break
		colon := strings.index_byte(header, ':')
		if colon < 0 do return nil, false
		if strings.equal_fold(header[:colon], "Content-Length") {
			n, ok := strconv.parse_int(strings.trim_space(header[colon+1:]), 10)
			if !ok || size >= 0 || n < 0 || n > 64*1024*1024 do return nil, false
			size = n
		}
	}
	if size < 0 do return nil, false
	body := make([]byte, size)
	_, err := io.read_full(bufio.reader_to_stream(reader), body)
	return body, err == nil
}

send :: proc(body: Object) {
	data, err := json.unparse(body)
	if err != nil do os.exit(1)
	fmt.printf("Content-Length: %d\r\n\r\n", len(data))
	for rest := data; len(rest) > 0; {
		n, write_err := os.write_string(os.stdout, rest)
		if write_err != nil || n == 0 do os.exit(1)
		rest = rest[n:]
	}
}

reply :: proc(id, result: Value) {
	send({"jsonrpc" = "2.0", "id" = id, "result" = result})
}

reject :: proc(id: Value, code: i64, message: string) {
	send({"jsonrpc" = "2.0", "id" = id, "error" = Object{"code" = code, "message" = message}})
}
