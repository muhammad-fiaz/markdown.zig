//! `markdown.zig` — Public entry point for the modular, allocator-explicit
//! native Zig Markdown parsing, AST, extension, and multi-format rendering library.
//!
//! Configuration schemas, defaults, and structured validation are powered
//! internally; client callers configure every API inline with `.{ ... }`
//! (or pass `.{}` for full defaults).

const std = @import("std");

// Internal subsystems (kept private from client callers)
const errors_mod = @import("errors.zig");
const source_mod = @import("source.zig");
const limits_mod = @import("limits.zig");
const profile_mod = @import("profile.zig");
const options_mod = @import("options.zig");
const config_mod = @import("config.zig");
const validation_mod = @import("validation.zig");

const ast_node_type = @import("ast/node_type.zig");
const ast_source_position = @import("ast/source_position.zig");
const ast_node = @import("ast/node.zig");
const ast_document = @import("ast/document.zig");
const ast_traversal = @import("ast/traversal.zig");
const ast_visitor = @import("ast/visitor.zig");

const parser_mod = @import("parser/parser.zig");
const parser_block = @import("parser/block.zig");
const parser_inline = @import("parser/inline.zig");
const parser_delimiter = @import("parser/delimiter.zig");
const parser_reference = @import("parser/reference.zig");
const parser_entities = @import("parser/entities.zig");
const parser_escapes = @import("parser/escapes.zig");
const parser_whitespace = @import("parser/whitespace.zig");

const ext_context = @import("extensions/context.zig");
const ext_extension = @import("extensions/extension.zig");
const ext_registry = @import("extensions/registry.zig");
const ext_tables = @import("extensions/tables.zig");
const ext_task_list = @import("extensions/task_list.zig");
const ext_autolink = @import("extensions/autolink.zig");
const ext_footnotes = @import("extensions/footnotes.zig");
const ext_builtin = @import("extensions/builtin.zig");
const ext_custom = @import("extensions/custom.zig");

const renderer_mod = @import("renderer/renderer.zig");
const renderer_html = @import("renderer/html.zig");
const renderer_text = @import("renderer/text.zig");
const renderer_md = @import("renderer/markdown_fmt.zig");
const renderer_xml = @import("renderer/xml.zig");
const renderer_json = @import("renderer/json.zig");
const renderer_term = @import("renderer/terminal.zig");
const renderer_bbcode = @import("renderer/bbcode.zig");
const renderer_latex = @import("renderer/latex.zig");
const renderer_typst = @import("renderer/typst.zig");
const renderer_rst = @import("renderer/rst.zig");
const renderer_escape = @import("renderer/escape.zig");
const renderer_writer = @import("renderer/writer.zig");

const util_unicode = @import("utilities/unicode.zig");
const util_text = @import("utilities/text.zig");
const util_url = @import("utilities/url.zig");

// --- Public Client API ---

// Errors & Diagnostics
pub const ParseError = errors_mod.ParseError;
pub const RenderError = errors_mod.RenderError;
pub const ExtensionError = errors_mod.ExtensionError;
pub const ValidationError = errors_mod.ValidationError;
pub const Diagnostic = errors_mod.Diagnostic;
pub const DiagnosticCode = errors_mod.DiagnosticCode;
pub const DiagnosticSeverity = errors_mod.DiagnosticSeverity;
pub const DiagnosticList = errors_mod.DiagnosticList;

// Source Positions
pub const SourcePosition = source_mod.SourcePosition;
pub const SourceSpan = source_mod.SourceSpan;

// Validation APIs (accept inline `.{ ... }` directly)
pub const ValidationReport = validation_mod.ValidationReport;
pub const ConfigValidatorFn = validation_mod.ConfigValidatorFn;
pub const validateParse = validation_mod.validateParse;
pub const validateHtml = validation_mod.validateHtml;
pub const validateSecurity = validation_mod.validateSecurity;
pub const validateLimits = validation_mod.validateLimits;
pub const validateJson = validation_mod.validateJson;
pub const validateTerminal = validation_mod.validateTerminal;
pub const validateXml = validation_mod.validateXml;
pub const validateRst = validation_mod.validateRst;
pub const validateXhtml = validation_mod.validateXhtml;
pub const validateText = validation_mod.validateText;
pub const validateMarkdown = validation_mod.validateMarkdown;
pub const validateBbcode = validation_mod.validateBbcode;
pub const validateLatex = validation_mod.validateLatex;
pub const validateTypst = validation_mod.validateTypst;
pub const validateRegistry = validation_mod.validateRegistry;
pub const validateCustomConfig = validation_mod.validateCustomConfig;

