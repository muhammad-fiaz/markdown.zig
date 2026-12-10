//! Comprehensive configuration options for parsing, AST, security, and all output renderers.
//! All option types and `.{}` defaults are backed internally by `zigantic` schemas;
//! callers construct or override values using standard Zig anonymous struct literals (`.{}`).

const std = @import("std");
const z = @import("zigantic");
const errors = @import("errors.zig");
const limits_mod = @import("limits.zig");
const profile_mod = @import("profile.zig");
const node_mod = @import("ast/node.zig");
const node_type = @import("ast/node_type.zig");
const url_mod = @import("utilities/url.zig");
const registry_mod = @import("extensions/registry.zig");

pub const CompatibilityProfile = profile_mod.CompatibilityProfile;
pub const ResourceLimits = limits_mod.ResourceLimits;
pub const RenderLimits = limits_mod.RenderLimits;
pub const ExtensionRegistry = registry_mod.ExtensionRegistry;
pub const UrlSafetyPolicy = url_mod.UrlSafetyPolicy;
pub const RenderError = errors.RenderError;
pub const DiagnosticList = errors.DiagnosticList;
pub const Node = node_mod.Node;
pub const NodeKind = node_type.NodeKind;

fn optBool() type {
    return z.withDefault(z.nullable(z.boolean(.{})), null);
}

fn optString() type {
    return z.withDefault(z.nullable(z.string(.{})), null);
}

fn passPtr(comptime T: type, comptime default_val: T) type {
    return z.withDefault(z.custom(T, .{
        .check = struct {
            fn ok(_: T) bool {
                return true;
            }
        }.ok,
    }), default_val);
}

pub const CustomHtmlNodeFn = *const fn (
    writer: *std.Io.Writer,
    node: *const Node,
    user_ctx: ?*anyopaque,
) RenderError!bool;

pub const HtmlAttributeHookFn = *const fn (
    kind: NodeKind,
    node: *const Node,
    user_ctx: ?*anyopaque,
) ?[]const u8;

pub const UrlRewriterFn = ?*const fn (
    allocator: std.mem.Allocator,
    url: []const u8,
    is_image: bool,
) std.mem.Allocator.Error![]const u8;

pub const HeadingIdFn = ?*const fn (
    allocator: std.mem.Allocator,
    heading_text: []const u8,
    level: u8,
) std.mem.Allocator.Error![]u8;

pub const CustomMathRendererFn = ?*const fn (
    writer: *std.Io.Writer,
    literal: []const u8,
    is_block: bool,
) RenderError!void;

// --- Parser & AST Configuration Schemas ---

pub const CoreParseOptionsSchema = z.objectOf(.{
    .tab_width = z.withDefault(z.integer(u8, .{ .min = 1, .max = 16 }), 4),
    .strict_commonmark = z.withDefault(z.boolean(.{}), false),
    .validate_utf8 = z.withDefault(z.boolean(.{}), false),
    .replace_null_bytes = z.withDefault(z.boolean(.{}), true),
    .require_atx_space = optBool(),
    .allow_fenced_code = optBool(),
    .allow_setext_multiline = optBool(),
    .allow_paragraph_interrupt_list = optBool(),
    .allow_paragraph_interrupt_blockquote = optBool(),
    .allow_intraword_underscore = optBool(),
    .textarea_html_block = optBool(),
    .search_html_block = optBool(),
}, .{});

/// Core CommonMark / Markdown parsing options.
pub const CoreParseOptions = CoreParseOptionsSchema.Value;

pub const GfmOptionsSchema = z.objectOf(.{
    .enabled = optBool(),
    .tables = optBool(),
    .task_lists = optBool(),
    .strikethrough = optBool(),
    .autolinks = optBool(),
    .disallowed_raw_html = optBool(),
    .alerts = optBool(),
}, .{});

/// GitHub Flavored Markdown feature toggles (`null` inherits from active profile).
pub const GfmOptions = GfmOptionsSchema.Value;

