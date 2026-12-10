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

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source = "# First\n\nBody text.\n\n## Second\n\nMore text.\n";
    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    // Custom HTML rendering inline
    const html = try markdown.renderHtml(allocator, &document, .{
        .heading_ids = .github,
        .heading_anchors = true,
    });
    defer allocator.free(html);
    std.debug.print("HTML:\n{s}", .{html});

    // Multi-format rendering inline
    const json_ast = try markdown.renderJson(allocator, &document, .{ .pretty = true });
    defer allocator.free(json_ast);
    std.debug.print("AST JSON bytes: {d}\n", .{json_ast.len});

    // Custom external renderer inline
    var outline_ctx = OutlineRenderer{ .prefix = "OUTLINE:" };
    const outline = try markdown.renderCustom(allocator, &document, .{
        .ptr = &outline_ctx,
        .render_fn = OutlineRenderer.renderFn,
    });
    defer allocator.free(outline);
    std.debug.print("{s}", .{outline});
}
