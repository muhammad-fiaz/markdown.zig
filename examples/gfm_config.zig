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
