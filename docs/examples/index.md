---
title: Examples Overview
description: Runnable Zig examples demonstrating parsing, GFM, HTML safety, plain-text extraction, AST inspection, formatting, custom extensions, and custom renderers.
keywords: markdown.zig examples, zig build run-all-examples
---

# Examples

All examples live in the [`examples/`](https://github.com/muhammad-fiaz/markdown.zig/tree/main/examples) directory and use only the public `@import("markdown")` API.

Compile and run every example in one command:

```sh
zig build examples
zig build run-all-examples
```

## Example Pages

- [Basic Parsing](/examples/basic) (`examples/basic_parsing.zig`, `examples/markdown_to_html.zig`)
- [GitHub Flavored Markdown](/examples/github-flavored-markdown) (`examples/gfm_config.zig`)
- [HTML Rendering & Safety](/examples/html-rendering) (`examples/html_safety.zig`)
- [Plain-Text Extraction](/examples/plain-text) (`examples/plain_text.zig`)
- [AST Inspection](/examples/ast-inspection) (`examples/ast_traversal.zig`)
- [Markdown Formatting](/examples/formatting) (AST-to-Markdown normalization with `renderMarkdown`)
- [Custom Extensions](/examples/custom-extensions) (`examples/custom_block_extension.zig`, `examples/custom_inline_extension.zig`, `examples/custom_ast_node.zig`)
- [Mermaid Diagrams](/examples/mermaid) (`examples/mermaid_diagrams.zig`)
- [Custom Renderer & Writers](/examples/custom-renderer) (`examples/custom_rendering.zig`, `examples/writer_rendering.zig`)
