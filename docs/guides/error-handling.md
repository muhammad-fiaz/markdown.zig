---
title: Error Handling & Diagnostics
description: Understanding ParseError, RenderError, ValidationError, ExtensionError, and DiagnosticList in markdown.zig v0.0.1.
keywords: error handling zig, ParseError, RenderError, DiagnosticList, ValidationReport
---

# Error Handling & Diagnostics

`markdown.zig` uses explicit Zig error unions across parsing, validation, extension registration, and rendering.

## Error Sets

- `ParseError`: Covers allocation failures (`OutOfMemory`), invalid configuration (`InvalidConfiguration`), invalid UTF-8 (`InvalidUtf8`), and resource limits (`InputTooLarge`, `MaxNestingDepthExceeded`, `MaxNodesExceeded`, `MaxParseStepsExceeded`, etc.).
- `RenderError`: Covers allocation failures, writer errors, invalid rendering configuration, and output size limit violations.
- `ValidationError`: Returned when configuration validation fails or reports invalid option combinations.
- `ExtensionError`: Covers duplicate registration, invalid extension names, and extension callback failures.

## Diagnostics

Enable parser diagnostics when you want structured warnings or non-fatal notices (such as duplicate link reference definitions or lossy conversions) alongside the parsed `Document`:

```zig
const document = try markdown.parse(allocator, source, .{
    .diagnostics = .{
        .enabled = true,
        .max_diagnostics = 32,
        .warn_on_duplicate_references = true,
    },
});
defer document.deinit(allocator);

for (document.diagnostics.items()) |diag| {
    std.debug.print("[{s}] line {d}: {s}\n", .{
        @tagName(diag.severity),
        diag.span.start.line,
        diag.message,
    });
}
```

## Validating Configurations Before Running

Use `markdown.validateParse`, `markdown.validateHtml`, or `markdown.validateSecurity` to inspect invalid fields via `ValidationReport`:

```zig
var report = try markdown.validateSecurity(allocator, .{
    .raw_html = .escape,
    .unsafe_urls = .strip,
});
defer report.deinit();

if (!report.isValid()) {
    std.debug.print("Invalid security config: {s}\n", .{
        report.firstMessage() orelse "unknown error",
    });
}
```