pub const BuiltinExtensionsOptionsSchema = z.objectOf(.{
    .footnotes = optBool(),
    .heading_attributes = optBool(),
    .custom_containers = optBool(),
    .admonitions = optBool(),
    .definition_lists = optBool(),
    .superscript = optBool(),
    .subscript = optBool(),
    .highlight = optBool(),
    .inserted_text = optBool(),
    .emoji_shortcodes = optBool(),
    .math = optBool(),
    .frontmatter = optBool(),
    .abbreviations = optBool(),
    .citations = optBool(),
    .smart_punctuation = optBool(),
    .wiki_links = optBool(),
    .inline_attributes = optBool(),
    .directives = optBool(),
    .raw_tex = optBool(),
    .diagrams = optBool(),
    .toc_marker = optBool(),
}, .{});

/// Optional built-in syntax extension toggles (`null` inherits from active profile).
pub const BuiltinExtensionsOptions = BuiltinExtensionsOptionsSchema.Value;

pub const AstOptionsSchema = z.objectOf(.{
    .track_source_positions = z.withDefault(z.boolean(.{}), true),
    .retain_source = z.withDefault(z.boolean(.{}), false),
    .retain_reference_definitions = z.withDefault(z.boolean(.{}), true),
    .merge_adjacent_text = z.withDefault(z.boolean(.{}), true),
    .extract_toc = z.withDefault(z.boolean(.{}), false),
}, .{});

/// AST construction options.
pub const AstOptions = AstOptionsSchema.Value;

pub const DiagnosticsOptionsSchema = z.objectOf(.{
    .enabled = z.withDefault(z.boolean(.{}), true),
    .max_diagnostics = z.withDefault(z.integer(usize, .{ .min = 0 }), 1024),
    .warn_on_duplicate_references = z.withDefault(z.boolean(.{}), false),
    .warn_on_lossy_conversion = z.withDefault(z.boolean(.{}), true),
}, .{});

/// Parser diagnostics configuration.
pub const DiagnosticsOptions = DiagnosticsOptionsSchema.Value;

pub const ParseOverridesSchema = z.objectOf(.{
    .profile = z.withDefault(z.nullable(z.enumType(CompatibilityProfile, .{})), null),
    .max_input_size = z.withDefault(z.nullable(z.integer(usize, .{ .min = 1 })), null),
    .max_nesting_depth = z.withDefault(z.nullable(z.integer(usize, .{ .min = 1, .max = 4096 })), null),
    .track_source_positions = optBool(),
    .gfm_enabled = optBool(),
    .gfm_tables = optBool(),
    .gfm_task_lists = optBool(),
    .gfm_strikethrough = optBool(),
    .gfm_autolinks = optBool(),
    .footnotes = optBool(),
    .math = optBool(),
    .frontmatter = optBool(),
    .diagrams = optBool(),
}, .{});

/// Per-operation overrides applied on top of a reusable `ParseOptions`.
pub const ParseOverrides = ParseOverridesSchema.Value;

pub const ParseOptionsBaseSchema = z.objectOf(.{
    .profile = z.withDefault(z.enumType(CompatibilityProfile, .{}), .commonmark),
    .core = z.withDefault(CoreParseOptionsSchema, .{}),
    .gfm = z.withDefault(GfmOptionsSchema, .{}),
    .extensions = z.withDefault(BuiltinExtensionsOptionsSchema, .{}),
    .ast = z.withDefault(AstOptionsSchema, .{}),
    .limits = z.withDefault(limits_mod.ResourceLimitsSchema, .{}),
    .diagnostics = z.withDefault(DiagnosticsOptionsSchema, .{}),
    .registry = passPtr(?*const ExtensionRegistry, null),
}, .{});

/// Top-level parsing configuration. Supports `.{}` defaults.
pub const ParseOptions = ParseOptionsBaseSchema.Value;

// --- Security & HTML Sub-Option Schemas ---

/// Policy governing raw HTML blocks and inline raw HTML tags during HTML rendering.
pub const RawHtmlPolicy = enum {
    allow,
    escape,
    strip,
};

/// Policy governing unsafe URLs (e.g. `javascript:`, `vbscript:`, unsafe `data:`).
pub const UnsafeUrlPolicy = enum {
    reject,
    strip_href,
    allow,
};

