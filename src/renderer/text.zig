//! Direct AST-based plain-text extraction renderer.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const traversal = @import("../ast/traversal.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const TextOptions = options_mod.TextOptions;
pub const RenderError = errors.RenderError;

/// Extracts plain text directly from the AST into an allocated slice owned by caller.
pub fn renderText(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: TextOptions,
) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeText(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Streams direct AST plain text into caller-provided `out_writer`.
pub fn writeText(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: TextOptions,
) RenderError!void {
    validation.checkSchemaFast(validation.TextOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = TextRenderer{
        .allocator = allocator,
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .doc = doc,
        .opts = options,
    };
    try r.renderBlocks(doc.root.children);
    if (options.include_footnotes and doc.footnotes.len > 0) {
        for (doc.footnotes) |fn_entry| {
            try r.emitBlockSep();
            try r.bw.print("[{s}]: ", .{fn_entry.label});
            try r.renderBlocks(fn_entry.node.children);
        }
    }
}

const TextRenderer = struct {
    allocator: std.mem.Allocator,
    bw: writer_mod.BoundedWriter,
    doc: *const Document,
    opts: TextOptions,
    emitted_any: bool = false,
    depth: usize = 0,

    fn emitBlockSep(self: *TextRenderer) RenderError!void {
        if (self.emitted_any) {
            try self.bw.writeAll(self.opts.block_separator);
        }
        self.emitted_any = true;
    }

    fn renderBlocks(self: *TextRenderer, nodes: []*Node) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter, .footnote_definition, .html_block, .raw_block => {},
                .thematic_break => {
                    try self.emitBlockSep();
                    try self.bw.writeAll("---");
                },
                .paragraph => {
                    try self.emitBlockSep();
                    try self.renderInlines(node.children);
                },
                .heading => {
                    try self.emitBlockSep();
                    if (self.opts.heading_prefix.len > 0) try self.bw.writeAll(self.opts.heading_prefix);
                    try self.renderInlines(node.children);
                },
                .block_quote => {
                    try self.renderBlocks(node.children);
                },
                .list => |lst| {
                    try self.emitBlockSep();
                    for (node.children, 0..) |item, idx| {
                        if (idx > 0) try self.bw.writeAll(self.opts.line_break);
                        if (lst.list_type == .bullet) {
                            try self.bw.writeAll(self.opts.bullet_marker);
                        } else {
                            try self.bw.print("{d}. ", .{lst.start + @as(u32, @intCast(idx))});
                        }
                        if (item.payload.list_item.checked) |chk| {
                            try self.bw.writeAll(if (chk) "[x] " else "[ ] ");
                        }
                        const saved = self.emitted_any;
                        self.emitted_any = false;
                        try self.renderBlocks(item.children);
                        self.emitted_any = saved or self.emitted_any;
                    }
                },
                .code_block => |cb| {
                    if (cb.diagram_kind) |dk| {
                        switch (self.opts.diagram_mode) {
                            .omit => continue,
                            .placeholder => {
                                try self.emitBlockSep();
                                if (cb.findAttribute("title")) |t| {
                                    try self.bw.print("[Diagram ({s}): {s}]", .{ @tagName(dk), t });
                                } else {
                                    try self.bw.print("[Diagram: {s}]", .{@tagName(dk)});
                                }
                            },
                            .title_and_source => {
                                try self.emitBlockSep();
                                if (cb.findAttribute("title")) |t| {
                                    try self.bw.print("{s}\n", .{t});
                                }
                                var lit = cb.literal;
                                if (lit.len > 0 and lit[lit.len - 1] == '\n') lit = lit[0 .. lit.len - 1];
                                try self.bw.writeAll(lit);
                            },
                            .source => {
                                if (self.opts.include_code_blocks) {
                                    try self.emitBlockSep();
                                    var lit = cb.literal;
                                    if (lit.len > 0 and lit[lit.len - 1] == '\n') lit = lit[0 .. lit.len - 1];
                                    try self.bw.writeAll(lit);
                                }
                            },
                        }
                        continue;
                    }
                    if (self.opts.include_code_blocks) {
                        try self.emitBlockSep();
                        var lit = cb.literal;
                        if (lit.len > 0 and lit[lit.len - 1] == '\n') lit = lit[0 .. lit.len - 1];
                        try self.bw.writeAll(lit);
                    }
                },
                .math_block => |m| {
                    try self.emitBlockSep();
                    try self.bw.writeAll(m.literal);
                },
                .table => {
                    try self.emitBlockSep();
                    for (node.children, 0..) |row, r_idx| {
                        if (r_idx > 0) try self.bw.writeAll(self.opts.table_row_separator);
                        for (row.children, 0..) |cell, c_idx| {
                            if (c_idx > 0) try self.bw.writeAll(self.opts.table_cell_separator);
                            try self.renderInlines(cell.children);
                        }
                    }
                },
                .definition_list => try self.renderBlocks(node.children),
                .definition_term => {
                    try self.emitBlockSep();
                    try self.renderInlines(node.children);
                },
                .definition_description => try self.renderBlocks(node.children),
                .admonition => |adm| {
                    try self.emitBlockSep();
                    try self.bw.writeAll(adm.title orelse adm.kind_name);
                    try self.renderBlocks(node.children);
                },
                .custom_container => try self.renderBlocks(node.children),
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) {
                        try self.renderBlocks(node.children);
                    } else if (ext.fallback_text.len > 0) {
                        try self.emitBlockSep();
                        try self.bw.writeAll(ext.fallback_text);
                    } else if (ext.raw.len > 0) {
                        try self.emitBlockSep();
                        try self.bw.writeAll(ext.raw);
                    }
                },
                else => {
                    try self.emitBlockSep();
                    try self.renderInlines(node.children);
                },
            }
        }
    }

    fn renderInlines(self: *TextRenderer, nodes: []*Node) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.bw.writeAll(t),
                .soft_break => try self.bw.writeAll(self.opts.soft_break),
                .hard_break => try self.bw.writeAll(self.opts.line_break),
                .code_inline => |c| try self.bw.writeAll(c.literal),
                .math_inline => |m| try self.bw.writeAll(m.literal),
                .emoji => |e| try self.bw.writeAll(e.unicode),
                .abbreviation => |a| try self.bw.writeAll(a.abbr),
                .wiki_link => |w| try self.bw.writeAll(w.alias orelse w.target),
                .citation => |c| try self.bw.writeAll(c.raw),
                .footnote_reference => |f| {
                    if (f.index > 0) try self.bw.print("[{d}]", .{f.index}) else try self.bw.print("[{s}]", .{f.label});
                },
                .link => |lnk| {
                    if (self.opts.include_link_urls and self.opts.link_url_format == .brackets) {
                        try self.bw.writeByte('[');
                    }
                    try self.renderInlines(node.children);
                    if (self.opts.include_link_urls) {
                        switch (self.opts.link_url_format) {
                            .parens => {
                                try self.bw.writeAll(" (");
                                try self.bw.writeAll(lnk.url);
                                try self.bw.writeByte(')');
                            },
                            .brackets => {
                                try self.bw.writeAll("](");
                                try self.bw.writeAll(lnk.url);
                                try self.bw.writeByte(')');
                            },
                            .inline_only => {},
                        }
                    }
                },
                .image => {
                    if (self.opts.include_image_alt) {
                        const alt = try traversal.collectPlainText(self.allocator, node);
                        defer self.allocator.free(alt);
                        try self.bw.writeAll(alt);
                    }
                },
                .html_inline, .raw_inline => {},
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) {
                        try self.renderInlines(node.children);
                    } else if (ext.fallback_text.len > 0) {
                        try self.bw.writeAll(ext.fallback_text);
                    } else if (ext.raw.len > 0) {
                        try self.bw.writeAll(ext.raw);
                    }
                },
                else => try self.renderInlines(node.children),
            }
        }
    }
};

test "renderText extracts clean plain text directly from AST" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Title\n\nHello **Zig** [site](https://ziglang.org) and ![alt](img.png).", .{});
    defer doc.deinit(allocator);

    const plain = try renderText(allocator, &doc, .{ .include_link_urls = true });
    defer allocator.free(plain);
    try std.testing.expectEqualStrings("Title\n\nHello Zig site (https://ziglang.org) and alt.", plain);
}
