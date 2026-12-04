// nyasm ~ isa-lsp <3
// Copyright (c) 2026 Afonso "anakatt"
// SPDX-License-Identifier: MIT

#+feature dynamic-literals
package isa_lsp

import "core:bufio"
import "core:encoding/json"
import "core:mem"
import "core:os"
import "core:strings"

Document :: struct {
	uri, text: string,
	version: i64,
}

Server :: struct {
	docs: map[string]Document,
	allocator: mem.Allocator,
	initialized, shutdown: bool,
}

release :: proc(s: ^Server, doc: Document) {
	delete_key(&s.docs, doc.uri)
	delete(doc.uri, s.allocator)
	delete(doc.text, s.allocator)
}

publish :: proc(doc: Document, diagnostics: Array) {
	params := Object{"uri" = doc.uri, "version" = doc.version, "diagnostics" = diagnostics}
	send({"jsonrpc" = "2.0", "method" = "textDocument/publishDiagnostics", "params" = params})
}

handle :: proc(s: ^Server, body: []byte) -> (exit: bool) {
	packet, err := json.parse(body, .JSON, parse_integers=true)
	if err != nil {
		reject(json.Null(nil), -32700, "Invalid JSON")
		return
	}
	msg, valid := packet.(Object)
	method, named := msg["method"].(string)
	id, request := msg["id"]
	rpc_version, _ := msg["jsonrpc"].(string)
	if !valid || !named || rpc_version != "2.0" {
		reject(json.Null(nil), -32600, "Invalid JSON-RPC request")
		return
	}
	if method == "exit" do return true
	if method == "initialize" && request && !s.initialized {
		s.initialized = true
		caps := Object{"textDocumentSync" = i64(1), "positionEncoding" = "utf-16",
		               "completionProvider" = Object{}, "documentSymbolProvider" = true, "documentFormattingProvider" = true}
		reply(id, Object{"capabilities" = caps, "serverInfo" = Object{"name" = "isa-lsp"}})
		return
	}
	if !s.initialized || s.shutdown {
		if request {
			if s.shutdown do reject(id, -32600, "Server has shut down")
			else do reject(id, -32002, "Server has not initialized")
		}
		return
	}
	params, _ := msg["params"].(Object)
	item, _ := params["textDocument"].(Object)
	uri, _ := item["uri"].(string)
	doc, open := s.docs[uri]
	switch method {
	case "shutdown":
		if request {
			s.shutdown = true
			reply(id, json.Null(nil))
		}
	case "textDocument/didOpen", "textDocument/didChange":
		version, has_version := item["version"].(i64)
		text, has_text := item["text"].(string)
		if method == "textDocument/didChange" {
			changes, _ := params["contentChanges"].(Array)
			if !open || len(changes) == 0 || version <= doc.version do return
			change, _ := changes[len(changes)-1].(Object)
			if "range" in change do return // The server negotiated full sync.
			text, has_text = change["text"].(string)
		}
		if uri == "" || !has_version || !has_text do return
		if open do release(s, doc)
		doc = {strings.clone(uri, s.allocator), strings.clone(text, s.allocator), version}
		s.docs[doc.uri] = doc
		problems, _ := analyze(doc, false)
		publish(doc, problems)
	case "textDocument/didClose":
		if open {
			publish(doc, Array{})
			release(s, doc)
		}
	case "textDocument/documentSymbol", "textDocument/formatting", "textDocument/completion":
		if !request do return
		if !open {
			reject(id, -32602, "Document is not open")
		} else if method == "textDocument/completion" {
			pos, _ := params["position"].(Object)
			reply(id, complete(doc, pos))
		} else if method == "textDocument/documentSymbol" {
			_, symbols := analyze(doc, true)
			reply(id, symbols)
		} else {
			format_document(id, doc)
		}
	case:
		if request do reject(id, -32601, "Method not supported")
	}
	return
}

main :: proc() {
	server := Server{docs = make(map[string]Document), allocator = context.allocator}
	reader: bufio.Reader
	bufio.reader_init(&reader, os.to_reader(os.stdin))
	for {
		arena: mem.Dynamic_Arena
		mem.dynamic_arena_init(&arena)
		defer mem.dynamic_arena_destroy(&arena)
		context.allocator = mem.dynamic_arena_allocator(&arena)
		body, ok := read_packet(&reader)
		if !ok || handle(&server, body) do break
		free_all(context.temp_allocator)
	}
	bufio.reader_destroy(&reader)
	for uri, doc in server.docs {
		delete(uri)
		delete(doc.text)
	}
	delete(server.docs)
	if !server.shutdown do os.exit(1)
}
