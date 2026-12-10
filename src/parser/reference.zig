//! CommonMark link reference label normalization and link reference definition parsing.

const std = @import("std");
const unicode = @import("../utilities/unicode.zig");
const escapes = @import("escapes.zig");
const limits_mod = @import("../limits.zig");
const source_mod = @import("../source.zig");

pub const SourceSpan = source_mod.SourceSpan;

/// Parsed link reference definition (`[label]: url "title"`).
pub const ParsedReference = struct {
    normalized_label: []const u8,
    raw_label: []const u8,
    url: []const u8,
    title: ?[]const u8,
    consumed_bytes: usize,
};

/// Normalizes a CommonMark link label:
/// strips leading/trailing whitespace, collapses internal whitespace runs
/// to a single ASCII space `' '`, and applies full Unicode case folding.
/// Caller owns the returned slice allocated with `allocator`.
pub fn normalizeLabel(allocator: std.mem.Allocator, raw: []const u8) std.mem.Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();

    var i: usize = 0;
    // Skip leading whitespace
    while (i < raw.len and unicode.isAsciiWhitespace(raw[i])) : (i += 1) {}

    var pending_space = false;
    while (i < raw.len) {
        const b = raw[i];
        if (unicode.isAsciiWhitespace(b)) {
            pending_space = true;
            i += 1;
            continue;
        }
        if (pending_space and out.writer.buffered().len > 0) {
            out.writer.writeByte(' ') catch return error.OutOfMemory;
        }
        pending_space = false;
        const d = unicode.decodeUtf8At(raw[i..]);
        unicode.writeCaseFoldedCodepoint(&out.writer, d.codepoint) catch return error.OutOfMemory;
        i += d.byte_len;
    }

    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Parses a link destination starting at `input[0]` (`<...>` or bare destination).
/// Returns null if invalid. Caller owns the unescaped `url` slice if returned.
pub fn parseLinkDestination(
    allocator: std.mem.Allocator,
    input: []const u8,
) std.mem.Allocator.Error!?struct { url: []u8, consumed: usize } {
    if (input.len == 0) return null;

    if (input[0] == '<') {
        var i: usize = 1;
        while (i < input.len) {
            const c = input[i];
            if (c == '>') {
                const raw_dest = input[1..i];
                const url = try escapes.unescapeString(allocator, raw_dest);
                return .{ .url = url, .consumed = i + 1 };
            }
            if (c == '<' or c == '\n' or c == '\r') return null;
            if (c == '\\' and i + 1 < input.len) {
                if (input[i + 1] == '\n' or input[i + 1] == '\r') return null;
                i += 2;
                continue;
            }
            i += 1;
        }
        return null;
    }

    // Bare destination
    var i: usize = 0;
    var paren_depth: usize = 0;
    while (i < input.len) {
        const c = input[i];
        if (c == ' ' or std.ascii.isControl(c)) break;
        if (c == '\\' and i + 1 < input.len and unicode.isAsciiPunctuation(input[i + 1])) {
            i += 2;
            continue;
        }
        if (c == '(') {
            paren_depth += 1;
            if (paren_depth > 32) return null;
            i += 1;
            continue;
        }
        if (c == ')') {
            if (paren_depth == 0) break;
            paren_depth -= 1;
            i += 1;
            continue;
        }
        i += 1;
    }
    if (i == 0 or paren_depth != 0) return null;
    const url = try escapes.unescapeString(allocator, input[0..i]);
    return .{ .url = url, .consumed = i };
}

/// Parses a CommonMark link title (`"..."`, `'...'`, or `(...)`) starting at `input[0]`.
pub fn parseLinkTitle(
    allocator: std.mem.Allocator,
    input: []const u8,
) std.mem.Allocator.Error!?struct { title: []u8, consumed: usize } {
    if (input.len < 2) return null;
    const open = input[0];
    const close: u8 = switch (open) {
        '"' => '"',
        '\'' => '\'',
        '(' => ')',
        else => return null,
    };

    var i: usize = 1;
    var line_blank = false;
    while (i < input.len) {
        const c = input[i];
        if (c == close) {
            const title = try escapes.unescapeString(allocator, input[1..i]);
            return .{ .title = title, .consumed = i + 1 };
        }
        if (open == '(' and c == '(') return null;
        if (c == '\\' and i + 1 < input.len and unicode.isAsciiPunctuation(input[i + 1])) {
            line_blank = false;
            i += 2;
            continue;
        }
        if (c == '\n') {
            if (line_blank) return null;
            line_blank = true;
        } else if (c != ' ' and c != '\t' and c != '\r') {
            line_blank = false;
        }
        i += 1;
    }
    return null;
}

/// Parses a link label `[...]` starting at `input[0] == '['`.
/// Rejects empty labels, labels > 999 bytes, unescaped `[` / `]`, or whitespace-only labels.
pub fn parseLinkLabel(input: []const u8) ?struct { raw_label: []const u8, consumed: usize } {
    if (input.len < 2 or input[0] != '[') return null;
    var i: usize = 1;
    var has_non_ws = false;
    while (i < input.len) {
        if (i - 1 > 999) return null;
        const c = input[i];
        if (c == ']') {
            if (!has_non_ws) return null;
            return .{ .raw_label = input[1..i], .consumed = i + 1 };
        }
        if (c == '[') return null;
        if (c == '\\' and i + 1 < input.len and unicode.isAsciiPunctuation(input[i + 1])) {
            has_non_ws = true;
            i += 2;
            continue;
        }
        if (!unicode.isAsciiWhitespace(c)) has_non_ws = true;
        i += 1;
    }
    return null;
}