// AST Types & Traversal
pub const Document = ast_document.Document;
pub const LinkReference = ast_document.LinkReference;
pub const FootnoteEntry = ast_document.FootnoteEntry;
pub const AbbreviationEntry = ast_document.AbbreviationEntry;
pub const MetadataEntry = ast_document.MetadataEntry;
pub const TocEntry = ast_document.TocEntry;
pub const ExtensionCleanup = ast_document.ExtensionCleanup;

pub const Node = ast_node.Node;
pub const NodePayload = ast_node.NodePayload;
pub const NodeKind = ast_node_type.NodeKind;
pub const ListType = ast_node_type.ListType;
pub const ListDelimiter = ast_node_type.ListDelimiter;
pub const TableAlign = ast_node_type.TableAlign;
pub const HeadingStyle = ast_node_type.HeadingStyle;
pub const AlertKind = ast_node_type.AlertKind;
pub const DiagramKind = ast_node_type.DiagramKind;
pub const FrontmatterFormat = ast_node_type.FrontmatterFormat;
pub const MathStyle = ast_node_type.MathStyle;
pub const RawFormat = ast_node_type.RawFormat;
pub const Attribute = ast_node_type.Attribute;
pub const ExtensionNodeData = ast_node.ExtensionNodeData;

pub const WalkEvent = ast_traversal.WalkEvent;
pub const WalkAction = ast_traversal.WalkAction;
pub const walk = ast_traversal.walk;
pub const walkMut = ast_traversal.walkMut;
pub const collectPlainText = ast_traversal.collectPlainText;
pub const extractHeadings = ast_traversal.extractHeadings;
pub const freeExtractedHeadings = ast_traversal.freeExtractedHeadings;
pub const extractLinks = ast_traversal.extractLinks;
pub const freeExtractedLinks = ast_traversal.freeExtractedLinks;
pub const extractImages = ast_traversal.extractImages;
pub const freeExtractedImages = ast_traversal.freeExtractedImages;
pub const ExtractedDiagram = ast_traversal.ExtractedDiagram;
pub const extractDiagrams = ast_traversal.extractDiagrams;
pub const freeExtractedDiagrams = ast_traversal.freeExtractedDiagrams;
pub const countNodes = ast_traversal.countNodes;
pub const Visitor = ast_visitor.Visitor;
pub const MutVisitor = ast_visitor.MutVisitor;

// Extension Framework
pub const Extension = ext_extension.Extension;
pub const BlockParser = ext_extension.BlockParser;
pub const InlineParser = ext_extension.InlineParser;
pub const CustomDelimiterRule = ext_extension.CustomDelimiterRule;
pub const BlockHookPhase = ext_extension.BlockHookPhase;
pub const BlockLine = ext_context.BlockLine;
pub const BlockStartResult = ext_context.BlockStartResult;
pub const BlockContinueResult = ext_context.BlockContinueResult;
pub const InlineMatchResult = ext_context.InlineMatchResult;
pub const BlockParseContext = ext_context.BlockParseContext;
pub const InlineParseContext = ext_context.InlineParseContext;
pub const PostProcessContext = ext_context.PostProcessContext;
pub const ExtensionRegistry = ext_registry.ExtensionRegistry;
pub const ConflictPolicy = ext_registry.ConflictPolicy;
pub const configuredExtension = ext_custom.configuredExtension;
pub const delimiterExtension = ext_custom.delimiterExtension;

// Parsing APIs
pub const Parser = parser_mod.Parser;
pub const parse = parser_mod.parse;

// Rendering APIs (every renderer accepts `.{}` for defaults or `.{ ... }` overrides)
pub const OutputFormat = renderer_mod.OutputFormat;
pub const CustomRenderer = renderer_mod.CustomRenderer;
pub const renderFormat = renderer_mod.renderFormat;
pub const renderCustom = renderer_mod.renderCustom;
pub const writeCustom = renderer_mod.writeCustom;

