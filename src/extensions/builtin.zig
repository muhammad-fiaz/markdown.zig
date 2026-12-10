//! Optional built-in Markdown syntax extensions: attributes, frontmatter, math,
//! admonitions, containers, definition lists, wiki-links, citations, emoji,
//! abbreviations, smart punctuation, diagrams, and GitHub alerts.

const std = @import("std");
const node_type = @import("../ast/node_type.zig");
const ast_doc = @import("../ast/document.zig");
const text_util = @import("../utilities/text.zig");

pub const Attribute = node_type.Attribute;
pub const AlertKind = node_type.AlertKind;
pub const DiagramKind = node_type.DiagramKind;
pub const MetadataEntry = ast_doc.MetadataEntry;

/// Parses a `{#id .class key=val key="val"}` (or Kramdown `{: #id .class}`) attribute block.
/// Returns extracted `id`, slice of `Attribute` entries, and consumed byte length.
pub fn parseAttributeBlock(
    allocator: std.mem.Allocator,
    input: []const u8,
) std.mem.Allocator.Error!?struct { id: ?[]const u8, attributes: []Attribute, consumed: usize } {
    if (input.len < 2 or input[0] != '{') return null;

    var i: usize = 1;
    // Support Kramdown IAL `{: ... }`
    if (i < input.len and input[i] == ':') i += 1;

    var close_pos: ?usize = null;
    var quote: u8 = 0;
    var k = i;
    while (k < input.len) : (k += 1) {
        const c = input[k];
        if (c == '\n' or c == '\r') return null;
        if (quote != 0) {
            if (c == '\\' and k + 1 < input.len) {
                k += 1;
                continue;
            }
            if (c == quote) quote = 0;
        } else {
            if (c == '"' or c == '\'') {
                quote = c;
            } else if (c == '}') {
                close_pos = k;
                break;
            }
        }
    }
    const end = close_pos orelse return null;
    const inner = text_util.trimAsciiSpacesTabs(input[i..end]);
    if (inner.len == 0) return null;

    var attrs: std.ArrayList(Attribute) = .empty;
    errdefer {
        for (attrs.items) |a| {
            allocator.free(a.key);
            allocator.free(a.value);
        }
        attrs.deinit(allocator);
    }

    var id_val: ?[]const u8 = null;
    var class_buf: std.Io.Writer.Allocating = .init(allocator);
    defer class_buf.deinit();

    var p: usize = 0;
    while (p < inner.len) {
        while (p < inner.len and (inner[p] == ' ' or inner[p] == '\t')) : (p += 1) {}
        if (p >= inner.len) break;

        if (inner[p] == '#') {
            p += 1;
            const start = p;
            while (p < inner.len and inner[p] != ' ' and inner[p] != '\t' and inner[p] != '.') : (p += 1) {}
            if (p > start) {
                const duped = try allocator.dupe(u8, inner[start..p]);
                if (id_val) |old| allocator.free(old);
                id_val = duped;
            }
        } else if (inner[p] == '.') {
            p += 1;
            const start = p;
            while (p < inner.len and inner[p] != ' ' and inner[p] != '\t' and inner[p] != '.' and inner[p] != '#') : (p += 1) {}
            if (p > start) {
                if (class_buf.writer.buffered().len > 0) class_buf.writer.writeByte(' ') catch return error.OutOfMemory;
                class_buf.writer.writeAll(inner[start..p]) catch return error.OutOfMemory;
            }
        } else {
            const k_start = p;
            while (p < inner.len and inner[p] != '=' and inner[p] != ' ' and inner[p] != '\t') : (p += 1) {}
            const key = inner[k_start..p];
            if (key.len == 0) {
                p += 1;
                continue;
            }
            var val: []const u8 = "";
            if (p < inner.len and inner[p] == '=') {
                p += 1;
                if (p < inner.len and (inner[p] == '"' or inner[p] == '\'')) {
                    const q = inner[p];
                    p += 1;
                    const v_start = p;
                    while (p < inner.len and inner[p] != q) : (p += 1) {}
                    val = inner[v_start..p];
                    if (p < inner.len and inner[p] == q) p += 1;
                } else {
                    const v_start = p;
                    while (p < inner.len and inner[p] != ' ' and inner[p] != '\t') : (p += 1) {}
                    val = inner[v_start..p];
                }
            }
            const dk = try allocator.dupe(u8, key);
            errdefer allocator.free(dk);
            const dv = try allocator.dupe(u8, val);
            try attrs.append(allocator, .{ .key = dk, .value = dv });
        }
    }

    if (class_buf.writer.buffered().len > 0) {
        const cls_key = try allocator.dupe(u8, "class");
        errdefer allocator.free(cls_key);
        const cls_val = try allocator.dupe(u8, class_buf.writer.buffered());
        try attrs.append(allocator, .{ .key = cls_key, .value = cls_val });
    }

    if (id_val) |id_str| {
        const id_key = try allocator.dupe(u8, "id");
        errdefer allocator.free(id_key);
        try attrs.insert(allocator, 0, .{ .key = id_key, .value = id_str });
    }

    return .{
        .id = if (attrs.items.len > 0 and std.mem.eql(u8, attrs.items[0].key, "id")) attrs.items[0].value else null,
        .attributes = try attrs.toOwnedSlice(allocator),
        .consumed = end + 1,
    };
}

