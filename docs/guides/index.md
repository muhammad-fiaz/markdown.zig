---
title: Guides Overview
description: Step-by-step guides for installing, configuring, parsing, formatting, extending, and securing markdown.zig v0.0.1.
keywords: markdown.zig guides, zig markdown tutorial, commonmark zig, gfm zig
---

# Guides

These guides walk through every aspect of using `markdown.zig` (`v0.0.1`) in Zig `0.17.1+` applications.

## Getting Started

- [Installation](/guides/installation): Install via Zig Package Manager, GitHub Release, Git tag, local path, or vendoring.
- [Getting Started](/guides/getting-started): Create a project, parse Markdown, render HTML, and manage allocator lifetimes.

## Core Pipeline

- [Parsing](/guides/parsing): Block and inline parsing, `Parser` reuse, reference links, and input limits.
- [Configuration](/guides/configuration): Inline `.{}` configuration, nested options, and validation.
- [Markdown Dialects](/guides/dialects): `.commonmark`, `.gfm`, `.original`, `.multimarkdown`, `.pandoc`, `.gitlab`, `.obsidian`, and `.custom`.
- [Rendering](/guides/rendering): HTML, XHTML, plain text, XML, JSON, terminal ANSI, BBCode, LaTeX, Typst, reStructuredText, and writers.
- [Formatting](/guides/formatting): Dialect-aware Markdown normalization with `renderMarkdown` and `writeMarkdown`.
- [AST & Traversal](/guides/ast): Inspecting `Document` and `Node`, `walk`, `Visitor`, and extracting headings, links, and images.

## Extensibility & Production

- [Custom Extensions](/guides/extensions): Custom block parsers, inline parsers, delimiter rules, and `ExtensionRegistry`.
- [Memory Management & I/O](/guides/memory-management): Ownership rules, explicit allocators, and zero hidden I/O.
- [Error Handling & Diagnostics](/guides/error-handling): `ParseError`, `RenderError`, `ValidationError`, and `DiagnosticList`.
- [Security](/guides/security): Raw HTML policies, URL scheme filtering, and resource limits for untrusted input.
- [Performance](/guides/performance): Minimizing allocations, writer streaming, and parser reuse.
- [Migration](/guides/migration): Migrating from simple HTML converters or other Markdown tools to `markdown.zig`.
- [Troubleshooting](/guides/troubleshooting): Common compiler, configuration, and rendering issues.
