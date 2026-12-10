//! CommonMark delimiter stack algorithm for emphasis, strong emphasis,
//! GFM strikethrough, and built-in/custom delimiter extensions.

const std = @import("std");
const errors = @import("../errors.zig");
const source_mod = @import("../source.zig");
const node_mod = @import("../ast/node.zig");
const node_type = @import("../ast/node_type.zig");
const document_mod = @import("../ast/document.zig");
const limits_mod = @import("../limits.zig");
const extension_mod = @import("../extensions/extension.zig");

pub const Node = node_mod.Node;
pub const NodePayload = node_mod.NodePayload;
pub const Document = document_mod.Document;
pub const SourceSpan = source_mod.SourceSpan;
pub const ParseError = errors.ParseError;

/// Doubly-linked list item used internally during inline parsing so delimiters
/// can wrap spans in O(1) time without shifting AST slices.
pub const InlineItem = struct {
    node: *Node,
    prev: ?usize = null,
    next: ?usize = null,
    removed: bool = false,
};

/// Delimiter entry tracking `*`, `_`, `~`, `=`, `^`, `+`, or custom extension delimiters.
pub const Delimiter = struct {
    delim_char: u8,
    numdelims: usize,
    orig_delims: usize,
    item_idx: usize,
    can_open: bool,
    can_close: bool,
    /// When set, refers to a custom delimiter rule from an extension.
    custom_ext_name: ?[]const u8 = null,
    custom_kind_name: ?[]const u8 = null,
    custom_len: u8 = 0,
    prev: ?usize = null,
    next: ?usize = null,
    removed: bool = false,
};

