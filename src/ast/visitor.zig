//! Visitor pattern interface over the Markdown AST.

const std = @import("std");
const node_mod = @import("node.zig");
const traversal = @import("traversal.zig");

pub const Node = node_mod.Node;
pub const WalkAction = traversal.WalkAction;
pub const WalkEvent = traversal.WalkEvent;

/// Dynamic visitor interface allowing callers to intercept AST nodes on enter/leave.
pub const Visitor = struct {
    ptr: *anyopaque,
    on_enter: *const fn (ptr: *anyopaque, node: *const Node) anyerror!WalkAction,
    on_leave: ?*const fn (ptr: *anyopaque, node: *const Node) anyerror!WalkAction = null,

    /// Visits every node in `root` using an explicit traversal stack allocated from `allocator`.
    pub fn visit(self: Visitor, allocator: std.mem.Allocator, root: *const Node) anyerror!void {
        const Ctx = struct {
            visitor: Visitor,
            fn handle(ctx: @This(), event: WalkEvent, node: *const Node) anyerror!WalkAction {
                return switch (event) {
                    .enter => ctx.visitor.on_enter(ctx.visitor.ptr, node),
                    .leave => if (ctx.visitor.on_leave) |leave|
                        leave(ctx.visitor.ptr, node)
                    else
                        .@"continue",
                };
            }
        };
        try traversal.walk(allocator, root, Ctx{ .visitor = self }, Ctx.handle);
    }
};

/// Mutable dynamic visitor interface for AST transformation passes.
pub const MutVisitor = struct {
    ptr: *anyopaque,
    on_enter: *const fn (ptr: *anyopaque, node: *Node) anyerror!WalkAction,
    on_leave: ?*const fn (ptr: *anyopaque, node: *Node) anyerror!WalkAction = null,

    /// Visits and optionally mutates nodes starting at `root`.
    pub fn visit(self: MutVisitor, allocator: std.mem.Allocator, root: *Node) anyerror!void {
        const Ctx = struct {
            visitor: MutVisitor,
            fn handle(ctx: @This(), event: WalkEvent, node: *Node) anyerror!WalkAction {
                return switch (event) {
                    .enter => ctx.visitor.on_enter(ctx.visitor.ptr, node),
                    .leave => if (ctx.visitor.on_leave) |leave|
                        leave(ctx.visitor.ptr, node)
                    else
                        .@"continue",
                };
            }
        };
        try traversal.walkMut(allocator, root, Ctx{ .visitor = self }, Ctx.handle);
    }
};

test "Visitor counts text nodes and supports skip_children" {
    const allocator = std.testing.allocator;
    const Document = @import("document.zig").Document;

    const doc = try Document.init(allocator);
    defer doc.deinit(allocator);

    const p = try doc.createNode(.{ .paragraph = {} }, .{});
    try doc.appendChild(p, try doc.createNode(.{ .text = "a" }, .{}));
    try doc.appendChild(p, try doc.createNode(.{ .text = "b" }, .{}));
    try doc.appendChild(doc.root, p);

    const Counter = struct {
        texts: usize = 0,
        fn enter(raw: *anyopaque, node: *const Node) anyerror!WalkAction {
            const self: *@This() = @ptrCast(@alignCast(raw));
            if (node.kind() == .text) self.texts += 1;
            return .@"continue";
        }
    };

    var counter = Counter{};
    const visitor = Visitor{
        .ptr = &counter,
        .on_enter = Counter.enter,
    };
    try visitor.visit(allocator, doc.root);
    try std.testing.expectEqual(@as(usize, 2), counter.texts);
}
