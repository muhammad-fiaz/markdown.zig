---
title: Configuration & Validation API
description: Inline .{} configuration fields and validation functions (validateParse, validateHtml, validateSecurity, ValidationReport) in v0.0.1.
keywords: markdown config api, validateParse, validateHtml, validateSecurity, ValidationReport
---

# Configuration & Validation API

All public operations accept inline `.{ ... }` configuration literals with sensible defaults when `.{}` is passed.

## Parse Options (`.{ ... }` in `markdown.parse`)

- `.profile`: `.commonmark` (default), `.gfm`, `.original`, `.multimarkdown`, `.pandoc`, `.php_markdown_extra`, `.kramdown`, `.python_markdown`, `.gitlab`, `.obsidian`, `.custom`.
- `.core`: `.tab_width`, `.strict_commonmark`, `.validate_utf8`, `.replace_null_bytes`, `.require_atx_space`, `.allow_fenced_code`, `.allow_setext_multiline`, `.allow_paragraph_interrupt_list`, `.allow_paragraph_interrupt_blockquote`, `.allow_intraword_underscore`, `.textarea_html_block`, `.search_html_block`.
- `.gfm`: `.enabled`, `.tables`, `.task_lists`, `.strikethrough`, `.autolinks`, `.disallowed_raw_html`, `.alerts`.
- `.extensions`: `.footnotes`, `.heading_attributes`, `.custom_containers`, `.admonitions`, `.definition_lists`, `.superscript`, `.subscript`, `.highlight`, `.inserted_text`, `.emoji_shortcodes`, `.math`, `.frontmatter`, `.abbreviations`, `.citations`, `.smart_punctuation`, `.wiki_links`, `.inline_attributes`, `.directives`, `.raw_tex`, `.diagrams`, `.toc_marker`.
- `.ast`: `.track_source_positions`, `.retain_source`, `.retain_reference_definitions`, `.merge_adjacent_text`, `.extract_toc`.
- `.limits`: `.max_input_size`, `.max_ast_nodes`, `.max_nesting_depth`, `.max_extension_depth`, `.max_table_columns`, `.max_table_rows`, `.max_delimiter_stack`, `.max_reference_definitions`, `.max_output_size`, `.max_parse_steps`.
- `.diagnostics`: `.enabled`, `.max_diagnostics`, `.warn_on_duplicate_references`, `.warn_on_lossy_conversion`.
- `.registry`: `?*const ExtensionRegistry`.

## HTML Options (`.{ ... }` in `markdown.renderHtml`)

- `.xhtml`, `.heading_ids` (`.none`, `.github`, `.pandoc`, `.kramdown`, `.custom`), `.heading_id_prefix`, `.heading_id_fn`, `.heading_anchors`, `.heading_anchor_class`, `.hard_break_html`, `.soft_break_html`, `.escape_non_ascii`, `.preserve_explicit_attributes`, `.render_footnotes_section`.
- `.code_blocks`, `.tables`, `.task_lists`, `.links`, `.images`, `.math`, `.diagrams` (`.enabled`, `.figure_class`, `.container_class_prefix`, `.source_class`, `.default_aria_label`, `.include_figcaption`, `.preserve_attributes`, `.custom_renderer`, `.custom_ctx`), `.github`.
- `.security`: `.raw_html`, `.unsafe_urls`, `.gfm_disallowed_raw_html`, `.allow_relative_urls`, `.allow_protocol_relative_urls`, `.allow_data_image_urls`, `.allowed_url_schemes`.
- `.unknown_extension_policy`, `.custom_node_renderer`, `.custom_node_ctx`, `.extra_class_hook`, `.limits`, `.diagnostics`.

## Validation Functions

All validators return `ValidationError!ValidationReport` (or `ValidationReport` with `.isValid() == false` depending on call):

- `validateParse(allocator, options)`
- `validateHtml(allocator, options)`
- `validateSecurity(allocator, options)`
- `validateLimits(allocator, options)`
- `validateJson(allocator, options)`
- `validateTerminal(allocator, options)`
- `validateXml(allocator, options)`
- `validateRst(allocator, options)`
- `validateXhtml(allocator, options)`
- `validateText(allocator, options)`
- `validateMarkdown(allocator, options)`
- `validateBbcode(allocator, options)`
- `validateLatex(allocator, options)`
- `validateTypst(allocator, options)`
- `validateRegistry(allocator, registry)`
- `validateCustomConfig(allocator, ConfigType, value, validator_fn)`

### `ValidationReport`

- `report.isValid()` -> `bool`
- `report.count()` -> `usize`
- `report.firstMessage()` -> `?[]const u8`
- `report.firstPath()` -> `?[]const u8`
- `report.render(allocator)` -> `![]u8` (caller frees)
- `report.toJson(allocator)` -> `![]u8` (caller frees)
- `report.deinit()` -> `void`
