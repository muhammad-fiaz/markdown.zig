---
title: GitHub Flavored Markdown
description: Enable GFM tables, task lists, strikethrough, and autolinks with inline configuration in markdown.zig v0.0.1.
keywords: gfm_config.zig, github flavored markdown zig, gfm tables zig
---

# GitHub Flavored Markdown (`examples/gfm_config.zig`)

This example enables GFM parsing features and customizes task-list and alert rendering inline:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# GFM Demo
        \\
        \\- [x] Tables
        \\- [ ] Task lists disabled below?
        \\
        \\| Feature | Status |
        \\| :--- | :---: |
        \\| Strikethrough | ~~old~~ |
        \\
        \\Visit https://ziglang.org for details.
    ;

    const document = try markdown.parse(allocator, source, .{
        .profile = .gfm,
        .gfm = .{
            .tables = true,
            .task_lists = true,
            .strikethrough = true,
            .autolinks = true,
        },
    });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{
        .security = .{
            .raw_html = .allow,
            .unsafe_urls = .allow,
            .gfm_disallowed_raw_html = true,
        },
        .task_lists = .{
            .enabled = true,
            .disabled_inputs = true,
        },
        .github = .{ .render_alerts = false },
    });
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
```

## Output

```html
<h1>GFM Demo</h1>
<ul>
<li><input checked="" disabled="" type="checkbox"> Tables</li>
<li><input disabled="" type="checkbox"> Task lists disabled below?</li>
</ul>
<table>
<thead>
<tr>
<th align="left">Feature</th>
<th align="center">Status</th>
</tr>
</thead>
<tbody>
<tr>
<td align="left">Strikethrough</td>
<td align="center"><del>old</del></td>
</tr>
</tbody>
</table>
<p>Visit <a href="https://ziglang.org">https://ziglang.org</a> for details.</p>
```

## Explanation

- `.profile = .gfm` enables GitHub Flavored Markdown parsing, with `.tables`, `.task_lists`, `.strikethrough`, and `.autolinks` explicitly configured.
- `.task_lists = .{ .enabled = true, .disabled_inputs = true }` renders `<input ... disabled="" type="checkbox">` elements inside list items.
- `.github = .{ .render_alerts = false }` disables GitHub alert styling for this render pass while keeping all other GFM HTML rendering active.
