---
title: Migration
description: Guidance for adopting markdown.zig v0.0.1 from simple string-to-HTML converters or other Markdown libraries.
keywords: migrate markdown.zig, markdown converter zig, ast migration
---

# Migration

If you are migrating from a simple regex-based or one-shot Markdown-to-HTML library to `markdown.zig` (`v0.0.1`):

## From One-Shot `toHtml(str)` Helpers

Replace direct string conversion with `markdown.markdownToHtml` if you only need HTML, or `markdown.parse` + `markdown.renderHtml` if you also inspect headings/links or render multiple formats:

```zig
const html = try markdown.markdownToHtml(allocator, source, .{ .profile = .gfm }, .{});
defer allocator.free(html);
```

## Key Differences to Expect

- **Explicit Allocator**: Every allocating call requires `allocator` and a matching `deinit(allocator)` or `allocator.free(...)`.
- **Safe HTML by Default**: Unlike converters that pass raw `<script>` tags through unescaped, `markdown.zig` escapes or filters unsafe raw HTML and `javascript:` URLs unless explicitly configured otherwise.
- **Inline `.{}` Configuration**: All options are passed inline at call sites rather than through global mutable settings.
