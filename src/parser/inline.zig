//! CommonMark 0.31.2, GFM 0.29-gfm, built-in, and custom inline Markdown parser.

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
const entities = @import("entities.zig");
const escapes = @import("escapes.zig");
const reference = @import("reference.zig");
const delimiter = @import("delimiter.zig");
const ext_ctx = @import("../extensions/context.zig");
const ext_mod = @import("../extensions/extension.zig");
const autolink_ext = @import("../extensions/autolink.zig");
const footnotes_ext = @import("../extensions/footnotes.zig");
const builtin_ext = @import("../extensions/builtin.zig");

pub const Node = node_mod.Node;
pub const NodePayload = node_mod.NodePayload;
pub const Document = document_mod.Document;
pub const LinkReference = document_mod.LinkReference;
pub const SourceSpan = source_mod.SourceSpan;
pub const ParseError = errors.ParseError;
pub const EffectiveConfig = config_mod.EffectiveConfig;

const Bracket = struct {
    item_idx: usize,
    delim_idx: ?usize,
    pos: usize,
    content_start: usize,
    is_image: bool,
    active: bool,
};

/// Fast O(1) lookup table for active inline triggers.
pub const InlineParserEnv = struct {
    doc: *const Document,
    cfg: EffectiveConfig,
    temp_alloc: std.mem.Allocator,
    backing_alloc: std.mem.Allocator,
    tracker: *limits_mod.LimitTracker,
    diagnostics: *std.ArrayList(errors.Diagnostic),
    cleanups: *std.ArrayList(document_mod.ExtensionCleanup),
    link_refs: *const std.StringHashMapUnmanaged(LinkReference),

    custom_trigger_map: [256]bool = @splat(false),
    custom_unfiltered_inline: bool = false,
    custom_delim_map: [256]?ext_mod.Extension = @splat(null),

    pub fn init(
        doc: *const Document,
        cfg: EffectiveConfig,
        temp_alloc: std.mem.Allocator,
        backing_alloc: std.mem.Allocator,
        tracker: *limits_mod.LimitTracker,
        diagnostics: *std.ArrayList(errors.Diagnostic),
        cleanups: *std.ArrayList(document_mod.ExtensionCleanup),
        link_refs: *const std.StringHashMapUnmanaged(LinkReference),
    ) InlineParserEnv {
        var env = InlineParserEnv{
            .doc = doc,
            .cfg = cfg,
            .temp_alloc = temp_alloc,
            .backing_alloc = backing_alloc,
            .tracker = tracker,
            .diagnostics = diagnostics,
            .cleanups = cleanups,
            .link_refs = link_refs,
        };
        if (cfg.registry) |reg| {
            for (reg.items()) |entry| {
                if (!entry.enabled) continue;
                if (entry.extension.inline_parser) |ip| {
                    if (ip.trigger_bytes.len == 0) {
                        env.custom_unfiltered_inline = true;
                    } else {
                        for (ip.trigger_bytes) |b| env.custom_trigger_map[b] = true;
                    }
                }
                if (entry.extension.delimiter_rule) |rule| {
                    if (env.custom_delim_map[rule.delimiter_char] == null) {
                        env.custom_delim_map[rule.delimiter_char] = entry.extension;
                    }
                }
            }
        }
        return env;
    }
};

