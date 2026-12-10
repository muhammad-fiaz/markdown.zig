const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const mod = b.addModule("markdown", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
    });

    // Generate and install API documentation.
    const docs_step = b.step("docs", "Generate Markdown library documentation");

    const docs = b.addObject(.{
        .name = "markdown-docs",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    docs_step.dependOn(&install_docs.step);

    // Run all examples.
    const examples_step = b.step(
        "run-all-examples",
        "Build and run all Markdown examples",
    );

    const example_names = [_][]const u8{};

    for (example_names) |name| {
        const example = b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("examples/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
            }),
        });

        example.root_module.addImport("markdown", mod);

        const run_example = b.addRunArtifact(example);
        examples_step.dependOn(&run_example.step);
    }
}
