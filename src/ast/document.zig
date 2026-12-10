//! Owned Markdown AST Document container and explicit destruction contract.

const std = @import("std");
const errors = @import("../errors.zig");
const source = @import("../source.zig");
const node_mod = @import("node.zig");
const node_type = @import("node_type.zig");
const profile_mod = @import("../profile.zig");

pub const Node = node_mod.Node;
pub const NodePayload = node_mod.NodePayload;
pub const NodeKind = node_type.NodeKind;
pub const Diagnostic = errors.Diagnostic;
pub const SourceSpan = source.SourceSpan;

/// Link reference definition recorded during parsing (`[label]: url "title"`).
pub const LinkReference = struct {
    normalized_label: []const u8,
    raw_label: []const u8,
    url: []const u8,
    title: ?[]const u8 = null,
    span: SourceSpan = .{},
};

/// Footnote definition entry (`[^label]: ...`).
pub const FootnoteEntry = struct {
    label: []const u8,
    index: usize,
    node: *Node,
};

/// Abbreviation definition entry (`*[ABBR]: expansion`).
pub const AbbreviationEntry = struct {
    abbr: []const u8,
    expansion: []const u8,
    span: SourceSpan = .{},
};

/// Document frontmatter or MultiMarkdown metadata key-value pair.
pub const MetadataEntry = struct {
    key: []const u8,
    value: []const u8,
};

/// Heading summary entry extracted from the AST.
pub const TocEntry = struct {
    level: u8,
    text: []const u8,
    id: ?[]const u8,
    node: *const Node,
};

/// Cleanup callback registered when an extension allocates custom state outside the document arena.
pub const ExtensionCleanup = struct {
    user_data: ?*anyopaque,
    deinit_fn: *const fn (user_data: ?*anyopaque, allocator: std.mem.Allocator) void,
};

/// Owned Markdown AST document.
///
/// Ownership contract:
/// - All AST nodes, child slices, strings, reference definitions, metadata, and
///   diagnostics live inside `arena` (backed by the caller-provided allocator).
/// - Any custom extension payloads allocated outside the arena register an
///   `ExtensionCleanup` callback.
/// - The caller must invoke `document.deinit(allocator)` using the exact same
///   backing allocator passed to `parse` or `Document.init`.
pub const Document = struct {
    root: *Node,
    arena: *std.heap.ArenaAllocator,
    profile: profile_mod.CompatibilityProfile = .commonmark,
    link_references: []const LinkReference = &.{},
    footnotes: []const FootnoteEntry = &.{},
    abbreviations: []const AbbreviationEntry = &.{},
    metadata: []const MetadataEntry = &.{},
    toc: []const TocEntry = &.{},
    diagnostics: []const Diagnostic = &.{},
    source: ?[]const u8 = null,
    extension_cleanups: []const ExtensionCleanup = &.{},

    /// Creates an empty owned `Document` backed by `allocator`.
    /// Caller owns the returned document and must call `deinit(allocator)`.
    pub fn init(allocator: std.mem.Allocator) std.mem.Allocator.Error!Document {
        const arena = try allocator.create(std.heap.ArenaAllocator);
        errdefer allocator.destroy(arena);
        arena.* = std.heap.ArenaAllocator.init(allocator);
        errdefer arena.deinit();

        const root = try arena.allocator().create(Node);
        root.* = .{
            .payload = .{ .document = {} },
            .children = &.{},
            .span = .{},
        };

        return .{
            .root = root,
            .arena = arena,
        };
    }

    /// Releases every AST node, string, metadata slice, diagnostic, and extension
    /// cleanup callback owned by this document, using `allocator`.
    pub fn deinit(self: Document, allocator: std.mem.Allocator) void {
        for (self.extension_cleanups) |cleanup| {
            cleanup.deinit_fn(cleanup.user_data, allocator);
        }
        self.arena.deinit();
        allocator.destroy(self.arena);
    }

    /// Returns an allocator backed by this document's AST arena for constructing
    /// or transforming nodes belonging to this document.
    pub fn nodeAllocator(self: *const Document) std.mem.Allocator {
        return self.arena.allocator();
    }

    /// Allocates a new AST node inside this document's arena.
    pub fn createNode(self: *const Document, payload: NodePayload, span: SourceSpan) std.mem.Allocator.Error!*Node {
        const n = try self.arena.allocator().create(Node);
        n.* = .{
            .payload = payload,
            .children = &.{},
            .span = span,
        };
        return n;
    }

    /// Duplicates `bytes` into this document's arena.
    pub fn dupeString(self: *const Document, bytes: []const u8) std.mem.Allocator.Error![]const u8 {
        return try self.arena.allocator().dupe(u8, bytes);
    }

    /// Replaces `parent.children` with an arena-owned copy of `children`.
    pub fn setChildren(self: *const Document, parent: *Node, children: []const *Node) std.mem.Allocator.Error!void {
        parent.children = try self.arena.allocator().dupe(*Node, children);
    }

    /// Appends `child` to `parent.children`, allocating the new slice in the document arena.
    pub fn appendChild(self: *const Document, parent: *Node, child: *Node) std.mem.Allocator.Error!void {
        const alloc = self.arena.allocator();
        const new_slice = try alloc.alloc(*Node, parent.children.len + 1);
        @memcpy(new_slice[0..parent.children.len], parent.children);
        new_slice[parent.children.len] = child;
        parent.children = new_slice;
    }

    /// Looks up a normalized link reference label.
    pub fn findLinkReference(self: *const Document, normalized_label: []const u8) ?LinkReference {
        for (self.link_references) |ref| {
            if (std.mem.eql(u8, ref.normalized_label, normalized_label)) return ref;
        }
        return null;
    }

    /// Looks up a metadata entry by key (case-sensitive, or fallback case-insensitive).
    pub fn findMetadata(self: *const Document, key: []const u8) ?[]const u8 {
        for (self.metadata) |entry| {
            if (std.mem.eql(u8, entry.key, key)) return entry.value;
        }
        for (self.metadata) |entry| {
            if (std.ascii.eqlIgnoreCase(entry.key, key)) return entry.value;
        }
        return null;
    }
};

test "Document owns arena nodes and cleans up cleanly" {
    const allocator = std.testing.allocator;
    const doc = try Document.init(allocator);
    defer doc.deinit(allocator);

    const p = try doc.createNode(.{ .paragraph = {} }, .{});
    const t = try doc.createNode(.{ .text = try doc.dupeString("hello AST") }, .{});
    try doc.appendChild(p, t);
    try doc.appendChild(doc.root, p);

    try std.testing.expectEqual(@as(usize, 1), doc.root.children.len);
    try std.testing.expectEqualStrings("hello AST", doc.root.children[0].children[0].literalText().?);
}
