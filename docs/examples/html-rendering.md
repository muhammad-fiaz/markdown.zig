---
title: HTML Rendering & Safety
description: Escape raw HTML, reject unsafe URLs, and record security diagnostics in markdown.zig v0.0.1.
keywords: html_safety.zig, xss markdown zig, DiagnosticList
---

# HTML Rendering & Safety (`examples/html_safety.zig`)

When rendering untrusted Markdown, configure `.security` and attach a `DiagnosticList` to inspect rejected URLs or escaped raw HTML:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const untrusted =
        \\<script>alert('xss')</script>
        \\
        \\[Click me](java&#x09;script:alert(1))
        \\
        \\[Safe](https://ziglang.org)
    ;

    const document = try markdown.parse(allocator, untrusted, .{});
    defer document.deinit(allocator);

    var diagnostics = try markdown.DiagnosticList.init(allocator, .{});
    defer diagnostics.deinit();

    const safe_html = try markdown.renderHtml(allocator, &document, .{
        .security = .{
            .raw_html = .escape,
            .unsafe_urls = .reject,
        },
        .diagnostics = &diagnostics,
    });
    defer allocator.free(safe_html);

    std.debug.print("Safe HTML:\n{s}\nDiagnostics recorded: {d}\n", .{
        safe_html,
        diagnostics.items().len,
    });
}
```

## Output

```text
Safe HTML:
&lt;script&gt;alert('xss')&lt;/script&gt;
<p><a href="">Click me</a></p>
<p><a href="https://ziglang.org">Safe</a></p>

Diagnostics recorded: 2
```

## Explanation

- `.security = .{ .raw_html = .escape, .unsafe_urls = .reject }` escapes raw `<script>` tags into `&lt;script&gt;...` and strips obfuscated `java&#x09;script:` links to `href=""`.
- Attaching `.diagnostics = &diagnostics` records one diagnostic for the escaped raw HTML and one for the rejected unsafe URL (`2` total), without printing anything inside the library.
