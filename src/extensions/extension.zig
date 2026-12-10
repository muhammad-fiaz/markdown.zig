//! Public Extension definition interface for built-in and external Markdown extensions.

const std = @import("std");
const errors = @import("../errors.zig");
const node_mod = @import("../ast/node.zig");
const ctx_mod = @import("context.zig");

pub const Node = node_mod.Node;
pub const ParseError = errors.ParseError;
pub const ExtensionError = errors.ExtensionError;
pub const BlockLine = ctx_mod.BlockLine;
pub const BlockStartResult = ctx_mod.BlockStartResult;
pub const BlockContinueResult = ctx_mod.BlockContinueResult;
pub const InlineMatchResult = ctx_mod.InlineMatchResult;
pub const BlockParseContext = ctx_mod.BlockParseContext;
pub const InlineParseContext = ctx_mod.InlineParseContext;
pub const PostProcessContext = ctx_mod.PostProcessContext;

/// Placement phase controlling when a custom block parser runs relative to core CommonMark blocks.
pub const BlockHookPhase = enum {
    /// Runs before core CommonMark block rules (after ATX/blockquote or even before).
    before_core,
    /// Runs after fenced code blocks and headings, before list items and paragraphs (default).
    after_fenced_code,
    /// Runs just before falling back to a plain paragraph.
    before_paragraph,
};

/// Custom block parser vtable.
pub const BlockParser = struct {
    phase: BlockHookPhase = .after_fenced_code,
    /// Attempts to open a custom block at the current line.
    try_start: *const fn (ctx: *BlockParseContext, line: BlockLine) ParseError!BlockStartResult,
    /// Called for each subsequent line while this custom block remains open.
    continue_block: ?*const fn (ctx: *BlockParseContext, node: *Node, state: ?*anyopaque, line: BlockLine) ParseError!BlockContinueResult = null,
    /// Called when the custom block closes, receiving accumulated raw lines if `collects_raw_lines` was true.
    finalize_block: ?*const fn (ctx: *BlockParseContext, node: *Node, state: ?*anyopaque, raw_lines: []const u8) ParseError!void = null,
};

/// Custom inline parser vtable.
pub const InlineParser = struct {
    /// Leading trigger bytes (e.g. `":@"`). Empty slice means invoked on every byte (slower).
    trigger_bytes: []const u8 = "",
    /// Attempts to parse inline syntax starting at `input[pos]`.
    try_parse: *const fn (ctx: *InlineParseContext, input: []const u8, pos: usize) ParseError!InlineMatchResult,
};

/// Custom symmetric inline delimiter syntax (e.g. `@@spoiler@@` or `==highlight==`).
pub const CustomDelimiterRule = struct {
    /// Delimiter byte character (must not conflict with `*`, `_`, `[`, `]`, `` ` ``, `\`).
    delimiter_char: u8,
    /// Exact run length required to match (e.g. `2` for `@@...@@`), or `1` / `2`.
    length: u8 = 2,
    /// Extension kind name emitted on the resulting `.extension` node (or built-in kind).
    kind_name: []const u8,
    /// Whether standard flanking rules apply (recommended `true`).
    require_flanking: bool = true,
};

/// Public Extension descriptor allowing external Zig packages to extend parsing and AST.
pub const Extension = struct {
    /// Unique lowercase identifier (e.g. `"warning"`, `"mention"`, `"mermaid"`).
    name: []const u8,
    /// Human-readable description.
    description: []const u8 = "",
    /// Ordering priority: higher priority extensions run before lower priority ones.
    priority: i32 = 0,
    /// Optional block parser hook.
    block_parser: ?BlockParser = null,
    /// Optional inline parser hook.
    inline_parser: ?InlineParser = null,
    /// Optional custom inline delimiter rule.
    delimiter_rule: ?CustomDelimiterRule = null,
    /// Optional document post-processing hook.
    post_process: ?*const fn (ctx: *PostProcessContext) ParseError!void = null,
    /// Optional opaque extension configuration pointer (owned by caller or registry cleanup).
    user_data: ?*anyopaque = null,
    /// Optional validator invoked when validating the registry or extension configuration.
    validate_config_fn: ?*const fn (user_data: ?*const anyopaque, allocator: std.mem.Allocator) ExtensionError!void = null,
    /// Optional destructor for `user_data` if owned by an ExtensionRegistry entry.
    deinit_user_data_fn: ?*const fn (user_data: ?*anyopaque, allocator: std.mem.Allocator) void = null,
};

test "Extension struct supports minimal and rich definitions" {
    const ext: Extension = .{
        .name = "sample",
        .priority = 10,
    };
    try std.testing.expectEqualStrings("sample", ext.name);
    try std.testing.expectEqual(@as(i32, 10), ext.priority);
    try std.testing.expect(ext.block_parser == null);
}
