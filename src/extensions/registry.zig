//! Owned ExtensionRegistry for registering, ordering, enabling/disabling,
//! and validating built-in and external Markdown extensions without global state.

const std = @import("std");
const z = @import("zigantic");
const errors = @import("../errors.zig");
const extension_mod = @import("extension.zig");

pub const Extension = extension_mod.Extension;
pub const ExtensionError = errors.ExtensionError;

/// Policy when two registered extensions share the same name or custom delimiter character.
pub const ConflictPolicy = enum {
    /// Reject duplicate names or conflicting delimiter triggers with an explicit error.
    reject,
    /// Higher priority extension wins and replaces/shadows lower priority conflicts.
    prefer_highest_priority,
};

/// Internal `zigantic` schema defining `RegistryConfig` bounds and defaults.
pub const RegistryConfigSchema = z.objectOf(.{
    .conflict_policy = z.withDefault(z.enumType(ConflictPolicy, .{}), .reject),
    .max_extensions = z.withDefault(z.integer(usize, .{ .min = 1, .max = 1024 }), 128),
}, .{});

/// Configuration for an `ExtensionRegistry`. Supports `.{}` defaults via `RegistryConfigSchema`.
pub const RegistryConfig = RegistryConfigSchema.Value;

/// Registered extension entry tracking enable/disable state and registration order.
pub const RegisteredExtension = struct {
    extension: Extension,
    enabled: bool = true,
    order_index: usize = 0,
};

/// Caller-owned registry of Markdown syntax extensions.
///
/// Ownership contract:
/// - `init(allocator, config)` stores the caller-provided allocator explicitly.
/// - `register` copies extension metadata (and duplicates `name` / `description` strings).
/// - `deinit()` frees all registry memory and runs any `deinit_user_data_fn` hooks.
pub const ExtensionRegistry = struct {
    allocator: std.mem.Allocator,
    config: RegistryConfig,
    entries: std.ArrayList(RegisteredExtension) = .empty,
    next_order: usize = 0,

    /// Initializes an empty extension registry using `allocator`.
    pub fn init(allocator: std.mem.Allocator, config: RegistryConfig) ExtensionRegistry {
        return .{
            .allocator = allocator,
            .config = config,
            .entries = .empty,
            .next_order = 0,
        };
    }

    /// Releases all memory owned by this registry, calling `deinit_user_data_fn` if set.
    pub fn deinit(self: *ExtensionRegistry) void {
        for (self.entries.items) |entry| {
            self.freeEntryStrings(entry.extension);
            if (entry.extension.deinit_user_data_fn) |deinit_fn| {
                deinit_fn(entry.extension.user_data, self.allocator);
            }
        }
        self.entries.deinit(self.allocator);
        self.* = undefined;
    }

    fn freeEntryStrings(self: *ExtensionRegistry, ext: Extension) void {
        self.allocator.free(ext.name);
        if (ext.description.len > 0) self.allocator.free(ext.description);
    }

    /// Validates that an extension name is non-empty ASCII identifier (`[a-z0-9_-]`).
    pub fn isValidName(name: []const u8) bool {
        if (name.len == 0 or name.len > 64) return false;
        for (name) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '-' and c != ':' and c != '.') {
                return false;
            }
        }
        return true;
    }

    /// Registers `ext` in the registry, enforcing conflict policies and limits,
    /// then sorts entries deterministically by `(priority DESC, order_index ASC)`.
    pub fn register(self: *ExtensionRegistry, ext: Extension) ExtensionError!void {
        errdefer if (ext.deinit_user_data_fn) |deinit_fn| {
            deinit_fn(ext.user_data, self.allocator);
        };
        if (!isValidName(ext.name)) return error.InvalidExtensionName;
        if (ext.block_parser == null and ext.inline_parser == null and ext.delimiter_rule == null and ext.post_process == null) {
            return error.InvalidExtensionState;
        }
        if (ext.delimiter_rule) |rule| {
            if (rule.length == 0 or rule.length > 4) return error.InvalidConfiguration;
            switch (rule.delimiter_char) {
                '*', '_', '[', ']', '`', '\\', '<', '>' => return error.ConflictingExtension,
                else => {},
            }
        }
        if (ext.validate_config_fn) |validate_fn| {
            try validate_fn(ext.user_data, self.allocator);
        }

        for (self.entries.items, 0..) |existing, idx| {
            if (std.mem.eql(u8, existing.extension.name, ext.name)) {
                switch (self.config.conflict_policy) {
                    .reject => return error.DuplicateExtension,
                    .prefer_highest_priority => {
                        if (ext.priority >= existing.extension.priority) {
                            const old = self.entries.orderedRemove(idx);
                            self.freeEntryStrings(old.extension);
                            if (old.extension.deinit_user_data_fn) |deinit_fn| {
                                deinit_fn(old.extension.user_data, self.allocator);
                            }
                            break;
                        } else {
                            if (ext.deinit_user_data_fn) |deinit_fn| {
                                deinit_fn(ext.user_data, self.allocator);
                            }
                            return;
                        }
                    },
                }
            }
            if (ext.delimiter_rule) |new_rule| {
                if (existing.extension.delimiter_rule) |old_rule| {
                    if (new_rule.delimiter_char == old_rule.delimiter_char and new_rule.length == old_rule.length) {
                        if (self.config.conflict_policy == .reject) return error.ConflictingExtension;
                    }
                }
            }
        }

        if (self.entries.items.len >= self.config.max_extensions) {
            return error.ExtensionLimitExceeded;
        }

        const duped_name = try self.allocator.dupe(u8, ext.name);
        errdefer self.allocator.free(duped_name);
        const duped_desc = if (ext.description.len > 0)
            try self.allocator.dupe(u8, ext.description)
        else
            "";
        errdefer if (duped_desc.len > 0) self.allocator.free(duped_desc);

        var stored = ext;
        stored.name = duped_name;
        stored.description = duped_desc;

        try self.entries.append(self.allocator, .{
            .extension = stored,
            .enabled = true,
            .order_index = self.next_order,
        });
        self.next_order += 1;

        self.sortEntries();
    }

    /// Unregisters an extension by name. Returns true if found and removed.
    pub fn unregister(self: *ExtensionRegistry, name: []const u8) bool {
        for (self.entries.items, 0..) |entry, idx| {
            if (std.mem.eql(u8, entry.extension.name, name)) {
                const removed = self.entries.orderedRemove(idx);
                self.freeEntryStrings(removed.extension);
                if (removed.extension.deinit_user_data_fn) |deinit_fn| {
                    deinit_fn(removed.extension.user_data, self.allocator);
                }
                return true;
            }
        }
        return false;
    }

    /// Enables or disables a registered extension by name. Returns false if not found.
    pub fn setEnabled(self: *ExtensionRegistry, name: []const u8, enabled: bool) bool {
        for (self.entries.items) |*entry| {
            if (std.mem.eql(u8, entry.extension.name, name)) {
                entry.enabled = enabled;
                return true;
            }
        }
        return false;
    }

    /// Updates the priority of a registered extension and re-sorts deterministically.
    pub fn setPriority(self: *ExtensionRegistry, name: []const u8, priority: i32) bool {
        for (self.entries.items) |*entry| {
            if (std.mem.eql(u8, entry.extension.name, name)) {
                entry.extension.priority = priority;
                self.sortEntries();
                return true;
            }
        }
        return false;
    }

    /// Looks up a registered extension by name.
    pub fn find(self: *const ExtensionRegistry, name: []const u8) ?*const RegisteredExtension {
        for (self.entries.items) |*entry| {
            if (std.mem.eql(u8, entry.extension.name, name)) return entry;
        }
        return null;
    }

    /// Returns all registered entries in deterministic execution order.
    pub fn items(self: *const ExtensionRegistry) []const RegisteredExtension {
        return self.entries.items;
    }

    /// Validates all registered extensions and their configurations.
    pub fn validateAll(self: *const ExtensionRegistry) ExtensionError!void {
        for (self.entries.items) |entry| {
            if (!isValidName(entry.extension.name)) return error.InvalidExtensionName;
            if (entry.extension.validate_config_fn) |validate_fn| {
                try validate_fn(entry.extension.user_data, self.allocator);
            }
        }
    }

    fn sortEntries(self: *ExtensionRegistry) void {
        std.sort.insertion(RegisteredExtension, self.entries.items, {}, struct {
            fn lessThan(_: void, a: RegisteredExtension, b: RegisteredExtension) bool {
                if (a.extension.priority != b.extension.priority) {
                    return a.extension.priority > b.extension.priority;
                }
                return a.order_index < b.order_index;
            }
        }.lessThan);
    }
};