pub const renderHtml = renderer_html.renderHtml;
pub const writeHtml = renderer_html.writeHtml;
pub const renderXhtml = renderer_html.renderXhtml;
pub const writeXhtml = renderer_html.writeXhtml;

pub const renderText = renderer_text.renderText;
pub const writeText = renderer_text.writeText;

pub const renderMarkdown = renderer_md.renderMarkdown;
pub const writeMarkdown = renderer_md.writeMarkdown;

pub const renderXml = renderer_xml.renderXml;
pub const writeXml = renderer_xml.writeXml;

pub const renderJson = renderer_json.renderJson;
pub const writeJson = renderer_json.writeJson;

pub const renderTerminal = renderer_term.renderTerminal;
pub const writeTerminal = renderer_term.writeTerminal;

pub const renderBbcode = renderer_bbcode.renderBbcode;
pub const writeBbcode = renderer_bbcode.writeBbcode;

pub const renderLatex = renderer_latex.renderLatex;
pub const writeLatex = renderer_latex.writeLatex;

pub const renderTypst = renderer_typst.renderTypst;
pub const writeTypst = renderer_typst.writeTypst;

pub const renderRst = renderer_rst.renderRst;
pub const writeRst = renderer_rst.writeRst;

/// Parses `source_text` and renders directly to an allocated HTML slice using inline `.{}` configs.
/// Caller owns the returned slice and must free it with `allocator`.
pub fn markdownToHtml(
    allocator: std.mem.Allocator,
    source_text: []const u8,
    parse_opts: options_mod.ParseOptions,
    html_opts: options_mod.HtmlOptions,
) (ParseError || RenderError)![]u8 {
    const doc = try parse(allocator, source_text, parse_opts);
    defer doc.deinit(allocator);
    return try renderHtml(allocator, &doc, html_opts);
}

/// Parses `source_text` and streams HTML directly into caller-provided `out_writer`.
pub fn writeMarkdownToHtml(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    source_text: []const u8,
    parse_opts: options_mod.ParseOptions,
    html_opts: options_mod.HtmlOptions,
) (ParseError || RenderError)!void {
    const doc = try parse(allocator, source_text, parse_opts);
    defer doc.deinit(allocator);
    try writeHtml(allocator, out_writer, &doc, html_opts);
}

test {
    _ = errors_mod;
    _ = source_mod;
    _ = limits_mod;
    _ = profile_mod;
    _ = options_mod;
    _ = config_mod;
    _ = validation_mod;
    _ = ast_node_type;
    _ = ast_source_position;
    _ = ast_node;
    _ = ast_document;
    _ = ast_traversal;
    _ = ast_visitor;
    _ = ext_context;
    _ = ext_extension;
    _ = ext_registry;
    _ = ext_tables;
    _ = ext_task_list;
    _ = ext_autolink;
    _ = ext_footnotes;
    _ = ext_builtin;
    _ = ext_custom;
    _ = util_unicode;
    _ = util_text;
    _ = util_url;
    _ = parser_entities;
    _ = parser_escapes;
    _ = parser_whitespace;
    _ = parser_reference;
    _ = parser_delimiter;
    _ = parser_inline;
    _ = parser_block;
    _ = parser_mod;
    _ = renderer_escape;
    _ = renderer_writer;
    _ = renderer_html;
    _ = renderer_text;
    _ = renderer_md;
    _ = renderer_xml;
    _ = renderer_json;
    _ = renderer_term;
    _ = renderer_bbcode;
    _ = renderer_latex;
    _ = renderer_typst;
    _ = renderer_rst;
    _ = renderer_mod;
    _ = @import("spec_tests.zig");
}

test "markdownToHtml end-to-end smoke test" {
    const allocator = std.testing.allocator;
    const html_out = try markdownToHtml(allocator, "# Hello\n\n**Markdown** in Zig.", .{}, .{});
    defer allocator.free(html_out);
    try std.testing.expectEqualStrings("<h1>Hello</h1>\n<p><strong>Markdown</strong> in Zig.</p>\n", html_out);
}
