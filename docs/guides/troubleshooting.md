---
title: Troubleshooting
description: Common build, configuration, and runtime issues when using markdown.zig v0.0.1.
keywords: troubleshooting markdown.zig, zig 0.17.1, InvalidConfiguration, OutOfMemory
---

# Troubleshooting

## Compiler or Build Errors

- **Wrong Zig Version**: `markdown.zig` `v0.0.1` targets **Zig 0.17.1+**. Check your active compiler with `zig version`.
- **Missing `@import("markdown")`**: Verify your `build.zig` calls `const markdown_dep = b.dependency("markdown", .{ .target = target, .optimize = optimize });` and `exe.root_module.addImport("markdown", markdown_dep.module("markdown"));`.

## Runtime & Configuration Errors

- **`error.InvalidConfiguration`**: One or more `.{ ... }` fields has an invalid value (such as `max_nesting_depth = 0`, `tab_width = 0`, or `max_input_size = 0`). Use `markdown.validateParse` or `markdown.validateHtml` to inspect the exact field path and message.
- **`error.InputTooLarge` or `error.MaxNestingDepthExceeded`**: Increase the corresponding bound under `.limits` if your application intentionally processes very large or deeply nested documents.
- **Tables or Task Lists Rendered as Plain Paragraphs**: Ensure `.profile = .gfm` or `.gfm = .{ .enabled = true, .tables = true, .task_lists = true }` is set in `markdown.parse`. By default, `markdown.parse` uses `.commonmark`.

## Memory Leaks in Tests

If `std.testing.allocator` reports a leak:

- Ensure `defer document.deinit(allocator);` is called for every `markdown.parse`.
- Ensure `defer allocator.free(output);` is called for every `renderHtml`, `renderText`, `renderMarkdown`, or `collectPlainText` result.
- Ensure `freeExtractedHeadings`, `freeExtractedLinks`, and `freeExtractedImages` are called for extracted slices.
- Ensure `registry.deinit()` is called on `ExtensionRegistry`.
