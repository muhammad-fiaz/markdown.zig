//! URL scheme validation, entity/control normalization, and CommonMark percent-encoding.

const std = @import("std");
const z = @import("zigantic");
const entities = @import("../parser/entities.zig");

/// Internal `zigantic` schema defining `UrlSafetyPolicy` and defaults.
pub const UrlSafetyPolicySchema = z.objectOf(.{
    .allow_relative_urls = z.withDefault(z.boolean(.{}), true),
    .allow_protocol_relative_urls = z.withDefault(z.boolean(.{}), true),
    .allow_data_image_urls = z.withDefault(z.boolean(.{}), false),
    .allowed_schemes = z.withDefault(
        z.array(z.string(.{ .min = 1, .case = .lower }), .{}),
        &.{ "http", "https", "mailto", "tel" },
    ),
}, .{});

/// Policy configuration for checking URL safety. Supports `.{}` defaults.
pub const UrlSafetyPolicy = UrlSafetyPolicySchema.Value;

/// Decodes HTML entities and percent-encoded ASCII bytes into a small stack buffer
/// or checks URL scheme safety without heap allocation for typical URLs.
/// Rejects `javascript:`, `vbscript:`, unsafe `data:`, etc., even when obfuscated
/// with mixed casing, HTML character references (`&#58;`, `&#x09;`), or control chars.
pub fn isSafeUrl(url_bytes: []const u8, policy: UrlSafetyPolicy) bool {
    var normalized_buf: [512]u8 = undefined;
    var norm_len: usize = 0;

    // Normalize leading portion (up to 512 bytes is far more than any scheme + mime header).
    // Decode HTML character references and strip C0 controls / ASCII whitespace per WHATWG URL rules.
    var i: usize = 0;
    var seen_non_ws = false;
    while (i < url_bytes.len and norm_len < normalized_buf.len) {
        var b = url_bytes[i];

        if (b == '&') {
            var scratch: [8]u8 = undefined;
            if (entities.decodeAt(url_bytes[i..], &scratch)) |dec| {
                i += dec.consumed;
                for (dec.utf8) |db| {
                    if (norm_len >= normalized_buf.len) break;
                    if (db <= 0x20 or db == 0x7F) {
                        // Control / whitespace characters (like &#x09; / &#x0a;) are stripped in URL schemes.
                        continue;
                    }
                    seen_non_ws = true;
                    normalized_buf[norm_len] = std.ascii.toLower(db);
                    norm_len += 1;
                }
                continue;
            }
        }

        if (b == '%' and i + 2 < url_bytes.len and std.ascii.isHex(url_bytes[i + 1]) and std.ascii.isHex(url_bytes[i + 2])) {
            const decoded = std.fmt.parseInt(u8, url_bytes[i + 1 .. i + 3], 16) catch unreachable;
            if (decoded <= 0x20 or decoded == 0x7F) {
                i += 3;
                continue;
            }
            if (decoded == ':' or std.ascii.isAlphabetic(decoded)) {
                b = decoded;
                i += 3;
                seen_non_ws = true;
                normalized_buf[norm_len] = std.ascii.toLower(b);
                norm_len += 1;
                continue;
            }
        }

        if (!seen_non_ws and (b <= 0x20 or b == 0x7F)) {
            i += 1;
            continue;
        }
        if (b == '\t' or b == '\n' or b == '\r' or b < 0x20 or b == 0x7F) {
            i += 1;
            continue;
        }

        seen_non_ws = true;
        normalized_buf[norm_len] = std.ascii.toLower(b);
        norm_len += 1;
        i += 1;
    }

    const norm = normalized_buf[0..norm_len];
    if (norm.len == 0) return policy.allow_relative_urls;

    if (norm.len >= 2 and norm[0] == '/' and norm[1] == '/') {
        return policy.allow_relative_urls and policy.allow_protocol_relative_urls;
    }

    // Locate ':' before any '/', '?', or '#'.
    var colon_pos: ?usize = null;
    for (norm, 0..) |ch, idx| {
        if (ch == ':') {
            colon_pos = idx;
            break;
        }
        if (ch == '/' or ch == '?' or ch == '#') {
            break;
        }
    }

    if (colon_pos == null) {
        return policy.allow_relative_urls;
    }

    const scheme = norm[0..colon_pos.?];
    if (scheme.len == 0) return false;

    if (std.mem.eql(u8, scheme, "data")) {
        if (!policy.allow_data_image_urls) return false;
        const rest = norm[colon_pos.? + 1 ..];
        return std.mem.startsWith(u8, rest, "image/png;") or
            std.mem.startsWith(u8, rest, "image/gif;") or
            std.mem.startsWith(u8, rest, "image/jpeg;") or
            std.mem.startsWith(u8, rest, "image/webp;") or
            std.mem.startsWith(u8, rest, "image/png,") or
            std.mem.startsWith(u8, rest, "image/gif,") or
            std.mem.startsWith(u8, rest, "image/jpeg,") or
            std.mem.startsWith(u8, rest, "image/webp,");
    }

    for (policy.allowed_schemes) |allowed| {
        if (std.ascii.eqlIgnoreCase(scheme, allowed)) return true;
    }
    return false;
}