const InlineState = struct {
    env: *const InlineParserEnv,
    subject: []const u8,
    base_span: SourceSpan,
    items: std.ArrayList(delimiter.InlineItem) = .empty,
    head_item: ?usize = null,
    tail_item: ?usize = null,
    delims: std.ArrayList(delimiter.Delimiter) = .empty,
    delim_head: ?usize = null,
    delim_tail: ?usize = null,
    brackets: std.ArrayList(Bracket) = .empty,
    trailing_literal_spaces: usize = 0,

    fn deinit(self: *InlineState) void {
        self.items.deinit(self.env.temp_alloc);
        self.delims.deinit(self.env.temp_alloc);
        self.brackets.deinit(self.env.temp_alloc);
    }

    fn makeSpan(self: *const InlineState, start_off: usize, end_off: usize) SourceSpan {
        if (!self.env.cfg.ast.track_source_positions) return .{};
        return .{
            .start = .{
                .byte_offset = self.base_span.start.byte_offset + start_off,
                .line = self.base_span.start.line,
                .column = self.base_span.start.column + start_off,
            },
            .end = .{
                .byte_offset = self.base_span.start.byte_offset + end_off,
                .line = self.base_span.start.line,
                .column = self.base_span.start.column + end_off,
            },
        };
    }

    fn pushNode(self: *InlineState, node: *Node) ParseError!usize {
        const idx = self.items.items.len;
        try self.items.append(self.env.temp_alloc, .{
            .node = node,
            .prev = self.tail_item,
            .next = null,
        });
        if (self.tail_item) |t| {
            self.items.items[t].next = idx;
        } else {
            self.head_item = idx;
        }
        self.tail_item = idx;
        return idx;
    }

    fn pushText(self: *InlineState, text: []const u8, start_off: usize, end_off: usize, count_spaces: bool) ParseError!usize {
        if (count_spaces) {
            var sp: usize = 0;
            var k = text.len;
            while (k > 0 and text[k - 1] == ' ') : (k -= 1) sp += 1;
            if (k == 0) {
                self.trailing_literal_spaces += sp;
            } else {
                self.trailing_literal_spaces = sp;
            }
        } else {
            self.trailing_literal_spaces = 0;
        }
        try self.env.tracker.recordNode();
        const duped = try self.env.doc.dupeString(text);
        const n = try self.env.doc.createNode(.{ .text = duped }, self.makeSpan(start_off, end_off));
        return try self.pushNode(n);
    }

    fn pushExistingNode(self: *InlineState, payload: NodePayload, start_off: usize, end_off: usize) ParseError!usize {
        self.trailing_literal_spaces = 0;
        try self.env.tracker.recordNode();
        const n = try self.env.doc.createNode(payload, self.makeSpan(start_off, end_off));
        return try self.pushNode(n);
    }

    fn pushDelimiter(self: *InlineState, d: delimiter.Delimiter) ParseError!usize {
        if (self.delims.items.len >= self.env.cfg.limits.max_delimiter_stack) {
            return error.ParserLimitExceeded;
        }
        const idx = self.delims.items.len;
        var entry = d;
        entry.prev = self.delim_tail;
        entry.next = null;
        try self.delims.append(self.env.temp_alloc, entry);
        if (self.delim_tail) |t| {
            self.delims.items[t].next = idx;
        } else {
            self.delim_head = idx;
        }
        self.delim_tail = idx;
        return idx;
    }

    fn makeDelimProcessor(self: *InlineState) delimiter.DelimiterProcessor {
        return .{
            .doc = self.env.doc,
            .temp_alloc = self.env.temp_alloc,
            .tracker = self.env.tracker,
            .items = &self.items,
            .head_item = &self.head_item,
            .tail_item = &self.tail_item,
            .delims = &self.delims,
            .delim_head = &self.delim_head,
            .delim_tail = &self.delim_tail,
            .gfm_strikethrough = self.env.cfg.gfm_strikethrough,
            .subscript = self.env.cfg.subscript,
            .superscript = self.env.cfg.superscript,
            .highlight = self.env.cfg.highlight,
            .inserted_text = self.env.cfg.inserted_text,
        };
    }

    fn stripTrailingSpacesBeforeBreak(self: *InlineState) void {
        if (self.trailing_literal_spaces == 0) return;
        var to_strip = self.trailing_literal_spaces;
        var proc = self.makeDelimProcessor();
        while (to_strip > 0) {
            const tail_idx = self.tail_item orelse break;
            var item = &self.items.items[tail_idx];
            if (item.node.payload != .text) break;
            const t = item.node.payload.text;
            var s_len: usize = 0;
            var k = t.len;
            while (k > 0 and s_len < to_strip and t[k - 1] == ' ') : ({
                k -= 1;
                s_len += 1;
            }) {}
            if (s_len == 0) break;
            if (k == 0) {
                proc.removeItem(tail_idx);
            } else {
                item.node.payload = .{ .text = t[0..k] };
            }
            to_strip -= s_len;
        }
        self.trailing_literal_spaces = 0;
    }

    fn isDelimiterChar(self: *const InlineState, c: u8) bool {
        if (c == '*' or c == '_') return true;
        if (c == '~' and (self.env.cfg.gfm_strikethrough or self.env.cfg.subscript)) return true;
        if (c == '=' and self.env.cfg.highlight) return true;
        if (c == '^' and self.env.cfg.superscript) return true;
        if (c == '+' and self.env.cfg.inserted_text) return true;
        if (self.env.custom_delim_map[c] != null) return true;
        return false;
    }

    fn scanDelimiter(self: *InlineState, pos: usize) ParseError!usize {
        const c = self.subject[pos];
        var end = pos;
        while (end < self.subject.len and self.subject[end] == c) : (end += 1) {}
        const run_len = end - pos;

        const before_cp: u21 = if (pos == 0 or self.subject[pos - 1] == '\n')
            ' '
        else
            unicode.decodeUtf8Before(self.subject, pos).codepoint;

        const after_cp: u21 = if (end >= self.subject.len or self.subject[end] == '\n')
            ' '
        else
            unicode.decodeUtf8At(self.subject[end..]).codepoint;

        const before_ws = unicode.isUnicodeWhitespace(before_cp);
        const before_punct = unicode.isUnicodePunctuation(before_cp);
        const after_ws = unicode.isUnicodeWhitespace(after_cp);
        const after_punct = unicode.isUnicodePunctuation(after_cp);

        const left_flanking = !after_ws and (!after_punct or before_ws or before_punct);
        const right_flanking = !before_ws and (!before_punct or after_ws or after_punct);

        var can_open = false;
        var can_close = false;
        var custom_ext_name: ?[]const u8 = null;
        var custom_kind_name: ?[]const u8 = null;
        var custom_len: u8 = 0;

        if (self.env.custom_delim_map[c]) |ext| {
            const rule = ext.delimiter_rule.?;
            if (run_len == rule.length) {
                can_open = if (rule.require_flanking) left_flanking else true;
                can_close = if (rule.require_flanking) right_flanking else true;
                custom_ext_name = ext.name;
                custom_kind_name = rule.kind_name;
                custom_len = rule.length;
            }
        }
        if (custom_kind_name == null) {
            if (c == '*') {
                can_open = left_flanking;
                can_close = right_flanking;
            } else if (c == '_') {
                can_open = left_flanking and (self.env.cfg.allow_intraword_underscore or !right_flanking or before_punct);
                can_close = right_flanking and (self.env.cfg.allow_intraword_underscore or !left_flanking or after_punct);
            } else if (c == '~') {
                if (self.env.cfg.gfm_strikethrough and self.env.cfg.subscript) {
                    if (run_len == 1 or run_len == 2) {
                        can_open = left_flanking;
                        can_close = right_flanking;
                    }
                } else if (self.env.cfg.gfm_strikethrough) {
                    if (run_len == 1 or run_len == 2) {
                        can_open = left_flanking;
                        can_close = right_flanking;
                    }
                } else if (self.env.cfg.subscript) {
                    if (run_len == 1) {
                        can_open = left_flanking;
                        can_close = right_flanking;
                    }
                }
            } else if ((c == '=' and self.env.cfg.highlight) or (c == '+' and self.env.cfg.inserted_text)) {
                if (run_len == 2) {
                    can_open = left_flanking;
                    can_close = right_flanking;
                }
            } else if (c == '^' and self.env.cfg.superscript) {
                if (run_len == 1) {
                    can_open = left_flanking;
                    can_close = right_flanking;
                }
            }
        }

        const item_idx = try self.pushText(self.subject[pos..end], pos, end, false);
        if (can_open or can_close) {
            _ = try self.pushDelimiter(.{
                .delim_char = c,
                .numdelims = run_len,
                .orig_delims = run_len,
                .item_idx = item_idx,
                .can_open = can_open,
                .can_close = can_close,
                .custom_ext_name = custom_ext_name,
                .custom_kind_name = custom_kind_name,
                .custom_len = custom_len,
            });
        }
        return end;
    }

    fn handleBacktick(self: *InlineState, pos: usize) ParseError!usize {
        var end = pos;
        while (end < self.subject.len and self.subject[end] == '`') : (end += 1) {}
        const open_len = end - pos;

        var scan = end;
        while (scan < self.subject.len) {
            if (self.subject[scan] == '`') {
                var close_end = scan;
                while (close_end < self.subject.len and self.subject[close_end] == '`') : (close_end += 1) {}
                if (close_end - scan == open_len) {
                    // Found matching backtick string
                    const raw = self.subject[end..scan];
                    const normalized = try self.env.temp_alloc.dupe(u8, raw);
                    defer self.env.temp_alloc.free(normalized);
                    for (normalized) |*b| {
                        if (b.* == '\n' or b.* == '\r') b.* = ' ';
                    }
                    var trimmed = normalized;
                    if (trimmed.len >= 2 and trimmed[0] == ' ' and trimmed[trimmed.len - 1] == ' ') {
                        var has_non_space = false;
                        for (trimmed) |b| {
                            if (b != ' ') {
                                has_non_space = true;
                                break;
                            }
                        }
                        if (has_non_space) {
                            trimmed = trimmed[1 .. trimmed.len - 1];
                        }
                    }

                    var final_pos = close_end;
                    if ((self.env.cfg.raw_tex or self.env.cfg.inline_attributes) and
                        final_pos + 2 < self.subject.len and self.subject[final_pos] == '{' and self.subject[final_pos + 1] == '=')
                    {
                        if (std.mem.indexOfScalarPos(u8, self.subject, final_pos + 2, '}')) |brace_end| {
                            const fmt_name = self.subject[final_pos + 2 .. brace_end];
                            if (std.mem.eql(u8, fmt_name, "latex") or std.mem.eql(u8, fmt_name, "tex")) {
                                _ = try self.pushExistingNode(.{
                                    .raw_inline = .{ .format = .tex, .literal = try self.env.doc.dupeString(trimmed) },
                                }, pos, brace_end + 1);
                                return brace_end + 1;
                            } else if (std.mem.eql(u8, fmt_name, "xml")) {
                                _ = try self.pushExistingNode(.{
                                    .raw_inline = .{ .format = .xml, .literal = try self.env.doc.dupeString(trimmed) },
                                }, pos, brace_end + 1);
                                return brace_end + 1;
                            } else if (std.mem.eql(u8, fmt_name, "html")) {
                                _ = try self.pushExistingNode(.{
                                    .html_inline = try self.env.doc.dupeString(trimmed),
                                }, pos, brace_end + 1);
                                return brace_end + 1;
                            }
                        }
                    }
                    var attrs: []const node_type.Attribute = &.{};
                    if (self.env.cfg.inline_attributes and final_pos < self.subject.len and self.subject[final_pos] == '{') {
                        if (try builtin_ext.parseAttributeBlock(self.env.doc.nodeAllocator(), self.subject[final_pos..])) |ab| {
                            attrs = ab.attributes;
                            final_pos += ab.consumed;
                        }
                    }

                    const code_lit = try self.env.doc.dupeString(trimmed);
                    _ = try self.pushExistingNode(.{
                        .code_inline = .{
                            .literal = code_lit,
                            .attributes = attrs,
                        },
                    }, pos, final_pos);
                    return final_pos;
                }
                scan = close_end;
            } else {
                scan += 1;
            }
        }

        _ = try self.pushText(self.subject[pos..end], pos, end, false);
        return end;
    }

    fn tryParseAngleBracket(self: *InlineState, pos: usize) ParseError!usize {
        const rest = self.subject[pos..];
        if (rest.len >= 3) {
            // 1. CommonMark URI autolink `<scheme:...>`
            if (tryMatchUriAutolink(rest)) |uri_len| {
                const raw_uri = rest[1 .. uri_len - 1];
                const url_duped = try self.env.doc.dupeString(raw_uri);
                try self.env.tracker.recordNode();
                const link_node = try self.env.doc.createNode(.{
                    .link = .{
                        .url = url_duped,
                        .title = null,
                        .is_autolink = true,
                    },
                }, self.makeSpan(pos, pos + uri_len));
                try self.env.tracker.recordNode();
                const text_node = try self.env.doc.createNode(.{ .text = url_duped }, self.makeSpan(pos + 1, pos + uri_len - 1));
                try self.env.doc.appendChild(link_node, text_node);
                self.trailing_literal_spaces = 0;
                _ = try self.pushNode(link_node);
                return pos + uri_len;
            }

            // 2. CommonMark Email autolink `<user@host>`
            if (tryMatchEmailAutolink(rest)) |email_len| {
                const raw_email = rest[1 .. email_len - 1];
                const mailto_url = try std.fmt.allocPrint(self.env.doc.nodeAllocator(), "mailto:{s}", .{raw_email});
                const email_duped = try self.env.doc.dupeString(raw_email);
                try self.env.tracker.recordNode();
                const link_node = try self.env.doc.createNode(.{
                    .link = .{
                        .url = mailto_url,
                        .title = null,
                        .is_autolink = true,
                    },
                }, self.makeSpan(pos, pos + email_len));
                try self.env.tracker.recordNode();
                const text_node = try self.env.doc.createNode(.{ .text = email_duped }, self.makeSpan(pos + 1, pos + email_len - 1));
                try self.env.doc.appendChild(link_node, text_node);
                self.trailing_literal_spaces = 0;
                _ = try self.pushNode(link_node);
                return pos + email_len;
            }

            // 3. CommonMark Raw inline HTML
            if (tryMatchInlineHtml(rest)) |html_len| {
                const raw_html = try self.env.doc.dupeString(rest[0..html_len]);
                _ = try self.pushExistingNode(.{ .html_inline = raw_html }, pos, pos + html_len);
                return pos + html_len;
            }
        }

        _ = try self.pushText("<", pos, pos + 1, false);
        return pos + 1;
    }

    fn handleCloseBracket(self: *InlineState, pos: usize) ParseError!usize {
        if (self.brackets.items.len == 0) {
            _ = try self.pushText("]", pos, pos + 1, false);
            return pos + 1;
        }
        const bracket = self.brackets.pop().?;
        if (!bracket.active) {
            _ = try self.pushText("]", pos, pos + 1, false);
            return pos + 1;
        }

        var matched_url: ?[]u8 = null;
        var matched_title: ?[]u8 = null;
        var matched_ref_label: ?[]const u8 = null;
        var end_pos: usize = pos + 1;
        var matched = false;

        // 1. Inline link/image: `(...)`
        if (pos + 1 < self.subject.len and self.subject[pos + 1] == '(') {
            var p = pos + 2;
            while (p < self.subject.len and (self.subject[p] == ' ' or self.subject[p] == '\t' or self.subject[p] == '\n')) : (p += 1) {}
            if (p < self.subject.len and self.subject[p] == ')') {
                matched_url = try self.env.temp_alloc.dupe(u8, "");
                end_pos = p + 1;
                matched = true;
            } else if (try reference.parseLinkDestination(self.env.temp_alloc, self.subject[p..])) |dest| {
                p += dest.consumed;
                var had_ws = false;
                while (p < self.subject.len and (self.subject[p] == ' ' or self.subject[p] == '\t' or self.subject[p] == '\n')) : (p += 1) {
                    had_ws = true;
                }
                var title_ok = true;
                var tmp_title: ?[]u8 = null;
                if (had_ws and p < self.subject.len and (self.subject[p] == '"' or self.subject[p] == '\'' or self.subject[p] == '(')) {
                    if (try reference.parseLinkTitle(self.env.temp_alloc, self.subject[p..])) |t| {
                        tmp_title = t.title;
                        p += t.consumed;
                        while (p < self.subject.len and (self.subject[p] == ' ' or self.subject[p] == '\t' or self.subject[p] == '\n')) : (p += 1) {}
                    } else {
                        title_ok = false;
                    }
                }
                if (title_ok and p < self.subject.len and self.subject[p] == ')') {
                    matched_url = dest.url;
                    matched_title = tmp_title;
                    end_pos = p + 1;
                    matched = true;
                } else {
                    self.env.temp_alloc.free(dest.url);
                    if (tmp_title) |tt| self.env.temp_alloc.free(tt);
                }
            }
        }

        // 2. Full / Collapsed / Shortcut reference link or image
        const label_start = if (bracket.is_image) bracket.pos + 1 else bracket.pos;
        var disallow_shortcut = false;
        if (!matched and pos + 1 < self.subject.len and self.subject[pos + 1] == '[') {
            if (pos + 2 < self.subject.len and self.subject[pos + 2] == ']') {
                // Collapsed `[text][]` or `![text][]`
                if (reference.parseLinkLabel(self.subject[label_start .. pos + 1])) |lbl| {
                    const norm = try reference.normalizeLabel(self.env.temp_alloc, lbl.raw_label);
                    defer self.env.temp_alloc.free(norm);
                    if (self.env.link_refs.get(norm)) |ref_def| {
                        matched_url = try self.env.temp_alloc.dupe(u8, ref_def.url);
                        if (ref_def.title) |t| matched_title = try self.env.temp_alloc.dupe(u8, t);
                        matched_ref_label = lbl.raw_label;
                        end_pos = pos + 3;
                        matched = true;
                    }
                }
                disallow_shortcut = true;
            } else if (reference.parseLinkLabel(self.subject[pos + 1 ..])) |lbl| {
                // Full `[text][label]`
                const norm = try reference.normalizeLabel(self.env.temp_alloc, lbl.raw_label);
                defer self.env.temp_alloc.free(norm);
                if (self.env.link_refs.get(norm)) |ref_def| {
                    matched_url = try self.env.temp_alloc.dupe(u8, ref_def.url);
                    if (ref_def.title) |t| matched_title = try self.env.temp_alloc.dupe(u8, t);
                    matched_ref_label = lbl.raw_label;
                    end_pos = pos + 1 + lbl.consumed;
                    matched = true;
                }
                disallow_shortcut = true;
            }
        }

        if (!matched and !disallow_shortcut) {
            // Shortcut `[text]` or `![text]`
            if (reference.parseLinkLabel(self.subject[label_start .. pos + 1])) |lbl| {
                const norm = try reference.normalizeLabel(self.env.temp_alloc, lbl.raw_label);
                defer self.env.temp_alloc.free(norm);
                if (self.env.link_refs.get(norm)) |ref_def| {
                    matched_url = try self.env.temp_alloc.dupe(u8, ref_def.url);
                    if (ref_def.title) |t| matched_title = try self.env.temp_alloc.dupe(u8, t);
                    matched_ref_label = lbl.raw_label;
                    end_pos = pos + 1;
                    matched = true;
                }
            }
        }

        // 3. Pandoc / Kramdown span `[text]{#id .cls}` when inline_attributes enabled
        if (!matched and !bracket.is_image and self.env.cfg.inline_attributes and pos + 1 < self.subject.len and self.subject[pos + 1] == '{') {
            if (try builtin_ext.parseAttributeBlock(self.env.doc.nodeAllocator(), self.subject[pos + 1 ..])) |ab| {
                end_pos = pos + 1 + ab.consumed;
                var proc = self.makeDelimProcessor();
                try proc.processEmphasis(bracket.delim_idx);
                var d_clean = if (bracket.delim_idx) |di| self.delims.items[di].next else self.delim_head;
                while (d_clean) |d_idx| {
                    const d_next = self.delims.items[d_idx].next;
                    proc.removeDelimiter(d_idx);
                    d_clean = d_next;
                }

                var children: std.ArrayList(*Node) = .empty;
                defer children.deinit(self.env.temp_alloc);
                var cur = self.items.items[bracket.item_idx].next;
                while (cur) |c_idx| {
                    const it = self.items.items[c_idx];
                    const nxt = it.next;
                    if (!it.removed) {
                        try children.append(self.env.temp_alloc, it.node);
                        proc.removeItem(c_idx);
                    }
                    cur = nxt;
                }
                try self.env.tracker.recordNode();
                const span_node = try self.env.doc.createNode(.{
                    .span = .{ .attributes = ab.attributes },
                }, self.makeSpan(bracket.pos, end_pos));
                try self.env.doc.setChildren(span_node, children.items);
                self.items.items[bracket.item_idx].node = span_node;
                self.trailing_literal_spaces = 0;
                return end_pos;
            }
        }

        if (!matched) {
            _ = try self.pushText("]", pos, pos + 1, false);
            return pos + 1;
        }

        defer {
            if (matched_url) |u| self.env.temp_alloc.free(u);
            if (matched_title) |t| self.env.temp_alloc.free(t);
        }

        // Optional Pandoc/MMD inline attributes `{...}` immediately following link/image
        var attrs: []const node_type.Attribute = &.{};
        if (self.env.cfg.inline_attributes and end_pos < self.subject.len and self.subject[end_pos] == '{') {
            if (try builtin_ext.parseAttributeBlock(self.env.doc.nodeAllocator(), self.subject[end_pos..])) |ab| {
                attrs = ab.attributes;
                end_pos += ab.consumed;
            }
        }

        // Process emphasis strictly inside the link/image label and discard unmatched inner delims
        var proc = self.makeDelimProcessor();
        try proc.processEmphasis(bracket.delim_idx);
        var d_clean = if (bracket.delim_idx) |di| self.delims.items[di].next else self.delim_head;
        while (d_clean) |d_idx| {
            const d_next = self.delims.items[d_idx].next;
            proc.removeDelimiter(d_idx);
            d_clean = d_next;
        }

        // Collect children after bracket.item_idx
        var children: std.ArrayList(*Node) = .empty;
        defer children.deinit(self.env.temp_alloc);
        var cur = self.items.items[bracket.item_idx].next;
        while (cur) |c_idx| {
            const it = self.items.items[c_idx];
            const nxt = it.next;
            if (!it.removed) {
                try children.append(self.env.temp_alloc, it.node);
                proc.removeItem(c_idx);
            }
            cur = nxt;
        }

        const doc_url = try self.env.doc.dupeString(matched_url.?);
        const doc_title: ?[]const u8 = if (matched_title) |t| try self.env.doc.dupeString(t) else null;
        const doc_ref: ?[]const u8 = if (matched_ref_label) |r| try self.env.doc.dupeString(r) else null;

        try self.env.tracker.recordNode();
        const node = try self.env.doc.createNode(if (bracket.is_image) .{
            .image = .{
                .url = doc_url,
                .title = doc_title,
                .ref_label = doc_ref,
                .attributes = attrs,
            },
        } else .{
            .link = .{
                .url = doc_url,
                .title = doc_title,
                .is_autolink = false,
                .ref_label = doc_ref,
                .attributes = attrs,
            },
        }, self.makeSpan(bracket.pos, end_pos));
        try self.env.doc.setChildren(node, children.items);

        // Replace the opening `[` / `![` item in-place with the link/image node
        self.items.items[bracket.item_idx].node = node;
        self.trailing_literal_spaces = 0;

        // Per CommonMark 6.6: links cannot contain links; deactivate earlier link brackets.
        if (!bracket.is_image) {
            for (self.brackets.items) |*earlier| {
                if (!earlier.is_image) earlier.active = false;
            }
        }

        return end_pos;
    }

    fn tryCustomInlineExtensions(self: *InlineState, pos: usize) ParseError!?usize {
        const reg = self.env.cfg.registry orelse return null;
        const b = self.subject[pos];
        if (!self.env.custom_unfiltered_inline and !self.env.custom_trigger_map[b]) return null;

        for (reg.items()) |entry| {
            if (!entry.enabled) continue;
            const ip = entry.extension.inline_parser orelse continue;
            if (ip.trigger_bytes.len > 0 and std.mem.indexOfScalar(u8, ip.trigger_bytes, b) == null) continue;

            try self.env.tracker.enterExtension();
            defer self.env.tracker.leaveExtension();

            var ctx = ext_ctx.InlineParseContext{
                .doc = self.env.doc,
                .temp_allocator = self.env.temp_alloc,
                .backing_allocator = self.env.backing_alloc,
                .tracker = self.env.tracker,
                .diagnostics = self.env.diagnostics,
                .cleanups = self.env.cleanups,
                .extension_data = entry.extension.user_data,
                .extension_name = entry.extension.name,
            };
            const res = try ip.try_parse(&ctx, self.subject, pos);
            switch (res) {
                .no_match => continue,
                .matched => |m| {
                    if (m.consumed == 0) return error.InvalidExtension;
                    self.trailing_literal_spaces = 0;
                    _ = try self.pushNode(m.node);
                    return pos + m.consumed;
                },
            }
        }
        return null;
    }

    fn parse(self: *InlineState) ParseError![]*Node {
        var pos: usize = 0;
        while (pos < self.subject.len) {
            try self.env.tracker.recordStep();
            const c = self.subject[pos];

            if (c == '\n') {
                const is_hard = self.trailing_literal_spaces >= 2;
                self.stripTrailingSpacesBeforeBreak();
                _ = try self.pushExistingNode(if (is_hard) .{ .hard_break = {} } else .{ .soft_break = {} }, pos, pos + 1);
                pos += 1;
                while (pos < self.subject.len and (self.subject[pos] == ' ' or self.subject[pos] == '\t')) : (pos += 1) {}
                continue;
            }

            if (c == '\\') {
                if (pos + 1 < self.subject.len and self.subject[pos + 1] == '\n') {
                    self.trailing_literal_spaces = 0;
                    _ = try self.pushExistingNode(.{ .hard_break = {} }, pos, pos + 2);
                    pos += 2;
                    while (pos < self.subject.len and (self.subject[pos] == ' ' or self.subject[pos] == '\t')) : (pos += 1) {}
                    continue;
                }
                if (self.env.cfg.math and self.env.cfg.profile == .multimarkdown and pos + 1 < self.subject.len and (self.subject[pos + 1] == '(' or self.subject[pos + 1] == '[')) {
                    const close_seq: []const u8 = if (self.subject[pos + 1] == '(') "\\)" else "\\]";
                    if (std.mem.indexOfPos(u8, self.subject, pos + 2, close_seq)) |end_idx| {
                        const lit = try self.env.doc.dupeString(self.subject[pos + 2 .. end_idx]);
                        _ = try self.pushExistingNode(.{ .math_inline = .{
                            .literal = lit,
                            .style = if (self.subject[pos + 1] == '(') .paren_backslash else .bracket_backslash,
                        } }, pos, end_idx + 2);
                        pos = end_idx + 2;
                        continue;
                    }
                }
                if (self.env.cfg.raw_tex and pos + 1 < self.subject.len and std.ascii.isAlphabetic(self.subject[pos + 1])) {
                    if (tryParseInlineRawTex(self.subject[pos..])) |tex_len| {
                        const lit = try self.env.doc.dupeString(self.subject[pos .. pos + tex_len]);
                        _ = try self.pushExistingNode(.{
                            .raw_inline = .{ .format = .tex, .literal = lit },
                        }, pos, pos + tex_len);
                        pos += tex_len;
                        continue;
                    }
                }
                if (pos + 1 < self.subject.len and unicode.isAsciiPunctuation(self.subject[pos + 1])) {
                    _ = try self.pushText(self.subject[pos + 1 .. pos + 2], pos, pos + 2, false);
                    pos += 2;
                    continue;
                }
                _ = try self.pushText("\\", pos, pos + 1, false);
                pos += 1;
                continue;
            }

            if (c == '`') {
                pos = try self.handleBacktick(pos);
                continue;
            }

            // Custom inline extensions (after backslash escapes & code spans so `\` and `` ` `` win)
            if (try self.tryCustomInlineExtensions(pos)) |next_pos| {
                pos = next_pos;
                continue;
            }

            if (c == '<') {
                pos = try self.tryParseAngleBracket(pos);
                continue;
            }

            if (c == '&') {
                var scratch: [8]u8 = undefined;
                if (entities.decodeAt(self.subject[pos..], &scratch)) |dec| {
                    _ = try self.pushText(dec.utf8, pos, pos + dec.consumed, false);
                    pos += dec.consumed;
                    continue;
                }
                _ = try self.pushText("&", pos, pos + 1, false);
                pos += 1;
                continue;
            }

            // Built-in inline math (`$...$`, `$$...$$`, or GitLab `` $`...`$ ``)
            if (c == '$' and self.env.cfg.math) {
                if (try self.tryParseInlineMath(pos)) |next_pos| {
                    pos = next_pos;
                    continue;
                }
            }

            // Built-in emoji shortcodes (`:smile:`) or directives (`:name[label]{attrs}`)
            if (c == ':' and (self.env.cfg.emoji_shortcodes or self.env.cfg.directives)) {
                if (try self.tryParseColonFeature(pos)) |next_pos| {
                    pos = next_pos;
                    continue;
                }
            }

            if (c == '[') {
                if (self.env.cfg.wiki_links and pos + 1 < self.subject.len and self.subject[pos + 1] == '[') {
                    if (try self.tryParseWikiLink(pos, false)) |next_pos| {
                        pos = next_pos;
                        continue;
                    }
                }
                if (self.env.cfg.footnotes) {
                    if (footnotes_ext.matchFootnoteReference(self.subject[pos..])) |fn_ref| {
                        const lbl = try self.env.doc.dupeString(fn_ref.label);
                        _ = try self.pushExistingNode(.{
                            .footnote_reference = .{ .label = lbl, .index = 0 },
                        }, pos, pos + fn_ref.consumed);
                        pos += fn_ref.consumed;
                        continue;
                    }
                }
                if (self.env.cfg.citations) {
                    if (try self.tryParseCitation(pos)) |next_pos| {
                        pos = next_pos;
                        continue;
                    }
                }
                const item_idx = try self.pushText("[", pos, pos + 1, false);
                try self.brackets.append(self.env.temp_alloc, .{
                    .item_idx = item_idx,
                    .delim_idx = self.delim_tail,
                    .pos = pos,
                    .content_start = pos + 1,
                    .is_image = false,
                    .active = true,
                });
                pos += 1;
                continue;
            }

            if (c == '!') {
                if (self.env.cfg.wiki_links and pos + 2 < self.subject.len and self.subject[pos + 1] == '[' and self.subject[pos + 2] == '[') {
                    if (try self.tryParseWikiLink(pos, true)) |next_pos| {
                        pos = next_pos;
                        continue;
                    }
                }
                if (pos + 1 < self.subject.len and self.subject[pos + 1] == '[') {
                    const item_idx = try self.pushText("![", pos, pos + 2, false);
                    try self.brackets.append(self.env.temp_alloc, .{
                        .item_idx = item_idx,
                        .delim_idx = self.delim_tail,
                        .pos = pos,
                        .content_start = pos + 2,
                        .is_image = true,
                        .active = true,
                    });
                    pos += 2;
                    continue;
                }
                _ = try self.pushText("!", pos, pos + 1, false);
                pos += 1;
                continue;
            }

            if (c == ']') {
                pos = try self.handleCloseBracket(pos);
                continue;
            }

            if (self.isDelimiterChar(c)) {
                pos = try self.scanDelimiter(pos);
                continue;
            }

            if (self.env.cfg.smart_punctuation) {
                if (c == '-' and pos + 2 < self.subject.len and self.subject[pos + 1] == '-' and self.subject[pos + 2] == '-') {
                    _ = try self.pushText("\u{2014}", pos, pos + 3, false);
                    pos += 3;
                    continue;
                }
                if (c == '-' and pos + 1 < self.subject.len and self.subject[pos + 1] == '-') {
                    _ = try self.pushText("\u{2013}", pos, pos + 2, false);
                    pos += 2;
                    continue;
                }
                if (c == '.' and pos + 2 < self.subject.len and self.subject[pos + 1] == '.' and self.subject[pos + 2] == '.') {
                    _ = try self.pushText("\u{2026}", pos, pos + 3, false);
                    pos += 3;
                    continue;
                }
            }

            // Accumulate plain text run up to next special byte
            const start = pos;
            while (pos < self.subject.len) : (pos += 1) {
                const b = self.subject[pos];
                if (b == '\n' or b == '\\' or b == '`' or b == '<' or b == '&' or b == '[' or b == '!' or b == ']') break;
                if (self.isDelimiterChar(b)) break;
                if (self.env.cfg.math and b == '$') break;
                if ((self.env.cfg.emoji_shortcodes or self.env.cfg.directives) and b == ':') break;
                if (self.env.cfg.smart_punctuation and (b == '-' or b == '.')) break;
                if (self.env.custom_unfiltered_inline or self.env.custom_trigger_map[b]) break;
            }
            if (pos > start) {
                _ = try self.pushText(self.subject[start..pos], start, pos, true);
            } else {
                // Single char fallback (e.g. smart punctuation '-' or '.' that didn't trigger)
                _ = try self.pushText(self.subject[pos .. pos + 1], pos, pos + 1, self.subject[pos] == ' ');
                pos += 1;
            }
        }

        // Final emphasis pass
        var proc = self.makeDelimProcessor();
        try proc.processEmphasis(null);

        // Flatten active items into final slice
        var out_nodes: std.ArrayList(*Node) = .empty;
        defer out_nodes.deinit(self.env.temp_alloc);

        var cur = self.head_item;
        while (cur) |idx| {
            const it = self.items.items[idx];
            if (!it.removed) {
                try out_nodes.append(self.env.temp_alloc, it.node);
            }
            cur = it.next;
        }

        // GFM 6.9 Extended Autolinks pass (outside links)
        if (self.env.cfg.gfm_autolinks) {
            try self.applyExtendedAutolinks(&out_nodes);
        }

        // Abbreviation expansion pass (outside links/code)
        if (self.env.cfg.abbreviations and self.env.doc.abbreviations.len > 0) {
            try self.applyAbbreviations(&out_nodes);
        }

        // Merge adjacent plain text nodes
        if (self.env.cfg.ast.merge_adjacent_text) {
            return try self.mergeAdjacentText(out_nodes.items);
        }

        return try self.env.doc.nodeAllocator().dupe(*Node, out_nodes.items);
    }

    fn tryParseInlineMath(self: *InlineState, pos: usize) ParseError!?usize {
        if (pos + 1 < self.subject.len and self.subject[pos + 1] == '`') {
            // GitLab style $`...`$
            if (std.mem.indexOfPos(u8, self.subject, pos + 2, "`$")) |end_idx| {
                const lit = try self.env.doc.dupeString(self.subject[pos + 2 .. end_idx]);
                _ = try self.pushExistingNode(.{ .math_inline = .{ .literal = lit, .style = .dollar } }, pos, end_idx + 2);
                return end_idx + 2;
            }
        }
        if (pos + 1 < self.subject.len and self.subject[pos + 1] == '$') {
            // Display-style inline `$$...$$`
            if (std.mem.indexOfPos(u8, self.subject, pos + 2, "$$")) |end_idx| {
                const raw = self.subject[pos + 2 .. end_idx];
                if (raw.len > 0) {
                    const lit = try self.env.doc.dupeString(raw);
                    _ = try self.pushExistingNode(.{ .math_inline = .{ .literal = lit, .style = .double_dollar } }, pos, end_idx + 2);
                    return end_idx + 2;
                }
            }
            return null;
        }
        // Single `$...$` (opening not followed by space/tab, closing not preceded by space/tab and not followed by digit)
        if (pos + 1 >= self.subject.len or self.subject[pos + 1] == ' ' or self.subject[pos + 1] == '\t' or self.subject[pos + 1] == '\n') {
            return null;
        }
        var i = pos + 1;
        while (i < self.subject.len) : (i += 1) {
            if (self.subject[i] == '\\' and i + 1 < self.subject.len) {
                i += 1;
                continue;
            }
            if (self.subject[i] == '$') {
                if (i == pos + 1 or self.subject[i - 1] == ' ' or self.subject[i - 1] == '\t' or self.subject[i - 1] == '\n') return null;
                if (i + 1 < self.subject.len and std.ascii.isDigit(self.subject[i + 1])) return null;
                const lit = try self.env.doc.dupeString(self.subject[pos + 1 .. i]);
                _ = try self.pushExistingNode(.{ .math_inline = .{ .literal = lit, .style = .dollar } }, pos, i + 1);
                return i + 1;
            }
        }
        return null;
    }

    fn tryParseColonFeature(self: *InlineState, pos: usize) ParseError!?usize {
        if (self.env.cfg.directives and pos + 1 < self.subject.len and std.ascii.isAlphabetic(self.subject[pos + 1])) {
            var i = pos + 1;
            while (i < self.subject.len and (std.ascii.isAlphanumeric(self.subject[i]) or self.subject[i] == '-' or self.subject[i] == '_')) : (i += 1) {}
            if (i < self.subject.len and self.subject[i] == '[') {
                if (std.mem.indexOfScalarPos(u8, self.subject, i + 1, ']')) |close_b| {
                    var end_pos = close_b + 1;
                    var attrs: []const node_type.Attribute = &.{};
                    if (end_pos < self.subject.len and self.subject[end_pos] == '{') {
                        if (try builtin_ext.parseAttributeBlock(self.env.doc.nodeAllocator(), self.subject[end_pos..])) |ab| {
                            attrs = ab.attributes;
                            end_pos += ab.consumed;
                        }
                    }
                    const name = try self.env.doc.dupeString(self.subject[pos + 1 .. i]);
                    const label = try self.env.doc.dupeString(self.subject[i + 1 .. close_b]);
                    _ = try self.pushExistingNode(.{
                        .extension = .{
                            .extension_name = "directive",
                            .kind_name = name,
                            .is_block = false,
                            .raw = label,
                            .attributes = attrs,
                            .fallback_text = label,
                        },
                    }, pos, end_pos);
                    return end_pos;
                }
            }
        }

        if (self.env.cfg.emoji_shortcodes) {
            var i = pos + 1;
            while (i < self.subject.len and i - pos <= 32) : (i += 1) {
                const ch = self.subject[i];
                if (ch == ':') {
                    if (i > pos + 1) {
                        const code = self.subject[pos + 1 .. i];
                        if (builtin_ext.lookupEmojiShortcode(code)) |glyph| {
                            _ = try self.pushExistingNode(.{
                                .emoji = .{
                                    .shortcode = try self.env.doc.dupeString(code),
                                    .unicode = glyph,
                                },
                            }, pos, i + 1);
                            return i + 1;
                        }
                    }
                    break;
                }
                if (!std.ascii.isAlphanumeric(ch) and ch != '_' and ch != '+' and ch != '-') break;
            }
        }
        return null;
    }

    fn tryParseWikiLink(self: *InlineState, pos: usize, is_embed: bool) ParseError!?usize {
        const start = pos + if (is_embed) @as(usize, 3) else @as(usize, 2);
        const close = std.mem.indexOfPos(u8, self.subject, start, "]]") orelse return null;
        const inner = self.subject[start..close];
        if (inner.len == 0 or std.mem.indexOfScalar(u8, inner, '\n') != null) return null;

        var target = inner;
        var alias: ?[]const u8 = null;
        if (std.mem.indexOfScalar(u8, inner, '|')) |pipe| {
            target = text_util.trimAsciiSpacesTabs(inner[0..pipe]);
            alias = try self.env.doc.dupeString(text_util.trimAsciiSpacesTabs(inner[pipe + 1 ..]));
        } else {
            target = text_util.trimAsciiSpacesTabs(inner);
        }
        _ = try self.pushExistingNode(.{
            .wiki_link = .{
                .target = try self.env.doc.dupeString(target),
                .alias = alias,
                .is_embed = is_embed,
            },
        }, pos, close + 2);
        return close + 2;
    }

    fn tryParseCitation(self: *InlineState, pos: usize) ParseError!?usize {
        if (pos + 2 >= self.subject.len or self.subject[pos] != '[') return null;
        const marker = self.subject[pos + 1];
        if (marker != '@' and marker != '#') return null;
        const close = std.mem.indexOfScalarPos(u8, self.subject, pos + 2, ']') orelse return null;
        const inner = self.subject[pos + 1 .. close];
        if (inner.len < 2 or std.mem.indexOfScalar(u8, inner, '\n') != null) return null;
        if (close + 1 < self.subject.len and self.subject[close + 1] == ':') return null;

        var keys: std.ArrayList([]const u8) = .empty;
        defer keys.deinit(self.env.temp_alloc);

        var it = std.mem.tokenizeAny(u8, inner, ";, ");
        while (it.next()) |tok| {
            if (tok.len > 1 and (tok[0] == '@' or tok[0] == '#')) {
                try keys.append(self.env.temp_alloc, try self.env.doc.dupeString(tok[1..]));
            }
        }
        if (keys.items.len == 0) return null;
        const doc_keys = try self.env.doc.nodeAllocator().dupe([]const u8, keys.items);
        _ = try self.pushExistingNode(.{
            .citation = .{
                .keys = doc_keys,
                .raw = try self.env.doc.dupeString(inner),
            },
        }, pos, close + 1);
        return close + 1;
    }

    fn applyExtendedAutolinks(self: *InlineState, nodes: *std.ArrayList(*Node)) ParseError!void {
        // Coalesce adjacent `.text` nodes so `&` and `_` inside URLs/emails are scanned together.
        var m_idx: usize = 0;
        while (m_idx + 1 < nodes.items.len) {
            if (nodes.items[m_idx].payload == .text and nodes.items[m_idx + 1].payload == .text) {
                var run_end = m_idx + 2;
                while (run_end < nodes.items.len and nodes.items[run_end].payload == .text) : (run_end += 1) {}
                var total_len: usize = 0;
                for (nodes.items[m_idx..run_end]) |tn| total_len += tn.payload.text.len;
                const buf = try self.env.doc.nodeAllocator().alloc(u8, total_len);
                var off: usize = 0;
                for (nodes.items[m_idx..run_end]) |tn| {
                    const s = tn.payload.text;
                    @memcpy(buf[off .. off + s.len], s);
                    off += s.len;
                }
                nodes.items[m_idx].payload = .{ .text = buf };
                var rem = run_end - 1;
                while (rem > m_idx) : (rem -= 1) {
                    _ = nodes.orderedRemove(rem);
                }
            }
            m_idx += 1;
        }

        var idx: usize = 0;
        while (idx < nodes.items.len) : (idx += 1) {
            const node = nodes.items[idx];
            if (node.payload == .link) continue; // Do not nest links inside links
            if (node.children.len > 0) {
                var child_list: std.ArrayList(*Node) = .empty;
                defer child_list.deinit(self.env.temp_alloc);
                try child_list.appendSlice(self.env.temp_alloc, node.children);
                try self.applyExtendedAutolinks(&child_list);
                try self.env.doc.setChildren(node, child_list.items);
                continue;
            }
            if (node.payload != .text) continue;
            const text = node.payload.text;
            var search_pos: usize = 0;
            const first_match = autolink_ext.findNextExtendedAutolink(text, search_pos) orelse continue;

            var replacement: std.ArrayList(*Node) = .empty;
            defer replacement.deinit(self.env.temp_alloc);

            var cur_match: ?autolink_ext.AutolinkSpan = first_match;
            while (cur_match) |m| {
                if (m.start > search_pos) {
                    try self.env.tracker.recordNode();
                    try replacement.append(self.env.temp_alloc, try self.env.doc.createNode(.{
                        .text = text[search_pos..m.start],
                    }, node.span));
                }
                const matched_text = text[m.start..m.end];
                const url_str = if (m.prepend_http)
                    try std.fmt.allocPrint(self.env.doc.nodeAllocator(), "http://{s}", .{matched_text})
                else if (m.prepend_mailto)
                    try std.fmt.allocPrint(self.env.doc.nodeAllocator(), "mailto:{s}", .{matched_text})
                else
                    matched_text;

                try self.env.tracker.recordNode();
                const lnk = try self.env.doc.createNode(.{
                    .link = .{ .url = url_str, .is_autolink = true },
                }, node.span);
                try self.env.tracker.recordNode();
                try self.env.doc.appendChild(lnk, try self.env.doc.createNode(.{ .text = matched_text }, node.span));
                try replacement.append(self.env.temp_alloc, lnk);

                search_pos = m.end;
                cur_match = autolink_ext.findNextExtendedAutolink(text, search_pos);
            }
            if (search_pos < text.len) {
                try self.env.tracker.recordNode();
                try replacement.append(self.env.temp_alloc, try self.env.doc.createNode(.{
                    .text = text[search_pos..],
                }, node.span));
            }

            // Replace node at idx with replacement slice
            _ = nodes.orderedRemove(idx);
            try nodes.insertSlice(self.env.temp_alloc, idx, replacement.items);
            idx += replacement.items.len - 1;
        }
    }

    fn applyAbbreviations(self: *InlineState, nodes: *std.ArrayList(*Node)) ParseError!void {
        var idx: usize = 0;
        while (idx < nodes.items.len) : (idx += 1) {
            const node = nodes.items[idx];
            if (node.payload == .link or node.payload == .abbreviation) continue;
            if (node.children.len > 0) {
                var child_list: std.ArrayList(*Node) = .empty;
                defer child_list.deinit(self.env.temp_alloc);
                try child_list.appendSlice(self.env.temp_alloc, node.children);
                try self.applyAbbreviations(&child_list);
                try self.env.doc.setChildren(node, child_list.items);
                continue;
            }
            if (node.payload != .text) continue;
            const text = node.payload.text;

            var matched_abbr: ?document_mod.AbbreviationEntry = null;
            var match_pos: usize = std.math.maxInt(usize);
            for (self.env.doc.abbreviations) |entry| {
                var search: usize = 0;
                while (std.mem.indexOfPos(u8, text, search, entry.abbr)) |found| {
                    const left_ok = (found == 0 or !std.ascii.isAlphanumeric(text[found - 1]));
                    const right_idx = found + entry.abbr.len;
                    const right_ok = (right_idx == text.len or !std.ascii.isAlphanumeric(text[right_idx]));
                    if (left_ok and right_ok) {
                        if (found < match_pos) {
                            match_pos = found;
                            matched_abbr = entry;
                        }
                        break;
                    }
                    search = found + 1;
                }
            }
            const abbr = matched_abbr orelse continue;
            var repl: std.ArrayList(*Node) = .empty;
            defer repl.deinit(self.env.temp_alloc);

            if (match_pos > 0) {
                try self.env.tracker.recordNode();
                try repl.append(self.env.temp_alloc, try self.env.doc.createNode(.{ .text = text[0..match_pos] }, node.span));
            }
            try self.env.tracker.recordNode();
            try repl.append(self.env.temp_alloc, try self.env.doc.createNode(.{
                .abbreviation = .{ .abbr = abbr.abbr, .expansion = abbr.expansion },
            }, node.span));
            const after_pos = match_pos + abbr.abbr.len;
            if (after_pos < text.len) {
                try self.env.tracker.recordNode();
                try repl.append(self.env.temp_alloc, try self.env.doc.createNode(.{ .text = text[after_pos..] }, node.span));
            }

            _ = nodes.orderedRemove(idx);
            try nodes.insertSlice(self.env.temp_alloc, idx, repl.items);
            idx += if (match_pos > 0) @as(usize, 1) else @as(usize, 0);
        }
    }

    fn mergeAdjacentText(self: *InlineState, input: []*Node) ParseError![]*Node {
        var out: std.ArrayList(*Node) = .empty;
        defer out.deinit(self.env.temp_alloc);

        var i: usize = 0;
        while (i < input.len) {
            const node = input[i];
            if (node.payload == .text) {
                if (i + 1 < input.len and input[i + 1].payload == .text) {
                    var buf: std.Io.Writer.Allocating = .init(self.env.doc.nodeAllocator());
                    errdefer buf.deinit();
                    var span = node.span;
                    while (i < input.len and input[i].payload == .text) : (i += 1) {
                        buf.writer.writeAll(input[i].payload.text) catch return error.OutOfMemory;
                        span = span.merge(input[i].span);
                    }
                    const merged = try self.env.doc.createNode(.{
                        .text = buf.toOwnedSlice() catch return error.OutOfMemory,
                    }, span);
                    try out.append(self.env.temp_alloc, merged);
                    continue;
                }
            }
            if (node.children.len > 0) {
                const merged_children = try self.mergeAdjacentText(node.children);
                node.children = merged_children;
            }
            try out.append(self.env.temp_alloc, node);
            i += 1;
        }
        return try self.env.doc.nodeAllocator().dupe(*Node, out.items);
    }
};