const UrlSchemeSchema = z.refine(z.string(.{ .min = 1, .case = .lower }), .{
    .check = struct {
        fn ok(scheme: []const u8) bool {
            for (scheme) |c| {
                if (c == ':' or c <= 0x20) return false;
            }
            return true;
        }
    }.ok,
    .message = "allowed URL schemes must be lowercase ASCII without ':' or whitespace",
});

const SecurityOptionsBaseSchema = z.objectOf(.{
    .raw_html = z.withDefault(z.enumType(RawHtmlPolicy, .{}), .escape),
    .unsafe_urls = z.withDefault(z.enumType(UnsafeUrlPolicy, .{}), .reject),
    .gfm_disallowed_raw_html = z.withDefault(z.boolean(.{}), false),
    .allow_relative_urls = z.withDefault(z.boolean(.{}), true),
    .allow_protocol_relative_urls = z.withDefault(z.boolean(.{}), true),
    .allow_data_image_urls = z.withDefault(z.boolean(.{}), false),
    .allowed_url_schemes = z.withDefault(
        z.array(UrlSchemeSchema, .{}),
        &.{ "http", "https", "mailto", "tel" },
    ),
}, .{});

/// Internal validated schema for `SecurityOptions`.
pub const SecurityOptionsSchema = z.custom(SecurityOptionsBaseSchema.Value, .{
    .validate = struct {
        fn run(ctx: *z.Context, sec: SecurityOptionsBaseSchema.Value) error{ Reported, OutOfMemory }!void {
            try SecurityOptionsBaseSchema.check(ctx.state, sec, "$");
            if (!sec.allow_relative_urls and sec.allowed_url_schemes.len == 0) {
                try ctx.addIssue(.invalid_value, "cannot disallow relative URLs while allowed_url_schemes is empty");
            }
            if (sec.unsafe_urls == .reject) {
                for (sec.allowed_url_schemes) |s| {
                    if (std.mem.eql(u8, s, "javascript") or std.mem.eql(u8, s, "vbscript")) {
                        try ctx.addIssue(.invalid_value, "dangerous script scheme cannot be in allowed_url_schemes when unsafe_urls is .reject");
                        return;
                    }
                }
            }
        }
    }.run,
});

/// HTML rendering security policy. Safe by default for untrusted input.
pub const SecurityOptions = SecurityOptionsBaseSchema.Value;

pub const commonmark_spec_security: SecurityOptions = .{
    .raw_html = .allow,
    .unsafe_urls = .allow,
    .gfm_disallowed_raw_html = false,
};

pub const gfm_spec_security: SecurityOptions = .{
    .raw_html = .allow,
    .unsafe_urls = .allow,
    .gfm_disallowed_raw_html = true,
};

pub const strict_security: SecurityOptions = .{
    .raw_html = .strip,
    .unsafe_urls = .reject,
    .gfm_disallowed_raw_html = true,
    .allow_protocol_relative_urls = false,
    .allow_data_image_urls = false,
};

pub fn securityUrlPolicy(sec: SecurityOptions) UrlSafetyPolicy {
    return .{
        .allow_relative_urls = sec.allow_relative_urls,
        .allow_protocol_relative_urls = sec.allow_protocol_relative_urls,
        .allow_data_image_urls = sec.allow_data_image_urls,
        .allowed_schemes = sec.allowed_url_schemes,
    };
}

/// Heading ID generation mode for HTML rendering.
pub const HeadingIdStyle = enum {
    none,
    github,
    pandoc,
    kramdown,
    custom,
};

/// Fallback behavior when a renderer encounters an unhandled extension node.
pub const UnknownExtensionPolicy = enum {
    render_children,
    render_raw,
    comment,
    omit,
    error_on_unknown,
};

const HtmlCodeBlockOptionsBaseSchema = z.objectOf(.{
    .language_classes = z.withDefault(z.boolean(.{}), true),
    .language_class_prefix = z.withDefault(z.string(.{}), "language-"),
    .pre_class = optString(),
    .code_class = optString(),
    .preserve_attributes = z.withDefault(z.boolean(.{}), true),
}, .{});

