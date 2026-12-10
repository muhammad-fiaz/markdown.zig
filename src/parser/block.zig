//! CommonMark 0.31.2, GFM 0.29-gfm, built-in, and custom block Markdown parser.

const std = @import("std");
const errors = @import("../errors.zig");
const source_mod = @import("../source.zig");
const limits_mod = @import("../limits.zig");
const config_mod = @import("../config.zig");
const node_mod = @import("../ast/node.zig");
const node_type = @import("../ast/node_type.zig");
const document_mod = @import("../ast/document.zig");
const unicode = @import("../utilities/unicode.zig");
const text_util = @import("../utilities/text.zig");
const whitespace = @import("whitespace.zig");
const escapes = @import("escapes.zig");
const reference = @import("reference.zig");
const inline_parser = @import("inline.zig");
const ext_ctx = @import("../extensions/context.zig");
const ext_mod = @import("../extensions/extension.zig");
const tables_ext = @import("../extensions/tables.zig");
const task_list_ext = @import("../extensions/task_list.zig");
const footnotes_ext = @import("../extensions/footnotes.zig");
const builtin_ext = @import("../extensions/builtin.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const LinkReference = document_mod.LinkReference;
pub const SourceSpan = source_mod.SourceSpan;
pub const SourcePosition = source_mod.SourcePosition;
pub const ParseError = errors.ParseError;
pub const EffectiveConfig = config_mod.EffectiveConfig;

const BuilderKind = enum {
    document,
    paragraph,
    heading,
    thematic_break,
    block_quote,
    list,
    list_item,
    indented_code_block,
    fenced_code_block,
    html_block,
    table,
    footnote_def,
    definition_list,
    definition_term,
    definition_desc,
    admonition,
    custom_container,
    math_block,
    frontmatter,
    raw_block,
    toc,
    custom_block,

    fn isContainer(self: BuilderKind) bool {
        return switch (self) {
            .document,
            .block_quote,
            .list,
            .list_item,
            .footnote_def,
            .definition_list,
            .definition_term,
            .definition_desc,
            .admonition,
            .custom_container,
            => true,
            else => false,
        };
    }
};

const BlockBuilder = struct {
    kind: BuilderKind,
    ast_node: *Node,
    parent: ?*BlockBuilder = null,
    children: std.ArrayList(*BlockBuilder) = .empty,
    open: bool = true,
    last_line_blank: bool = false,
    ends_with_blank_between_children: bool = false,
    string_content: std.Io.Writer.Allocating,
    line_count: usize = 0,

    // Block-specific metadata
    fence_char: u8 = 0,
    fence_len: usize = 0,
    fence_indent: usize = 0,
    code_info: []const u8 = "",
    raw_tex_env: []const u8 = "",
    html_block_type: u8 = 0,

    list_type: node_type.ListType = .bullet,
    list_delimiter: node_type.ListDelimiter = .dash,
    list_bullet: u8 = '-',
    list_start: u32 = 1,
    list_tight: bool = true,
    list_content_offset: usize = 0,
    started_with_blank_line: bool = false,

    table_alignments: []const node_type.TableAlign = &.{},
    table_rows: std.ArrayList([][]u8) = .empty,

    // Custom extension state
    custom_ext: ?*const ext_mod.Extension = null,
    custom_state: ?*anyopaque = null,
    custom_accepts_children: bool = false,
    custom_collects_raw: bool = false,

    start_pos: SourcePosition = .{},
    end_pos: SourcePosition = .{},
};

pub const BlockParser = struct {
    doc: *Document,
    cfg: EffectiveConfig,
    temp_alloc: std.mem.Allocator,
    backing_alloc: std.mem.Allocator,
    tracker: *limits_mod.LimitTracker,
    diagnostics: *std.ArrayList(errors.Diagnostic),
    cleanups: *std.ArrayList(document_mod.ExtensionCleanup),

    root: *BlockBuilder,
    tip: *BlockBuilder,
    all_builders: std.ArrayList(*BlockBuilder) = .empty,

    link_refs_map: std.StringHashMapUnmanaged(LinkReference) = .empty,
    link_refs_list: std.ArrayList(LinkReference) = .empty,
    footnotes_list: std.ArrayList(document_mod.FootnoteEntry) = .empty,
    abbrs_list: std.ArrayList(document_mod.AbbreviationEntry) = .empty,
    metadata_list: std.ArrayList(document_mod.MetadataEntry) = .empty,

    full_source: []const u8,
    current_line_num: usize = 0,
    current_line_start: usize = 0,
    current_line_end: usize = 0,

    pub fn init(
        doc: *Document,
        cfg: EffectiveConfig,
        temp_alloc: std.mem.Allocator,
        backing_alloc: std.mem.Allocator,
        tracker: *limits_mod.LimitTracker,
        diagnostics: *std.ArrayList(errors.Diagnostic),
        cleanups: *std.ArrayList(document_mod.ExtensionCleanup),
        full_source: []const u8,
    ) ParseError!BlockParser {
        try tracker.recordNode();
        const root_b = try temp_alloc.create(BlockBuilder);
        root_b.* = .{
            .kind = .document,
            .ast_node = doc.root,
            .string_content = .init(temp_alloc),
            .start_pos = .{ .byte_offset = 0, .line = 1, .column = 1 },
        };
        var all: std.ArrayList(*BlockBuilder) = .empty;
        try all.append(temp_alloc, root_b);
        return .{
            .doc = doc,
            .cfg = cfg,
            .temp_alloc = temp_alloc,
            .backing_alloc = backing_alloc,
            .tracker = tracker,
            .diagnostics = diagnostics,
            .cleanups = cleanups,
            .root = root_b,
            .tip = root_b,
            .all_builders = all,
            .full_source = full_source,
        };
    }

    pub fn deinit(self: *BlockParser) void {
        for (self.all_builders.items) |b| {
            b.children.deinit(self.temp_alloc);
            b.string_content.deinit();
            for (b.table_rows.items) |row| {
                for (row) |cell| self.temp_alloc.free(cell);
                self.temp_alloc.free(row);
            }
            b.table_rows.deinit(self.temp_alloc);
        }
        self.all_builders.deinit(self.temp_alloc);
        self.link_refs_map.deinit(self.temp_alloc);
        self.link_refs_list.deinit(self.temp_alloc);
        self.footnotes_list.deinit(self.temp_alloc);
        self.abbrs_list.deinit(self.temp_alloc);
        self.metadata_list.deinit(self.temp_alloc);
    }

    fn makeSpan(self: *const BlockParser, b: *const BlockBuilder) SourceSpan {
        if (!self.cfg.ast.track_source_positions) return .{};
        return .{ .start = b.start_pos, .end = b.end_pos };
    }

    fn currentSpan(self: *const BlockParser, col: usize) SourceSpan {
        if (!self.cfg.ast.track_source_positions) return .{};
        return .{
            .start = .{
                .byte_offset = self.current_line_start,
                .line = self.current_line_num,
                .column = col + 1,
            },
            .end = .{
                .byte_offset = self.current_line_end,
                .line = self.current_line_num,
                .column = col + 1,
            },
        };
    }

    fn lastChild(b: *const BlockBuilder) ?*BlockBuilder {
        if (b.children.items.len == 0) return null;
        return b.children.items[b.children.items.len - 1];
    }

    fn builderDepth(b: *const BlockBuilder) usize {
        var d: usize = 0;
        var cur = b.parent;
        while (cur) |p| : (cur = p.parent) d += 1;
        return d;
    }

    fn addChildBuilder(
        self: *BlockParser,
        parent: *BlockBuilder,
        kind: BuilderKind,
        payload: node_mod.NodePayload,
        col: usize,
    ) ParseError!*BlockBuilder {
        if (builderDepth(parent) + 1 > self.cfg.limits.max_nesting_depth) {
            return error.NestingDepthExceeded;
        }
        try self.tracker.recordNode();
        const ast_n = try self.doc.createNode(payload, self.currentSpan(col));
        return try self.attachExistingNode(parent, kind, ast_n, col);
    }

    fn attachExistingNode(
        self: *BlockParser,
        parent: *BlockBuilder,
        kind: BuilderKind,
        ast_n: *Node,
        col: usize,
    ) ParseError!*BlockBuilder {
        if (builderDepth(parent) + 1 > self.cfg.limits.max_nesting_depth) {
            return error.NestingDepthExceeded;
        }
        const b = try self.temp_alloc.create(BlockBuilder);
        b.* = .{
            .kind = kind,
            .ast_node = ast_n,
            .parent = parent,
            .string_content = .init(self.temp_alloc),
            .start_pos = .{
                .byte_offset = self.current_line_start,
                .line = self.current_line_num,
                .column = col + 1,
            },
            .end_pos = .{
                .byte_offset = self.current_line_end,
                .line = self.current_line_num,
                .column = col + 1,
            },
        };
        try self.all_builders.append(self.temp_alloc, b);
        try parent.children.append(self.temp_alloc, b);
        self.tip = b;
        return b;
    }

    fn isContainerBuilder(b: *const BlockBuilder) bool {
        if (b.kind == .custom_block) return b.custom_accepts_children;
        return b.kind.isContainer();
    }

    fn endsWithBlankLine(b: ?*const BlockBuilder) bool {
        var cur = b;
        while (cur) |blk| {
            if (blk.last_line_blank) return true;
            if (blk.kind == .list or blk.kind == .list_item) {
                cur = lastChild(blk);
            } else {
                break;
            }
        }
        return false;
    }

    fn extractLinkReferencesFromParagraph(self: *BlockParser, b: *BlockBuilder) ParseError!void {
        var content = b.string_content.writer.buffered();
        var consumed_total: usize = 0;
        while (consumed_total < content.len) {
            const rem = content[consumed_total..];
            const parsed = (try reference.parseReferenceDefinition(self.temp_alloc, rem)) orelse break;
            defer {
                self.temp_alloc.free(parsed.normalized_label);
                self.temp_alloc.free(parsed.url);
                if (parsed.title) |t| self.temp_alloc.free(t);
            }

            try self.tracker.recordReference();
            const doc_norm = try self.doc.dupeString(parsed.normalized_label);
            const doc_raw = try self.doc.dupeString(parsed.raw_label);
            const doc_url = try self.doc.dupeString(parsed.url);
            const doc_title: ?[]const u8 = if (parsed.title) |t| try self.doc.dupeString(t) else null;

            const ref_entry = LinkReference{
                .normalized_label = doc_norm,
                .raw_label = doc_raw,
                .url = doc_url,
                .title = doc_title,
                .span = self.makeSpan(b),
            };
            if (!self.link_refs_map.contains(doc_norm)) {
                try self.link_refs_map.put(self.temp_alloc, doc_norm, ref_entry);
                try self.link_refs_list.append(self.temp_alloc, ref_entry);
            } else if (self.cfg.diagnostics.enabled and self.cfg.diagnostics.warn_on_duplicate_references) {
                try self.diagnostics.append(self.temp_alloc, .{
                    .severity = .warning,
                    .code = .link_reference_redefined,
                    .message = try self.doc.dupeString("duplicate link reference definition ignored"),
                    .span = self.makeSpan(b),
                });
            }
            consumed_total += parsed.consumed_bytes;
        }
        if (consumed_total > 0) {
            const remaining = try self.temp_alloc.dupe(u8, content[consumed_total..]);
            defer self.temp_alloc.free(remaining);
            b.string_content.clearRetainingCapacity();
            b.string_content.writer.writeAll(remaining) catch return error.OutOfMemory;
        }
    }

    fn finalizeBlock(self: *BlockParser, b: *BlockBuilder) ParseError!void {
        if (!b.open) return;
        b.open = false;
        b.end_pos = .{
            .byte_offset = self.current_line_start,
            .line = self.current_line_num,
            .column = 1,
        };
        if (self.cfg.ast.track_source_positions) {
            b.ast_node.span = self.makeSpan(b);
        }

        switch (b.kind) {
            .paragraph => {
                try self.extractLinkReferencesFromParagraph(b);
                const raw = b.string_content.writer.buffered();
                const trimmed = trimTrailingSpacesNewlines(raw);
                if (trimmed.len == 0) {
                    // Paragraph only contained link reference definitions!
                    if (b.parent) |p| {
                        // If preceded by a blank line inside a list_item, preserve looseness per CommonMark Example 297!
                        if (p.kind == .list_item and p.children.items.len >= 2) {
                            const idx = p.children.items.len - 1;
                            if (p.children.items[idx] == b and endsWithBlankLine(p.children.items[idx - 1])) {
                                p.ends_with_blank_between_children = true;
                            }
                        }
                        for (p.children.items, 0..) |ch, idx| {
                            if (ch == b) {
                                _ = p.children.orderedRemove(idx);
                                break;
                            }
                        }
                    }
                    b.string_content.clearRetainingCapacity();
                    if (b.parent) |p| {
                        if (self.tip == b) self.tip = p;
                    }
                    return;
                }
            },
            .indented_code_block => {
                // Strip trailing blank lines from indented code blocks per CommonMark 4.4
                const raw = b.string_content.writer.buffered();
                var end = raw.len;
                while (end > 0) {
                    var line_start = end;
                    if (line_start > 0 and raw[line_start - 1] == '\n') line_start -= 1;
                    while (line_start > 0 and raw[line_start - 1] != '\n') : (line_start -= 1) {}
                    var only_ws = true;
                    for (raw[line_start..end]) |ch| {
                        if (ch != ' ' and ch != '\t' and ch != '\n') {
                            only_ws = false;
                            break;
                        }
                    }
                    if (!only_ws) break;
                    end = line_start;
                }
                const lit = if (end > 0) blk: {
                    if (raw[end - 1] == '\n') break :blk try self.doc.dupeString(raw[0..end]);
                    var buf = try self.doc.nodeAllocator().alloc(u8, end + 1);
                    @memcpy(buf[0..end], raw[0..end]);
                    buf[end] = '\n';
                    break :blk buf;
                } else "";
                b.ast_node.payload.code_block.literal = lit;
            },
            .fenced_code_block => {
                const raw = b.string_content.writer.buffered();
                b.ast_node.payload.code_block.literal = try self.doc.dupeString(raw);
            },
            .html_block => {
                const raw = b.string_content.writer.buffered();
                // CommonMark expects no trailing extra newline mismatch; raw lines already include '\n' except optional EOF
                var clean = raw;
                if (clean.len > 0 and clean[clean.len - 1] == '\n') {
                    clean = clean[0 .. clean.len - 1];
                }
                b.ast_node.payload.html_block.literal = try self.doc.dupeString(clean);
            },
            .math_block => {
                const raw = text_util.trimWhitespace(b.string_content.writer.buffered());
                b.ast_node.payload.math_block.literal = try self.doc.dupeString(raw);
            },
            .raw_block => {
                const raw = trimTrailingSpacesNewlines(b.string_content.writer.buffered());
                b.ast_node.payload.raw_block.literal = try self.doc.dupeString(raw);
            },
            .block_quote => {
                if (self.cfg.gfm_alerts and b.children.items.len > 0) {
                    const first = b.children.items[0];
                    if (first.kind == .paragraph) {
                        const raw = first.string_content.writer.buffered();
                        const nl = std.mem.indexOfScalar(u8, raw, '\n') orelse raw.len;
                        if (builtin_ext.matchGitHubAlert(raw[0..nl])) |alert_kind| {
                            b.ast_node.payload.block_quote.alert_kind = alert_kind;
                            const rem = if (nl < raw.len) raw[nl + 1 ..] else "";
                            const rem_duped = try self.temp_alloc.dupe(u8, rem);
                            defer self.temp_alloc.free(rem_duped);
                            first.string_content.clearRetainingCapacity();
                            first.string_content.writer.writeAll(rem_duped) catch return error.OutOfMemory;
                            if (text_util.trimWhitespace(rem_duped).len == 0) {
                                _ = b.children.orderedRemove(0);
                            }
                        }
                    }
                }
            },
            .list => {
                var tight = b.list_tight;
                var i: usize = 0;
                while (i < b.children.items.len) : (i += 1) {
                    const item = b.children.items[i];
                    if (item.ends_with_blank_between_children) {
                        tight = false;
                        break;
                    }
                    // Check blank lines between direct blocks inside this list_item
                    var j: usize = 0;
                    while (j + 1 < item.children.items.len) : (j += 1) {
                        if (endsWithBlankLine(item.children.items[j])) {
                            tight = false;
                            break;
                        }
                    }
                    if (!tight) break;
                }
                b.ast_node.payload.list.tight = tight;
            },
            .custom_block => {
                if (b.custom_ext) |ext| {
                    if (ext.block_parser) |bp| {
                        if (bp.finalize_block) |fin| {
                            try self.tracker.enterExtension();
                            defer self.tracker.leaveExtension();
                            var ctx = ext_ctx.BlockParseContext{
                                .doc = self.doc,
                                .temp_allocator = self.temp_alloc,
                                .backing_allocator = self.backing_alloc,
                                .tracker = self.tracker,
                                .diagnostics = self.diagnostics,
                                .cleanups = self.cleanups,
                                .extension_data = ext.user_data,
                                .extension_name = ext.name,
                            };
                            try fin(&ctx, b.ast_node, b.custom_state, b.string_content.writer.buffered());
                        }
                    }
                }
            },
            else => {},
        }

        if (b.parent) |p| {
            self.tip = p;
        }
    }

    fn closeUnmatchedBlocks(self: *BlockParser, target: *BlockBuilder, closed_any: *bool) ParseError!void {
        if (closed_any.*) return;
        closed_any.* = true;
        while (self.tip != target) {
            const prev = self.tip;
            try self.finalizeBlock(prev);
            if (prev.parent) |p| {
                self.tip = p;
            } else break;
        }
    }

    fn closePendingLists(self: *BlockParser, container: **BlockBuilder) ParseError!void {
        while (container.*.kind == .list or container.*.kind == .definition_list) {
            try self.finalizeBlock(container.*);
            container.* = container.*.parent.?;
        }
    }

    /// Parses the entire `self.full_source` into the Document AST (Phase 1 + Phase 2).
    pub fn parseAll(self: *BlockParser) ParseError!void {
        var line_cursor: usize = 0;
        var line_num: usize = 0;

        // Optional Frontmatter at line 1 before line loop
        if (self.cfg.frontmatter) {
            if (try self.tryConsumeFrontmatter(&line_cursor, &line_num)) {
                // Frontmatter consumed; line_cursor and line_num updated
            }
        }

        while (text_util.nextLine(self.full_source, &line_cursor)) |line_info| {
            try self.tracker.recordStep();
            line_num += 1;
            self.current_line_num = line_num;
            self.current_line_start = line_info.start_offset;
            self.current_line_end = line_info.end_offset;
            try self.incorporateLine(line_info.content);
        }

        // Close all remaining open blocks back up to root
        self.current_line_start = self.full_source.len;
        self.current_line_end = self.full_source.len;
        var dummy = false;
        try self.closeUnmatchedBlocks(self.root, &dummy);
        self.root.open = false;

        // Save document-level collections before inline materialization
        if (self.cfg.ast.retain_reference_definitions) {
            self.doc.link_references = try self.doc.nodeAllocator().dupe(LinkReference, self.link_refs_list.items);
        }
        self.doc.footnotes = try self.doc.nodeAllocator().dupe(document_mod.FootnoteEntry, self.footnotes_list.items);
        self.doc.abbreviations = try self.doc.nodeAllocator().dupe(document_mod.AbbreviationEntry, self.abbrs_list.items);
        self.doc.metadata = try self.doc.nodeAllocator().dupe(document_mod.MetadataEntry, self.metadata_list.items);

        // Materialize AST children slices & run Phase 2 inline parsing
        const inline_env = inline_parser.InlineParserEnv.init(
            self.doc,
            self.cfg,
            self.temp_alloc,
            self.backing_alloc,
            self.tracker,
            self.diagnostics,
            self.cleanups,
            &self.link_refs_map,
        );
        try self.materializeTree(self.root, &inline_env);
    }

    fn materializeTree(
        self: *BlockParser,
        b: *BlockBuilder,
        inline_env: *const inline_parser.InlineParserEnv,
    ) ParseError!void {
        if (b.children.items.len > 0) {
            var child_nodes = try self.doc.nodeAllocator().alloc(*Node, b.children.items.len);
            for (b.children.items, 0..) |cb, i| {
                try self.materializeTree(cb, inline_env);
                child_nodes[i] = cb.ast_node;
            }
            b.ast_node.children = child_nodes;
        }

        switch (b.kind) {
            .paragraph, .heading, .definition_term => {
                const raw = b.string_content.writer.buffered();
                var text_slice = trimTrailingSpacesNewlines(raw);
                if (b.kind == .heading) {
                    text_slice = text_util.trimAsciiSpacesTabs(text_slice);
                }
                const inlines = try inline_parser.parseInlines(inline_env, text_slice, self.makeSpan(b));
                b.ast_node.children = inlines;
            },
            .list_item => {
                if (self.cfg.gfm_task_lists and b.children.items.len > 0) {
                    const first = b.children.items[0];
                    if (first.kind == .paragraph) {
                        const raw = first.string_content.writer.buffered();
                        if (task_list_ext.matchTaskMarker(raw)) |tm| {
                            b.ast_node.payload.list_item.checked = tm.checked;
                            // Re-parse first paragraph inlines with marker stripped!
                            const stripped = trimTrailingSpacesNewlines(raw[tm.prefix_len..]);
                            first.ast_node.children = try inline_parser.parseInlines(inline_env, stripped, self.makeSpan(first));
                        }
                    }
                }
            },
            .table => {
                // Build header row + body rows
                var row_nodes: std.ArrayList(*Node) = .empty;
                defer row_nodes.deinit(self.temp_alloc);

                const col_count = b.table_alignments.len;
                for (b.table_rows.items, 0..) |row_cells, row_idx| {
                    const is_header = (row_idx == 0);
                    try self.tracker.recordNode();
                    const row_node = try self.doc.createNode(.{
                        .table_row = .{ .is_header = is_header },
                    }, self.makeSpan(b));

                    var cell_nodes = try self.doc.nodeAllocator().alloc(*Node, col_count);
                    var c: usize = 0;
                    while (c < col_count) : (c += 1) {
                        const cell_raw = if (c < row_cells.len) row_cells[c] else "";
                        try self.tracker.recordNode();
                        const cell_node = try self.doc.createNode(.{
                            .table_cell = .{
                                .alignment = b.table_alignments[c],
                                .is_header = is_header,
                            },
                        }, self.makeSpan(b));
                        cell_node.children = try inline_parser.parseInlines(inline_env, cell_raw, self.makeSpan(b));
                        cell_nodes[c] = cell_node;
                    }
                    row_node.children = cell_nodes;
                    try row_nodes.append(self.temp_alloc, row_node);
                }
                try self.doc.setChildren(b.ast_node, row_nodes.items);
            },
            else => {},
        }
    }

    fn tryConsumeFrontmatter(self: *BlockParser, cursor: *usize, line_num: *usize) ParseError!bool {
        var probe_cursor: usize = 0;
        const first_line = text_util.nextLine(self.full_source, &probe_cursor) orelse return false;
        const trimmed = text_util.trimAsciiSpacesTabs(first_line.content);

        // YAML (`---`) or TOML (`+++`) frontmatter
        if (std.mem.eql(u8, trimmed, "---") or std.mem.eql(u8, trimmed, "+++")) {
            const is_toml = trimmed[0] == '+';
            const content_start = probe_cursor;
            var cur_line: usize = 1;
            while (text_util.nextLine(self.full_source, &probe_cursor)) |line| {
                cur_line += 1;
                const lt = text_util.trimAsciiSpacesTabs(line.content);
                const closes = if (is_toml)
                    std.mem.eql(u8, lt, "+++")
                else
                    (std.mem.eql(u8, lt, "---") or std.mem.eql(u8, lt, "..."));
                if (closes) {
                    const raw_fm = self.full_source[content_start..line.start_offset];
                    const fmt: node_type.FrontmatterFormat = if (is_toml) .toml else .yaml;
                    const doc_raw = try self.doc.dupeString(raw_fm);

                    const fm_node = try self.doc.createNode(.{
                        .frontmatter = .{ .format = fmt, .raw = doc_raw },
                    }, .{
                        .start = .{ .byte_offset = 0, .line = 1, .column = 1 },
                        .end = .{ .byte_offset = line.end_offset, .line = cur_line, .column = 1 },
                    });
                    const fb = try self.attachExistingNode(self.root, .frontmatter, fm_node, 0);
                    fb.open = false;
                    self.tip = self.root;

                    const entries = try builtin_ext.parseFrontmatterMetadata(self.doc.nodeAllocator(), doc_raw, fmt);
                    try self.metadata_list.appendSlice(self.temp_alloc, entries);

                    cursor.* = probe_cursor;
                    line_num.* = cur_line;
                    return true;
                }
            }
            return false;
        }

        // MultiMarkdown metadata header (`Key: Value` starting on line 1 until blank line)
        if (self.cfg.profile == .multimarkdown and isMmdMetaLine(first_line.content)) {
            var last_end = first_line.end_offset;
            var cur_line: usize = 1;
            while (text_util.nextLine(self.full_source, &probe_cursor)) |line| {
                const lt = text_util.trimAsciiSpacesTabs(line.content);
                if (lt.len == 0) {
                    last_end = line.end_offset;
                    cur_line += 1;
                    break;
                }
                if (!isMmdMetaLine(line.content) and line.content[0] != ' ' and line.content[0] != '\t') break;
                last_end = line.end_offset;
                cur_line += 1;
            }
            const raw_mmd = self.full_source[0..last_end];
            const doc_raw = try self.doc.dupeString(raw_mmd);
            const fm_node = try self.doc.createNode(.{
                .frontmatter = .{ .format = .multimarkdown, .raw = doc_raw },
            }, .{});
            const fb = try self.attachExistingNode(self.root, .frontmatter, fm_node, 0);
            fb.open = false;
            self.tip = self.root;

            const entries = try builtin_ext.parseFrontmatterMetadata(self.doc.nodeAllocator(), doc_raw, .multimarkdown);
            try self.metadata_list.appendSlice(self.temp_alloc, entries);

            cursor.* = last_end;
            line_num.* = cur_line;
            return true;
        }

        return false;
    }

    fn isMmdMetaLine(line: []const u8) bool {
        if (line.len == 0 or !std.ascii.isAlphabetic(line[0])) return false;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return false;
        if (colon == 0) return false;
        for (line[0..colon]) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '-' and c != ' ') return false;
        }
        return true;
    }

    fn tryCustomBlocksPhase(
        self: *BlockParser,
        phase: ext_mod.BlockHookPhase,
        container_ptr: **BlockBuilder,
        cursor: *whitespace.LineCursor,
        all_containers_matched: bool,
        closed_any: *bool,
    ) ParseError!bool {
        const reg = self.cfg.registry orelse return false;
        const ind = cursor.peekIndent();
        const block_line = ext_ctx.BlockLine{
            .raw = cursor.line,
            .column = cursor.column,
            .offset = cursor.offset,
            .indent = ind.indent,
            .first_nonspace = ind.first_nonspace,
            .blank = ind.blank,
            .interrupts_paragraph = (self.tip.kind == .paragraph and all_containers_matched),
            .line_number = self.current_line_num,
            .line_start_byte = self.current_line_start,
        };

        for (reg.items()) |*entry| {
            if (!entry.enabled) continue;
            const bp = entry.extension.block_parser orelse continue;
            if (bp.phase != phase) continue;

            try self.tracker.enterExtension();
            defer self.tracker.leaveExtension();

            var ctx = ext_ctx.BlockParseContext{
                .doc = self.doc,
                .temp_allocator = self.temp_alloc,
                .backing_allocator = self.backing_alloc,
                .tracker = self.tracker,
                .diagnostics = self.diagnostics,
                .cleanups = self.cleanups,
                .extension_data = entry.extension.user_data,
                .extension_name = entry.extension.name,
            };
            const res = try bp.try_start(&ctx, block_line);
            switch (res) {
                .no_match => continue,
                .leaf => |leaf_res| {
                    try self.closeUnmatchedBlocks(container_ptr.*, closed_any);
                    try self.closePendingLists(container_ptr);
                    const b = try self.attachExistingNode(container_ptr.*, .custom_block, leaf_res.node, cursor.column);
                    b.custom_ext = &entry.extension;
                    try self.finalizeBlock(b);
                    return true;
                },
                .open => |open_res| {
                    try self.closeUnmatchedBlocks(container_ptr.*, closed_any);
                    try self.closePendingLists(container_ptr);
                    const b = try self.attachExistingNode(container_ptr.*, .custom_block, open_res.node, cursor.column);
                    b.custom_ext = &entry.extension;
                    b.custom_state = open_res.state;
                    b.custom_accepts_children = open_res.accepts_children;
                    b.custom_collects_raw = open_res.collects_raw_lines;
                    b.list_content_offset = open_res.content_offset;
                    return true;
                },
            }
        }
        return false;
    }

    fn incorporateLine(self: *BlockParser, line_raw: []const u8) ParseError!void {
        var cursor = whitespace.LineCursor.init(line_raw, self.cfg.tab_width);
        const oldtip = self.tip;

        // Phase A: Walk down open container blocks matching prefixes
        var container = self.root;
        var consumed_by_closer = false;
        while (lastChild(container)) |child| {
            if (!child.open) break;
            const ind = cursor.peekIndent();
            switch (child.kind) {
                .list, .definition_list => {
                    container = child;
                },
                .block_quote => {
                    if (!ind.blank and ind.indent <= 3 and line_raw[ind.first_nonspace] == '>') {
                        cursor.advanceToFirstNonspace();
                        cursor.advanceOffset(1, false);
                        if (cursor.offset < line_raw.len and (line_raw[cursor.offset] == ' ' or line_raw[cursor.offset] == '\t')) {
                            cursor.advanceColumns(1);
                        }
                        container = child;
                    } else {
                        break;
                    }
                },
                .list_item => {
                    if (ind.blank) {
                        if (child.children.items.len == 0) {
                            break;
                        }
                        cursor.advanceToFirstNonspace();
                        container = child;
                    } else if (ind.indent >= child.list_content_offset) {
                        cursor.advanceColumns(child.list_content_offset);
                        container = child;
                    } else {
                        break;
                    }
                },
                .footnote_def => {
                    if (ind.blank) {
                        if (child.children.items.len == 0) break;
                        cursor.advanceToFirstNonspace();
                        container = child;
                    } else if (ind.indent >= 4) {
                        cursor.advanceColumns(4);
                        container = child;
                    } else {
                        break;
                    }
                },
                .definition_desc => {
                    if (ind.blank) {
                        if (child.children.items.len == 0) break;
                        cursor.advanceToFirstNonspace();
                        container = child;
                    } else if (ind.indent >= child.list_content_offset) {
                        cursor.advanceColumns(child.list_content_offset);
                        container = child;
                    } else {
                        break;
                    }
                },
                .admonition => {
                    if (ind.blank) {
                        cursor.advanceToFirstNonspace();
                        container = child;
                    } else if (ind.indent >= 4) {
                        cursor.advanceColumns(4);
                        container = child;
                    } else {
                        break;
                    }
                },
                .custom_container => {
                    if (!ind.blank and ind.indent <= 3 and isClosingColonFence(line_raw[ind.first_nonspace..], child.fence_len)) {
                        var dummy = false;
                        try self.closeUnmatchedBlocks(child, &dummy);
                        try self.finalizeBlock(child);
                        consumed_by_closer = true;
                        break;
                    }
                    container = child;
                },
                .custom_block => {
                    if (!child.custom_accepts_children) break;
                    if (child.custom_ext) |ext| {
                        if (ext.block_parser) |bp| {
                            if (bp.continue_block) |cont| {
                                try self.tracker.enterExtension();
                                defer self.tracker.leaveExtension();
                                var ctx = ext_ctx.BlockParseContext{
                                    .doc = self.doc,
                                    .temp_allocator = self.temp_alloc,
                                    .backing_allocator = self.backing_alloc,
                                    .tracker = self.tracker,
                                    .diagnostics = self.diagnostics,
                                    .cleanups = self.cleanups,
                                    .extension_data = ext.user_data,
                                    .extension_name = ext.name,
                                };
                                const block_line = ext_ctx.BlockLine{
                                    .raw = line_raw,
                                    .column = cursor.column,
                                    .offset = cursor.offset,
                                    .indent = ind.indent,
                                    .first_nonspace = ind.first_nonspace,
                                    .blank = ind.blank,
                                    .interrupts_paragraph = false,
                                    .line_number = self.current_line_num,
                                    .line_start_byte = self.current_line_start,
                                };
                                switch (try cont(&ctx, child.ast_node, child.custom_state, block_line)) {
                                    .@"continue" => {
                                        container = child;
                                        continue;
                                    },
                                    .close_inclusive => {
                                        var dummy = false;
                                        try self.closeUnmatchedBlocks(child, &dummy);
                                        try self.finalizeBlock(child);
                                        consumed_by_closer = true;
                                        break;
                                    },
                                    .close_before_line => break,
                                }
                            }
                        }
                    }
                    break;
                },
                else => break,
            }
        }

        if (consumed_by_closer) return;

        const all_containers_matched = (oldtip == container) or
            (oldtip.parent == container and !isContainerBuilder(oldtip));
        var closed_any = false;

        // Phase B: Check active verbatim/leaf block continuation when all parent containers matched
        if (all_containers_matched) {
            switch (oldtip.kind) {
                .fenced_code_block => {
                    const ind = cursor.peekIndent();
                    if (!ind.blank and ind.indent <= 3 and isClosingCodeFence(line_raw[ind.first_nonspace..], oldtip.fence_char, oldtip.fence_len)) {
                        try self.finalizeBlock(oldtip);
                        return;
                    }
                    cursor.advanceColumns(oldtip.fence_indent);
                    cursor.writeRemainingLine(&oldtip.string_content.writer) catch return error.OutOfMemory;
                    oldtip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                    oldtip.last_line_blank = false;
                    return;
                },
                .html_block => {
                    const ind = cursor.peekIndent();
                    if (oldtip.html_block_type >= 6 and ind.blank) {
                        try self.finalizeBlock(oldtip);
                        // Fall through to blank line handling
                    } else {
                        cursor.writeRemainingLine(&oldtip.string_content.writer) catch return error.OutOfMemory;
                        oldtip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                        oldtip.last_line_blank = false;
                        if (oldtip.html_block_type <= 5 and htmlBlockEndMatches(oldtip.html_block_type, cursor.line[cursor.offset..])) {
                            try self.finalizeBlock(oldtip);
                        }
                        return;
                    }
                },
                .math_block => {
                    const ind = cursor.peekIndent();
                    if (!ind.blank and ind.indent <= 3 and std.mem.eql(u8, text_util.trimAsciiSpacesTabs(line_raw[ind.first_nonspace..]), "$$")) {
                        try self.finalizeBlock(oldtip);
                        return;
                    }
                    cursor.writeRemainingLine(&oldtip.string_content.writer) catch return error.OutOfMemory;
                    oldtip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                    return;
                },
                .raw_block => {
                    const ind = cursor.peekIndent();
                    if (oldtip.fence_char != 0) {
                        if (!ind.blank and ind.indent <= 3 and isClosingCodeFence(line_raw[ind.first_nonspace..], oldtip.fence_char, oldtip.fence_len)) {
                            try self.finalizeBlock(oldtip);
                            return;
                        }
                        cursor.advanceColumns(oldtip.fence_indent);
                        cursor.writeRemainingLine(&oldtip.string_content.writer) catch return error.OutOfMemory;
                        oldtip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                        return;
                    } else {
                        cursor.writeRemainingLine(&oldtip.string_content.writer) catch return error.OutOfMemory;
                        oldtip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                        if (matchesEndEnv(line_raw[ind.first_nonspace..], oldtip.raw_tex_env)) {
                            try self.finalizeBlock(oldtip);
                        }
                        return;
                    }
                },
                .custom_block => {
                    if (oldtip.custom_collects_raw) {
                        if (oldtip.custom_ext) |ext| {
                            if (ext.block_parser) |bp| {
                                if (bp.continue_block) |cont| {
                                    const ind = cursor.peekIndent();
                                    const block_line = ext_ctx.BlockLine{
                                        .raw = line_raw,
                                        .column = cursor.column,
                                        .offset = cursor.offset,
                                        .indent = ind.indent,
                                        .first_nonspace = ind.first_nonspace,
                                        .blank = ind.blank,
                                        .interrupts_paragraph = false,
                                        .line_number = self.current_line_num,
                                        .line_start_byte = self.current_line_start,
                                    };
                                    try self.tracker.enterExtension();
                                    defer self.tracker.leaveExtension();
                                    var ctx = ext_ctx.BlockParseContext{
                                        .doc = self.doc,
                                        .temp_allocator = self.temp_alloc,
                                        .backing_allocator = self.backing_alloc,
                                        .tracker = self.tracker,
                                        .diagnostics = self.diagnostics,
                                        .cleanups = self.cleanups,
                                        .extension_data = ext.user_data,
                                        .extension_name = ext.name,
                                    };
                                    switch (try cont(&ctx, oldtip.ast_node, oldtip.custom_state, block_line)) {
                                        .@"continue" => {
                                            cursor.writeRemainingLine(&oldtip.string_content.writer) catch return error.OutOfMemory;
                                            oldtip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                                            return;
                                        },
                                        .close_inclusive => {
                                            try self.finalizeBlock(oldtip);
                                            return;
                                        },
                                        .close_before_line => {
                                            try self.finalizeBlock(oldtip);
                                        },
                                    }
                                }
                            }
                        }
                    }
                },
                .table => {
                    const ind = cursor.peekIndent();
                    const trimmed = text_util.trimAsciiSpacesTabs(line_raw[ind.first_nonspace..]);
                    if (!ind.blank and (self.cfg.profile == .multimarkdown or self.cfg.profile == .pandoc)) {
                        if (self.cfg.profile == .multimarkdown and
                            trimmed.len >= 3 and
                            trimmed[0] == '[' and
                            trimmed[trimmed.len - 1] == ']' and
                            std.mem.indexOfScalar(u8, trimmed, '|') == null and
                            std.mem.indexOfScalar(u8, trimmed, ':') == null and
                            std.mem.indexOfPos(u8, trimmed, 1, "][") == null and
                            std.mem.indexOfPos(u8, trimmed, 1, "](") == null)
                        {
                            oldtip.ast_node.payload.table.caption = try self.doc.dupeString(trimmed[1 .. trimmed.len - 1]);
                            try self.finalizeBlock(oldtip);
                            return;
                        }
                        if (self.cfg.profile == .pandoc and std.mem.startsWith(u8, trimmed, "Table:")) {
                            oldtip.ast_node.payload.table.caption = try self.doc.dupeString(text_util.trimAsciiSpacesTabs(trimmed["Table:".len..]));
                            try self.finalizeBlock(oldtip);
                            return;
                        }
                    }
                    if (!ind.blank and !self.startsBlockInterruptingTable(line_raw, ind)) {
                        if (oldtip.table_rows.items.len < self.cfg.limits.max_table_rows) {
                            const row_cells = try tables_ext.splitTableRow(self.temp_alloc, line_raw[cursor.offset..]);
                            try oldtip.table_rows.append(self.temp_alloc, row_cells);
                            return;
                        }
                    }
                    try self.finalizeBlock(oldtip);
                },
                else => {},
            }
        }

        // Phase C: Attempt to open new blocks inside `container`
        while (isContainerBuilder(container)) {
            const ind = cursor.peekIndent();
            if (ind.blank) break;

            const trimmed_slice = line_raw[ind.first_nonspace..];

            // 1. Custom block extensions (before_core)
            if (try self.tryCustomBlocksPhase(.before_core, &container, &cursor, all_containers_matched, &closed_any)) {
                return;
            }

            // 2. Indented code block (cannot interrupt a paragraph, including lazy continuation)
            const in_paragraph = (self.tip.kind == .paragraph and !closed_any and all_containers_matched);
            const can_be_lazy_para = (self.tip.kind == .paragraph and !closed_any);
            if (ind.indent >= 4 and !can_be_lazy_para) {
                if (self.tip.kind == .indented_code_block and self.tip.parent == container) {
                    cursor.advanceColumns(4);
                    cursor.writeRemainingLine(&self.tip.string_content.writer) catch return error.OutOfMemory;
                    self.tip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                    self.tip.last_line_blank = false;
                } else {
                    try self.closeUnmatchedBlocks(container, &closed_any);
                    try self.closePendingLists(&container);
                    cursor.advanceColumns(4);
                    const cb = try self.addChildBuilder(container, .indented_code_block, .{
                        .code_block = .{ .fenced = false },
                    }, cursor.column);
                    cursor.writeRemainingLine(&cb.string_content.writer) catch return error.OutOfMemory;
                    cb.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                }
                return;
            }

            if (ind.indent <= 3) {
                // 3. Block quote
                if (trimmed_slice[0] == '>' and (!in_paragraph or self.cfg.allow_paragraph_interrupt_blockquote)) {
                    try self.closeUnmatchedBlocks(container, &closed_any);
                    try self.closePendingLists(&container);
                    cursor.advanceToFirstNonspace();
                    cursor.advanceOffset(1, false);
                    if (cursor.offset < line_raw.len and (line_raw[cursor.offset] == ' ' or line_raw[cursor.offset] == '\t')) {
                        cursor.advanceColumns(1);
                    }
                    container = try self.addChildBuilder(container, .block_quote, .{ .block_quote = .{} }, cursor.column);
                    continue;
                }

                // 4. ATX heading
                if (trimmed_slice[0] == '#') {
                    if (matchAtxHeading(trimmed_slice, self.cfg.require_atx_space)) |atx| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        var content = atx.content;
                        var h_id: ?[]const u8 = null;
                        var h_attrs: []const node_type.Attribute = &.{};
                        if (self.cfg.heading_attributes) {
                            if (try builtin_ext.extractTrailingHeadingAttributes(self.doc.nodeAllocator(), content)) |ha| {
                                content = ha.text;
                                h_id = ha.id;
                                h_attrs = ha.attributes;
                            }
                        }
                        const hb = try self.addChildBuilder(container, .heading, .{
                            .heading = .{
                                .level = atx.level,
                                .style = .atx,
                                .id = h_id,
                                .attributes = h_attrs,
                            },
                        }, ind.first_nonspace_col);
                        hb.string_content.writer.writeAll(content) catch return error.OutOfMemory;
                        try self.finalizeBlock(hb);
                        return;
                    }
                }

                // 5. Fenced code block (or Pandoc raw block `{=latex}`, `{=tex}`, `{=xml}`)
                if (self.cfg.allow_fenced_code and (trimmed_slice[0] == '`' or trimmed_slice[0] == '~')) {
                    if (matchOpeningCodeFence(trimmed_slice)) |fence| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        const raw_info = text_util.trimWhitespace(fence.info);
                        if (self.cfg.raw_tex or self.cfg.inline_attributes) {
                            if (matchRawFormatAttr(raw_info)) |raw_fmt| {
                                const rb = try self.addChildBuilder(container, .raw_block, .{
                                    .raw_block = .{ .format = raw_fmt, .literal = "" },
                                }, ind.first_nonspace_col);
                                rb.fence_char = fence.char;
                                rb.fence_len = fence.len;
                                rb.fence_indent = ind.indent;
                                return;
                            }
                        }
                        const decoded_info = try escapes.unescapeString(self.doc.nodeAllocator(), raw_info);
                        var lang: []const u8 = decoded_info;
                        var attrs: []const node_type.Attribute = &.{};

                        const should_parse_attrs = blk: {
                            if (self.cfg.inline_attributes or self.cfg.profile == .pandoc) break :blk true;
                            if (self.cfg.diagrams) {
                                if (std.mem.indexOfScalar(u8, decoded_info, '{')) |brace| {
                                    const pre = text_util.trimAsciiSpacesTabs(decoded_info[0..brace]);
                                    var w: usize = 0;
                                    while (w < pre.len and pre[w] != ' ' and pre[w] != '\t') : (w += 1) {}
                                    break :blk builtin_ext.classifyDiagramLanguage(pre[0..w]) != null;
                                }
                            }
                            break :blk false;
                        };
                        if (should_parse_attrs) {
                            if (std.mem.indexOfScalar(u8, decoded_info, '{')) |brace| {
                                if (try builtin_ext.parseAttributeBlock(self.doc.nodeAllocator(), decoded_info[brace..])) |ab| {
                                    attrs = ab.attributes;
                                    lang = text_util.trimAsciiSpacesTabs(decoded_info[0..brace]);
                                }
                            }
                        }

                        var ws_pos: usize = 0;
                        while (ws_pos < lang.len and lang[ws_pos] != ' ' and lang[ws_pos] != '\t') : (ws_pos += 1) {}
                        const first_word = lang[0..ws_pos];
                        const diagram_kind = if (self.cfg.diagrams) builtin_ext.classifyDiagramLanguage(first_word) else null;

                        const cb = try self.addChildBuilder(container, .fenced_code_block, .{
                            .code_block = .{
                                .fenced = true,
                                .fence_char = fence.char,
                                .fence_len = @intCast(@min(fence.len, 255)),
                                .info = decoded_info,
                                .language = first_word,
                                .attributes = attrs,
                                .diagram_kind = diagram_kind,
                            },
                        }, ind.first_nonspace_col);
                        cb.fence_char = fence.char;
                        cb.fence_len = fence.len;
                        cb.fence_indent = ind.indent;
                        return;
                    }
                }

                // 6. Display math block (`$$`)
                if (self.cfg.math and std.mem.startsWith(u8, trimmed_slice, "$$")) {
                    try self.closeUnmatchedBlocks(container, &closed_any);
                    try self.closePendingLists(&container);
                    const after = text_util.trimAsciiSpacesTabs(trimmed_slice[2..]);
                    if (after.len >= 2 and std.mem.endsWith(u8, after, "$$")) {
                        const mb = try self.addChildBuilder(container, .math_block, .{
                            .math_block = .{ .style = .double_dollar },
                        }, ind.first_nonspace_col);
                        mb.string_content.writer.writeAll(after[0 .. after.len - 2]) catch return error.OutOfMemory;
                        try self.finalizeBlock(mb);
                        return;
                    } else if (after.len == 0) {
                        _ = try self.addChildBuilder(container, .math_block, .{
                            .math_block = .{ .style = .double_dollar },
                        }, ind.first_nonspace_col);
                        return;
                    }
                }

                // 6b. Raw TeX environment block (`\begin{env}...\end{env}`)
                if (self.cfg.raw_tex and std.mem.startsWith(u8, trimmed_slice, "\\begin{")) {
                    if (matchBeginEnvName(trimmed_slice)) |env_name| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        const rb = try self.addChildBuilder(container, .raw_block, .{
                            .raw_block = .{ .format = .tex, .literal = "" },
                        }, ind.first_nonspace_col);
                        rb.raw_tex_env = try self.doc.dupeString(env_name);
                        cursor.writeRemainingLine(&rb.string_content.writer) catch return error.OutOfMemory;
                        rb.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                        if (matchesEndEnv(trimmed_slice[7 + env_name.len + 1 ..], env_name)) {
                            try self.finalizeBlock(rb);
                        }
                        return;
                    }
                }

                // 7. Custom container / Pandoc Div (`::: type [title]`)
                if (self.cfg.custom_containers and std.mem.startsWith(u8, trimmed_slice, ":::")) {
                    var flen: usize = 0;
                    while (flen < trimmed_slice.len and trimmed_slice[flen] == ':') : (flen += 1) {}
                    const rest_info = text_util.trimAsciiSpacesTabs(trimmed_slice[flen..]);
                    if (rest_info.len > 0) {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        var sp: usize = 0;
                        while (sp < rest_info.len and rest_info[sp] != ' ' and rest_info[sp] != '\t') : (sp += 1) {}
                        const cname = try self.doc.dupeString(rest_info[0..sp]);
                        const cinfo = try self.doc.dupeString(text_util.trimAsciiSpacesTabs(rest_info[sp..]));
                        var cattrs: []const node_type.Attribute = &.{};
                        if (std.mem.startsWith(u8, rest_info, "{")) {
                            if (try builtin_ext.parseAttributeBlock(self.doc.nodeAllocator(), rest_info)) |ab| {
                                cattrs = ab.attributes;
                            }
                        }
                        const cc = try self.addChildBuilder(container, .custom_container, .{
                            .custom_container = .{
                                .name = cname,
                                .info = cinfo,
                                .attributes = cattrs,
                            },
                        }, ind.first_nonspace_col);
                        cc.fence_len = flen;
                        return;
                    }
                }

                // 8. Python-Markdown Admonition (`!!! type "Title"`)
                if (self.cfg.admonitions and (std.mem.startsWith(u8, trimmed_slice, "!!!") or std.mem.startsWith(u8, trimmed_slice, "???"))) {
                    if (matchAdmonitionStart(trimmed_slice)) |adm| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        const ak = try self.doc.dupeString(adm.kind_name);
                        const atitle: ?[]const u8 = if (adm.title) |t| try self.doc.dupeString(t) else null;
                        _ = try self.addChildBuilder(container, .admonition, .{
                            .admonition = .{
                                .kind_name = ak,
                                .title = atitle,
                                .collapsible = adm.collapsible,
                            },
                        }, ind.first_nonspace_col);
                        return;
                    }
                }

                // 9. Custom block extensions (after_fenced_code)
                if (try self.tryCustomBlocksPhase(.after_fenced_code, &container, &cursor, all_containers_matched, &closed_any)) {
                    return;
                }

                // 10. HTML block (types 1..7; type 7 cannot interrupt a paragraph)
                if (trimmed_slice[0] == '<') {
                    if (matchHtmlBlockStart(trimmed_slice, self.cfg, !in_paragraph)) |htype| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        const hb = try self.addChildBuilder(container, .html_block, .{
                            .html_block = .{ .block_type = htype },
                        }, ind.first_nonspace_col);
                        hb.html_block_type = htype;
                        cursor.writeRemainingLine(&hb.string_content.writer) catch return error.OutOfMemory;
                        hb.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                        if (htype <= 5 and htmlBlockEndMatches(htype, trimmed_slice)) {
                            try self.finalizeBlock(hb);
                        }
                        return;
                    }
                }

                // 11. Setext heading underline (when inside open paragraph and all containers matched!)
                if (in_paragraph) {
                    if (matchSetextUnderline(trimmed_slice)) |level| {
                        try self.extractLinkReferencesFromParagraph(self.tip);
                        const remaining_para = trimTrailingSpacesNewlines(self.tip.string_content.writer.buffered());
                        if (remaining_para.len > 0) {
                            if (!self.cfg.allow_setext_multiline and std.mem.indexOfScalar(u8, remaining_para, '\n') != null) {
                                // Original Markdown single-line setext behavior
                            } else {
                                var h_id: ?[]const u8 = null;
                                var h_attrs: []const node_type.Attribute = &.{};
                                var final_text = remaining_para;
                                if (self.cfg.heading_attributes) {
                                    if (try builtin_ext.extractTrailingHeadingAttributes(self.doc.nodeAllocator(), remaining_para)) |ha| {
                                        final_text = ha.text;
                                        h_id = ha.id;
                                        h_attrs = ha.attributes;
                                    }
                                }
                                if (final_text.len != remaining_para.len) {
                                    const duped = try self.temp_alloc.dupe(u8, final_text);
                                    defer self.temp_alloc.free(duped);
                                    self.tip.string_content.clearRetainingCapacity();
                                    self.tip.string_content.writer.writeAll(duped) catch return error.OutOfMemory;
                                }
                                self.tip.kind = .heading;
                                self.tip.ast_node.payload = .{
                                    .heading = .{
                                        .level = level,
                                        .style = .setext,
                                        .id = h_id,
                                        .attributes = h_attrs,
                                    },
                                };
                                try self.finalizeBlock(self.tip);
                                return;
                            }
                        } else {
                            // Paragraph contained ONLY link reference definitions -> remove it and fall through!
                            const empty_para = self.tip;
                            if (empty_para.parent) |ep| {
                                for (ep.children.items, 0..) |ch, idx| {
                                    if (ch == empty_para) {
                                        _ = ep.children.orderedRemove(idx);
                                        break;
                                    }
                                }
                                self.tip = ep;
                            }
                            empty_para.open = false;
                            // Re-evaluate line as thematic break or paragraph
                        }
                    }
                }

                // 12. GFM Table (1-line paragraph followed by delimiter row with matching cell count)
                if (self.cfg.gfm_tables and self.tip.kind == .paragraph and !closed_any and all_containers_matched and self.tip.line_count == 1) {
                    if (try tables_ext.parseDelimiterRow(self.temp_alloc, trimmed_slice, self.cfg.limits.max_table_columns)) |aligns| {
                        const header_line = trimTrailingSpacesNewlines(self.tip.string_content.writer.buffered());
                        const header_cells = try tables_ext.splitTableRow(self.temp_alloc, header_line);
                        if (header_cells.len == aligns.len) {
                            const doc_aligns = try self.doc.nodeAllocator().dupe(node_type.TableAlign, aligns);
                            self.temp_alloc.free(aligns);

                            self.tip.kind = .table;
                            self.tip.ast_node.payload = .{ .table = .{ .alignments = doc_aligns } };
                            self.tip.table_alignments = doc_aligns;
                            try self.tip.table_rows.append(self.temp_alloc, header_cells);
                            return;
                        } else {
                            self.temp_alloc.free(aligns);
                            for (header_cells) |c| self.temp_alloc.free(c);
                            self.temp_alloc.free(header_cells);
                        }
                    }
                }

                // 13. Thematic break
                if (isThematicBreak(trimmed_slice)) {
                    try self.closeUnmatchedBlocks(container, &closed_any);
                    try self.closePendingLists(&container);
                    const tb = try self.addChildBuilder(container, .thematic_break, .{ .thematic_break = {} }, ind.first_nonspace_col);
                    try self.finalizeBlock(tb);
                    return;
                }

                // 14. TOC marker (`[TOC]` / `[[TOC]]`)
                if (self.cfg.toc_marker and (std.ascii.eqlIgnoreCase(text_util.trimAsciiSpacesTabs(trimmed_slice), "[TOC]") or
                    std.ascii.eqlIgnoreCase(text_util.trimAsciiSpacesTabs(trimmed_slice), "[[TOC]]")))
                {
                    try self.closeUnmatchedBlocks(container, &closed_any);
                    try self.closePendingLists(&container);
                    const tb = try self.addChildBuilder(container, .toc, .{ .toc = .{} }, ind.first_nonspace_col);
                    try self.finalizeBlock(tb);
                    return;
                }

                // 15. Footnote definition (`[^label]: ...`)
                if (self.cfg.footnotes) {
                    if (footnotes_ext.matchFootnoteDefinitionStart(trimmed_slice)) |fndef| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        const lbl = try self.doc.dupeString(fndef.label);
                        const fb = try self.addChildBuilder(container, .footnote_def, .{
                            .footnote_definition = .{ .label = lbl, .index = 0 },
                        }, ind.first_nonspace_col);
                        try self.footnotes_list.append(self.temp_alloc, .{
                            .label = lbl,
                            .index = 0,
                            .node = fb.ast_node,
                        });
                        cursor.advanceToFirstNonspace();
                        cursor.advanceOffset(fndef.after_colon, false);
                        while (cursor.offset < line_raw.len and (line_raw[cursor.offset] == ' ' or line_raw[cursor.offset] == '\t')) {
                            cursor.advanceColumns(1);
                        }
                        container = fb;
                        continue;
                    }
                }

                // 16. Abbreviation definition (`*[ABBR]: ...`)
                if (self.cfg.abbreviations) {
                    if (builtin_ext.matchAbbreviationDefinition(trimmed_slice)) |abbr| {
                        try self.closeUnmatchedBlocks(container, &closed_any);
                        try self.closePendingLists(&container);
                        try self.abbrs_list.append(self.temp_alloc, .{
                            .abbr = try self.doc.dupeString(abbr.abbr),
                            .expansion = try self.doc.dupeString(abbr.expansion),
                            .span = self.currentSpan(ind.first_nonspace_col),
                        });
                        return;
                    }
                }

                // 17. Definition list (`Term\n:   Definition`)
                if (self.cfg.definition_lists and (trimmed_slice[0] == ':' or trimmed_slice[0] == '~')) {
                    if (trimmed_slice.len >= 2 and (trimmed_slice[1] == ' ' or trimmed_slice[1] == '\t')) {
                        const can_attach_prev_para = (self.tip.kind == .paragraph and !closed_any and all_containers_matched);
                        const prev_def_list = (container.children.items.len > 0 and lastChild(container).?.kind == .definition_list);
                        if (can_attach_prev_para) {
                            const para = self.tip;
                            const dl = try self.addChildBuilder(container, .definition_list, .{ .definition_list = {} }, ind.first_nonspace_col);
                            // Move `para` into `dl` as `.definition_term`
                            for (container.children.items, 0..) |ch, idx| {
                                if (ch == para) {
                                    _ = container.children.orderedRemove(idx);
                                    break;
                                }
                            }
                            para.kind = .definition_term;
                            para.ast_node.payload = .{ .definition_term = {} };
                            para.parent = dl;
                            para.open = false;
                            try dl.children.append(self.temp_alloc, para);

                            cursor.advanceToFirstNonspace();
                            cursor.advanceOffset(1, false);
                            var sp: usize = 0;
                            while (cursor.offset < line_raw.len and sp < 4 and (line_raw[cursor.offset] == ' ' or line_raw[cursor.offset] == '\t')) : (sp += 1) {
                                cursor.advanceColumns(1);
                            }
                            const dd = try self.addChildBuilder(dl, .definition_desc, .{ .definition_description = {} }, ind.first_nonspace_col);
                            dd.list_content_offset = cursor.column;
                            container = dd;
                            continue;
                        } else if (prev_def_list) {
                            try self.closeUnmatchedBlocks(lastChild(container).?, &closed_any);
                            const dl = lastChild(container).?;
                            cursor.advanceToFirstNonspace();
                            cursor.advanceOffset(1, false);
                            var sp: usize = 0;
                            while (cursor.offset < line_raw.len and sp < 4 and (line_raw[cursor.offset] == ' ' or line_raw[cursor.offset] == '\t')) : (sp += 1) {
                                cursor.advanceColumns(1);
                            }
                            const dd = try self.addChildBuilder(dl, .definition_desc, .{ .definition_description = {} }, ind.first_nonspace_col);
                            dd.list_content_offset = cursor.column;
                            container = dd;
                            continue;
                        }
                    }
                }

                // 18. List item
                if (parseListMarker(line_raw, ind.first_nonspace, ind.indent, self.cfg.tab_width, in_paragraph, self.cfg.allow_paragraph_interrupt_list)) |lm| {
                    try self.closeUnmatchedBlocks(container, &closed_any);

                    // Advance past marker + padding
                    cursor.advanceToFirstNonspace();
                    cursor.advanceOffset(lm.marker_len, false);
                    const content_peek = cursor.peekIndent();
                    const padding: usize = if (content_peek.blank or content_peek.indent >= 5) 1 else if (content_peek.indent == 0) 1 else content_peek.indent;
                    cursor.advanceColumns(padding);
                    const total_content_offset = ind.indent + lm.marker_len + padding;

                    // Check if `container` is an existing matching `.list`, or close & create new `.list`
                    if (container.kind != .list or !listMatches(container, lm)) {
                        if (container.kind == .list) {
                            try self.finalizeBlock(container);
                            container = container.parent.?;
                        }
                        container = try self.addChildBuilder(container, .list, .{
                            .list = .{
                                .list_type = lm.list_type,
                                .delimiter = lm.delimiter,
                                .start = lm.start,
                                .tight = true,
                            },
                        }, ind.first_nonspace_col);
                        container.list_type = lm.list_type;
                        container.list_delimiter = lm.delimiter;
                        container.list_bullet = lm.bullet_char;
                        container.list_start = lm.start;
                    } else {
                        // Continuing existing `.list`: check if blank line preceded this item!
                        if (container.last_line_blank) {
                            container.list_tight = false;
                        } else if (lastChild(container)) |prev_item| {
                            if (endsWithBlankLine(prev_item)) {
                                container.list_tight = false;
                            }
                        }
                        container.last_line_blank = false;
                    }

                    const item = try self.addChildBuilder(container, .list_item, .{
                        .list_item = .{ .checked = null },
                    }, ind.first_nonspace_col);
                    item.list_content_offset = total_content_offset;
                    item.started_with_blank_line = content_peek.blank;
                    container = item;
                    continue;
                }

                // 19. Custom block extensions (before_paragraph)
                if (try self.tryCustomBlocksPhase(.before_paragraph, &container, &cursor, all_containers_matched, &closed_any)) {
                    return;
                }
            }

            break;
        }

        // Phase D: Paragraph continuation, lazy continuation, or blank line finalization
        const ind_after = cursor.peekIndent();
        if (all_containers_matched and ind_after.blank) {
            if (self.tip.kind == .indented_code_block) {
                cursor.advanceColumns(4);
                cursor.writeRemainingLine(&self.tip.string_content.writer) catch return error.OutOfMemory;
                self.tip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
                return;
            }
            if (self.tip.kind == .paragraph) {
                const closed_para = self.tip;
                closed_para.last_line_blank = true;
                try self.finalizeBlock(closed_para);
            }
            if (self.tip.kind != .block_quote and
                !(self.tip.kind == .list_item and self.tip.started_with_blank_line and self.tip.children.items.len == 0))
            {
                self.tip.last_line_blank = true;
            }
            return;
        }

        if (ind_after.blank) {
            try self.closeUnmatchedBlocks(container, &closed_any);
            if (container.kind != .block_quote and
                !(container.kind == .list_item and container.started_with_blank_line and container.children.items.len == 0))
            {
                container.last_line_blank = true;
            }
            return;
        }

        // Non-blank line!
        // Normal or lazy paragraph continuation (preserve leading spaces for multiline link ref titles;
        // `inline.zig` strips leading whitespace after `\n` for ordinary inline content).
        if (!closed_any and self.tip.kind == .paragraph) {
            self.tip.last_line_blank = false;
            cursor.writeRemainingLine(&self.tip.string_content.writer) catch return error.OutOfMemory;
            self.tip.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
            self.tip.line_count += 1;
            return;
        }

        try self.closeUnmatchedBlocks(container, &closed_any);
        try self.closePendingLists(&container);

        // If opening a second block inside a list_item after a blank line, mark looseness
        if (container.kind == .list_item and container.last_line_blank and container.children.items.len > 0) {
            container.ends_with_blank_between_children = true;
        }
        container.last_line_blank = false;

        const para = try self.addChildBuilder(container, .paragraph, .{ .paragraph = {} }, ind_after.first_nonspace_col);
        cursor.advanceToFirstNonspace();
        cursor.writeRemainingLine(&para.string_content.writer) catch return error.OutOfMemory;
        para.string_content.writer.writeByte('\n') catch return error.OutOfMemory;
        para.line_count = 1;
    }

    fn startsBlockInterruptingTable(self: *const BlockParser, line_raw: []const u8, ind: anytype) bool {
        if (ind.indent >= 4) return false; // Indented code cannot interrupt
        const s = line_raw[ind.first_nonspace..];
        if (s.len == 0) return true;
        if (s[0] == '>') return true;
        if (s[0] == '#' and matchAtxHeading(s, self.cfg.require_atx_space) != null) return true;
        if (self.cfg.allow_fenced_code and (s[0] == '`' or s[0] == '~') and matchOpeningCodeFence(s) != null) return true;
        if (isThematicBreak(s)) return true;
        if (s[0] == '<' and matchHtmlBlockStart(s, self.cfg, true) != null) return true;
        if (parseListMarker(line_raw, ind.first_nonspace, ind.indent, self.cfg.tab_width, true, self.cfg.allow_paragraph_interrupt_list) != null) return true;
        return false;
    }
};

