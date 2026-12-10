const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const document = try markdown.parse(allocator, "# Streamed Output\n\nDirect into caller writer.", .{});
    defer document.deinit(allocator);

    // Caller supplies a fixed stack buffer writer (no intermediate HTML slice allocation)
    var stack_buf: [512]u8 = undefined;
    var fixed_writer = std.Io.Writer.fixed(&stack_buf);
    try markdown.writeHtml(allocator, &fixed_writer, &document, .{});
    std.debug.print("Fixed buffer HTML:\n{s}", .{fixed_writer.buffered()});

    // Caller supplies an allocating writer for plain text
    var text_writer: std.Io.Writer.Allocating = .init(allocator);
    defer text_writer.deinit();
    try markdown.writeText(allocator, &text_writer.writer, &document, .{});
    std.debug.print("Streamed text:\n{s}\n", .{text_writer.writer.buffered()});
}
