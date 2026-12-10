# Security Policy

## Supported Versions

| Version | Supported |
|---|---|
| `0.0.1` | Yes |

## Reporting a Vulnerability

Please report security vulnerabilities responsibly rather than opening a public issue:

- **Email**: `contact@muhammadfiaz.com`
- **GitHub**: [Security Advisories](https://github.com/muhammad-fiaz/markdown.zig/security/advisories)

Include:

1. The affected version or commit hash.
2. A minimal Markdown input or Zig snippet demonstrating the issue.
3. Expected versus actual behavior.

## Untrusted Input Guidance

When parsing and rendering untrusted Markdown with `markdown.zig`:

- Keep `.security.raw_html = .escape` or `.reject` and `.security.unsafe_urls = .reject` enabled in `renderHtml`.
- Configure `.limits` (`max_input_size`, `max_nesting_depth`, `max_ast_nodes`, `max_delimiter_stack`, `max_parse_steps`) in `parse`.
- Only register trusted extensions in `ExtensionRegistry`.
