---
title: Custom Renderer & Writers
description: Implement a custom AST renderer with renderCustom and stream directly to caller-supplied writers with writeHtml and writeText.
keywords: custom_rendering.zig, writer_rendering.zig, renderCustom, writeHtml
---

# Custom Renderer & Writers

## Custom External Renderer (`examples/custom_rendering.zig`)

Implement `renderCustom` with a `.ptr` context and `.render_fn` callback:

```zig
const std = @import("std");
const markdown = @import("markdown");

const OutlineRenderer = struct {
    prefix: []const u8,

    fn renderFn(
        raw: *anyopaque,
        allocator: std.mem.Allocator,
        writer: *std.Io.Writer,
        doc: *const markdown.Document,
    ) markdown.RenderError!void {
        const self: *@This() = @ptrCast(@alignCast(raw));
        const headings = markdown.extractHeadings(allocator, doc) catch return error.OutOfMemory;
        defer markdown.freeExtractedHeadings(allocator, headings);

        for (headings) |h| {
            writer.print("{s} [H{d}] {s}\n", .{ self.prefix, h.level, h.text }) catch return error.WriteFailed;
        }
    }
};
```

Invoke it with:

```zig
var outline_ctx = OutlineRenderer{ .prefix = "OUTLINE:" };
const outline = try markdown.renderCustom(allocator, &document, .{
    .ptr = &outline_ctx,
    .render_fn = OutlineRenderer.renderFn,
});
defer allocator.free(outline);
```

### Output

```html
HTML:
<h1 id="first"><a class="anchor" href="#first" aria-hidden="true"></a>First</h1>
<p>Body text.</p>
<h2 id="second"><a class="anchor" href="#second" aria-hidden="true"></a>Second</h2>
<p>More text.</p>
AST JSON bytes: 3128
OUTLINE: [H1] First
OUTLINE: [H2] Second
```

### Explanation

- `OutlineRenderer.renderFn` receives the caller-owned `*anyopaque` context, `allocator`, `*std.Io.Writer`, and `*const markdown.Document`.
- `renderCustom` writes through `OutlineRenderer` into a caller-owned `[]u8` slice freed with `allocator.free(outline)`.

## Writer-Based Rendering (`examples/writer_rendering.zig`)

Stream HTML or plain text into a caller-supplied fixed stack buffer or allocating writer without an intermediate HTML buffer allocation:

```zig
var stack_buf: [512]u8 = undefined;
var fixed_writer = std.Io.Writer.fixed(&stack_buf);
try markdown.writeHtml(allocator, &fixed_writer, &document, .{});
std.debug.print("Fixed buffer HTML:\n{s}", .{fixed_writer.buffered()});

var text_writer: std.Io.Writer.Allocating = .init(allocator);
defer text_writer.deinit();
try markdown.writeText(allocator, &text_writer.writer, &document, .{});
std.debug.print("Streamed text:\n{s}\n", .{text_writer.writer.buffered()});
```

### Output

```text
Fixed buffer HTML:
<h1>Streamed Output</h1>
<p>Direct into caller writer.</p>
Streamed text:
Streamed Output

Direct into caller writer.
```

### Explanation

- `writeHtml` writes directly into a stack-allocated `std.Io.Writer.fixed(&stack_buf)` without allocating an output HTML buffer.
- `writeText` streams plain text into a caller-managed `std.Io.Writer.Allocating`.
