---
title: Memory Management & I/O
description: Explicit allocator ownership, Document deinitialization, output buffer ownership, and zero hidden I/O in markdown.zig v0.0.1.
keywords: zig explicit allocator, memory management markdown.zig, caller owned io, document.deinit
---

# Memory Management & I/O

Two non-negotiable engineering principles govern `markdown.zig`:

1. **Explicit Allocator Management**: The library never owns, creates, or hides a global allocator.
2. **Explicit I/O**: The library never reads files, writes files, reads environment variables, accesses the network, or prints to stdout/stderr.

## Ownership Rules

| Resource | Owner | Release Method |
|---|---|---|
| Input `source: []const u8` | Caller | Caller retains ownership; safe to free after `parse` unless custom extensions store slices without duping. |
| Parsed `Document` | Caller | `document.deinit(allocator)` with the same allocator passed to `parse`. |
| Rendered string (`renderHtml`, `renderText`, `renderMarkdown`, etc.) | Caller | `allocator.free(slice)` |
| Extracted slices (`extractHeadings`, `extractLinks`, `extractImages`) | Caller | `freeExtractedHeadings`, `freeExtractedLinks`, `freeExtractedImages` |
| `ExtensionRegistry` | Caller | `registry.deinit()` |
| `ValidationReport` | Caller | `report.deinit()` |
| `DiagnosticList` | Caller | `list.deinit()` |

## Arena Allocators for Request-Scoped Work

In HTTP servers or batch generators, you can pass an arena allocator for fast bulk cleanup:

```zig
var arena = std.heap.ArenaAllocator.init(backing_allocator);
defer arena.deinit();
const alloc = arena.allocator();

const doc = try markdown.parse(alloc, source, .{});
const html = try markdown.renderHtml(alloc, &doc, .{});
```

Even with an arena, `markdown.zig` never forces an arena internally; the caller chooses `DebugAllocator`, `FixedBufferAllocator`, `ArenaAllocator`, or a custom `std.mem.Allocator`.

## Allocation Failure Safety

All internal parser and renderer paths clean up partial allocations on `error.OutOfMemory` or limit errors before returning. This behavior is verified with `std.testing.allocator` and `std.testing.checkAllAllocationFailures` in the library test suite.

## Caller-Controlled I/O

To parse a file on disk, your application reads the file using `std.fs` / `std.Io` and passes the byte slice to `markdown.parse`. To write output to a file or network socket, pass your writer to `writeHtml`, `writeText`, `writeMarkdown`, or any other `write*` function.
