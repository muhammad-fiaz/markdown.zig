//! Internal structured configuration and extension validation powered by `zigantic`.
//! Exposes clean validation APIs and owning `ValidationReport` results without leaking
//! internal `zigantic` types to callers.

const std = @import("std");
const z = @import("zigantic");

const errors = @import("errors.zig");
const limits_mod = @import("limits.zig");
const options_mod = @import("options.zig");
const config_mod = @import("config.zig");
const registry_mod = @import("extensions/registry.zig");

pub const ValidationError = errors.ValidationError;
pub const ResourceLimits = limits_mod.ResourceLimits;
pub const RenderLimits = limits_mod.RenderLimits;
pub const ParseOptions = options_mod.ParseOptions;
pub const HtmlOptions = options_mod.HtmlOptions;
pub const XhtmlOptions = options_mod.XhtmlOptions;
pub const TextOptions = options_mod.TextOptions;
pub const MarkdownRenderOptions = options_mod.MarkdownRenderOptions;
pub const XmlOptions = options_mod.XmlOptions;
pub const JsonOptions = options_mod.JsonOptions;
pub const TerminalOptions = options_mod.TerminalOptions;
pub const BbcodeOptions = options_mod.BbcodeOptions;
pub const LatexOptions = options_mod.LatexOptions;
pub const TypstOptions = options_mod.TypstOptions;
pub const RstOptions = options_mod.RstOptions;
pub const SecurityOptions = options_mod.SecurityOptions;
pub const ExtensionRegistry = registry_mod.ExtensionRegistry;

// Canonical schemas reused directly from `limits` and `options`.
pub const ResourceLimitsSchema = limits_mod.ResourceLimitsSchema;
pub const RenderLimitsSchema = limits_mod.RenderLimitsSchema;
pub const AstOptionsSchema = options_mod.AstOptionsSchema;
pub const DiagnosticsOptionsSchema = options_mod.DiagnosticsOptionsSchema;
pub const SecurityOptionsSchema = options_mod.SecurityOptionsSchema;
pub const HtmlOptionsSchema = options_mod.HtmlOptionsSchema;
pub const XhtmlOptionsSchema = options_mod.XhtmlOptionsSchema;
pub const TextOptionsSchema = options_mod.TextOptionsSchema;
pub const MarkdownRenderOptionsSchema = options_mod.MarkdownRenderOptionsSchema;
pub const JsonOptionsSchema = options_mod.JsonOptionsSchema;
pub const TerminalOptionsSchema = options_mod.TerminalOptionsSchema;
pub const XmlOptionsSchema = options_mod.XmlOptionsSchema;
pub const BbcodeOptionsSchema = options_mod.BbcodeOptionsSchema;
pub const LatexOptionsSchema = options_mod.LatexOptionsSchema;
pub const TypstOptionsSchema = options_mod.TypstOptionsSchema;
pub const RstOptionsSchema = options_mod.RstOptionsSchema;

const DecodeError = error{ Reported, OutOfMemory };

/// Validator callback returning `null` when valid, or an error message string when invalid.
pub fn ConfigValidatorFn(comptime T: type) type {
    return *const fn (value: T) ?[]const u8;
}

/// Owning validation report produced by configuration validation.
/// Caller owns the report and must invoke `deinit()`.
pub const ValidationReport = struct {
    issues: z.IssueList,

    pub fn isValid(self: *const ValidationReport) bool {
        return self.issues.isEmpty();
    }

    pub fn count(self: *const ValidationReport) usize {
        return self.issues.count();
    }

    pub fn firstMessage(self: *const ValidationReport) ?[]const u8 {
        const issue = self.issues.first() orelse return null;
        return issue.message;
    }

    pub fn firstPath(self: *const ValidationReport) ?[]const u8 {
        const issue = self.issues.first() orelse return null;
        return issue.path;
    }

    /// Renders issues into an allocated human-readable string using `allocator`.
    pub fn render(self: *const ValidationReport, allocator: std.mem.Allocator) ![]u8 {
        return try self.issues.render(allocator, .{});
    }

    /// Renders issues as a JSON array into an allocated slice using `allocator`.
    pub fn toJson(self: *const ValidationReport, allocator: std.mem.Allocator) ![]u8 {
        return try self.issues.toJson(allocator);
    }

    pub fn deinit(self: *ValidationReport) void {
        self.issues.deinit();
    }
};

