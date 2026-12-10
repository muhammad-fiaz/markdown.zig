//! CommonMark 0.31.2 specification profile descriptor and helpers.

const options_mod = @import("../options.zig");

pub const spec_version = "0.31.2";

/// Returns `ParseOptions` configured for strict CommonMark 0.31.2 parsing.
pub fn parseOptions() options_mod.ParseOptions {
    return .{
        .profile = .commonmark,
        .core = .{ .strict_commonmark = true },
    };
}

/// Returns `HtmlOptions` matching CommonMark 0.31.2 specification rendering.
pub fn htmlOptions() options_mod.HtmlOptions {
    return options_mod.commonmarkSpecHtml();
}