fn trimTrailingSpacesNewlines(s: []const u8) []const u8 {
    var end = s.len;
    while (end > 0 and (s[end - 1] == ' ' or s[end - 1] == '\t' or s[end - 1] == '\n' or s[end - 1] == '\r')) : (end -= 1) {}
    return s[0..end];
}

pub fn isThematicBreak(s: []const u8) bool {
    if (s.len < 3) return false;
    const ch = s[0];
    if (ch != '*' and ch != '-' and ch != '_') return false;
    var count: usize = 0;
    for (s) |c| {
        if (c == ch) {
            count += 1;
        } else if (c != ' ' and c != '\t') {
            return false;
        }
    }
    return count >= 3;
}

fn matchAtxHeading(s: []const u8, require_space: bool) ?struct { level: u8, content: []const u8 } {
    var level: usize = 0;
    while (level < s.len and level < 7 and s[level] == '#') : (level += 1) {}
    if (level == 0 or level > 6) return null;
    if (level < s.len and s[level] != ' ' and s[level] != '\t') {
        if (require_space) return null;
    }
    var content = text_util.trimAsciiSpacesTabs(s[level..]);
    if (content.len > 0) {
        // Optional closing `#` sequence preceded by space/tab (or whole heading is `#`s)
        var end = content.len;
        while (end > 0 and content[end - 1] == '#') : (end -= 1) {}
        if (end < content.len) {
            if (end == 0) {
                content = "";
            } else if (content[end - 1] == ' ' or content[end - 1] == '\t') {
                content = text_util.trimAsciiSpacesTabs(content[0..end]);
            }
        }
    }
    return .{ .level = @intCast(level), .content = content };
}

