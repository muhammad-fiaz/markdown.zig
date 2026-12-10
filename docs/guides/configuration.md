---
title: Configuration
description: How inline .{} configuration, nested options, per-operation overrides, and validation work in markdown.zig v0.0.1.
keywords: markdown.zig config, zig inline options, configuration validation
---

# Configuration

`markdown.zig` uses inline `.{ ... }` configuration literals on every public operation. You do not need to construct or import separate global configuration objects: passing `.{}` applies sensible defaults everywhere, and overriding any nested field customizes only that behavior.

## Default Configuration

Every public function accepts `.{}` for default behavior:

```zig
const document = try markdown.parse(allocator, source, .{});
defer document.deinit(allocator);

const html = try markdown.renderHtml(allocator, &document, .{});
defer allocator.free(html);
```

By default, `markdown.parse` uses `.profile = .commonmark` with safe resource limits and UTF-8 validation enabled.

## Nested Parse Configuration

Configure parsing behavior through nested fields in `markdown.parse(allocator, source, .{ ... })`:

```zig
const document = try markdown.parse(allocator, source, .{
    .profile = .gfm,
    .core = .{
        .tab_width = 4,
        .validate_utf8 = true,
        .replace_null_bytes = true,
    },
    .gfm = .{
        .enabled = true,
        .tables = true,
        .task_lists = true,
        .strikethrough = true,
        .autolinks = true,
        .disallowed_raw_html = true,
        .alerts = true,
    },
    .extensions = .{
        .footnotes = true,
        .math = true,
        .frontmatter = true,
    },
    .ast = .{
        .track_source_positions = true,
        .retain_source = false,
        .extract_toc = true,
    },
    .limits = .{
        .max_input_size = 1024 * 1024,
        .max_nesting_depth = 128,
        .max_ast_nodes = 100_000,
    },
    .diagnostics = .{
        .enabled = true,
        .max_diagnostics = 64,
    },
});
defer document.deinit(allocator);
```

### Independent Feature Toggles

Optional features remain disabled unless explicitly enabled by your chosen `.profile` or explicit nested flags:

- `.gfm.enabled = true` enables GFM features according to `.gfm.tables`, `.gfm.task_lists`, `.gfm.strikethrough`, `.gfm.autolinks`, `.gfm.disallowed_raw_html`, and `.gfm.alerts`.
- Individual `.gfm.*` flags can be turned off (`false`) without disabling the rest of GFM.
- Optional extensions under `.extensions` (`footnotes`, `heading_attributes`, `custom_containers`, `admonitions`, `definition_lists`, `superscript`, `subscript`, `highlight`, `inserted_text`, `emoji_shortcodes`, `math`, `frontmatter`, `abbreviations`, `citations`, `smart_punctuation`, `wiki_links`, `inline_attributes`, `directives`, `raw_tex`, `diagrams`, `toc_marker`) are independently toggleable.

## Reusable `Parser` with Per-Operation Overrides

When parsing many documents with a shared baseline configuration, initialize a `Parser` and override specific fields per call:

```zig
var parser = try markdown.Parser.init(.{
    .profile = .gfm,
    .limits = .{
        .max_input_size = 512 * 1024,
        .max_nesting_depth = 64,
    },
});

// Uses baseline configuration
const doc1 = try parser.parse(allocator, md1, .{});
defer doc1.deinit(allocator);

// Overrides specific settings for this single parse
const doc2 = try parser.parse(allocator, md2, .{
    .profile = .commonmark,
    .max_nesting_depth = 32,
    .track_source_positions = true,
});
defer doc2.deinit(allocator);
```

Supported per-operation overrides on `Parser.parse` include `.profile`, `.max_input_size`, `.max_nesting_depth`, `.track_source_positions`, `.gfm_enabled`, `.gfm_tables`, `.gfm_task_lists`, `.gfm_strikethrough`, `.gfm_autolinks`, `.footnotes`, `.math`, and `.frontmatter`.

## HTML Rendering Configuration

Customize HTML output inline on `renderHtml`:

```zig
const html = try markdown.renderHtml(allocator, &document, .{
    .xhtml = false,
    .heading_ids = .github,
    .heading_id_prefix = "sec-",
    .heading_anchors = true,
    .code_blocks = .{
        .language_class_prefix = "language-",
        .include_language_class = true,
    },
    .task_lists = .{
        .enabled = true,
        .disabled_inputs = true,
    },
    .security = .{
        .raw_html = .escape,
        .unsafe_urls = .reject,
    },
});
defer allocator.free(html);
```

## Validating Configuration

Invalid configuration values (such as `max_nesting_depth = 0` or `tab_width = 0`) are rejected with `error.InvalidConfiguration` rather than silently ignored. You can also validate configurations explicitly before parsing or rendering using `markdown.validateParse`, `markdown.validateHtml`, `markdown.validateSecurity`, `markdown.validateLimits`, `markdown.validateJson`, `markdown.validateTerminal`, `markdown.validateXml`, `markdown.validateRst`, and `markdown.validateRegistry`:

```zig
var report = try markdown.validateParse(allocator, .{
    .limits = .{ .max_nesting_depth = 64 },
});
defer report.deinit();

if (!report.isValid()) {
    std.debug.print("Config error: {s}\n", .{report.firstMessage() orelse "invalid"});
}
```
