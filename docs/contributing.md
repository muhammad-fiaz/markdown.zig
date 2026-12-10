---
title: Contributing
description: Development setup, Zig 0.17.1+ build commands, testing rules, and pull request guidelines for markdown.zig.
keywords: contribute markdown.zig, zig 0.17.1, zig build test, examples, pull request
---

# Contributing to markdown.zig

Contributions are welcome. Please review [`CONTRIBUTING.md`](https://github.com/muhammad-fiaz/markdown.zig/blob/main/CONTRIBUTING.md) and [`CODE_OF_CONDUCT.md`](https://github.com/muhammad-fiaz/markdown.zig/blob/main/CODE_OF_CONDUCT.md) in the repository before submitting changes.

## Development Requirements

- **Zig 0.17.1+** (required for building the library, running unit tests, and running examples).
- **Git** for version control.
- **Bun** (optional, only needed when editing and building the VitePress documentation under `docs/`).

Library consumers and library contributors working only on Zig code do not need Bun or Node.js.

## Local Development Workflow

```sh
git clone https://github.com/muhammad-fiaz/markdown.zig.git
cd markdown.zig

# Build the static library
zig build

# Run all inline unit tests and specification fixtures
zig build test

# Compile all examples
zig build examples

# Compile and run all examples
zig build run-all-examples

# Generate native Zig API documentation into zig-out/docs
zig build docs

# Check formatting
zig fmt --check build.zig src/ examples/
```

## Documentation Development

```sh
cd docs
bun install
bun run docs:dev
bun run docs:build
```

Do not commit generated directories such as `.zig-cache/`, `zig-out/`, `docs/.vitepress/dist/`, `docs/.vitepress/cache/`, or `docs/node_modules/`.

## Coding & Testing Standards

- **Explicit Allocators**: Every allocating function must accept a `std.mem.Allocator` from the caller. Never introduce global mutable allocators or hidden `page_allocator` fallbacks.
- **Explicit I/O**: Library code under `src/` must never read files, inspect environment variables, make network calls, or print directly to stdout/stderr.
- **Public Entry Point**: All public APIs belong in `src/markdown.zig`. Keep internal modules private.
- **Inline Unit Tests**: Place unit tests at the bottom of the relevant source file under `src/`, and verify leak-free cleanup with `std.testing.allocator` and `std.testing.checkAllAllocationFailures` where appropriate.
- **Code Formatting**: Format all Zig files with `zig fmt` before opening a pull request.
- **License**: All contributions are licensed under the [MIT License](/license).
