//! Predefined Markdown standards and dialect compatibility profiles.

const std = @import("std");

/// Compatibility profiles governing parser defaults and dialect rules.
pub const CompatibilityProfile = enum {
    /// Strict CommonMark 0.31.2 specification (default).
    commonmark,
    /// GitHub Flavored Markdown 0.29-gfm (tables, task lists, strikethrough, autolinks, disallowed raw HTML).
    gfm,
    /// Original Markdown.pl conventions by John Gruber.
    original,
    /// MultiMarkdown conventions (metadata, tables, footnotes, citations, definition lists, math).
    multimarkdown,
    /// Pandoc Markdown conventions (YAML metadata, attributes, divs/spans, footnotes, math, citations, sup/sub/strike).
    pandoc,
    /// PHP Markdown Extra conventions (fenced code, tables, footnotes, definition lists, abbreviations, header attrs).
    php_markdown_extra,
    /// Kramdown conventions (tables, footnotes, definition lists, abbreviations, IAL attributes, math).
    kramdown,
    /// Python-Markdown + common extensions (tables, footnotes, def lists, abbrs, admonitions, attrs, TOC).
    python_markdown,
    /// GitLab Flavored Markdown conventions (GFM + math, diagrams, footnotes, alerts).
    gitlab,
    /// Obsidian Flavored Markdown conventions (GFM + wiki-links, callouts, highlight, YAML frontmatter, math, footnotes).
    obsidian,
    /// Clean CommonMark base with no automatic dialect extensions; features enabled explicitly.
    custom,

    /// Human-readable specification or dialect name.
    pub fn displayName(self: CompatibilityProfile) []const u8 {
        return switch (self) {
            .commonmark => "CommonMark 0.31.2",
            .gfm => "GitHub Flavored Markdown 0.29-gfm",
            .original => "Original Markdown",
            .multimarkdown => "MultiMarkdown",
            .pandoc => "Pandoc Markdown",
            .php_markdown_extra => "PHP Markdown Extra",
            .kramdown => "kramdown",
            .python_markdown => "Python-Markdown",
            .gitlab => "GitLab Flavored Markdown",
            .obsidian => "Obsidian Flavored Markdown",
            .custom => "Custom",
        };
    }
};

test "CompatibilityProfile display names" {
    try std.testing.expectEqualStrings("CommonMark 0.31.2", CompatibilityProfile.commonmark.displayName());
    try std.testing.expectEqualStrings("GitHub Flavored Markdown 0.29-gfm", CompatibilityProfile.gfm.displayName());
}
