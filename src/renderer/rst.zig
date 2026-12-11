//! reStructuredText (reST) serializer over the Markdown AST.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const traversal = @import("../ast/traversal.zig");
const escape = @import("escape.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const RstOptions = options_mod.RstOptions;
pub const RenderError = errors.RenderError;

pub fn renderRst(allocator: std.mem.Allocator, doc: *const Document, options: RstOptions) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeRst(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

pub fn writeRst(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: RstOptions,
) RenderError!void {
    validation.checkSchemaFast(validation.RstOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = RstRenderer{
        .allocator = allocator,
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .opts = options,
    };
    try r.renderBlocks(doc.root.children, 0);
}

const RstRenderer = struct {
    allocator: std.mem.Allocator,
    bw: writer_mod.BoundedWriter,
    opts: RstOptions,
    depth: usize = 0,

    fn noteLossy(self: *RstRenderer, msg: []const u8) RenderError!void {
        if (self.opts.diagnostics) |diag| {
            diag.append(.{
                .severity = .warning,
                .code = .lossy_conversion,
                .message = msg,
            }) catch return error.OutOfMemory;
        }
    }

    fn writeEscaped(self: *RstRenderer, s: []const u8) RenderError!void {
        var buf: [256]u8 = undefined;
        var ad = self.bw.adapter(&buf);
        escape.writeRstEscaped(&ad.writer, s) catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
        ad.writer.flush() catch return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
    }

    fn writeIndent(self: *RstRenderer, indent: usize) RenderError!void {
        for (0..indent) |_| try self.bw.writeByte(' ');
    }

    fn renderBlocks(self: *RstRenderer, nodes: []const *Node, indent: usize) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter, .footnote_definition => {},
                .html_block, .raw_block => try self.noteLossy("raw block omitted in reStructuredText output"),
                .paragraph => {
                    try self.writeIndent(indent);
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("\n\n");
                },
                .heading => |h| {
                    const plain = try traversal.collectPlainText(self.allocator, node);
                    defer self.allocator.free(plain);
                    const ch_idx = @min(@as(usize, h.level -| 1), self.opts.heading_underlines.len - 1);
                    const u_char = self.opts.heading_underlines[ch_idx];
                    try self.writeIndent(indent);
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('\n');
                    try self.writeIndent(indent);
                    for (0..@max(@as(usize, 3), plain.len)) |_| try self.bw.writeByte(u_char);
                    try self.bw.writeAll("\n\n");
                },
                .thematic_break => {
                    try self.writeIndent(indent);
                    try self.bw.writeAll("----\n\n");
                },
                .block_quote => try self.renderBlocks(node.children, indent + 4),
                .list => |lst| {
                    for (node.children, 0..) |item, idx| {
                        try self.writeIndent(indent);
                        if (lst.list_type == .ordered) {
                            try self.bw.print("{d}. ", .{lst.start + @as(u32, @intCast(idx))});
                        } else {
                            try self.bw.writeAll("- ");
                        }
                        for (item.children, 0..) |c, c_idx| {
                            if (c_idx == 0 and c.kind() == .paragraph) {
                                try self.renderInlines(c.children);
                                try self.bw.writeByte('\n');
                            } else {
                                try self.renderBlocks(&.{c}, indent + 2);
                            }
                        }
                    }
                    try self.bw.writeByte('\n');
                },
                .code_block => |cb| {
                    if (cb.diagram_kind != null) {
                        if (self.opts.diagnostics) |d| {
                            d.append(.{
                                .severity = .info,
                                .code = .lossy_conversion,
                                .message = "diagram source preserved as reStructuredText code-block",
                                .span = node.span,
                            }) catch return error.OutOfMemory;
                        }
                    }
                    try self.writeIndent(indent);
                    if (cb.language.len > 0) {
                        try self.bw.print(".. code-block:: {s}\n\n", .{cb.language});
                    } else {
                        try self.bw.writeAll("::\n\n");
                    }
                    var cursor: usize = 0;
                    const text_util = @import("../utilities/text.zig");
                    while (text_util.nextLine(cb.literal, &cursor)) |li| {
                        try self.writeIndent(indent + 4);
                        try self.bw.writeAll(li.content);
                        try self.bw.writeByte('\n');
                    }
                    try self.bw.writeByte('\n');
                },
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    try self.noteLossy("extension node rendered as plain fallback in reST");
                    if (node.children.len > 0) try self.renderBlocks(node.children, indent) else if (ext.raw.len > 0) {
                        try self.writeIndent(indent);
                        try self.writeEscaped(ext.raw);
                        try self.bw.writeAll("\n\n");
                    }
                },
                else => try self.renderBlocks(node.children, indent),
            }
        }
    }

    fn renderInlines(self: *RstRenderer, nodes: []*Node) RenderError!void {
        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.writeEscaped(t),
                .soft_break => try self.bw.writeByte(' '),
                .hard_break => try self.bw.writeAll("\n| "),
                .code_inline => |c| try self.bw.print("``{s}``", .{c.literal}),
                .emphasis => {
                    try self.bw.writeByte('*');
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('*');
                },
                .strong => {
                    try self.bw.writeAll("**");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("**");
                },
                .strikethrough => {
                    try self.noteLossy("strikethrough has no standard reST inline markup");
                    try self.renderInlines(node.children);
                },
                .html_inline, .raw_inline => try self.noteLossy("raw inline omitted in reStructuredText output"),
                .emoji => |e| try self.bw.writeAll(e.unicode),
                .math_inline => |m| try self.bw.print(":math:`{s}`", .{m.literal}),
                .link => |lnk| {
                    try self.bw.writeByte('`');
                    try self.renderInlines(node.children);
                    try self.bw.print(" <{s}>`_", .{lnk.url});
                },
                .image => |img| {
                    try self.bw.print(".. image:: {s}", .{img.url});
                },
                else => try self.renderInlines(node.children),
            }
        }
    }
};

test "renderRst renders sections, links, and code blocks" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Heading\n\n[Zig](https://ziglang.org)", .{});
    defer doc.deinit(allocator);

    const rst = try renderRst(allocator, &doc, .{});
    defer allocator.free(rst);
    try std.testing.expect(std.mem.indexOf(u8, rst, "Heading\n=======") != null);
    try std.testing.expect(std.mem.indexOf(u8, rst, "`Zig <https://ziglang.org>`_") != null);
}
