---
title: Memory & Ownership API
description: Allocator ownership contracts and cleanup functions across markdown.zig v0.0.1.
keywords: memory ownership zig, document.deinit, freeExtractedHeadings, allocator contract
---

# Memory & Ownership API

`markdown.zig` never allocates without a caller-provided `std.mem.Allocator`.

## Cleanup Functions

- `document.deinit(allocator)`: Frees all AST nodes, strings, metadata, footnotes, link references, TOC entries, and diagnostics owned by `Document`.
- `allocator.free(slice)`: Frees strings returned by `renderHtml`, `renderXhtml`, `renderText`, `renderMarkdown`, `renderXml`, `renderJson`, `renderTerminal`, `renderBbcode`, `renderLatex`, `renderTypst`, `renderRst`, `renderFormat`, `renderCustom`, `markdownToHtml`, `collectPlainText`, `ValidationReport.render`, and `ValidationReport.toJson`.
- `freeExtractedHeadings(allocator, headings)`: Frees slices returned by `extractHeadings`.
- `freeExtractedLinks(allocator, links)`: Frees slices returned by `extractLinks`.
- `freeExtractedImages(allocator, images)`: Frees slices returned by `extractImages`.
- `registry.deinit()`: Frees `ExtensionRegistry` storage.
- `report.deinit()`: Frees `ValidationReport` storage.
- `diagnostics.deinit()`: Frees `DiagnosticList` storage.
