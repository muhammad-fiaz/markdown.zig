---
title: Diagnostics & Errors API
description: API reference for ParseError, RenderError, ExtensionError, ValidationError, Diagnostic, and DiagnosticList.
keywords: ParseError, RenderError, ExtensionError, ValidationError, DiagnosticList
---

# Diagnostics & Errors API

## Error Sets

- `ParseError`: Returned by `parse`, `Parser.init`, `Parser.parse`, and `markdownToHtml`.
- `RenderError`: Returned by `render*`, `write*`, and `renderCustom` / `writeCustom`.
- `ExtensionError`: Returned by `ExtensionRegistry` operations and `configuredExtension`.
- `ValidationError`: Returned by `validate*` functions.

## `DiagnosticList` and `Diagnostic`

`DiagnosticList` collects non-fatal warnings and notices during parsing or rendering.

- `DiagnosticList.init(allocator, .{ .max_diagnostics = ... })` -> `DiagnosticList`
- `list.append(diag)` -> `!void`
- `list.items()` -> `[]const Diagnostic`
- `list.deinit()` -> `void`

Each `Diagnostic` provides:

- `code`: `DiagnosticCode`
- `severity`: `DiagnosticSeverity`
- `message`: `[]const u8`
- `span`: `SourceSpan`
