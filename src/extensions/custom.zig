//! Ergonomic builder helpers for external Zig packages creating custom extensions.

const std = @import("std");
const errors = @import("../errors.zig");
const validation = @import("../validation.zig");
const extension_mod = @import("extension.zig");
const context_mod = @import("context.zig");

pub const Extension = extension_mod.Extension;
pub const BlockParser = extension_mod.BlockParser;
pub const InlineParser = extension_mod.InlineParser;
pub const CustomDelimiterRule = extension_mod.CustomDelimiterRule;
pub const BlockHookPhase = extension_mod.BlockHookPhase;
pub const ExtensionError = errors.ExtensionError;
pub const ParseError = errors.ParseError;

/// Creates an `Extension` storing an owned copy of inline configuration `config_value`
/// validated immediately with an internal `zigantic` validator.
/// `allocator` must match the allocator passed to `ExtensionRegistry.init`, which releases the config cleanly.
pub fn configuredExtension(
    comptime ConfigType: type,
    comptime validator_fn: validation.ConfigValidatorFn(ConfigType),
    allocator: std.mem.Allocator,
    config_value: ConfigType,
    base: Extension,
) (std.mem.Allocator.Error || ExtensionError)!Extension {
    var report = try validation.validateCustomConfig(ConfigType, validator_fn, allocator, config_value);
    defer report.deinit();
    if (!report.isValid()) return error.InvalidConfiguration;

    const Wrapper = struct {
        fn validateFn(user_data: ?*const anyopaque, alloc: std.mem.Allocator) ExtensionError!void {
            const raw_ptr = user_data orelse return error.InvalidConfiguration;
            const cfg: *const ConfigType = @ptrCast(@alignCast(raw_ptr));
            var rep = validation.validateCustomConfig(ConfigType, validator_fn, alloc, cfg.*) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
            };
            defer rep.deinit();
            if (!rep.isValid()) return error.InvalidConfiguration;
        }

        fn deinitFn(user_data: ?*anyopaque, alloc: std.mem.Allocator) void {
            const raw_ptr = user_data orelse return;
            const cfg: *ConfigType = @ptrCast(@alignCast(raw_ptr));
            alloc.destroy(cfg);
        }
    };

    const owned_cfg = try allocator.create(ConfigType);
    owned_cfg.* = config_value;

    var out = base;
    out.user_data = owned_cfg;
    out.validate_config_fn = Wrapper.validateFn;
    out.deinit_user_data_fn = Wrapper.deinitFn;
    return out;
}

/// Convenience helper defining a custom symmetric delimiter extension (e.g. `@@spoiler@@`).
pub fn delimiterExtension(
    name: []const u8,
    delim_char: u8,
    length: u8,
    kind_name: []const u8,
    priority: i32,
) Extension {
    return .{
        .name = name,
        .priority = priority,
        .delimiter_rule = .{
            .delimiter_char = delim_char,
            .length = length,
            .kind_name = kind_name,
        },
    };
}

test "configuredExtension validates inline config internally and cleans up via registry" {
    const allocator = std.testing.allocator;
    const Registry = @import("registry.zig").ExtensionRegistry;

    const WarningConfig = struct {
        min_level: u8 = 1,
        label: []const u8 = "Warning",

        fn validate(cfg: @This()) ?[]const u8 {
            if (cfg.min_level < 1 or cfg.min_level > 6) return "min_level must be between 1 and 6";
            if (cfg.label.len == 0) return "label must be non-empty";
            return null;
        }
    };

    var reg = Registry.init(allocator, .{});
    defer reg.deinit();

    try reg.register(try configuredExtension(WarningConfig, WarningConfig.validate, allocator, .{
        .min_level = 2,
        .label = "Alert",
    }, .{
        .name = "warning",
        .delimiter_rule = .{ .delimiter_char = '!', .length = 2, .kind_name = "warning" },
    }));

    try std.testing.expectError(
        error.InvalidConfiguration,
        configuredExtension(WarningConfig, WarningConfig.validate, allocator, .{
            .min_level = 0,
            .label = "",
        }, .{
            .name = "warning-bad",
            .delimiter_rule = .{ .delimiter_char = '?', .length = 2, .kind_name = "warning" },
        }),
    );
}