/// Cross-field `zigantic` validator for `ParseOptions`.
pub const ParseOptionsSchema = z.custom(ParseOptions, .{
    .validate = struct {
        fn run(ctx: *z.Context, opts: ParseOptions) DecodeError!void {
            try options_mod.ParseOptionsBaseSchema.check(ctx.state, opts, "$");

            if (opts.gfm.enabled == false) {
                if (opts.gfm.tables == true or
                    opts.gfm.task_lists == true or
                    opts.gfm.strikethrough == true or
                    opts.gfm.autolinks == true or
                    opts.gfm.disallowed_raw_html == true)
                {
                    try ctx.addIssue(.invalid_value, "gfm.enabled = false conflicts with explicitly enabled GFM sub-features");
                }
            }

            const effective = config_mod.resolve(opts);
            if (opts.core.strict_commonmark) {
                if (opts.profile != .commonmark and opts.profile != .custom) {
                    try ctx.addIssue(.unsupported, "core.strict_commonmark cannot be combined with non-CommonMark profiles");
                }
                if (effective.hasAnyExtension()) {
                    try ctx.addIssue(.unsupported, "core.strict_commonmark cannot be combined with GFM or built-in extensions");
                }
                if (opts.registry) |reg| {
                    if (reg.items().len > 0) {
                        try ctx.addIssue(.unsupported, "core.strict_commonmark cannot be combined with registered extensions");
                    }
                }
            }

            if (opts.registry) |reg| {
                reg.validateAll() catch {
                    try ctx.addIssue(.invalid_value, "extension registry contains invalid extension configuration");
                };
            }
        }
    }.run,
});

/// Internal schema validation helper returning an owning `ValidationReport`.
pub fn validateSchema(
    comptime Schema: type,
    allocator: std.mem.Allocator,
    value: Schema.Value,
) std.mem.Allocator.Error!ValidationReport {
    return .{
        .issues = try z.validate(Schema, allocator, value, .{}),
    };
}

/// Fast-path allocation-free check using a stack scratch buffer; converts any issue to `error.InvalidConfiguration`.
pub fn checkSchemaFast(comptime Schema: type, value: Schema.Value) ValidationError!void {
    var buf: [8192]u8 = undefined;
    const issue = try z.checkFirst(Schema, value, &buf, .{});
    if (issue != null) return error.InvalidConfiguration;
}

/// Validates a custom extension or application configuration struct using an internal `zigantic` custom schema.
pub fn validateCustomConfig(
    comptime ConfigType: type,
    comptime validator_fn: ConfigValidatorFn(ConfigType),
    allocator: std.mem.Allocator,
    config: ConfigType,
) std.mem.Allocator.Error!ValidationReport {
    const CustomSchema = z.custom(ConfigType, .{
        .validate = struct {
            fn run(ctx: *z.Context, cfg: ConfigType) DecodeError!void {
                if (validator_fn(cfg)) |err_msg| {
                    try ctx.addIssue(.invalid_value, err_msg);
                }
            }
        }.run,
    });
    return validateSchema(CustomSchema, allocator, config);
}

/// Validates parser configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateParse(allocator: std.mem.Allocator, opts: ParseOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(ParseOptionsSchema, allocator, opts);
}

/// Validates HTML renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateHtml(allocator: std.mem.Allocator, opts: HtmlOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(HtmlOptionsSchema, allocator, opts);
}

/// Validates security configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateSecurity(allocator: std.mem.Allocator, opts: SecurityOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(SecurityOptionsSchema, allocator, opts);
}

/// Validates resource limits passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateLimits(allocator: std.mem.Allocator, limits: ResourceLimits) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(ResourceLimitsSchema, allocator, limits);
}

/// Validates AST JSON configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateJson(allocator: std.mem.Allocator, opts: JsonOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(JsonOptionsSchema, allocator, opts);
}

/// Validates terminal renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateTerminal(allocator: std.mem.Allocator, opts: TerminalOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(TerminalOptionsSchema, allocator, opts);
}

/// Validates XML renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateXml(allocator: std.mem.Allocator, opts: XmlOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(XmlOptionsSchema, allocator, opts);
}

/// Validates reStructuredText renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateRst(allocator: std.mem.Allocator, opts: RstOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(RstOptionsSchema, allocator, opts);
}

/// Validates XHTML renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateXhtml(allocator: std.mem.Allocator, opts: XhtmlOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(XhtmlOptionsSchema, allocator, opts);
}

/// Validates plain-text renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateText(allocator: std.mem.Allocator, opts: TextOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(TextOptionsSchema, allocator, opts);
}

/// Validates Markdown/GFM formatter configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateMarkdown(allocator: std.mem.Allocator, opts: MarkdownRenderOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(MarkdownRenderOptionsSchema, allocator, opts);
}

