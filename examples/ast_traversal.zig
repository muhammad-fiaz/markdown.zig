const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Overview
        \\
        \\Check out [Zig](https://ziglang.org) and ![Logo](logo.svg).
        \\
        \\## Architecture
        \\
        \\Modular design.
    ;

    const document = try markdown.parse(allocator, source, .{});
    defer document.deinit(allocator);

    const headings = try markdown.extractHeadings(allocator, &document);
    defer markdown.freeExtractedHeadings(allocator, headings);
    for (headings) |h| {
        std.debug.print("H{d}: {s}\n", .{ h.level, h.text });
    }

    const links = try markdown.extractLinks(allocator, &document);
    defer markdown.freeExtractedLinks(allocator, links);
    for (links) |lnk| {
        std.debug.print("Link: {s} -> {s}\n", .{ lnk.text, lnk.url });
    }

    const images = try markdown.extractImages(allocator, &document);
    defer markdown.freeExtractedImages(allocator, images);
    for (images) |img| {
        std.debug.print("Image: {s} ({s})\n", .{ img.alt, img.url });
    }
}
