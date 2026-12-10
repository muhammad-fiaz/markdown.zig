//! GFM 5.3 Task list item marker detection and extraction.

const std = @import("std");

/// Result of checking whether a paragraph raw string begins with a GFM task list marker.
pub const TaskMarkerMatch = struct {
    checked: bool,
    prefix_len: usize,
};

/// Checks whether `raw_paragraph` starts with `[ ] `, `[x] `, or `[X] `
/// (with optional tab or whitespace following `]`).
pub fn matchTaskMarker(raw_paragraph: []const u8) ?TaskMarkerMatch {
    if (raw_paragraph.len < 4) return null;
    if (raw_paragraph[0] != '[') return null;
    const state_ch = raw_paragraph[1];
    const checked = switch (state_ch) {
        'x', 'X' => true,
        ' ', '\t' => false,
        else => return null,
    };
    if (raw_paragraph[2] != ']') return null;
    if (raw_paragraph[3] != ' ' and raw_paragraph[3] != '\t' and raw_paragraph[3] != '\n') return null;

    var skip: usize = 3;
    if (raw_paragraph[skip] == ' ' or raw_paragraph[skip] == '\t') {
        skip += 1;
    }
    return .{
        .checked = checked,
        .prefix_len = skip,
    };
}

test "matchTaskMarker detects checked and unchecked GFM markers" {
    const unchecked = matchTaskMarker("[ ] todo item").?;
    try std.testing.expect(!unchecked.checked);
    try std.testing.expectEqual(@as(usize, 4), unchecked.prefix_len);

    const checked_upper = matchTaskMarker("[X] done").?;
    try std.testing.expect(checked_upper.checked);

    try std.testing.expect(matchTaskMarker("[ ]") == null);
    try std.testing.expect(matchTaskMarker("[a] invalid") == null);
    try std.testing.expect(matchTaskMarker("\\[ ] escaped") == null);
}
