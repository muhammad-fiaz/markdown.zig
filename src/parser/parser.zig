//! Top-level Markdown parser entry points (`parse`, `parseWithOverrides`, `Parser`).

const std = @import("std");
const errors = @import("../errors.zig");
const limits_mod = @import("../limits.zig");
const options_mod = @import("../options.zig");
const config_mod = @import("../config.zig");
const validation = @import("../validation.zig");
const document_mod = @import("../ast/document.zig");
const traversal = @import("../ast/traversal.zig");
const unicode = @import("../utilities/unicode.zig");
const text_util = @import("../utilities/text.zig");
const block_parser = @import("block.zig");
const ext_ctx = @import("../extensions/context.zig");
const footnotes_ext = @import("../extensions/footnotes.zig");

pub const Document = document_mod.Document;
pub const ParseOptions = options_mod.ParseOptions;
pub const ParseOverrides = options_mod.ParseOverrides;
pub const ParseError = errors.ParseError;

/// Reusable, allocator-free Markdown parser configured with validated `ParseOptions`.
pub const Parser = struct {
    options: ParseOptions,

    /// Initializes a `Parser` after validating `options` with `zigantic`.
    pub fn init(options: ParseOptions) ParseError!Parser {
        validation.checkSchemaFast(validation.ParseOptionsSchema, options) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidConfiguration => return error.InvalidConfiguration,
        };
        return .{ .options = options };
    }

    /// Parses `source` using `allocator` and optional per-operation `overrides`.
    /// Caller owns the returned `Document` and must call `document.deinit(allocator)`.
    pub fn parse(
        self: Parser,
        allocator: std.mem.Allocator,
        source: []const u8,
        overrides: ParseOverrides,
    ) ParseError!Document {
        return parseWithOverrides(allocator, source, self.options, overrides);
    }
};

/// Parses Markdown `source` into an owned `Document` using caller-supplied `allocator` and `options`.
/// Caller owns the returned `Document` and must call `document.deinit(allocator)`.
pub fn parse(
    allocator: std.mem.Allocator,
    source: []const u8,
    options: ParseOptions,
) ParseError!Document {
    validation.checkSchemaFast(validation.ParseOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    const cfg = config_mod.resolve(options);
    var tracker = limits_mod.LimitTracker.init(cfg.limits);
    try tracker.checkInputSize(source.len);

    var doc = try Document.init(allocator);
    errdefer doc.deinit(allocator);
    doc.profile = cfg.profile;

    // Temporary parser arena backed by caller-provided `allocator`, freed before returning.
    var temp_arena = std.heap.ArenaAllocator.init(allocator);
    defer temp_arena.deinit();
    const temp_alloc = temp_arena.allocator();

    var diagnostics: std.ArrayList(errors.Diagnostic) = .empty;
    defer diagnostics.deinit(temp_alloc);

    var cleanups: std.ArrayList(document_mod.ExtensionCleanup) = .empty;
    defer cleanups.deinit(temp_alloc);
    errdefer {
        for (cleanups.items) |c| c.deinit_fn(c.user_data, allocator);
    }

    // UTF-8 & NUL byte sanitization per CommonMark 2.3
    const sanitized = unicode.sanitizeUtf8(
        temp_alloc,
        source,
        cfg.replace_null_bytes,
        cfg.validate_utf8,
    ) catch |err| switch (err) {
        error.InvalidUtf8 => return error.InvalidUtf8,
        error.OutOfMemory => return error.OutOfMemory,
    };

    if (cfg.diagnostics.enabled) {
        if (sanitized.had_null and diagnostics.items.len < cfg.diagnostics.max_diagnostics) {
            try diagnostics.append(temp_alloc, .{
                .severity = .warning,
                .code = .null_byte_replaced,
                .message = try doc.dupeString("NUL byte replaced with U+FFFD per CommonMark 2.3"),
            });
        }
        if (sanitized.had_invalid_utf8 and diagnostics.items.len < cfg.diagnostics.max_diagnostics) {
            try diagnostics.append(temp_alloc, .{
                .severity = .warning,
                .code = .invalid_utf8_replaced,
                .message = try doc.dupeString("invalid UTF-8 byte sequence replaced with U+FFFD"),
            });
        }
    }

    if (cfg.ast.retain_source) {
        doc.source = try doc.dupeString(source);
    }

    var bp = try block_parser.BlockParser.init(
        &doc,
        cfg,
        temp_alloc,
        allocator,
        &tracker,
        &diagnostics,
        &cleanups,
        sanitized.bytes,
    );
    defer bp.deinit();

    try bp.parseAll();

    // Footnote reference numbering
    if (cfg.footnotes and doc.footnotes.len > 0) {
        try footnotes_ext.resolveFootnoteNumbers(temp_alloc, &doc);
    }

    // Optional TOC extraction
    if (cfg.ast.extract_toc) {
        const extracted = try traversal.extractHeadings(temp_alloc, &doc);
        defer traversal.freeExtractedHeadings(temp_alloc, extracted);

        var toc_list = try doc.nodeAllocator().alloc(document_mod.TocEntry, extracted.len);
        for (extracted, 0..) |h, i| {
            const gen_id = h.id orelse try text_util.slugify(doc.nodeAllocator(), h.text, .github);
            toc_list[i] = .{
                .level = h.level,
                .text = try doc.dupeString(h.text),
                .id = gen_id,
                .node = h.node,
            };
        }
        doc.toc = toc_list;
    }

    // Run registered extension post-processors
    if (cfg.registry) |reg| {
        for (reg.items()) |entry| {
            if (!entry.enabled) continue;
            const pp = entry.extension.post_process orelse continue;
            try tracker.enterExtension();
            defer tracker.leaveExtension();
            var pctx = ext_ctx.PostProcessContext{
                .doc = &doc,
                .temp_allocator = temp_alloc,
                .backing_allocator = allocator,
                .tracker = &tracker,
                .diagnostics = &diagnostics,
                .cleanups = &cleanups,
                .extension_data = entry.extension.user_data,
                .extension_name = entry.extension.name,
            };
            try pp(&pctx);
        }
    }

    if (diagnostics.items.len > 0) {
        doc.diagnostics = try doc.nodeAllocator().dupe(errors.Diagnostic, diagnostics.items);
    }
    if (cleanups.items.len > 0) {
        doc.extension_cleanups = try doc.nodeAllocator().dupe(document_mod.ExtensionCleanup, cleanups.items);
    }

    return doc;
}

/// Parses `source` applying `overrides` onto a reusable `base` `ParseOptions`.
pub fn parseWithOverrides(
    allocator: std.mem.Allocator,
    source: []const u8,
    base: ParseOptions,
    overrides: ParseOverrides,
) ParseError!Document {
    return parse(allocator, source, config_mod.applyOverrides(base, overrides));
}

test "parse and Parser handle options, overrides, validation errors, and clean deinit" {
    const allocator = std.testing.allocator;

    const doc = try parse(allocator, "# Hello\n\n**Zig**", .{});
    defer doc.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 2), doc.root.children.len);

    const reusable = try Parser.init(.{ .profile = .gfm });
    const doc2 = try reusable.parse(allocator, "~~strike~~", .{ .footnotes = true });
    defer doc2.deinit(allocator);
    try std.testing.expectEqual(@import("../ast/node_type.zig").NodeKind.strikethrough, doc2.root.children[0].children[0].kind());

    try std.testing.expectError(error.InvalidConfiguration, parse(allocator, "hi", .{
        .gfm = .{ .enabled = false, .tables = true },
    }));
}