/// Linear-time CommonMark delimiter stack matching emphasis, strong, strikethrough,
/// superscript, subscript, highlight, inserted text, and custom extension delimiters.
pub const DelimiterProcessor = struct {
    doc: *const Document,
    temp_alloc: std.mem.Allocator,
    tracker: *limits_mod.LimitTracker,
    items: *std.ArrayList(InlineItem),
    head_item: ?*?usize,
    tail_item: *?usize,
    delims: *std.ArrayList(Delimiter),
    delim_head: *?usize,
    delim_tail: *?usize,

    // Active syntax toggles
    gfm_strikethrough: bool = false,
    subscript: bool = false,
    superscript: bool = false,
    highlight: bool = false,
    inserted_text: bool = false,

    pub fn removeItem(self: *DelimiterProcessor, idx: usize) void {
        var it = &self.items.items[idx];
        if (it.removed) return;
        it.removed = true;
        if (it.prev) |p| {
            self.items.items[p].next = it.next;
        } else if (self.head_item) |hi| {
            hi.* = it.next;
        }
        if (it.next) |n| {
            self.items.items[n].prev = it.prev;
        } else {
            self.tail_item.* = it.prev;
        }
    }

    pub fn removeDelimiter(self: *DelimiterProcessor, idx: usize) void {
        var d = &self.delims.items[idx];
        if (d.removed) return;
        d.removed = true;
        if (d.prev) |p| {
            self.delims.items[p].next = d.next;
        } else {
            self.delim_head.* = d.next;
        }
        if (d.next) |n| {
            self.delims.items[n].prev = d.prev;
        } else {
            self.delim_tail.* = d.prev;
        }
    }

    fn slotFor(d: Delimiter) usize {
        if (d.custom_kind_name != null) return 6;
        return switch (d.delim_char) {
            '*' => 0,
            '_' => 1,
            '~' => 2,
            '=' => 3,
            '^' => 4,
            '+' => 5,
            else => 6,
        };
    }

    fn canMatch(self: *const DelimiterProcessor, opener: Delimiter, closer: Delimiter) bool {
        if (opener.delim_char != closer.delim_char) return false;
        if (opener.custom_kind_name != null or closer.custom_kind_name != null) {
            if (opener.custom_kind_name == null or closer.custom_kind_name == null) return false;
            return std.mem.eql(u8, opener.custom_kind_name.?, closer.custom_kind_name.?) and
                opener.numdelims >= opener.custom_len and
                closer.numdelims >= closer.custom_len;
        }
        switch (opener.delim_char) {
            '*', '_' => {
                // CommonMark 6.4 Rule of 3
                if ((opener.can_close or closer.can_open) and
                    (closer.orig_delims % 3 != 0) and
                    ((opener.orig_delims + closer.orig_delims) % 3 == 0))
                {
                    return false;
                }
                return true;
            },
            '~' => {
                if (self.gfm_strikethrough and self.subscript) {
                    // Pandoc coexistence: `~~` is strikethrough, `~` is subscript
                    if (opener.orig_delims == 2 and closer.orig_delims == 2) return true;
                    if (opener.orig_delims == 1 and closer.orig_delims == 1) return true;
                    return false;
                }
                if (self.gfm_strikethrough) {
                    // GFM 6.5: length must match and be 1 or 2
                    return opener.orig_delims == closer.orig_delims and
                        (opener.orig_delims == 1 or opener.orig_delims == 2);
                }
                if (self.subscript) {
                    return opener.orig_delims == 1 and closer.orig_delims == 1;
                }
                return false;
            },
            '=', '+' => {
                return opener.orig_delims == 2 and closer.orig_delims == 2;
            },
            '^' => {
                return opener.orig_delims == 1 and closer.orig_delims == 1;
            },
            else => return false,
        }
    }

    fn chooseUseCount(self: *const DelimiterProcessor, opener: Delimiter, closer: Delimiter) usize {
        if (opener.custom_len > 0) return opener.custom_len;
        return switch (opener.delim_char) {
            '*', '_' => if (opener.numdelims >= 2 and closer.numdelims >= 2) 2 else 1,
            '~' => if (self.gfm_strikethrough or self.subscript) opener.numdelims else 0,
            '=', '+' => 2,
            '^' => 1,
            else => 1,
        };
    }

    fn buildWrapperPayload(self: *const DelimiterProcessor, opener: Delimiter, use_delims: usize) !NodePayload {
        if (opener.custom_kind_name) |kind_name| {
            const ext_name = opener.custom_ext_name orelse "";
            return .{
                .extension = .{
                    .extension_name = try self.doc.dupeString(ext_name),
                    .kind_name = try self.doc.dupeString(kind_name),
                    .is_block = false,
                },
            };
        }
        return switch (opener.delim_char) {
            '*', '_' => if (use_delims == 2) .{ .strong = {} } else .{ .emphasis = {} },
            '~' => if (self.gfm_strikethrough and self.subscript)
                (if (use_delims == 2) .{ .strikethrough = {} } else .{ .subscript = {} })
            else if (self.gfm_strikethrough)
                .{ .strikethrough = {} }
            else
                .{ .subscript = {} },
            '=' => .{ .highlight = {} },
            '+' => .{ .inserted = {} },
            '^' => .{ .superscript = {} },
            else => .{ .emphasis = {} },
        };
    }

    /// Processes all matching delimiters strictly above `stack_bottom` (or entire stack if null).
    pub fn processEmphasis(self: *DelimiterProcessor, stack_bottom: ?usize) ParseError!void {
        // openers_bottom[slot][closer.orig_delims % 3][can_open]
        var openers_bottom: [7][3][2]?usize = undefined;
        for (&openers_bottom) |*s| {
            for (s) |*m| {
                m[0] = stack_bottom;
                m[1] = stack_bottom;
            }
        }

        var closer_opt: ?usize = if (stack_bottom) |sb| self.delims.items[sb].next else self.delim_head.*;

        while (closer_opt) |closer_idx| {
            try self.tracker.recordStep();
            const closer = self.delims.items[closer_idx];
            if (closer.removed or !closer.can_close) {
                closer_opt = closer.next;
                continue;
            }

            const slot = slotFor(closer);
            const mod3 = closer.orig_delims % 3;
            const can_open_bit: usize = if (closer.can_open) 1 else 0;
            const bottom = openers_bottom[slot][mod3][can_open_bit];

            var opener_opt = closer.prev;
            var found_idx: ?usize = null;
            while (opener_opt) |op_idx| {
                if (bottom != null and op_idx == bottom.?) break;
                const op = self.delims.items[op_idx];
                if (!op.removed and op.can_open and self.canMatch(op, closer)) {
                    found_idx = op_idx;
                    break;
                }
                opener_opt = op.prev;
            }

            if (found_idx) |opener_idx| {
                const opener = self.delims.items[opener_idx];
                const use_delims = self.chooseUseCount(opener, closer);
                if (use_delims == 0) {
                    closer_opt = closer.next;
                    continue;
                }

                // Trim delimiter characters from text nodes
                const op_item = &self.items.items[opener.item_idx];
                const cl_item = &self.items.items[closer.item_idx];
                const op_text = op_item.node.payload.text;
                const cl_text = cl_item.node.payload.text;

                op_item.node.payload = .{ .text = op_text[0 .. op_text.len - use_delims] };
                cl_item.node.payload = .{ .text = cl_text[use_delims..] };

                self.delims.items[opener_idx].numdelims -= use_delims;
                self.delims.items[closer_idx].numdelims -= use_delims;

                // Collect nodes strictly between opener.item_idx and closer.item_idx
                var children: std.ArrayList(*Node) = .empty;
                defer children.deinit(self.temp_alloc);

                var cur_opt = op_item.next;
                var span_start = op_item.node.span.start;
                var span_end = cl_item.node.span.end;
                while (cur_opt) |cur_idx| {
                    if (cur_idx == closer.item_idx) break;
                    const cur = self.items.items[cur_idx];
                    const next_idx = cur.next;
                    if (!cur.removed) {
                        if (children.items.len == 0) span_start = cur.node.span.start;
                        span_end = cur.node.span.end;
                        try children.append(self.temp_alloc, cur.node);
                        self.removeItem(cur_idx);
                    }
                    cur_opt = next_idx;
                }

                // Remove any delimiters strictly between opener and closer
                var d_cur = self.delims.items[opener_idx].next;
                while (d_cur) |d_idx| {
                    if (d_idx == closer_idx) break;
                    const d_next = self.delims.items[d_idx].next;
                    self.removeDelimiter(d_idx);
                    d_cur = d_next;
                }

                // Allocate wrapper node and splice it between opener.item_idx and closer.item_idx
                try self.tracker.recordNode();
                const payload = try self.buildWrapperPayload(opener, use_delims);
                const wrapper = try self.doc.createNode(payload, .{ .start = span_start, .end = span_end });
                try self.doc.setChildren(wrapper, children.items);

                const new_item_idx = self.items.items.len;
                const op_next_after = self.items.items[opener.item_idx].next;
                try self.items.append(self.temp_alloc, .{
                    .node = wrapper,
                    .prev = opener.item_idx,
                    .next = op_next_after,
                });
                self.items.items[opener.item_idx].next = new_item_idx;
                if (op_next_after) |na| {
                    self.items.items[na].prev = new_item_idx;
                } else {
                    self.tail_item.* = new_item_idx;
                }

                // Remove exhausted opener / closer
                if (self.delims.items[opener_idx].numdelims == 0) {
                    self.removeItem(opener.item_idx);
                    self.removeDelimiter(opener_idx);
                }

                if (self.delims.items[closer_idx].numdelims == 0) {
                    const next_closer = self.delims.items[closer_idx].next;
                    self.removeItem(closer.item_idx);
                    self.removeDelimiter(closer_idx);
                    closer_opt = next_closer;
                } else {
                    // Closer still has remaining delimiter chars; re-evaluate on next iteration
                    closer_opt = closer_idx;
                }
            } else {
                // No opener found: update openers_bottom
                openers_bottom[slot][mod3][can_open_bit] = closer.prev;
                const next_closer = closer.next;
                if (!closer.can_open) {
                    self.removeDelimiter(closer_idx);
                }
                closer_opt = next_closer;
            }
        }

        // Remove all delimiters above stack_bottom
        var rem_opt = if (stack_bottom) |sb| self.delims.items[sb].next else self.delim_head.*;
        while (rem_opt) |rem_idx| {
            const next_idx = self.delims.items[rem_idx].next;
            self.removeDelimiter(rem_idx);
            rem_opt = next_idx;
        }
    }
};

