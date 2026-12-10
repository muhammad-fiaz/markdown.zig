---
title: Markdown Formatting
description: Normalize Markdown documents back to clean CommonMark or GFM using renderMarkdown and writeMarkdown.
keywords: renderMarkdown, writeMarkdown, markdown formatter example
---

# Markdown Formatting

Format parsed Markdown back into normalized Markdown text using `renderMarkdown` (or `writeMarkdown` for streaming to a writer):

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\#   Title
        \\
        \\*   First item
        \\* [X]   Completed task
    ;

    const document = try markdown.parse(allocator, source, .{
        .profile = .gfm,
    });
    defer document.deinit(allocator);

    const formatted = try markdown.renderMarkdown(allocator, &document, .{});
    defer allocator.free(formatted);

    std.debug.print("{s}", .{formatted});
}
```

## Expected Output

```markdown
# Title

- First item
- [x] Completed task
```

## Explanation

- Parsing with `.profile = .gfm` preserves GFM task list state (`[X]` normalized to `[x]`).
- `renderMarkdown` walks the AST and emits canonical ATX headings, normalized `-` list markers, and consistent blank-line spacing.
- Free the returned `[]u8` slice with `allocator.free(formatted)`.
