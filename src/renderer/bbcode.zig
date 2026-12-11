//! BBCode renderer over the Markdown AST.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const BbcodeOptions = options_mod.BbcodeOptions;
pub const RenderError = errors.RenderError;

pub fn renderBbcode(allocator: std.mem.Allocator, doc: *const Document, options: BbcodeOptions) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeBbcode(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

pub fn writeBbcode(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: BbcodeOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.BbcodeOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = BbcodeRenderer{
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .opts = options,
    };
    try r.renderBlocks(doc.root.children);
}

const BbcodeRenderer = struct {
    bw: writer_mod.BoundedWriter,
    opts: BbcodeOptions,
    depth: usize = 0,
    need_sep: bool = false,

    fn gap(self: *BbcodeRenderer) RenderError!void {
        if (self.need_sep) try self.bw.writeAll("\n\n");
        self.need_sep = true;
    }

    fn renderBlocks(self: *BbcodeRenderer, nodes: []*Node) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter, .footnote_definition, .html_block, .raw_block => {},
                .paragraph => {
                    try self.gap();
                    try self.renderInlines(node.children);
                },
                .heading => |h| {
                    try self.gap();
                    const size: u8 = switch (h.level) {
                        1 => 24,
                        2 => 20,
                        3 => 17,
                        4 => 15,
                        else => 13,
                    };
                    try self.bw.print("[size={d}][b]", .{size});
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("[/b][/size]");
                },
                .thematic_break => {
                    try self.gap();
                    try self.bw.writeAll("[hr]");
                },
                .block_quote => {
                    try self.gap();
                    try self.bw.writeAll("[quote]");
                    const saved = self.need_sep;
                    self.need_sep = false;
                    try self.renderBlocks(node.children);
                    self.need_sep = saved or true;
                    try self.bw.writeAll("[/quote]");
                },
                .list => |lst| {
                    try self.gap();
                    try self.bw.writeAll(if (lst.list_type == .ordered) "[list=1]\n" else "[list]\n");
                    for (node.children) |item| {
                        try self.bw.writeAll("[*]");
                        const saved = self.need_sep;
                        self.need_sep = false;
                        try self.renderBlocks(item.children);
                        self.need_sep = saved;
                        try self.bw.writeByte('\n');
                    }
                    try self.bw.writeAll("[/list]");
                },
                .code_block => |cb| {
                    try self.gap();
                    if (self.opts.include_code_language and cb.language.len > 0) {
                        try self.bw.print("[code={s}]\n{s}[/code]", .{ cb.language, cb.literal });
                    } else {
                        try self.bw.print("[code]\n{s}[/code]", .{cb.literal});
                    }
                },
                .table => {
                    try self.gap();
                    try self.bw.writeAll("[table]\n");
                    for (node.children) |row| {
                        try self.bw.writeAll("[tr]");
                        for (row.children) |cell| {
                            const tag = if (cell.payload.table_cell.is_header) "th" else "td";
                            try self.bw.print("[{s}]", .{tag});
                            try self.renderInlines(cell.children);
                            try self.bw.print("[/{s}]", .{tag});
                        }
                        try self.bw.writeAll("[/tr]\n");
                    }
                    try self.bw.writeAll("[/table]");
                },
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) try self.renderBlocks(node.children) else if (ext.raw.len > 0) {
                        try self.gap();
                        try self.bw.writeAll(ext.raw);
                    }
                },
                else => try self.renderBlocks(node.children),
            }
        }
    }

    fn renderInlines(self: *BbcodeRenderer, nodes: []*Node) RenderError!void {
        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.bw.writeAll(t),
                .soft_break, .hard_break => try self.bw.writeByte('\n'),
                .code_inline => |c| try self.bw.print("[code]{s}[/code]", .{c.literal}),
                .emphasis => {
                    try self.bw.writeAll("[i]");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("[/i]");
                },
                .strong => {
                    try self.bw.writeAll("[b]");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("[/b]");
                },
                .strikethrough => {
                    try self.bw.writeAll("[s]");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("[/s]");
                },
                .inserted => {
                    try self.bw.writeAll("[u]");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("[/u]");
                },
                .link => |lnk| {
                    try self.bw.print("[url={s}]", .{lnk.url});
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("[/url]");
                },
                .image => |img| {
                    try self.bw.print("[img]{s}[/img]", .{img.url});
                },
                .html_inline, .raw_inline => {},
                .emoji => |e| try self.bw.writeAll(e.unicode),
                else => try self.renderInlines(node.children),
            }
        }
    }
};

test "renderBbcode converts AST to BBCode tags" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "**bold** and [link](https://ziglang.org)", .{});
    defer doc.deinit(allocator);

    const bb = try renderBbcode(allocator, &doc, .{});
    defer allocator.free(bb);
    try std.testing.expectEqualStrings("[b]bold[/b] and [url=https://ziglang.org]link[/url]", bb);
}
