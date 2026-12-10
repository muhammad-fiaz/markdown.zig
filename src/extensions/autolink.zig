//! GFM 6.9 Extended Autolinks (`www.`, `http://`, `https://`, and email autolinks).

const std = @import("std");

/// Result of scanning an extended autolink inside plain text.
pub const AutolinkSpan = struct {
    start: usize,
    end: usize,
    prepend_http: bool = false,
    prepend_mailto: bool = false,
};

fn isValidBoundaryBefore(text: []const u8, pos: usize) bool {
    if (pos == 0) return true;
    const prev = text[pos - 1];
    return switch (prev) {
        ' ', '\t', '\n', '\r', '*', '_', '~', '(' => true,
        else => false,
    };
}

fn isValidDomain(domain: []const u8, allow_underscore_in_prefix: bool) bool {
    if (domain.len == 0) return false;
    var dots: usize = 0;
    var seg_len: usize = 0;
    var last_two_has_underscore = false;

    var i: usize = 0;
    while (i < domain.len) : (i += 1) {
        const c = domain[i];
        if (c == '.') {
            if (seg_len == 0) return false;
            dots += 1;
            seg_len = 0;
            last_two_has_underscore = false;
        } else if (std.ascii.isAlphanumeric(c) or c == '-') {
            seg_len += 1;
        } else if (c == '_') {
            if (!allow_underscore_in_prefix) return false;
            seg_len += 1;
            last_two_has_underscore = true;
        } else {
            return false;
        }
    }
    if (dots == 0 or seg_len == 0) return false;
    if (last_two_has_underscore) return false;
    // Also verify the second-to-last segment didn't contain '_'
    var tail_dots: usize = 0;
    var j: usize = domain.len;
    while (j > 0) {
        j -= 1;
        if (domain[j] == '.') {
            tail_dots += 1;
            if (tail_dots >= 2) break;
        } else if (domain[j] == '_') {
            return false;
        }
    }
    return true;
}

fn trimTrailingAutolinkPunct(raw: []const u8) usize {
    var end = raw.len;
    while (end > 0) {
        const prev_end = end;
        // 1. Strip trailing punctuation
        while (end > 0) {
            switch (raw[end - 1]) {
                '?', '!', '.', ',', ':', '*', '_', '~' => end -= 1,
                else => break,
            }
        }
        // 2. Strip unbalanced ')'
        if (end > 0 and raw[end - 1] == ')') {
            var open_parens: usize = 0;
            var close_parens: usize = 0;
            for (raw[0..end]) |c| {
                if (c == '(') open_parens += 1 else if (c == ')') close_parens += 1;
            }
            while (end > 0 and raw[end - 1] == ')' and close_parens > open_parens) {
                end -= 1;
                close_parens -= 1;
            }
        }
        // 3. Strip trailing entity-like `&[A-Za-z0-9]+;`
        if (end > 0 and raw[end - 1] == ';') {
            var j = end - 1;
            while (j > 0 and std.ascii.isAlphanumeric(raw[j - 1])) : (j -= 1) {}
            if (j > 0 and raw[j - 1] == '&' and end - 1 > j) {
                end = j - 1;
            }
        }
        if (end == prev_end) break;
    }
    return end;
}

fn scanUrlEnd(text: []const u8, start: usize) usize {
    var i = start;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == '<') break;
    }
    return start + trimTrailingAutolinkPunct(text[start..i]);
}