fn matchSetextUnderline(s: []const u8) ?u8 {
    if (s.len == 0) return null;
    const ch = s[0];
    if (ch != '=' and ch != '-') return null;
    var i: usize = 0;
    while (i < s.len and s[i] == ch) : (i += 1) {}
    while (i < s.len and (s[i] == ' ' or s[i] == '\t')) : (i += 1) {}
    if (i < s.len) return null;
    return if (ch == '=') 1 else 2;
}

fn matchOpeningCodeFence(s: []const u8) ?struct { char: u8, len: usize, info: []const u8 } {
    if (s.len < 3) return null;
    const ch = s[0];
    if (ch != '`' and ch != '~') return null;
    var len: usize = 0;
    while (len < s.len and s[len] == ch) : (len += 1) {}
    if (len < 3) return null;
    const info = s[len..];
    if (ch == '`') {
        if (std.mem.indexOfScalar(u8, info, '`') != null) return null;
    }
    return .{ .char = ch, .len = len, .info = info };
}

fn isClosingCodeFence(s: []const u8, fence_char: u8, min_len: usize) bool {
    if (s.len < min_len or s[0] != fence_char) return false;
    var len: usize = 0;
    while (len < s.len and s[len] == fence_char) : (len += 1) {}
    if (len < min_len) return false;
    for (s[len..]) |c| {
        if (c != ' ' and c != '\t') return false;
    }
    return true;
}

