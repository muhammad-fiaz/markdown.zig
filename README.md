<div align="center">

<h1>markdown.zig</h1>

<a href="https://muhammad-fiaz.github.io/markdown.zig/"><img src="https://img.shields.io/badge/docs-muhammad--fiaz.github.io-blue" alt="Documentation"></a>
<a href="https://ziglang.org/"><img src="https://img.shields.io/badge/Zig-0.17.1-orange.svg?logo=zig" alt="Zig Version"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig"><img src="https://img.shields.io/github/stars/muhammad-fiaz/markdown.zig" alt="GitHub stars"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig/issues"><img src="https://img.shields.io/github/issues/muhammad-fiaz/markdown.zig" alt="GitHub issues"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig/pulls"><img src="https://img.shields.io/github/issues-pr/muhammad-fiaz/markdown.zig" alt="GitHub pull requests"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig"><img src="https://img.shields.io/github/last-commit/muhammad-fiaz/markdown.zig" alt="GitHub last commit"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig/blob/main/LICENSE"><img src="https://img.shields.io/github/license/muhammad-fiaz/markdown.zig" alt="License"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig/actions/workflows/ci.yml"><img src="https://github.com/muhammad-fiaz/markdown.zig/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
<img src="https://img.shields.io/badge/platforms-linux%20%7C%20windows%20%7C%20macos-blue" alt="Supported Platforms">
<a href="https://github.com/muhammad-fiaz/markdown.zig/actions/workflows/github-code-scanning/codeql"><img src="https://github.com/muhammad-fiaz/markdown.zig/actions/workflows/github-code-scanning/codeql/badge.svg" alt="CodeQL"></a>
<a href="https://github.com/muhammad-fiaz/markdown.zig/releases/latest"><img src="https://img.shields.io/github/v/release/muhammad-fiaz/markdown.zig?label=Latest%20Release&style=flat-square" alt="Latest Release"></a>
<a href="https://pay.muhammadfiaz.com"><img src="https://img.shields.io/badge/Sponsor-pay.muhammadfiaz.com-ff69b4?style=flat&logo=heart" alt="Sponsor"></a>
<a href="https://github.com/sponsors/muhammad-fiaz"><img src="https://img.shields.io/badge/Sponsor-GitHub-pink?style=social&logo=github" alt="GitHub Sponsors"></a>
<a href="https://hits.sh/muhammad-fiaz/markdown.zig/"><img src="https://hits.sh/muhammad-fiaz/markdown.zig.svg?label=Visitors&extraCount=0&color=green" alt="Repo Visitors"></a>

<p><em>A Modular, Production-Ready Markdown Parsing, AST, Formatting, Extension, and Rendering Library for Zig.</em></p>

<b><a href="https://muhammad-fiaz.github.io/markdown.zig/">Documentation</a> |
<a href="https://muhammad-fiaz.github.io/markdown.zig/api/">API Reference</a> |
<a href="https://muhammad-fiaz.github.io/markdown.zig/guides/getting-started">Quick Start</a> |
<a href="CONTRIBUTING.md">Contributing</a></b>

</div>

`markdown.zig` is a modern, modular Markdown engine written in native Zig (`0.17.1+`), providing everything needed to parse CommonMark and GitHub Flavored Markdown into an owned AST, extract metadata and headings, format Markdown across dialects, build custom syntax extensions, and render safely to HTML and 12+ output formats.

> [!TIP]
> If you build with markdown.zig, make sure to give it a ⭐ star.

---

<details>
<summary><strong>Table of Contents</strong> (click to expand)</summary>