/// Parses inline Markdown content `subject` into an arena-owned slice of AST nodes.
pub fn parseInlines(
    env: *const InlineParserEnv,
    subject: []const u8,
    base_span: SourceSpan,
) ParseError![]*Node {
    if (subject.len == 0) return &.{};
    var state = InlineState{
        .env = env,
        .subject = subject,
        .base_span = base_span,
    };
    defer state.deinit();
    return try state.parse();
}

fn tryMatchUriAutolink(s: []const u8) ?usize {
    // s[0] == '<'
    if (s.len < 4 or !std.ascii.isAlphabetic(s[1])) return null;
    var i: usize = 2;
    while (i < s.len and i < 34) : (i += 1) {
        const c = s[i];
        if (c == ':') break;
        if (!std.ascii.isAlphanumeric(c) and c != '+' and c != '.' and c != '-') return null;
    }
    if (i < 3 or i >= s.len or s[i] != ':') return null;
    i += 1;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '>') return i + 1;
        if (c == '<' or c <= 0x20 or c == 0x7F) return null;
    }
    return null;
}

fn tryMatchEmailAutolink(s: []const u8) ?usize {
    if (s.len < 5) return null;
    var i: usize = 1;
    var local_len: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '@') break;
        const ok = std.ascii.isAlphanumeric(c) or switch (c) {
            '.', '!', '#', '$', '%', '&', '\'', '*', '+', '/', '=', '?', '^', '_', '`', '{', '|', '}', '~', '-' => true,
            else => false,
        };
        if (!ok) return null;
        local_len += 1;
    }
    if (local_len == 0 or i >= s.len or s[i] != '@') return null;
    i += 1;

    var label_len: usize = 0;
    var last_char: u8 = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '>') {
            if (label_len == 0 or label_len > 63 or last_char == '-') return null;
            return i + 1;
        }
        if (c == '.') {
            if (label_len == 0 or label_len > 63 or last_char == '-') return null;
            label_len = 0;
            last_char = 0;
            continue;
        }
        if (!std.ascii.isAlphanumeric(c) and c != '-') return null;
        if (label_len == 0 and c == '-') return null;
        label_len += 1;
        if (label_len > 63) return null;
        last_char = c;
    }
    return null;
}

