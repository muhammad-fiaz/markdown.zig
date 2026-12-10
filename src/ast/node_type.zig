//! AST node kinds, enumerations, and attribute metadata types.

const std = @import("std");

/// Discriminant for all built-in and extension AST nodes.
pub const NodeKind = enum {
    // Document & leaf/container blocks
    document,
    paragraph,
    heading,
    thematic_break,
    block_quote,
    list,
    list_item,
    code_block,
    html_block,
    table,
    table_row,
    table_cell,
    footnote_definition,
    definition_list,
    definition_term,
    definition_description,
    admonition,
    custom_container,
    math_block,
    frontmatter,
    raw_block,
    toc,

    // Inlines
    text,
    soft_break,
    hard_break,
    code_inline,
    emphasis,
    strong,
    strikethrough,
    highlight,
    superscript,
    subscript,
    inserted,
    link,
    image,
    html_inline,
    math_inline,
    footnote_reference,
    citation,
    abbreviation,
    emoji,
    wiki_link,
    span,
    raw_inline,

    // Custom extension node
    extension,

    /// Returns true if this node kind represents a block-level or document node.
    pub fn isBlock(self: NodeKind) bool {
        return switch (self) {
            .document,
            .paragraph,
            .heading,
            .thematic_break,
            .block_quote,
            .list,
            .list_item,
            .code_block,
            .html_block,
            .table,
            .table_row,
            .table_cell,
            .footnote_definition,
            .definition_list,
            .definition_term,
            .definition_description,
            .admonition,
            .custom_container,
            .math_block,
            .frontmatter,
            .raw_block,
            .toc,
            => true,
            else => false,
        };
    }
};

/// Ordered vs unordered list kind.
pub const ListType = enum {
    bullet,
    ordered,
};

/// Delimiter character used to start a list item.
pub const ListDelimiter = enum {
    dash,
    plus,
    asterisk,
    period,
    paren,
};

/// Column alignment in GFM / MultiMarkdown / Pandoc tables.
pub const TableAlign = enum {
    none,
    left,
    center,
    right,
};

/// ATX vs Setext heading syntax origin.
pub const HeadingStyle = enum {
    atx,
    setext,
};

/// GitHub-style alert blockquote classification (`> [!NOTE]`, etc.).
pub const AlertKind = enum {
    note,
    tip,
    important,
    warning,
    caution,

    pub fn label(self: AlertKind) []const u8 {
        return switch (self) {
            .note => "Note",
            .tip => "Tip",
            .important => "Important",
            .warning => "Warning",
            .caution => "Caution",
        };
    }
};

/// Recognized embedded diagram fence languages.
pub const DiagramKind = enum {
    mermaid,
    graphviz,
    plantuml,
    vega,
    vega_lite,
};

/// Frontmatter serialization format.
pub const FrontmatterFormat = enum {
    yaml,
    toml,
    multimarkdown,
};

/// Math expression style.
pub const MathStyle = enum {
    dollar,
    double_dollar,
    paren_backslash,
    bracket_backslash,
    fenced,
};

/// Non-HTML raw content format.
pub const RawFormat = enum {
    tex,
    xml,
    other,
};

/// Key-value attribute attached to headings, code blocks, divs, spans, links, or images.
pub const Attribute = struct {
    key: []const u8,
    value: []const u8,
};

test "NodeKind.isBlock classifies block and inline kinds" {
    try std.testing.expect(NodeKind.paragraph.isBlock());
    try std.testing.expect(NodeKind.table.isBlock());
    try std.testing.expect(!NodeKind.text.isBlock());
    try std.testing.expect(!NodeKind.link.isBlock());
}
