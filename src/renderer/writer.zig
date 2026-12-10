//! Caller-controlled output writer wrapper enforcing `RenderLimits.max_output_size`.

const std = @import("std");
const errors = @import("../errors.zig");
const limits_mod = @import("../limits.zig");

pub const RenderError = errors.RenderError;
pub const RenderLimits = limits_mod.RenderLimits;

/// Byte-counting wrapper over a caller-provided `*std.Io.Writer` that enforces
/// `max_output_size` without allocating intermediate buffers.
pub const BoundedWriter = struct {
    inner: *std.Io.Writer,
    bytes_written: usize = 0,
    max_bytes: ?usize = null,

    pub fn init(inner: *std.Io.Writer, limits: RenderLimits) BoundedWriter {
        return .{
            .inner = inner,
            .max_bytes = limits.max_output_size,
        };
    }

    pub fn writeAll(self: *BoundedWriter, bytes: []const u8) RenderError!void {
        if (self.max_bytes) |cap| {
            if (self.bytes_written > cap or bytes.len > cap - self.bytes_written) {
                return error.OutputTooLarge;
            }
        }
        self.inner.writeAll(bytes) catch return error.WriteFailed;
        self.bytes_written += bytes.len;
    }

    pub fn writeByte(self: *BoundedWriter, byte: u8) RenderError!void {
        if (self.max_bytes) |cap| {
            if (self.bytes_written >= cap) return error.OutputTooLarge;
        }
        self.inner.writeByte(byte) catch return error.WriteFailed;
        self.bytes_written += 1;
    }

    pub fn print(self: *BoundedWriter, comptime fmt: []const u8, args: anytype) RenderError!void {
        var counting_buf: [256]u8 = undefined;
        // Format directly if small or stream through inner writer via helper
        const text = std.fmt.bufPrint(&counting_buf, fmt, args) catch {
            var cw = LimitAdapter.init(self);
            cw.writer.print(fmt, args) catch |err| switch (err) {
                error.WriteFailed => return if (cw.limit_hit) error.OutputTooLarge else error.WriteFailed,
            };
            cw.writer.flush() catch |err| switch (err) {
                error.WriteFailed => return if (cw.limit_hit) error.OutputTooLarge else error.WriteFailed,
            };
            return;
        };
        try self.writeAll(text);
    }

    /// Returns a `*std.Io.Writer` backed by `self` (must call `flush()` when done if buffered).
    pub fn adapter(self: *BoundedWriter, buf: []u8) LimitAdapter {
        return .{
            .bounded = self,
            .limit_hit = false,
            .writer = .{
                .vtable = &.{ .drain = LimitAdapter.drain },
                .buffer = buf,
            },
        };
    }
};

const CountingSink = struct {
    bounded: *BoundedWriter,
    fn drain(_: *std.Io.Writer, _: []const []const u8, _: usize) std.Io.Writer.Error!usize {
        return error.WriteFailed;
    }
};

pub const LimitAdapter = struct {
    bounded: *BoundedWriter,
    limit_hit: bool = false,
    writer: std.Io.Writer,

    pub fn init(bounded: *BoundedWriter) LimitAdapter {
        return .{
            .bounded = bounded,
            .limit_hit = false,
            .writer = .{
                .vtable = &.{ .drain = drain },
                .buffer = &.{},
            },
        };
    }

    fn drain(w: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
        const self: *LimitAdapter = @fieldParentPtr("writer", w);
        const buffered = w.buffered();
        if (buffered.len > 0) {
            self.bounded.writeAll(buffered) catch |err| {
                if (err == error.OutputTooLarge) self.limit_hit = true;
                return error.WriteFailed;
            };
            w.end = 0;
        }
        var consumed: usize = 0;
        if (data.len > 0) {
            for (data[0 .. data.len - 1]) |chunk| {
                self.bounded.writeAll(chunk) catch |err| {
                    if (err == error.OutputTooLarge) self.limit_hit = true;
                    return error.WriteFailed;
                };
                consumed += chunk.len;
            }
            const last = data[data.len - 1];
            for (0..splat) |_| {
                self.bounded.writeAll(last) catch |err| {
                    if (err == error.OutputTooLarge) self.limit_hit = true;
                    return error.WriteFailed;
                };
            }
            consumed += last.len;
        }
        return consumed;
    }
};

test "BoundedWriter enforces max_output_size without leaks" {
    var out_buf: [16]u8 = undefined;
    var raw_w = std.Io.Writer.fixed(&out_buf);
    var bw = BoundedWriter.init(&raw_w, .{ .max_output_size = 5 });

    try bw.writeAll("abc");
    try std.testing.expectError(error.OutputTooLarge, bw.writeAll("def"));
    try std.testing.expectEqualStrings("abc", raw_w.buffered());
}
