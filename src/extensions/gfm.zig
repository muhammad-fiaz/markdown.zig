//! GitHub Flavored Markdown (GFM) 0.29-gfm profile descriptor and helpers.

const options_mod = @import("../options.zig");

pub const spec_version = "0.29-gfm";

/// Returns `ParseOptions` configured for GFM 0.29-gfm parsing.
pub fn parseOptions() options_mod.ParseOptions {
    return .{
        .profile = .gfm,
        .gfm = .{
            .enabled = true,
            .tables = true,
            .task_lists = true,
            .strikethrough = true,
            .autolinks = true,
            .disallowed_raw_html = true,
        },
    };
}

/// Returns `HtmlOptions` matching GFM 0.29-gfm specification rendering.
pub fn htmlOptions() options_mod.HtmlOptions {
    return options_mod.gfmSpecHtml();
}