/// Strips trailing `{#id .class}` heading attribute block if valid, returning trimmed heading text and attributes.
pub fn extractTrailingHeadingAttributes(
    allocator: std.mem.Allocator,
    heading_text: []const u8,
) std.mem.Allocator.Error!?struct { text: []const u8, id: ?[]const u8, attributes: []Attribute } {
    const trimmed = text_util.trimAsciiSpacesTabs(heading_text);
    if (trimmed.len < 3 or trimmed[trimmed.len - 1] != '}') return null;

    var brace_idx: ?usize = null;
    var i: usize = trimmed.len - 1;
    while (i > 0) {
        i -= 1;
        if (trimmed[i] == '{') {
            // Check not backslash-escaped
            if (i > 0 and trimmed[i - 1] == '\\') return null;
            brace_idx = i;
            break;
        }
    }
    const start = brace_idx orelse return null;
    const parsed = (try parseAttributeBlock(allocator, trimmed[start..])) orelse return null;
    if (start + parsed.consumed != trimmed.len) {
        for (parsed.attributes) |a| {
            allocator.free(a.key);
            allocator.free(a.value);
        }
        allocator.free(parsed.attributes);
        return null;
    }

    return .{
        .text = text_util.trimAsciiSpacesTabs(trimmed[0..start]),
        .id = parsed.id,
        .attributes = parsed.attributes,
    };
}

/// Parses simple key-value metadata lines from YAML/TOML/MultiMarkdown frontmatter.
pub fn parseFrontmatterMetadata(
    allocator: std.mem.Allocator,
    raw: []const u8,
    format: node_type.FrontmatterFormat,
) std.mem.Allocator.Error![]MetadataEntry {
    var list: std.ArrayList(MetadataEntry) = .empty;
    errdefer {
        for (list.items) |m| {
            allocator.free(m.key);
            allocator.free(m.value);
        }
        list.deinit(allocator);
    }

    const sep: u8 = if (format == .toml) '=' else ':';
    var cursor: usize = 0;
    while (text_util.nextLine(raw, &cursor)) |line_info| {
        const trimmed = text_util.trimAsciiSpacesTabs(line_info.content);
        if (trimmed.len == 0 or trimmed[0] == '#' or trimmed[0] == '-') continue;
        if (std.mem.indexOfScalar(u8, trimmed, sep)) |idx| {
            const key = text_util.trimAsciiSpacesTabs(trimmed[0..idx]);
            var val = text_util.trimAsciiSpacesTabs(trimmed[idx + 1 ..]);
            if (val.len >= 2 and ((val[0] == '"' and val[val.len - 1] == '"') or (val[0] == '\'' and val[val.len - 1] == '\''))) {
                val = val[1 .. val.len - 1];
            }
            if (key.len > 0) {
                const dk = try allocator.dupe(u8, key);
                errdefer allocator.free(dk);
                const dv = try allocator.dupe(u8, val);
                try list.append(allocator, .{ .key = dk, .value = dv });
            }
        }
    }
    return list.toOwnedSlice(allocator);
}

/// Recognizes GitHub-style alert blockquote header (`[!NOTE]`, `[!TIP]`, etc.).
pub fn matchGitHubAlert(line: []const u8) ?AlertKind {
    const trimmed = text_util.trimAsciiSpacesTabs(line);
    if (trimmed.len < 6 or trimmed[0] != '[' or trimmed[1] != '!') return null;
    const close = std.mem.indexOfScalar(u8, trimmed, ']') orelse return null;
    if (close + 1 < trimmed.len and text_util.trimAsciiSpacesTabs(trimmed[close + 1 ..]).len > 0) return null;
    const tag = trimmed[2..close];
    if (std.ascii.eqlIgnoreCase(tag, "NOTE")) return .note;
    if (std.ascii.eqlIgnoreCase(tag, "TIP")) return .tip;
    if (std.ascii.eqlIgnoreCase(tag, "IMPORTANT")) return .important;
    if (std.ascii.eqlIgnoreCase(tag, "WARNING")) return .warning;
    if (std.ascii.eqlIgnoreCase(tag, "CAUTION")) return .caution;
    return null;
}

