---
title: Formatting
description: Normalize and reformat Markdown ASTs back to clean CommonMark or GFM using renderMarkdown and writeMarkdown.
keywords: markdown formatter zig, renderMarkdown, writeMarkdown, normalize markdown
---

# Formatting

In `markdown.zig`, **formatting** converts a parsed `Document` AST back into normalized Markdown text via `renderMarkdown` or `writeMarkdown`, whereas **rendering** targets output formats like HTML, plain text, XML, or LaTeX.

## Basic Usage

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn formatSource(allocator: std.mem.Allocator, source: []const u8) ![]u8 {
    const document = try markdown.parse(allocator, source, .{ .profile = .gfm });
    defer document.deinit(allocator);

    return try markdown.renderMarkdown(allocator, &document, .{});
}
```

Or stream directly into a caller-provided writer:

```zig
try markdown.writeMarkdown(allocator, &out.writer, &document, .{});
```

You can also select `.markdown` or `.gfm` through `markdown.renderFormat(allocator, &document, .{ .format = .gfm })`.

## What Formatting Preserves and Normalizes

Because formatting walks the parsed AST:

- **Headings**: Emits clean ATX headings with consistent spacing.
- **Lists**: Normalizes bullet markers, ordered list numbering, and task list checkboxes (`- [ ]` / `- [x]`).
- **Code Blocks**: Preserves fenced code blocks and info strings verbatim without altering code contents.
- **Tables**: Emits normalized GFM pipe tables with column alignment markers.
- **Raw HTML & Math**: Preserves raw HTML and math blocks/spans according to their AST nodes.
- **Links & Images**: Re-emits link destinations, titles, and alt text cleanly.

## Before and After Example

Input:

```markdown
#   Messy Heading
*   item one
* [X]   done task
```

Formatted output from `renderMarkdown`:

```markdown
# Messy Heading

- item one
- [x] done task
```

Formatting operates purely in memory on the AST and returns a caller-owned `[]u8` (when using `renderMarkdown`), which must be freed with `allocator.free(...)`.
