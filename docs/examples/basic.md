---
title: Basic Parsing
description: Minimal examples of parsing Markdown into an owned AST and rendering HTML with markdown.zig v0.0.1.
keywords: basic_parsing.zig, markdown_to_html.zig, zig markdown example
---

# Basic Parsing

## Parse into an Owned AST (`examples/basic_parsing.zig`)

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Hello Zig
        \\
        \\This document is parsed into an owned **AST**.
        \\
        \\- Explicit allocators
        \\- Zero hidden I/O
    ;

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const total_nodes = try markdown.countNodes(allocator, document.root);
    std.debug.print("Profile: {s}\n", .{document.profile.displayName()});
    std.debug.print("Top-level blocks: {d}, total AST nodes: {d}\n", .{
        document.root.children.len,
        total_nodes,
    });
}
```

### Output

```text
Profile: CommonMark 0.31.2
Top-level blocks: 3, total AST nodes: 15
```

### Explanation

- `markdown.parse(allocator, source, .{})` parses the Markdown slice into an owned `Document` using the default `.commonmark` profile.
- `defer document.deinit(allocator);` releases all AST nodes and strings when leaving scope.
- `markdown.countNodes` walks the AST starting at `document.root` and counts every block and inline node.

## Parse and Render HTML (`examples/markdown_to_html.zig`)

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source = "# Hello\n\n**Markdown** in Zig with [links](https://ziglang.org).\n";

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
```

### Output

```html
<h1>Hello</h1>
<p><strong>Markdown</strong> in Zig with <a href="https://ziglang.org">links</a>.</p>
```

### Explanation

- `markdown.renderHtml` renders the parsed `Document` into a caller-owned `[]u8` HTML slice.
- Both `document.deinit(allocator)` and `allocator.free(html)` are explicit, ensuring zero leaks under `DebugAllocator`.
