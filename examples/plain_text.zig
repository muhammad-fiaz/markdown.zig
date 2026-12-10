const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Release Notes
        \\
        \\Read the [documentation](https://example.com/docs) and see ![Diagram](arch.png).
        \\
        \\- Fast
        \\- Safe
    ;

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const plain = try markdown.renderText(allocator, &document, .{
        .include_link_urls = true,
        .link_url_format = .parens,
    });
    defer allocator.free(plain);

    std.debug.print("{s}\n", .{plain});
}