/// Attempts to parse one link reference definition at the beginning of `input`.
/// `input` must already be trimmed of up to 3 leading spaces at start of paragraph.
/// Returns null if `input` does not start with a valid link reference definition.
pub fn parseReferenceDefinition(
    allocator: std.mem.Allocator,
    input: []const u8,
) std.mem.Allocator.Error!?ParsedReference {
    var i: usize = 0;
    // Allow up to 3 leading spaces on subsequent lines
    var lead: usize = 0;
    while (i < input.len and input[i] == ' ' and lead < 3) : ({
        i += 1;
        lead += 1;
    }) {}
    if (i >= input.len or input[i] != '[') return null;

    const lbl = parseLinkLabel(input[i..]) orelse return null;
    i += lbl.consumed;
    if (i >= input.len or input[i] != ':') return null;
    i += 1;

    // Optional spaces/tabs and at most one line ending
    var newlines: usize = 0;
    while (i < input.len) {
        const c = input[i];
        if (c == ' ' or c == '\t') {
            i += 1;
        } else if (c == '\n') {
            if (newlines >= 1) return null;
            newlines += 1;
            i += 1;
        } else {
            break;
        }
    }

    const dest = (try parseLinkDestination(allocator, input[i..])) orelse return null;
    errdefer allocator.free(dest.url);
    i += dest.consumed;

    // Remember end of destination in case title fails after a newline (CommonMark Example 179!)
    const after_dest_pos = i;

    // Scan whitespace between destination and potential title
    var ws_before_title: usize = 0;
    var newline_before_title = false;
    var j = i;
    while (j < input.len) {
        const c = input[j];
        if (c == ' ' or c == '\t') {
            ws_before_title += 1;
            j += 1;
        } else if (c == '\n') {
            if (newline_before_title) break;
            newline_before_title = true;
            ws_before_title += 1;
            j += 1;
        } else {
            break;
        }
    }

    // Check trailing characters if we stopped at end of line / EOF without title
    if (j >= input.len or input[j] == '\n') {
        const consumed = if (j < input.len and input[j] == '\n') j + 1 else j;
        const norm = try normalizeLabel(allocator, lbl.raw_label);
        return .{
            .normalized_label = norm,
            .raw_label = lbl.raw_label,
            .url = dest.url,
            .title = null,
            .consumed_bytes = consumed,
        };
    }

    var title: ?[]u8 = null;
    var final_end: usize = 0;

    if (ws_before_title > 0) {
        if (try parseLinkTitle(allocator, input[j..])) |t| {
            var after_title = j + t.consumed;
            while (after_title < input.len and (input[after_title] == ' ' or input[after_title] == '\t')) : (after_title += 1) {}
            if (after_title >= input.len or input[after_title] == '\n') {
                title = t.title;
                final_end = if (after_title < input.len and input[after_title] == '\n') after_title + 1 else after_title;
            } else {
                allocator.free(t.title);
            }
        }
    }

    if (title == null) {
        // Title did not parse cleanly to end-of-line.
        // Per CommonMark Example 178 vs 179: if destination was followed by a newline,
        // the definition succeeds WITHOUT a title, ending at that newline!
        if (newline_before_title) {
            var nl_pos = after_dest_pos;
            while (nl_pos < input.len and (input[nl_pos] == ' ' or input[nl_pos] == '\t')) : (nl_pos += 1) {}
            if (nl_pos < input.len and input[nl_pos] == '\n') {
                final_end = nl_pos + 1;
            } else {
                allocator.free(dest.url);
                return null;
            }
        } else {
            allocator.free(dest.url);
            return null;
        }
    }

    errdefer if (title) |t| allocator.free(t);
    const norm = try normalizeLabel(allocator, lbl.raw_label);

    return .{
        .normalized_label = norm,
        .raw_label = lbl.raw_label,
        .url = dest.url,
        .title = title,
        .consumed_bytes = final_end,
    };
}

test "normalizeLabel and parseReferenceDefinition follow CommonMark 4.7" {
    const allocator = std.testing.allocator;

    const norm = try normalizeLabel(allocator, "  ΑΓΩ \n  Foo  ");
    defer allocator.free(norm);
    try std.testing.expectEqualStrings("\u{03B1}\u{03B3}\u{03C9} foo", norm);

    // Example 178: non-whitespace after title on same line invalidates ref def
    const ex178 = try parseReferenceDefinition(allocator, "[foo]: /url \"title\" ok\n");
    try std.testing.expect(ex178 == null);

    // Example 179: newline before invalid title line succeeds without title
    const ex179 = (try parseReferenceDefinition(allocator, "[foo]: /url\n\"title\" ok\n")).?;
    defer {
        allocator.free(ex179.normalized_label);
        allocator.free(ex179.url);
        if (ex179.title) |t| allocator.free(t);
    }
    try std.testing.expectEqualStrings("foo", ex179.normalized_label);
    try std.testing.expectEqualStrings("/url", ex179.url);
    try std.testing.expect(ex179.title == null);
    try std.testing.expectEqualStrings("\"title\" ok\n", "[foo]: /url\n\"title\" ok\n"[ex179.consumed_bytes..]);
}
