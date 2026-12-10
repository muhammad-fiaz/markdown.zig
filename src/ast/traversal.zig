//! Iterative AST traversal, inspection, and semantic extractors.

const std = @import("std");
const node_mod = @import("node.zig");
const node_type = @import("node_type.zig");
const document_mod = @import("document.zig");

pub const Node = node_mod.Node;
pub const NodeKind = node_type.NodeKind;
pub const Document = document_mod.Document;

/// Traversal event emitted during depth-first iterative AST walking.
pub const WalkEvent = enum {
    enter,
    leave,
};

/// Control flow signal returned by walk callbacks.
pub const WalkAction = enum {
    /// Continue normally into children / next sibling.
    @"continue",
    /// Skip children of the current node (only meaningful on `.enter`).
    skip_children,
    /// Stop traversal immediately.
    stop,
};

/// Extracted heading entry. Strings are owned by the caller's slice/allocator.
pub const ExtractedHeading = struct {
    level: u8,
    text: []const u8,
    id: ?[]const u8,
    node: *const Node,
};

/// Extracted link entry (`url` and `title` borrow from the AST; `text` is allocated by caller).
pub const ExtractedLink = struct {
    url: []const u8,
    title: ?[]const u8,
    text: []const u8,
    is_autolink: bool,
    node: *const Node,
};

/// Extracted image entry (`url` and `title` borrow from the AST; `alt` is allocated by caller).
pub const ExtractedImage = struct {
    url: []const u8,
    title: ?[]const u8,
    alt: []const u8,
    node: *const Node,
};

const StackFrame = struct {
    node: *const Node,
    entered: bool,
};

/// Walks `root` iteratively in pre/post depth-first order using an explicit heap stack
/// allocated from `allocator` (preventing call-stack overflow on deeply nested ASTs).
pub fn walk(
    allocator: std.mem.Allocator,
    root: *const Node,
    ctx: anytype,
    comptime callback: fn (@TypeOf(ctx), WalkEvent, *const Node) anyerror!WalkAction,
) anyerror!void {
    var stack: std.ArrayList(StackFrame) = .empty;
    defer stack.deinit(allocator);

    try stack.append(allocator, .{ .node = root, .entered = false });

    while (stack.items.len > 0) {
        const idx = stack.items.len - 1;
        const frame = stack.items[idx];
        if (!frame.entered) {
            stack.items[idx].entered = true;
            const action = try callback(ctx, .enter, frame.node);
            switch (action) {
                .stop => return,
                .skip_children => {
                    _ = stack.pop();
                    if (try callback(ctx, .leave, frame.node) == .stop) return;
                },
                .@"continue" => {
                    var i: usize = frame.node.children.len;
                    while (i > 0) {
                        i -= 1;
                        try stack.append(allocator, .{ .node = frame.node.children[i], .entered = false });
                    }
                },
            }
        } else {
            _ = stack.pop();
            if (try callback(ctx, .leave, frame.node) == .stop) return;
        }
    }
}

/// Mutable AST walk allowing in-place node modifications.
const MutStackFrame = struct {
    node: *Node,
    entered: bool,
};

pub fn walkMut(
    allocator: std.mem.Allocator,
    root: *Node,
    ctx: anytype,
    comptime callback: fn (@TypeOf(ctx), WalkEvent, *Node) anyerror!WalkAction,
) anyerror!void {
    var stack: std.ArrayList(MutStackFrame) = .empty;
    defer stack.deinit(allocator);

    try stack.append(allocator, .{ .node = root, .entered = false });

    while (stack.items.len > 0) {
        const idx = stack.items.len - 1;
        const frame = stack.items[idx];
        if (!frame.entered) {
            stack.items[idx].entered = true;
            const action = try callback(ctx, .enter, frame.node);
            switch (action) {
                .stop => return,
                .skip_children => {
                    _ = stack.pop();
                    if (try callback(ctx, .leave, frame.node) == .stop) return;
                },
                .@"continue" => {
                    var i: usize = frame.node.children.len;
                    while (i > 0) {
                        i -= 1;
                        try stack.append(allocator, .{ .node = frame.node.children[i], .entered = false });
                    }
                },
            }
        } else {
            _ = stack.pop();
            if (try callback(ctx, .leave, frame.node) == .stop) return;
        }
    }
}