fn isClosingColonFence(s: []const u8, min_len: usize) bool {
    if (s.len < min_len or s[0] != ':') return false;
    var len: usize = 0;
    while (len < s.len and s[len] == ':') : (len += 1) {}
    if (len < min_len) return false;
    for (s[len..]) |c| {
        if (c != ' ' and c != '\t') return false;
    }
    return true;
}

fn matchAdmonitionStart(s: []const u8) ?struct { kind_name: []const u8, title: ?[]const u8, collapsible: bool } {
    const collapsible = s[0] == '?';
    var i: usize = 3;
    if (collapsible and i < s.len and s[i] == '+') i += 1;
    while (i < s.len and (s[i] == ' ' or s[i] == '\t')) : (i += 1) {}
    const k_start = i;
    while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '-' or s[i] == '_')) : (i += 1) {}
    if (i == k_start) return null;
    const kind_name = s[k_start..i];
    const rest = text_util.trimAsciiSpacesTabs(s[i..]);
    var title: ?[]const u8 = null;
    if (rest.len >= 2 and (rest[0] == '"' or rest[0] == '\'')) {
        const q = rest[0];
        if (rest[rest.len - 1] == q) {
            title = rest[1 .. rest.len - 1];
        }
    }
    return .{ .kind_name = kind_name, .title = title, .collapsible = collapsible };
}

