---
title: Security Policy
description: Security policy, vulnerability reporting, and safe Markdown rendering boundaries for markdown.zig v0.0.1.
keywords: security policy, markdown.zig security, xss prevention, vulnerability reporting
---

# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in `markdown.zig` (such as HTML escaping bypasses, URL scheme filter bypasses, parser panics, unbounded memory growth, or denial-of-service vectors), please report it responsibly rather than opening a public issue immediately.

- **Email**: `contact@muhammadfiaz.com`
- **GitHub**: Use GitHub Security Advisories on [`muhammad-fiaz/markdown.zig`](https://github.com/muhammad-fiaz/markdown.zig/security/advisories) when available.

Please include:

1. The affected version (`0.0.1` or commit hash).
2. A minimal Markdown input or Zig reproduction snippet.
3. The expected behavior versus the actual behavior.

## Security Boundaries in v0.0.1

When processing untrusted Markdown input, `markdown.zig` provides:

- **Configurable raw HTML policies**: `.security = .{ .raw_html = .escape }` (default-safe escaping), `.disallow`, or `.allow`, plus GFM disallowed raw HTML tag filtering.
- **URL validation**: `.security = .{ .unsafe_urls = .strip }` (or `.allow`) with configurable `.allowed_url_schemes` and normalization checks for `javascript:`, `vbscript:`, and unsafe `data:` URIs.
- **Resource limits**: Configurable `.limits` for `max_input_size`, `max_ast_nodes`, `max_nesting_depth`, `max_extension_depth`, `max_table_columns`, `max_table_rows`, `max_delimiter_stack`, `max_reference_definitions`, `max_output_size`, and `max_parse_steps`.

For detailed usage guidance, see the [Security Guide](/guides/security).