- [Why Use markdown.zig?](#why-use-markdownzig)
- [Similar Zig Projects](#similar-zig-projects)
- [Features](#features)
- [Prerequisites and Supported Platforms](#prerequisites-and-supported-platforms)
- [Installation](#installation)
- [Quick Start](#quick-start)
- [Contributing](#contributing)
- [License](#license)

</details>

---

## Why Use markdown.zig?

**One native Zig library for parsing, inspecting, formatting, extending, and rendering Markdown.**

- **Full CommonMark & GFM:** Supports CommonMark 0.31.2 and GitHub Flavored Markdown 0.29-gfm (tables, task lists, strikethrough, extended autolinks, disallowed raw HTML, and GitHub alerts such as `> [!NOTE]`).
- **Math, Metadata & Dialects:** Built-in inline/display math (`$...$`, `$$...$$`, GitLab `` $`...`$ ``, MultiMarkdown `\(...\)` / `\[...\]`), YAML (`---`) / TOML (`+++`) / MultiMarkdown frontmatter metadata (`doc.findMetadata`), and 11 dialect profiles.
- **Owned Reusable AST:** Produces a `Document` with `Node` trees, link references, footnotes, abbreviations, frontmatter metadata, table-of-contents entries, source positions, `walk` / `Visitor` traversal, and heading/link/image/diagram extractors.
- **Markdown to HTML & 12+ Formats:** Render to HTML5, XHTML, plain text, normalized Markdown/GFM, XML, CommonMark XML, JSON, ANSI terminal output, BBCode, LaTeX, Typst, reStructuredText, or custom renderers.
- **Full HTML Customization & Client Styling:** Customize heading IDs/anchors, code classes, table/task-list/link/image attributes, `extra_class_hook`, `custom_node_renderer`, and framework-agnostic Mermaid diagram containers styled via CSS custom properties.
- **First-Class Custom Extensions:** Register custom block parsers, inline parsers, delimiter rules, and AST payloads via `ExtensionRegistry` without modifying library internals.
- **Explicit Allocator & I/O Control:** Every allocating API takes a caller-supplied `std.mem.Allocator` and streams to caller-provided `std.Io.Writer`s with zero hidden globals, filesystem access, or stdout/stderr writes.
- **Security & Resource Limits:** Safe-by-default HTML/attribute escaping, raw HTML policies (`.escape`, `.strip`, `.allow`), URL scheme filtering (`javascript:`, `vbscript:`, unsafe `data:`), UTF-8 validation, and resource limits.

> [!NOTE]
> `markdown.zig` `0.0.1` is actively evolving, and breaking API or behavioral changes may occur between releases. Review the [Documentation](https://muhammad-fiaz.github.io/markdown.zig/) and [Security Policy](SECURITY.md) before deploying with untrusted input.
>
> **Contributions are welcome!** See [CONTRIBUTING.md](CONTRIBUTING.md) and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

---

<details>
<summary><strong>Similar Zig Projects</strong> (click to expand)</summary>

- For **HTTP client, server, and web applications**, check out [httpx.zig](https://github.com/muhammad-fiaz/httpx.zig).
- For **environment variables and `.env` parsing**, check out [env.zig](https://github.com/muhammad-fiaz/env.zig).
- For **TUI (Terminal User Interface)** support, check out [tui.zig](https://github.com/muhammad-fiaz/tui.zig).
- For **ZON file format** support, check out [zon.zig](https://github.com/muhammad-fiaz/zon.zig).
- For **spinners, loading indicators, and progress bars**, check out [loaders.zig](https://github.com/muhammad-fiaz/loaders.zig).
- For **terminal colors and text styling**, check out [tint.zig](https://github.com/muhammad-fiaz/tint.zig).
- For **Model Context Protocol (MCP)** support, check out [mcp.zig](https://github.com/muhammad-fiaz/mcp.zig).
- For **API framework** support, check out [api.zig](https://github.com/muhammad-fiaz/api.zig).
- For **web framework** support, check out [zix](https://github.com/muhammad-fiaz/zix).
- For **archive handling and compression**, check out [archive.zig](https://github.com/muhammad-fiaz/archive.zig).
- For **compression file formats**, check out [zigx](https://github.com/muhammad-fiaz/zigx).
- For **CUDA** support, check out [cuda.zig](https://github.com/muhammad-fiaz/cuda.zig).
- For **simplified `build.zig` configuration**, check out [buildx.zig](https://github.com/muhammad-fiaz/buildx.zig).
- For **SQLite with a Zig-native implementation**, check out [sqlite.zig](https://github.com/muhammad-fiaz/sqlite.zig).
- For **file downloading**, check out [downloader.zig](https://github.com/muhammad-fiaz/downloader.zig).
- For **update checking and automatic updates**, check out [updater.zig](https://github.com/muhammad-fiaz/updater.zig).
- For **numerical computing**, check out [num.zig](https://github.com/muhammad-fiaz/num.zig).
- For **logging**, check out [logly.zig](https://github.com/muhammad-fiaz/logly.zig).
- For **data validation and serialization**, check out [zigantic](https://github.com/muhammad-fiaz/zigantic).
- For **UUID** support, check out [uuid.zig](https://github.com/muhammad-fiaz/uuid.zig).
- For **key-value database** support, check out [zkv.zig](https://github.com/muhammad-fiaz/zkv.zig).
- For **terminal colors and text styling**, check out [hint.zig](https://github.com/muhammad-fiaz/hint.zig).
- For **Brotli compression**, check out [brotli.zig](https://github.com/muhammad-fiaz/brotli.zig).
- For **Zstandard (Zstd) compression**, check out [zstd.zig](https://github.com/muhammad-fiaz/zstd.zig).
- For **Tree-sitter** integration, check out [tree-sitter.zig](https://github.com/muhammad-fiaz/tree-sitter.zig).
- For **regular expressions**, check out [regex.zig](https://github.com/muhammad-fiaz/regex.zig).

</details>

---

<details>
<summary><strong>Features</strong> (click to expand)</summary>

| Feature | Description |
|---|---|
| **CommonMark 0.31.2** | ATX and Setext headings, thematic breaks, block quotes, indented and fenced code blocks, ordered/unordered/nested/tight/loose lists, HTML blocks, link reference definitions, backslash escapes, HTML entities, code spans, emphasis/strong delimiter stack, links, images, autolinks, soft/hard breaks. |
| **GFM 0.29-gfm & Alerts** | Pipe tables with column alignment, task list checkboxes, strikethrough (`~~text~~`), extended URL/email autolinks, disallowed raw HTML tag filtering, and GitHub alerts (`> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, `> [!CAUTION]`). |
| **Dialect Profiles** | `.commonmark`, `.gfm`, `.original`, `.multimarkdown`, `.pandoc`, `.php_markdown_extra`, `.kramdown`, `.python_markdown`, `.gitlab`, `.obsidian`, and `.custom`. |
| **Math & Frontmatter** | Inline `$...$` / `$$...$$` / `` $`...`$ `` / `\(...\)`, display `$$ ... $$` / `\[...\]` math blocks, and YAML (`---`), TOML (`+++`), and MultiMarkdown (`Key: Value`) metadata extraction (`doc.metadata`, `doc.findMetadata`). |
| **Mermaid & Diagrams** | First-class Mermaid, Graphviz, PlantUML, Vega, and Vega-Lite fenced blocks with metadata attributes (`#id`, `.class`, `title`, `description`, `theme`), accessible HTML `<figure>` output with `<pre><code>` fallback, `extractDiagrams`, and framework-agnostic Mermaid v11 browser integration ([Mermaid Guide](https://muhammad-fiaz.github.io/markdown.zig/guides/mermaid)). |
| **Optional Built-in Extensions** | Footnotes, heading/inline attributes, custom containers, admonitions, definition lists, superscript, subscript, highlight, inserted text, emoji shortcodes, abbreviations, citations, smart punctuation, wiki links, directives, raw TeX, diagrams, and TOC markers. |
| **Owned AST & Traversal** | `Document`, `Node`, `SourceSpan`, `walk`, `walkMut`, `Visitor`, `MutVisitor`, `collectPlainText`, `extractHeadings`, `extractLinks`, `extractImages`, and `countNodes`. |
| **Renderers, Formatter & Writers** | `renderHtml`/`writeHtml`, `renderXhtml`/`writeXhtml`, `renderText`/`writeText`, `renderMarkdown`/`writeMarkdown`, `renderXml`/`writeXml`, `renderJson`/`writeJson`, `renderTerminal`/`writeTerminal`, `renderBbcode`/`writeBbcode`, `renderLatex`/`writeLatex`, `renderTypst`/`writeTypst`, `renderRst`/`writeRst`, `renderFormat`, `renderCustom`/`writeCustom`. |
| **Custom Extension Framework** | `ExtensionRegistry`, `BlockParser`, `InlineParser`, `CustomDelimiterRule`, `delimiterExtension`, `configuredExtension`, `ConflictPolicy`, and `ExtensionNodeData`. |
| **Security & Resource Limits** | Configurable `.security` (`raw_html`, `unsafe_urls`, `allowed_url_schemes`, `gfm_disallowed_raw_html`) and `.limits` (`max_input_size`, `max_ast_nodes`, `max_nesting_depth`, `max_delimiter_stack`, `max_parse_steps`, `max_output_size`). |
| **Validation & Diagnostics** | Inline `.{}` configuration validation (`validateParse`, `validateHtml`, `validateSecurity`, `validateLimits`, etc.) and `DiagnosticList`. |

</details>

---

<details>
<summary><strong>Prerequisites and Supported Platforms</strong> (click to expand)</summary>

<br>

## Prerequisites

| Requirement | Version | Notes |
|---|---|---|
| **Zig** | **0.17.1+** (required) | Download from [ziglang.org](https://ziglang.org/download/) |
| **Operating System** | Windows 10+, Linux, macOS | Pure Zig library, no C toolchain required |

> [!IMPORTANT]
> **Zig 0.17.1+** is required. Please use Zig 0.17.1 or newer for all builds.

---

## Supported Platforms

| Platform | x86_64 (64-bit) | aarch64 (ARM64) | x86 (32-bit) |
|---|---|---|---|
| **Linux** | Yes | Yes | Yes |
| **Windows** | Yes | Yes | Yes |
| **macOS** | Yes | Yes (Apple Silicon) | No |

32-bit macOS (`x86-macos`) is not supported because Zig 0.17's standard library does not implement that target. Use `x86_64-macos` or `aarch64-macos`.

### Cross-Compilation

```bash
# Build for Linux ARM64 from Windows
zig build -Dtarget=aarch64-linux

# Build for Windows from Linux
zig build -Dtarget=x86_64-windows

# Build for macOS Apple Silicon from Linux
zig build -Dtarget=aarch64-macos

# Build for 32-bit Windows
zig build -Dtarget=x86-windows
```

</details>

---

## Installation

### Method 1: Zig Fetch (Recommended)

**Latest Release (0.0.1)**

```bash
zig fetch --save https://github.com/muhammad-fiaz/markdown.zig/archive/refs/tags/0.0.1.tar.gz
```

> [!NOTE]
> **markdown.zig** requires Zig **0.17.1+**.
>
> To generate local API documentation, run `zig build docs`, which emits native HTML documentation into `zig-out/docs/`.

---

<details>
<summary><strong>Method 2: Latest Beta / Development Build</strong> (click to expand)</summary>

Use this for the latest development build from the GitHub `main` branch:

```bash
zig fetch --save git+https://github.com/muhammad-fiaz/markdown.zig.git
```

</details>

---

<details>
<summary><strong>Method 3: Manual <code>build.zig.zon</code> Configuration</strong> (click to expand)</summary>

```zig
.dependencies = .{
    .markdown = .{
        .url = "https://github.com/muhammad-fiaz/markdown.zig/archive/refs/tags/0.0.1.tar.gz",
        .hash = "...", // Run `zig fetch --save <url>` to generate the hash.
    },
},
```

</details>

---

<details>
<summary><strong>Method 4: Local Source Checkout</strong> (click to expand)</summary>

```bash
git clone https://github.com/muhammad-fiaz/markdown.zig.git
cd markdown.zig
zig build
```

To use a local checkout from another project:

```zig
.dependencies = .{
    .markdown = .{
        .path = "../markdown.zig",
    },
},
```

</details>

---

### Wire into `build.zig`

```zig
const markdown_dep = b.dependency("markdown", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("markdown", markdown_dep.module("markdown"));
```

---

## Quick Start

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Hello Zig
        \\
        \\> [!NOTE]
        \\> `markdown.zig` supports CommonMark, GFM, math ($E = mc^2$), and custom extensions.
    ;

    const document = try markdown.parse(allocator, source, .{
        .profile = .gfm,
        .extensions = .{ .math = true },
    });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
```

---

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Ensure all tests pass: `zig build test`
5. Submit a pull request

See [CONTRIBUTING.md](CONTRIBUTING.md), [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md), and [SECURITY.md](SECURITY.md).

---

## License

MIT License - see [LICENSE](LICENSE) for details.