fn matchHtmlBlockStart(s: []const u8, cfg: EffectiveConfig, allow_type_7: bool) ?u8 {
    if (s.len < 2 or s[0] != '<') return null;

    // Type 1: <pre, <script, <style, (and <textarea in 0.31.2)
    const type1_tags = [_][]const u8{ "script", "pre", "style", "textarea" };
    for (type1_tags, 0..) |tag, idx| {
        if (idx == 3 and !cfg.textarea_html_block) continue;
        if (std.ascii.startsWithIgnoreCase(s[1..], tag)) {
            const next_idx = 1 + tag.len;
            if (next_idx == s.len or s[next_idx] == ' ' or s[next_idx] == '\t' or s[next_idx] == '>') {
                return 1;
            }
        }
    }

    // Type 2: <!--
    if (std.mem.startsWith(u8, s, "<!--")) return 2;
    // Type 3: <?
    if (std.mem.startsWith(u8, s, "<?")) return 3;
    // Type 5: <![CDATA[
    if (std.mem.startsWith(u8, s, "<![CDATA[")) return 5;
    // Type 4: <! + ASCII letter
    if (s.len >= 3 and s[1] == '!' and std.ascii.isAlphabetic(s[2])) return 4;

    // Type 6: block tags
    var tag_start: usize = 1;
    if (s[1] == '/') tag_start = 2;
    if (tag_start < s.len and std.ascii.isAlphabetic(s[tag_start])) {
        var tag_end = tag_start;
        while (tag_end < s.len and std.ascii.isAlphanumeric(s[tag_end])) : (tag_end += 1) {}
        const tag_name = s[tag_start..tag_end];
        const valid_term = (tag_end == s.len or s[tag_end] == ' ' or s[tag_end] == '\t' or
            s[tag_end] == '>' or (tag_end + 1 < s.len and s[tag_end] == '/' and s[tag_end + 1] == '>'));
        if (valid_term and isType6HtmlTag(tag_name, cfg.search_html_block)) {
            return 6;
        }
    }

    // Type 7: complete open or close tag followed only by spaces/tabs
    if (allow_type_7) {
        if (inline_parser.tryMatchInlineHtml(s)) |hlen| {
            // Must NOT be pre/script/style/textarea (Type 1) or comment/PI/decl/cdata
            if (s[1] != '!' and s[1] != '?') {
                if (std.mem.trim(u8, s[hlen..], " \t").len == 0) return 7;
            }
        }
    }

    return null;
}

