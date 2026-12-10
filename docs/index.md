---
layout: home
title: Modern Markdown Parser and Renderer for Zig
description: markdown.zig is a modular, production-ready Markdown parser, AST, formatter, extension framework, and multi-format renderer written in native Zig with explicit allocators and caller-controlled I/O.
keywords: zig, zig 0.17, markdown.zig, markdown parser, markdown renderer, commonmark, gfm, ast, markdown formatter, mermaid zig, custom extensions

hero:
  name: markdown.zig
  text: Modular Markdown Engine in Native Zig
  tagline: Complete CommonMark, GFM, multi-dialect parsing, owned AST traversal, formatting, custom extensions, and multi-format rendering with explicit allocators and zero hidden I/O (v0.0.1, MIT).
  actions:
    - theme: brand
      text: Get Started
      link: /guides/getting-started
    - theme: alt
      text: Installation
      link: /guides/installation
    - theme: alt
      text: API Reference
      link: /api/
    - theme: alt
      text: GitHub
      link: https://github.com/muhammad-fiaz/markdown.zig

features:
  - icon: 🧩
    title: CommonMark, GFM & Dialect Profiles
    details: Supports CommonMark, GitHub Flavored Markdown (tables, task lists, strikethrough, autolinks, alerts), plus configurable dialect profiles and optional extensions.
  - icon: 🌳
    title: Owned Reusable AST
    details: Parses Markdown into a structured, caller-owned AST with source positions, link references, footnotes, TOC entries, visitors, and extraction helpers.
  - icon: 🎨
    title: Multi-Format Rendering & Formatting
    details: Render the same AST to HTML, XHTML, plain text, normalized Markdown/GFM, XML, JSON, ANSI terminal output, BBCode, LaTeX, Typst, reStructuredText, or custom formats.
  - icon: 🔌
    title: First-Class Custom Extensions
    details: Register custom block parsers, inline parsers, delimiter rules, AST node payloads, and custom renderers from external Zig packages without modifying library internals.
  - icon: 🧠
    title: Explicit Allocators & Zero Hidden I/O
    details: Every allocating API accepts a caller-supplied std.mem.Allocator. No hidden global allocators, no filesystem reads, and no implicit stdout/stderr writes.
  - icon: 🛡️
    title: Safety Policies & Resource Limits
    details: Built-in raw HTML policies, URL scheme validation, configurable nesting/node/input limits, and strict UTF-8 handling for untrusted Markdown.
---

## Introduction

**markdown.zig** (`v0.0.1`) is a standalone Markdown processing library written in native Zig (`0.17.1+`). Instead of acting as a one-shot string-to-HTML converter, it separates parsing, AST representation, validation, formatting, extension dispatch, and rendering into independent, composable stages.

Use `markdown.zig` when your application needs:

- Reliable CommonMark and GitHub Flavored Markdown (GFM) parsing into a reusable AST.
- Safe HTML generation for untrusted user content with explicit URL and raw HTML policies.
- Plain-text extraction, heading/link/image indexing, or structural AST transformations.
- Dialect-aware Markdown formatting and normalization.
- Custom domain syntax (callouts, directives, tags, or custom AST nodes) packaged cleanly as Zig modules.
- Deterministic memory management and caller-controlled I/O without C dependencies or JavaScript tooling.

## Quick Example

This minimal example parses Markdown into an owned `Document`, renders HTML using `.{}` defaults, and frees all memory explicitly:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source = "# Hello\n\n**Markdown** in Zig with [links](https://ziglang.org).\n";

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
```

## Implemented Capabilities in v0.0.1

- **Parsing**: Core CommonMark blocks and inlines, GFM extensions (`tables`, `task_lists`, `strikethrough`, `autolinks`, `disallowed_raw_html`, `alerts`), and optional built-in syntax (`footnotes`, `heading_attributes`, `custom_containers`, `admonitions`, `definition_lists`, `superscript`, `subscript`, `highlight`, `inserted_text`, `emoji_shortcodes`, `math`, `frontmatter`, `abbreviations`, `citations`, `smart_punctuation`, `wiki_links`, `inline_attributes`, `directives`, `raw_tex`, `diagrams`, `toc_marker`).
- **AST & Inspection**: `Document`, `Node`, `walk`, `walkMut`, `Visitor`, `MutVisitor`, `collectPlainText`, `extractHeadings`, `extractLinks`, `extractImages`, and `countNodes`.
- **Renderers & Formatters**: `renderHtml`, `renderXhtml`, `renderText`, `renderMarkdown`, `renderXml`, `renderJson`, `renderTerminal`, `renderBbcode`, `renderLatex`, `renderTypst`, `renderRst`, `renderFormat`, `renderCustom`, plus writer variants (`writeHtml`, `writeXhtml`, `writeText`, `writeMarkdown`, `writeXml`, `writeJson`, `writeTerminal`, `writeBbcode`, `writeLatex`, `writeTypst`, `writeRst`, `writeCustom`).
- **Extensions**: `ExtensionRegistry` with priority ordering, conflict policies, custom block/inline parsers, delimiter rules, and `ExtensionNodeData` payloads.
- **Validation & Diagnostics**: Structured `.{}` configuration validation (`validateParse`, `validateHtml`, `validateSecurity`, `validateLimits`, and related validators) and `DiagnosticList`.

## Practical Use Cases

`markdown.zig` provides the core parsing, AST, and rendering building blocks for:

- Documentation pipelines and static site generators
- Markdown editors, linters, and formatters
- GitHub README and issue/comment processors
- Content management systems and knowledge bases
- Server-side Markdown rendering and sanitization pipelines
- AI document ingestion, chunking, and plain-text extraction tools

## Next Steps

- [Install markdown.zig](/guides/installation) via Zig's package manager, GitHub release, or local path.
- Follow the [Getting Started guide](/guides/getting-started) to build your first Zig program.
- Browse the [API Reference](/api/) and [Examples](/examples/).
- Review [Contributing](/contributing), [Security](/security), and the [MIT License](/license).
