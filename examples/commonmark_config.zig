const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\## CommonMark 0.31.2
        \\
        \\1. *Ordered* item
        \\2. [Reference][ref]
        \\
        \\[ref]: https://spec.commonmark.org/0.31.2/ "Spec"
    ;

    const document = try markdown.parse(allocator, source, .{
        .profile = .commonmark,
        .core = .{ .strict_commonmark = true },
    });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{
        .security = .{
            .raw_html = .allow,
            .unsafe_urls = .allow,
        },
        .task_lists = .{ .enabled = false },
        .github = .{ .render_alerts = false },
    });
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
