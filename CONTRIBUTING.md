# Contributing to markdown.zig

Thank you for your interest in contributing to `markdown.zig`.

`markdown.zig` is a native Zig Markdown parsing and rendering library focused on correctness, performance, explicit memory management, and comprehensive support for CommonMark and GitHub Flavored Markdown (GFM).

Contributions are welcome, including bug fixes, parser improvements, specification compliance, performance optimizations, tests, documentation, and examples.

## Before You Start

Before making changes:

1. Check existing [issues](https://github.com/muhammad-fiaz/markdown.zig/issues) to avoid duplicating work.
2. Search existing [pull requests](https://github.com/muhammad-fiaz/markdown.zig/pulls).
3. For significant changes, open an issue to discuss the proposed approach.
4. Keep contributions focused, minimal, and consistent with the project's architecture.

For small bug fixes, documentation improvements, and test additions, you can submit a pull request directly.

## Development Requirements

The project is developed using native Zig.

You will need:

- [Zig](https://ziglang.org/download/) 0.17.1 or a compatible version supported by the repository.
- [Git](https://git-scm.com/).
- [Bun](https://bun.sh/) only if you are working on the documentation website.

Use the Zig version specified by the project configuration as the source of truth.

## Getting the Source Code

Fork the repository and clone your fork:

```bash
git clone https://github.com/YOUR_USERNAME/markdown.zig.git
cd markdown.zig
```

Add the upstream repository:

```bash
git remote add upstream https://github.com/muhammad-fiaz/markdown.zig.git
```

Verify your Zig installation:

```bash
zig version
```

## Project Development

Before making changes, build the project:

```bash
zig build
```

Run the complete test suite:

```bash
zig build test
```

Build examples:

```bash
zig build examples
```

Run all examples:

```bash
zig build run-all-examples
```

Build the documentation:

```bash
zig build docs
```

Not every contribution requires documentation-site changes. Use the relevant commands for the files you modify.

## Coding Guidelines

Contributions should follow the existing code style and architectural conventions.

### Zig Code

- Use native Zig and the Zig standard library.
- Avoid unnecessary third-party dependencies.
- Follow the minimum Zig version supported by the project.
- Use camelCase for public functions, methods, and variables.
- Use clear, descriptive names.
- Prefer simple, maintainable implementations over unnecessary abstractions.
- Keep public APIs consistent and predictable.
- Handle errors explicitly.
- Avoid hidden global state and implicit I/O.
- Keep memory ownership and allocator responsibilities explicit.
- Document public APIs when their behavior or ownership requirements are not obvious.
- Keep implementation details private unless they are intentionally part of the public API.

### Memory Management

Memory safety and ownership are important project requirements.

- Use caller-provided allocators where appropriate.
- Never silently assume ownership of a caller's allocator.
- Clearly document ownership of allocated return values.
- Release temporary allocations when they are no longer needed.
- Ensure cleanup happens on error paths.
- Avoid unnecessary allocations and copies.
- Ensure document and parser cleanup is correct.
- Do not introduce memory leaks, use-after-free bugs, or double frees.

Every allocation must have a clear ownership and lifetime.

### Error Handling

- Use meaningful error sets.
- Avoid silently ignoring parsing errors.
- Validate inputs where necessary.
- Handle malformed Markdown without crashing.
- Keep error behavior predictable.
- Avoid panics for ordinary invalid user input.

### API Design

Public APIs should be:

- Consistent.
- Explicit.
- Easy to understand.
- Allocator-aware.
- Stable where practical.
- Designed around Zig conventions.

Avoid adding public APIs solely for internal implementation convenience.

## Markdown Specification Requirements

Correctness is a primary project goal.

The implementation should follow the official specifications:

- [CommonMark 0.31.2](https://spec.commonmark.org/0.31.2/)
- [GitHub Flavored Markdown](https://github.github.com/gfm/)

When modifying Markdown parsing or rendering:

1. Verify the relevant specification rules.
2. Add regression tests for the behavior.
3. Test valid and invalid syntax.
4. Check interactions with neighboring syntax.
5. Preserve existing compliant behavior.
6. Avoid introducing behavior that conflicts with the specifications.

### CommonMark

CommonMark features include:

- Block structure and paragraphs.
- ATX and setext headings.
- Block quotes.
- Lists and list items.
- Indented and fenced code blocks.
- Thematic breaks.
- Link reference definitions.
- Inline emphasis and strong emphasis.
- Code spans.
- Links and images.
- Autolinks.
- Raw HTML.
- Entities and character references.
- Hard and soft line breaks.

### GitHub Flavored Markdown

GFM extensions include:

- Tables.
- Task list items.
- Strikethrough.
- Autolinks.

Keep standard CommonMark behavior separate from optional GFM extensions where the public API supports configuration.

Do not describe GitHub-specific behavior as part of the CommonMark specification.

### MDX Is Out of Scope

This project focuses on CommonMark and GFM.

MDX-specific features such as JSX components, JavaScript expressions, and ESM imports and exports are not part of the project's supported syntax.

Do not introduce MDX parsing or JavaScript execution as part of ordinary Markdown support.

## Testing Requirements

Tests are essential for parser correctness.

Every bug fix or behavior change should include appropriate tests.

### Parser Tests

Test:

- Valid Markdown.
- Invalid and malformed Markdown.
- Empty input.
- Nested structures.
- Escaped characters.
- Unicode content.
- Different line endings.
- Reference definitions.
- Nested inline formatting.
- Deeply nested block structures.
- Boundary conditions.

### Rendering Tests

Verify:

- Correct HTML output.
- Correct escaping.
- Correct element nesting.
- Correct URL handling.
- Correct handling of raw HTML according to renderer configuration.
- Correct output for CommonMark and GFM extensions.

### Memory Tests

Where applicable, test:

- Allocation failures.
- Cleanup on errors.
- Document deinitialization.
- Repeated parsing and rendering.
- Ownership of returned buffers.
- Resource-limit enforcement.

### Specification Tests

When modifying parser behavior, use the official specification examples and test suites whenever possible.

Relevant resources:

- [CommonMark Specification](https://spec.commonmark.org/0.31.2/)
- [CommonMark Reference Tests](https://github.com/commonmark/commonmark-spec)
- [GFM Specification](https://github.github.com/gfm/)
- [cmark-gfm](https://github.com/github/cmark-gfm)

Do not weaken or remove existing tests merely to make a change pass.

## Performance Considerations

Performance improvements are welcome, but correctness comes first.

- Avoid unnecessary allocations.
- Avoid unnecessary source copying.
- Prefer efficient scanning and parsing strategies.
- Avoid quadratic behavior on adversarial inputs.
- Consider deeply nested and unusually large documents.
- Preserve resource limits.
- Benchmark meaningful workloads before claiming performance improvements.

Do not introduce complicated optimizations without measurable benefits.

## Documentation

Documentation contributions should be accurate and consistent with the implementation.

The documentation website uses VitePress.

For documentation changes:

```bash
cd docs
bun install --frozen-lockfile
bun run docs:dev
```

Build the documentation:

```bash
bun run docs:build
```

Preview the production build:

```bash
bun run docs:preview
```

Documentation should:

- Explain actual implemented behavior.
- Use valid API signatures.
- Include practical examples.
- Explain allocator ownership where relevant.
- Distinguish CommonMark from GFM extensions.
- Avoid undocumented assumptions.
- Keep examples compatible with the supported Zig version.

Do not document planned or unimplemented features as available functionality.

## What Not to Contribute

Avoid contributions that:

- Introduce unnecessary third-party dependencies.
- Add MDX or JavaScript execution to the Markdown core.
- Break CommonMark or GFM compliance.
- Introduce hidden global I/O or state.
- Hide allocator ownership.
- Add unnecessary abstractions.
- Duplicate existing functionality.
- Remove tests without a justified replacement.
- Claim unsupported functionality.
- Introduce unrelated changes into a pull request.

## Commit Guidelines

Write clear, descriptive commit messages.

Examples:

```text
fix: handle nested link reference definitions
feat: add GFM table parsing
fix: escape invalid HTML output
perf: reduce inline parser allocations
test: add CommonMark delimiter regressions
docs: improve parser configuration guide
refactor: simplify block parsing
```

Keep commits focused and avoid mixing unrelated changes.

## Pull Request Process

1. Create a feature branch from the latest upstream default branch.
2. Implement your changes.
3. Add or update tests.
4. Run the relevant build and test commands.
5. Update documentation if necessary.
6. Commit your changes.
7. Push your branch to your fork.
8. Open a pull request against the upstream repository.

Example:

```bash
git checkout -b fix/parser-regression

git add .
git commit -m "fix: handle nested reference definitions"

git push origin fix/parser-regression
```

Your pull request should include:

- A clear title.
- A concise explanation of the problem or improvement.
- The implementation approach.
- Tests added or updated.
- Relevant specification references for parser changes.
- Any compatibility or API implications.

Keep pull requests focused and reasonably sized.

Maintainers may request changes before merging.

## Reporting Bugs

Report bugs through [GitHub Issues](https://github.com/muhammad-fiaz/markdown.zig/issues).

Include:

- A clear description of the problem.
- A minimal reproducible Markdown input.
- Expected output.
- Actual output.
- Zig version.
- Operating system.
- Relevant configuration or parser options.

For Markdown parsing bugs, include the relevant CommonMark or GFM specification example when possible.

## Security Issues

Please do not disclose security vulnerabilities through public issues.

Report security concerns privately through the repository's [GitHub Security Advisories](https://github.com/muhammad-fiaz/markdown.zig/security/advisories/new).

Include sufficient information to reproduce and assess the issue.

## License

By contributing to `markdown.zig`, you agree that your contributions are licensed under the project's [MIT License](https://github.com/muhammad-fiaz/markdown.zig/blob/main/LICENSE).

You retain copyright over your contributions while granting the permissions described by the MIT License.

## Thank You

Thank you for helping improve `markdown.zig`.

Every contribution that improves correctness, reliability, performance, documentation, or usability is appreciated.

**Repository:** https://github.com/muhammad-fiaz/markdown.zig

**Documentation:** https://muhammad-fiaz.github.io/markdown.zig/