/// Matches CommonMark 6.10 inline raw HTML tags, comments, PIs, declarations, and CDATA.
pub fn tryMatchInlineHtml(s: []const u8) ?usize {
    if (s.len < 3 or s[0] != '<') return null;

    // Comment `<!-- ... -->` (CommonMark 0.31.2)
    if (std.mem.startsWith(u8, s, "<!--")) {
        if (std.mem.startsWith(u8, s, "<!-->")) return 5;
        if (std.mem.startsWith(u8, s, "<!--->")) return 6;
        if (std.mem.startsWith(u8, s, "<!---->")) return 7;
        if (s.len >= 5 and (s[4] == '>' or std.mem.startsWith(u8, s[4..], "->"))) return null;
        if (std.mem.indexOfPos(u8, s, 4, "-->")) |end| return end + 3;
        return null;
    }
    // Processing instruction `<? ... ?>`
    if (std.mem.startsWith(u8, s, "<?")) {
        if (std.mem.indexOfPos(u8, s, 2, "?>")) |end| return end + 2;
        return null;
    }
    // CDATA `<![CDATA[ ... ]]>`
    if (std.mem.startsWith(u8, s, "<![CDATA[")) {
        if (std.mem.indexOfPos(u8, s, 9, "]]>")) |end| return end + 3;
        return null;
    }
    // Declaration `<!ALPHA ... >`
    if (s.len >= 4 and s[1] == '!' and std.ascii.isAlphabetic(s[2])) {
        var i: usize = 3;
        while (i < s.len and std.ascii.isAlphabetic(s[i])) : (i += 1) {}
        while (i < s.len) : (i += 1) {
            if (s[i] == '>') return i + 1;
        }
        return null;
    }
    // Closing tag `</tagname ws*>`
    if (s.len >= 4 and s[1] == '/' and std.ascii.isAlphabetic(s[2])) {
        var i: usize = 3;
        while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '-')) : (i += 1) {}
        while (i < s.len and unicode.isAsciiWhitespace(s[i])) : (i += 1) {}
        if (i < s.len and s[i] == '>') return i + 1;
        return null;
    }
    // Open tag `<tagname (attr)* ws* /?>`
    if (std.ascii.isAlphabetic(s[1])) {
        var i: usize = 2;
        while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '-')) : (i += 1) {}
        while (i < s.len) {
            var ws: usize = 0;
            while (i < s.len and unicode.isAsciiWhitespace(s[i])) : ({
                i += 1;
                ws += 1;
            }) {}
            if (i < s.len and s[i] == '>') return i + 1;
            if (i + 1 < s.len and s[i] == '/' and s[i + 1] == '>') return i + 2;
            if (ws == 0) return null;
            // Attribute name: [A-Za-z_:][A-Za-z0-9_.:-]*
            if (i >= s.len or (!std.ascii.isAlphabetic(s[i]) and s[i] != '_' and s[i] != ':')) return null;
            i += 1;
            while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '_' or s[i] == '.' or s[i] == ':' or s[i] == '-')) : (i += 1) {}
            // Optional attribute value specification
            var j = i;
            while (j < s.len and unicode.isAsciiWhitespace(s[j])) : (j += 1) {}
            if (j < s.len and s[j] == '=') {
                j += 1;
                while (j < s.len and unicode.isAsciiWhitespace(s[j])) : (j += 1) {}
                if (j >= s.len) return null;
                if (s[j] == '"' or s[j] == '\'') {
                    const q = s[j];
                    j += 1;
                    while (j < s.len and s[j] != q) : (j += 1) {}
                    if (j >= s.len) return null;
                    i = j + 1;
                } else {
                    const v_start = j;
                    while (j < s.len and !unicode.isAsciiWhitespace(s[j]) and s[j] != '"' and s[j] != '\'' and s[j] != '=' and s[j] != '<' and s[j] != '>' and s[j] != '`') : (j += 1) {}
                    if (j == v_start) return null;
                    i = j;
                }
            }
        }
    }
    return null;
}