fn htmlBlockEndMatches(htype: u8, s: []const u8) bool {
    return switch (htype) {
        1 => std.ascii.findIgnoreCase(s, "</script>") != null or
            std.ascii.findIgnoreCase(s, "</pre>") != null or
            std.ascii.findIgnoreCase(s, "</style>") != null or
            std.ascii.findIgnoreCase(s, "</textarea>") != null,
        2 => std.mem.indexOf(u8, s, "-->") != null,
        3 => std.mem.indexOf(u8, s, "?>") != null,
        4 => std.mem.indexOfScalar(u8, s, '>') != null,
        5 => std.mem.indexOf(u8, s, "]]>") != null,
        else => false,
    };
}

const type6_html_tags = std.StaticStringMap(void).initComptime(.{
    .{"address"},  .{"article"},  .{"aside"},    .{"base"},       .{"basefont"}, .{"blockquote"}, .{"body"},   .{"caption"},
    .{"center"},   .{"col"},      .{"colgroup"}, .{"dd"},         .{"details"},  .{"dialog"},     .{"dir"},    .{"div"},
    .{"dl"},       .{"dt"},       .{"fieldset"}, .{"figcaption"}, .{"figure"},   .{"footer"},     .{"form"},   .{"frame"},
    .{"frameset"}, .{"h1"},       .{"h2"},       .{"h3"},         .{"h4"},       .{"h5"},         .{"h6"},     .{"head"},
    .{"header"},   .{"hr"},       .{"html"},     .{"iframe"},     .{"legend"},   .{"li"},         .{"link"},   .{"main"},
    .{"menu"},     .{"menuitem"}, .{"nav"},      .{"noframes"},   .{"ol"},       .{"optgroup"},   .{"option"}, .{"p"},
    .{"param"},    .{"section"},  .{"source"},   .{"summary"},    .{"table"},    .{"tbody"},      .{"td"},     .{"tfoot"},
    .{"th"},       .{"thead"},    .{"title"},    .{"tr"},         .{"track"},    .{"ul"},
});

