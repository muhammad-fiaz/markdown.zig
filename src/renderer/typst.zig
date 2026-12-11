//! Typst markup renderer over the Markdown AST.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const escape = @import("escape.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const TypstOptions = options_mod.TypstOptions;
pub const RenderError = errors.RenderError;

pub fn renderTypst(allocator: std.mem.Allocator, doc: *const Document, options: TypstOptions) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeTypst(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

pub fn writeTypst(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: TypstOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.TypstOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = TypstRenderer{
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .opts = options,
    };
    try r.renderBlocks(doc.root.children);
}

const TypstRenderer = struct {
    bw: writer_mod.BoundedWriter,
    opts: TypstOptions,
    depth: usize = 0,

    fn writeEscaped(self: *TypstRenderer, s: []const u8) RenderError!void {
        var buf: [256]u8 = undefined;
        var ad = self.bw.adapter(&buf);
        escape.writeTypstEscaped(&ad.writer, s) catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
        ad.writer.flush() catch return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
    }

    fn renderBlocks(self: *TypstRenderer, nodes: []*Node) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter, .footnote_definition, .html_block, .raw_block => {},
                .paragraph => {
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("\n\n");
                },
                .heading => |h| {
                    const count: usize = @as(usize, h.level) + self.opts.heading_offset;
                    for (0..count) |_| try self.bw.writeByte('=');
                    try self.bw.writeByte(' ');
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("\n\n");
                },
                .thematic_break => try self.bw.writeAll("#line(length: 100%)\n\n"),
                .block_quote => {
                    try self.bw.writeAll("#quote(block: true)[\n");
                    try self.renderBlocks(node.children);
                    try self.bw.writeAll("]\n\n");
                },
                .list => |lst| {
                    for (node.children) |item| {
                        try self.bw.writeAll(if (lst.list_type == .ordered) "+ " else "- ");
                        try self.renderBlocks(item.children);
                    }
                    try self.bw.writeByte('\n');
                },
                .code_block => |cb| {
                    if (cb.diagram_kind != null) {
                        if (self.opts.diagnostics) |d| {
                            d.append(.{
                                .severity = .info,
                                .code = .lossy_conversion,
                                .message = "diagram source preserved verbatim in Typst output",
                                .span = node.span,
                            }) catch return error.OutOfMemory;
                        }
                    }
                    try self.bw.print("```{s}\n{s}```\n\n", .{ cb.language, cb.literal });
                },
                .math_block => |m| {
                    try self.bw.print("$ {s} $\n\n", .{m.literal});
                },
                .admonition => |adm| {
                    try self.bw.print("#rect[*", .{});
                    try self.writeEscaped(adm.title orelse adm.kind_name);
                    try self.bw.writeAll("*\n");
                    try self.renderBlocks(node.children);
                    try self.bw.writeAll("]\n\n");
                },
                .definition_list, .definition_description => try self.renderBlocks(node.children),
                .definition_term => {
                    try self.bw.writeAll("/ ");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll(": ");
                },
                .table => |tbl| {
                    try self.bw.print("#table(columns: {d},\n", .{tbl.alignments.len});
                    for (node.children) |row| {
                        for (row.children) |cell| {
                            try self.bw.writeAll("  [");
                            try self.renderInlines(cell.children);
                            try self.bw.writeAll("],");
                        }
                        try self.bw.writeByte('\n');
                    }
                    try self.bw.writeAll(")\n\n");
                },
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) try self.renderBlocks(node.children) else if (ext.raw.len > 0) {
                        try self.writeEscaped(ext.raw);
                        try self.bw.writeAll("\n\n");
                    }
                },
                else => try self.renderBlocks(node.children),
            }
        }
    }

    fn renderInlines(self: *TypstRenderer, nodes: []*Node) RenderError!void {
        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.writeEscaped(t),
                .soft_break => try self.bw.writeByte('\n'),
                .hard_break => try self.bw.writeAll(" \\\n"),
                .code_inline => |c| try self.bw.print("`{s}`", .{c.literal}),
                .emphasis => {
                    try self.bw.writeByte('_');
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('_');
                },
                .strong => {
                    try self.bw.writeByte('*');
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('*');
                },
                .strikethrough => {
                    try self.bw.writeAll("#strike[");
                    try self.renderInlines(node.children);
                    try self.bw.writeByte(']');
                },
                .highlight => {
                    try self.bw.writeAll("#highlight[");
                    try self.renderInlines(node.children);
                    try self.bw.writeByte(']');
                },
                .math_inline => |m| try self.bw.print("${s}$", .{m.literal}),
                .html_inline, .raw_inline => {},
                .emoji => |e| try self.bw.writeAll(e.unicode),
                .footnote_reference => |f| try self.bw.print("#footnote[{s}]", .{f.label}),
                .link => |lnk| {
                    try self.bw.print("#link(\"{s}\")[", .{lnk.url});
                    try self.renderInlines(node.children);
                    try self.bw.writeByte(']');
                },
                .image => |img| {
                    try self.bw.print("#image(\"{s}\")", .{img.url});
                },
                else => try self.renderInlines(node.children),
            }
        }
    }
};

test "renderTypst maps headings, emphasis, strong, and links" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "## Typst\n\n**bold** [site](https://typst.app)", .{});
    defer doc.deinit(allocator);

    const typ = try renderTypst(allocator, &doc, .{});
    defer allocator.free(typ);
    try std.testing.expect(std.mem.indexOf(u8, typ, "== Typst") != null);
    try std.testing.expect(std.mem.indexOf(u8, typ, "*bold* #link(\"https://typst.app\")[site]") != null);
}
