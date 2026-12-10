const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Hello Zig
        \\
        \\This document is parsed into an owned **AST**.
        \\
        \\- Explicit allocators
        \\- Zero hidden I/O
    ;

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const total_nodes = try markdown.countNodes(allocator, document.root);
    std.debug.print("Profile: {s}\n", .{document.profile.displayName()});
    std.debug.print("Top-level blocks: {d}, total AST nodes: {d}\n", .{
        document.root.children.len,
        total_nodes,
    });
}
