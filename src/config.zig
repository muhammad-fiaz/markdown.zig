//! Effective configuration resolution combining compatibility profiles,
//! explicit feature toggles, and per-operation overrides deterministically.

const std = @import("std");
const options_mod = @import("options.zig");
const limits_mod = @import("limits.zig");
const profile_mod = @import("profile.zig");
const registry_mod = @import("extensions/registry.zig");

pub const CompatibilityProfile = profile_mod.CompatibilityProfile;
pub const ParseOptions = options_mod.ParseOptions;
pub const ParseOverrides = options_mod.ParseOverrides;
pub const ResourceLimits = limits_mod.ResourceLimits;
pub const ExtensionRegistry = registry_mod.ExtensionRegistry;

/// Fully resolved, deterministic boolean & numeric configuration passed to the parser.
pub const EffectiveConfig = struct {
    profile: CompatibilityProfile,
    tab_width: u8,
    strict_commonmark: bool,
    validate_utf8: bool,
    replace_null_bytes: bool,

    // Core dialect syntax rules
    require_atx_space: bool,
    allow_fenced_code: bool,
    allow_setext_multiline: bool,
    allow_paragraph_interrupt_list: bool,
    allow_paragraph_interrupt_blockquote: bool,
    allow_intraword_underscore: bool,
    textarea_html_block: bool,
    search_html_block: bool,

    // GFM features
    gfm_tables: bool,
    gfm_task_lists: bool,
    gfm_strikethrough: bool,
    gfm_autolinks: bool,
    gfm_disallowed_raw_html: bool,
    gfm_alerts: bool,

    // Optional built-in extensions
    footnotes: bool,
    heading_attributes: bool,
    custom_containers: bool,
    admonitions: bool,
    definition_lists: bool,
    superscript: bool,
    subscript: bool,
    highlight: bool,
    inserted_text: bool,
    emoji_shortcodes: bool,
    math: bool,
    frontmatter: bool,
    abbreviations: bool,
    citations: bool,
    smart_punctuation: bool,
    wiki_links: bool,
    inline_attributes: bool,
    directives: bool,
    raw_tex: bool,
    diagrams: bool,
    toc_marker: bool,

    // AST & Diagnostics & Limits & Registry
    ast: options_mod.AstOptions,
    limits: ResourceLimits,
    diagnostics: options_mod.DiagnosticsOptions,
    registry: ?*const ExtensionRegistry,

    /// Returns true if any non-CommonMark syntax extension or GFM feature is active.
    pub fn hasAnyExtension(self: EffectiveConfig) bool {
        return self.gfm_tables or
            self.gfm_task_lists or
            self.gfm_strikethrough or
            self.gfm_autolinks or
            self.gfm_alerts or
            self.footnotes or
            self.heading_attributes or
            self.custom_containers or
            self.admonitions or
            self.definition_lists or
            self.superscript or
            self.subscript or
            self.highlight or
            self.inserted_text or
            self.emoji_shortcodes or
            self.math or
            self.frontmatter or
            self.abbreviations or
            self.citations or
            self.smart_punctuation or
            self.wiki_links or
            self.inline_attributes or
            self.directives or
            self.raw_tex or
            self.diagrams or
            self.toc_marker;
    }
};

/// Applies optional `overrides` onto a copy of `base`.
pub fn applyOverrides(base: ParseOptions, overrides: ParseOverrides) ParseOptions {
    var out = base;
    if (overrides.profile) |p| out.profile = p;
    if (overrides.max_input_size) |v| out.limits.max_input_size = v;
    if (overrides.max_nesting_depth) |v| out.limits.max_nesting_depth = v;
    if (overrides.track_source_positions) |v| out.ast.track_source_positions = v;
    if (overrides.gfm_enabled) |v| out.gfm.enabled = v;
    if (overrides.gfm_tables) |v| out.gfm.tables = v;
    if (overrides.gfm_task_lists) |v| out.gfm.task_lists = v;
    if (overrides.gfm_strikethrough) |v| out.gfm.strikethrough = v;
    if (overrides.gfm_autolinks) |v| out.gfm.autolinks = v;
    if (overrides.footnotes) |v| out.extensions.footnotes = v;
    if (overrides.math) |v| out.extensions.math = v;
    if (overrides.frontmatter) |v| out.extensions.frontmatter = v;
    if (overrides.diagrams) |v| out.extensions.diagrams = v;
    return out;
}