/// Writes `url` percent-encoded according to CommonMark HTML rendering rules.
/// Preserves existing valid `%XX` escape sequences; encodes spaces, non-ASCII bytes,
/// and unsafe ASCII characters while escaping HTML special characters (`&`, `<`, `>`, `"`).
pub fn writeCommonMarkUrl(writer: *std.Io.Writer, url: []const u8) std.Io.Writer.Error!void {
    var i: usize = 0;
    while (i < url.len) {
        const c = url[i];
        if (c == '%' and i + 2 < url.len and std.ascii.isHex(url[i + 1]) and std.ascii.isHex(url[i + 2])) {
            try writer.writeAll(url[i .. i + 3]);
            i += 3;
            continue;
        }
        if (c == '&') {
            try writer.writeAll("&amp;");
            i += 1;
            continue;
        }
        if (isSafeHrefChar(c)) {
            try writer.writeByte(c);
        } else {
            try writer.print("%{X:0>2}", .{c});
        }
        i += 1;
    }
}

fn isSafeHrefChar(c: u8) bool {
    if (std.ascii.isAlphanumeric(c)) return true;
    return switch (c) {
        '-', '_', '.', '~', '!', '*', '\'', '(', ')', ';', ':', '@', '=', '+', '$', ',', '/', '?', '#', '[', ']' => true,
        else => false,
    };
}

test "isSafeUrl detects obfuscated dangerous schemes" {
    const policy: UrlSafetyPolicy = .{};
    try std.testing.expect(isSafeUrl("https://example.com/path?a=1", policy));
    try std.testing.expect(isSafeUrl("mailto:ada@example.com", policy));
    try std.testing.expect(isSafeUrl("/relative/path:with:colon", policy));
    try std.testing.expect(isSafeUrl("#heading", policy));

    try std.testing.expect(!isSafeUrl("javascript:alert(1)", policy));
    try std.testing.expect(!isSafeUrl("  JaVaScRiPt:alert(1)", policy));
    try std.testing.expect(!isSafeUrl("java&#x09;script:alert(1)", policy));
    try std.testing.expect(!isSafeUrl("javascript&#58;alert(1)", policy));
    try std.testing.expect(!isSafeUrl("\x01java\nscript:alert(1)", policy));
    try std.testing.expect(!isSafeUrl("vbscript:msgbox(1)", policy));
    try std.testing.expect(!isSafeUrl("data:text/html,<script>alert(1)</script>", policy));
    try std.testing.expect(!isSafeUrl("data:image/svg+xml;base64,PHN2Zz4=", policy));

    const img_policy: UrlSafetyPolicy = .{ .allow_data_image_urls = true };
    try std.testing.expect(isSafeUrl("data:image/png;base64,iVBOR", img_policy));
    try std.testing.expect(!isSafeUrl("data:image/svg+xml;base64,PHN2Zz4=", img_policy));
}

test "writeCommonMarkUrl percent-encodes per CommonMark" {
    var buf: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    try writeCommonMarkUrl(&w, "http://example.com?find=\\*&q=a b&c=%20");
    try std.testing.expectEqualStrings("http://example.com?find=%5C*&amp;q=a%20b&amp;c=%20", w.buffered());
}
