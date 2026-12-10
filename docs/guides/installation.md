---
title: Installation
description: Install markdown.zig v0.0.1 using Zig Package Manager, GitHub Release, Git tag, local path dependency, or vendoring.
keywords: install markdown.zig, zig fetch, build.zig.zon, zig 0.17.1, zig package manager
---

# Installation

`markdown.zig` (`v0.0.1`) is a pure Zig source library targeting **Zig 0.17.1+**.

## A. Requirements

### Library Consumers

- **Zig**: `0.17.1` or newer (`minimum_zig_version = "0.17.1"`).
- **No external runtime**: Consuming `markdown.zig` does **not** require Node.js, Bun, Python, or a C compiler.

### Library & Documentation Contributors

- **Zig 0.17.1+**: Required to build the library, run `zig build test`, and run examples.
- **Git**: Required for cloning and contributing.
- **Bun** (optional): Only needed if you want to run or build the VitePress documentation site under `docs/`.

---

## B. Install from a GitHub Release

`markdown.zig` is distributed as source code (no precompiled binaries are needed because Zig compiles dependencies directly from source as part of your project).

1. Open the [0.0.1 GitHub Release](https://github.com/muhammad-fiaz/markdown.zig/releases/tag/0.0.1).
2. Download the source archive (`.tar.gz` or `.zip`).
3. Extract it into your project (for example under `libs/markdown.zig/`) or fetch it with `zig fetch --save`.
4. Add the `markdown` module in `build.zig` and import it with `@import("markdown")`.

---

## C. Install Through the Zig Package Manager

Use `zig fetch --save` to download `v0.0.1` and record its exact package hash in `build.zig.zon` automatically:

```sh
zig fetch --save https://github.com/muhammad-fiaz/markdown.zig/archive/refs/tags/0.0.1.tar.gz
```

Your `build.zig.zon` will contain a `.markdown` entry under `.dependencies` with the URL and computed `.hash`:

```zig
.{
    .name = .my_app,
    .version = "0.1.0",
    .minimum_zig_version = "0.17.1",
    .dependencies = .{
        .markdown = .{
            .url = "https://github.com/muhammad-fiaz/markdown.zig/archive/refs/tags/0.0.1.tar.gz",
            .hash = "<hash-recorded-by-zig-fetch>",
        },
    },
    .paths = .{
        "build.zig",
        "build.zig.zon",
        "src",
    },
}
```

Then wire the `"markdown"` module in your `build.zig`:

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const markdown_dep = b.dependency("markdown", .{
        .target = target,
        .optimize = optimize,
    });
    const markdown_mod = markdown_dep.module("markdown");

    const exe = b.addExecutable(.{
        .name = "my_app",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    exe.root_module.addImport("markdown", markdown_mod);
    b.installArtifact(exe);
}
```

---

## D. Install from Git

To track a pinned release tag or branch via `zig fetch`:

```sh
# Pinned release tag (recommended for reproducible builds)
zig fetch --save git+https://github.com/muhammad-fiaz/markdown.zig#0.0.1

# Development main branch
zig fetch --save git+https://github.com/muhammad-fiaz/markdown.zig.git
```

Use a pinned tag (`0.0.1`) for production projects so builds remain reproducible.

---

## E. Local Path Dependency

When developing an application alongside a local checkout of `markdown.zig`:

```sh
git clone https://github.com/muhammad-fiaz/markdown.zig.git ../markdown.zig
```

Reference the relative path in `build.zig.zon`:

```zig
.dependencies = .{
    .markdown = .{
        .path = "../markdown.zig",
    },
},
```

Zig rebuilds your application automatically whenever you edit files in `../markdown.zig/src/`.

---

## F. Vendoring

If your project vendors dependencies directly inside its repository:

1. Copy the `markdown.zig` source tree (including `build.zig`, `build.zig.zon`, `src/`, and `LICENSE`, excluding `.zig-cache/` and `zig-out/`) into `vendor/markdown.zig/`.
2. Preserve the `LICENSE` file (MIT License).
3. Declare `.path = "vendor/markdown.zig"` in your root `build.zig.zon` and import `b.dependency("markdown", ...).module("markdown")` in `build.zig`.

Note that `markdown.zig` declares `zigantic` in its own `build.zig.zon`, so keeping `markdown.zig` as a Zig package dependency lets Zig resolve internal dependencies automatically.

---

## G. Development Installation

To contribute to `markdown.zig` itself:

```sh
git clone https://github.com/muhammad-fiaz/markdown.zig.git
cd markdown.zig
zig build
zig build test
zig build examples
zig build run-all-examples
zig build docs
```

To run the documentation website locally:

```sh
cd docs
bun install
bun run docs:dev
```

---

## H. Installation Method Comparison

| Method | Best For |
|---|---|
| GitHub Release | Stable versioned source archives |
| Zig Package Manager (`zig fetch`) | Standard application dependency |
| Git Tag (`#0.0.1`) | Pinned Git dependency |
| Local Path | Co-developing library and app |
| Vendoring | Air-gapped or monorepo source trees |
| Git Clone | Contributing to `markdown.zig` |

---

## I. Verify Installation

Create `src/main.zig`:

```zig
const std = @import("std");
const markdown = @import("markdown");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer std.debug.assert(gpa.deinit() == .ok);
    const allocator = gpa.allocator();

    const doc = try markdown.parse(allocator, "# Verified\n\nReady in **Zig**.\n", .{});
    defer doc.deinit(allocator);

    const html = try markdown.renderHtml(allocator, &doc, .{});
    defer allocator.free(html);

    std.debug.print("{s}", .{html});
}
```

Run `zig build run` and verify it outputs `<h1>Verified</h1>\n<p>Ready in <strong>Zig</strong>.</p>\n`.
