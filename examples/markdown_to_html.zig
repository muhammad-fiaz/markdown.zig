const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source = "# Hello\n\n**Markdown** in Zig with [links](https://ziglang.org).\n";

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
