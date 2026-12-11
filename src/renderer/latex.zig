//! LaTeX renderer over the Markdown AST with proper special-character escaping.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const escape = @import("escape.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const LatexOptions = options_mod.LatexOptions;
pub const RenderError = errors.RenderError;

pub fn renderLatex(allocator: std.mem.Allocator, doc: *const Document, options: LatexOptions) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeLatex(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

pub fn writeLatex(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: LatexOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.LatexOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var r = LatexRenderer{
        .bw = writer_mod.BoundedWriter.init(out_writer, options.limits),
        .doc = doc,
        .opts = options,
    };
    try r.renderBlocks(doc.root.children);
}

const LatexRenderer = struct {
    bw: writer_mod.BoundedWriter,
    doc: *const Document,
    opts: LatexOptions,
    depth: usize = 0,

    fn writeEscaped(self: *LatexRenderer, s: []const u8) RenderError!void {
        var buf: [256]u8 = undefined;
        var ad = self.bw.adapter(&buf);
        escape.writeLatexEscaped(&ad.writer, s) catch {
            return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
        };
        ad.writer.flush() catch return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
    }

    fn headingCmd(self: *const LatexRenderer, level: u8) []const u8 {
        const shift: u8 = switch (self.opts.top_heading_command) {
            .part => 0,
            .chapter => 1,
            .section => 2,
        };
        const eff = @min(@as(u8, 6), level + shift);
        return switch (eff) {
            1 => "\\part",
            2 => "\\chapter",
            3 => "\\section",
            4 => "\\subsection",
            5 => "\\subsubsection",
            else => "\\paragraph",
        };
    }

    fn renderBlocks(self: *LatexRenderer, nodes: []*Node) RenderError!void {
        if (self.depth >= self.opts.limits.max_depth) return error.InvalidRenderState;
        self.depth += 1;
        defer self.depth -= 1;

        for (nodes) |node| {
            switch (node.payload) {
                .frontmatter, .footnote_definition, .html_block => {},
                .raw_block => |r| {
                    if (r.format == .tex) {
                        try self.bw.writeAll(r.literal);
                        try self.bw.writeAll("\n\n");
                    }
                },
                .paragraph => {
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("\n\n");
                },
                .heading => |h| {
                    try self.bw.print("{s}{{", .{self.headingCmd(h.level)});
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("}\n\n");
                },
                .thematic_break => try self.bw.writeAll("\\begin{center}\\rule{0.5\\linewidth}{0.5pt}\\end{center}\n\n"),
                .block_quote => {
                    try self.bw.writeAll("\\begin{quote}\n");
                    try self.renderBlocks(node.children);
                    try self.bw.writeAll("\\end{quote}\n\n");
                },
                .list => |lst| {
                    const env = if (lst.list_type == .ordered) "enumerate" else "itemize";
                    try self.bw.print("\\begin{{{s}}}\n", .{env});
                    for (node.children) |item| {
                        try self.bw.writeAll("\\item ");
                        try self.renderBlocks(item.children);
                    }
                    try self.bw.print("\\end{{{s}}}\n\n", .{env});
                },
                .code_block => |cb| {
                    if (cb.diagram_kind != null) {
                        if (self.opts.diagnostics) |d| {
                            d.append(.{
                                .severity = .info,
                                .code = .lossy_conversion,
                                .message = "diagram source preserved verbatim in LaTeX output",
                                .span = node.span,
                            }) catch return error.OutOfMemory;
                        }
                    }
                    if (self.opts.use_listings) {
                        try self.bw.writeAll("\\begin{lstlisting}\n");
                        try self.bw.writeAll(cb.literal);
                        try self.bw.writeAll("\\end{lstlisting}\n\n");
                    } else {
                        try self.bw.writeAll("\\begin{verbatim}\n");
                        try self.bw.writeAll(cb.literal);
                        try self.bw.writeAll("\\end{verbatim}\n\n");
                    }
                },
                .math_block => |m| {
                    try self.bw.print("\\[\n{s}\n\\]\n\n", .{m.literal});
                },
                .admonition => |adm| {
                    try self.bw.writeAll("\\begin{quote}\n\\textbf{");
                    try self.writeEscaped(adm.title orelse adm.kind_name);
                    try self.bw.writeAll("}\n\n");
                    try self.renderBlocks(node.children);
                    try self.bw.writeAll("\\end{quote}\n\n");
                },
                .definition_list => {
                    try self.bw.writeAll("\\begin{description}\n");
                    try self.renderBlocks(node.children);
                    try self.bw.writeAll("\\end{description}\n\n");
                },
                .definition_term => {
                    try self.bw.writeAll("\\item[");
                    try self.renderInlines(node.children);
                    try self.bw.writeAll("] ");
                },
                .definition_description => {
                    try self.renderBlocks(node.children);
                },
                .table => |tbl| {
                    if (tbl.caption != null) {
                        try self.bw.writeAll("\\begin{table}[h]\n\\centering\n");
                    }
                    try self.bw.writeAll("\\begin{tabular}{");
                    for (tbl.alignments) |al| {
                        try self.bw.writeByte(switch (al) {
                            .left, .none => 'l',
                            .center => 'c',
                            .right => 'r',
                        });
                    }
                    try self.bw.writeAll("}\n");
                    if (self.opts.use_booktabs) try self.bw.writeAll("\\toprule\n");
                    for (node.children, 0..) |row, r_idx| {
                        for (row.children, 0..) |cell, c_idx| {
                            if (c_idx > 0) try self.bw.writeAll(" & ");
                            try self.renderInlines(cell.children);
                        }
                        try self.bw.writeAll(" \\\\\n");
                        if (r_idx == 0 and self.opts.use_booktabs) try self.bw.writeAll("\\midrule\n");
                    }
                    if (self.opts.use_booktabs) try self.bw.writeAll("\\bottomrule\n");
                    try self.bw.writeAll("\\end{tabular}\n");
                    if (tbl.caption) |cap| {
                        try self.bw.writeAll("\\caption{");
                        try self.writeEscaped(cap);
                        try self.bw.writeAll("}\n\\end{table}\n");
                    }
                    try self.bw.writeByte('\n');
                },
                .extension => |ext| {
                    if (self.opts.unknown_extension_policy == .error_on_unknown) return error.UnsupportedNode;
                    if (self.opts.unknown_extension_policy == .omit) continue;
                    if (node.children.len > 0) try self.renderBlocks(node.children) else if (ext.raw.len > 0) {
                        try self.writeEscaped(ext.raw);
                        try self.bw.writeAll("\n\n");
                    }
                },
                else => try self.renderBlocks(node.children),
            }
        }
    }

    fn renderInlines(self: *LatexRenderer, nodes: []*Node) RenderError!void {
        for (nodes) |node| {
            switch (node.payload) {
                .text => |t| try self.writeEscaped(t),
                .soft_break => try self.bw.writeByte('\n'),
                .hard_break => try self.bw.writeAll("\\\\\n"),
                .code_inline => |c| {
                    try self.bw.writeAll("\\texttt{");
                    try self.writeEscaped(c.literal);
                    try self.bw.writeByte('}');
                },
                .emphasis => {
                    try self.bw.writeAll("\\emph{");
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('}');
                },
                .strong => {
                    try self.bw.writeAll("\\textbf{");
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('}');
                },
                .superscript => {
                    try self.bw.writeAll("\\textsuperscript{");
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('}');
                },
                .subscript => {
                    try self.bw.writeAll("\\textsubscript{");
                    try self.renderInlines(node.children);
                    try self.bw.writeByte('}');
                },
                .math_inline => |m| try self.bw.print("${s}$", .{m.literal}),
                .raw_inline => |r| {
                    if (r.format == .tex) try self.bw.writeAll(r.literal);
                },
                .footnote_reference => |fref| {
                    var found: ?*const Node = null;
                    for (self.doc.footnotes) |fn_entry| {
                        if (std.mem.eql(u8, fn_entry.label, fref.label)) {
                            found = fn_entry.node;
                            break;
                        }
                    }
                    try self.bw.writeAll("\\footnote{");
                    if (found) |fn_node| {
                        for (fn_node.children, 0..) |ch, idx| {
                            if (idx > 0) try self.bw.writeByte(' ');
                            if (ch.kind() == .paragraph) {
                                try self.renderInlines(ch.children);
                            } else {
                                try self.writeEscaped(ch.literalText() orelse "");
                            }
                        }
                    } else {
                        try self.writeEscaped(fref.label);
                    }
                    try self.bw.writeByte('}');
                },
                .emoji => |e| try self.bw.writeAll(e.unicode),
                .abbreviation => |a| try self.writeEscaped(a.abbr),
                .citation => |c| try self.bw.print("\\cite{{{s}}}", .{if (c.keys.len > 0) c.keys[0] else c.raw}),
                .link => |lnk| {
                    if (self.opts.use_hyperref) {
                        try self.bw.writeAll("\\href{");
                        try self.writeEscaped(lnk.url);
                        try self.bw.writeAll("}{");
                        try self.renderInlines(node.children);
                        try self.bw.writeByte('}');
                    } else {
                        try self.renderInlines(node.children);
                    }
                },
                .image => |img| {
                    try self.bw.writeAll("\\includegraphics{");
                    try self.writeEscaped(img.url);
                    try self.bw.writeByte('}');
                },
                else => try self.renderInlines(node.children),
            }
        }
    }
};

test "renderLatex emits headings, escaped text, and math" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# Section\n\n50% *em* and $x^2$", .{ .profile = .pandoc });
    defer doc.deinit(allocator);

    const tex = try renderLatex(allocator, &doc, .{});
    defer allocator.free(tex);
    try std.testing.expect(std.mem.indexOf(u8, tex, "\\section{Section}") != null);
    try std.testing.expect(std.mem.indexOf(u8, tex, "50\\% \\emph{em} and $x^2$") != null);
}