pub const HtmlCodeBlockOptionsSchema = z.refine(HtmlCodeBlockOptionsBaseSchema, .{
    .check = struct {
        fn ok(v: HtmlCodeBlockOptionsBaseSchema.Value) bool {
            return !v.language_classes or v.language_class_prefix.len > 0;
        }
    }.ok,
    .message = "code_blocks.language_class_prefix cannot be empty when language_classes is true",
});

pub const HtmlCodeBlockOptions = HtmlCodeBlockOptionsSchema.Value;

pub const HtmlTableOptionsSchema = z.objectOf(.{
    .table_class = optString(),
    .omit_empty_tbody = z.withDefault(z.boolean(.{}), true),
    .use_align_attribute = z.withDefault(z.boolean(.{}), true),
    .use_style_text_align = z.withDefault(z.boolean(.{}), false),
}, .{});

pub const HtmlTableOptions = HtmlTableOptionsSchema.Value;

pub const HtmlTaskListOptionsSchema = z.objectOf(.{
    .enabled = z.withDefault(z.boolean(.{}), true),
    .disabled_inputs = z.withDefault(z.boolean(.{}), true),
    .checkbox_class = optString(),
    .item_class = optString(),
}, .{});

pub const HtmlTaskListOptions = HtmlTaskListOptionsSchema.Value;

pub const HtmlLinkOptionsSchema = z.objectOf(.{
    .rel = optString(),
    .target = optString(),
    .class_name = optString(),
    .url_rewriter = passPtr(UrlRewriterFn, null),
}, .{});

pub const HtmlLinkOptions = HtmlLinkOptionsSchema.Value;

pub const HtmlImageOptionsSchema = z.objectOf(.{
    .class_name = optString(),
    .lazy_loading = z.withDefault(z.boolean(.{}), false),
    .figure_with_caption = z.withDefault(z.boolean(.{}), false),
}, .{});

pub const HtmlImageOptions = HtmlImageOptionsSchema.Value;

pub const HtmlMathOptionsSchema = z.objectOf(.{
    .inline_tag = z.withDefault(z.string(.{ .min = 1 }), "span"),
    .inline_class = z.withDefault(z.string(.{}), "math math-inline"),
    .display_tag = z.withDefault(z.string(.{ .min = 1 }), "div"),
    .display_class = z.withDefault(z.string(.{}), "math math-display"),
    .custom_renderer = passPtr(CustomMathRendererFn, null),
}, .{});

pub const HtmlMathOptions = HtmlMathOptionsSchema.Value;

pub const HtmlDiagramOptionsSchema = z.objectOf(.{
    .enabled = z.withDefault(z.boolean(.{}), true),
    .figure_class = z.withDefault(z.string(.{ .min = 1 }), "markdown-diagram"),
    .container_class_prefix = z.withDefault(z.string(.{ .min = 1 }), "markdown-"),
    .source_class = z.withDefault(z.string(.{ .min = 1 }), "markdown-diagram-source"),
    .default_aria_label = z.withDefault(z.string(.{ .min = 1 }), "Diagram"),
    .include_figcaption = z.withDefault(z.boolean(.{}), true),
    .preserve_attributes = z.withDefault(z.boolean(.{}), true),
    .custom_renderer = passPtr(?CustomHtmlNodeFn, null),
    .custom_ctx = passPtr(?*anyopaque, null),
}, .{});

pub const HtmlDiagramOptions = HtmlDiagramOptionsSchema.Value;

pub const GitHubRenderOptionsSchema = z.objectOf(.{
    .render_alerts = z.withDefault(z.boolean(.{}), true),
    .repo_link_prefix = optString(),
    .repo_image_prefix = optString(),
    .issue_url_prefix = optString(),
    .commit_url_prefix = optString(),
    .mention_url_prefix = optString(),
}, .{});

pub const GitHubRenderOptions = GitHubRenderOptionsSchema.Value;

const HeadingIdPrefixSchema = z.refine(z.string(.{}), .{
    .check = struct {
        fn ok(prefix: []const u8) bool {
            for (prefix) |c| {
                if (c <= 0x20 or c == '"' or c == '\'' or c == '<' or c == '>') return false;
            }
            return true;
        }
    }.ok,
    .message = "heading_id_prefix contains disallowed HTML attribute characters",
});

