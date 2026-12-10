const std = @import("std");
const markdown = @import("markdown");

const MentionExtension = struct {
    fn tryParse(ctx: *markdown.InlineParseContext, input: []const u8, pos: usize) markdown.ParseError!markdown.InlineMatchResult {
        if (input[pos] != '@') return .no_match;
        var end = pos + 1;
        while (end < input.len and (std.ascii.isAlphanumeric(input[end]) or input[end] == '_' or input[end] == '-')) : (end += 1) {}
        if (end == pos + 1) return .no_match;
        const node = try ctx.createExtensionNode("mention", input[pos + 1 .. end], .{});
        return .{ .matched = .{ .consumed = end - pos, .node = node } };
    }

    fn renderHtml(writer: *std.Io.Writer, node: *const markdown.Node, _: ?*anyopaque) markdown.RenderError!bool {
        if (node.payload != .extension) return false;
        const ext = node.payload.extension;
        if (std.mem.eql(u8, ext.kind_name, "mention")) {
            writer.print("<a class=\"mention\" href=\"/users/{s}\">@{s}</a>", .{ ext.raw, ext.raw }) catch return error.WriteFailed;
            return true;
        }
        if (std.mem.eql(u8, ext.kind_name, "kbd")) {
            writer.writeAll("<kbd>") catch return error.WriteFailed;
            for (node.children) |ch| {
                if (ch.literalText()) |t| writer.writeAll(t) catch return error.WriteFailed;
            }
            writer.writeAll("</kbd>") catch return error.WriteFailed;
            return true;
        }
        return false;
    }
};

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    var registry = markdown.ExtensionRegistry.init(allocator, .{});
    defer registry.deinit();

    try registry.register(.{
        .name = "mentions",
        .inline_parser = .{
            .trigger_bytes = "@",
            .try_parse = MentionExtension.tryParse,
        },
    });
    try registry.register(markdown.delimiterExtension("kbd", '^', 2, "kbd", 5));

    const document = try markdown.parse(allocator, "Ping @ada and press ^^Ctrl+C^^.", .{
        .registry = &registry,
    });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{
        .custom_node_renderer = MentionExtension.renderHtml,
    });
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
