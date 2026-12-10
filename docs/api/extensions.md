---
title: Extensions API
description: API reference for ExtensionRegistry, Extension, BlockParser, InlineParser, CustomDelimiterRule, configuredExtension, and delimiterExtension.
keywords: ExtensionRegistry, Extension, BlockParser, InlineParser, delimiterExtension, configuredExtension
---

# Extensions API

## `ExtensionRegistry`

Manages registered extensions with explicit ownership.

- `ExtensionRegistry.init(allocator, .{ ... })` -> `ExtensionRegistry`
- `registry.deinit()` -> `void`
- `registry.register(extension)` -> `ExtensionError!void`
- `registry.unregister(name)` -> `bool`
- `registry.setEnabled(name, enabled)` -> `bool`
- `registry.setPriority(name, priority)` -> `bool`
- `registry.find(name)` -> `?*const Extension`
- `registry.items()` -> `[]const Extension`
- `registry.validateAll()` -> `ValidationError!ValidationReport`

## `Extension` and Parser Hooks

- `Extension`: `.name`, `.priority`, `.enabled`, `.block_parser`, `.inline_parser`, `.delimiter_rule`, `.post_process`, `.validate_config`, `.ctx`.
- `BlockParser`: `.try_start`, `.continue_block`, `.close_block`, `.phase` (`BlockHookPhase`).
- `InlineParser`: `.trigger_chars`, `.try_match`.
- `CustomDelimiterRule`: `.delimiter`, `.length`, `.kind_name`.
- Context & result types: `BlockLine`, `BlockStartResult`, `BlockContinueResult`, `InlineMatchResult`, `BlockParseContext`, `InlineParseContext`, `PostProcessContext`, `ConflictPolicy`.

## Convenience Helpers

- `delimiterExtension(name, delim_char, length, kind_name, priority)` -> `Extension`
- `configuredExtension(ConfigType, validator_fn, allocator, config_value, base)` -> `ExtensionError!Extension`
