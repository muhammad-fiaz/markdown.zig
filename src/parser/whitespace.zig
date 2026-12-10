//! CommonMark tab-stop column accounting and indentation utilities.

const std = @import("std");

/// Tracks byte offset and visual column inside a line, preserving partial tab consumption
/// per CommonMark 2.2 ("Tabs behave as if replaced by spaces with a tab stop of 4 characters").
pub const LineCursor = struct {
    line: []const u8,
    offset: usize = 0,
    column: usize = 0,
    partially_consumed_tab: bool = false,
    tab_width: u8 = 4,

    pub fn init(line: []const u8, tab_width: u8) LineCursor {
        return .{
            .line = line,
            .tab_width = if (tab_width == 0) 4 else tab_width,
        };
    }

    /// Scans ahead over spaces and tabs without permanently advancing, returning
    /// the number of visual columns of indentation, the byte offset of the first
    /// non-whitespace character (or `line.len`), and whether the remainder is blank.
    pub fn peekIndent(self: LineCursor) struct {
        indent: usize,
        first_nonspace: usize,
        first_nonspace_col: usize,
        blank: bool,
    } {
        var i = self.offset;
        var col = self.column;
        while (i < self.line.len) {
            const c = self.line[i];
            if (c == ' ') {
                col += 1;
                i += 1;
            } else if (c == '\t') {
                const tw: usize = self.tab_width;
                col += tw - (col % tw);
                i += 1;
            } else {
                break;
            }
        }
        return .{
            .indent = col - self.column,
            .first_nonspace = i,
            .first_nonspace_col = col,
            .blank = (i >= self.line.len),
        };
    }

    /// Advances `offset` directly to `first_nonspace` and updates `column`.
    pub fn advanceToFirstNonspace(self: *LineCursor) void {
        const info = self.peekIndent();
        self.offset = info.first_nonspace;
        self.column = info.first_nonspace_col;
        self.partially_consumed_tab = false;
    }

    /// Advances by 1 byte (`offset += 1`), updating visual column.
    pub fn advanceOffset(self: *LineCursor, count: usize, columns_are_spaces: bool) void {
        _ = columns_are_spaces;
        var remaining = count;
        while (remaining > 0 and self.offset < self.line.len) : (remaining -= 1) {
            const c = self.line[self.offset];
            if (c == '\t') {
                const tw: usize = self.tab_width;
                const spaces_to_tab = tw - (self.column % tw);
                if (self.partially_consumed_tab) {
                    self.partially_consumed_tab = false;
                    self.column += spaces_to_tab;
                } else {
                    self.column += spaces_to_tab;
                }
            } else {
                self.column += 1;
                self.partially_consumed_tab = false;
            }
            self.offset += 1;
        }
    }

    /// Advances visual `column` by `count` spaces/columns, setting `partially_consumed_tab`
    /// if stopping partway through a tab character (CommonMark 2.2).
    pub fn advanceColumns(self: *LineCursor, count: usize) void {
        var remaining = count;
        const tw: usize = self.tab_width;
        while (remaining > 0 and self.offset < self.line.len) {
            const c = self.line[self.offset];
            if (c == '\t') {
                const spaces_to_tab = tw - (self.column % tw);
                if (remaining < spaces_to_tab) {
                    self.partially_consumed_tab = true;
                    self.column += remaining;
                    remaining = 0;
                } else {
                    self.partially_consumed_tab = false;
                    self.column += spaces_to_tab;
                    remaining -= spaces_to_tab;
                    self.offset += 1;
                }
            } else if (c == ' ') {
                self.partially_consumed_tab = false;
                self.column += 1;
                self.offset += 1;
                remaining -= 1;
            } else {
                break;
            }
        }
    }

    /// Appends the remaining unconsumed part of the current line (expanding any
    /// remaining fraction of a partially consumed tab into literal spaces!) to `writer`.
    pub fn writeRemainingLine(self: LineCursor, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (self.offset >= self.line.len) return;
        if (self.partially_consumed_tab and self.line[self.offset] == '\t') {
            const tw: usize = self.tab_width;
            const spaces = tw - (self.column % tw);
            for (0..spaces) |_| try writer.writeByte(' ');
            try writer.writeAll(self.line[self.offset + 1 ..]);
        } else {
            try writer.writeAll(self.line[self.offset..]);
        }
    }

    /// Returns true if the rest of the line contains only spaces and tabs.
    pub fn isRemainingBlank(self: LineCursor) bool {
        for (self.line[self.offset..]) |c| {
            if (c != ' ' and c != '\t') return false;
        }
        return true;
    }
};

test "LineCursor handles partial tab consumption per CommonMark 2.2" {
    // ">\t\tfoo" -> consume '>' (col 1), consume 1 space of first tab (col 2, partial),
    // remaining part of first tab becomes 2 spaces + "\tfoo" -> "  \tfoo"
    var cursor = LineCursor.init(">\t\tfoo", 4);
    try std.testing.expectEqual(@as(u8, '>'), cursor.line[cursor.offset]);
    cursor.advanceOffset(1, false);
    cursor.advanceColumns(1);
    try std.testing.expect(cursor.partially_consumed_tab);
    try std.testing.expectEqual(@as(usize, 2), cursor.column);

    var buf: [32]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    try cursor.writeRemainingLine(&w);
    try std.testing.expectEqualStrings("  \tfoo", w.buffered());
}