/// Validates BBCode renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateBbcode(allocator: std.mem.Allocator, opts: BbcodeOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(BbcodeOptionsSchema, allocator, opts);
}

/// Validates LaTeX renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateLatex(allocator: std.mem.Allocator, opts: LatexOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(LatexOptionsSchema, allocator, opts);
}

/// Validates Typst renderer configuration passed as `.{ ... }` and returns a structured `ValidationReport` owned by caller.
pub fn validateTypst(allocator: std.mem.Allocator, opts: TypstOptions) std.mem.Allocator.Error!ValidationReport {
    return validateSchema(TypstOptionsSchema, allocator, opts);
}

/// Validates an `ExtensionRegistry` and all registered extension configs.
pub fn validateRegistry(allocator: std.mem.Allocator, registry: *const ExtensionRegistry) std.mem.Allocator.Error!ValidationReport {
    const RegSchema = z.custom(*const ExtensionRegistry, .{
        .validate = struct {
            fn run(ctx: *z.Context, reg: *const ExtensionRegistry) DecodeError!void {
                try registry_mod.RegistryConfigSchema.check(ctx.state, reg.config, "$.config");
                if (reg.items().len > reg.config.max_extensions) {
                    try ctx.addIssue(.too_large, "extension count exceeds max_extensions");
                }
                for (reg.items()) |entry| {
                    if (!ExtensionRegistry.isValidName(entry.extension.name)) {
                        try ctx.addIssue(.invalid_format, "invalid extension name");
                    }
                    if (entry.extension.validate_config_fn) |vfn| {
                        vfn(entry.extension.user_data, ctx.allocator()) catch {
                            try ctx.addIssue(.invalid_value, "extension configuration validation failed");
                        };
                    }
                }
            }
        }.run,
    });
    return validateSchema(RegSchema, allocator, registry);
}

test "validation catches invalid limits, conflicting GFM options, and invalid HTML/renderer settings" {
    const allocator = std.testing.allocator;

    var ok = try validateParse(allocator, .{});
    defer ok.deinit();
    try std.testing.expect(ok.isValid());

    var bad_limits = try validateParse(allocator, .{
        .limits = .{ .max_input_size = 0, .max_nesting_depth = 0 },
    });
    defer bad_limits.deinit();
    try std.testing.expect(!bad_limits.isValid());
    try std.testing.expect(bad_limits.count() >= 2);

    var conflict = try validateParse(allocator, .{
        .gfm = .{ .enabled = false, .tables = true },
    });
    defer conflict.deinit();
    try std.testing.expect(!conflict.isValid());

    var strict_conflict = try validateParse(allocator, .{
        .profile = .gfm,
        .core = .{ .strict_commonmark = true },
    });
    defer strict_conflict.deinit();
    try std.testing.expect(!strict_conflict.isValid());

    var bad_html = try validateHtml(allocator, .{
        .heading_ids = .custom,
        .heading_id_fn = null,
    });
    defer bad_html.deinit();
    try std.testing.expect(!bad_html.isValid());

    var bad_term = try validateTerminal(allocator, .{ .width = 2 });
    defer bad_term.deinit();
    try std.testing.expect(!bad_term.isValid());

    var bad_rst = try validateRst(allocator, .{ .heading_underlines = "" });
    defer bad_rst.deinit();
    try std.testing.expect(!bad_rst.isValid());

    var bad_code_cls = try validateHtml(allocator, .{
        .code_blocks = .{ .language_classes = true, .language_class_prefix = "" },
    });
    defer bad_code_cls.deinit();
    try std.testing.expect(!bad_code_cls.isValid());

    var bad_prefix = try validateHtml(allocator, .{
        .heading_id_prefix = "bad id\"",
    });
    defer bad_prefix.deinit();
    try std.testing.expect(!bad_prefix.isValid());

    var bad_sec = try validateSecurity(allocator, .{
        .unsafe_urls = .reject,
        .allowed_url_schemes = &.{"javascript"},
    });
    defer bad_sec.deinit();
    try std.testing.expect(!bad_sec.isValid());

    var bad_json = try validateJson(allocator, .{ .indent = 32 });
    defer bad_json.deinit();
    try std.testing.expect(!bad_json.isValid());

    var bad_xml = try validateXml(allocator, .{ .indent = 32 });
    defer bad_xml.deinit();
    try std.testing.expect(!bad_xml.isValid());

    try checkSchemaFast(ParseOptionsSchema, .{});
    try checkSchemaFast(HtmlOptionsSchema, .{});
    try std.testing.expectError(error.InvalidConfiguration, checkSchemaFast(ParseOptionsSchema, .{
        .gfm = .{ .enabled = false, .strikethrough = true },
    }));
}
