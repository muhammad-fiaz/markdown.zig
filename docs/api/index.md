---
title: API Reference Overview
description: Public API reference for markdown.zig v0.0.1 exposed through src/markdown.zig.
keywords: markdown.zig api, zig api reference, src/markdown.zig
---

# API Reference

All public symbols of `markdown.zig` (`v0.0.1`) are exported from `src/markdown.zig` and imported as:

```zig
const markdown = @import("markdown");
```

You never need to import internal submodules directly.

## API Sections

- [Parser](/api/parser): `parse`, `Parser`, `markdownToHtml`, `writeMarkdownToHtml`.
- [AST & Traversal](/api/ast): `Document`, `Node`, `NodeKind`, `NodePayload`, `SourcePosition`, `SourceSpan`, `walk`, `walkMut`, `Visitor`, `MutVisitor`, and extraction helpers.
- [Renderers](/api/renderer): `renderHtml`, `writeHtml`, `renderXhtml`, `writeXhtml`, `renderText`, `writeText`, `renderXml`, `writeXml`, `renderJson`, `writeJson`, `renderTerminal`, `writeTerminal`, `renderBbcode`, `writeBbcode`, `renderLatex`, `writeLatex`, `renderTypst`, `writeTypst`, `renderRst`, `writeRst`, `renderFormat`, `renderCustom`, `writeCustom`, `OutputFormat`, `CustomRenderer`.
- [Formatter](/api/formatter): `renderMarkdown`, `writeMarkdown`, and `.markdown` / `.gfm` format targets.
- [Configuration & Validation](/api/config): Inline `.{}` configuration options and `validateParse`, `validateHtml`, `validateXhtml`, `validateText`, `validateMarkdown`, `validateSecurity`, `validateLimits`, `validateJson`, `validateTerminal`, `validateXml`, `validateRst`, `validateBbcode`, `validateLatex`, `validateTypst`, `validateRegistry`, `validateCustomConfig`, `ValidationReport`.
- [Extensions](/api/extensions): `Extension`, `ExtensionRegistry`, `BlockParser`, `InlineParser`, `CustomDelimiterRule`, `ConflictPolicy`, `configuredExtension`, `delimiterExtension`.
- [Diagnostics & Errors](/api/diagnostics): `ParseError`, `RenderError`, `ExtensionError`, `ValidationError`, `Diagnostic`, `DiagnosticCode`, `DiagnosticSeverity`, `DiagnosticList`.
- [Memory & Ownership](/api/memory): Explicit allocator ownership and `deinit` / `free*` contracts.

You can also generate native Zig HTML API docs locally with:

```sh
zig build docs
```
