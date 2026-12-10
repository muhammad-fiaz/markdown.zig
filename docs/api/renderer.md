---
title: Renderer API
description: API reference for HTML, XHTML, Plain Text, XML, JSON, Terminal, BBCode, LaTeX, Typst, reStructuredText, and custom renderers.
keywords: renderHtml, writeHtml, renderText, renderFormat, renderCustom, OutputFormat, CustomRenderer
---

# Renderer API

All `render*` functions return a caller-owned `[]u8` (free with `allocator.free(out)`). All `write*` functions write directly to a caller-provided `writer`.

## `OutputFormat`

```zig
pub const OutputFormat = enum {
    html,
    xhtml,
    text,
    markdown,
    gfm,
    xml,
    commonmark_xml,
    json,
    terminal,
    bbcode,
    latex,
    typst,
    rst,
};
```

## Format Functions

- **HTML**: `renderHtml(allocator, doc, options)` / `writeHtml(allocator, writer, doc, options)`
- **XHTML**: `renderXhtml(allocator, doc, options)` / `writeXhtml(allocator, writer, doc, options)`
- **Plain Text**: `renderText(allocator, doc, options)` / `writeText(allocator, writer, doc, options)`
- **Markdown / GFM**: `renderMarkdown(allocator, doc, options)` / `writeMarkdown(allocator, writer, doc, options)`
- **XML**: `renderXml(allocator, doc, options)` / `writeXml(allocator, writer, doc, options)`
- **JSON**: `renderJson(allocator, doc, options)` / `writeJson(allocator, writer, doc, options)`
- **Terminal (ANSI)**: `renderTerminal(allocator, doc, options)` / `writeTerminal(allocator, writer, doc, options)`
- **BBCode**: `renderBbcode(allocator, doc, options)` / `writeBbcode(allocator, writer, doc, options)`
- **LaTeX**: `renderLatex(allocator, doc, options)` / `writeLatex(allocator, writer, doc, options)`
- **Typst**: `renderTypst(allocator, doc, options)` / `writeTypst(allocator, writer, doc, options)`
- **reStructuredText**: `renderRst(allocator, doc, options)` / `writeRst(allocator, writer, doc, options)`
- **Dynamic Dispatch**: `renderFormat(allocator, doc, options)` (pass `.format = .html`, etc.)

## Custom Renderer

- `CustomRenderer`: Struct specifying `.ptr` and `.render_fn`.
- `renderCustom(allocator, doc, renderer)` -> `RenderError![]u8`
- `writeCustom(allocator, writer, doc, renderer)` -> `RenderError!void`
