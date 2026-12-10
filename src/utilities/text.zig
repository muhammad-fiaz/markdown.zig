//! String, slugification, and line-oriented text helpers.

const std = @import("std");
const unicode = @import("unicode.zig");

/// Trims leading and trailing ASCII spaces and tabs.
pub fn trimAsciiSpacesTabs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t");
}

/// Trims leading and trailing CommonMark ASCII whitespace (`' '`, `'\t'`, `'\n'`, `0x0B`, `0x0C`, `'\r'`).
pub fn trimWhitespace(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, &std.ascii.whitespace);
}

/// Case-insensitive ASCII slice comparison.
pub fn eqlIgnoreCaseAscii(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(a, b);
}

/// Case-insensitive ASCII prefix check.
pub fn startsWithIgnoreCaseAscii(haystack: []const u8, needle: []const u8) bool {
    return std.ascii.startsWithIgnoreCase(haystack, needle);
}

/// Heading slugification algorithm style.
pub const SlugStyle = enum {
    github,
    pandoc,
    kramdown,
};

/// Generates a heading slug into caller-provided `allocator` using `style`.
/// Caller owns the returned slice and must free it with `allocator`.
pub fn slugify(
    allocator: std.mem.Allocator,
    heading_text: []const u8,
    style: SlugStyle,
) std.mem.Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();

    switch (style) {
        .github => {
            var i: usize = 0;
            while (i < heading_text.len) {
                const d = unicode.decodeUtf8At(heading_text[i..]);
                i += d.byte_len;
                const cp = d.codepoint;
                if (cp == ' ') {
                    out.writer.writeByte('-') catch return error.OutOfMemory;
                } else if (cp == '-' or cp == '_') {
                    out.writer.writeByte(@intCast(cp)) catch return error.OutOfMemory;
                } else if (cp < 0x80) {
                    if (std.ascii.isAlphanumeric(@intCast(cp))) {
                        out.writer.writeByte(std.ascii.toLower(@intCast(cp))) catch return error.OutOfMemory;
                    }
                } else if (!unicode.isUnicodePunctuation(cp) and !unicode.isUnicodeWhitespace(cp)) {
                    unicode.writeCaseFoldedCodepoint(&out.writer, cp) catch return error.OutOfMemory;
                }
            }
        },
        .pandoc => {
            // Pandoc strips leading non-letters, replaces spaces with single '-', keeps letters/digits/_/-.
            var started = false;
            var pending_dash = false;
            var i: usize = 0;
            while (i < heading_text.len) {
                const d = unicode.decodeUtf8At(heading_text[i..]);
                i += d.byte_len;
                const cp = d.codepoint;
                const is_alnum = if (cp < 0x80) std.ascii.isAlphanumeric(@intCast(cp)) else (!unicode.isUnicodePunctuation(cp) and !unicode.isUnicodeWhitespace(cp));
                if (!started) {
                    const is_alpha = if (cp < 0x80) std.ascii.isAlphabetic(@intCast(cp)) else is_alnum;
                    if (is_alpha) {
                        started = true;
                        unicode.writeCaseFoldedCodepoint(&out.writer, cp) catch return error.OutOfMemory;
                    }
                    continue;
                }
                if (cp == ' ' or cp == '\t' or cp == '\n') {
                    pending_dash = true;
                } else if (is_alnum or cp == '_' or cp == '.' or cp == '-') {
                    if (pending_dash) {
                        out.writer.writeByte('-') catch return error.OutOfMemory;
                        pending_dash = false;
                    }
                    unicode.writeCaseFoldedCodepoint(&out.writer, cp) catch return error.OutOfMemory;
                }
            }
            if (out.writer.buffered().len == 0) {
                out.writer.writeAll("section") catch return error.OutOfMemory;
            }
        },
        .kramdown => {
            var pending_dash = false;
            var started = false;
            var i: usize = 0;
            while (i < heading_text.len) {
                const d = unicode.decodeUtf8At(heading_text[i..]);
                i += d.byte_len;
                const cp = d.codepoint;
                if (cp == ' ' or cp == '\t' or cp == '\n') {
                    if (started) pending_dash = true;
                } else if (cp < 0x80 and (std.ascii.isAlphanumeric(@intCast(cp)) or cp == '-' or cp == '_')) {
                    if (pending_dash) {
                        out.writer.writeByte('-') catch return error.OutOfMemory;
                        pending_dash = false;
                    }
                    started = true;
                    out.writer.writeByte(std.ascii.toLower(@intCast(cp))) catch return error.OutOfMemory;
                } else if (cp >= 0x80 and !unicode.isUnicodePunctuation(cp) and !unicode.isUnicodeWhitespace(cp)) {
                    if (pending_dash) {
                        out.writer.writeByte('-') catch return error.OutOfMemory;
                        pending_dash = false;
                    }
                    started = true;
                    unicode.writeCaseFoldedCodepoint(&out.writer, cp) catch return error.OutOfMemory;
                }
            }
        },
    }

    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Checks if a byte is a valid XML/HTML ASCII tag name start character.
pub fn isTagStartChar(c: u8) bool {
    return std.ascii.isAlphabetic(c);
}

/// Checks if a byte is a valid HTML tag name continuation character.
pub fn isTagNameChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '-';
}

/// Splits a raw input slice into lines without allocating, advancing `cursor` past `\n`, `\r\n`, or `\r`.
pub fn nextLine(source: []const u8, cursor: *usize) ?struct {
    content: []const u8,
    start_offset: usize,
    end_offset: usize, // includes line ending if present
} {
    if (cursor.* >= source.len) return null;
    const start = cursor.*;
    var i = start;
    while (i < source.len and source[i] != '\n' and source[i] != '\r') : (i += 1) {}
    const content = source[start..i];
    if (i < source.len) {
        if (source[i] == '\r' and i + 1 < source.len and source[i + 1] == '\n') {
            cursor.* = i + 2;
        } else {
            cursor.* = i + 1;
        }
    } else {
        cursor.* = i;
    }
    return .{
        .content = content,
        .start_offset = start,
        .end_offset = cursor.*,
    };
}

test "slugify produces expected GitHub, Pandoc, and Kramdown IDs" {
    const allocator = std.testing.allocator;

    const gh = try slugify(allocator, "Hello, World! (v2.0)", .github);
    defer allocator.free(gh);
    try std.testing.expectEqualStrings("hello-world-v20", gh);

    const pd = try slugify(allocator, "1.2 Hello   World!", .pandoc);
    defer allocator.free(pd);
    try std.testing.expectEqualStrings("hello-world", pd);

    const kr = try slugify(allocator, "  Section One  ", .kramdown);
    defer allocator.free(kr);
    try std.testing.expectEqualStrings("section-one", kr);
}

test "nextLine handles LF, CRLF, and CR line endings" {
    const input = "a\nb\r\nc\rd";
    var cursor: usize = 0;
    try std.testing.expectEqualStrings("a", nextLine(input, &cursor).?.content);
    try std.testing.expectEqualStrings("b", nextLine(input, &cursor).?.content);
    try std.testing.expectEqualStrings("c", nextLine(input, &cursor).?.content);
    try std.testing.expectEqualStrings("d", nextLine(input, &cursor).?.content);
    try std.testing.expect(nextLine(input, &cursor) == null);
}
