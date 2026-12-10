//! Owned AST Node representation and typed payloads.

const std = @import("std");
const node_type = @import("node_type.zig");
const source_position = @import("source_position.zig");

pub const NodeKind = node_type.NodeKind;
pub const ListType = node_type.ListType;
pub const ListDelimiter = node_type.ListDelimiter;
pub const TableAlign = node_type.TableAlign;
pub const HeadingStyle = node_type.HeadingStyle;
pub const AlertKind = node_type.AlertKind;
pub const DiagramKind = node_type.DiagramKind;
pub const FrontmatterFormat = node_type.FrontmatterFormat;
pub const MathStyle = node_type.MathStyle;
pub const RawFormat = node_type.RawFormat;
pub const Attribute = node_type.Attribute;
pub const SourceSpan = source_position.SourceSpan;

pub const HeadingData = struct {
    level: u8 = 1,
    style: HeadingStyle = .atx,
    id: ?[]const u8 = null,
    attributes: []const Attribute = &.{},
};

pub const BlockQuoteData = struct {
    alert_kind: ?AlertKind = null,
};

pub const ListData = struct {
    list_type: ListType = .bullet,
    delimiter: ListDelimiter = .dash,
    start: u32 = 1,
    tight: bool = true,
};

pub const ListItemData = struct {
    /// `null` for normal list items; `false` for `[ ]`; `true` for `[x]`/`[X]`.
    checked: ?bool = null,
};

pub const CodeBlockData = struct {
    fenced: bool = false,
    fence_char: u8 = '`',
    fence_len: u8 = 3,
    info: []const u8 = "",
    language: []const u8 = "",
    literal: []const u8 = "",
    attributes: []const Attribute = &.{},
    diagram_kind: ?DiagramKind = null,

    /// Looks up a parsed fence attribute by key (e.g. `"id"`, `"class"`, `"title"`, `"theme"`).
    pub fn findAttribute(self: CodeBlockData, key: []const u8) ?[]const u8 {
        for (self.attributes) |attr| {
            if (std.mem.eql(u8, attr.key, key)) return attr.value;
        }
        return null;
    }
};

pub const HtmlBlockData = struct {
    literal: []const u8 = "",
    block_type: u8 = 6,
};

pub const TableData = struct {
    alignments: []const TableAlign = &.{},
    caption: ?[]const u8 = null,
};

pub const TableRowData = struct {
    is_header: bool = false,
};

pub const TableCellData = struct {
    alignment: TableAlign = .none,
    is_header: bool = false,
};

pub const FootnoteDefinitionData = struct {
    label: []const u8 = "",
    index: usize = 0,
};

pub const AdmonitionData = struct {
    kind_name: []const u8 = "note",
    title: ?[]const u8 = null,
    collapsible: bool = false,
};

pub const CustomContainerData = struct {
    name: []const u8 = "",
    info: []const u8 = "",
    attributes: []const Attribute = &.{},
};

pub const MathData = struct {
    literal: []const u8 = "",
    style: MathStyle = .dollar,
};

pub const FrontmatterData = struct {
    format: FrontmatterFormat = .yaml,
    raw: []const u8 = "",
};

pub const RawData = struct {
    format: RawFormat = .other,
    literal: []const u8 = "",
};

pub const TocData = struct {
    min_level: u8 = 1,
    max_level: u8 = 6,
};

pub const CodeInlineData = struct {
    literal: []const u8 = "",
    attributes: []const Attribute = &.{},
};

pub const LinkData = struct {
    url: []const u8 = "",
    title: ?[]const u8 = null,
    is_autolink: bool = false,
    ref_label: ?[]const u8 = null,
    attributes: []const Attribute = &.{},
};

pub const ImageData = struct {
    url: []const u8 = "",
    title: ?[]const u8 = null,
    ref_label: ?[]const u8 = null,
    attributes: []const Attribute = &.{},
};

pub const FootnoteRefData = struct {
    label: []const u8 = "",
    index: usize = 0,
};