/// Classifies a fenced code block language identifier as an embedded diagram if recognized.
pub fn classifyDiagramLanguage(lang: []const u8) ?DiagramKind {
    if (std.ascii.eqlIgnoreCase(lang, "mermaid")) return .mermaid;
    if (std.ascii.eqlIgnoreCase(lang, "dot") or std.ascii.eqlIgnoreCase(lang, "graphviz")) return .graphviz;
    if (std.ascii.eqlIgnoreCase(lang, "plantuml") or std.ascii.eqlIgnoreCase(lang, "puml")) return .plantuml;
    if (std.ascii.eqlIgnoreCase(lang, "vega")) return .vega;
    if (std.ascii.eqlIgnoreCase(lang, "vega-lite") or std.ascii.eqlIgnoreCase(lang, "vegalite")) return .vega_lite;
    return null;
}

const emoji_map = std.StaticStringMap([]const u8).initComptime(.{
    .{ "100", "\u{1F4AF}" },
    .{ "+1", "\u{1F44D}" },
    .{ "-1", "\u{1F44E}" },
    .{ "book", "\u{1F4D6}" },
    .{ "bug", "\u{1F41B}" },
    .{ "bulb", "\u{1F4A1}" },
    .{ "check", "\u{2705}" },
    .{ "clap", "\u{1F44F}" },
    .{ "eyes", "\u{1F440}" },
    .{ "fire", "\u{1F525}" },
    .{ "heart", "\u{2764}\u{FE0F}" },
    .{ "info", "\u{2139}\u{FE0F}" },
    .{ "joy", "\u{1F602}" },
    .{ "laughing", "\u{1F606}" },
    .{ "lock", "\u{1F512}" },
    .{ "memo", "\u{1F4DD}" },
    .{ "package", "\u{1F4E6}" },
    .{ "party", "\u{1F389}" },
    .{ "rocket", "\u{1F680}" },
    .{ "smile", "\u{1F604}" },
    .{ "sparkles", "\u{2728}" },
    .{ "star", "\u{2B50}" },
    .{ "tada", "\u{1F389}" },
    .{ "thumbsup", "\u{1F44D}" },
    .{ "thumbsdown", "\u{1F44E}" },
    .{ "warning", "\u{26A0}\u{FE0F}" },
    .{ "white_check_mark", "\u{2705}" },
    .{ "wink", "\u{1F609}" },
    .{ "wrench", "\u{1F527}" },
    .{ "x", "\u{274C}" },
    .{ "zap", "\u{26A1}" },
});

/// Built-in emoji shortcode lookup (`:smile:` -> UTF-8 emoji).
pub fn lookupEmojiShortcode(shortcode: []const u8) ?[]const u8 {
    return emoji_map.get(shortcode);
}

/// Checks for abbreviation definitions (`*[ABBR]: Expansion`).
pub fn matchAbbreviationDefinition(trimmed_line: []const u8) ?struct { abbr: []const u8, expansion: []const u8 } {
    if (trimmed_line.len < 6 or trimmed_line[0] != '*' or trimmed_line[1] != '[') return null;
    const close = std.mem.indexOfScalarPos(u8, trimmed_line, 2, ']') orelse return null;
    if (close <= 2 or close + 1 >= trimmed_line.len or trimmed_line[close + 1] != ':') return null;
    const abbr = trimmed_line[2..close];
    const exp = text_util.trimAsciiSpacesTabs(trimmed_line[close + 2 ..]);
    return .{ .abbr = abbr, .expansion = exp };
}

test "builtin parses attributes, frontmatter, alerts, diagrams, emoji, and abbrs" {
    const allocator = std.testing.allocator;

    const attr = (try extractTrailingHeadingAttributes(allocator, "My Heading {#custom-id .highlight .big data-v=42}")).?;
    defer {
        for (attr.attributes) |a| {
            allocator.free(a.key);
            allocator.free(a.value);
        }
        allocator.free(attr.attributes);
    }
    try std.testing.expectEqualStrings("My Heading", attr.text);
    try std.testing.expectEqualStrings("custom-id", attr.id.?);
    try std.testing.expectEqual(@as(usize, 3), attr.attributes.len);

    const fm = try parseFrontmatterMetadata(allocator, "title: \"Hello\"\nauthor: Ada\n", .yaml);
    defer {
        for (fm) |m| {
            allocator.free(m.key);
            allocator.free(m.value);
        }
        allocator.free(fm);
    }
    try std.testing.expectEqual(@as(usize, 2), fm.len);
    try std.testing.expectEqualStrings("Hello", fm[0].value);

    try std.testing.expectEqual(AlertKind.warning, matchGitHubAlert("[!WARNING]").?);
    try std.testing.expectEqual(DiagramKind.mermaid, classifyDiagramLanguage("mermaid").?);
    try std.testing.expectEqualStrings("\u{1F680}", lookupEmojiShortcode("rocket").?);

    const abbr = matchAbbreviationDefinition("*[HTML]: HyperText Markup Language").?;
    try std.testing.expectEqualStrings("HTML", abbr.abbr);
    try std.testing.expectEqualStrings("HyperText Markup Language", abbr.expansion);
}
