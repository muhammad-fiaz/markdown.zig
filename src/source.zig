//! Source positions and spans for Markdown input tracking.

const std = @import("std");

/// A 0-based byte offset paired with 1-based line and column coordinates.
pub const SourcePosition = struct {
    byte_offset: usize = 0,
    line: usize = 1,
    column: usize = 1,
};

/// Half-open byte range `[start, end)` in the original Markdown input.
pub const SourceSpan = struct {
    start: SourcePosition = .{},
    end: SourcePosition = .{},

    /// Returns true if the span covers zero bytes.
    pub fn isEmpty(self: SourceSpan) bool {
        return self.start.byte_offset == self.end.byte_offset;
    }

    /// Returns the length in bytes covered by this span.
    pub fn byteLen(self: SourceSpan) usize {
        if (self.end.byte_offset <= self.start.byte_offset) return 0;
        return self.end.byte_offset - self.start.byte_offset;
    }

    /// Returns the union span covering `self` through `other`.
    pub fn merge(self: SourceSpan, other: SourceSpan) SourceSpan {
        const start = if (self.start.byte_offset <= other.start.byte_offset) self.start else other.start;
        const end = if (self.end.byte_offset >= other.end.byte_offset) self.end else other.end;
        return .{ .start = start, .end = end };
    }
};

test "SourceSpan byteLen and merge" {
    const a: SourceSpan = .{
        .start = .{ .byte_offset = 4, .line = 1, .column = 5 },
        .end = .{ .byte_offset = 10, .line = 1, .column = 11 },
    };
    const b: SourceSpan = .{
        .start = .{ .byte_offset = 12, .line = 2, .column = 1 },
        .end = .{ .byte_offset = 20, .line = 2, .column = 9 },
    };
    try std.testing.expectEqual(@as(usize, 6), a.byteLen());
    try std.testing.expect(!a.isEmpty());

    const merged = a.merge(b);
    try std.testing.expectEqual(@as(usize, 4), merged.start.byte_offset);
    try std.testing.expectEqual(@as(usize, 20), merged.end.byte_offset);
    try std.testing.expectEqual(@as(usize, 16), merged.byteLen());
}
