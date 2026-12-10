const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    // 1. Validate conflicting parser settings passed inline via `.{ ... }`
    var bad_parse = try markdown.validateParse(allocator, .{
        .profile = .gfm,
        .gfm = .{ .enabled = false, .tables = true },
        .limits = .{ .max_nesting_depth = 0 },
    });
    defer bad_parse.deinit();

    if (!bad_parse.isValid()) {
        const msg = try bad_parse.render(allocator);
        defer allocator.free(msg);
        std.debug.print("Parse validation errors:\n{s}\n", .{msg});
    }

    // 2. Validate custom extension settings cleanly through markdown.validateCustomConfig
    const CustomSettings = struct {
        max_items: u16 = 10,
        slug: []const u8 = "default-slug",

        fn validate(cfg: @This()) ?[]const u8 {
            if (cfg.max_items < 1 or cfg.max_items > 50) return "max_items must be between 1 and 50";
            if (cfg.slug.len == 0) return "slug must not be empty";
            for (cfg.slug) |c| {
                if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '-') {
                    return "slug must be lowercase alphanumeric or hyphen";
                }
            }
            return null;
        }
    };

    var ext_report = try markdown.validateCustomConfig(CustomSettings, CustomSettings.validate, allocator, .{
        .max_items = 0,
        .slug = "Invalid Slug!",
    });
    defer ext_report.deinit();

    if (!ext_report.isValid()) {
        const json_err = try ext_report.toJson(allocator);
        defer allocator.free(json_err);
        std.debug.print("Extension validation JSON:\n{s}\n", .{json_err});
    }
}
