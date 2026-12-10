---
title: Mermaid Diagrams & Web Integration
description: Parse, inspect, format, style, and render Mermaid diagrams from markdown.zig using Mermaid v11 across any web framework.
keywords: mermaid zig, markdown.zig mermaid, mermaid v11, react mermaid, nextjs mermaid, vue mermaid, svelte mermaid, astro mermaid
---

# Mermaid Diagrams & Web Integration

`markdown.zig` parses Mermaid and other diagram fenced blocks (`.mermaid`, `.graphviz`, `.plantuml`, `.vega`, `.vega_lite`) in native Zig, preserves source and metadata in the AST, and renders accessible, framework-agnostic HTML `<figure>` containers with `<pre><code>` fallback.

In the browser, any framework or plain script can hydrate those containers directly using `mermaid` (`v11.x` or `v10.x`) without any framework dependency in `markdown.zig`.

---

## 1. Parsing Mermaid in Zig

Enable diagram recognition with `.extensions = .{ .diagrams = true }` (also enabled by `.profile = .gitlab`):

```zig
const doc = try markdown.parse(allocator, source, .{
    .extensions = .{ .diagrams = true },
});
defer doc.deinit(allocator);
```

Supported Markdown syntax includes:

- Backtick fences (` ```mermaid `) and tilde fences (`~~~mermaid`), including longer fence lengths (` ````mermaid `).
- Case-insensitive language matching (`mermaid`, `Mermaid`, etc.).
- Nested contexts such as block quotes (`> ```mermaid`) and list items.
- Multiple diagrams in a single document with whitespace and Unicode preserved verbatim.
- Optional fence metadata attributes:

````markdown
```mermaid {#arch-flow .wide title="Request Flow" description="End-to-end flow" theme="dark" width="100%"}
flowchart TD
    A[Client] --> B[Zig]
```
````

---

## 2. AST Representation & Extraction

Diagram blocks use `NodeKind.fenced_code_block` (`CodeBlockData`) with `diagram_kind = .mermaid` and parsed `attributes`:

```zig
const diagrams = try markdown.extractDiagrams(allocator, &doc);
defer markdown.freeExtractedDiagrams(allocator, diagrams);

for (diagrams) |d| {
    std.debug.print("Engine: {s}, ID: {s}, Title: {s}\n", .{
        @tagName(d.kind),
        d.id orelse "(auto)",
        d.title orelse "(none)",
    });
}
```

Use `cb.findAttribute("theme")` on `CodeBlockData` to read custom metadata attributes.

---

## 3. HTML Output Contract & Accessibility

`markdown.renderHtml` emits semantic, accessible, framework-independent HTML:

```html
<figure class="markdown-diagram markdown-diagram-mermaid wide" data-diagram-engine="mermaid">
  <div
    class="markdown-mermaid"
    data-diagram-id="arch-flow"
    data-diagram-engine="mermaid"
    role="img"
    aria-label="Request Flow"
    aria-describedby="arch-flow-desc"
    data-theme="dark"
    data-width="100%"
  >
    <pre class="markdown-diagram-source"><code class="language-mermaid">flowchart TD
    A[Client] --&gt; B[Zig]
</code></pre>
  </div>
  <p class="markdown-diagram-description" id="arch-flow-desc">End-to-end flow</p>
  <figcaption class="markdown-diagram-caption">Request Flow</figcaption>
</figure>
```

Key guarantees:

- **Graceful Fallback**: If JavaScript or Mermaid is not loaded, browsers display the preserved `<pre class="markdown-diagram-source"><code>` block rather than an empty box.
- **Unique IDs**: Diagrams without an explicit `#id` receive deterministic IDs (`diagram-1`, `diagram-2`, ...).
- **Disable Semantic Wrapper**: Pass `.diagrams = .{ .enabled = false }` to `renderHtml` to fall back to standard `<pre><code class="language-mermaid">`.

---

## 4. Browser Integration with Mermaid v11

Install the latest Mermaid runtime in your frontend project:

```sh
npm install mermaid@^11
```

### Reusable TypeScript / Vanilla JS Helper

This lightweight helper discovers `.markdown-mermaid[data-diagram-engine="mermaid"]` containers, prevents duplicate renders, preserves the original `<pre><code>` source for theme re-renders or error fallback, and uses `securityLevel: 'strict'`:

```ts
import mermaid from 'mermaid';

export async function renderMermaidDiagrams(
  root: ParentNode = document,
  theme: 'default' | 'dark' | 'forest' | 'neutral' | 'base' = 'default',
) {
  mermaid.initialize({
    startOnLoad: false,
    theme,
    securityLevel: 'strict',
  });

  const containers = root.querySelectorAll<HTMLElement>(
    '.markdown-mermaid[data-diagram-engine="mermaid"]',
  );

  for (const el of containers) {
    const sourceEl = el.querySelector('.markdown-diagram-source code');
    const source = el.getAttribute('data-mermaid-source') ?? sourceEl?.textContent ?? '';
    if (!source) continue;
    el.setAttribute('data-mermaid-source', source);

    if (
      el.getAttribute('data-mermaid-rendered') === 'true' &&
      el.getAttribute('data-mermaid-theme') === theme
    ) {
      continue;
    }

    const baseId = el.getAttribute('data-diagram-id') ?? 'diagram';
    const renderId = `${baseId}-svg-${Math.random().toString(36).slice(2, 8)}`;

    try {
      const { svg, bindFunctions } = await mermaid.render(renderId, source, el);
      el.querySelector('.markdown-mermaid-svg')?.remove();
      el.querySelector('.markdown-mermaid-error')?.remove();

      const wrapper = document.createElement('div');
      wrapper.className = 'markdown-mermaid-svg';
      wrapper.innerHTML = svg;
      bindFunctions?.(wrapper);
      el.appendChild(wrapper);

      el.querySelector('.markdown-diagram-source')?.setAttribute('hidden', '');
      el.setAttribute('data-mermaid-rendered', 'true');
      el.setAttribute('data-mermaid-theme', theme);
    } catch (err) {
      el.querySelector('.markdown-diagram-source')?.removeAttribute('hidden');
      const banner = document.createElement('div');
      banner.className = 'markdown-mermaid-error';
      banner.setAttribute('role', 'alert');
      banner.textContent = err instanceof Error ? err.message : 'Diagram render failed';
      el.prepend(banner);
    }
  }
}
```

