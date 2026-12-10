const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    // Reusable parser configured once (stores no allocator)
    const parser = try markdown.Parser.init(.{
        .profile = .commonmark,
        .limits = .{ .max_input_size = 64 * 1024 },
    });

    const sample = "~~old~~ and ^2^";

    // Parse 1: uses base CommonMark defaults
    const cm_doc = try parser.parse(allocator, sample, .{});
    defer cm_doc.deinit(allocator);
    const cm_html = try markdown.renderHtml(allocator, &cm_doc, .{});
    defer allocator.free(cm_html);

    // Parse 2: per-operation overrides enabling GFM strikethrough
    const gfm_doc = try parser.parse(allocator, sample, .{
        .gfm_strikethrough = true,
    });
    defer gfm_doc.deinit(allocator);
    const gfm_html = try markdown.renderHtml(allocator, &gfm_doc, .{});
    defer allocator.free(gfm_html);

    std.debug.print("CommonMark: {s}GFM override: {s}", .{ cm_html, gfm_html });
}
