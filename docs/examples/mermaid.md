---
title: Mermaid Diagrams
description: Parse Mermaid blocks with metadata, extract diagrams from the AST, render accessible HTML containers, and configure plain-text diagram modes.
keywords: mermaid_diagrams.zig, mermaid zig example, extractDiagrams
---

# Mermaid Diagrams (`examples/mermaid_diagrams.zig`)

This example parses Mermaid fenced blocks with backticks, tildes, and metadata attributes, extracts diagram metadata from the AST, renders semantic HTML containers, and demonstrates `.diagram_mode = .placeholder` in plain text:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Architecture
        \\
        \\```mermaid {#arch-flow .wide title="Request Flow" theme="neutral"}
        \\flowchart TD
        \\    A[Markdown] --> B[Zig AST]
        \\    B --> C[HTML Container]
        \\```
        \\
        \\~~~mermaid
        \\sequenceDiagram
        \\    Zig->>Browser: Semantic HTML
        \\    Browser->>Mermaid: Render SVG
        \\~~~
    ;

    const document = try markdown.parse(allocator, source, .{
        .extensions = .{ .diagrams = true },
    });
    defer document.deinit(allocator);

    const diagrams = try markdown.extractDiagrams(allocator, &document);
    defer markdown.freeExtractedDiagrams(allocator, diagrams);
    std.debug.print("Extracted {d} Mermaid diagrams\n", .{diagrams.len});

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);
    std.debug.print("{s}", .{html});

    const placeholder_text = try markdown.renderText(allocator, &document, .{
        .diagram_mode = .placeholder,
    });
    defer allocator.free(placeholder_text);
    std.debug.print("Plain text:\n{s}\n", .{placeholder_text});
}
```

## Output

```text
Extracted 2 Mermaid diagrams
<h1>Architecture</h1>
<figure class="markdown-diagram markdown-diagram-mermaid wide" data-diagram-engine="mermaid">
  <div class="markdown-mermaid" data-diagram-id="arch-flow" data-diagram-engine="mermaid" role="img" aria-label="Request Flow" data-theme="neutral">
    <pre class="markdown-diagram-source"><code class="language-mermaid">flowchart TD
    A[Markdown] --&gt; B[Zig AST]
    B --&gt; C[HTML Container]
</code></pre>
  </div>
  <figcaption class="markdown-diagram-caption">Request Flow</figcaption>
</figure>
<figure class="markdown-diagram markdown-diagram-mermaid" data-diagram-engine="mermaid">
  <div class="markdown-mermaid" data-diagram-id="diagram-2" data-diagram-engine="mermaid" role="img" aria-label="Mermaid diagram">
    <pre class="markdown-diagram-source"><code class="language-mermaid">sequenceDiagram
    Zig-&gt;&gt;Browser: Semantic HTML
    Browser-&gt;&gt;Mermaid: Render SVG
</code></pre>
  </div>
</figure>
Plain text:
Architecture

[Diagram (mermaid): Request Flow]

[Diagram: mermaid]
```

## Explanation

- `.extensions = .{ .diagrams = true }` classifies `mermaid` fenced blocks and parses `{#arch-flow .wide title="Request Flow" theme="neutral"}` metadata attributes.
- `markdown.extractDiagrams` returns caller-owned `ExtractedDiagram` items freed with `markdown.freeExtractedDiagrams`.
- `markdown.renderHtml` emits semantic `<figure>` containers with escaped `<pre><code>` fallback, accessible `role="img"` / `aria-label`, `<figcaption>`, and unique `data-diagram-id` values (`arch-flow`, `diagram-2`).
- `markdown.renderText` with `.diagram_mode = .placeholder` replaces diagram blocks with readable placeholders.
