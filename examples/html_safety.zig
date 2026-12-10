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

    // Default security escapes raw HTML and rejects unsafe URLs; we can also attach diagnostics.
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