const HtmlOptionsBaseSchema = z.objectOf(.{
    .xhtml = z.withDefault(z.boolean(.{}), false),
    .heading_ids = z.withDefault(z.enumType(HeadingIdStyle, .{}), .none),
    .heading_id_prefix = z.withDefault(HeadingIdPrefixSchema, ""),
    .heading_id_fn = passPtr(HeadingIdFn, null),
    .heading_anchors = z.withDefault(z.boolean(.{}), false),
    .heading_anchor_class = z.withDefault(z.string(.{}), "anchor"),
    .hard_break_html = z.withDefault(z.string(.{}), "<br />\n"),
    .soft_break_html = z.withDefault(z.string(.{}), "\n"),
    .escape_non_ascii = z.withDefault(z.boolean(.{}), false),
    .preserve_explicit_attributes = z.withDefault(z.boolean(.{}), true),
    .render_footnotes_section = z.withDefault(z.boolean(.{}), true),
    .code_blocks = z.withDefault(HtmlCodeBlockOptionsSchema, .{}),
    .tables = z.withDefault(HtmlTableOptionsSchema, .{}),
    .task_lists = z.withDefault(HtmlTaskListOptionsSchema, .{}),
    .links = z.withDefault(HtmlLinkOptionsSchema, .{}),
    .images = z.withDefault(HtmlImageOptionsSchema, .{}),
    .math = z.withDefault(HtmlMathOptionsSchema, .{}),
    .diagrams = z.withDefault(HtmlDiagramOptionsSchema, .{}),
    .github = z.withDefault(GitHubRenderOptionsSchema, .{}),
    .security = z.withDefault(SecurityOptionsBaseSchema, .{}),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .custom_node_renderer = passPtr(?CustomHtmlNodeFn, null),
    .custom_node_ctx = passPtr(?*anyopaque, null),
    .extra_class_hook = passPtr(?HtmlAttributeHookFn, null),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

pub const HtmlOptionsSchema = z.custom(HtmlOptionsBaseSchema.Value, .{
    .validate = struct {
        fn run(ctx: *z.Context, opts: HtmlOptionsBaseSchema.Value) error{ Reported, OutOfMemory }!void {
            try HtmlOptionsBaseSchema.check(ctx.state, opts, "$");
            try SecurityOptionsSchema.check(ctx.state, opts.security, "$.security");
            if (opts.heading_ids == .custom and opts.heading_id_fn == null) {
                try ctx.addIssue(.missing_field, "heading_ids = .custom requires heading_id_fn");
            }
        }
    }.run,
});

/// HTML5 / XHTML rendering configuration. Supports `.{}` defaults.
pub const HtmlOptions = HtmlOptionsBaseSchema.Value;

/// Returns HTML options matching the official CommonMark 0.31.2 specification suite.
pub fn commonmarkSpecHtml() HtmlOptions {
    return .{
        .security = commonmark_spec_security,
        .task_lists = .{ .enabled = false },
        .tables = .{ .use_align_attribute = true, .omit_empty_tbody = true },
        .github = .{ .render_alerts = false },
    };
}

/// Returns HTML options matching the official GFM 0.29-gfm specification suite.
pub fn gfmSpecHtml() HtmlOptions {
    return .{
        .security = gfm_spec_security,
        .task_lists = .{ .enabled = true, .disabled_inputs = true },
        .tables = .{ .use_align_attribute = true, .omit_empty_tbody = true },
        .github = .{ .render_alerts = false },
    };
}

// --- Secondary Renderer Configuration Schemas ---

pub const XhtmlOptionsSchema = z.objectOf(.{
    .heading_ids = z.withDefault(z.enumType(HeadingIdStyle, .{}), .none),
    .heading_id_prefix = z.withDefault(HeadingIdPrefixSchema, ""),
    .security = z.withDefault(SecurityOptionsBaseSchema, .{}),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// Dedicated XHTML serialization configuration.
pub const XhtmlOptions = XhtmlOptionsSchema.Value;

/// Converts `XhtmlOptions` into matching `HtmlOptions` with `xhtml = true`.
pub fn xhtmlToHtmlOptions(self: XhtmlOptions) HtmlOptions {
    return .{
        .xhtml = true,
        .heading_ids = self.heading_ids,
        .heading_id_prefix = self.heading_id_prefix,
        .security = self.security,
        .unknown_extension_policy = self.unknown_extension_policy,
        .limits = self.limits,
        .diagnostics = self.diagnostics,
    };
}

pub const TextLinkUrlFormat = enum {
    parens,
    brackets,
    inline_only,
};

pub const TextOptionsSchema = z.objectOf(.{
    .block_separator = z.withDefault(z.string(.{}), "\n\n"),
    .line_break = z.withDefault(z.string(.{}), "\n"),
    .soft_break = z.withDefault(z.string(.{}), " "),
    .include_link_urls = z.withDefault(z.boolean(.{}), false),
    .link_url_format = z.withDefault(z.enumType(TextLinkUrlFormat, .{}), .parens),
    .include_image_alt = z.withDefault(z.boolean(.{}), true),
    .heading_prefix = z.withDefault(z.string(.{}), ""),
    .bullet_marker = z.withDefault(z.string(.{}), "- "),
    .include_code_blocks = z.withDefault(z.boolean(.{}), true),
    .diagram_mode = z.withDefault(z.enumType(enum { source, placeholder, title_and_source, omit }, .{}), .source),
    .table_cell_separator = z.withDefault(z.string(.{}), "\t"),
    .table_row_separator = z.withDefault(z.string(.{}), "\n"),
    .include_footnotes = z.withDefault(z.boolean(.{}), true),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// Plain-text extraction configuration.
pub const TextOptions = TextOptionsSchema.Value;

/// Target dialect for AST-to-Markdown serialization.
pub const MarkdownDialect = enum {
    commonmark,
    gfm,
    original,
    multimarkdown,
    pandoc,
    php_markdown_extra,
    kramdown,
};

pub const MarkdownHeadingStyle = enum {
    preserve,
    atx,
    setext,
};

pub const MarkdownRenderOptionsSchema = z.objectOf(.{
    .dialect = z.withDefault(z.enumType(MarkdownDialect, .{}), .commonmark),
    .bullet_char = z.withDefault(z.integer(u8, .{ .min = 33, .max = 126 }), '-'),
    .fence_char = z.withDefault(z.integer(u8, .{ .min = 33, .max = 126 }), '`'),
    .heading_style = z.withDefault(z.enumType(MarkdownHeadingStyle, .{}), .atx),
    .thematic_break = z.withDefault(z.string(.{ .min = 3 }), "---"),
    .emit_frontmatter = z.withDefault(z.boolean(.{}), true),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// AST-to-Markdown serialization options.
pub const MarkdownRenderOptions = MarkdownRenderOptionsSchema.Value;

/// XML schema flavor.
pub const XmlSchema = enum {
    commonmark,
    semantic,
};

pub const XmlOptionsSchema = z.objectOf(.{
    .schema = z.withDefault(z.enumType(XmlSchema, .{}), .commonmark),
    .xml_declaration = z.withDefault(z.boolean(.{}), true),
    .indent = z.withDefault(z.integer(u8, .{ .min = 0, .max = 16 }), 2),
    .include_source_positions = z.withDefault(z.boolean(.{}), false),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// XML renderer configuration.
pub const XmlOptions = XmlOptionsSchema.Value;

pub const JsonOptionsSchema = z.objectOf(.{
    .pretty = z.withDefault(z.boolean(.{}), false),
    .indent = z.withDefault(z.integer(u8, .{ .min = 0, .max = 16 }), 2),
    .include_source_positions = z.withDefault(z.boolean(.{}), true),
    .include_metadata = z.withDefault(z.boolean(.{}), true),
    .include_references = z.withDefault(z.boolean(.{}), true),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// AST JSON serializer configuration.
pub const JsonOptions = JsonOptionsSchema.Value;

pub const TerminalOptionsSchema = z.objectOf(.{
    .ansi_colors = z.withDefault(z.boolean(.{}), true),
    .width = z.withDefault(z.integer(usize, .{ .min = 10, .max = 10_000 }), 80),
    .indent_spaces = z.withDefault(z.integer(usize, .{ .min = 0, .max = 16 }), 2),
    .show_link_urls = z.withDefault(z.boolean(.{}), true),
    .diagram_mode = z.withDefault(z.enumType(enum { source, placeholder, omit }, .{}), .source),
    .unicode_box_drawing = z.withDefault(z.boolean(.{}), true),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// Terminal ANSI renderer configuration.
pub const TerminalOptions = TerminalOptionsSchema.Value;

pub const BbcodeOptionsSchema = z.objectOf(.{
    .include_code_language = z.withDefault(z.boolean(.{}), true),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// BBCode renderer configuration.
pub const BbcodeOptions = BbcodeOptionsSchema.Value;

pub const LatexHeadingCommand = enum {
    section,
    chapter,
    part,
};

pub const LatexOptionsSchema = z.objectOf(.{
    .top_heading_command = z.withDefault(z.enumType(LatexHeadingCommand, .{}), .section),
    .use_hyperref = z.withDefault(z.boolean(.{}), true),
    .use_listings = z.withDefault(z.boolean(.{}), false),
    .use_booktabs = z.withDefault(z.boolean(.{}), false),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// LaTeX renderer configuration.
pub const LatexOptions = LatexOptionsSchema.Value;

pub const TypstOptionsSchema = z.objectOf(.{
    .heading_offset = z.withDefault(z.integer(u8, .{ .max = 6 }), 0),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// Typst renderer configuration.
pub const TypstOptions = TypstOptionsSchema.Value;

pub const RstOptionsSchema = z.objectOf(.{
    .heading_underlines = z.withDefault(z.string(.{ .min = 1 }), "=-~^\"'"),
    .unknown_extension_policy = z.withDefault(z.enumType(UnknownExtensionPolicy, .{}), .render_children),
    .limits = z.withDefault(limits_mod.RenderLimitsSchema, .{}),
    .diagnostics = passPtr(?*DiagnosticList, null),
}, .{});

/// reStructuredText serializer configuration.
pub const RstOptions = RstOptionsSchema.Value;

test "all option structs initialize cleanly with .{}" {
    const p: ParseOptions = .{};
    const h: HtmlOptions = .{};
    const x: XhtmlOptions = .{};
    const t: TextOptions = .{};
    const m: MarkdownRenderOptions = .{};
    const xml: XmlOptions = .{};
    const j: JsonOptions = .{};
    const term: TerminalOptions = .{};
    const bb: BbcodeOptions = .{};
    const tex: LatexOptions = .{};
    const typ: TypstOptions = .{};
    const rst: RstOptions = .{};

    try std.testing.expectEqual(CompatibilityProfile.commonmark, p.profile);
    try std.testing.expectEqual(RawHtmlPolicy.escape, h.security.raw_html);
    try std.testing.expectEqual(UnsafeUrlPolicy.reject, h.security.unsafe_urls);
    try std.testing.expect(xhtmlToHtmlOptions(x).xhtml);
    try std.testing.expectEqualStrings("\n\n", t.block_separator);
    try std.testing.expectEqual(MarkdownDialect.commonmark, m.dialect);
    try std.testing.expect(xml.xml_declaration);
    try std.testing.expect(j.include_source_positions);
    try std.testing.expect(term.ansi_colors);
    try std.testing.expect(bb.include_code_language);
    try std.testing.expect(tex.use_hyperref);
    try std.testing.expectEqual(@as(u8, 0), typ.heading_offset);
    try std.testing.expectEqual(@as(usize, 6), rst.heading_underlines.len);

    // Custom overrides overwrite specific fields while retaining zigantic schema defaults
    const custom_parse: ParseOptions = .{
        .profile = .gfm,
        .gfm = .{ .tables = true, .task_lists = false },
        .limits = .{ .max_nesting_depth = 64 },
    };
    try std.testing.expectEqual(CompatibilityProfile.gfm, custom_parse.profile);
    try std.testing.expectEqual(@as(?bool, false), custom_parse.gfm.task_lists);
    try std.testing.expectEqual(@as(usize, 64), custom_parse.limits.max_nesting_depth);
    try std.testing.expectEqual(@as(usize, 16 * 1024 * 1024), custom_parse.limits.max_input_size);
}
