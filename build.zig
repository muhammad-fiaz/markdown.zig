const std = @import("std");

const example_names = [_][]const u8{
    "basic_parsing",
    "markdown_to_html",
    "commonmark_config",
    "gfm_config",
    "ast_traversal",
    "plain_text",
    "html_safety",
    "custom_rendering",
    "custom_block_extension",
    "custom_inline_extension",
    "custom_ast_node",
    "external_extension_module",
    "extension_validation",
    "writer_rendering",
    "per_operation_overrides",
    "mermaid_diagrams",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const zigantic_dep = b.dependency("zigantic", .{
        .target = target,
        .optimize = optimize,
    });
    const zigantic_mod = zigantic_dep.module("zigantic");

    const mod = b.addModule("markdown", .{
        .root_source_file = b.path("src/markdown.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addImport("zigantic", zigantic_mod);

    // Default `zig build` builds and installs the static library artifact.
    const lib = b.addLibrary(.{
        .linkage = .static,
        .name = "markdown",
        .root_module = mod,
    });
    b.installArtifact(lib);

    // `zig build test` runs all inline unit tests and integration fixtures.
    const tests = b.addTest(.{
        .root_module = mod,
    });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run all Markdown library unit and compliance tests");
    test_step.dependOn(&run_tests.step);

    // `zig build docs` emits native Zig API documentation.
    const docs_step = b.step("docs", "Generate Markdown library documentation");
    const docs_obj = b.addObject(.{
        .name = "markdown-docs",
        .root_module = mod,
    });
    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs_obj.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });
    docs_step.dependOn(&install_docs.step);

    // `zig build examples` and `zig build run-all-examples`.
    const compile_examples_step = b.step("examples", "Compile all Markdown examples");
    const run_examples_step = b.step("run-all-examples", "Build and run all Markdown examples");

    for (example_names) |name| {
        const exe = b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("examples/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
            }),
        });
        exe.root_module.addImport("markdown", mod);

        const install_example = b.addInstallArtifact(exe, .{});
        compile_examples_step.dependOn(&install_example.step);

        const run_example = b.addRunArtifact(exe);
        run_examples_step.dependOn(&run_example.step);
    }
}
