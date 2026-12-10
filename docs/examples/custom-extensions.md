---
title: Custom Extensions
description: Register custom block parsers, inline delimiters, and extension node renderers in markdown.zig v0.0.1.
keywords: custom_block_extension.zig, ExtensionRegistry, custom_node_renderer
---

# Custom Extensions (`examples/custom_block_extension.zig`)

Create a custom `:::warning ... :::` container block extension without modifying `markdown.zig` internals:

```zig
const std = @import("std");
const markdown = @import("markdown");

const WarningBlockExtension = struct {
    pub const name = "warning-block";

    fn tryStart(ctx: *markdown.BlockParseContext, line: markdown.BlockLine) markdown.ParseError!markdown.BlockStartResult {
        const trimmed = line.trimmedStart();
        if (!std.mem.startsWith(u8, trimmed, ":::warning")) return .no_match;
        const title = std.mem.trim(u8, trimmed[":::warning".len..], " \t");
        const node = try ctx.createExtensionNode("warning", true, title, .{});
        return .{ .open = .{ .node = node, .accepts_children = true } };
    }

    fn continueBlock(_: *markdown.BlockParseContext, _: *markdown.Node, _: ?*anyopaque, line: markdown.BlockLine) markdown.ParseError!markdown.BlockContinueResult {
        if (std.mem.eql(u8, std.mem.trim(u8, line.trimmedStart(), " \t"), ":::")) {
            return .close_inclusive;
        }
        return .@"continue";
    }

    fn renderHtml(writer: *std.Io.Writer, node: *const markdown.Node, _: ?*anyopaque) markdown.RenderError!bool {
        if (node.payload != .extension) return false;
        const ext = node.payload.extension;
        if (!std.mem.eql(u8, ext.kind_name, "warning")) return false;
        writer.writeAll("<aside class=\"warning\">") catch return error.WriteFailed;
        if (ext.raw.len > 0) {
            writer.print("<strong>{s}</strong>", .{ext.raw}) catch return error.WriteFailed;
        }
        for (node.children) |ch| {
            writer.writeAll("<p>") catch return error.WriteFailed;
            for (ch.children) |in_node| {
                if (in_node.literalText()) |t| writer.writeAll(t) catch return error.WriteFailed;
            }
            writer.writeAll("</p>") catch return error.WriteFailed;
        }
        writer.writeAll("</aside>\n") catch return error.WriteFailed;
        return true;
    }
};
```

## Output

```html
<h1>Guide</h1>
<aside class="warning"><strong>Caution!</strong><p>Inside warning container.</p></aside>
```

## Explanation

- `WarningBlockExtension.tryStart` detects `:::warning` lines and opens an extension container node via `ctx.createExtensionNode`.
- `WarningBlockExtension.continueBlock` closes the container when it encounters `:::`.
- `WarningBlockExtension.renderHtml` is registered via `.custom_node_renderer` in `markdown.renderHtml` to emit `<aside class="warning">...</aside>`.

See also `examples/custom_inline_extension.zig`, `examples/custom_ast_node.zig`, `examples/external_extension_module.zig`, and `examples/extension_validation.zig`.