---

## 5. Styling & CSS Variables

Style the generated semantic classes with CSS custom properties:

```css
:root {
  --markdown-diagram-background: #ffffff;
  --markdown-diagram-border: #e2e8f0;
  --markdown-diagram-radius: 12px;
  --markdown-diagram-padding: 1rem;
  --markdown-diagram-max-width: 100%;
}

.markdown-diagram {
  margin: 1.25rem 0;
  padding: var(--markdown-diagram-padding);
  max-width: var(--markdown-diagram-max-width);
  background: var(--markdown-diagram-background);
  border: 1px solid var(--markdown-diagram-border);
  border-radius: var(--markdown-diagram-radius);
  overflow-x: auto;
}

.markdown-mermaid-svg {
  display: flex;
  justify-content: center;
}

.markdown-mermaid-svg svg {
  max-width: 100%;
  height: auto;
}

.markdown-diagram-source[hidden] {
  display: none;
}

.markdown-diagram-caption {
  margin-top: 0.625rem;
  text-align: center;
  font-size: 0.875rem;
}
```

---

## 6. Framework Integrations

### React / Next.js (Client Component)

```tsx
'use client';
import { useEffect, useRef } from 'react';
import { renderMermaidDiagrams } from './mermaid-helper';

export function MarkdownView({ html, theme = 'default' }: { html: string; theme?: 'default' | 'dark' }) {
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (ref.current) {
      void renderMermaidDiagrams(ref.current, theme);
    }
  }, [html, theme]);

  return <div ref={ref} dangerouslySetInnerHTML={{ __html: html }} />;
}
```

### Vue 3 / Nuxt

```vue
<script setup lang="ts">
import { onMounted, ref, watch } from 'vue';
import { renderMermaidDiagrams } from './mermaid-helper';

const props = defineProps<{ html: string; theme?: 'default' | 'dark' }>();
const root = ref<HTMLElement | null>(null);

const hydrate = () => {
  if (root.value) void renderMermaidDiagrams(root.value, props.theme ?? 'default');
};

onMounted(hydrate);
watch(() => [props.html, props.theme], hydrate);
</script>

<template>
  <div ref="root" v-html="html" />
</template>
```

### Svelte / SvelteKit

```svelte
<script lang="ts">
  import { onMount } from 'svelte';
  import { renderMermaidDiagrams } from './mermaid-helper';

  export let html: string;
  let container: HTMLElement;

  onMount(() => void renderMermaidDiagrams(container));
  $: if (container && html) queueMicrotask(() => void renderMermaidDiagrams(container));
</script>

<div bind:this={container}>{@html html}</div>
```

### Astro (Including View Transitions)

```astro
---
const { html } = Astro.props;
---
<div class="prose" set:html={html} />

<script>
  import { renderMermaidDiagrams } from './mermaid-helper';
  document.addEventListener('astro:page-load', () => {
    void renderMermaidDiagrams(document);
  });
</script>
```

### Angular

```ts
import { AfterViewInit, Component, ElementRef, Input } from '@angular/core';
import { renderMermaidDiagrams } from './mermaid-helper';

@Component({
  selector: 'app-markdown-view',
  template: '<div [innerHTML]="html"></div>',
})
export class MarkdownViewComponent implements AfterViewInit {
  @Input() html = '';
  constructor(private host: ElementRef<HTMLElement>) {}
  ngAfterViewInit(): void {
    void renderMermaidDiagrams(this.host.nativeElement);
  }
}
```

---

## 7. Conversion, Formatting, and Security

- **CommonMark / GFM / Formatter**: `renderMarkdown` preserves fence info, metadata attributes, indentation, and source verbatim, and automatically increases fence length when diagram content contains backtick/tilde runs.
- **Plain Text (`renderText`)**: Configure `.diagram_mode` as `.source` (default), `.placeholder` (`[Diagram (mermaid): Title]`), `.title_and_source`, or `.omit`.
- **Terminal (`renderTerminal`)**: Configure `.diagram_mode` as `.source`, `.placeholder`, or `.omit`.
- **JSON & XML**: `renderJson` includes `"diagram_kind"` and `"attributes"`; `renderXml` with `.schema = .semantic` emits `diagram_kind="mermaid"`.
- **LaTeX, Typst, and RST**: Preserve diagram source verbatim and emit a `.lossy_conversion` diagnostic when `.diagnostics` is attached.
- **Security**: Zig blocks `on*` event attributes and inline `style` attributes on diagram containers and escapes all HTML/attribute text. In the browser, initialize Mermaid with `securityLevel: 'strict'`.