/// Finds the earliest GFM extended autolink in `text` starting at or after `from_pos`.
pub fn findNextExtendedAutolink(text: []const u8, from_pos: usize) ?AutolinkSpan {
    var i = from_pos;
    while (i < text.len) {
        if (isValidBoundaryBefore(text, i)) {
            if (i + 4 < text.len and std.mem.startsWith(u8, text[i..], "www.")) {
                const end = scanUrlEnd(text, i);
                const after_www = text[i + 4 .. end];
                const slash_or_q = std.mem.indexOfAny(u8, after_www, "/?#") orelse after_www.len;
                const domain = after_www[0..slash_or_q];
                if (isValidDomain(domain, true)) {
                    return .{ .start = i, .end = end, .prepend_http = true };
                }
            } else if (i + 6 < text.len and (std.mem.startsWith(u8, text[i..], "http://") or std.mem.startsWith(u8, text[i..], "https://") or std.mem.startsWith(u8, text[i..], "ftp://"))) {
                const scheme_len: usize = if (text[i] == 'f') 6 else if (text[i + 4] == ':') 7 else 8;
                const end = scanUrlEnd(text, i);
                if (end > i + scheme_len) {
                    const after_scheme = text[i + scheme_len .. end];
                    const slash_or_q = std.mem.indexOfAny(u8, after_scheme, "/?#") orelse after_scheme.len;
                    const domain = after_scheme[0..slash_or_q];
                    if (isValidDomain(domain, true)) {
                        return .{ .start = i, .end = end };
                    }
                }
            }
        }

        // Email autolink: look for `@` or `mailto:`/`xmpp:`
        if (text[i] == '@') {
            var local_start = i;
            while (local_start > from_pos) {
                const c = text[local_start - 1];
                if (std.ascii.isAlphanumeric(c) or c == '.' or c == '_' or c == '+' or c == '-') {
                    local_start -= 1;
                } else {
                    break;
                }
            }
            if (local_start < i) {
                // Check boundary before email or mailto:/xmpp: prefix
                var final_start = local_start;
                var has_scheme = false;
                var is_xmpp = false;
                if (local_start >= 7 and std.mem.eql(u8, text[local_start - 7 .. local_start], "mailto:") and isValidBoundaryBefore(text, local_start - 7)) {
                    final_start = local_start - 7;
                    has_scheme = true;
                } else if (local_start >= 5 and std.mem.eql(u8, text[local_start - 5 .. local_start], "xmpp:") and isValidBoundaryBefore(text, local_start - 5)) {
                    final_start = local_start - 5;
                    has_scheme = true;
                    is_xmpp = true;
                } else if (!isValidBoundaryBefore(text, local_start) and local_start > from_pos) {
                    // Reject if preceded by invalid email local char like `/` or `:`
                    const prev = text[local_start - 1];
                    if (std.ascii.isAlphanumeric(prev) or prev == '/' or prev == ':') {
                        i += 1;
                        continue;
                    }
                }

                var dom_end = i + 1;
                while (dom_end < text.len) {
                    const c = text[dom_end];
                    if (std.ascii.isAlphanumeric(c) or c == '.' or c == '-' or c == '_') {
                        dom_end += 1;
                    } else {
                        break;
                    }
                }
                while (dom_end > i + 1 and text[dom_end - 1] == '.') {
                    dom_end -= 1;
                }
                const domain = text[i + 1 .. dom_end];
                if (domain.len > 0 and domain[domain.len - 1] != '-' and domain[domain.len - 1] != '_' and isValidDomain(domain, false)) {
                    var final_end = dom_end;
                    if (is_xmpp and final_end < text.len and text[final_end] == '/') {
                        final_end += 1;
                        while (final_end < text.len) : (final_end += 1) {
                            const rc = text[final_end];
                            if (rc == ' ' or rc == '\t' or rc == '\n' or rc == '\r' or rc == '<') break;
                        }
                        final_end = final_start + trimTrailingAutolinkPunct(text[final_start..final_end]);
                    }
                    return .{
                        .start = final_start,
                        .end = final_end,
                        .prepend_mailto = !has_scheme,
                    };
                }
            }
        }
        i += 1;
    }
    return null;
}

test "findNextExtendedAutolink matches GFM 6.9 rules" {
    const s1 = "Visit www.commonmark.org/help. for info";
    const m1 = findNextExtendedAutolink(s1, 0).?;
    try std.testing.expectEqualStrings("www.commonmark.org/help", s1[m1.start..m1.end]);
    try std.testing.expect(m1.prepend_http);

    const s2 = "See (https://example.com/a(b)c).";
    const m2 = findNextExtendedAutolink(s2, 0).?;
    try std.testing.expectEqualStrings("https://example.com/a(b)c", s2[m2.start..m2.end]);

    const s3 = "Mail ada@example.com.";
    const m3 = findNextExtendedAutolink(s3, 0).?;
    try std.testing.expectEqualStrings("ada@example.com", s3[m3.start..m3.end]);
    try std.testing.expect(m3.prepend_mailto);
}
