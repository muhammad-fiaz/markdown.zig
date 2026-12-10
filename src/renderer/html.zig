//! Complete HTML5 and XHTML renderer consuming the Markdown AST.
//! Supports full CommonMark 0.31.2, GFM 0.29-gfm, built-in extensions,
//! custom extension nodes, configurable heading IDs, URL safety, and raw HTML policies.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const node_type = @import("../ast/node_type.zig");
const document_mod = @import("../ast/document.zig");
const traversal = @import("../ast/traversal.zig");
const text_util = @import("../utilities/text.zig");
const url_util = @import("../utilities/url.zig");
const escape = @import("escape.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const NodeKind = node_type.NodeKind;
pub const Document = document_mod.Document;
pub const HtmlOptions = options_mod.HtmlOptions;
pub const XhtmlOptions = options_mod.XhtmlOptions;
pub const RenderError = errors.RenderError;

/// Renders `doc` to an allocated HTML5 string owned by the caller.
/// Caller must free the returned slice using `allocator`.
pub fn renderHtml(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: HtmlOptions,
) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeHtml(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Streams `doc` rendered as HTML5 directly into caller-provided `out_writer`.
pub fn writeHtml(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: HtmlOptions,
) RenderError!void {
    validation.checkSchemaFast(validation.HtmlOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var renderer = try HtmlRenderer.init(allocator, out_writer, doc, options);
    defer renderer.deinit();
    try renderer.renderDocument();
}

/// Renders `doc` as XHTML owned by caller.
pub fn renderXhtml(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: XhtmlOptions,
) RenderError![]u8 {
    return renderHtml(allocator, doc, options_mod.xhtmlToHtmlOptions(options));
}

/// Streams `doc` rendered as XHTML into caller-provided `out_writer`.
pub fn writeXhtml(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: XhtmlOptions,
) RenderError!void {
    return writeHtml(allocator, out_writer, doc, options_mod.xhtmlToHtmlOptions(options));
}

const HtmlRenderer = struct {
    allocator: std.mem.Allocator,
    bw: writer_mod.BoundedWriter,
    doc: *const Document,
    opts: HtmlOptions,
    seen_heading_ids: std.StringHashMapUnmanaged(usize) = .empty,
    allocated_ids: std.ArrayList([]const u8) = .empty,
    depth: usize = 0,
    diagram_counter: usize = 0,
    in_tight_list: bool = false,
    in_link: bool = false,

    fn init(
        allocator: std.mem.Allocator,
        out_writer: *std.Io.Writer,
        doc: *const Document,
        opts: HtmlOptions,
    ) RenderError!HtmlRenderer {
        return .{
            .allocator = allocator,
            .bw = writer_mod.BoundedWriter.init(out_writer, opts.limits),
            .doc = doc,
            .opts = opts,
        };
    }

    fn deinit(self: *HtmlRenderer) void {
        for (self.allocated_ids.items) |id_str| self.allocator.free(id_str);
        self.allocated_ids.deinit(self.allocator);
        self.seen_heading_ids.deinit(self.allocator);
    }

    fn enterDepth(self: *HtmlRenderer) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
    }

    fn leaveDepth(self: *HtmlRenderer) void {
        if (self.depth > 0) self.depth -= 1;
    }

    fn writeStr(self: *HtmlRenderer, s: []const u8) RenderError!void {
        try self.bw.writeAll(s);
    }

    fn writeByte(self: *HtmlRenderer, b: u8) RenderError!void {
        try self.bw.writeByte(b);
    }

    fn writeEscaped(self: *HtmlRenderer, s: []const u8) RenderError!void {
        var adapter_buf: [256]u8 = undefined;
        var ad = self.bw.adapter(&adapter_buf);
        escape.writeHtmlEscapedOptions(&ad.writer, s, self.opts.escape_non_ascii) catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
        ad.writer.flush() catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
    }

    fn writeUrlEscaped(self: *HtmlRenderer, url: []const u8) RenderError!void {
        var adapter_buf: [256]u8 = undefined;
        var ad = self.bw.adapter(&adapter_buf);
        url_util.writeCommonMarkUrl(&ad.writer, url) catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
        ad.writer.flush() catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
    }

    fn writeRawHtml(self: *HtmlRenderer, raw: []const u8) RenderError!void {
        switch (self.opts.security.raw_html) {
            .allow => {
                if (self.opts.security.gfm_disallowed_raw_html) {
                    var adapter_buf: [256]u8 = undefined;
                    var ad = self.bw.adapter(&adapter_buf);
                    escape.writeGfmFilteredRawHtml(&ad.writer, raw) catch {
                        return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
                    };
                    ad.writer.flush() catch {
                        return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
                    };
                } else {
                    try self.writeStr(raw);
                }
            },
            .escape => {
                if (self.opts.diagnostics) |diag| {
                    diag.append(.{
                        .severity = .info,
                        .code = .raw_html_escaped,
                        .message = "raw HTML escaped by security policy",
                    }) catch return error.OutOfMemory;
                }
                try self.writeEscaped(raw);
            },
            .strip => {
                if (self.opts.diagnostics) |diag| {
                    diag.append(.{
                        .severity = .info,
                        .code = .raw_html_stripped,
                        .message = "raw HTML stripped by security policy",
                    }) catch return error.OutOfMemory;
                }
            },
        }
    }

    fn recordUnsafeUrlDiag(self: *HtmlRenderer, url: []const u8) RenderError!void {
        _ = url;
        if (self.opts.diagnostics) |diag| {
            diag.append(.{
                .severity = .warning,
                .code = .unsafe_url_filtered,
                .message = "unsafe URL filtered by security policy",
            }) catch return error.OutOfMemory;
        }
    }

    fn resolveUrl(
        self: *HtmlRenderer,
        raw_url: []const u8,
        is_image: bool,
    ) RenderError!struct { text: []const u8, owned: bool, omit: bool } {
        var current = raw_url;
        var owned = false;

        // GitHub repo-relative prefix hook
        if (!std.mem.startsWith(u8, current, "http://") and
            !std.mem.startsWith(u8, current, "https://") and
            !std.mem.startsWith(u8, current, "#") and
            !std.mem.startsWith(u8, current, "mailto:"))
        {
            const prefix = if (is_image) self.opts.github.repo_image_prefix else self.opts.github.repo_link_prefix;
            if (prefix) |p| {
                const joined = try std.fmt.allocPrint(self.allocator, "{s}{s}", .{ p, current });
                current = joined;
                owned = true;
            }
        }
        errdefer if (owned) self.allocator.free(current);

        // User URL rewriter hook
        if (self.opts.links.url_rewriter) |rewriter| {
            const rewritten = try rewriter(self.allocator, current, is_image);
            if (owned) self.allocator.free(current);
            current = rewritten;
            owned = true;
        }

        // Security URL validation
        if (self.opts.security.unsafe_urls != .allow) {
            if (!url_util.isSafeUrl(current, options_mod.securityUrlPolicy(self.opts.security))) {
                try self.recordUnsafeUrlDiag(current);
                if (owned) self.allocator.free(current);
                return switch (self.opts.security.unsafe_urls) {
                    .reject => .{ .text = "", .owned = false, .omit = false },
                    .strip_href => .{ .text = "", .owned = false, .omit = true },
                    .allow => unreachable,
                };
            }
        }

        return .{ .text = current, .owned = owned, .omit = false };
    }

    fn deduplicateId(self: *HtmlRenderer, base_id: []const u8) RenderError![]const u8 {
        if (self.seen_heading_ids.getPtr(base_id)) |count_ptr| {
            const suffix = count_ptr.*;
            count_ptr.* += 1;
            const full = try std.fmt.allocPrint(self.allocator, "{s}-{d}", .{ base_id, suffix });
            errdefer self.allocator.free(full);
            try self.allocated_ids.append(self.allocator, full);
            try self.seen_heading_ids.put(self.allocator, full, 1);
            return full;
        }
        const duped = try self.allocator.dupe(u8, base_id);
        errdefer self.allocator.free(duped);
        try self.allocated_ids.append(self.allocator, duped);
        try self.seen_heading_ids.put(self.allocator, duped, 1);
        return duped;
    }

    fn writeAttributes(self: *HtmlRenderer, attrs: []const node_type.Attribute, skip_id: bool) RenderError!void {
        if (!self.opts.preserve_explicit_attributes) return;
        for (attrs) |attr| {
            if (skip_id and std.mem.eql(u8, attr.key, "id")) continue;
            if (!isSafeAttributeName(attr.key)) continue;
            try self.writeByte(' ');
            try self.writeStr(attr.key);
            try self.writeStr("=\"");
            try self.writeEscaped(attr.value);
            try self.writeByte('"');
        }
    }

    fn isSafeAttributeName(name: []const u8) bool {
        if (name.len == 0) return false;
        // Never allow inline JS event handlers (`on*`) unless explicit raw HTML
        if (name.len >= 2 and (name[0] == 'o' or name[0] == 'O') and (name[1] == 'n' or name[1] == 'N')) {
            return false;
        }
        for (name) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '-' and c != '_' and c != ':') return false;
        }
        return true;
    }

    fn renderDocument(self: *HtmlRenderer) RenderError!void {
        try self.renderChildren(self.doc.root);
        if (self.opts.render_footnotes_section and self.doc.footnotes.len > 0) {
            try self.renderFootnotesSection();
        }
    }

    fn renderChildren(self: *HtmlRenderer, parent: *const Node) RenderError!void {
        for (parent.children) |child| {
            try self.renderNode(child);
        }
    }

    fn renderNode(self: *HtmlRenderer, node: *const Node) RenderError!void {
        try self.enterDepth();
        defer self.leaveDepth();

        // Give caller's custom node renderer first chance to intercept any node
        if (self.opts.custom_node_renderer) |custom_fn| {
            var buf: [256]u8 = undefined;
            var ad = self.bw.adapter(&buf);
            const handled = custom_fn(&ad.writer, node, self.opts.custom_node_ctx) catch |err| {
                if (err == error.WriteFailed and ad.limit_hit) return error.OutputTooLarge;
                return err;
            };
            ad.writer.flush() catch {
                return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
            };
            if (handled) return;
        }

        switch (node.payload) {
            .document => try self.renderChildren(node),
            .frontmatter => {},
            .paragraph => {
                if (self.in_tight_list) {
                    try self.renderChildren(node);
                } else {
                    try self.writeOpenTag("p", .paragraph, node);
                    try self.renderChildren(node);
                    try self.writeStr("</p>\n");
                }
            },
            .heading => |h| {
                var tag_buf: [4]u8 = undefined;
                const tag = std.fmt.bufPrint(&tag_buf, "h{d}", .{h.level}) catch "h6";

                var computed_id: ?[]const u8 = null;
                if (h.id) |explicit_id| {
                    computed_id = explicit_id;
                } else if (self.opts.heading_ids != .none) {
                    const plain = try traversal.collectPlainText(self.allocator, node);
                    defer self.allocator.free(plain);
                    const raw_id = switch (self.opts.heading_ids) {
                        .none => unreachable,
                        .github => try text_util.slugify(self.allocator, plain, .github),
                        .pandoc => try text_util.slugify(self.allocator, plain, .pandoc),
                        .kramdown => try text_util.slugify(self.allocator, plain, .kramdown),
                        .custom => try self.opts.heading_id_fn.?(self.allocator, plain, h.level),
                    };
                    defer self.allocator.free(raw_id);
                    const prefixed = if (self.opts.heading_id_prefix.len > 0)
                        try std.fmt.allocPrint(self.allocator, "{s}{s}", .{ self.opts.heading_id_prefix, raw_id })
                    else
                        try self.allocator.dupe(u8, raw_id);
                    defer self.allocator.free(prefixed);
                    computed_id = try self.deduplicateId(prefixed);
                }

                try self.writeByte('<');
                try self.writeStr(tag);
                if (computed_id) |hid| {
                    try self.writeStr(" id=\"");
                    try self.writeEscaped(hid);
                    try self.writeByte('"');
                }
                if (self.opts.extra_class_hook) |hook| {
                    if (hook(.heading, node, self.opts.custom_node_ctx)) |cls| {
                        try self.writeStr(" class=\"");
                        try self.writeEscaped(cls);
                        try self.writeByte('"');
                    }
                }
                try self.writeAttributes(h.attributes, computed_id != null);
                try self.writeByte('>');

                if (self.opts.heading_anchors) {
                    if (computed_id) |hid| {
                        try self.writeStr("<a class=\"");
                        try self.writeEscaped(self.opts.heading_anchor_class);
                        try self.writeStr("\" href=\"#");
                        try self.writeEscaped(hid);
                        try self.writeStr("\" aria-hidden=\"true\"></a>");
                    }
                }
                try self.renderChildren(node);
                try self.writeStr("</");
                try self.writeStr(tag);
                try self.writeStr(">\n");
            },
            .thematic_break => {
                try self.writeStr("<hr />\n");
            },
            .block_quote => |bq| {
                if (bq.alert_kind != null and self.opts.github.render_alerts) {
                    const ak = bq.alert_kind.?;
                    const lower = switch (ak) {
                        .note => "note",
                        .tip => "tip",
                        .important => "important",
                        .warning => "warning",
                        .caution => "caution",
                    };
                    try self.writeStr("<div class=\"markdown-alert markdown-alert-");
                    try self.writeStr(lower);
                    try self.writeStr("\">\n<p class=\"markdown-alert-title\">");
                    try self.writeStr(ak.label());
                    try self.writeStr("</p>\n");
                    try self.renderChildren(node);
                    try self.writeStr("</div>\n");
                } else {
                    try self.writeOpenTag("blockquote", .block_quote, node);
                    try self.writeByte('\n');
                    try self.renderChildren(node);
                    try self.writeStr("</blockquote>\n");
                }
            },
            .list => |lst| {
                const prev_tight = self.in_tight_list;
                defer self.in_tight_list = prev_tight;
                self.in_tight_list = lst.tight;

                if (lst.list_type == .bullet) {
                    try self.writeStr("<ul");
                } else {
                    try self.writeStr("<ol");
                    if (lst.start != 1) {
                        try self.bw.print(" start=\"{d}\"", .{lst.start});
                    }
                }
                if (self.opts.extra_class_hook) |hook| {
                    if (hook(.list, node, self.opts.custom_node_ctx)) |cls| {
                        try self.writeStr(" class=\"");
                        try self.writeEscaped(cls);
                        try self.writeByte('"');
                    }
                }
                try self.writeStr(">\n");
                for (node.children) |item| {
                    try self.renderListItem(item, lst.tight);
                }
                try self.writeStr(if (lst.list_type == .bullet) "</ul>\n" else "</ol>\n");
            },
            .list_item => try self.renderListItem(node, self.in_tight_list),
            .code_block => |cb| {
                if (cb.diagram_kind) |dk| {
                    if (self.opts.diagrams.enabled) {
                        try self.renderDiagramBlock(node, cb, dk);
                        return;
                    }
                }
                try self.writeStr("<pre");
                if (self.opts.code_blocks.pre_class) |pc| {
                    try self.writeStr(" class=\"");
                    try self.writeEscaped(pc);
                    try self.writeByte('"');
                }
                if (cb.diagram_kind) |dk| {
                    try self.writeStr(" data-diagram=\"");
                    try self.writeStr(@tagName(dk));
                    try self.writeByte('"');
                }
                if (self.opts.code_blocks.preserve_attributes) {
                    try self.writeAttributes(cb.attributes, false);
                }
                try self.writeStr("><code");
                const has_lang = (self.opts.code_blocks.language_classes and cb.language.len > 0);
                const has_code_cls = (self.opts.code_blocks.code_class != null);
                if (has_lang or has_code_cls) {
                    try self.writeStr(" class=\"");
                    if (has_lang) {
                        try self.writeEscaped(self.opts.code_blocks.language_class_prefix);
                        try self.writeEscaped(cb.language);
                    }
                    if (has_lang and has_code_cls) try self.writeByte(' ');
                    if (self.opts.code_blocks.code_class) |cc| {
                        try self.writeEscaped(cc);
                    }
                    try self.writeByte('"');
                }
                try self.writeByte('>');
                try self.writeEscaped(cb.literal);
                try self.writeStr("</code></pre>\n");
            },
            .html_block => |hb| {
                try self.writeRawHtml(hb.literal);
                if (self.opts.security.raw_html != .strip) try self.writeByte('\n');
            },
            .table => |tbl| {
                try self.writeStr("<table");
                if (self.opts.tables.table_class) |tc| {
                    try self.writeStr(" class=\"");
                    try self.writeEscaped(tc);
                    try self.writeByte('"');
                }
                try self.writeStr(">\n");
                if (tbl.caption) |cap| {
                    try self.writeStr("<caption>");
                    try self.writeEscaped(cap);
                    try self.writeStr("</caption>\n");
                }
                if (node.children.len > 0) {
                    const header_row = node.children[0];
                    try self.writeStr("<thead>\n");
                    try self.renderTableRow(header_row, true);
                    try self.writeStr("</thead>\n");
                }
                if (node.children.len > 1 or !self.opts.tables.omit_empty_tbody) {
                    try self.writeStr("<tbody>\n");
                    for (node.children[1..]) |body_row| {
                        try self.renderTableRow(body_row, false);
                    }
                    try self.writeStr("</tbody>\n");
                }
                try self.writeStr("</table>\n");
            },
            .table_row => |r| try self.renderTableRow(node, r.is_header),
            .table_cell => |c| try self.renderTableCell(node, c),
            .footnote_definition => {}, // Rendered in footnotes section
            .definition_list => {
                try self.writeStr("<dl>\n");
                try self.renderChildren(node);
                try self.writeStr("</dl>\n");
            },
            .definition_term => {
                try self.writeStr("<dt>");
                try self.renderChildren(node);
                try self.writeStr("</dt>\n");
            },
            .definition_description => {
                try self.writeStr("<dd>\n");
                const prev_tight = self.in_tight_list;
                defer self.in_tight_list = prev_tight;
                self.in_tight_list = (node.children.len == 1 and node.children[0].kind() == .paragraph);
                try self.renderChildren(node);
                try self.writeStr("</dd>\n");
            },
            .admonition => |adm| {
                if (adm.collapsible) {
                    try self.writeStr("<details class=\"admonition ");
                    try self.writeEscaped(adm.kind_name);
                    try self.writeStr("\">\n<summary>");
                    try self.writeEscaped(adm.title orelse adm.kind_name);
                    try self.writeStr("</summary>\n");
                    try self.renderChildren(node);
                    try self.writeStr("</details>\n");
                } else {
                    try self.writeStr("<div class=\"admonition ");
                    try self.writeEscaped(adm.kind_name);
                    try self.writeStr("\">\n<p class=\"admonition-title\">");
                    try self.writeEscaped(adm.title orelse adm.kind_name);
                    try self.writeStr("</p>\n");
                    try self.renderChildren(node);
                    try self.writeStr("</div>\n");
                }
            },
            .custom_container => |cc| {
                try self.writeStr("<div class=\"");
                try self.writeEscaped(cc.name);
                try self.writeByte('"');
                try self.writeAttributes(cc.attributes, false);
                try self.writeStr(">\n");
                try self.renderChildren(node);
                try self.writeStr("</div>\n");
            },
            .math_block => |m| {
                if (self.opts.math.custom_renderer) |mr| {
                    var buf: [256]u8 = undefined;
                    var ad = self.bw.adapter(&buf);
                    try mr(&ad.writer, m.literal, true);
                    ad.writer.flush() catch return error.WriteFailed;
                } else {
                    try self.writeByte('<');
                    try self.writeStr(self.opts.math.display_tag);
                    try self.writeStr(" class=\"");
                    try self.writeEscaped(self.opts.math.display_class);
                    try self.writeStr("\">");
                    try self.writeEscaped(m.literal);
                    try self.writeStr("</");
                    try self.writeStr(self.opts.math.display_tag);
                    try self.writeStr(">\n");
                }
            },
            .raw_block => |r| {
                if (r.format == .xml and self.opts.xhtml) {
                    try self.writeRawHtml(r.literal);
                    if (self.opts.security.raw_html != .strip) try self.writeByte('\n');
                }
            },
            .toc => {
                try self.writeStr("<nav class=\"table-of-contents\"><ul>\n");
                for (self.doc.toc) |entry| {
                    try self.writeStr("<li><a href=\"#");
                    if (entry.id) |eid| try self.writeEscaped(eid);
                    try self.writeStr("\">");
                    try self.writeEscaped(entry.text);
                    try self.writeStr("</a></li>\n");
                }
                try self.writeStr("</ul></nav>\n");
            },

            // Inline nodes
            .text => |t| {
                if (!self.in_link and (self.opts.github.issue_url_prefix != null or
                    self.opts.github.commit_url_prefix != null or
                    self.opts.github.mention_url_prefix != null))
                {
                    try self.writeGitHubAnnotatedText(t);
                } else {
                    try self.writeEscaped(t);
                }
            },
            .soft_break => try self.writeStr(self.opts.soft_break_html),
            .hard_break => try self.writeStr(self.opts.hard_break_html),
            .code_inline => |c| {
                try self.writeStr("<code");
                try self.writeAttributes(c.attributes, false);
                try self.writeByte('>');
                try self.writeEscaped(c.literal);
                try self.writeStr("</code>");
            },
            .emphasis => {
                try self.writeStr("<em>");
                try self.renderChildren(node);
                try self.writeStr("</em>");
            },
            .strong => {
                try self.writeStr("<strong>");
                try self.renderChildren(node);
                try self.writeStr("</strong>");
            },
            .strikethrough => {
                try self.writeStr("<del>");
                try self.renderChildren(node);
                try self.writeStr("</del>");
            },
            .highlight => {
                try self.writeStr("<mark>");
                try self.renderChildren(node);
                try self.writeStr("</mark>");
            },
            .superscript => {
                try self.writeStr("<sup>");
                try self.renderChildren(node);
                try self.writeStr("</sup>");
            },
            .subscript => {
                try self.writeStr("<sub>");
                try self.renderChildren(node);
                try self.writeStr("</sub>");
            },
            .inserted => {
                try self.writeStr("<ins>");
                try self.renderChildren(node);
                try self.writeStr("</ins>");
            },
            .link => |lnk| {
                const resolved = try self.resolveUrl(lnk.url, false);
                defer if (resolved.owned) self.allocator.free(resolved.text);

                try self.writeStr("<a");
                if (!resolved.omit) {
                    try self.writeStr(" href=\"");
                    try self.writeUrlEscaped(resolved.text);
                    try self.writeByte('"');
                }
                if (lnk.title) |title| {
                    try self.writeStr(" title=\"");
                    try self.writeEscaped(title);
                    try self.writeByte('"');
                }
                if (self.opts.links.rel) |rel| {
                    try self.writeStr(" rel=\"");
                    try self.writeEscaped(rel);
                    try self.writeByte('"');
                }
                if (self.opts.links.target) |tgt| {
                    try self.writeStr(" target=\"");
                    try self.writeEscaped(tgt);
                    try self.writeByte('"');
                }
                if (self.opts.links.class_name) |cls| {
                    try self.writeStr(" class=\"");
                    try self.writeEscaped(cls);
                    try self.writeByte('"');
                }
                try self.writeAttributes(lnk.attributes, false);
                try self.writeByte('>');
                const prev_in_link = self.in_link;
                self.in_link = true;
                defer self.in_link = prev_in_link;
                try self.renderChildren(node);
                try self.writeStr("</a>");
            },
            .image => |img| {
                const resolved = try self.resolveUrl(img.url, true);
                defer if (resolved.owned) self.allocator.free(resolved.text);

                const alt = try traversal.collectPlainText(self.allocator, node);
                defer self.allocator.free(alt);

                if (self.opts.images.figure_with_caption and alt.len > 0) {
                    try self.writeStr("<figure>");
                }
                try self.writeStr("<img");
                if (!resolved.omit) {
                    try self.writeStr(" src=\"");
                    try self.writeUrlEscaped(resolved.text);
                    try self.writeByte('"');
                }
                try self.writeStr(" alt=\"");
                try self.writeEscaped(alt);
                try self.writeByte('"');
                if (img.title) |title| {
                    try self.writeStr(" title=\"");
                    try self.writeEscaped(title);
                    try self.writeByte('"');
                }
                if (self.opts.images.class_name) |cls| {
                    try self.writeStr(" class=\"");
                    try self.writeEscaped(cls);
                    try self.writeByte('"');
                }
                if (self.opts.images.lazy_loading) {
                    try self.writeStr(" loading=\"lazy\"");
                }
                try self.writeAttributes(img.attributes, false);
                try self.writeStr(" />");
                if (self.opts.images.figure_with_caption and alt.len > 0) {
                    try self.writeStr("<figcaption>");
                    try self.writeEscaped(alt);
                    try self.writeStr("</figcaption></figure>");
                }
            },
            .html_inline => |raw| try self.writeRawHtml(raw),
            .math_inline => |m| {
                if (self.opts.math.custom_renderer) |mr| {
                    var buf: [256]u8 = undefined;
                    var ad = self.bw.adapter(&buf);
                    try mr(&ad.writer, m.literal, false);
                    ad.writer.flush() catch return error.WriteFailed;
                } else {
                    try self.writeByte('<');
                    try self.writeStr(self.opts.math.inline_tag);
                    try self.writeStr(" class=\"");
                    try self.writeEscaped(self.opts.math.inline_class);
                    try self.writeStr("\">");
                    try self.writeEscaped(m.literal);
                    try self.writeStr("</");
                    try self.writeStr(self.opts.math.inline_tag);
                    try self.writeByte('>');
                }
            },
            .footnote_reference => |fref| {
                try self.writeStr("<sup class=\"footnote-ref\"><a href=\"#fn-");
                try self.writeEscaped(fref.label);
                try self.writeStr("\" id=\"fnref-");
                try self.writeEscaped(fref.label);
                try self.writeStr("\">");
                if (fref.index > 0) {
                    try self.bw.print("{d}", .{fref.index});
                } else {
                    try self.writeEscaped(fref.label);
                }
                try self.writeStr("</a></sup>");
            },
            .citation => |cit| {
                try self.writeStr("<span class=\"citation\" data-cites=\"");
                for (cit.keys, 0..) |k, i| {
                    if (i > 0) try self.writeByte(' ');
                    try self.writeEscaped(k);
                }
                try self.writeStr("\">[");
                try self.writeEscaped(cit.raw);
                try self.writeStr("]</span>");
            },
            .abbreviation => |ab| {
                try self.writeStr("<abbr title=\"");
                try self.writeEscaped(ab.expansion);
                try self.writeStr("\">");
                try self.writeEscaped(ab.abbr);
                try self.writeStr("</abbr>");
            },
            .emoji => |em| try self.writeStr(em.unicode),
            .wiki_link => |wl| {
                try self.writeStr("<a class=\"wikilink\" href=\"");
                try self.writeUrlEscaped(wl.target);
                try self.writeStr("\">");
                try self.writeEscaped(wl.alias orelse wl.target);
                try self.writeStr("</a>");
            },
            .span => |sp| {
                try self.writeStr("<span");
                try self.writeAttributes(sp.attributes, false);
                try self.writeByte('>');
                try self.renderChildren(node);
                try self.writeStr("</span>");
            },
            .raw_inline => |r| {
                if (r.format == .xml and self.opts.xhtml) {
                    try self.writeRawHtml(r.literal);
                }
            },
            .extension => |ext| {
                switch (self.opts.unknown_extension_policy) {
                    .render_children => {
                        if (node.children.len > 0) {
                            try self.renderChildren(node);
                        } else if (ext.fallback_text.len > 0) {
                            try self.writeEscaped(ext.fallback_text);
                        } else if (ext.raw.len > 0) {
                            try self.writeEscaped(ext.raw);
                        }
                    },
                    .render_raw => {
                        if (ext.raw.len > 0) try self.writeEscaped(ext.raw);
                    },
                    .comment => {
                        try self.writeStr("<!-- extension:");
                        try self.writeEscaped(ext.extension_name);
                        try self.writeByte(':');
                        try self.writeEscaped(ext.kind_name);
                        try self.writeStr(" -->");
                    },
                    .omit => {},
                    .error_on_unknown => return error.UnsupportedNode,
                }
            },
        }
    }

    fn writeOpenTag(self: *HtmlRenderer, tag: []const u8, kind: NodeKind, node: *const Node) RenderError!void {
        try self.writeByte('<');
        try self.writeStr(tag);
        if (self.opts.extra_class_hook) |hook| {
            if (hook(kind, node, self.opts.custom_node_ctx)) |cls| {
                try self.writeStr(" class=\"");
                try self.writeEscaped(cls);
                try self.writeByte('"');
            }
        }
        try self.writeByte('>');
    }

    fn isSafeDiagramAttrKey(key: []const u8) bool {
        if (key.len == 0) return false;
        // Block event handler attributes (on*) and inline style injection.
        if (key.len >= 2 and (key[0] == 'o' or key[0] == 'O') and (key[1] == 'n' or key[1] == 'N')) return false;
        if (std.ascii.eqlIgnoreCase(key, "style")) return false;
        for (key) |c| {
            const ok = (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '-' or c == '_';
            if (!ok) return false;
        }
        return true;
    }

    fn renderDiagramBlock(
        self: *HtmlRenderer,
        node: *const Node,
        cb: node_mod.CodeBlockData,
        dk: node_type.DiagramKind,
    ) RenderError!void {
        if (self.opts.diagrams.custom_renderer) |cr| {
            if (try cr(self.bw.inner, node, self.opts.diagrams.custom_ctx)) return;
        }

        self.diagram_counter += 1;
        const engine = switch (dk) {
            .mermaid => "mermaid",
            .graphviz => "graphviz",
            .plantuml => "plantuml",
            .vega => "vega",
            .vega_lite => "vega-lite",
        };
        const fig_cls = self.opts.diagrams.figure_class;
        const custom_id = cb.findAttribute("id");
        const title = cb.findAttribute("title");
        const desc = cb.findAttribute("description");

        var id_buf: [32]u8 = undefined;
        const default_id = std.fmt.bufPrint(&id_buf, "diagram-{d}", .{self.diagram_counter}) catch "diagram-0";
        const diagram_id = if (custom_id) |cid| if (isSafeDiagramAttrKey(cid)) cid else default_id else default_id;

        try self.writeStr("<figure class=\"");
        try self.writeEscaped(fig_cls);
        try self.writeByte(' ');
        try self.writeEscaped(fig_cls);
        try self.writeByte('-');
        try self.writeStr(engine);
        if (self.opts.diagrams.preserve_attributes) {
            for (cb.attributes) |attr| {
                if (std.mem.eql(u8, attr.key, "class") and attr.value.len > 0) {
                    try self.writeByte(' ');
                    try self.writeEscaped(attr.value);
                }
            }
        }
        try self.writeStr("\" data-diagram-engine=\"");
        try self.writeStr(engine);
        try self.writeStr("\">\n");

        try self.writeStr("  <div class=\"");
        try self.writeEscaped(self.opts.diagrams.container_class_prefix);
        try self.writeStr(engine);
        try self.writeStr("\" data-diagram-id=\"");
        try self.writeEscaped(diagram_id);
        try self.writeStr("\" data-diagram-engine=\"");
        try self.writeStr(engine);
        try self.writeStr("\" role=\"img\" aria-label=\"");
        if (title) |t| {
            try self.writeEscaped(t);
        } else if (dk == .mermaid) {
            try self.writeStr("Mermaid diagram");
        } else {
            try self.writeEscaped(self.opts.diagrams.default_aria_label);
        }
        try self.writeByte('"');

        if (desc != null) {
            try self.writeStr(" aria-describedby=\"");
            try self.writeEscaped(diagram_id);
            try self.writeStr("-desc\"");
        }

        if (self.opts.diagrams.preserve_attributes) {
            for (cb.attributes) |attr| {
                if (!isSafeDiagramAttrKey(attr.key)) {
                    if (self.opts.diagnostics) |diag| {
                        diag.append(.{
                            .severity = .warning,
                            .code = .raw_html_stripped,
                            .message = "blocked unsafe diagram attribute",
                            .span = node.span,
                        }) catch return error.OutOfMemory;
                    }
                    continue;
                }
                if (std.mem.eql(u8, attr.key, "id") or
                    std.mem.eql(u8, attr.key, "class") or
                    std.mem.eql(u8, attr.key, "title") or
                    std.mem.eql(u8, attr.key, "description"))
                {
                    continue;
                }
                if (std.mem.eql(u8, attr.key, "theme") or
                    std.mem.eql(u8, attr.key, "width") or
                    std.mem.eql(u8, attr.key, "height") or
                    std.mem.eql(u8, attr.key, "responsive"))
                {
                    try self.writeStr(" data-");
                    try self.writeStr(attr.key);
                    try self.writeStr("=\"");
                    try self.writeEscaped(attr.value);
                    try self.writeByte('"');
                } else if (std.mem.startsWith(u8, attr.key, "data-")) {
                    try self.writeByte(' ');
                    try self.writeStr(attr.key);
                    try self.writeStr("=\"");
                    try self.writeEscaped(attr.value);
                    try self.writeByte('"');
                }
            }
        }

        try self.writeStr(">\n    <pre class=\"");
        try self.writeEscaped(self.opts.diagrams.source_class);
        try self.writeStr("\"><code");
        if (self.opts.code_blocks.language_classes and cb.language.len > 0) {
            try self.writeStr(" class=\"");
            try self.writeEscaped(self.opts.code_blocks.language_class_prefix);
            try self.writeEscaped(cb.language);
            try self.writeByte('"');
        }
        try self.writeByte('>');
        try self.writeEscaped(cb.literal);
        try self.writeStr("</code></pre>\n  </div>\n");

        if (desc) |d| {
            try self.writeStr("  <p class=\"");
            try self.writeEscaped(fig_cls);
            try self.writeStr("-description\" id=\"");
            try self.writeEscaped(diagram_id);
            try self.writeStr("-desc\">");
            try self.writeEscaped(d);
            try self.writeStr("</p>\n");
        }

        if (self.opts.diagrams.include_figcaption) {
            if (title) |t| {
                try self.writeStr("  <figcaption class=\"");
                try self.writeEscaped(fig_cls);
                try self.writeStr("-caption\">");
                try self.writeEscaped(t);
                try self.writeStr("</figcaption>\n");
            }
        }

        try self.writeStr("</figure>\n");
    }

    fn renderListItem(self: *HtmlRenderer, item: *const Node, tight: bool) RenderError!void {
        const checked_opt = item.payload.list_item.checked;
        try self.writeStr("<li");
        if (checked_opt != null and self.opts.task_lists.enabled) {
            if (self.opts.task_lists.item_class) |ic| {
                try self.writeStr(" class=\"");
                try self.writeEscaped(ic);
                try self.writeByte('"');
            }
        }
        try self.writeByte('>');

        if (item.children.len == 0) {
            try self.writeStr("</li>\n");
            return;
        }

        const first_is_para = (item.children[0].kind() == .paragraph);
        if (!tight or !first_is_para) {
            try self.writeByte('\n');
        }

        for (item.children, 0..) |ch, idx| {
            if (idx == 0 and checked_opt != null and self.opts.task_lists.enabled) {
                const checked = checked_opt.?;
                if (!tight and ch.kind() == .paragraph) {
                    try self.writeStr("<p>");
                    try self.writeCheckbox(checked);
                    try self.writeByte(' ');
                    try self.renderChildren(ch);
                    try self.writeStr("</p>\n");
                } else {
                    try self.writeCheckbox(checked);
                    try self.writeByte(' ');
                    if (ch.kind() == .paragraph) {
                        try self.renderChildren(ch);
                        if (tight and idx + 1 < item.children.len) {
                            try self.writeByte('\n');
                        }
                    } else {
                        try self.renderNode(ch);
                    }
                }
            } else {
                const prev_tight = self.in_tight_list;
                defer self.in_tight_list = prev_tight;
                const is_tight_para = tight and (ch.kind() == .paragraph);
                self.in_tight_list = is_tight_para;
                try self.renderNode(ch);
                if (is_tight_para and idx + 1 < item.children.len) {
                    try self.writeByte('\n');
                }
            }
        }

        try self.writeStr("</li>\n");
    }

    fn writeCheckbox(self: *HtmlRenderer, checked: bool) RenderError!void {
        try self.writeStr("<input");
        if (checked) try self.writeStr(" checked=\"\"");
        if (self.opts.task_lists.disabled_inputs) try self.writeStr(" disabled=\"\"");
        if (self.opts.task_lists.checkbox_class) |cc| {
            try self.writeStr(" class=\"");
            try self.writeEscaped(cc);
            try self.writeByte('"');
        }
        try self.writeStr(" type=\"checkbox\"");
        try self.writeStr(if (self.opts.xhtml) " />" else ">");
    }

    fn renderTableRow(self: *HtmlRenderer, row: *const Node, is_header: bool) RenderError!void {
        try self.writeStr("<tr>\n");
        for (row.children) |cell| {
            const c = cell.payload.table_cell;
            try self.renderTableCell(cell, .{ .alignment = c.alignment, .is_header = is_header });
        }
        try self.writeStr("</tr>\n");
    }

    fn renderTableCell(self: *HtmlRenderer, cell: *const Node, c: node_mod.TableCellData) RenderError!void {
        const tag = if (c.is_header) "th" else "td";
        try self.writeByte('<');
        try self.writeStr(tag);
        if (c.alignment != .none) {
            const align_str = switch (c.alignment) {
                .left => "left",
                .center => "center",
                .right => "right",
                .none => unreachable,
            };
            if (self.opts.tables.use_style_text_align) {
                try self.writeStr(" style=\"text-align: ");
                try self.writeStr(align_str);
                try self.writeStr("\"");
            } else if (self.opts.tables.use_align_attribute) {
                try self.writeStr(" align=\"");
                try self.writeStr(align_str);
                try self.writeByte('"');
            }
        }
        try self.writeByte('>');
        try self.renderChildren(cell);
        try self.writeStr("</");
        try self.writeStr(tag);
        try self.writeStr(">\n");
    }

    fn renderFootnotesSection(self: *HtmlRenderer) RenderError!void {
        try self.writeStr("<section class=\"footnotes\">\n<ol>\n");
        for (self.doc.footnotes) |fn_entry| {
            try self.writeStr("<li id=\"fn-");
            try self.writeEscaped(fn_entry.label);
            try self.writeStr("\">\n");
            try self.renderChildren(fn_entry.node);
            try self.writeStr("</li>\n");
        }
        try self.writeStr("</ol>\n</section>\n");
    }

    fn isGhBoundaryBefore(text: []const u8, i: usize) bool {
        if (i == 0) return true;
        const p = text[i - 1];
        return p == ' ' or p == '\t' or p == '\n' or p == '(' or p == '[' or p == ',';
    }

    fn writeGitHubAnnotatedText(self: *HtmlRenderer, text: []const u8) RenderError!void {
        var plain_start: usize = 0;
        var i: usize = 0;
        while (i < text.len) {
            // 1. Issue / PR number `#123`
            if (self.opts.github.issue_url_prefix) |prefix| {
                if (text[i] == '#' and isGhBoundaryBefore(text, i) and i + 1 < text.len and std.ascii.isDigit(text[i + 1])) {
                    var j = i + 1;
                    while (j < text.len and j - (i + 1) < 10 and std.ascii.isDigit(text[j])) : (j += 1) {}
                    if (j == text.len or (!std.ascii.isAlphanumeric(text[j]) and text[j] != '_')) {
                        if (i > plain_start) try self.writeEscaped(text[plain_start..i]);
                        const num = text[i + 1 .. j];
                        try self.writeStr("<a href=\"");
                        try self.writeUrlEscaped(prefix);
                        try self.writeUrlEscaped(num);
                        try self.writeStr("\">#");
                        try self.writeEscaped(num);
                        try self.writeStr("</a>");
                        i = j;
                        plain_start = i;
                        continue;
                    }
                }
            }

            // 2. `@mention`
            if (self.opts.github.mention_url_prefix) |prefix| {
                if (text[i] == '@' and isGhBoundaryBefore(text, i) and i + 1 < text.len and std.ascii.isAlphanumeric(text[i + 1])) {
                    var j = i + 1;
                    while (j < text.len and j - (i + 1) < 39 and (std.ascii.isAlphanumeric(text[j]) or text[j] == '-')) : (j += 1) {}
                    while (j > i + 1 and text[j - 1] == '-') : (j -= 1) {}
                    if (j > i + 1 and (j == text.len or (!std.ascii.isAlphanumeric(text[j]) and text[j] != '.' and text[j] != '_'))) {
                        if (i > plain_start) try self.writeEscaped(text[plain_start..i]);
                        const user = text[i + 1 .. j];
                        try self.writeStr("<a href=\"");
                        try self.writeUrlEscaped(prefix);
                        try self.writeUrlEscaped(user);
                        try self.writeStr("\">@");
                        try self.writeEscaped(user);
                        try self.writeStr("</a>");
                        i = j;
                        plain_start = i;
                        continue;
                    }
                }
            }

            // 3. Commit SHA (7..40 lowercase hex with at least one digit)
            if (self.opts.github.commit_url_prefix) |prefix| {
                if (isGhBoundaryBefore(text, i) and isLowerHex(text[i])) {
                    var j = i;
                    var has_digit = false;
                    while (j < text.len and isLowerHex(text[j])) : (j += 1) {
                        if (std.ascii.isDigit(text[j])) has_digit = true;
                    }
                    const len = j - i;
                    if (len >= 7 and len <= 40 and has_digit and (j == text.len or (!std.ascii.isAlphanumeric(text[j]) and text[j] != '_'))) {
                        if (i > plain_start) try self.writeEscaped(text[plain_start..i]);
                        const sha = text[i..j];
                        const short_sha = sha[0..@min(sha.len, 7)];
                        try self.writeStr("<a href=\"");
                        try self.writeUrlEscaped(prefix);
                        try self.writeUrlEscaped(sha);
                        try self.writeStr("\"><code>");
                        try self.writeEscaped(short_sha);
                        try self.writeStr("</code></a>");
                        i = j;
                        plain_start = i;
                        continue;
                    }
                }
            }

            i += 1;
        }
        if (plain_start < text.len) {
            try self.writeEscaped(text[plain_start..]);
        }
    }

    fn isLowerHex(c: u8) bool {
        return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'f');
    }
};

