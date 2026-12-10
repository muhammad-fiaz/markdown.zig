const std = @import("std");
const markdown = @import("markdown");

/// Example simulating a self-contained external extension module that depends
/// strictly on the public `markdown` API without exposing config types to callers.
pub const ExternalTagExtension = struct {
    pub const name = "external-tag";

    const TagConfig = struct {
        class_prefix: []const u8 = "tag-",
        uppercase: bool = false,

        fn validate(cfg: TagConfig) ?[]const u8 {
            if (cfg.class_prefix.len == 0) return "class_prefix must not be empty";
            return null;
        }
    };

    pub fn extension(allocator: std.mem.Allocator, cfg: TagConfig) !markdown.Extension {
        return try markdown.configuredExtension(TagConfig, TagConfig.validate, allocator, cfg, .{
            .name = name,
            .description = "External #hashtag extension package",
            .priority = 5,
            .inline_parser = .{
                .trigger_bytes = "#",
                .try_parse = parseTag,
            },
        });
    }

    fn parseTag(ctx: *markdown.InlineParseContext, input: []const u8, pos: usize) markdown.ParseError!markdown.InlineMatchResult {
        if (pos > 0 and std.ascii.isAlphanumeric(input[pos - 1])) return .no_match;
        var end = pos + 1;
        while (end < input.len and (std.ascii.isAlphanumeric(input[end]) or input[end] == '-')) : (end += 1) {}
        if (end == pos + 1) return .no_match;

        const cfg: *const TagConfig = @ptrCast(@alignCast(ctx.extension_data.?));
        const raw_tag = input[pos + 1 .. end];
        const display_tag = if (cfg.uppercase)
            try std.ascii.allocUpperString(ctx.docAllocator(), raw_tag)
        else
            try ctx.docAllocator().dupe(u8, raw_tag);
        const cls = try std.fmt.allocPrint(ctx.docAllocator(), "{s}{s}", .{ cfg.class_prefix, raw_tag });

        const attrs = try ctx.docAllocator().dupe(markdown.Attribute, &.{
            .{ .key = "class", .value = cls },
        });
        const node = try ctx.createExtensionNode("hashtag", display_tag, .{});
        node.payload.extension.attributes = attrs;
        return .{ .matched = .{ .consumed = end - pos, .node = node } };
    }

    pub fn renderHtml(writer: *std.Io.Writer, node: *const markdown.Node, _: ?*anyopaque) markdown.RenderError!bool {
        if (node.payload != .extension) return false;
        const ext = node.payload.extension;
        if (!std.mem.eql(u8, ext.kind_name, "hashtag")) return false;
        const cls = if (ext.attributes.len > 0) ext.attributes[0].value else "tag";
        writer.print("<span class=\"{s}\">#{s}</span>", .{ cls, ext.raw }) catch return error.WriteFailed;
        return true;
    }
};

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    var registry = markdown.ExtensionRegistry.init(allocator, .{});
    defer registry.deinit();

    // Caller configures the extension inline with `.{ ... }`, no external config variable needed.
    try registry.register(try ExternalTagExtension.extension(allocator, .{
        .class_prefix = "topic-",
        .uppercase = false,
    }));

    const document = try markdown.parse(allocator, "Built with #zig and #markdown.", .{
        .registry = &registry,
    });
    defer document.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &document, .{
        .custom_node_renderer = ExternalTagExtension.renderHtml,
    });
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
