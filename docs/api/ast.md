---
title: AST & Traversal API
description: API reference for Document, Node, NodeKind, NodePayload, SourceSpan, walk, walkMut, Visitor, and extraction helpers.
keywords: Document, Node, NodeKind, NodePayload, walk, Visitor, extractHeadings, extractLinks
---

# AST & Traversal API

## `Document`

Represents a parsed Markdown document and owns all AST allocations.

- **Key fields**:
  - `root: *Node` (root node with `kind == .document`)
  - `profile`: Active dialect profile
  - `link_references`: Parsed link reference definitions
  - `footnotes`: Parsed footnote entries
  - `abbreviations`: Parsed abbreviation entries
  - `metadata`: Parsed frontmatter metadata entries
  - `toc`: Extracted table-of-contents entries
  - `diagnostics: DiagnosticList`
  - `source: ?[]const u8` (populated when `.ast.retain_source = true`)
- **Key methods**:
  - `Document.init(allocator)` -> `Document`
  - `document.deinit(allocator)` -> `void`
  - `document.nodeAllocator()` -> `std.mem.Allocator`
  - `document.createNode(kind, payload, span)` -> `!*Node`
  - `document.dupeString(s)` -> `![]const u8`
  - `document.setChildren(parent, children)` -> `!void`
  - `document.appendChild(parent, child)` -> `!void`
  - `document.findLinkReference(label)` -> `?LinkReference`
  - `document.findMetadata(key)` -> `?[]const u8`

## `Node`, `NodeKind`, and `NodePayload`

Each `Node` contains:

- `kind: NodeKind`
- `payload: NodePayload`
- `children: []*Node`
- `attributes: []Attribute`
- `span: SourceSpan`

Supporting enums and structs: `ListType`, `ListDelimiter`, `TableAlign`, `HeadingStyle`, `AlertKind`, `DiagramKind`, `FrontmatterFormat`, `MathStyle`, `RawFormat`, `Attribute`, `ExtensionNodeData`, `SourcePosition`, `SourceSpan`.

## Traversal Functions

- `walk(allocator, root, visitor, options)` -> `!void`
- `walkMut(allocator, root, visitor, options)` -> `!void`
- `Visitor` / `MutVisitor`: Typed visitor interfaces returning `WalkAction` (`.continue_walk`, `.skip_children`, `.stop`).

## Extraction Helpers

- `collectPlainText(allocator, node)` -> `![]u8` (free with `allocator.free`)
- `extractHeadings(allocator, &document)` -> `![]ExtractedHeading` (free with `freeExtractedHeadings(allocator, headings)`)
- `extractLinks(allocator, &document)` -> `![]ExtractedLink` (free with `freeExtractedLinks(allocator, links)`)
- `extractImages(allocator, &document)` -> `![]ExtractedImage` (free with `freeExtractedImages(allocator, images)`)
- `extractDiagrams(allocator, &document)` -> `![]ExtractedDiagram` (free with `freeExtractedDiagrams(allocator, diagrams)`)
- `countNodes(allocator, root)` -> `!usize`