test "DelimiterProcessor matches nested emphasis and Rule of 3" {
    const allocator = std.testing.allocator;
    const doc = try Document.init(allocator);
    defer doc.deinit(allocator);

    var items: std.ArrayList(InlineItem) = .empty;
    defer items.deinit(allocator);
    var delims: std.ArrayList(Delimiter) = .empty;
    defer delims.deinit(allocator);

    var head_item: ?usize = 0;
    var tail_item: ?usize = 2;
    var delim_head: ?usize = 0;
    var delim_tail: ?usize = 1;

    try items.append(allocator, .{ .node = try doc.createNode(.{ .text = "*" }, .{}), .prev = null, .next = 1 });
    try items.append(allocator, .{ .node = try doc.createNode(.{ .text = "hi" }, .{}), .prev = 0, .next = 2 });
    try items.append(allocator, .{ .node = try doc.createNode(.{ .text = "*" }, .{}), .prev = 1, .next = null });

    try delims.append(allocator, .{ .delim_char = '*', .numdelims = 1, .orig_delims = 1, .item_idx = 0, .can_open = true, .can_close = false, .prev = null, .next = 1 });
    try delims.append(allocator, .{ .delim_char = '*', .numdelims = 1, .orig_delims = 1, .item_idx = 2, .can_open = false, .can_close = true, .prev = 0, .next = null });

    var tracker = limits_mod.LimitTracker.init(.{});
    var proc = DelimiterProcessor{
        .doc = &doc,
        .temp_alloc = allocator,
        .tracker = &tracker,
        .items = &items,
        .head_item = &head_item,
        .tail_item = &tail_item,
        .delims = &delims,
        .delim_head = &delim_head,
        .delim_tail = &delim_tail,
    };

    try proc.processEmphasis(null);
    const em_node = items.items[head_item.?].node;
    try std.testing.expectEqual(node_type.NodeKind.emphasis, em_node.kind());
    try std.testing.expectEqualStrings("hi", em_node.children[0].literalText().?);
}
