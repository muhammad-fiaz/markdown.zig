//! CommonMark backslash escape and HTML entity unescaping helpers.

const std = @import("std");
const unicode = @import("../utilities/unicode.zig");
const entities = @import("entities.zig");

/// Unescapes CommonMark backslash escapes (`\` followed by ASCII punctuation)
/// and HTML character references (`&...;`, `&#...;`) in `input`.
/// Caller owns the returned slice allocated from `allocator`.
pub fn unescapeString(allocator: std.mem.Allocator, input: []const u8) std.mem.Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();

    var i: usize = 0;
    while (i < input.len) {
        const c = input[i];
        if (c == '\\' and i + 1 < input.len and unicode.isAsciiPunctuation(input[i + 1])) {
            out.writer.writeByte(input[i + 1]) catch return error.OutOfMemory;
            i += 2;
            continue;
        }
        if (c == '&') {
            var scratch: [8]u8 = undefined;
            if (entities.decodeAt(input[i..], &scratch)) |dec| {
                out.writer.writeAll(dec.utf8) catch return error.OutOfMemory;
                i += dec.consumed;
                continue;
            }
        }
        out.writer.writeByte(c) catch return error.OutOfMemory;
        i += 1;
    }

    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Unescapes only backslash escapes (without decoding HTML entities).
pub fn unescapeBackslashesOnly(allocator: std.mem.Allocator, input: []const u8) std.mem.Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();

    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == '\\' and i + 1 < input.len and unicode.isAsciiPunctuation(input[i + 1])) {
            out.writer.writeByte(input[i + 1]) catch return error.OutOfMemory;
            i += 2;
        } else {
            out.writer.writeByte(input[i]) catch return error.OutOfMemory;
            i += 1;
        }
    }
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

test "unescapeString decodes backslash escapes and entities" {
    const allocator = std.testing.allocator;
    const result = try unescapeString(allocator, "/f&ouml;&ouml;\\*bar\\a");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("/f\u{00F6}\u{00F6}*bar\\a", result);
}
