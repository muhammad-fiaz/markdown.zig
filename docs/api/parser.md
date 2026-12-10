---
title: Parser API
description: API reference for markdown.parse, markdown.Parser, markdown.markdownToHtml, and markdown.writeMarkdownToHtml in v0.0.1.
keywords: markdown.parse, markdown.Parser, markdownToHtml, writeMarkdownToHtml
---

# Parser API

## `markdown.parse`

```zig
pub fn parse(allocator: std.mem.Allocator, source: []const u8, options: anytype) ParseError!Document
```

Parses `source` into an owned `Document`.

- **Parameters**:
  - `allocator`: Caller-owned `std.mem.Allocator` used for AST nodes, strings, and temporary parser state.
  - `source`: UTF-8 Markdown byte slice.
  - `options`: Inline `.{ ... }` configuration (or `.{}` for defaults).
- **Returns**: Owned `Document`. Must be released with `document.deinit(allocator)`.
- **Errors**: `ParseError` (`OutOfMemory`, `InvalidConfiguration`, `InvalidUtf8`, `InputTooLarge`, `MaxNestingDepthExceeded`, `MaxNodesExceeded`, `MaxParseStepsExceeded`, etc.).

```zig
const doc = try markdown.parse(allocator, "# Title\n\nBody.", .{ .profile = .gfm });
defer doc.deinit(allocator);
```

---

## `markdown.Parser`

Reusable parser holding validated baseline options.

### `Parser.init`

```zig
pub fn init(options: anytype) ParseError!Parser
```

Validates `options` and returns a `Parser` value (no heap allocation).

### `Parser.parse`

```zig
pub fn parse(self: *const Parser, allocator: std.mem.Allocator, source: []const u8, overrides: anytype) ParseError!Document
```

Parses `source` using the baseline `Parser` configuration with optional per-call overrides (`.profile`, `.max_input_size`, `.max_nesting_depth`, `.track_source_positions`, `.gfm_enabled`, `.gfm_tables`, `.gfm_task_lists`, `.gfm_strikethrough`, `.gfm_autolinks`, `.footnotes`, `.math`, `.frontmatter`).

---

## `markdown.markdownToHtml`

```zig
pub fn markdownToHtml(
    allocator: std.mem.Allocator,
    source: []const u8,
    parse_options: anytype,
    html_options: anytype,
) (ParseError || RenderError)![]u8
```

Convenience helper that parses `source`, renders HTML, destroys the intermediate `Document`, and returns a caller-owned `[]u8` slice. Free the returned slice with `allocator.free(html)`.

---

## `markdown.writeMarkdownToHtml`

```zig
pub fn writeMarkdownToHtml(
    allocator: std.mem.Allocator,
    writer: anytype,
    source: []const u8,
    parse_options: anytype,
    html_options: anytype,
) (ParseError || RenderError)!void
```

Parses `source` and writes HTML directly to `writer`, releasing the intermediate `Document` before returning.
