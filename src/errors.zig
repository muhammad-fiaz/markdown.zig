//! Public error types and diagnostic definitions for `markdown.zig`.

const std = @import("std");
const z = @import("zigantic");
const source_mod = @import("source.zig");

pub const SourceSpan = source_mod.SourceSpan;

/// Errors returned while parsing Markdown input or initializing a parser.
pub const ParseError = error{
    OutOfMemory,
    InvalidConfiguration,
    InvalidExtension,
    InvalidUtf8,
    InputTooLarge,
    NestingDepthExceeded,
    NodeLimitExceeded,
    ExtensionLimitExceeded,
    ParserLimitExceeded,
};

/// Errors returned while rendering an AST to an output format or writer.
pub const RenderError = error{
    OutOfMemory,
    InvalidConfiguration,
    OutputTooLarge,
    UnsupportedNode,
    UnsafeUrlRejected,
    WriteFailed,
    InvalidRenderState,
};

/// Errors returned by extension registration and custom extension operations.
pub const ExtensionError = error{
    OutOfMemory,
    InvalidConfiguration,
    DuplicateExtension,
    InvalidExtensionName,
    ConflictingExtension,
    ExtensionLimitExceeded,
    InvalidExtensionState,
};

/// Errors returned by configuration validation APIs.
pub const ValidationError = error{
    OutOfMemory,
    InvalidConfiguration,
};

/// Severity classification for non-fatal parser and renderer diagnostics.
pub const DiagnosticSeverity = enum {
    info,
    warning,
    @"error",
};

/// Machine-readable diagnostic codes emitted during parsing or rendering.
pub const DiagnosticCode = enum {
    invalid_utf8_replaced,
    null_byte_replaced,
    link_reference_redefined,
    unclosed_fence,
    unclosed_container,
    unsafe_url_filtered,
    raw_html_stripped,
    raw_html_escaped,
    lossy_conversion,
    unsupported_construct,
    extension_warning,
    extension_error,
    extension_conflict,
    limit_warning,
};

/// A single diagnostic emitted during parsing or rendering.
/// Strings are owned by the owning document or diagnostic list.
pub const Diagnostic = struct {
    severity: DiagnosticSeverity,
    code: DiagnosticCode,
    message: []const u8,
    span: ?SourceSpan = null,
    extension_name: ?[]const u8 = null,
};

const DiagnosticListConfigSchema = z.objectOf(.{
    .max_diagnostics = z.withDefault(z.integer(usize, .{ .min = 0 }), 1024),
}, .{});

/// Owning accumulator for renderer or standalone diagnostics.
pub const DiagnosticList = struct {
    allocator: std.mem.Allocator,
    max_diagnostics: usize = 1024,
    entries: std.ArrayList(Diagnostic) = .empty,
    arena: *std.heap.ArenaAllocator,

    /// Initializes a diagnostic list backed by `allocator` with `.{}` configuration.
    pub fn init(allocator: std.mem.Allocator, config: DiagnosticListConfigSchema.Value) std.mem.Allocator.Error!DiagnosticList {
        const arena = try allocator.create(std.heap.ArenaAllocator);
        errdefer allocator.destroy(arena);
        arena.* = std.heap.ArenaAllocator.init(allocator);
        return .{
            .allocator = allocator,
            .max_diagnostics = config.max_diagnostics,
            .entries = .empty,
            .arena = arena,
        };
    }

    /// Releases all diagnostics and arena memory.
    pub fn deinit(self: *DiagnosticList) void {
        self.entries.deinit(self.allocator);
        self.arena.deinit();
        self.allocator.destroy(self.arena);
        self.* = undefined;
    }

    /// Appends a diagnostic, copying string slices into the list arena.
    pub fn append(self: *DiagnosticList, diagnostic: Diagnostic) std.mem.Allocator.Error!void {
        if (self.entries.items.len >= self.max_diagnostics) return;
        const arena_alloc = self.arena.allocator();
        const msg_copy = try arena_alloc.dupe(u8, diagnostic.message);
        const ext_copy = if (diagnostic.extension_name) |ext|
            try arena_alloc.dupe(u8, ext)
        else
            null;
        try self.entries.append(self.allocator, .{
            .severity = diagnostic.severity,
            .code = diagnostic.code,
            .message = msg_copy,
            .span = diagnostic.span,
            .extension_name = ext_copy,
        });
    }

    /// Returns a borrowed slice of recorded diagnostics.
    pub fn items(self: *const DiagnosticList) []const Diagnostic {
        return self.entries.items;
    }
};

test "DiagnosticList owns copied strings and cleans up cleanly" {
    const allocator = std.testing.allocator;
    var list = try DiagnosticList.init(allocator, .{});
    defer list.deinit();

    var local_msg = [_]u8{ 'h', 'e', 'l', 'l', 'o' };
    try list.append(.{
        .severity = .warning,
        .code = .lossy_conversion,
        .message = &local_msg,
        .extension_name = "demo",
    });
    local_msg[0] = 'X';

    try std.testing.expectEqual(@as(usize, 1), list.items().len);
    try std.testing.expectEqualStrings("hello", list.items()[0].message);
    try std.testing.expectEqualStrings("demo", list.items()[0].extension_name.?);
}
