# Iroha ISA language server

`isa-lsp` is an Odin language server for editing Iroha `.isa` files. It works on the current editor buffer, including unsaved changes.

## Use in an editor

For VS Code, install the extension and open an `.isa` file. The VSIX includes the native server and formatter. See the [VS Code extension](https://github.com/pagefault-au/vscode).

For another LSP client, build the executable from the repository root with Odin on your PATH.

```sh
mkdir -p bin
odin build . -vet -o:speed -out:bin/isa-lsp
```

Set the client’s server command to the absolute path of `bin/isa-lsp`, use **stdio** as the transport, and associate `*.isa` with the language ID `isa`. The client starts the server without arguments and sends the full buffer on changes. Positions use UTF-16.

## Editor features

- **Diagnostics** flag indentation errors, malformed index entries, and missing instruction names when a buffer opens or changes.
- **Completion** suggests index keywords and architecture statuses, plus keywords inside instruction and form blocks. For example, typing `op` on a child line beneath `form` suggests `operand`.
- **Document symbols** list top-level declarations in the editor’s outline.
- **Format Document** returns edits for the open buffer. The native formatter reads role globs from the nearest architecture index and handles instruction blocks, aligned tables, and wrapped descriptions.

## Test

From the repository root, run the formatter and stdio integration tests.

```sh
odin test . -vet
```

The suite builds a temporary server, sends editor requests, and checks diagnostics, completions, symbols, and formatting of unsaved buffers.

See the [license](LICENSE).
