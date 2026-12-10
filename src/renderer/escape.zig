//! Format-specific escaping utilities for HTML, XHTML, XML, GFM raw HTML filtering,
//! LaTeX, Typst, and reStructuredText.

const std = @import("std");
const unicode = @import("../utilities/unicode.zig");

/// Escapes `&`, `<`, `>`, and `"` for HTML text and double-quoted attributes
/// matching CommonMark HTML rendering conventions.
pub fn writeHtmlEscaped(writer: *std.Io.Writer, bytes: []const u8) std.Io.Writer.Error!void {
    try writeHtmlEscapedOptions(writer, bytes, false);
}

/// Escapes `&`, `<`, `>`, `"`, and optionally encodes non-ASCII UTF-8 code points
/// as HTML numeric character references (`&#...;`).
pub fn writeHtmlEscapedOptions(
    writer: *std.Io.Writer,
    bytes: []const u8,
    escape_non_ascii: bool,
) std.Io.Writer.Error!void {
    if (!escape_non_ascii) {
        var start: usize = 0;
        for (bytes, 0..) |c, i| {
            const repl: ?[]const u8 = switch (c) {
                '&' => "&amp;",
                '<' => "&lt;",
                '>' => "&gt;",
                '"' => "&quot;",
                else => null,
            };
            if (repl) |r| {
                if (i > start) try writer.writeAll(bytes[start..i]);
                try writer.writeAll(r);
                start = i + 1;
            }
        }
        if (start < bytes.len) try writer.writeAll(bytes[start..]);
        return;
    }

    var i: usize = 0;
    while (i < bytes.len) {
        const b = bytes[i];
        if (b < 0x80) {
            const repl: ?[]const u8 = switch (b) {
                '&' => "&amp;",
                '<' => "&lt;",
                '>' => "&gt;",
                '"' => "&quot;",
                else => null,
            };
            if (repl) |r| try writer.writeAll(r) else try writer.writeByte(b);
            i += 1;
        } else {
            const dec = unicode.decodeUtf8At(bytes[i..]);
            try writer.print("&#{d};", .{dec.codepoint});
            i += dec.byte_len;
        }
    }
}

/// Escapes `&`, `<`, `>`, `"`, and `'` for strict XML text and attributes.
pub fn writeXmlEscaped(writer: *std.Io.Writer, bytes: []const u8) std.Io.Writer.Error!void {
    var start: usize = 0;
    for (bytes, 0..) |c, i| {
        const repl: ?[]const u8 = switch (c) {
            '&' => "&amp;",
            '<' => "&lt;",
            '>' => "&gt;",
            '"' => "&quot;",
            '\'' => "&apos;",
            else => null,
        };
        if (repl) |r| {
            if (i > start) try writer.writeAll(bytes[start..i]);
            try writer.writeAll(r);
            start = i + 1;
        }
    }
    if (start < bytes.len) try writer.writeAll(bytes[start..]);
}

/// GFM 6.11 Disallowed Raw HTML tag filter.
/// Escapes the leading `<` as `&lt;` on disallowed tags:
/// `title`, `textarea`, `style`, `xmp`, `iframe`, `noembed`, `noframes`, `script`, `plaintext`.
pub fn writeGfmFilteredRawHtml(writer: *std.Io.Writer, raw: []const u8) std.Io.Writer.Error!void {
    var i: usize = 0;
    while (i < raw.len) {
        if (raw[i] == '<') {
            var j = i + 1;
            if (j < raw.len and raw[j] == '/') j += 1;
            const name_start = j;
            while (j < raw.len and std.ascii.isAlphabetic(raw[j])) : (j += 1) {}
            const tag = raw[name_start..j];
            const valid_boundary = (j == raw.len or raw[j] == ' ' or raw[j] == '\t' or
                raw[j] == '\n' or raw[j] == '\r' or raw[j] == '>' or raw[j] == '/');
            if (tag.len > 0 and valid_boundary and isGfmDisallowedTag(tag)) {
                try writer.writeAll("&lt;");
                i += 1;
                continue;
            }
        }
        try writer.writeByte(raw[i]);
        i += 1;
    }
}

pub fn isGfmDisallowedTag(tag: []const u8) bool {
    const disallowed = [_][]const u8{
        "title",    "textarea", "style",
        "xmp",      "iframe",   "noembed",
        "noframes", "script",   "plaintext",
    };
    for (disallowed) |d| {
        if (std.ascii.eqlIgnoreCase(tag, d)) return true;
    }
    return false;
}

/// Escapes special LaTeX characters (`\`, `{`, `}`, `$`, `&`, `#`, `^`, `_`, `%`, `~`).
pub fn writeLatexEscaped(writer: *std.Io.Writer, bytes: []const u8) std.Io.Writer.Error!void {
    for (bytes) |c| {
        switch (c) {
            '\\' => try writer.writeAll("\\textbackslash{}"),
            '{' => try writer.writeAll("\\{"),
            '}' => try writer.writeAll("\\}"),
            '$' => try writer.writeAll("\\$"),
            '&' => try writer.writeAll("\\&"),
            '#' => try writer.writeAll("\\#"),
            '^' => try writer.writeAll("\\textasciicircum{}"),
            '_' => try writer.writeAll("\\_"),
            '%' => try writer.writeAll("\\%"),
            '~' => try writer.writeAll("\\textasciitilde{}"),
            else => try writer.writeByte(c),
        }
    }
}

/// Escapes special Typst markup characters.
pub fn writeTypstEscaped(writer: *std.Io.Writer, bytes: []const u8) std.Io.Writer.Error!void {
    for (bytes) |c| {
        switch (c) {
            '\\', '#', '*', '_', '`', '$', '<', '>', '@', '[', ']' => {
                try writer.writeByte('\\');
                try writer.writeByte(c);
            },
            else => try writer.writeByte(c),
        }
    }
}

/// Escapes common reStructuredText inline markup characters.
pub fn writeRstEscaped(writer: *std.Io.Writer, bytes: []const u8) std.Io.Writer.Error!void {
    for (bytes) |c| {
        switch (c) {
            '\\', '*', '`', '|' => {
                try writer.writeByte('\\');
                try writer.writeByte(c);
            },
            else => try writer.writeByte(c),
        }
    }
}

test "escape utilities handle HTML, XML, GFM disallowed tags, LaTeX, and Typst" {
    var buf: [256]u8 = undefined;

    var w1 = std.Io.Writer.fixed(&buf);
    try writeHtmlEscaped(&w1, "<a href=\"x\">&'</a>");
    try std.testing.expectEqualStrings("&lt;a href=&quot;x&quot;&gt;&amp;'&lt;/a&gt;", w1.buffered());

    var w2 = std.Io.Writer.fixed(&buf);
    try writeGfmFilteredRawHtml(&w2, "<div><script>alert(1)</script><IFRAME src=x></div>");
    try std.testing.expectEqualStrings("<div>&lt;script>alert(1)&lt;/script>&lt;IFRAME src=x></div>", w2.buffered());

    var w3 = std.Io.Writer.fixed(&buf);
    try writeLatexEscaped(&w3, "50% $x_1$ & {a}");
    try std.testing.expectEqualStrings("50\\% \\$x\\_1\\$ \\& \\{a\\}", w3.buffered());
}
