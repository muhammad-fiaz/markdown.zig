---
title: AST Inspection
description: Extract headings, links, and images from a parsed Document AST in markdown.zig v0.0.1.
keywords: ast_traversal.zig, extractHeadings, extractLinks, extractImages
---

# AST Inspection (`examples/ast_traversal.zig`)

Extract headings, links, and images directly from a parsed `Document` and release each extracted slice with its dedicated cleanup function:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Overview
        \\
        \\Check out [Zig](https://ziglang.org) and ![Logo](logo.svg).
        \\
        \\## Architecture
        \\
        \\Modular design.
    ;

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const headings = try markdown.extractHeadings(allocator, &document);
    defer markdown.freeExtractedHeadings(allocator, headings);
    for (headings) |h| {
        std.debug.print("H{d}: {s}\n", .{ h.level, h.text });
    }

    const links = try markdown.extractLinks(allocator, &document);
    defer markdown.freeExtractedLinks(allocator, links);
    for (links) |lnk| {
        std.debug.print("Link: {s} -> {s}\n", .{ lnk.text, lnk.url });
    }

    const images = try markdown.extractImages(allocator, &document);
    defer markdown.freeExtractedImages(allocator, images);
    for (images) |img| {
        std.debug.print("Image: {s} ({s})\n", .{ img.alt, img.url });
    }
}
```

## Output

```text
H1: Overview
H2: Architecture
Link: Zig -> https://ziglang.org
Image: Logo (logo.svg)
```

## Explanation

- `extractHeadings`, `extractLinks`, and `extractImages` traverse `&document` and return caller-owned slices.
- Each slice is released with its matching cleanup function (`freeExtractedHeadings`, `freeExtractedLinks`, `freeExtractedImages`) using the same `allocator`.