/// Collects plain inline text under `node` into `allocator` iteratively.
/// Caller owns the returned slice and must free it with `allocator`.
pub fn collectPlainText(allocator: std.mem.Allocator, node: *const Node) std.mem.Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();

    var stack: std.ArrayList(*const Node) = .empty;
    defer stack.deinit(allocator);

    var i: usize = node.children.len;
    while (i > 0) {
        i -= 1;
        try stack.append(allocator, node.children[i]);
    }

    while (stack.pop()) |curr| {
        switch (curr.payload) {
            .text => |s| out.writer.writeAll(s) catch return error.OutOfMemory,
            .code_inline => |c| out.writer.writeAll(c.literal) catch return error.OutOfMemory,
            .math_inline => |m| out.writer.writeAll(m.literal) catch return error.OutOfMemory,
            .emoji => |e| out.writer.writeAll(e.unicode) catch return error.OutOfMemory,
            .soft_break, .hard_break => out.writer.writeByte(' ') catch return error.OutOfMemory,
            .wiki_link => |w| out.writer.writeAll(w.alias orelse w.target) catch return error.OutOfMemory,
            else => {
                var c_idx: usize = curr.children.len;
                while (c_idx > 0) {
                    c_idx -= 1;
                    try stack.append(allocator, curr.children[c_idx]);
                }
            },
        }
    }

    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Extracts all headings from `doc` using `allocator`.
/// Caller owns the returned slice and each `text` field (use `freeExtractedHeadings`).
pub fn extractHeadings(allocator: std.mem.Allocator, doc: *const Document) std.mem.Allocator.Error![]ExtractedHeading {
    var list: std.ArrayList(ExtractedHeading) = .empty;
    errdefer {
        for (list.items) |h| allocator.free(h.text);
        list.deinit(allocator);
    }

    var stack: std.ArrayList(*const Node) = .empty;
    defer stack.deinit(allocator);
    try stack.append(allocator, doc.root);

    while (stack.pop()) |node| {
        if (node.payload == .heading) {
            const h = node.payload.heading;
            const text = try collectPlainText(allocator, node);
            errdefer allocator.free(text);
            try list.append(allocator, .{
                .level = h.level,
                .text = text,
                .id = h.id,
                .node = node,
            });
            continue;
        }
        var i: usize = node.children.len;
        while (i > 0) {
            i -= 1;
            try stack.append(allocator, node.children[i]);
        }
    }

    return list.toOwnedSlice(allocator);
}

pub fn freeExtractedHeadings(allocator: std.mem.Allocator, headings: []const ExtractedHeading) void {
    for (headings) |h| allocator.free(h.text);
    allocator.free(headings);
}

/// Extracts all links from `doc` using `allocator`.
/// Caller owns the returned slice and each `text` field (use `freeExtractedLinks`).
pub fn extractLinks(allocator: std.mem.Allocator, doc: *const Document) std.mem.Allocator.Error![]ExtractedLink {
    var list: std.ArrayList(ExtractedLink) = .empty;
    errdefer {
        for (list.items) |l| allocator.free(l.text);
        list.deinit(allocator);
    }

    var stack: std.ArrayList(*const Node) = .empty;
    defer stack.deinit(allocator);
    try stack.append(allocator, doc.root);

    while (stack.pop()) |node| {
        if (node.payload == .link) {
            const l = node.payload.link;
            const text = try collectPlainText(allocator, node);
            errdefer allocator.free(text);
            try list.append(allocator, .{
                .url = l.url,
                .title = l.title,
                .text = text,
                .is_autolink = l.is_autolink,
                .node = node,
            });
        }
        var i: usize = node.children.len;
        while (i > 0) {
            i -= 1;
            try stack.append(allocator, node.children[i]);
        }
    }

    return list.toOwnedSlice(allocator);
}

pub fn freeExtractedLinks(allocator: std.mem.Allocator, links: []const ExtractedLink) void {
    for (links) |l| allocator.free(l.text);
    allocator.free(links);
}

/// Extracts all images from `doc` using `allocator`.
/// Caller owns the returned slice and each `alt` field (use `freeExtractedImages`).
pub fn extractImages(allocator: std.mem.Allocator, doc: *const Document) std.mem.Allocator.Error![]ExtractedImage {
    var list: std.ArrayList(ExtractedImage) = .empty;
    errdefer {
        for (list.items) |img| allocator.free(img.alt);
        list.deinit(allocator);
    }

    var stack: std.ArrayList(*const Node) = .empty;
    defer stack.deinit(allocator);
    try stack.append(allocator, doc.root);

    while (stack.pop()) |node| {
        if (node.payload == .image) {
            const img = node.payload.image;
            const alt = try collectPlainText(allocator, node);
            errdefer allocator.free(alt);
            try list.append(allocator, .{
                .url = img.url,
                .title = img.title,
                .alt = alt,
                .node = node,
            });
        }
        var i: usize = node.children.len;
        while (i > 0) {
            i -= 1;
            try stack.append(allocator, node.children[i]);
        }
    }

    return list.toOwnedSlice(allocator);
}

