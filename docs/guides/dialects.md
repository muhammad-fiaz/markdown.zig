---
title: Markdown Dialects
description: Supported Markdown profiles in markdown.zig v0.0.1 including CommonMark, GFM, Original, MultiMarkdown, Pandoc, GitLab, and Obsidian.
keywords: markdown dialects, commonmark, gfm, multimarkdown, pandoc, obsidian, gitlab
---

# Markdown Dialects

Markdown is not a single uniform specification. Different ecosystems add or alter syntax rules for tables, footnotes, task lists, math, wikilinks, and raw HTML. `markdown.zig` (`v0.0.1`) models these differences explicitly through `.profile` presets and granular `.gfm` / `.extensions` flags.

## Supported Profiles in v0.0.1

Select a profile in `markdown.parse(allocator, source, .{ .profile = ... })`:

| Profile | Description |
|---|---|
| `.commonmark` | Default profile targeting CommonMark 0.31.2 core block and inline rules. |
| `.gfm` | GitHub Flavored Markdown (tables, task lists, strikethrough, extended autolinks, disallowed raw HTML, alerts). |
| `.original` | Classic John Gruber Markdown-style baseline without modern GFM extensions. |
| `.multimarkdown` | Enables footnotes, tables, metadata/frontmatter, abbreviations, and citations. |
| `.pandoc` | Enables Pandoc-style extensions such as footnotes, math, superscript, subscript, definition lists, heading attributes, and citations. |
| `.php_markdown_extra` | Enables footnotes, tables, definition lists, abbreviations, and heading attributes. |
| `.kramdown` | Enables footnotes, tables, definition lists, and inline/heading attributes. |
| `.python_markdown` | Enables footnotes, tables, definition lists, admonitions, and abbreviations. |
| `.gitlab` | Enables GFM features plus math, diagrams, and TOC markers. |
| `.obsidian` | Enables GFM features plus wiki links (`[[page]]`), highlight (`==text==`), math, frontmatter, and callouts. |
| `.custom` | Starts with core rules and applies only the `.gfm` and `.extensions` flags you explicitly enable. |

## Selecting and Customizing a Profile

```zig
// Standard CommonMark (default)
const cm_doc = try markdown.parse(allocator, source, .{});
defer cm_doc.deinit(allocator);

// GitHub Flavored Markdown with alerts disabled
const gfm_doc = try markdown.parse(allocator, source, .{
    .profile = .gfm,
    .gfm = .{
        .alerts = false,
    },
});
defer gfm_doc.deinit(allocator);
```

## Compatibility Note

`.commonmark` and `.gfm` are the primary compliance targets in `v0.0.1`. Additional profiles (`.multimarkdown`, `.pandoc`, `.gitlab`, `.obsidian`, etc.) configure the corresponding built-in parser extensions in `markdown.zig` and do not claim 100% parity with external tools such as Pandoc's full filter ecosystem or Obsidian's vault graph.
