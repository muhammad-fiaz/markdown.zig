const std = @import("std");
const markdown = @import("markdown");

const WarningBlockExtension = struct {
    pub const name = "warning-block";

    fn tryStart(ctx: *markdown.BlockParseContext, line: markdown.BlockLine) markdown.ParseError!markdown.BlockStartResult {
        const trimmed = line.trimmedStart();
        if (!std.mem.startsWith(u8, trimmed, ":::warning")) return .no_match;
        const title = std.mem.trim(u8, trimmed[":::warning".len..], " \t");
        const node = try ctx.createExtensionNode("warning", true, title, .{});
        return .{ .open = .{ .node = node, .accepts_children = true } };
    }

    fn continueBlock(_: *markdown.BlockParseContext, _: *markdown.Node, _: ?*anyopaque, line: markdown.BlockLine) markdown.ParseError!markdown.BlockContinueResult {
        if (std.mem.eql(u8, std.mem.trim(u8, line.trimmedStart(), " \t"), ":::")) {
            return .close_inclusive;
        }
        return .@"continue";
    }

    fn renderHtml(writer: *std.Io.Writer, node: *const markdown.Node, _: ?*anyopaque) markdown.RenderError!bool {
        if (node.payload != .extension) return false;
        const ext = node.payload.extension;
        if (!std.mem.eql(u8, ext.kind_name, "warning")) return false;
        writer.writeAll("<aside class=\"warning\">") catch return error.WriteFailed;
        if (ext.raw.len > 0) {
            writer.print("<strong>{s}</strong>", .{ext.raw}) catch return error.WriteFailed;
        }
        for (node.children) |ch| {
            writer.writeAll("<p>") catch return error.WriteFailed;
            for (ch.children) |in_node| {
                if (in_node.literalText()) |t| writer.writeAll(t) catch return error.WriteFailed;
            }
            writer.writeAll("</p>") catch return error.WriteFailed;
        }
        writer.writeAll("</aside>\n") catch return error.WriteFailed;
        return true;
    }
};

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    var registry = markdown.ExtensionRegistry.init(allocator, .{});
    defer registry.deinit();

    try registry.register(.{
        .name = WarningBlockExtension.name,
        .priority = 10,
        .block_parser = .{
            .try_start = WarningBlockExtension.tryStart,
            .continue_block = WarningBlockExtension.continueBlock,
        },
    });

    const source =
        \\# Guide
        \\
        \\:::warning Caution!
        \\Inside warning container.
        \\:::
    ;

    const document = try markdown.parse(allocator, source, .{ .registry = &registry });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{
        .custom_node_renderer = WarningBlockExtension.renderHtml,
    });
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
