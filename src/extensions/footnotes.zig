//! Footnote definitions (`[^id]: ...`) and references (`[^id]`) helpers and numbering.

const std = @import("std");
const ast_doc = @import("../ast/document.zig");
const node_mod = @import("../ast/node.zig");
const text_util = @import("../utilities/text.zig");

pub const Document = ast_doc.Document;
pub const FootnoteEntry = ast_doc.FootnoteEntry;
pub const Node = node_mod.Node;

/// Checks if a line starts a footnote definition (`[^label]: ...`), returning label and content start byte offset.
pub fn matchFootnoteDefinitionStart(trimmed_line: []const u8) ?struct { label: []const u8, after_colon: usize } {
    if (trimmed_line.len < 5 or trimmed_line[0] != '[' or trimmed_line[1] != '^') return null;
    var i: usize = 2;
    while (i < trimmed_line.len and trimmed_line[i] != ']') : (i += 1) {
        const c = trimmed_line[i];
        if (c == ' ' or c == '\t' or c == '[' or c == '\n') return null;
    }
    if (i == 2 or i + 1 >= trimmed_line.len or trimmed_line[i] != ']' or trimmed_line[i + 1] != ':') return null;
    return .{
        .label = trimmed_line[2..i],
        .after_colon = i + 2,
    };
}

/// Checks if `input` at byte 0 starts an inline footnote reference `[^label]`.
pub fn matchFootnoteReference(input: []const u8) ?struct { label: []const u8, consumed: usize } {
    if (input.len < 4 or input[0] != '[' or input[1] != '^') return null;
    var i: usize = 2;
    while (i < input.len and input[i] != ']') : (i += 1) {
        const c = input[i];
        if (c == ' ' or c == '\t' or c == '\n' or c == '[') return null;
    }
    if (i == 2 or i >= input.len or input[i] != ']') return null;
    // Do not match if followed by `:` (definition) or `(` (regular link)
    if (i + 1 < input.len and (input[i + 1] == ':' or input[i + 1] == '(')) return null;
    return .{
        .label = input[2..i],
        .consumed = i + 1,
    };
}

/// Assigns 1-based reference numbers to footnotes in order of first inline reference.
pub fn resolveFootnoteNumbers(allocator: std.mem.Allocator, doc: *Document) std.mem.Allocator.Error!void {
    if (doc.footnotes.len == 0) return;

    const mutable_footnotes = try doc.nodeAllocator().dupe(FootnoteEntry, doc.footnotes);
    var next_index: usize = 1;

    var stack: std.ArrayList(*Node) = .empty;
    defer stack.deinit(allocator);
    try stack.append(allocator, doc.root);

    while (stack.pop()) |node| {
        if (node.payload == .footnote_reference) {
            const label = node.payload.footnote_reference.label;
            for (mutable_footnotes) |*fn_entry| {
                if (std.mem.eql(u8, fn_entry.label, label)) {
                    if (fn_entry.index == 0) {
                        fn_entry.index = next_index;
                        fn_entry.node.payload.footnote_definition.index = next_index;
                        next_index += 1;
                    }
                    node.payload.footnote_reference.index = fn_entry.index;
                    break;
                }
            }
        }
        var i: usize = node.children.len;
        while (i > 0) {
            i -= 1;
            try stack.append(allocator, node.children[i]);
        }
    }

    doc.footnotes = mutable_footnotes;
}

test "footnote matchers recognize definitions and references" {
    const def = matchFootnoteDefinitionStart("[^note-1]: Footnote text").?;
    try std.testing.expectEqualStrings("note-1", def.label);

    const ref = matchFootnoteReference("[^note-1] rest").?;
    try std.testing.expectEqualStrings("note-1", ref.label);
    try std.testing.expectEqual(@as(usize, 9), ref.consumed);

    try std.testing.expect(matchFootnoteReference("[^a b]") == null);
}
