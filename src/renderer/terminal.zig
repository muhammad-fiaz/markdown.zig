//! Terminal ANSI-styled renderer over the Markdown AST.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const TerminalOptions = options_mod.TerminalOptions;
pub const RenderError = errors.RenderError;

/// Renders `doc` for terminal output with configurable ANSI SGR styling.
pub fn renderTerminal(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: TerminalOptions,
) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeTerminal(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Streams terminal-formatted output directly into caller-provided `out_writer`.
pub fn writeTerminal(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: TerminalOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.TerminalOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = TerminalRenderer{
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .opts = options,
    };
    try r.renderBlocks(doc.root.children, 0);
}

const TerminalRenderer = struct {
    bw: writer_mod.BoundedWriter,
    opts: TerminalOptions,
    depth: usize = 0,
    emitted: bool = false,

    fn sgr(self: *TerminalRenderer, seq: []const u8) RenderError!void {
        if (self.opts.ansi_colors) try self.bw.writeAll(seq);
    }

    fn emitGap(self: *TerminalRenderer) RenderError!void {
        if (self.emitted) try self.bw.writeByte('\n');
        self.emitted = true;
    }

    fn writeIndent(self: *TerminalRenderer, indent: usize) RenderError!void {
        for (0..indent) |_| try self.bw.writeByte(' ');
    }

    fn renderBlocks(self: *TerminalRenderer, nodes: []const *Node, indent: usize) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter, .footnote_definition, .html_block, .raw_block => {},
                .heading => |h| {
                    try self.emitGap();
                    try self.writeIndent(indent);
                    try self.sgr(if (h.level == 1) "\x1b[1;36m" else "\x1b[1;33m");
                    for (0..h.level) |_| try self.bw.writeByte('#');
                    try self.bw.writeByte(' ');
                    try self.renderInlines(node.children);
                    try self.sgr("\x1b[0m");
                    try self.bw.writeByte('\n');
                },
                .paragraph => {
                    try self.emitGap();
                    try self.writeIndent(indent);
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('\n');
                },
                .thematic_break => {
                    try self.emitGap();
                    try self.writeIndent(indent);
                    const w = @min(self.opts.width, 40);
                    const ch = if (self.opts.unicode_box_drawing) "\u{2500}" else "-";
                    for (0..w) |_| try self.bw.writeAll(ch);
                    try self.bw.writeByte('\n');
                },
                .block_quote => {
                    try self.emitGap();
                    const bar = if (self.opts.unicode_box_drawing) "\u{2502} " else "| ";
                    try self.sgr("\x1b[2m");
                    for (node.children) |ch| {
                        if (ch.kind() == .paragraph) {
                            try self.writeIndent(indent);
                            try self.bw.writeAll(bar);
                            try self.renderInlines(ch.children);
                            try self.bw.writeByte('\n');
                        } else {
                            try self.renderBlocks(&.{ch}, indent + 2);
                        }
                    }
                    try self.sgr("\x1b[0m");
                },
                .list => |lst| {
                    try self.emitGap();
                    for (node.children, 0..) |item, idx| {
                        try self.writeIndent(indent);
                        if (lst.list_type == .bullet) {
                            try self.bw.writeAll(if (self.opts.unicode_box_drawing) "\u{2022} " else "* ");
                        } else {
                            try self.bw.print("{d}. ", .{lst.start + @as(u32, @intCast(idx))});
                        }
                        if (item.payload.list_item.checked) |chk| {
                            try self.bw.writeAll(if (chk) "[x] " else "[ ] ");
                        }
                        for (item.children, 0..) |ch, c_idx| {
                            if (c_idx == 0 and ch.kind() == .paragraph) {
                                try self.renderInlines(ch.children);
                                try self.bw.writeByte('\n');
                            } else {
                                try self.renderBlocks(&.{ch}, indent + self.opts.indent_spaces);
                            }
                        }
                        if (item.children.len == 0) try self.bw.writeByte('\n');
                    }
                },
                .code_block => |cb| {
                    if (cb.diagram_kind) |dk| {
                        switch (self.opts.diagram_mode) {
                            .omit => continue,
                            .placeholder => {
                                try self.emitGap();
                                try self.writeIndent(indent);
                                try self.sgr("\x1b[36m");
                                if (cb.findAttribute("title")) |t| {
                                    try self.bw.print("[Diagram ({s}): {s}]\n", .{ @tagName(dk), t });
                                } else {
                                    try self.bw.print("[Diagram: {s}]\n", .{@tagName(dk)});
                                }
                                try self.sgr("\x1b[0m");
                                continue;
                            },
                            .source => {},
                        }
                    }
                    try self.emitGap();
                    try self.sgr("\x1b[32m");
                    var cursor: usize = 0;
                    const text_util = @import("../utilities/text.zig");
                    while (text_util.nextLine(cb.literal, &cursor)) |li| {
                        try self.writeIndent(indent + self.opts.indent_spaces);
                        try self.bw.writeAll(li.content);
                        try self.bw.writeByte('\n');
                    }
                    try self.sgr("\x1b[0m");
                },
                .math_block => |m| {
                    try self.emitGap();
                    try self.writeIndent(indent);
                    try self.bw.writeAll(m.literal);
                    try self.bw.writeByte('\n');
                },
                .admonition => |adm| {
                    try self.emitGap();
                    try self.writeIndent(indent);
                    try self.sgr("\x1b[1m");
                    try self.bw.writeAll(adm.title orelse adm.kind_name);
                    try self.sgr("\x1b[0m");
                    try self.bw.writeByte('\n');
                    try self.renderBlocks(node.children, indent + self.opts.indent_spaces);
                },
                .definition_list, .definition_description => try self.renderBlocks(node.children, indent),
                .definition_term => {
                    try self.emitGap();
                    try self.writeIndent(indent);
                    try self.sgr("\x1b[1m");
                    try self.renderInlines(node.children);
                    try self.sgr("\x1b[0m");
                    try self.bw.writeByte('\n');
                },
                .table => {
                    try self.emitGap();
                    for (node.children, 0..) |row, r_idx| {
                        try self.writeIndent(indent);
                        if (r_idx == 0) try self.sgr("\x1b[1m");
                        try self.bw.writeAll("| ");
                        for (row.children) |cell| {
                            try self.renderInlines(cell.children);
                            try self.bw.writeAll(" | ");
                        }
                        if (r_idx == 0) try self.sgr("\x1b[0m");
                        try self.bw.writeByte('\n');
                    }
                },
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) {
                        try self.renderBlocks(node.children, indent);
                    } else if (ext.raw.len > 0) {
                        try self.emitGap();
                        try self.writeIndent(indent);
                        try self.bw.writeAll(ext.raw);
                        try self.bw.writeByte('\n');
                    }
                },
                else => try self.renderBlocks(node.children, indent),
            }
        }
    }

    fn renderInlines(self: *TerminalRenderer, nodes: []*Node) RenderError!void {
        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.bw.writeAll(t),
                .soft_break => try self.bw.writeByte(' '),
                .hard_break => try self.bw.writeByte('\n'),
                .code_inline => |c| {
                    try self.sgr("\x1b[33m");
                    try self.bw.writeAll(c.literal);
                    try self.sgr("\x1b[0m");
                },
                .emphasis => {
                    try self.sgr("\x1b[3m");
                    try self.renderInlines(node.children);
                    try self.sgr("\x1b[0m");
                },
                .strong => {
                    try self.sgr("\x1b[1m");
                    try self.renderInlines(node.children);
                    try self.sgr("\x1b[0m");
                },
                .strikethrough => {
                    try self.sgr("\x1b[9m");
                    try self.renderInlines(node.children);
                    try self.sgr("\x1b[0m");
                },
                .link => |lnk| {
                    try self.sgr("\x1b[4;34m");
                    try self.renderInlines(node.children);
                    try self.sgr("\x1b[0m");
                    if (self.opts.show_link_urls) {
                        try self.bw.print(" ({s})", .{lnk.url});
                    }
                },
                .emoji => |e| try self.bw.writeAll(e.unicode),
                .html_inline, .raw_inline => {},
                .footnote_reference => |f| try self.bw.print("[^{s}]", .{f.label}),
                .math_inline => |m| try self.bw.writeAll(m.literal),
                .abbreviation => |a| try self.bw.writeAll(a.abbr),
                .citation => |c| try self.bw.print("[{s}]", .{c.raw}),
                .wiki_link => |w| try self.bw.writeAll(w.alias orelse w.target),
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) {
                        try self.renderInlines(node.children);
                    } else if (ext.raw.len > 0) {
                        try self.bw.writeAll(ext.raw);
                    }
                },
                else => try self.renderInlines(node.children),
            }
        }
    }
};

test "renderTerminal emits ANSI styled and plain terminal output" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Hello\n\n**Bold** `code`", .{});
    defer doc.deinit(allocator);

    const ansi = try renderTerminal(allocator, &doc, .{ .ansi_colors = true });
    defer allocator.free(ansi);
    try std.testing.expect(std.mem.indexOf(u8, ansi, "\x1b[1;36m") != null);

    const plain = try renderTerminal(allocator, &doc, .{ .ansi_colors = false });
    defer allocator.free(plain);
    try std.testing.expect(std.mem.indexOf(u8, plain, "\x1b[") == null);
    try std.testing.expect(std.mem.indexOf(u8, plain, "Bold code") != null);
}
