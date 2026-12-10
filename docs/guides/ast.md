---
title: AST & Traversal
description: Working with the owned Document AST, Node types, source positions, Visitor patterns, and extraction helpers in markdown.zig v0.0.1.
keywords: markdown ast zig, Document, Node, Visitor, extractHeadings, extractLinks, walk
---

# AST & Traversal

Parsing Markdown produces a `markdown.Document` whose `root` is a `*markdown.Node` with `kind == .document`.

## Why a Shared AST?

A shared, owned AST lets you parse once and:

- Render to multiple formats (HTML, plain text, JSON, Markdown) without re-parsing.
- Extract metadata such as headings for a table of contents, links for link checking, or images for asset bundling.
- Walk or mutate nodes before rendering.

## Core AST Types

- `Document`: Owns all `Node` allocations, strings, `link_references`, `footnotes`, `abbreviations`, `metadata`, `toc`, and `diagnostics`. Destroyed with `document.deinit(allocator)`.
- `Node`: Holds `.kind` (`NodeKind`), `.payload` (`NodePayload`), `.children` (`[]*Node`), `.attributes` (`[]Attribute`), and `.span` (`SourceSpan`).
- `SourceSpan` / `SourcePosition`: Byte offsets and 1-based line/column positions when `.ast.track_source_positions = true`.

## Traversal with `walk` and `Visitor`

Use `markdown.walk` for read-only traversal or `markdown.walkMut` for mutable traversal:

```zig
const Counter = struct {
    headings: usize = 0,
    links: usize = 0,

    pub fn enter(self: *@This(), node: *const markdown.Node) !markdown.WalkAction {
        switch (node.kind) {
            .heading => self.headings += 1,
            .link => self.links += 1,
            else => {},
        }
        return .continue_walk;
    }
};

var counter = Counter{};
try markdown.walk(allocator, document.root, &counter, .{});
```

`WalkAction` supports `.continue_walk`, `.skip_children`, and `.stop`.

## Built-in Extraction Helpers

`markdown.zig` provides ready-to-use helpers for common AST queries:

- `markdown.collectPlainText(allocator, node)` -> `[]u8` (caller frees with `allocator.free`)
- `markdown.extractHeadings(allocator, &document)` -> `[]ExtractedHeading` (free with `markdown.freeExtractedHeadings(allocator, headings)`)
- `markdown.extractLinks(allocator, &document)` -> `[]ExtractedLink` (free with `markdown.freeExtractedLinks(allocator, links)`)
- `markdown.extractImages(allocator, &document)` -> `[]ExtractedImage` (free with `markdown.freeExtractedImages(allocator, images)`)
- `markdown.countNodes(allocator, document.root)` -> `usize`