test "renderHtml renders CommonMark, GFM, heading IDs, and enforces security defaults" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Hello World\n\n[xss](javascript:alert(1)) & <b>raw</b>", .{});
    defer doc.deinit(allocator);

    // Safe defaults: raw HTML escaped, javascript: rejected
    const safe_html = try renderHtml(allocator, &doc, .{ .heading_ids = .github });
    defer allocator.free(safe_html);
    try std.testing.expect(std.mem.indexOf(u8, safe_html, "<h1 id=\"hello-world\">Hello World</h1>") != null);
    try std.testing.expect(std.mem.indexOf(u8, safe_html, "<a href=\"\">xss</a>") != null);
    try std.testing.expect(std.mem.indexOf(u8, safe_html, "&lt;b&gt;raw&lt;/b&gt;") != null);

    // Spec mode allows raw HTML and arbitrary URLs
    const spec_html = try renderHtml(allocator, &doc, options_mod.commonmarkSpecHtml());
    defer allocator.free(spec_html);
    try std.testing.expect(std.mem.indexOf(u8, spec_html, "<b>raw</b>") != null);
}

test "renderHtml supports GitHub alerts, math, and frontmatter metadata" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const source =
        \\---
        \\title: Math and Alerts
        \\---
        \\
        \\> [!NOTE]
        \\> `markdown.zig` supports GitHub alerts and inline math $x^2 + y^2$.
        \\
        \\$$
        \\E = mc^2
        \\$$
    ;

    const doc = try parser.parse(allocator, source, .{
        .profile = .gfm,
        .extensions = .{
            .frontmatter = true,
            .math = true,
        },
    });
    defer doc.deinit(allocator);

    try std.testing.expectEqualStrings("Math and Alerts", doc.findMetadata("title").?);

    const html = try renderHtml(allocator, &doc, .{});
    defer allocator.free(html);

    try std.testing.expect(std.mem.indexOf(u8, html, "markdown-alert-note") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "x^2 + y^2") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "E = mc^2") != null);
}

