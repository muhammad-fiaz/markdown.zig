//! CommonMark DTD XML and Semantic XML renderers over the Markdown AST.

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
pub const XmlOptions = options_mod.XmlOptions;
pub const RenderError = errors.RenderError;

/// Renders `doc` as XML (`commonmark` DTD or `semantic`) owned by caller.
pub fn renderXml(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: XmlOptions,
) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeXml(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Streams `doc` rendered as XML into caller-provided `out_writer`.
pub fn writeXml(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: XmlOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.XmlOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = XmlRenderer{
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .doc = doc,
        .opts = options,
    };
    try r.renderDocument();
}

const XmlRenderer = struct {
    bw: writer_mod.BoundedWriter,
    doc: *const Document,
    opts: XmlOptions,
    depth: usize = 0,

    fn writeIndent(self: *XmlRenderer, level: usize) RenderError!void {
        if (self.opts.indent == 0) return;
        for (0..level * self.opts.indent) |_| try self.bw.writeByte(' ');
    }

    fn writeXmlText(self: *XmlRenderer, s: []const u8) RenderError!void {
        var buf: [256]u8 = undefined;
        var ad = self.bw.adapter(&buf);
        escape.writeXmlEscaped(&ad.writer, s) catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
        ad.writer.flush() catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
    }

    fn renderDocument(self: *XmlRenderer) RenderError!void {
        if (self.opts.xml_declaration) {
            try self.bw.writeAll("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
        }
        if (self.opts.schema == .commonmark) {
            try self.bw.writeAll("<!DOCTYPE document SYSTEM \"CommonMark.dtd\">\n");
            try self.bw.writeAll("<document xmlns=\"http://commonmark.org/ns/1.0\">\n");
        } else {
            try self.bw.print("<document profile=\"{s}\">\n", .{@tagName(self.doc.profile)});
        }
        for (self.doc.root.children) |ch| {
            try self.renderNode(ch, 1);
        }
        try self.bw.writeAll("</document>\n");
    }

    fn writeSpanAttrs(self: *XmlRenderer, node: *const Node) RenderError!void {
        if (!self.opts.include_source_positions) return;
        try self.bw.print(" sourcepos=\"{d}:{d}-{d}:{d}\"", .{
            node.span.start.line,
            node.span.start.column,
            node.span.end.line,
            node.span.end.column,
        });
    }

    fn renderNode(self: *XmlRenderer, node: *const Node, indent_lvl: usize) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        try self.writeIndent(indent_lvl);
        switch (node.payload) {
            .paragraph => {
                try self.bw.writeAll("<paragraph");
                try self.writeSpanAttrs(node);
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</paragraph>\n");
            },
            .heading => |h| {
                try self.bw.print("<heading level=\"{d}\"", .{h.level});
                if (h.id) |id_str| {
                    try self.bw.writeAll(" id=\"");
                    try self.writeXmlText(id_str);
                    try self.bw.writeByte('"');
                }
                try self.writeSpanAttrs(node);
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</heading>\n");
            },
            .thematic_break => {
                try self.bw.writeAll("<thematic_break");
                try self.writeSpanAttrs(node);
                try self.bw.writeAll(" />\n");
            },
            .block_quote => {
                try self.bw.writeAll("<block_quote");
                try self.writeSpanAttrs(node);
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</block_quote>\n");
            },
            .list => |lst| {
                const ltype = if (lst.list_type == .bullet) "bullet" else "ordered";
                const tight_s = if (lst.tight) "true" else "false";
                try self.bw.print("<list type=\"{s}\" tight=\"{s}\"", .{ ltype, tight_s });
                if (lst.list_type == .ordered) {
                    const delim = if (lst.delimiter == .paren) "paren" else "period";
                    try self.bw.print(" start=\"{d}\" delimiter=\"{s}\"", .{ lst.start, delim });
                }
                try self.writeSpanAttrs(node);
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</list>\n");
            },
            .list_item => |li| {
                try self.bw.writeAll("<item");
                if (li.checked) |chk| {
                    try self.bw.print(" checked=\"{s}\"", .{if (chk) "true" else "false"});
                }
                try self.writeSpanAttrs(node);
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</item>\n");
            },
            .code_block => |cb| {
                try self.bw.writeAll("<code_block");
                if (cb.info.len > 0) {
                    try self.bw.writeAll(" info=\"");
                    try self.writeXmlText(cb.info);
                    try self.bw.writeByte('"');
                }
                if (self.opts.schema == .semantic) {
                    if (cb.diagram_kind) |dk| {
                        try self.bw.writeAll(" diagram_kind=\"");
                        try self.bw.writeAll(@tagName(dk));
                        try self.bw.writeByte('"');
                    }
                }
                try self.writeSpanAttrs(node);
                try self.bw.writeByte('>');
                try self.writeXmlText(cb.literal);
                try self.bw.writeAll("</code_block>\n");
            },
            .html_block => |hb| {
                try self.bw.writeAll("<html_block");
                try self.writeSpanAttrs(node);
                try self.bw.writeByte('>');
                try self.writeXmlText(hb.literal);
                try self.bw.writeAll("</html_block>\n");
            },
            .text => |t| {
                try self.bw.writeAll("<text>");
                try self.writeXmlText(t);
                try self.bw.writeAll("</text>\n");
            },
            .soft_break => try self.bw.writeAll("<softbreak />\n"),
            .hard_break => try self.bw.writeAll("<linebreak />\n"),
            .code_inline => |c| {
                try self.bw.writeAll("<code>");
                try self.writeXmlText(c.literal);
                try self.bw.writeAll("</code>\n");
            },
            .emphasis => {
                try self.bw.writeAll("<emph>\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</emph>\n");
            },
            .strong => {
                try self.bw.writeAll("<strong>\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</strong>\n");
            },
            .link => |lnk| {
                try self.bw.writeAll("<link destination=\"");
                try self.writeXmlText(lnk.url);
                try self.bw.writeByte('"');
                if (lnk.title) |t| {
                    try self.bw.writeAll(" title=\"");
                    try self.writeXmlText(t);
                    try self.bw.writeByte('"');
                }
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</link>\n");
            },
            .image => |img| {
                try self.bw.writeAll("<image destination=\"");
                try self.writeXmlText(img.url);
                try self.bw.writeByte('"');
                if (img.title) |t| {
                    try self.bw.writeAll(" title=\"");
                    try self.writeXmlText(t);
                    try self.bw.writeByte('"');
                }
                try self.bw.writeAll(">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</image>\n");
            },
            .html_inline => |raw| {
                try self.bw.writeAll("<html_inline>");
                try self.writeXmlText(raw);
                try self.bw.writeAll("</html_inline>\n");
            },
            .extension => |ext| {
                if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                if (self.opts.unknown_extension_policy == .omit) return;
                try self.bw.writeAll("<extension name=\"");
                try self.writeXmlText(ext.extension_name);
                try self.bw.writeAll("\" kind=\"");
                try self.writeXmlText(ext.kind_name);
                try self.bw.writeAll("\">\n");
                for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                try self.writeIndent(indent_lvl);
                try self.bw.writeAll("</extension>\n");
            },
            else => {
                const tag = @tagName(node.kind());
                try self.bw.print("<{s}", .{tag});
                try self.writeSpanAttrs(node);
                if (node.children.len == 0) {
                    if (node.literalText()) |lit| {
                        try self.bw.writeByte('>');
                        try self.writeXmlText(lit);
                        try self.bw.print("</{s}>\n", .{tag});
                    } else {
                        try self.bw.writeAll(" />\n");
                    }
                } else {
                    try self.bw.writeAll(">\n");
                    for (node.children) |ch| try self.renderNode(ch, indent_lvl + 1);
                    try self.writeIndent(indent_lvl);
                    try self.bw.print("</{s}>\n", .{tag});
                }
            },
        }
    }
};

test "renderCommonMarkXml produces valid XML structure" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Hi\n\n*em*", .{});
    defer doc.deinit(allocator);

    const xml = try renderXml(allocator, &doc, .{ .schema = .commonmark });
    defer allocator.free(xml);
    try std.testing.expect(std.mem.indexOf(u8, xml, "<heading level=\"1\">") != null);
    try std.testing.expect(std.mem.indexOf(u8, xml, "<emph>") != null);
}
