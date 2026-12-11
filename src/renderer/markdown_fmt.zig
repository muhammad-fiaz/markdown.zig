//! AST-to-Markdown serializer supporting CommonMark, GFM, and major Markdown dialects.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const node_type = @import("../ast/node_type.zig");
const document_mod = @import("../ast/document.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const MarkdownRenderOptions = options_mod.MarkdownRenderOptions;
pub const MarkdownDialect = options_mod.MarkdownDialect;
pub const RenderError = errors.RenderError;

/// Serializes `doc` back to Markdown text in the configured target dialect.
/// Caller owns the returned slice and must free it with `allocator`.
pub fn renderMarkdown(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: MarkdownRenderOptions,
) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeMarkdown(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Streams `doc` serialized as Markdown into caller-provided `out_writer`.
pub fn writeMarkdown(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: MarkdownRenderOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.MarkdownRenderOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = MarkdownSerializer{
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .doc = doc,
        .opts = options,
    };
    try r.renderDocument();
}

const MarkdownSerializer = struct {
    bw: writer_mod.BoundedWriter,
    doc: *const Document,
    opts: MarkdownRenderOptions,
    depth: usize = 0,
    need_block_sep: bool = false,

    fn noteLossy(self: *MarkdownSerializer, msg: []const u8) RenderError!void {
        if (self.opts.diagnostics) |diag| {
            diag.append(.{
                .severity = .warning,
                .code = .lossy_conversion,
                .message = msg,
            }) catch return error.OutOfMemory;
        }
    }

    fn emitBlockGap(self: *MarkdownSerializer) RenderError!void {
        if (self.need_block_sep) try self.bw.writeByte('\n');
        self.need_block_sep = true;
    }

    fn renderDocument(self: *MarkdownSerializer) RenderError!void {
        try self.renderBlocks(self.doc.root.children, "");
        if (self.doc.footnotes.len > 0) {
            const supports_fn = switch (self.opts.dialect) {
                .multimarkdown, .pandoc, .php_markdown_extra, .kramdown => true,
                .commonmark, .gfm, .original => false,
            };
            if (!supports_fn) try self.noteLossy("footnotes downgraded in target Markdown dialect");
            for (self.doc.footnotes) |fn_entry| {
                try self.emitBlockGap();
                try self.bw.print("[^{s}]: ", .{fn_entry.label});
                const saved = self.need_block_sep;
                self.need_block_sep = false;
                try self.renderBlocks(fn_entry.node.children, "    ");
                self.need_block_sep = saved or true;
            }
        }
    }

    fn renderBlocks(self: *MarkdownSerializer, nodes: []const *Node, prefix: []const u8) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter => |fm| {
                    if (!self.opts.emit_frontmatter) continue;
                    if (self.opts.dialect == .commonmark or self.opts.dialect == .gfm or self.opts.dialect == .original) {
                        try self.noteLossy("frontmatter omitted in target dialect");
                        continue;
                    }
                    try self.emitBlockGap();
                    const delim = if (fm.format == .toml) "+++" else "---";
                    if (fm.format != .multimarkdown) {
                        try self.bw.print("{s}\n{s}{s}\n", .{ delim, fm.raw, delim });
                    } else {
                        try self.bw.writeAll(fm.raw);
                    }
                },
                .paragraph => {
                    try self.emitBlockGap();
                    try self.bw.writeAll(prefix);
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('\n');
                },
                .heading => |h| {
                    try self.emitBlockGap();
                    try self.bw.writeAll(prefix);
                    const use_setext = (h.level <= 2 and (self.opts.heading_style == .setext or
                        (self.opts.heading_style == .preserve and h.style == .setext)));
                    if (use_setext) {
                        try self.renderInlines(node.children);
                        try self.bw.writeByte('\n');
                        try self.bw.writeAll(prefix);
                        const ch: u8 = if (h.level == 1) '=' else '-';
                        for (0..3) |_| try self.bw.writeByte(ch);
                        try self.bw.writeByte('\n');
                    } else {
                        for (0..h.level) |_| try self.bw.writeByte('#');
                        try self.bw.writeByte(' ');
                        try self.renderInlines(node.children);
                        if (h.attributes.len > 0 and (self.opts.dialect == .pandoc or self.opts.dialect == .php_markdown_extra or self.opts.dialect == .kramdown)) {
                            try self.writeAttrs(h.attributes);
                        }
                        try self.bw.writeByte('\n');
                    }
                },
                .thematic_break => {
                    try self.emitBlockGap();
                    try self.bw.writeAll(prefix);
                    try self.bw.writeAll(self.opts.thematic_break);
                    try self.bw.writeByte('\n');
                },
                .block_quote => |bq| {
                    try self.emitBlockGap();
                    if (bq.alert_kind) |ak| {
                        try self.bw.print("{s}> [!{s}]\n", .{ prefix, ak.label() });
                    }
                    // Render inner blocks prefixed with `> `
                    for (node.children, 0..) |ch, idx| {
                        if (idx > 0) try self.bw.print("{s}>\n", .{prefix});
                        try self.renderQuotedChild(ch, prefix);
                    }
                    if (node.children.len == 0) try self.bw.print("{s}>\n", .{prefix});
                },
                .list => |lst| {
                    try self.emitBlockGap();
                    for (node.children, 0..) |item, idx| {
                        if (!lst.tight and idx > 0) try self.bw.writeAll(prefix);
                        if (!lst.tight and idx > 0) try self.bw.writeByte('\n');

                        try self.bw.writeAll(prefix);
                        if (lst.list_type == .bullet) {
                            try self.bw.writeByte(self.opts.bullet_char);
                            try self.bw.writeByte(' ');
                        } else {
                            const delim: u8 = if (lst.delimiter == .paren) ')' else '.';
                            try self.bw.print("{d}{c} ", .{ lst.start + @as(u32, @intCast(idx)), delim });
                        }
                        if (item.payload.list_item.checked) |chk| {
                            if (self.opts.dialect == .commonmark or self.opts.dialect == .original) {
                                try self.noteLossy("task list checkbox serialized as text");
                            }
                            try self.bw.writeAll(if (chk) "[x] " else "[ ] ");
                        }
                        const saved = self.need_block_sep;
                        self.need_block_sep = false;
                        for (item.children, 0..) |c, c_idx| {
                            if (c_idx == 0 and c.kind() == .paragraph) {
                                try self.renderInlines(c.children);
                                try self.bw.writeByte('\n');
                                self.need_block_sep = true;
                            } else {
                                if (c_idx == 0) try self.bw.writeByte('\n');
                                try self.renderBlocks(&.{c}, "  ");
                            }
                        }
                        if (item.children.len == 0) try self.bw.writeByte('\n');
                        self.need_block_sep = saved or true;
                    }
                },
                .code_block => |cb| {
                    try self.emitBlockGap();
                    if (!cb.fenced or self.opts.dialect == .original) {
                        if (cb.diagram_kind != null and self.opts.dialect == .original) {
                            try self.noteLossy("diagram fence downgraded to indented code block in original dialect");
                        }
                        var cursor: usize = 0;
                        const text_util = @import("../utilities/text.zig");
                        while (text_util.nextLine(cb.literal, &cursor)) |li| {
                            try self.bw.print("{s}    {s}\n", .{ prefix, li.content });
                        }
                    } else {
                        const fc = self.opts.fence_char;
                        var max_run: usize = 0;
                        var run: usize = 0;
                        for (cb.literal) |ch| {
                            if (ch == fc) {
                                run += 1;
                                if (run > max_run) max_run = run;
                            } else {
                                run = 0;
                            }
                        }
                        const flen: usize = @max(@max(@as(usize, 3), cb.fence_len), max_run + 1);
                        try self.bw.writeAll(prefix);
                        for (0..flen) |_| try self.bw.writeByte(fc);
                        if (cb.info.len > 0) try self.bw.writeAll(cb.info);
                        try self.bw.writeByte('\n');
                        if (prefix.len == 0) {
                            try self.bw.writeAll(cb.literal);
                            if (cb.literal.len > 0 and cb.literal[cb.literal.len - 1] != '\n') try self.bw.writeByte('\n');
                        } else {
                            var cursor: usize = 0;
                            const text_util = @import("../utilities/text.zig");
                            while (text_util.nextLine(cb.literal, &cursor)) |li| {
                                try self.bw.writeAll(prefix);
                                try self.bw.writeAll(li.content);
                                try self.bw.writeByte('\n');
                            }
                        }
                        try self.bw.writeAll(prefix);
                        for (0..flen) |_| try self.bw.writeByte(fc);
                        try self.bw.writeByte('\n');
                    }
                },
                .html_block => |hb| {
                    try self.emitBlockGap();
                    try self.bw.writeAll(hb.literal);
                    try self.bw.writeByte('\n');
                },
                .table => |tbl| {
                    try self.emitBlockGap();
                    if (self.opts.dialect == .commonmark or self.opts.dialect == .original) {
                        try self.noteLossy("table serialized using GFM pipe syntax");
                    }
                    for (node.children, 0..) |row, r_idx| {
                        try self.bw.writeAll(prefix);
                        try self.bw.writeAll("|");
                        for (row.children) |cell| {
                            try self.bw.writeByte(' ');
                            try self.renderInlines(cell.children);
                            try self.bw.writeAll(" |");
                        }
                        try self.bw.writeByte('\n');
                        if (r_idx == 0) {
                            try self.bw.writeAll(prefix);
                            try self.bw.writeAll("|");
                            for (tbl.alignments) |al| {
                                switch (al) {
                                    .none => try self.bw.writeAll(" --- |"),
                                    .left => try self.bw.writeAll(" :--- |"),
                                    .center => try self.bw.writeAll(" :---: |"),
                                    .right => try self.bw.writeAll(" ---: |"),
                                }
                            }
                            try self.bw.writeByte('\n');
                        }
                    }
                    if (node.payload.table.caption) |cap| {
                        if (self.opts.dialect == .multimarkdown) {
                            try self.bw.print("{s}[{s}]\n", .{ prefix, cap });
                        } else {
                            try self.bw.print("{s}Table: {s}\n", .{ prefix, cap });
                        }
                    }
                },
                .raw_block => |r| {
                    try self.emitBlockGap();
                    const fmt_name = switch (r.format) {
                        .tex => "latex",
                        .xml => "xml",
                        .other => "raw",
                    };
                    try self.bw.print("{s}```{{={s}}}\n{s}\n{s}```\n", .{ prefix, fmt_name, r.literal, prefix });
                },
                .math_block => |m| {
                    try self.emitBlockGap();
                    try self.bw.print("{s}$$\n{s}\n{s}$$\n", .{ prefix, m.literal, prefix });
                },
                .custom_container => |cc| {
                    try self.emitBlockGap();
                    try self.bw.print("{s}::: {s}", .{ prefix, cc.name });
                    if (cc.info.len > 0) try self.bw.print(" {s}", .{cc.info});
                    try self.bw.writeByte('\n');
                    const saved = self.need_block_sep;
                    self.need_block_sep = false;
                    try self.renderBlocks(node.children, prefix);
                    self.need_block_sep = saved or true;
                    try self.bw.print("{s}:::\n", .{prefix});
                },
                .definition_list => {
                    try self.emitBlockGap();
                    try self.renderBlocks(node.children, prefix);
                },
                .definition_term => {
                    try self.bw.writeAll(prefix);
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('\n');
                },
                .definition_description => {
                    try self.bw.print("{s}:   ", .{prefix});
                    const saved = self.need_block_sep;
                    self.need_block_sep = false;
                    for (node.children, 0..) |ch, idx| {
                        if (idx == 0 and ch.kind() == .paragraph) {
                            try self.renderInlines(ch.children);
                            try self.bw.writeByte('\n');
                        } else {
                            try self.renderBlocks(&.{ch}, "    ");
                        }
                    }
                    self.need_block_sep = saved or true;
                },
                .footnote_definition => {},
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    try self.noteLossy("extension block serialized via fallback");
                    if (node.children.len > 0) {
                        try self.renderBlocks(node.children, prefix);
                    } else if (ext.raw.len > 0) {
                        try self.emitBlockGap();
                        try self.bw.print("{s}{s}\n", .{ prefix, ext.raw });
                    }
                },
                else => {
                    try self.emitBlockGap();
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('\n');
                },
            }
        }
    }

    fn renderQuotedChild(self: *MarkdownSerializer, ch: *Node, parent_prefix: []const u8) RenderError!void {
        _ = parent_prefix;
        switch (ch.payload) {
            .paragraph => {
                try self.bw.writeAll("> ");
                try self.renderInlines(ch.children);
                try self.bw.writeByte('\n');
            },
            else => {
                const saved = self.need_block_sep;
                self.need_block_sep = false;
                try self.renderBlocks(&.{ch}, "> ");
                self.need_block_sep = saved;
            },
        }
    }

    fn renderInlines(self: *MarkdownSerializer, nodes: []*Node) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.bw.writeAll(t),
                .soft_break => try self.bw.writeByte('\n'),
                .hard_break => try self.bw.writeAll("  \n"),
                .code_inline => |c| {
                    try self.bw.writeByte('`');
                    try self.bw.writeAll(c.literal);
                    try self.bw.writeByte('`');
                },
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
                    if (self.opts.dialect == .commonmark or self.opts.dialect == .original) {
                        try self.noteLossy("strikethrough serialized with ~~");
                    }
                    try self.bw.writeAll("~~");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("~~");
                },
                .highlight => {
                    try self.bw.writeAll("==");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("==");
                },
                .superscript => {
                    try self.bw.writeByte('^');
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('^');
                },
                .subscript => {
                    try self.bw.writeByte('~');
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('~');
                },
                .inserted => {
                    try self.bw.writeAll("++");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("++");
                },
                .link => |lnk| {
                    if (lnk.is_autolink and !std.mem.startsWith(u8, lnk.url, "mailto:")) {
                        try self.bw.print("<{s}>", .{lnk.url});
                    } else {
                        try self.bw.writeByte('[');
                        try self.renderInlines(node.children);
                        try self.bw.print("]({s}", .{lnk.url});
                        if (lnk.title) |t| try self.bw.print(" \"{s}\"", .{t});
                        try self.bw.writeByte(')');
                    }
                },
                .image => |img| {
                    try self.bw.writeAll("![");
                    try self.renderInlines(node.children);
                    try self.bw.print("]({s}", .{img.url});
                    if (img.title) |t| try self.bw.print(" \"{s}\"", .{t});
                    try self.bw.writeByte(')');
                },
                .html_inline => |raw| try self.bw.writeAll(raw),
                .math_inline => |m| try self.bw.print("${s}$", .{m.literal}),
                .footnote_reference => |f| try self.bw.print("[^{s}]", .{f.label}),
                .emoji => |e| try self.bw.print(":{s}:", .{e.shortcode}),
                .wiki_link => |w| {
                    if (w.is_embed) try self.bw.writeByte('!');
                    try self.bw.print("[[{s}", .{w.target});
                    if (w.alias) |a| try self.bw.print("|{s}", .{a});
                    try self.bw.writeAll("]]");
                },
                .citation => |c| try self.bw.print("[{s}]", .{c.raw}),
                .abbreviation => |a| try self.bw.writeAll(a.abbr),
                .raw_inline => |r| {
                    if (r.format == .tex) {
                        try self.bw.print("`{s}`{{=latex}}", .{r.literal});
                    } else if (r.format == .xml) {
                        try self.bw.print("`{s}`{{=xml}}", .{r.literal});
                    }
                },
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

    fn writeAttrs(self: *MarkdownSerializer, attrs: []const node_type.Attribute) RenderError!void {
        try self.bw.writeAll(" {");
        for (attrs, 0..) |a, i| {
            if (i > 0) try self.bw.writeByte(' ');
            if (std.mem.eql(u8, a.key, "id")) {
                try self.bw.print("#{s}", .{a.value});
            } else if (std.mem.eql(u8, a.key, "class")) {
                var it = std.mem.tokenizeScalar(u8, a.value, ' ');
                var first = true;
                while (it.next()) |cls| {
                    if (!first) try self.bw.writeByte(' ');
                    first = false;
                    try self.bw.print(".{s}", .{cls});
                }
            } else {
                try self.bw.print("{s}=\"{s}\"", .{ a.key, a.value });
            }
        }
        try self.bw.writeByte('}');
    }
};

test "renderMarkdown and renderGfm round-trip structural Markdown" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Heading\n\n- [x] task\n\n| a | b |\n| :--- | ---: |\n| 1 | 2 |", .{ .profile = .gfm });
    defer doc.deinit(allocator);

    const gfm_out = try renderMarkdown(allocator, &doc, .{ .dialect = .gfm });
    defer allocator.free(gfm_out);
    try std.testing.expect(std.mem.indexOf(u8, gfm_out, "# Heading") != null);
    try std.testing.expect(std.mem.indexOf(u8, gfm_out, "- [x] task") != null);
    try std.testing.expect(std.mem.indexOf(u8, gfm_out, "| :--- | ---: |") != null);
}