pub const CitationData = struct {
    keys: []const []const u8 = &.{},
    raw: []const u8 = "",
};

pub const AbbreviationData = struct {
    abbr: []const u8 = "",
    expansion: []const u8 = "",
};

pub const EmojiData = struct {
    shortcode: []const u8 = "",
    unicode: []const u8 = "",
};

pub const WikiLinkData = struct {
    target: []const u8 = "",
    alias: ?[]const u8 = null,
    is_embed: bool = false,
};

pub const SpanData = struct {
    attributes: []const Attribute = &.{},
};

/// Payload stored on `.extension` AST nodes created by built-in or external extensions.
pub const ExtensionNodeData = struct {
    extension_name: []const u8,
    kind_name: []const u8,
    is_block: bool = false,
    raw: []const u8 = "",
    attributes: []const Attribute = &.{},
    fallback_text: []const u8 = "",
    user_data: ?*anyopaque = null,
    to_json_fn: ?*const fn (user_data: ?*const anyopaque, writer: *std.Io.Writer) std.Io.Writer.Error!void = null,
};

/// Discriminated union carrying node-kind-specific payload data.
pub const NodePayload = union(NodeKind) {
    document: void,
    paragraph: void,
    heading: HeadingData,
    thematic_break: void,
    block_quote: BlockQuoteData,
    list: ListData,
    list_item: ListItemData,
    code_block: CodeBlockData,
    html_block: HtmlBlockData,
    table: TableData,
    table_row: TableRowData,
    table_cell: TableCellData,
    footnote_definition: FootnoteDefinitionData,
    definition_list: void,
    definition_term: void,
    definition_description: void,
    admonition: AdmonitionData,
    custom_container: CustomContainerData,
    math_block: MathData,
    frontmatter: FrontmatterData,
    raw_block: RawData,
    toc: TocData,

    text: []const u8,
    soft_break: void,
    hard_break: void,
    code_inline: CodeInlineData,
    emphasis: void,
    strong: void,
    strikethrough: void,
    highlight: void,
    superscript: void,
    subscript: void,
    inserted: void,
    link: LinkData,
    image: ImageData,
    html_inline: []const u8,
    math_inline: MathData,
    footnote_reference: FootnoteRefData,
    citation: CitationData,
    abbreviation: AbbreviationData,
    emoji: EmojiData,
    wiki_link: WikiLinkData,
    span: SpanData,
    raw_inline: RawData,

    extension: ExtensionNodeData,
};

/// An AST node owned by a `Document` arena.
pub const Node = struct {
    payload: NodePayload,
    children: []*Node = &.{},
    span: SourceSpan = .{},

    /// Returns the `NodeKind` tag of this node.
    pub fn kind(self: *const Node) NodeKind {
        return std.meta.activeTag(self.payload);
    }

    /// Returns true if this node is a block-level node.
    pub fn isBlock(self: *const Node) bool {
        return switch (self.payload) {
            .extension => |ext| ext.is_block,
            else => self.kind().isBlock(),
        };
    }

    /// Returns the literal text if this node is `.text`, `.code_inline`, `.code_block`, etc., or null.
    pub fn literalText(self: *const Node) ?[]const u8 {
        return switch (self.payload) {
            .text => |s| s,
            .code_inline => |c| c.literal,
            .code_block => |c| c.literal,
            .html_block => |h| h.literal,
            .html_inline => |s| s,
            .math_block => |m| m.literal,
            .math_inline => |m| m.literal,
            .raw_block => |r| r.literal,
            .raw_inline => |r| r.literal,
            .frontmatter => |f| f.raw,
            .emoji => |e| e.unicode,
            .extension => |ext| ext.raw,
            else => null,
        };
    }
};

test "Node kind and literalText helpers" {
    var node: Node = .{
        .payload = .{ .text = "hello" },
    };
    try std.testing.expectEqual(NodeKind.text, node.kind());
    try std.testing.expect(!node.isBlock());
    try std.testing.expectEqualStrings("hello", node.literalText().?);
}