test "Mermaid diagrams: parsing, metadata security, HTML, AST, conversions, and formatter idempotency" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");
    const text_renderer = @import("text.zig");
    const json_renderer = @import("json.zig");
    const xml_renderer = @import("xml.zig");
    const fmt_renderer = @import("markdown_fmt.zig");

    const source =
        \\# Diagrams
        \\
        \\```mermaid {#flow-1 .wide title="User <Flow>" description="Auth flow" theme="dark" onclick="alert(1)" style="color:red"}
        \\flowchart TD
        \\    A[Start] --> B[End]
        \\```
        \\
        \\> ~~~mermaid
        \\> sequenceDiagram
        \\>     A->>B: Hello 世界
        \\> ~~~
    ;

    const doc = try parser.parse(allocator, source, .{
        .extensions = .{ .diagrams = true },
    });
    defer doc.deinit(allocator);

    // AST extraction
    const diagrams = try traversal.extractDiagrams(allocator, &doc);
    defer traversal.freeExtractedDiagrams(allocator, diagrams);
    try std.testing.expectEqual(@as(usize, 2), diagrams.len);
    try std.testing.expectEqual(@import("../ast/node_type.zig").DiagramKind.mermaid, diagrams[0].kind);
    try std.testing.expectEqualStrings("flow-1", diagrams[0].id.?);
    try std.testing.expectEqualStrings("User <Flow>", diagrams[0].title.?);
    try std.testing.expect(std.mem.indexOf(u8, diagrams[1].source, "Hello 世界") != null);

    // HTML rendering + security (blocks onclick/style, escapes title, unique IDs, accessible markup)
    var diags = try errors.DiagnosticList.init(allocator, .{});
    defer diags.deinit();
    const html = try renderHtml(allocator, &doc, .{
        .diagnostics = &diags,
    });
    defer allocator.free(html);

    try std.testing.expect(std.mem.indexOf(u8, html, "<figure class=\"markdown-diagram markdown-diagram-mermaid wide\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "data-diagram-id=\"flow-1\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "data-diagram-id=\"diagram-2\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "data-theme=\"dark\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "aria-label=\"User &lt;Flow&gt;\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "aria-describedby=\"flow-1-desc\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<figcaption class=\"markdown-diagram-caption\">User &lt;Flow&gt;</figcaption>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "onclick=") == null);
    try std.testing.expect(std.mem.indexOf(u8, html, "style=") == null);
    try std.testing.expect(diags.items().len >= 2);

    // Plain text modes
    const plain_placeholder = try text_renderer.renderText(allocator, &doc, .{ .diagram_mode = .placeholder });
    defer allocator.free(plain_placeholder);
    try std.testing.expect(std.mem.indexOf(u8, plain_placeholder, "[Diagram (mermaid): User <Flow>]") != null);
    try std.testing.expect(std.mem.indexOf(u8, plain_placeholder, "[Diagram: mermaid]") != null);

    const plain_omit = try text_renderer.renderText(allocator, &doc, .{ .diagram_mode = .omit });
    defer allocator.free(plain_omit);
    try std.testing.expect(std.mem.indexOf(u8, plain_omit, "flowchart TD") == null);

    // JSON & XML
    const json_out = try json_renderer.renderJson(allocator, &doc, .{});
    defer allocator.free(json_out);
    try std.testing.expect(std.mem.indexOf(u8, json_out, "\"diagram_kind\":\"mermaid\"") != null);

    const xml_out = try xml_renderer.renderXml(allocator, &doc, .{ .schema = .semantic });
    defer allocator.free(xml_out);
    try std.testing.expect(std.mem.indexOf(u8, xml_out, "diagram_kind=\"mermaid\"") != null);

    // Formatter idempotency
    const fmt1 = try fmt_renderer.renderMarkdown(allocator, &doc, .{});
    defer allocator.free(fmt1);
    const doc2 = try parser.parse(allocator, fmt1, .{ .extensions = .{ .diagrams = true } });
    defer doc2.deinit(allocator);
    const fmt2 = try fmt_renderer.renderMarkdown(allocator, &doc2, .{});
    defer allocator.free(fmt2);
    try std.testing.expectEqualStrings(fmt1, fmt2);
    try std.testing.expect(std.mem.indexOf(u8, fmt1, "flowchart TD") != null);
}
