---
title: Custom Extensions
description: Build custom block parsers, inline parsers, delimiter rules, and external extension modules using markdown.zig v0.0.1.
keywords: markdown extensions zig, ExtensionRegistry, custom block parser, custom inline parser, delimiterExtension
---

# Custom Extensions

Extensions are first-class in `markdown.zig`. You can add custom block syntax, inline syntax, delimiter rules, AST payloads, and HTML rendering hooks without modifying `markdown.zig` source files.

## Extension Registry

Create an `ExtensionRegistry` with an explicit allocator and destroy it with `deinit()`:

```zig
var registry = markdown.ExtensionRegistry.init(allocator, .{});
defer registry.deinit();
```

Register extensions with `.name`, `.priority`, `.enabled`, `.block_parser`, `.inline_parser`, `.delimiter_rule`, and optional `.post_process` or `.validate_config`:

```zig
try registry.register(.{
    .name = "callout",
    .priority = 10,
    .block_parser = .{
        .try_start = tryStartCallout,
    },
});
```

Pass `&registry` to `markdown.parse`:

```zig
const doc = try markdown.parse(allocator, source, .{
    .registry = &registry,
});
defer doc.deinit(allocator);
```

## Custom Inline Delimiters

For symmetric inline delimiter syntax (such as `==highlight==` or `++inserted++`), use `markdown.delimiterExtension`:

```zig
try registry.register(markdown.delimiterExtension("plus-mark", '+', 2, "plus_mark", 10));
```

## Custom AST Nodes (`ExtensionNodeData`)

Extensions create nodes using `ctx.createExtensionNode("warning", true, title, .{})`.

When rendering to HTML, attach `.custom_node_renderer` in `renderHtml`:

```zig
const html = try markdown.renderHtml(allocator, &doc, .{
    .custom_node_renderer = renderCustomNode,
});
defer allocator.free(html);
```

Unknown extension nodes never crash the core renderer; their fallback behavior is controlled by `.unknown_extension_policy`.

## Priority and Conflict Policies

- Higher or lower priorities are deterministic according to `ExtensionRegistry` ordering.
- `ConflictPolicy` controls how duplicate extension names or overlapping syntax registrations behave.
- A no-match in `tryStartFn` or `tryMatchFn` must return `.no_match` without mutating parser state.

See [Custom Extensions Example](/examples/custom-extensions) for complete compiling code.
