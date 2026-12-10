---
title: Security
description: Safe defaults for untrusted Markdown, raw HTML policies, URL scheme filtering, and resource limits in markdown.zig v0.0.1.
keywords: markdown security zig, xss prevention, raw html policy, unsafe urls, resource limits
---

# Security

When rendering untrusted user-supplied Markdown (comments, issues, forum posts, or external documents), you must protect against both **cross-site scripting (XSS)** and **denial-of-service (DoS)** via pathological input.

## Safe Defaults in `markdown.zig`

In `renderHtml(allocator, &document, .{})`:

- **Text & Attribute Escaping**: Text nodes and HTML attributes are always escaped (`<`, `>`, `&`, `"`).
- **Raw HTML Policy**: `.security.raw_html` defaults to escaping raw HTML rather than passing arbitrary `<script>` or `<iframe>` tags through verbatim.
- **URL Filtering**: `.security.unsafe_urls` filters dangerous URL schemes such as `javascript:`, `vbscript:`, and unsafe `data:` URLs (accounting for whitespace, control characters, casing, and entity normalization).

## Explicit Untrusted-Input Configuration

For untrusted user content, configure both parse limits and HTML security policies explicitly:

```zig
const doc = try markdown.parse(allocator, untrusted_md, .{
    .profile = .gfm,
    .limits = .{
        .max_input_size = 256 * 1024,
        .max_nesting_depth = 64,
        .max_ast_nodes = 25_000,
        .max_table_columns = 64,
        .max_table_rows = 1000,
        .max_delimiter_stack = 1024,
        .max_parse_steps = 250_000,
    },
});
defer doc.deinit(allocator);

const safe_html = try markdown.renderHtml(allocator, &doc, .{
    .security = .{
        .raw_html = .reject,
        .unsafe_urls = .reject,
        .gfm_disallowed_raw_html = true,
        .allow_relative_urls = true,
        .allow_protocol_relative_urls = false,
        .allow_data_image_urls = false,
    },
});
defer allocator.free(safe_html);
```

## Security Guarantees and Application Responsibilities

- `markdown.zig` guarantees escaping of Markdown text/attributes, enforcement of `.security.raw_html` (`.allow`, `.escape`, `.disallow`), URL scheme filtering, and parser/renderer resource limits.
- If your application enables `.raw_html = .allow` (for example, to support trusted inline HTML badges or custom elements), **your application** is responsible for running an HTML sanitizer on the output if the Markdown source is untrusted.
- Third-party extensions registered via `ExtensionRegistry` run in your process with your allocator; only register trusted extensions.
