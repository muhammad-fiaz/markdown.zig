const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const source =
        \\# Architecture
        \\
        \\```mermaid {#arch-flow .wide title="Request Flow" theme="neutral"}
        \\flowchart TD
        \\    A[Markdown] --> B[Zig AST]
        \\    B --> C[HTML Container]
        \\```
        \\
        \\~~~mermaid
        \\sequenceDiagram
        \\    Zig->>Browser: Semantic HTML
        \\    Browser->>Mermaid: Render SVG
        \\~~~
    ;

    const document = try markdown.parse(allocator, source, .{
        .extensions = .{ .diagrams = true },
    });
    defer document.deinit(allocator);

    const diagrams = try markdown.extractDiagrams(allocator, &document);
    defer markdown.freeExtractedDiagrams(allocator, diagrams);
    std.debug.print("Extracted {d} Mermaid diagrams\n", .{diagrams.len});

    const html = try markdown.renderHtml(allocator, &document, .{});
    defer allocator.free(html);
    std.debug.print("{s}", .{html});

    const placeholder_text = try markdown.renderText(allocator, &document, .{
        .diagram_mode = .placeholder,
    });
    defer allocator.free(placeholder_text);
    std.debug.print("Plain text:\n{s}\n", .{placeholder_text});
}
