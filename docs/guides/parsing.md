---
title: Parsing
description: How markdown.zig parses CommonMark, GFM, and extended Markdown blocks and inlines into an owned AST.
keywords: markdown parsing zig, commonmark parser, block parser, inline parser
---

# Parsing

`markdown.zig` implements a multi-stage parsing pipeline separated into block structure analysis, link reference resolution, inline delimiter processing, entity decoding, backslash escaping, and extension dispatch.

## Basic Parsing

```zig
const document = try markdown.parse(allocator, source, .{});
defer document.deinit(allocator);
```

`markdown.parse` accepts any `[]const u8` Markdown slice. It never reads files or streams on its own.

## Block-Level Constructs

Under `.commonmark` and `.gfm`, the parser handles:

- ATX headings (`#` through `######`) and Setext headings (`===`, `---`)
- Paragraphs and thematic breaks (`---`, `***`, `___`)
- Block quotes (`>`) including nested containers and lazy continuation
- Indented code blocks and fenced code blocks (backtick and tilde fences with info strings)
- Ordered and unordered lists, nested lists, and tight vs. loose list detection
- HTML blocks (CommonMark types 1 through 7)
- Link reference definitions (`[label]: url "title"`)

With `.gfm` enabled:

- Pipe tables (`table`, `table_row`, `table_cell` with `.none`, `.left`, `.center`, `.right` alignments)
- Task list items (`- [ ]`, `- [x]`)
- GitHub-style alerts (`> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, `> [!CAUTION]`)

## Inline Constructs

The inline parser processes:

- Backslash escapes and HTML character references / entities
- Code spans (matching backtick run lengths)
- Emphasis (`*`, `_`) and strong emphasis (`**`, `__`) using delimiter stack rules
- Inline links, images, and full/collapsed/shortcut reference links
- Autolinks (`<https://...>`, `<user@example.com>`) and GFM extended autolinks
- Raw inline HTML
- Soft breaks and hard breaks (`\` or two trailing spaces)
- GFM strikethrough (`~~text~~`)

## Reference Links and Metadata

Link reference definitions, footnote definitions, abbreviations, frontmatter metadata, and extracted table-of-contents entries are stored directly on `Document`:

- `document.link_references` (`findLinkReference(label)`)
- `document.footnotes`
- `document.abbreviations`
- `document.metadata` (`findMetadata(key)`)
- `document.toc`

## Invalid Input & Resource Limits

Malformed Markdown (unclosed fences, unclosed brackets, unmatched emphasis delimiters) is recovered cleanly according to CommonMark rules rather than rejected as syntax errors.

To protect against untrusted or adversarial inputs, configure `.limits`:

```zig
const doc = try markdown.parse(allocator, untrusted_input, .{
    .limits = .{
        .max_input_size = 256 * 1024,
        .max_nesting_depth = 64,
        .max_ast_nodes = 50_000,
        .max_delimiter_stack = 2048,
        .max_parse_steps = 500_000,
    },
});
defer doc.deinit(allocator);
```

When a limit is exceeded, `parse` returns an explicit `ParseError` (`error.InputTooLarge`, `error.MaxNestingDepthExceeded`, `error.MaxNodesExceeded`, etc.) and releases any partial allocations before returning.
