---
title: Getting Started
description: End-to-end walkthrough for parsing Markdown, inspecting the AST, rendering HTML or plain text, and freeing resources in markdown.zig v0.0.1.
keywords: markdown.zig getting started, zig markdown tutorial, parse render html
---

# Getting Started

This guide walks through a complete workflow using `markdown.zig` (`v0.0.1`).

## Step 1: Import the Module

Once `markdown` is wired in `build.zig`, import it in your Zig file:

```zig
const std = @import("std");
const markdown = @import("markdown");
```

All public types and functions are exposed from `src/markdown.zig` through `@import("markdown")`.

## Step 2: Prepare an Allocator and Input

`markdown.zig` never creates or hides an allocator. You pass a `std.mem.Allocator` explicitly to every allocating function:

```zig
var gpa: std.heap.DebugAllocator(.{}) = .init;
defer std.debug.assert(gpa.deinit() == .ok);
const allocator = gpa.allocator();

const source =
    \\# Project Notes
    \\
    \\- [x] Parse Markdown
    \\- [ ] Render HTML
    \\
    \\Visit [Zig](https://ziglang.org) for details.
;
```

## Step 3: Parse into an Owned `Document`

Call `markdown.parse(allocator, source, .{ ... })`:

```zig
const document = try markdown.parse(allocator, source, .{
    .profile = .gfm,
});
defer document.deinit(allocator);
```

- The returned `Document` owns all AST nodes and strings it allocated.
- Always call `document.deinit(allocator)` with the same allocator when you are done.

## Step 4: Inspect the AST (Optional)

You can inspect `document.root` directly or use built-in helpers:

```zig
const node_count = try markdown.countNodes(allocator, document.root);
const headings = try markdown.extractHeadings(allocator, &document);
defer markdown.freeExtractedHeadings(allocator, headings);

const links = try markdown.extractLinks(allocator, &document);
defer markdown.freeExtractedLinks(allocator, links);

std.debug.print("Nodes: {d}, Headings: {d}, Links: {d}\n", .{
    node_count,
    headings.len,
    links.len,
});
```

## Step 5: Render to HTML, Plain Text, or Writers

Render the parsed `Document` to an allocated slice or write directly to a caller-provided writer:

```zig
const html = try markdown.renderHtml(allocator, &document, .{
    .heading_ids = .github,
});
defer allocator.free(html);

const plain = try markdown.renderText(allocator, &document, .{});
defer allocator.free(plain);
```

Or use the one-shot helper when you do not need to keep the AST:

```zig
const quick_html = try markdown.markdownToHtml(allocator, source, .{ .profile = .gfm }, .{});
defer allocator.free(quick_html);
```

## Complete Working Example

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
        \\**markdown.zig** parses CommonMark and GFM into an owned AST.
        \\
        \\| Feature | Status |
        \\| :--- | :---: |
        \\| Tables | Ready |
    ;

    const document = try markdown.parse(allocator, source, .{
        .profile = .gfm,
        .gfm = .{
            .tables = true,
            .task_lists = true,
        },
    });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);

    std.debug.print("{s}\n", .{html});
}
```
