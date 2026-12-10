---
title: Performance
description: Best practices for high-throughput Markdown parsing and rendering with markdown.zig v0.0.1.
keywords: markdown performance zig, zero allocation writer, arena allocator, parser reuse
---

# Performance

`markdown.zig` is designed for predictable performance and minimal heap overhead.

## Practical Recommendations

1. **Use Writer APIs for Streaming**: When writing HTML, plain text, or Markdown to an existing buffer, file, or HTTP response stream, prefer `writeHtml`, `writeText`, or `writeMarkdown` over `render*` to avoid extra intermediate slice allocations.
2. **Use `ArenaAllocator` per Request**: For web handlers or static site page builds, wrap a `std.heap.ArenaAllocator` around `parse` + `renderHtml` and reset/deinit the arena once per document.
3. **Disable Unused Tracking**: If you do not need line/column spans or original source slices in the AST, leave `.ast = .{ .track_source_positions = false, .retain_source = false }` at defaults.
4. **Reuse `Parser`**: Use `markdown.Parser.init(.{ ... })` when parsing batches of documents with shared settings.
5. **Tune `.limits`**: Bound `max_input_size`, `max_nesting_depth`, and `max_ast_nodes` to match your workload so adversarial inputs fail fast.