fn tryParseInlineRawTex(s: []const u8) ?usize {
    if (s.len < 3 or s[0] != '\\' or !std.ascii.isAlphabetic(s[1])) return null;
    var i: usize = 1;
    while (i < s.len and (std.ascii.isAlphabetic(s[i]) or s[i] == '*')) : (i += 1) {}
    const cmd = s[1..i];

    // Check `\begin{env}...\end{env}`
    if (std.mem.eql(u8, cmd, "begin") and i < s.len and s[i] == '{') {
        const close_env = std.mem.indexOfScalarPos(u8, s, i + 1, '}') orelse return null;
        const env_name = s[i + 1 .. close_env];
        if (env_name.len == 0) return null;
        var scan: usize = close_env + 1;
        while (std.mem.indexOfPos(u8, s, scan, "\\end{")) |end_pos| {
            const name_start = end_pos + 5;
            if (name_start + env_name.len < s.len and
                std.mem.eql(u8, s[name_start .. name_start + env_name.len], env_name) and
                s[name_start + env_name.len] == '}')
            {
                return name_start + env_name.len + 1;
            }
            scan = end_pos + 5;
        }
        return null;
    }

    // Check optional `[...]` followed by at least one `{...}` group
    while (i < s.len and s[i] == '[') {
        const close_sq = std.mem.indexOfScalarPos(u8, s, i + 1, ']') orelse return null;
        i = close_sq + 1;
    }
    if (i >= s.len or s[i] != '{') return null;
    while (i < s.len and s[i] == '{') {
        var depth: usize = 1;
        i += 1;
        while (i < s.len and depth > 0) : (i += 1) {
            if (s[i] == '\\' and i + 1 < s.len) {
                i += 1;
            } else if (s[i] == '{') {
                depth += 1;
            } else if (s[i] == '}') {
                depth -= 1;
            }
        }
        if (depth != 0) return null;
    }
    return i;
}

test "parseInlines handles emphasis, links, code spans, entities, and inline HTML" {
    const allocator = std.testing.allocator;
    const doc = try Document.init(allocator);
    defer doc.deinit(allocator);

    var tracker = limits_mod.LimitTracker.init(.{});
    var diags: std.ArrayList(errors.Diagnostic) = .empty;
    defer diags.deinit(allocator);
    var cleanups: std.ArrayList(document_mod.ExtensionCleanup) = .empty;
    defer cleanups.deinit(allocator);
    var refs: std.StringHashMapUnmanaged(LinkReference) = .empty;
    defer refs.deinit(allocator);

    const env = InlineParserEnv.init(&doc, config_mod.resolve(.{}), allocator, allocator, &tracker, &diags, &cleanups, &refs);
    const nodes = try parseInlines(&env, "*hello **world*** &amp; `a` [link](https://ziglang.org)", .{});

    try std.testing.expectEqual(node_type.NodeKind.emphasis, nodes[0].kind());
    try std.testing.expectEqual(node_type.NodeKind.code_inline, nodes[2].kind());
    try std.testing.expectEqual(node_type.NodeKind.link, nodes[4].kind());
}
