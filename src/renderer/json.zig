//! AST JSON serializer using `std.json.Stringify`.

const std = @import("std");
const errors = @import("../errors.zig");
const options_mod = @import("../options.zig");
const validation = @import("../validation.zig");
const node_mod = @import("../ast/node.zig");
const document_mod = @import("../ast/document.zig");
const writer_mod = @import("writer.zig");

pub const Node = node_mod.Node;
pub const Document = document_mod.Document;
pub const JsonOptions = options_mod.JsonOptions;
pub const RenderError = errors.RenderError;

/// Serializes the AST of `doc` into an allocated JSON string owned by caller.
pub fn renderJson(
    allocator: std.mem.Allocator,
    doc: *const Document,
    options: JsonOptions,
) RenderError![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    writeJson(allocator, &out.writer, doc, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => return err,
    };
    return out.toOwnedSlice() catch return error.OutOfMemory;
}

/// Streams the AST of `doc` as JSON into caller-provided `out_writer`.
pub fn writeJson(
    allocator: std.mem.Allocator,
    out_writer: *std.Io.Writer,
    doc: *const Document,
    options: JsonOptions,
) RenderError!void {
    _ = allocator;
    validation.checkSchemaFast(validation.JsonOptionsSchema, options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidConfiguration => return error.InvalidConfiguration,
    };

    var bw = writer_mod.BoundedWriter.init(out_writer, options.limits);
    var adapter_buf: [512]u8 = undefined;
    var ad = bw.adapter(&adapter_buf);

    var jw: std.json.Stringify = .{
        .writer = &ad.writer,
        .options = .{
            .whitespace = if (options.pretty) .indent_2 else .minified,
        },
    };

    writeDocumentJson(&jw, doc, options, 0) catch |err| switch (err) {
        error.WriteFailed => return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed,
    };
    ad.writer.flush() catch return if (ad.limit_hit) error.OutputTooLarge else error.WriteFailed;
}

fn writeDocumentJson(
    jw: *std.json.Stringify,
    doc: *const Document,
    opts: JsonOptions,
    depth: usize,
) std.Io.Writer.Error!void {
    try jw.beginObject();
    try jw.objectField("profile");
    try jw.write(@tagName(doc.profile));
    if (opts.include_metadata and doc.metadata.len > 0) {
        try jw.objectField("metadata");
        try jw.beginObject();
        for (doc.metadata) |m| {
            try jw.objectField(m.key);
            try jw.write(m.value);
        }
        try jw.endObject();
    }
    if (opts.include_references and doc.link_references.len > 0) {
        try jw.objectField("link_references");
        try jw.beginArray();
        for (doc.link_references) |r| {
            try jw.beginObject();
            try jw.objectField("label");
            try jw.write(r.normalized_label);
            try jw.objectField("url");
            try jw.write(r.url);
            if (r.title) |t| {
                try jw.objectField("title");
                try jw.write(t);
            }
            try jw.endObject();
        }
        try jw.endArray();
    }
    try jw.objectField("root");
    try writeNodeJson(jw, doc.root, opts, depth);
    try jw.endObject();
}

fn writeNodeJson(
    jw: *std.json.Stringify,
    node: *const Node,
    opts: JsonOptions,
    depth: usize,
) std.Io.Writer.Error!void {
    if (depth >= opts.limits.max_depth) return error.WriteFailed;
    try jw.beginObject();
    try jw.objectField("type");
    try jw.write(@tagName(node.kind()));

    if (opts.include_source_positions) {
        try jw.objectField("span");
        try jw.beginObject();
        try jw.objectField("start");
        try jw.write(.{
            .byte = node.span.start.byte_offset,
            .line = node.span.start.line,
            .column = node.span.start.column,
        });
        try jw.objectField("end");
        try jw.write(.{
            .byte = node.span.end.byte_offset,
            .line = node.span.end.line,
            .column = node.span.end.column,
        });
        try jw.endObject();
    }

    switch (node.payload) {
        .heading => |h| {
            try jw.objectField("level");
            try jw.write(h.level);
            try jw.objectField("style");
            try jw.write(@tagName(h.style));
            if (h.id) |hid| {
                try jw.objectField("id");
                try jw.write(hid);
            }
        },
        .list => |l| {
            try jw.objectField("list_type");
            try jw.write(@tagName(l.list_type));
            try jw.objectField("start");
            try jw.write(l.start);
            try jw.objectField("tight");
            try jw.write(l.tight);
        },
        .list_item => |li| {
            if (li.checked) |chk| {
                try jw.objectField("checked");
                try jw.write(chk);
            }
        },
        .code_block => |cb| {
            try jw.objectField("fenced");
            try jw.write(cb.fenced);
            try jw.objectField("language");
            try jw.write(cb.language);
            if (cb.diagram_kind) |dk| {
                try jw.objectField("diagram_kind");
                try jw.write(@tagName(dk));
            }
            if (cb.attributes.len > 0) {
                try jw.objectField("attributes");
                try jw.beginObject();
                for (cb.attributes) |attr| {
                    try jw.objectField(attr.key);
                    try jw.write(attr.value);
                }
                try jw.endObject();
            }
            try jw.objectField("literal");
            try jw.write(cb.literal);
        },
        .link => |lnk| {
            try jw.objectField("url");
            try jw.write(lnk.url);
            if (lnk.title) |t| {
                try jw.objectField("title");
                try jw.write(t);
            }
        },
        .image => |img| {
            try jw.objectField("url");
            try jw.write(img.url);
            if (img.title) |t| {
                try jw.objectField("title");
                try jw.write(t);
            }
        },
        .text => |t| {
            try jw.objectField("literal");
            try jw.write(t);
        },
        .code_inline => |c| {
            try jw.objectField("literal");
            try jw.write(c.literal);
        },
        .html_block => |hb| {
            try jw.objectField("literal");
            try jw.write(hb.literal);
        },
        .html_inline => |hi| {
            try jw.objectField("literal");
            try jw.write(hi);
        },
        .math_block, .math_inline => |m| {
            try jw.objectField("literal");
            try jw.write(m.literal);
        },
        .extension => |ext| {
            try jw.objectField("extension_name");
            try jw.write(ext.extension_name);
            try jw.objectField("kind_name");
            try jw.write(ext.kind_name);
            if (ext.raw.len > 0) {
                try jw.objectField("raw");
                try jw.write(ext.raw);
            }
            if (ext.to_json_fn) |custom_json| {
                try jw.objectField("payload");
                try jw.beginWriteRaw();
                try custom_json(ext.user_data, jw.writer);
                jw.endWriteRaw();
            }
        },
        else => {},
    }

    if (node.children.len > 0) {
        try jw.objectField("children");
        try jw.beginArray();
        for (node.children) |ch| {
            try writeNodeJson(jw, ch, opts, depth + 1);
        }
        try jw.endArray();
    }
    try jw.endObject();
}

test "renderJson produces valid parseable JSON AST" {
    const allocator = std.testing.allocator;
    const parser = @import("../parser/parser.zig");

    const doc = try parser.parse(allocator, "# AST JSON\n\n*hi*", .{});
    defer doc.deinit(allocator);

    const json = try renderJson(allocator, &doc, .{ .pretty = true });
    defer allocator.free(json);

    var parsed = try std.json.parseFromSlice(std.json.Value, allocator, json, .{});
    defer parsed.deinit();
    try std.testing.expectEqualStrings("commonmark", parsed.value.object.get("profile").?.string);
}
