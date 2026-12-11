//! Unified renderer interface and custom output format abstraction.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const document_mod = @import("../ast/document.zig");

pub const html = @import("html.zig");
pub const text = @import("text.zig");
pub const markdown_fmt = @import("markdown_fmt.zig");
pub const xml = @import("xml.zig");
pub const json = @import("json.zig");
pub const terminal = @import("terminal.zig");
pub const bbcode = @import("bbcode.zig");
pub const latex = @import("latex.zig");
pub const typst = @import("typst.zig");
pub const rst = @import("rst.zig");

pub const Document = document_mod.Document;
pub const RenderError = errors.RenderError;

/// Supported built-in output formats.
pub const OutputFormat = enum {
    html,
    xhtml,
    text,
    markdown,
    gfm,
    xml,
    commonmark_xml,
    json,
    terminal,
    bbcode,
    latex,
    typst,
    rst,
};

/// Public custom renderer interface enabling external Zig packages to implement
/// arbitrary AST-to-output serializers without modifying core library internals.
pub const CustomRenderer = struct {
    ptr: *anyopaque,
    render_fn: *const fn (
        ptr: *anyopaque,
        allocator: std.mem.Allocator,
        writer: *std.Io.Writer,
        doc: *const Document,
    ) RenderError!void,

    /// Streams `doc` using this custom renderer into `writer`.
    pub fn write(
        self: CustomRenderer,
        allocator: std.mem.Allocator,
        writer: *std.Io.Writer,
        doc: *const Document,
    ) RenderError!void {
        try self.render_fn(self.ptr, allocator, writer, doc);
    }

    /// Renders `doc` using this custom renderer into a newly allocated slice owned by caller.
    pub fn render(
        self: CustomRenderer,
        allocator: std.mem.Allocator,
        doc: *const Document,
    ) RenderError![]u8 {
        var out: std.Io.Writer.Allocating = .init(allocator);
        errdefer out.deinit();
        self.write(allocator, &out.writer, doc) catch |err| switch (err) {
            error.WriteFailed => return error.OutOfMemory,
            else => return err,
        };
        return out.toOwnedSlice() catch return error.OutOfMemory;
    }
};

/// Streams `doc` using an inline `CustomRenderer` descriptor into caller's `writer`.
pub fn writeCustom(
    allocator: std.mem.Allocator,
    writer: *std.Io.Writer,
    doc: *const Document,
    custom_renderer: CustomRenderer,
) RenderError!void {
    try custom_renderer.write(allocator, writer, doc);
}

/// Renders `doc` using an inline `CustomRenderer` descriptor into an allocated slice owned by caller.
pub fn renderCustom(
    allocator: std.mem.Allocator,
    doc: *const Document,
    custom_renderer: CustomRenderer,
) RenderError![]u8 {
    return try custom_renderer.render(allocator, doc);
}

const z = @import("zigantic");
const FormatOptionsSchema = z.objectOf(.{
    .format = z.withDefault(z.enumType(OutputFormat, .{}), .html),
}, .{});

/// Renders `doc` in any supported built-in output format selected via `.{ .format = ... }` (defaults to `.html`).
/// Caller owns the returned slice and must free it using `allocator`.
pub fn renderFormat(
    allocator: std.mem.Allocator,
    doc: *const Document,
    format_opts: FormatOptionsSchema.Value,
) RenderError![]u8 {
    return switch (format_opts.format) {
        .html => html.renderHtml(allocator, doc, .{}),
        .xhtml => html.renderXhtml(allocator, doc, .{}),
        .text => text.renderText(allocator, doc, .{}),
        .markdown => markdown_fmt.renderMarkdown(allocator, doc, .{}),
        .gfm => markdown_fmt.renderMarkdown(allocator, doc, .{ .dialect = .gfm }),
        .xml => xml.renderXml(allocator, doc, .{ .schema = .semantic }),
        .commonmark_xml => xml.renderXml(allocator, doc, .{ .schema = .commonmark }),
        .json => json.renderJson(allocator, doc, .{}),
        .terminal => terminal.renderTerminal(allocator, doc, .{}),
        .bbcode => bbcode.renderBbcode(allocator, doc, .{}),
        .latex => latex.renderLatex(allocator, doc, .{}),
        .typst => typst.renderTypst(allocator, doc, .{}),
        .rst => rst.renderRst(allocator, doc, .{}),
    };
}

test "CustomRenderer and renderFormat dispatch across formats" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Hello\n\nWorld", .{});
    defer doc.deinit(allocator);

    const formats = [_]OutputFormat{
        .html, .xhtml, .text, .markdown, .gfm, .xml, .commonmark_xml, .json, .terminal, .bbcode, .latex, .typst, .rst,
    };
    for (formats) |fmt| {
        const out = try renderFormat(allocator, &doc, .{ .format = fmt });
        defer allocator.free(out);
        try std.testing.expect(out.len > 0);
    }

    const Dummy = struct {
        prefix: []const u8,
        fn renderFn(raw: *anyopaque, alloc: std.mem.Allocator, w: *std.Io.Writer, d: *const Document) RenderError!void {
            _ = alloc;
            const self: *@This() = @ptrCast(@alignCast(raw));
            w.print("{s}:{d}", .{ self.prefix, d.root.children.len }) catch return error.WriteFailed;
        }
    };
    var d = Dummy{ .prefix = "blocks" };
    const custom_out = try renderCustom(allocator, &doc, .{ .ptr = &d, .render_fn = Dummy.renderFn });
    defer allocator.free(custom_out);
    try std.testing.expectEqualStrings("blocks:2", custom_out);
}