test "ExtensionRegistry sorts by priority, detects duplicates, enables/disables, and cleans up" {
    const allocator = std.testing.allocator;
    var reg = ExtensionRegistry.init(allocator, .{});
    defer reg.deinit();

    const dummy_inline = struct {
        fn parse(_: *extension_mod.InlineParseContext, _: []const u8, _: usize) errors.ParseError!extension_mod.InlineMatchResult {
            return .no_match;
        }
    }.parse;

    try reg.register(.{
        .name = "low",
        .priority = 1,
        .inline_parser = .{ .trigger_bytes = "@", .try_parse = dummy_inline },
    });
    try reg.register(.{
        .name = "high",
        .priority = 10,
        .inline_parser = .{ .trigger_bytes = "@", .try_parse = dummy_inline },
    });

    try std.testing.expectEqual(@as(usize, 2), reg.items().len);
    try std.testing.expectEqualStrings("high", reg.items()[0].extension.name);
    try std.testing.expectEqualStrings("low", reg.items()[1].extension.name);

    try std.testing.expectError(error.DuplicateExtension, reg.register(.{
        .name = "high",
        .inline_parser = .{ .trigger_bytes = "@", .try_parse = dummy_inline },
    }));

    try std.testing.expect(reg.setEnabled("high", false));
    try std.testing.expect(!reg.find("high").?.enabled);
    try std.testing.expect(reg.unregister("low"));
    try std.testing.expectEqual(@as(usize, 1), reg.items().len);
}