fn isType6HtmlTag(name: []const u8, include_search: bool) bool {
    if (name.len > 16) return false;
    var lower_buf: [16]u8 = undefined;
    const lower = std.ascii.lowerString(&lower_buf, name);
    if (include_search and std.mem.eql(u8, lower, "search")) return true;
    return type6_html_tags.has(lower);
}

const ListMarker = struct {
    list_type: node_type.ListType,
    delimiter: node_type.ListDelimiter,
    bullet_char: u8,
    start: u32,
    marker_len: usize,
};

fn parseListMarker(
    line_raw: []const u8,
    first_nonspace: usize,
    indent: usize,
    tab_width: u8,
    in_paragraph: bool,
    allow_interrupt_para: bool,
) ?ListMarker {
    _ = tab_width;
    if (indent > 3 or first_nonspace >= line_raw.len) return null;
    const s = line_raw[first_nonspace..];

    var lm: ListMarker = undefined;
    var after_marker: usize = 0;

    if (s[0] == '-' or s[0] == '+' or s[0] == '*') {
        // Thematic break takes precedence over bullet list item (CommonMark 4.1 Example 30)
        if (isThematicBreak(s)) return null;
        lm = .{
            .list_type = .bullet,
            .delimiter = switch (s[0]) {
                '-' => .dash,
                '+' => .plus,
                '*' => .asterisk,
                else => unreachable,
            },
            .bullet_char = s[0],
            .start = 1,
            .marker_len = 1,
        };
        after_marker = 1;
    } else if (std.ascii.isDigit(s[0])) {
        var digits: usize = 0;
        while (digits < s.len and digits < 9 and std.ascii.isDigit(s[digits])) : (digits += 1) {}
        if (digits == 0 or digits >= s.len) return null;
        if (s[digits] != '.' and s[digits] != ')') return null;
        const val = std.fmt.parseInt(u32, s[0..digits], 10) catch return null;
        lm = .{
            .list_type = .ordered,
            .delimiter = if (s[digits] == '.') .period else .paren,
            .bullet_char = 0,
            .start = val,
            .marker_len = digits + 1,
        };
        after_marker = digits + 1;
    } else {
        return null;
    }

    // Must be followed by space, tab, or EOL
    var is_empty_item = true;
    if (after_marker < s.len) {
        if (s[after_marker] != ' ' and s[after_marker] != '\t') return null;
        for (s[after_marker..]) |c| {
            if (c != ' ' and c != '\t') {
                is_empty_item = false;
                break;
            }
        }
    }

    if (in_paragraph) {
        if (!allow_interrupt_para) return null;
        if (is_empty_item) return null;
        if (lm.list_type == .ordered and lm.start != 1) return null;
    }

    return lm;
}