pub fn freeExtractedImages(allocator: std.mem.Allocator, images: []const ExtractedImage) void {
    for (images) |img| allocator.free(img.alt);
    allocator.free(images);
}

pub const ExtractedDiagram = struct {
    kind: node_type.DiagramKind,
    language: []const u8,
    info: []const u8,
    source: []const u8,
    title: ?[]const u8 = null,
    id: ?[]const u8 = null,
    attributes: []const node_type.Attribute = &.{},
    span: @import("source_position.zig").SourceSpan = .{},
};

/// Extracts all recognized diagram blocks (such as Mermaid, Graphviz, PlantUML, Vega) from `doc`.
/// Caller owns the returned slice and must free it with `freeExtractedDiagrams`.
pub fn extractDiagrams(allocator: std.mem.Allocator, doc: *const Document) std.mem.Allocator.Error![]ExtractedDiagram {
    var list: std.ArrayList(ExtractedDiagram) = .empty;
    errdefer list.deinit(allocator);

    var stack: std.ArrayList(*const Node) = .empty;
    defer stack.deinit(allocator);
    try stack.append(allocator, doc.root);

    while (stack.pop()) |node| {
        if (node.payload == .code_block) {
            const cb = node.payload.code_block;
            if (cb.diagram_kind) |dk| {
                try list.append(allocator, .{
                    .kind = dk,
                    .language = cb.language,
                    .info = cb.info,
                    .source = cb.literal,
                    .title = cb.findAttribute("title"),
                    .id = cb.findAttribute("id"),
                    .attributes = cb.attributes,
                    .span = node.span,
                });
            }
        }
        var i: usize = node.children.len;
        while (i > 0) {
            i -= 1;
            try stack.append(allocator, node.children[i]);
        }
    }

    return list.toOwnedSlice(allocator);
}

/// Frees a slice returned by `extractDiagrams`.
pub fn freeExtractedDiagrams(allocator: std.mem.Allocator, diagrams: []const ExtractedDiagram) void {
    allocator.free(diagrams);
}

/// Counts total AST nodes iteratively starting at `root`.
pub fn countNodes(allocator: std.mem.Allocator, root: *const Node) std.mem.Allocator.Error!usize {
    var stack: std.ArrayList(*const Node) = .empty;
    defer stack.deinit(allocator);
    try stack.append(allocator, root);

    var count: usize = 0;
    while (stack.pop()) |node| {
        count += 1;
        for (node.children) |child| {
            try stack.append(allocator, child);
        }
    }
    return count;
}

test "walk, extractHeadings, extractLinks, extractImages work iteratively" {
    const allocator = std.testing.allocator;
    const doc = try Document.init(allocator);
    defer doc.deinit(allocator);

    const h = try doc.createNode(.{ .heading = .{ .level = 1, .id = "intro" } }, .{});
    const ht = try doc.createNode(.{ .text = "Intro" }, .{});
    try doc.appendChild(h, ht);
    try doc.appendChild(doc.root, h);

    const p = try doc.createNode(.{ .paragraph = {} }, .{});
    const lnk = try doc.createNode(.{ .link = .{ .url = "https://ziglang.org", .title = "Zig" } }, .{});
    try doc.appendChild(lnk, try doc.createNode(.{ .text = "Zig" }, .{}));
    const img = try doc.createNode(.{ .image = .{ .url = "logo.png" } }, .{});
    try doc.appendChild(img, try doc.createNode(.{ .text = "Logo" }, .{}));
    try doc.appendChild(p, lnk);
    try doc.appendChild(p, img);
    try doc.appendChild(doc.root, p);

    try std.testing.expectEqual(@as(usize, 8), try countNodes(allocator, doc.root));

    const headings = try extractHeadings(allocator, &doc);
    defer freeExtractedHeadings(allocator, headings);
    try std.testing.expectEqual(@as(usize, 1), headings.len);
    try std.testing.expectEqualStrings("Intro", headings[0].text);

    const links = try extractLinks(allocator, &doc);
    defer freeExtractedLinks(allocator, links);
    try std.testing.expectEqual(@as(usize, 1), links.len);
    try std.testing.expectEqualStrings("https://ziglang.org", links[0].url);
    try std.testing.expectEqualStrings("Zig", links[0].text);

    const images = try extractImages(allocator, &doc);
    defer freeExtractedImages(allocator, images);
    try std.testing.expectEqual(@as(usize, 1), images.len);
    try std.testing.expectEqualStrings("Logo", images[0].alt);
}
