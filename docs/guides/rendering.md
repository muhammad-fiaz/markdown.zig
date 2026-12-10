---
title: Rendering
description: Render parsed Markdown ASTs to HTML, XHTML, plain text, XML, JSON, ANSI terminal output, BBCode, LaTeX, Typst, reStructuredText, or custom formats.
keywords: markdown rendering zig, renderHtml, renderText, writer rendering, output formats
---

# Rendering

The renderer subsystem in `markdown.zig` is decoupled from parsing and consumes any parsed `*const markdown.Document`.

## Supported Output Formats

`markdown.zig` (`v0.0.1`) provides dedicated functions and writer variants for each `OutputFormat`:

| Format | Allocated API | Writer API |
|---|---|---|
| HTML | `renderHtml` | `writeHtml` |
| XHTML | `renderXhtml` | `writeXhtml` |
| Plain Text | `renderText` | `writeText` |
| Markdown / GFM | `renderMarkdown` | `writeMarkdown` |
| XML / CommonMark XML | `renderXml` | `writeXml` |
| JSON AST | `renderJson` | `writeJson` |
| ANSI Terminal | `renderTerminal` | `writeTerminal` |
| BBCode | `renderBbcode` | `writeBbcode` |
| LaTeX | `renderLatex` | `writeLatex` |
| Typst | `renderTypst` | `writeTypst` |
| reStructuredText | `renderRst` | `writeRst` |

You can also dispatch dynamically via `renderFormat(allocator, &document, .{ .format = .html })`.

## HTML & XHTML Rendering

```zig
const html = try markdown.renderHtml(allocator, &document, .{
    .heading_ids = .github,
    .code_blocks = .{
        .include_language_class = true,
        .language_class_prefix = "language-",
    },
    .security = .{
        .raw_html = .escape,
        .unsafe_urls = .reject,
    },
});
defer allocator.free(html);
```

For XHTML self-closing void tags (`<br />`, `<hr />`, `<img ... />`), use `renderXhtml` or pass `.xhtml = true` to `renderHtml`.

### Customizing HTML Output

Applications control HTML output via inline options:

- `.heading_ids`: `.none`, `.github`, `.pandoc`, `.kramdown`, or `.custom` (with `.heading_id_fn`).
- `.heading_id_prefix`, `.heading_anchors`, `.heading_anchor_class`.
- `.hard_break_html`, `.soft_break_html`.
- `.code_blocks`, `.tables`, `.task_lists`, `.links`, `.images`, `.math`, `.github`.
- `.unknown_extension_policy`: how unknown extension nodes are handled.
- `.custom_node_renderer` and `.custom_node_ctx`: render custom extension nodes inline into HTML.

## Plain-Text Extraction

`renderText` extracts text directly from the AST without generating HTML first:

```zig
const text = try markdown.renderText(allocator, &document, .{});
defer allocator.free(text);
```

## Writing Directly to Caller Writers

Every built-in format provides a `write*` function that writes directly to a caller-provided writer (such as `std.Io.Writer.Allocating` or any compatible writer) without allocating a full output buffer inside the library:

```zig
var out: std.Io.Writer.Allocating = .init(allocator);
defer out.deinit();

try markdown.writeHtml(allocator, &out.writer, &document, .{});
const slice = out.written();
```

## Custom Renderers

Implement `markdown.CustomRenderer` with `.ptr` and `.render_fn`, and invoke `markdown.renderCustom(allocator, &document, .{ ... })` or `markdown.writeCustom`. See the [Custom Renderer example](/examples/custom-renderer).
