//! Configurable resource limits and runtime budget tracking.
//! Limit schemas and defaults are defined internally with `zigantic`.

const std = @import("std");
const z = @import("zigantic");
const errors = @import("errors.zig");

/// Internal `zigantic` schema defining bounds and defaults for `ResourceLimits`.
pub const ResourceLimitsSchema = z.objectOf(.{
    .max_input_size = z.withDefault(z.integer(usize, .{ .min = 1 }), 16 * 1024 * 1024),
    .max_ast_nodes = z.withDefault(z.integer(usize, .{ .min = 1 }), 500_000),
    .max_nesting_depth = z.withDefault(z.integer(usize, .{ .min = 1, .max = 4096 }), 128),
    .max_extension_depth = z.withDefault(z.integer(usize, .{ .min = 1, .max = 256 }), 32),
    .max_table_columns = z.withDefault(z.integer(usize, .{ .min = 1, .max = 1024 }), 128),
    .max_table_rows = z.withDefault(z.integer(usize, .{ .min = 1 }), 50_000),
    .max_delimiter_stack = z.withDefault(z.integer(usize, .{ .min = 8 }), 8_192),
    .max_reference_definitions = z.withDefault(z.integer(usize, .{ .min = 0 }), 50_000),
    .max_output_size = z.withDefault(z.nullable(z.integer(usize, .{ .min = 1 })), null),
    .max_parse_steps = z.withDefault(z.integer(usize, .{ .min = 1 }), 10_000_000),
}, .{ .description = "Parser resource limit bounds" });

/// Hard resource caps protecting parsing and AST construction from untrusted input.
/// Supports `.{}` defaults via `ResourceLimitsSchema`.
pub const ResourceLimits = ResourceLimitsSchema.Value;

/// Internal `zigantic` schema defining bounds and defaults for `RenderLimits`.
pub const RenderLimitsSchema = z.objectOf(.{
    .max_output_size = z.withDefault(z.nullable(z.integer(usize, .{ .min = 1 })), null),
    .max_depth = z.withDefault(z.integer(usize, .{ .min = 1, .max = 4096 }), 256),
}, .{ .description = "Renderer resource limit bounds" });

/// Resource limits for rendering operations. Supports `.{}` defaults via `RenderLimitsSchema`.
pub const RenderLimits = RenderLimitsSchema.Value;

/// Runtime counter tracking parser budgets against configured `ResourceLimits`.
pub const LimitTracker = struct {
    limits: ResourceLimits,
    node_count: usize = 0,
    nesting_depth: usize = 0,
    extension_depth: usize = 0,
    reference_count: usize = 0,
    step_count: usize = 0,

    pub fn init(limits: ResourceLimits) LimitTracker {
        return .{ .limits = limits };
    }

    pub fn checkInputSize(self: *const LimitTracker, input_len: usize) errors.ParseError!void {
        if (input_len > self.limits.max_input_size) return error.InputTooLarge;
    }

    pub fn recordNode(self: *LimitTracker) errors.ParseError!void {
        if (self.node_count >= self.limits.max_ast_nodes) return error.NodeLimitExceeded;
        self.node_count += 1;
    }

    pub fn enterNesting(self: *LimitTracker) errors.ParseError!void {
        if (self.nesting_depth >= self.limits.max_nesting_depth) return error.NestingDepthExceeded;
        self.nesting_depth += 1;
    }

    pub fn leaveNesting(self: *LimitTracker) void {
        if (self.nesting_depth > 0) self.nesting_depth -= 1;
    }

    pub fn enterExtension(self: *LimitTracker) errors.ParseError!void {
        if (self.extension_depth >= self.limits.max_extension_depth) return error.ExtensionLimitExceeded;
        self.extension_depth += 1;
    }

    pub fn leaveExtension(self: *LimitTracker) void {
        if (self.extension_depth > 0) self.extension_depth -= 1;
    }

    pub fn recordReference(self: *LimitTracker) errors.ParseError!void {
        if (self.reference_count >= self.limits.max_reference_definitions) return error.ParserLimitExceeded;
        self.reference_count += 1;
    }

    pub fn recordStep(self: *LimitTracker) errors.ParseError!void {
        if (self.step_count >= self.limits.max_parse_steps) return error.ParserLimitExceeded;
        self.step_count += 1;
    }
};

test "LimitTracker enforces node, nesting, and input limits" {
    var tracker = LimitTracker.init(.{
        .max_input_size = 10,
        .max_ast_nodes = 2,
        .max_nesting_depth = 1,
        .max_extension_depth = 1,
    });

    try tracker.checkInputSize(10);
    try std.testing.expectError(error.InputTooLarge, tracker.checkInputSize(11));

    try tracker.recordNode();
    try tracker.recordNode();
    try std.testing.expectError(error.NodeLimitExceeded, tracker.recordNode());

    try tracker.enterNesting();
    try std.testing.expectError(error.NestingDepthExceeded, tracker.enterNesting());
    tracker.leaveNesting();
    try tracker.enterNesting();

    try tracker.enterExtension();
    try std.testing.expectError(error.ExtensionLimitExceeded, tracker.enterExtension());
    tracker.leaveExtension();
}
