const std = @import("std");
const markdown = @import("markdown");

const BadgePayload = struct {
    label: []u8,
    color: []u8,

    fn deinitFn(raw: ?*anyopaque, allocator: std.mem.Allocator) void {
        const self: *@This() = @ptrCast(@alignCast(raw.?));
        allocator.free(self.label);
        allocator.free(self.color);
        allocator.destroy(self);
    }

    fn toJsonFn(raw: ?*const anyopaque, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const self: *const @This() = @ptrCast(@alignCast(raw.?));
        try writer.print("{{\"label\":\"{s}\",\"color\":\"{s}\"}}", .{ self.label, self.color });
    }
};

fn parseBadge(ctx: *markdown.InlineParseContext, input: []const u8, pos: usize) markdown.ParseError!markdown.InlineMatchResult {
    if (!std.mem.startsWith(u8, input[pos..], "[[badge:")) return .no_match;
    const close = std.mem.indexOfPos(u8, input, pos + 8, "]]") orelse return .no_match;
    const spec = input[pos + 8 .. close];
    const colon = std.mem.indexOfScalar(u8, spec, ':') orelse return .no_match;

    const payload = try ctx.backingAllocator().create(BadgePayload);
    errdefer ctx.backingAllocator().destroy(payload);
    payload.* = .{
        .label = try ctx.backingAllocator().dupe(u8, spec[0..colon]),
        .color = try ctx.backingAllocator().dupe(u8, spec[colon + 1 ..]),
    };
    try ctx.registerCleanup(.{
        .user_data = payload,
        .deinit_fn = BadgePayload.deinitFn,
    });

    const node = try ctx.createNode(.{
        .extension = .{
            .extension_name = "badge",
            .kind_name = "status_badge",
            .is_block = false,
            .raw = try ctx.docAllocator().dupe(u8, spec),
            .fallback_text = try ctx.docAllocator().dupe(u8, spec[0..colon]),
            .user_data = payload,
            .to_json_fn = BadgePayload.toJsonFn,
        },
    }, .{});
    return .{ .matched = .{ .consumed = close + 2 - pos, .node = node } };
}

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    var registry = markdown.ExtensionRegistry.init(allocator, .{});
    defer registry.deinit();

    try registry.register(.{
        .name = "badge",
        .inline_parser = .{ .trigger_bytes = "[", .try_parse = parseBadge },
    });

    const document = try markdown.parse(allocator, "Build status: [[badge:passing:green]]", .{
        .registry = &registry,
    });
    defer document.deinit(allocator);

    const json_ast = try markdown.renderJson(allocator, &document, .{ .pretty = true });
    defer allocator.free(json_ast);

    std.debug.print("{s}\n", .{json_ast});
}
