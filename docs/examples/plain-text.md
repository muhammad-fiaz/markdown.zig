---
title: Plain-Text Extraction
description: Extract clean plain text directly from the AST without generating HTML using renderText in markdown.zig v0.0.1.
keywords: plain_text.zig, renderText, extract plain text markdown zig
---

# Plain-Text Extraction (`examples/plain_text.zig`)

`renderText` walks the AST directly without generating or stripping HTML tags:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Release Notes
        \\
        \\Read the [documentation](https://example.com/docs) and see ![Diagram](arch.png).
        \\
        \\- Fast
        \\- Safe
    ;

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const plain = try markdown.renderText(allocator, &document, .{
        .include_link_urls = true,
        .link_url_format = .parens,
    });
    defer allocator.free(plain);

    std.debug.print("{s}\n", .{plain});
}
```

## Output

```text
Release Notes

Read the documentation (https://example.com/docs) and see Diagram.

- Fast
- Safe
```

## Explanation

- `markdown.renderText` walks the AST directly without generating intermediate HTML.
- `.include_link_urls = true` and `.link_url_format = .parens` append `(https://example.com/docs)` after the link text, while images emit their alt text (`Diagram`).
