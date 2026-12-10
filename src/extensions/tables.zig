//! GFM 4.10 Pipe Table delimiter row & row cell parsing.

const std = @import("std");
const node_type = @import("../ast/node_type.zig");
const text_util = @import("../utilities/text.zig");

pub const TableAlign = node_type.TableAlign;

/// Splits a pipe-delimited table row into raw trimmed cell slices.
/// Unescapes `\|` to `|` inside cells per GFM 4.10 Example 200.
/// Caller owns the returned slice and each cell string allocated with `allocator`.
pub fn splitTableRow(
    allocator: std.mem.Allocator,
    line: []const u8,
) std.mem.Allocator.Error![][]u8 {
    var cells: std.ArrayList([]u8) = .empty;
    errdefer {
        for (cells.items) |c| allocator.free(c);
        cells.deinit(allocator);
    }

    const trimmed = text_util.trimAsciiSpacesTabs(line);
    if (trimmed.len == 0) return cells.toOwnedSlice(allocator);

    var start: usize = 0;
    if (trimmed[0] == '|') start = 1;

    var end: usize = trimmed.len;
    // Strip trailing unescaped pipe
    if (end > start and trimmed[end - 1] == '|') {
        // Count preceding backslashes
        var bs: usize = 0;
        var k: usize = end - 1;
        while (k > start and trimmed[k - 1] == '\\') : (bs += 1) {
            k -= 1;
        }
        if (bs % 2 == 0) {
            end -= 1;
        }
    }

    if (start > end) return cells.toOwnedSlice(allocator);

    var cur_buf: std.Io.Writer.Allocating = .init(allocator);
    errdefer cur_buf.deinit();

    var i: usize = start;
    while (i < end) {
        const c = trimmed[i];
        if (c == '\\' and i + 1 < end and trimmed[i + 1] == '|') {
            cur_buf.writer.writeByte('|') catch return error.OutOfMemory;
            i += 2;
            continue;
        }
        if (c == '|') {
            const raw_cell = try cur_buf.toOwnedSlice();
            defer allocator.free(raw_cell);
            const clean = try allocator.dupe(u8, text_util.trimAsciiSpacesTabs(raw_cell));
            try cells.append(allocator, clean);
            cur_buf = .init(allocator);
            i += 1;
            continue;
        }
        cur_buf.writer.writeByte(c) catch return error.OutOfMemory;
        i += 1;
    }

    const last_raw = try cur_buf.toOwnedSlice();
    defer allocator.free(last_raw);
    const last_clean = try allocator.dupe(u8, text_util.trimAsciiSpacesTabs(last_raw));
    try cells.append(allocator, last_clean);

    return cells.toOwnedSlice(allocator);
}

/// Parses a GFM table delimiter row (`| :--- | :---: | ---: |`).
/// Returns `null` if `line` is not a valid table delimiter row.
/// Caller owns the returned slice allocated with `allocator`.
pub fn parseDelimiterRow(
    allocator: std.mem.Allocator,
    line: []const u8,
    max_columns: usize,
) std.mem.Allocator.Error!?[]TableAlign {
    const trimmed = text_util.trimAsciiSpacesTabs(line);
    if (trimmed.len == 0) return null;

    // Must contain at least one pipe or colon/hyphen delimiter cell; without '|' a line of hyphens
    // is a Setext heading underline or thematic break (CommonMark precedence).
    if (std.mem.indexOfScalar(u8, trimmed, '|') == null) return null;

    var raw_cells: std.ArrayList([]const u8) = .empty;
    defer raw_cells.deinit(allocator);

    var start: usize = 0;
    if (trimmed[0] == '|') start = 1;
    var end: usize = trimmed.len;
    if (end > start and trimmed[end - 1] == '|') end -= 1;
    if (start >= end) return null;

    var cell_start = start;
    var i = start;
    while (i <= end) : (i += 1) {
        if (i == end or trimmed[i] == '|') {
            const cell = text_util.trimAsciiSpacesTabs(trimmed[cell_start..i]);
            if (cell.len == 0) return null;
            if (raw_cells.items.len >= max_columns) return null;
            try raw_cells.append(allocator, cell);
            cell_start = i + 1;
        }
    }

    if (raw_cells.items.len == 0) return null;

    const aligns = try allocator.alloc(TableAlign, raw_cells.items.len);
    errdefer allocator.free(aligns);

    for (raw_cells.items, 0..) |cell, idx| {
        const left_colon = cell[0] == ':';
        const right_colon = cell[cell.len - 1] == ':';
        const dash_start: usize = if (left_colon) 1 else 0;
        const dash_end: usize = if (right_colon) cell.len - 1 else cell.len;
        if (dash_start >= dash_end) {
            allocator.free(aligns);
            return null;
        }
        for (cell[dash_start..dash_end]) |c| {
            if (c != '-') {
                allocator.free(aligns);
                return null;
            }
        }
        aligns[idx] = if (left_colon and right_colon)
            .center
        else if (left_colon)
            .left
        else if (right_colon)
            .right
        else
            .none;
    }

    return aligns;
}

test "tables splitTableRow and parseDelimiterRow follow GFM 4.10" {
    const allocator = std.testing.allocator;

    const aligns = (try parseDelimiterRow(allocator, "| :--- | :---: | ---: | --- |", 16)).?;
    defer allocator.free(aligns);
    try std.testing.expectEqualSlices(TableAlign, &.{ .left, .center, .right, .none }, aligns);

    try std.testing.expect((try parseDelimiterRow(allocator, "---", 16)) == null);
    try std.testing.expect((try parseDelimiterRow(allocator, "| --- | abc |", 16)) == null);

    const cells = try splitTableRow(
        allocator,
        "| f\\|oo | b `\\|` az |",
    );
    defer {
        for (cells) |c| allocator.free(c);
        allocator.free(cells);
    }
    try std.testing.expectEqual(@as(usize, 2), cells.len);
    try std.testing.expectEqualStrings("f|oo", cells[0]);
    try std.testing.expectEqualStrings("b `|` az", cells[1]);
}
