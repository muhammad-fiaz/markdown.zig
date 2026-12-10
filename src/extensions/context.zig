//! Public execution contexts passed to custom block, inline, and post-process extensions.

const std = @import("std");
const errors = @import("../errors.zig");
const source = @import("../source.zig");
const limits = @import("../limits.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const whitespace = @import("../parser/whitespace.zig");

pub const Node = node_mod.Node;
pub const NodePayload = node_mod.NodePayload;
pub const ExtensionNodeData = node_mod.ExtensionNodeData;
pub const Document = document_mod.Document;
pub const ExtensionCleanup = document_mod.ExtensionCleanup;
pub const SourceSpan = source.SourceSpan;
pub const Diagnostic = errors.Diagnostic;
pub const ParseError = errors.ParseError;

/// Line slice view exposed to custom block extensions during Phase 1 parsing.
pub const BlockLine = struct {
    /// Raw current line bytes (without trailing line ending).
    raw: []const u8,
    /// Visual column offset after matching parent containers.
    column: usize,
    /// Byte offset inside `raw` where remaining content begins.
    offset: usize,
    /// Number of leading visual indentation columns before the first non-whitespace byte.
    indent: usize,
    /// Byte offset of the first non-whitespace byte (`>= offset`).
    first_nonspace: usize,
    /// True if the remainder of the line is blank.
    blank: bool,
    /// True if this block starts on a line inside an open paragraph (interrupting it).
    interrupts_paragraph: bool,
    /// 1-based line number in the source document.
    line_number: usize,
    /// 0-based byte offset of the start of the line in source.
    line_start_byte: usize,

    /// Remaining slice from `first_nonspace` to end of line.
    pub fn trimmedStart(self: BlockLine) []const u8 {
        if (self.first_nonspace >= self.raw.len) return "";
        return self.raw[self.first_nonspace..];
    }

    /// Remaining slice from current `offset` to end of line.
    pub fn remaining(self: BlockLine) []const u8 {
        if (self.offset >= self.raw.len) return "";
        return self.raw[self.offset..];
    }
};

/// Result returned by a custom block extension's `tryStart` hook.
pub const BlockStartResult = union(enum) {
    /// Syntax did not match; parser continues untouched.
    no_match,
    /// Matched a self-contained single-line leaf block.
    leaf: struct {
        node: *Node,
    },
    /// Matched a multi-line or container block that will stay open across subsequent lines.
    open: struct {
        node: *Node,
        /// If true, child lines inside this container are parsed as Markdown blocks.
        accepts_children: bool = false,
        /// If true, raw lines are accumulated until `continueBlock` closes the block.
        collects_raw_lines: bool = false,
        /// Optional opaque parser state (allocate from `ctx.tempAllocator()`).
        state: ?*anyopaque = null,
        /// Bytes/columns consumed on the opening line (for inline containers).
        content_offset: usize = 0,
    },
};

/// Continuation decision returned by a custom block extension's `continueBlock` hook.
pub const BlockContinueResult = enum {
    /// Line belongs to this custom block; consume and keep block open.
    @"continue",
    /// Line is a closing fence/delimiter that ends this custom block (line itself is consumed).
    close_inclusive,
    /// Line does NOT belong to this custom block; close block before processing this line.
    close_before_line,
};

/// Result returned by a custom inline extension's `tryParse` hook.
pub const InlineMatchResult = union(enum) {
    /// Syntax did not match at `pos`; parser continues without side effects.
    no_match,
    /// Syntax matched and consumed `consumed` bytes starting at `pos`.
    matched: struct {
        consumed: usize,
        node: *Node,
    },
};

/// Context passed to custom block parser hooks.
pub const BlockParseContext = struct {
    doc: *const Document,
    temp_allocator: std.mem.Allocator,
    backing_allocator: std.mem.Allocator,
    tracker: *limits.LimitTracker,
    diagnostics: *std.ArrayList(Diagnostic),
    cleanups: *std.ArrayList(ExtensionCleanup),
    extension_data: ?*anyopaque = null,
    extension_name: []const u8 = "",

    /// Allocator backed by the `Document` AST arena (auto-freed on `document.deinit`).
    pub fn docAllocator(self: *const BlockParseContext) std.mem.Allocator {
        return self.doc.nodeAllocator();
    }

    /// Scratch allocator freed automatically when `parse` completes.
    pub fn tempAllocator(self: *const BlockParseContext) std.mem.Allocator {
        return self.temp_allocator;
    }

    /// Caller's backing allocator. Allocations made here MUST register a cleanup callback
    /// via `registerCleanup` so `document.deinit(allocator)` releases them without leaks.
    pub fn backingAllocator(self: *const BlockParseContext) std.mem.Allocator {
        return self.backing_allocator;
    }

    /// Creates an AST node owned by the document, enforcing `max_ast_nodes`.
    pub fn createNode(self: *BlockParseContext, payload: NodePayload, span: SourceSpan) ParseError!*Node {
        try self.tracker.recordNode();
        return try self.doc.createNode(payload, span);
    }

    /// Convenience helper creating an `.extension` AST node owned by the document.
    pub fn createExtensionNode(
        self: *BlockParseContext,
        kind_name: []const u8,
        is_block: bool,
        raw: []const u8,
        span: SourceSpan,
    ) ParseError!*Node {
        const duped_raw = if (raw.len > 0) try self.doc.dupeString(raw) else "";
        return try self.createNode(.{
            .extension = .{
                .extension_name = try self.doc.dupeString(self.extension_name),
                .kind_name = try self.doc.dupeString(kind_name),
                .is_block = is_block,
                .raw = duped_raw,
            },
        }, span);
    }

    /// Registers a cleanup callback for custom state allocated using `backingAllocator()`.
    pub fn registerCleanup(self: *BlockParseContext, cleanup: ExtensionCleanup) ParseError!void {
        try self.cleanups.append(self.temp_allocator, cleanup);
    }

    /// Emits a non-fatal diagnostic associated with this extension.
    pub fn addDiagnostic(self: *BlockParseContext, severity: errors.DiagnosticSeverity, code: errors.DiagnosticCode, message: []const u8, span: ?SourceSpan) ParseError!void {
        const alloc = self.doc.nodeAllocator();
        try self.diagnostics.append(self.temp_allocator, .{
            .severity = severity,
            .code = code,
            .message = try alloc.dupe(u8, message),
            .span = span,
            .extension_name = try alloc.dupe(u8, self.extension_name),
        });
    }

    pub fn enterExtension(self: *BlockParseContext) ParseError!void {
        try self.tracker.enterExtension();
    }

    pub fn leaveExtension(self: *BlockParseContext) void {
        self.tracker.leaveExtension();
    }
};

/// Context passed to custom inline parser hooks.
pub const InlineParseContext = struct {
    doc: *const Document,
    temp_allocator: std.mem.Allocator,
    backing_allocator: std.mem.Allocator,
    tracker: *limits.LimitTracker,
    diagnostics: *std.ArrayList(Diagnostic),
    cleanups: *std.ArrayList(ExtensionCleanup),
    extension_data: ?*anyopaque = null,
    extension_name: []const u8 = "",

    pub fn docAllocator(self: *const InlineParseContext) std.mem.Allocator {
        return self.doc.nodeAllocator();
    }

    pub fn tempAllocator(self: *const InlineParseContext) std.mem.Allocator {
        return self.temp_allocator;
    }

    pub fn backingAllocator(self: *const InlineParseContext) std.mem.Allocator {
        return self.backing_allocator;
    }

    pub fn createNode(self: *InlineParseContext, payload: NodePayload, span: SourceSpan) ParseError!*Node {
        try self.tracker.recordNode();
        return try self.doc.createNode(payload, span);
    }

    pub fn createExtensionNode(
        self: *InlineParseContext,
        kind_name: []const u8,
        raw: []const u8,
        span: SourceSpan,
    ) ParseError!*Node {
        const duped_raw = if (raw.len > 0) try self.doc.dupeString(raw) else "";
        return try self.createNode(.{
            .extension = .{
                .extension_name = try self.doc.dupeString(self.extension_name),
                .kind_name = try self.doc.dupeString(kind_name),
                .is_block = false,
                .raw = duped_raw,
            },
        }, span);
    }

    pub fn registerCleanup(self: *InlineParseContext, cleanup: ExtensionCleanup) ParseError!void {
        try self.cleanups.append(self.temp_allocator, cleanup);
    }

    pub fn addDiagnostic(self: *InlineParseContext, severity: errors.DiagnosticSeverity, code: errors.DiagnosticCode, message: []const u8, span: ?SourceSpan) ParseError!void {
        const alloc = self.doc.nodeAllocator();
        try self.diagnostics.append(self.temp_allocator, .{
            .severity = severity,
            .code = code,
            .message = try alloc.dupe(u8, message),
            .span = span,
            .extension_name = try alloc.dupe(u8, self.extension_name),
        });
    }
};

/// Context passed to post-parse AST transformation hooks.
pub const PostProcessContext = struct {
    doc: *Document,
    temp_allocator: std.mem.Allocator,
    backing_allocator: std.mem.Allocator,
    tracker: *limits.LimitTracker,
    diagnostics: *std.ArrayList(Diagnostic),
    cleanups: *std.ArrayList(ExtensionCleanup),
    extension_data: ?*anyopaque = null,
    extension_name: []const u8 = "",

    pub fn docAllocator(self: *const PostProcessContext) std.mem.Allocator {
        return self.doc.nodeAllocator();
    }

    pub fn createNode(self: *PostProcessContext, payload: NodePayload, span: SourceSpan) ParseError!*Node {
        try self.tracker.recordNode();
        return try self.doc.createNode(payload, span);
    }
};

test "BlockLine trimmedStart and remaining return expected slices" {
    const line: BlockLine = .{
        .raw = "  :::note",
        .column = 0,
        .offset = 0,
        .indent = 2,
        .first_nonspace = 2,
        .blank = false,
        .interrupts_paragraph = false,
        .line_number = 1,
        .line_start_byte = 0,
    };
    try std.testing.expectEqualStrings(":::note", line.trimmedStart());
    try std.testing.expectEqualStrings("  :::note", line.remaining());
}
