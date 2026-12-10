---
title: Formatter API
description: API reference for renderMarkdown and writeMarkdown AST-to-Markdown formatting in markdown.zig v0.0.1.
keywords: renderMarkdown, writeMarkdown, markdown formatter api
---

# Formatter API

## `markdown.renderMarkdown`

```zig
pub fn renderMarkdown(allocator: std.mem.Allocator, doc: *const Document, options: anytype) RenderError![]u8
```

Formats `doc` back into normalized Markdown text and returns a caller-owned `[]u8`.

- Free the returned slice with `allocator.free(formatted)`.

## `markdown.writeMarkdown`

```zig
pub fn writeMarkdown(
    allocator: std.mem.Allocator,
    writer: anytype,
    doc: *const Document,
    options: anytype,
) RenderError!void
```

Streams formatted Markdown directly into `writer`.

## Dialect Selection via `renderFormat`

You can also format to `.markdown` or `.gfm` via `renderFormat`:

```zig
const formatted = try markdown.renderFormat(allocator, &document, .{
    .format = .gfm,
});
defer allocator.free(formatted);
```