/// Resolves `ParseOptions` into deterministic `EffectiveConfig` following precedence:
/// 1. Base compatibility profile defaults
/// 2. Explicit `gfm.enabled` preset (if specified)
/// 3. Individual feature overrides
pub fn resolve(opts: ParseOptions) EffectiveConfig {
    const p = opts.profile;

    // Profile base flags
    var cfg = EffectiveConfig{
        .profile = p,
        .tab_width = opts.core.tab_width,
        .strict_commonmark = opts.core.strict_commonmark,
        .validate_utf8 = opts.core.validate_utf8,
        .replace_null_bytes = opts.core.replace_null_bytes,

        .require_atx_space = p != .original,
        .allow_fenced_code = p != .original,
        .allow_setext_multiline = p != .original,
        .allow_paragraph_interrupt_list = p != .original,
        .allow_paragraph_interrupt_blockquote = p != .original,
        .allow_intraword_underscore = false,
        .textarea_html_block = (p != .gfm),
        .search_html_block = true,

        .gfm_tables = false,
        .gfm_task_lists = false,
        .gfm_strikethrough = false,
        .gfm_autolinks = false,
        .gfm_disallowed_raw_html = false,
        .gfm_alerts = false,

        .footnotes = false,
        .heading_attributes = false,
        .custom_containers = false,
        .admonitions = false,
        .definition_lists = false,
        .superscript = false,
        .subscript = false,
        .highlight = false,
        .inserted_text = false,
        .emoji_shortcodes = false,
        .math = false,
        .frontmatter = false,
        .abbreviations = false,
        .citations = false,
        .smart_punctuation = false,
        .wiki_links = false,
        .inline_attributes = false,
        .directives = false,
        .raw_tex = false,
        .diagrams = false,
        .toc_marker = false,

        .ast = opts.ast,
        .limits = opts.limits,
        .diagnostics = opts.diagnostics,
        .registry = opts.registry,
    };

    // Apply profile presets
    switch (p) {
        .commonmark, .original, .custom => {},
        .gfm => {
            cfg.gfm_tables = true;
            cfg.gfm_task_lists = true;
            cfg.gfm_strikethrough = true;
            cfg.gfm_autolinks = true;
            cfg.gfm_disallowed_raw_html = true;
            cfg.gfm_alerts = true;
        },
        .multimarkdown => {
            cfg.gfm_tables = true;
            cfg.footnotes = true;
            cfg.citations = true;
            cfg.definition_lists = true;
            cfg.math = true;
            cfg.frontmatter = true;
            cfg.smart_punctuation = true;
            cfg.inline_attributes = true;
            cfg.superscript = true;
            cfg.subscript = true;
        },
        .pandoc => {
            cfg.gfm_tables = true;
            cfg.gfm_strikethrough = true;
            cfg.footnotes = true;
            cfg.heading_attributes = true;
            cfg.custom_containers = true;
            cfg.definition_lists = true;
            cfg.superscript = true;
            cfg.subscript = true;
            cfg.highlight = true;
            cfg.math = true;
            cfg.frontmatter = true;
            cfg.citations = true;
            cfg.smart_punctuation = true;
            cfg.inline_attributes = true;
            cfg.raw_tex = true;
        },
        .php_markdown_extra => {
            cfg.gfm_tables = true;
            cfg.footnotes = true;
            cfg.definition_lists = true;
            cfg.abbreviations = true;
            cfg.heading_attributes = true;
            cfg.inline_attributes = true;
        },
        .kramdown => {
            cfg.gfm_tables = true;
            cfg.footnotes = true;
            cfg.definition_lists = true;
            cfg.abbreviations = true;
            cfg.heading_attributes = true;
            cfg.inline_attributes = true;
            cfg.math = true;
            cfg.smart_punctuation = true;
        },
        .python_markdown => {
            cfg.gfm_tables = true;
            cfg.footnotes = true;
            cfg.definition_lists = true;
            cfg.abbreviations = true;
            cfg.admonitions = true;
            cfg.heading_attributes = true;
            cfg.toc_marker = true;
        },
        .gitlab => {
            cfg.gfm_tables = true;
            cfg.gfm_task_lists = true;
            cfg.gfm_strikethrough = true;
            cfg.gfm_autolinks = true;
            cfg.gfm_disallowed_raw_html = true;
            cfg.gfm_alerts = true;
            cfg.footnotes = true;
            cfg.math = true;
            cfg.diagrams = true;
            cfg.toc_marker = true;
        },
        .obsidian => {
            cfg.gfm_tables = true;
            cfg.gfm_task_lists = true;
            cfg.gfm_strikethrough = true;
            cfg.gfm_autolinks = true;
            cfg.gfm_alerts = true;
            cfg.footnotes = true;
            cfg.highlight = true;
            cfg.math = true;
            cfg.frontmatter = true;
            cfg.wiki_links = true;
        },
    }

    // Apply explicit core overrides
    if (opts.core.require_atx_space) |v| cfg.require_atx_space = v;
    if (opts.core.allow_fenced_code) |v| cfg.allow_fenced_code = v;
    if (opts.core.allow_setext_multiline) |v| cfg.allow_setext_multiline = v;
    if (opts.core.allow_paragraph_interrupt_list) |v| cfg.allow_paragraph_interrupt_list = v;
    if (opts.core.allow_paragraph_interrupt_blockquote) |v| cfg.allow_paragraph_interrupt_blockquote = v;
    if (opts.core.allow_intraword_underscore) |v| cfg.allow_intraword_underscore = v;
    if (opts.core.textarea_html_block) |v| cfg.textarea_html_block = v;
    if (opts.core.search_html_block) |v| cfg.search_html_block = v;

    // Apply explicit GFM master switch
    if (opts.gfm.enabled) |enabled| {
        cfg.gfm_tables = enabled;
        cfg.gfm_task_lists = enabled;
        cfg.gfm_strikethrough = enabled;
        cfg.gfm_autolinks = enabled;
        cfg.gfm_disallowed_raw_html = enabled;
        cfg.gfm_alerts = enabled;
    }

    // Apply explicit GFM individual feature flags
    if (opts.gfm.tables) |v| cfg.gfm_tables = v;
    if (opts.gfm.task_lists) |v| cfg.gfm_task_lists = v;
    if (opts.gfm.strikethrough) |v| cfg.gfm_strikethrough = v;
    if (opts.gfm.autolinks) |v| cfg.gfm_autolinks = v;
    if (opts.gfm.disallowed_raw_html) |v| cfg.gfm_disallowed_raw_html = v;
    if (opts.gfm.alerts) |v| cfg.gfm_alerts = v;

    // Apply explicit built-in extension flags
    if (opts.extensions.footnotes) |v| cfg.footnotes = v;
    if (opts.extensions.heading_attributes) |v| cfg.heading_attributes = v;
    if (opts.extensions.custom_containers) |v| cfg.custom_containers = v;
    if (opts.extensions.admonitions) |v| cfg.admonitions = v;
    if (opts.extensions.definition_lists) |v| cfg.definition_lists = v;
    if (opts.extensions.superscript) |v| cfg.superscript = v;
    if (opts.extensions.subscript) |v| cfg.subscript = v;
    if (opts.extensions.highlight) |v| cfg.highlight = v;
    if (opts.extensions.inserted_text) |v| cfg.inserted_text = v;
    if (opts.extensions.emoji_shortcodes) |v| cfg.emoji_shortcodes = v;
    if (opts.extensions.math) |v| cfg.math = v;
    if (opts.extensions.frontmatter) |v| cfg.frontmatter = v;
    if (opts.extensions.abbreviations) |v| cfg.abbreviations = v;
    if (opts.extensions.citations) |v| cfg.citations = v;
    if (opts.extensions.smart_punctuation) |v| cfg.smart_punctuation = v;
    if (opts.extensions.wiki_links) |v| cfg.wiki_links = v;
    if (opts.extensions.inline_attributes) |v| cfg.inline_attributes = v;
    if (opts.extensions.directives) |v| cfg.directives = v;
    if (opts.extensions.raw_tex) |v| cfg.raw_tex = v;
    if (opts.extensions.diagrams) |v| cfg.diagrams = v;
    if (opts.extensions.toc_marker) |v| cfg.toc_marker = v;

    return cfg;
}

test "resolve respects profile defaults and individual overrides" {
    const cm = resolve(.{});
    try std.testing.expect(!cm.gfm_tables);
    try std.testing.expect(!cm.footnotes);
    try std.testing.expect(cm.require_atx_space);

    const gfm_partial = resolve(.{
        .profile = .gfm,
        .gfm = .{ .task_lists = false },
    });
    try std.testing.expect(gfm_partial.gfm_tables);
    try std.testing.expect(!gfm_partial.gfm_task_lists);
    try std.testing.expect(gfm_partial.gfm_strikethrough);
    try std.testing.expect(gfm_partial.gfm_autolinks);

    const orig = resolve(.{ .profile = .original });
    try std.testing.expect(!orig.require_atx_space);
    try std.testing.expect(!orig.allow_fenced_code);

    const overridden = applyOverrides(.{ .profile = .commonmark }, .{
        .gfm_enabled = true,
        .gfm_tables = false,
        .footnotes = true,
    });
    const eff = resolve(overridden);
    try std.testing.expect(!eff.gfm_tables);
    try std.testing.expect(eff.gfm_strikethrough);
    try std.testing.expect(eff.footnotes);
}