fn listMatches(list_b: *const BlockBuilder, lm: ListMarker) bool {
    if (list_b.list_type != lm.list_type) return false;
    if (lm.list_type == .bullet) return list_b.list_bullet == lm.bullet_char;
    return list_b.list_delimiter == lm.delimiter;
}

fn matchRawFormatAttr(info: []const u8) ?node_type.RawFormat {
    if (std.mem.eql(u8, info, "{=latex}") or std.mem.eql(u8, info, "{=tex}")) return .tex;
    if (std.mem.eql(u8, info, "{=xml}")) return .xml;
    return null;
}

fn matchBeginEnvName(s: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, s, "\\begin{")) return null;
    const rest = s[7..];
    const close = std.mem.indexOfScalar(u8, rest, '}') orelse return null;
    if (close == 0) return null;
    for (rest[0..close]) |c| {
        if (!std.ascii.isAlphanumeric(c) and c != '*') return null;
    }
    return rest[0..close];
}

fn matchesEndEnv(s: []const u8, env_name: []const u8) bool {
    if (env_name.len == 0) return false;
    var start: usize = 0;
    while (std.mem.indexOfPos(u8, s, start, "\\end{")) |idx| {
        const name_start = idx + 5;
        if (name_start + env_name.len < s.len and
            std.mem.eql(u8, s[name_start .. name_start + env_name.len], env_name) and
            s[name_start + env_name.len] == '}')
        {
            return true;
        }
        start = idx + 5;
    }
    return false;
}

test "BlockParser parses CommonMark headings, lists, blockquotes, code blocks, and GFM tables" {
    const allocator = std.testing.allocator;
    const doc_val = try Document.init(allocator);
    var doc = doc_val;
    defer doc.deinit(allocator);

    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();

    var tracker = limits_mod.LimitTracker.init(.{});
    var diags: std.ArrayList(errors.Diagnostic) = .empty;
    defer diags.deinit(allocator);
    var cleanups: std.ArrayList(document_mod.ExtensionCleanup) = .empty;
    defer cleanups.deinit(allocator);

    const src = "# Title\n\n> quote\n\n- [x] task\n\n| a | b |\n| - | - |\n| 1 | 2 |\n";
    var bp = try BlockParser.init(
        &doc,
        config_mod.resolve(.{ .profile = .gfm }),
        arena.allocator(),
        allocator,
        &tracker,
        &diags,
        &cleanups,
        src,
    );
    defer bp.deinit();

    try bp.parseAll();
    try std.testing.expectEqual(@as(usize, 4), doc.root.children.len);
    try std.testing.expectEqual(node_type.NodeKind.heading, doc.root.children[0].kind());
    try std.testing.expectEqual(node_type.NodeKind.block_quote, doc.root.children[1].kind());
    try std.testing.expectEqual(node_type.NodeKind.list, doc.root.children[2].kind());
    try std.testing.expectEqual(@as(?bool, true), doc.root.children[2].children[0].payload.list_item.checked);
    try std.testing.expectEqual(node_type.NodeKind.table, doc.root.children[3].kind());
}
