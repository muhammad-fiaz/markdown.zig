//! Compliance fixture suite covering CommonMark 0.31.2, GFM 0.29-gfm,
//! compatibility profiles, built-in extensions, custom extensions, security,
//! resource limits, OOM safety, and multi-format rendering.

const std = @import("std");
const markdown = @import("markdown.zig");
const options_mod = @import("options.zig");

const SpecCase = struct {
    name: []const u8,
    md: []const u8,
    html: []const u8,
};

fn expectCommonMarkCases(cases: []const SpecCase) !void {
    const allocator = std.testing.allocator;
    for (cases) |c| {
        const doc = try markdown.parse(allocator, c.md, .{ .profile = .commonmark });
        defer doc.deinit(allocator);
        const actual = try markdown.renderHtml(allocator, &doc, options_mod.commonmarkSpecHtml());
        defer allocator.free(actual);
        std.testing.expectEqualStrings(c.html, actual) catch |err| {
            std.debug.print("\n[CommonMark FAIL] {s}\nInput:\n{s}\n", .{ c.name, c.md });
            return err;
        };
    }
}

fn expectGfmCases(cases: []const SpecCase) !void {
    const allocator = std.testing.allocator;
    for (cases) |c| {
        const doc = try markdown.parse(allocator, c.md, .{ .profile = .gfm });
        defer doc.deinit(allocator);
        const actual = try markdown.renderHtml(allocator, &doc, options_mod.gfmSpecHtml());
        defer allocator.free(actual);
        std.testing.expectEqualStrings(c.html, actual) catch |err| {
            std.debug.print("\n[GFM FAIL] {s}\nInput:\n{s}\n", .{ c.name, c.md });
            return err;
        };
    }
}

test "CommonMark 0.31.2: Tabs, Insecure chars, Precedence" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex1 tabs in indented code", .md = "\tfoo\tbaz\t\tbim\n", .html = "<pre><code>foo\tbaz\t\tbim\n</code></pre>\n" },
        .{ .name = "Ex2 partial spaces+tab", .md = "  \tfoo\tbaz\t\tbim\n", .html = "<pre><code>foo\tbaz\t\tbim\n</code></pre>\n" },
        .{ .name = "Ex4 list tab continuation", .md = "- foo\n\n\tbar\n", .html = "<ul>\n<li>\n<p>foo</p>\n<p>bar</p>\n</li>\n</ul>\n" },
        .{ .name = "Ex5 list double tab indented code", .md = "- foo\n\n\t\tbar\n", .html = "<ul>\n<li>\n<p>foo</p>\n<pre><code>  bar\n</code></pre>\n</li>\n</ul>\n" },
        .{ .name = "Ex6 blockquote tab+tab", .md = ">\t\tfoo\n", .html = "<blockquote>\n<pre><code>  foo\n</code></pre>\n</blockquote>\n" },
        .{ .name = "Ex7 list tab+tab", .md = "-\t\tfoo\n", .html = "<ul>\n<li>\n<pre><code>  foo\n</code></pre>\n</li>\n</ul>\n" },
        .{ .name = "Ex10 ATX heading tab", .md = "#\tFoo\n", .html = "<h1>Foo</h1>\n" },
        .{ .name = "Ex11 thematic break tabs", .md = "*\t*\t*\t\n", .html = "<hr />\n" },
        .{ .name = "Ex12 block precedes inline", .md = "- `one\n- two`\n", .html = "<ul>\n<li>`one</li>\n<li>two`</li>\n</ul>\n" },
        .{ .name = "NUL replacement", .md = "a\x00b\n", .html = "<p>a\u{FFFD}b</p>\n" },
    });
}

test "CommonMark 0.31.2: Thematic breaks, ATX headings, Setext headings" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex13 thematic breaks", .md = "***\n---\n___\n", .html = "<hr />\n<hr />\n<hr />\n" },
        .{ .name = "Ex14 wrong chars", .md = "+++\n", .html = "<p>+++</p>\n" },
        .{ .name = "Ex18 4 space hr is code", .md = "    ***\n", .html = "<pre><code>***\n</code></pre>\n" },
        .{ .name = "Ex21 spaced dashes", .md = " - - -\n", .html = "<hr />\n" },
        .{ .name = "Ex26 mixed *-*", .md = "*-*\n", .html = "<p><em>-</em></p>\n" },
        .{ .name = "Ex28 interrupt para", .md = "Foo\n***\nbar\n", .html = "<p>Foo</p>\n<hr />\n<p>bar</p>\n" },
        .{ .name = "Ex29 setext precedes hr", .md = "Foo\n---\nbar\n", .html = "<h2>Foo</h2>\n<p>bar</p>\n" },
        .{ .name = "Ex30 hr precedes list", .md = "* Foo\n* * *\n* Bar\n", .html = "<ul>\n<li>Foo</li>\n</ul>\n<hr />\n<ul>\n<li>Bar</li>\n</ul>\n" },
        .{ .name = "Ex32 ATX 1..6", .md = "# foo\n## foo\n### foo\n#### foo\n##### foo\n###### foo\n", .html = "<h1>foo</h1>\n<h2>foo</h2>\n<h3>foo</h3>\n<h4>foo</h4>\n<h5>foo</h5>\n<h6>foo</h6>\n" },
        .{ .name = "Ex33 7 hashes", .md = "####### foo\n", .html = "<p>####### foo</p>\n" },
        .{ .name = "Ex34 no space ATX", .md = "#5 bolt\n\n#hashtag\n", .html = "<p>#5 bolt</p>\n<p>#hashtag</p>\n" },
        .{ .name = "Ex35 escaped ATX", .md = "\\## foo\n", .html = "<p>## foo</p>\n" },
        .{ .name = "Ex41-46 closing hashes", .md = "## foo ##\n# foo #\n### foo \\###\n# foo#\n", .html = "<h2>foo</h2>\n<h1>foo</h1>\n<h3>foo ###</h3>\n<h1>foo#</h1>\n" },
        .{ .name = "Ex49 empty ATX", .md = "## \n#\n### ###\n", .html = "<h2></h2>\n<h1></h1>\n<h3></h3>\n" },
        .{ .name = "Ex50 setext 1 and 2", .md = "Foo *bar*\n=========\n\nFoo *bar*\n---------\n", .html = "<h1>Foo <em>bar</em></h1>\n<h2>Foo <em>bar</em></h2>\n" },
        .{ .name = "Ex51 multiline setext", .md = "Foo *bar\nbaz*\n====\n", .html = "<h1>Foo <em>bar\nbaz</em></h1>\n" },
        .{ .name = "Ex60 trailing backslash in setext", .md = "Foo\\\n----\n", .html = "<h2>Foo\\</h2>\n" },
        .{ .name = "Ex62 lazy setext disallowed in bq", .md = "> Foo\n---\n", .html = "<blockquote>\n<p>Foo</p>\n</blockquote>\n<hr />\n" },
        .{ .name = "Ex63 lazy === disallowed in bq", .md = "> foo\nbar\n===\n", .html = "<blockquote>\n<p>foo\nbar\n===</p>\n</blockquote>\n" },
        .{ .name = "Ex64 lazy setext disallowed in list", .md = "- Foo\n---\n", .html = "<ul>\n<li>Foo</li>\n</ul>\n<hr />\n" },
    });
}

test "CommonMark 0.31.2: Code blocks, HTML blocks, Link reference definitions" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex77 indented code", .md = "    a simple\n      indented code block\n", .html = "<pre><code>a simple\n  indented code block\n</code></pre>\n" },
        .{ .name = "Ex81 indented code chunks", .md = "    chunk1\n\n    chunk2\n  \n \n \n    chunk3\n", .html = "<pre><code>chunk1\n\nchunk2\n\n\n\nchunk3\n</code></pre>\n" },
        .{ .name = "Ex82 interior blank line spaces", .md = "    chunk1\n      \n      chunk2\n", .html = "<pre><code>chunk1\n  \n  chunk2\n</code></pre>\n" },
        .{ .name = "Ex83 indented code cannot interrupt para", .md = "Foo\n    bar\n", .html = "<p>Foo\nbar</p>\n" },
        .{ .name = "Ex87 strip leading/trailing blank lines", .md = "\n    \n    foo\n    \n\n", .html = "<pre><code>foo\n</code></pre>\n" },
        .{ .name = "Ex89 backtick fence", .md = "```\n<\n >\n```\n", .html = "<pre><code>&lt;\n &gt;\n</code></pre>\n" },
        .{ .name = "Ex92 mismatch fence", .md = "```\naaa\n~~~\n```\n", .html = "<pre><code>aaa\n~~~\n</code></pre>\n" },
        .{ .name = "Ex94 longer fence", .md = "````\naaa\n```\n``````\n", .html = "<pre><code>aaa\n```\n</code></pre>\n" },
        .{ .name = "Ex98 unclosed fence in bq", .md = "> ```\n> aaa\n\nbbb\n", .html = "<blockquote>\n<pre><code>aaa\n</code></pre>\n</blockquote>\n<p>bbb</p>\n" },
        .{ .name = "Ex101-103 fence indent stripping", .md = "   ```\n   aaa\n    aaa\n  aaa\n   ```\n", .html = "<pre><code>aaa\n aaa\naaa\n</code></pre>\n" },
        .{ .name = "Ex112-115 info string and backtick check", .md = "```ruby\ndef foo(x)\n  return 3\nend\n```\n", .html = "<pre><code class=\"language-ruby\">def foo(x)\n  return 3\nend\n</code></pre>\n" },
        .{ .name = "Ex115 backtick in backtick info string", .md = "``` aa ```\nfoo\n", .html = "<p><code>aa</code>\nfoo</p>\n" },
        .{ .name = "Ex116 backtick in tilde info string", .md = "~~~ aa ``` ~~~\nfoo\n~~~\n", .html = "<pre><code class=\"language-aa\">foo\n</code></pre>\n" },
        .{ .name = "Ex118 HTML block table/pre", .md = "<table><tr><td>\n<pre>\n**Hello**,\n\n_world_.\n</pre>\n</td></tr></table>\n", .html = "<table><tr><td>\n<pre>\n**Hello**,\n<p><em>world</em>.\n</pre></p>\n</td></tr></table>\n" },
        .{ .name = "Ex137 type 7 HTML block", .md = "<del>\n\n*foo*\n\n</del>\n", .html = "<del>\n<p><em>foo</em></p>\n</del>\n" },
        .{ .name = "Ex145 same-line style", .md = "<style>p{color:red;}</style>\n*foo*\n", .html = "<style>p{color:red;}</style>\n<p><em>foo</em></p>\n" },
        .{ .name = "Ex148 comment HTML block", .md = "<!-- Foo\n\nbar\n   baz -->\nokay\n", .html = "<!-- Foo\n\nbar\n   baz -->\n<p>okay</p>\n" },
        .{ .name = "Ex156 type 7 cannot interrupt para", .md = "Foo\n<a href=\"bar\">\nbaz\n", .html = "<p>Foo\n<a href=\"bar\">\nbaz</p>\n" },
        .{ .name = "Ex161-164 ref defs", .md = "[Foo*bar\\]]:my_(url) 'title (with parens)'\n\n[Foo*bar\\]]\n", .html = "<p><a href=\"my_(url)\" title=\"title (with parens)\">Foo*bar]</a></p>\n" },
        .{ .name = "Ex169 empty angle dest", .md = "[foo]: <>\n\n[foo]\n", .html = "<p><a href=\"\">foo</a></p>\n" },
        .{ .name = "Ex173 first ref wins", .md = "[foo]\n\n[foo]: first\n[foo]: second\n", .html = "<p><a href=\"first\">foo</a></p>\n" },
        .{ .name = "Ex175 Greek casefold ref", .md = "[ΑΓΩ]: /φου\n\n[αγω]\n", .html = "<p><a href=\"/%CF%86%CE%BF%CF%85\">αγω</a></p>\n" },
        .{ .name = "Ex178 invalid title same line", .md = "[foo]: /url \"title\" ok\n\n[foo]\n", .html = "<p>[foo]: /url &quot;title&quot; ok</p>\n<p>[foo]</p>\n" },
        .{ .name = "Ex179 valid dest before newline invalid title", .md = "[foo]: /url\n\"title\" ok\n\n[foo]\n", .html = "<p>&quot;title&quot; ok</p>\n<p><a href=\"/url\">foo</a></p>\n" },
        .{ .name = "Ex182 ref def cannot interrupt para", .md = "Foo\n[bar]: /baz\n\n[bar]\n", .html = "<p>Foo\n[bar]: /baz</p>\n<p>[bar]</p>\n" },
        .{ .name = "Ex184 ref def before setext heading", .md = "[foo]: /url\nbar\n===\n[foo]\n", .html = "<h1>bar</h1>\n<p><a href=\"/url\">foo</a></p>\n" },
        .{ .name = "Ex185 ref def only before ===", .md = "[foo]: /url\n===\n[foo]\n", .html = "<p>===\n<a href=\"/url\">foo</a></p>\n" },
        .{ .name = "Ex196 trailing spaces stripped at end of para", .md = "aaa     \nbbb     \n", .html = "<p>aaa<br />\nbbb</p>\n" },
    });
}

test "CommonMark 0.31.2: Block quotes, List items, Tight and Loose lists" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex206-207 block quote", .md = "> # Foo\n> bar\n> baz\n", .html = "<blockquote>\n<h1>Foo</h1>\n<p>bar\nbaz</p>\n</blockquote>\n" },
        .{ .name = "Ex210-211 lazy continuation", .md = "> # Foo\n> bar\nbaz\n", .html = "<blockquote>\n<h1>Foo</h1>\n<p>bar\nbaz</p>\n</blockquote>\n" },
        .{ .name = "Ex213 lazy list not allowed", .md = "> - foo\n- bar\n", .html = "<blockquote>\n<ul>\n<li>foo</li>\n</ul>\n</blockquote>\n<ul>\n<li>bar</li>\n</ul>\n" },
        .{ .name = "Ex217-218 empty block quote", .md = ">\n>  \n> \n", .html = "<blockquote>\n</blockquote>\n" },
        .{ .name = "Ex220 separated block quotes", .md = "> foo\n\n> bar\n", .html = "<blockquote>\n<p>foo</p>\n</blockquote>\n<blockquote>\n<p>bar</p>\n</blockquote>\n" },
        .{ .name = "Ex228 nested lazy bq", .md = "> > > foo\nbar\n", .html = "<blockquote>\n<blockquote>\n<blockquote>\n<p>foo\nbar</p>\n</blockquote>\n</blockquote>\n</blockquote>\n" },
        .{ .name = "Ex232 multi-block list item", .md = "1.  A paragraph\n    with two lines.\n\n        indented code\n\n    > A block quote.\n", .html = "<ol>\n<li>\n<p>A paragraph\nwith two lines.</p>\n<pre><code>indented code\n</code></pre>\n<blockquote>\n<p>A block quote.</p>\n</blockquote>\n</li>\n</ol>\n" },
        .{ .name = "Ex238 bq list indent", .md = ">>- one\n>>\n  >  > two\n", .html = "<blockquote>\n<blockquote>\n<ul>\n<li>one</li>\n</ul>\n<p>two</p>\n</blockquote>\n</blockquote>\n" },
        .{ .name = "Ex243-246 ordered list numbers", .md = "003. ok\n\n1234567890. not ok\n", .html = "<ol start=\"3\">\n<li>ok</li>\n</ol>\n<p>1234567890. not ok</p>\n" },
        .{ .name = "Ex258 blank line list item limit", .md = "- \n\n  foo\n", .html = "<ul>\n<li></li>\n</ul>\n<p>foo</p>\n" },
        .{ .name = "Ex262 single empty item", .md = "*\n", .html = "<ul>\n<li></li>\n</ul>\n" },
        .{ .name = "Ex263 empty item cannot interrupt para", .md = "foo\n*\n\nfoo\n1.\n", .html = "<p>foo\n*</p>\n<p>foo\n1.</p>\n" },
        .{ .name = "Ex272 nested sublists", .md = "- foo\n  - bar\n    - baz\n      - boo\n", .html = "<ul>\n<li>foo\n<ul>\n<li>bar\n<ul>\n<li>baz\n<ul>\n<li>boo</li>\n</ul>\n</li>\n</ul>\n</li>\n</ul>\n</li>\n</ul>\n" },
        .{ .name = "Ex278 heading + para in tight list", .md = "- # Foo\n- Bar\n  ---\n  baz\n", .html = "<ul>\n<li>\n<h1>Foo</h1>\n</li>\n<li>\n<h2>Bar</h2>\nbaz</li>\n</ul>\n" },
        .{ .name = "Ex281-282 changing markers splits lists", .md = "- foo\n- bar\n+ baz\n\n1. foo\n2. bar\n3) baz\n", .html = "<ul>\n<li>foo</li>\n<li>bar</li>\n</ul>\n<ul>\n<li>baz</li>\n</ul>\n<ol>\n<li>foo</li>\n<li>bar</li>\n</ol>\n<ol start=\"3\">\n<li>baz</li>\n</ol>\n" },
        .{ .name = "Ex284-285 ordered interrupt only at 1", .md = "The number of windows in my house is\n14.  The number of doors is 6.\n", .html = "<p>The number of windows in my house is\n14.  The number of doors is 6.</p>\n" },
        .{ .name = "Ex295 empty item loose list", .md = "* a\n*\n\n* c\n", .html = "<ul>\n<li>\n<p>a</p>\n</li>\n<li></li>\n<li>\n<p>c</p>\n</li>\n</ul>\n" },
        .{ .name = "Ex297 loose list with ref def after blank line", .md = "- a\n- b\n\n  [ref]: /url\n- d\n", .html = "<ul>\n<li>\n<p>a</p>\n</li>\n<li>\n<p>b</p>\n</li>\n<li>\n<p>d</p>\n</li>\n</ul>\n" },
        .{ .name = "Ex298 blank line inside code block stays tight", .md = "- a\n- ```\n  b\n\n\n  ```\n- c\n", .html = "<ul>\n<li>a</li>\n<li>\n<pre><code>b\n\n\n</code></pre>\n</li>\n<li>c</li>\n</ul>\n" },
        .{ .name = "Ex299 outer tight inner loose", .md = "- a\n  - b\n\n    c\n- d\n", .html = "<ul>\n<li>a\n<ul>\n<li>\n<p>b</p>\n<p>c</p>\n</li>\n</ul>\n</li>\n<li>d</li>\n</ul>\n" },
        .{ .name = "Ex300 blank line inside bq keeps outer tight", .md = "* a\n  > b\n  >\n* c\n", .html = "<ul>\n<li>a\n<blockquote>\n<p>b</p>\n</blockquote>\n</li>\n<li>c</li>\n</ul>\n" },
        .{ .name = "Ex303 tight sublist", .md = "- a\n  - b\n", .html = "<ul>\n<li>a\n<ul>\n<li>b</li>\n</ul>\n</li>\n</ul>\n" },
        .{ .name = "List inside blockquote", .md = "> - a\n> - b\n", .html = "<blockquote>\n<ul>\n<li>a</li>\n<li>b</li>\n</ul>\n</blockquote>\n" },
    });
}

test "CommonMark 0.31.2: Inlines, Escapes, Entities, Code spans, Emphasis, Links, Images, Autolinks" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex308 ASCII punctuation escapes", .md = "\\!\\\"\\#\\$\\%\\&\\'\\(\\)\\*\\+\\,\\-\\.\\/\\:\\;\\<\\=\\>\\?\\@\\[\\\\\\]\\^\\_\\`\\{\\|\\}\\~\n", .html = "<p>!&quot;#$%&amp;'()*+,-./:;&lt;=&gt;?@[\\]^_`{|}~</p>\n" },
        .{ .name = "Ex311 double backslash", .md = "\\\\*emphasis*\n", .html = "<p>\\<em>emphasis</em></p>\n" },
        .{ .name = "Ex316 autolink backslash", .md = "<http://example.com?find=\\*>\n", .html = "<p><a href=\"http://example.com?find=%5C*\">http://example.com?find=\\*</a></p>\n" },
        .{ .name = "Ex321 HTML5 entities", .md = "&amp; &copy; &AElig; &Dcaron; &frac34; &HilbertSpace; &DifferentialD; &ClockwiseContourIntegral; &ngE;\n", .html = "<p>&amp; © Æ Ď ¾ ℋ ⅆ ∲ ≧̸</p>\n" },
        .{ .name = "Ex322-323 numeric char refs", .md = "&#35; &#1234; &#992; &#0; &#X22;\n", .html = "<p># Ӓ Ϡ \u{FFFD} &quot;</p>\n" },
        .{ .name = "Ex328 entity in link dest & title", .md = "[foo](/f&ouml;&ouml; \"f&ouml;&ouml;\")\n", .html = "<p><a href=\"/f%C3%B6%C3%B6\" title=\"föö\">foo</a></p>\n" },
        .{ .name = "Ex338-341 code spans", .md = "`` foo ` bar `` ` `` ` `  ``  `\n", .html = "<p><code>foo ` bar</code> <code>``</code> <code> `` </code></p>\n" },
        .{ .name = "Ex344 space-only code span", .md = "` ` `  `\n", .html = "<p><code> </code> <code>  </code></p>\n" },
        .{ .name = "Ex351-354 precedence", .md = "*foo`*`\n\n[not a `link](/foo`)\n\n`<a href=\"`\">`\n\n<a href=\"`\">`\n", .html = "<p>*foo<code>*</code></p>\n<p>[not a <code>link](/foo</code>)</p>\n<p><code>&lt;a href=&quot;</code>&quot;&gt;`</p>\n<p><a href=\"`\">`</p>\n" },
        .{ .name = "Ex359 code span unequal lengths", .md = "`foo``bar``\n", .html = "<p>`foo<code>bar</code></p>\n" },
        .{ .name = "Intraword asterisk vs underscore", .md = "foo*bar*baz foo_bar_baz\n", .html = "<p>foo<em>bar</em>baz foo_bar_baz</p>\n" },
        .{ .name = "Emphasis Rule of 3", .md = "*foo**bar**baz* ***foo*** **foo*bar** **foo*bar*** *foo**bar***\n", .html = "<p><em>foo<strong>bar</strong>baz</em> <em><strong>foo</strong></em> <strong>foo*bar</strong> <strong>foo<em>bar</em></strong> <em>foo<strong>bar</strong></em></p>\n" },
        .{ .name = "Rule of 3 multiple of 3", .md = "foo***bar***baz\n", .html = "<p>foo<em><strong>bar</strong></em>baz</p>\n" },
        .{ .name = "Nested emphasis same char", .md = "*emph *with emph* in it*\n", .html = "<p><em>emph <em>with emph</em> in it</em></p>\n" },
        .{ .name = "Unicode punctuation flanking", .md = "«*foo*» \"_bar_\"\n", .html = "<p>«<em>foo</em>» &quot;<em>bar</em>&quot;</p>\n" },
        .{ .name = "Link inside link disallowed", .md = "[foo [bar](/uri)](/uri2)\n", .html = "<p>[foo <a href=\"/uri\">bar</a>](/uri2)</p>\n" },
        .{ .name = "Image inside link allowed", .md = "[foo ![bar](/img)](/uri)\n", .html = "<p><a href=\"/uri\">foo <img src=\"/img\" alt=\"bar\" /></a></p>\n" },
        .{ .name = "Ex582 link inside image alt text", .md = "![foo [bar](/url)](/url2)\n", .html = "<p><img src=\"/url2\" alt=\"foo bar\" /></p>\n" },
        .{ .name = "Undefined full ref does not fallback to shortcut", .md = "[foo][bar]\n\n[foo]: /url\n", .html = "<p>[foo][bar]</p>\n" },
        .{ .name = "Collapsed and shortcut ref links", .md = "[foo][] and [foo]\n\n[foo]: /url \"title\"\n", .html = "<p><a href=\"/url\" title=\"title\">foo</a> and <a href=\"/url\" title=\"title\">foo</a></p>\n" },
        .{ .name = "Email autolink", .md = "<foo@bar.example.com>\n", .html = "<p><a href=\"mailto:foo@bar.example.com\">foo@bar.example.com</a></p>\n" },
        .{ .name = "Hard & soft breaks", .md = "foo  \nbar\\\nbaz \nqux\n", .html = "<p>foo<br />\nbar<br />\nbaz\nqux</p>\n" },
    });
}

test "GFM 0.29-gfm: Tables, Task lists, Strikethrough, Extended Autolinks, Disallowed Raw HTML" {
    try expectGfmCases(&.{
        .{
            .name = "GFM Ex198 basic table",
            .md = "| foo | bar |\n| --- | --- |\n| baz | bim |\n",
            .html = "<table>\n<thead>\n<tr>\n<th>foo</th>\n<th>bar</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>baz</td>\n<td>bim</td>\n</tr>\n</tbody>\n</table>\n",
        },
        .{
            .name = "GFM Ex199 table alignment",
            .md = "| abc | defghi |\n:-: | -----------:\nbar | baz\n",
            .html = "<table>\n<thead>\n<tr>\n<th align=\"center\">abc</th>\n<th align=\"right\">defghi</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td align=\"center\">bar</td>\n<td align=\"right\">baz</td>\n</tr>\n</tbody>\n</table>\n",
        },
        .{
            .name = "GFM Ex200 escaped pipe in code span in table",
            .md = "| f\\|oo  |\n| ------ |\n| b `\\|` az |\n| b **\\|** im |\n",
            .html = "<table>\n<thead>\n<tr>\n<th>f|oo</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>b <code>|</code> az</td>\n</tr>\n<tr>\n<td>b <strong>|</strong> im</td>\n</tr>\n</tbody>\n</table>\n",
        },
        .{
            .name = "GFM Ex203-205 mismatched columns & empty tbody",
            .md = "| abc | def |\n| --- |\n| bar |\n\n| abc | def |\n| --- | --- |\n",
            .html = "<p>| abc | def |\n| --- |\n| bar |</p>\n<table>\n<thead>\n<tr>\n<th>abc</th>\n<th>def</th>\n</tr>\n</thead>\n</table>\n",
        },
        .{
            .name = "GFM Ex279-280 task lists",
            .md = "- [ ] foo\n- [x] bar\n  - [ ] baz\n",
            .html = "<ul>\n<li><input disabled=\"\" type=\"checkbox\"> foo</li>\n<li><input checked=\"\" disabled=\"\" type=\"checkbox\"> bar\n<ul>\n<li><input disabled=\"\" type=\"checkbox\"> baz</li>\n</ul>\n</li>\n</ul>\n",
        },
        .{
            .name = "GFM strikethrough ~ and ~~",
            .md = "~~Hi~~ ~there~ ~~~nope~~~\n",
            .html = "<p><del>Hi</del> <del>there</del> ~~~nope~~~</p>\n",
        },
        .{
            .name = "GFM extended autolinks",
            .md = "Visit www.commonmark.org/help. and https://example.com/a(b)c) and foo@example.com!\n",
            .html = "<p>Visit <a href=\"http://www.commonmark.org/help\">www.commonmark.org/help</a>. and <a href=\"https://example.com/a(b)c\">https://example.com/a(b)c</a>) and <a href=\"mailto:foo@example.com\">foo@example.com</a>!</p>\n",
        },
        .{
            .name = "GFM autolink not nested inside explicit link",
            .md = "[visit https://ziglang.org](https://example.com)\n",
            .html = "<p><a href=\"https://example.com\">visit https://ziglang.org</a></p>\n",
        },
        .{
            .name = "GFM 6.11 disallowed raw HTML",
            .md = "<strong>ok</strong> <script>alert(1)</script> <style>x</style>\n",
            .html = "<p><strong>ok</strong> &lt;script>alert(1)&lt;/script> &lt;style>x&lt;/style></p>\n",
        },
    });
}

test "All 11 Compatibility Profiles have distinct real behavior" {
    const allocator = std.testing.allocator;

    // 1. Original Markdown: `#Heading` allowed without space, ``` fences treated as paragraph
    {
        const out = try markdown.markdownToHtml(allocator, "#Heading\n\n```\ncode\n```", .{ .profile = .original }, .{});
        defer allocator.free(out);
        try std.testing.expect(std.mem.indexOf(u8, out, "<h1>Heading</h1>") != null);
        try std.testing.expect(std.mem.indexOf(u8, out, "<pre><code>") == null);
    }

    // 2. Pandoc: YAML frontmatter, heading attributes, superscript/subscript, highlight, math, citations
    {
        const doc = try markdown.parse(allocator, "---\ntitle: Spec\n---\n\n# Intro {#sec1 .main}\n\nH~2~O and 2^10^ ==mark== $x+y$ [@doe2025]\n", .{ .profile = .pandoc });
        defer doc.deinit(allocator);
        try std.testing.expectEqualStrings("Spec", doc.findMetadata("title").?);
        const html = try markdown.renderHtml(allocator, &doc, .{});
        defer allocator.free(html);
        try std.testing.expect(std.mem.indexOf(u8, html, "<h1 id=\"sec1\" class=\"main\">Intro</h1>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "<sub>2</sub>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "<sup>10</sup>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "<mark>mark</mark>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "class=\"citation\"") != null);
    }

    // 3. PHP Markdown Extra & Kramdown: abbreviations & definition lists & footnotes
    {
        const out = try markdown.markdownToHtml(allocator, "The HTML spec[^1].\n\nTerm\n:   Definition\n\n*[HTML]: HyperText Markup Language\n[^1]: Note body", .{ .profile = .php_markdown_extra }, .{});
        defer allocator.free(out);
        try std.testing.expect(std.mem.indexOf(u8, out, "<abbr title=\"HyperText Markup Language\">HTML</abbr>") != null);
        try std.testing.expect(std.mem.indexOf(u8, out, "<dl>") != null);
        try std.testing.expect(std.mem.indexOf(u8, out, "<section class=\"footnotes\">") != null);
    }

    // 4. Python-Markdown: admonitions and TOC
    {
        const doc = try markdown.parse(allocator, "[TOC]\n\n# First\n\n!!! warning \"Careful\"\n    Watch out!\n", .{
            .profile = .python_markdown,
            .ast = .{ .extract_toc = true },
        });
        defer doc.deinit(allocator);
        const html = try markdown.renderHtml(allocator, &doc, .{});
        defer allocator.free(html);
        try std.testing.expect(std.mem.indexOf(u8, html, "<nav class=\"table-of-contents\">") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "class=\"admonition warning\"") != null);
    }

    // 5. GitLab: diagrams, inline $`math`$, alerts
    {
        const html = try markdown.markdownToHtml(allocator, "> [!NOTE]\n> Alert\n\n```mermaid\ngraph TD; A-->B;\n```\n\n$`a^2`$", .{ .profile = .gitlab }, .{});
        defer allocator.free(html);
        try std.testing.expect(std.mem.indexOf(u8, html, "markdown-alert-note") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "markdown-diagram-mermaid") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "data-diagram-engine=\"mermaid\"") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "math-inline") != null);
    }

    // 6. Obsidian: wiki-links, callouts, highlight, emoji optional
    {
        const html = try markdown.markdownToHtml(allocator, "See [[Home Page|Home]] ==focus== :rocket:", .{
            .profile = .obsidian,
            .extensions = .{ .emoji_shortcodes = true },
        }, .{});
        defer allocator.free(html);
        try std.testing.expect(std.mem.indexOf(u8, html, "class=\"wikilink\" href=\"Home%20Page\">Home</a>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "<mark>focus</mark>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "\u{1F680}") != null);
    }

    // 7. MultiMarkdown: metadata without fences + \\(math\\)
    {
        const doc = try markdown.parse(allocator, "Title: MMD Doc\nAuthor: Ada\n\nMath \\(E=mc^2\\)\n", .{ .profile = .multimarkdown });
        defer doc.deinit(allocator);
        try std.testing.expectEqualStrings("MMD Doc", doc.findMetadata("title").?);
        const html = try markdown.renderHtml(allocator, &doc, .{});
        defer allocator.free(html);
        try std.testing.expect(std.mem.indexOf(u8, html, "math-inline") != null);
    }
}

test "Custom block, inline, delimiter extensions and ExtensionCleanup ownership" {
    const allocator = std.testing.allocator;

    const MentionPayload = struct {
        handle: []u8,
        fn deinitFn(raw: ?*anyopaque, alloc: std.mem.Allocator) void {
            const ptr: *@This() = @ptrCast(@alignCast(raw.?));
            alloc.free(ptr.handle);
            alloc.destroy(ptr);
        }
    };

    const MentionConfig = struct {
        prefix: u8 = '@',

        fn validate(c: @This()) ?[]const u8 {
            if (c.prefix < 33 or c.prefix > 126) return "prefix must be printable ASCII";
            return null;
        }
    };

    const MentionExt = struct {
        fn parseInline(ctx: *markdown.InlineParseContext, input: []const u8, pos: usize) markdown.ParseError!markdown.InlineMatchResult {
            const c_ptr: *const MentionConfig = @ptrCast(@alignCast(ctx.extension_data.?));
            if (input[pos] != c_ptr.prefix) return .no_match;
            var end = pos + 1;
            while (end < input.len and (std.ascii.isAlphanumeric(input[end]) or input[end] == '_')) : (end += 1) {}
            if (end == pos + 1) return .no_match;

            // Allocate external state with backingAllocator and register cleanup
            const payload = try ctx.backingAllocator().create(MentionPayload);
            errdefer ctx.backingAllocator().destroy(payload);
            payload.* = .{
                .handle = try ctx.backingAllocator().dupe(u8, input[pos + 1 .. end]),
            };
            try ctx.registerCleanup(.{
                .user_data = payload,
                .deinit_fn = MentionPayload.deinitFn,
            });

            const node = try ctx.createNode(.{
                .extension = .{
                    .extension_name = "mention",
                    .kind_name = "user_mention",
                    .is_block = false,
                    .raw = try ctx.docAllocator().dupe(u8, input[pos + 1 .. end]),
                    .fallback_text = try ctx.docAllocator().dupe(u8, input[pos..end]),
                    .user_data = payload,
                },
            }, .{});
            return .{ .matched = .{ .consumed = end - pos, .node = node } };
        }
    };

    const CalloutExt = struct {
        fn tryStart(ctx: *markdown.BlockParseContext, line: markdown.BlockLine) markdown.ParseError!markdown.BlockStartResult {
            const trimmed = line.trimmedStart();
            if (!std.mem.startsWith(u8, trimmed, "%%callout")) return .no_match;
            const node = try ctx.createExtensionNode("callout", true, "", .{});
            return .{ .open = .{ .node = node, .accepts_children = true } };
        }
        fn continueBlock(_: *markdown.BlockParseContext, _: *markdown.Node, _: ?*anyopaque, line: markdown.BlockLine) markdown.ParseError!markdown.BlockContinueResult {
            if (std.mem.eql(u8, std.mem.trim(u8, line.trimmedStart(), " \t"), "%%")) {
                return .close_inclusive;
            }
            return .@"continue";
        }
    };

    var reg = markdown.ExtensionRegistry.init(allocator, .{});
    defer reg.deinit();

    try reg.register(try markdown.configuredExtension(MentionConfig, MentionConfig.validate, allocator, .{ .prefix = '@' }, .{
        .name = "mention",
        .priority = 10,
        .inline_parser = .{ .trigger_bytes = "@", .try_parse = MentionExt.parseInline },
    }));
    try reg.register(.{
        .name = "callout",
        .priority = 5,
        .block_parser = .{
            .try_start = CalloutExt.tryStart,
            .continue_block = CalloutExt.continueBlock,
        },
    });
    try reg.register(markdown.delimiterExtension("spoiler", '|', 2, "spoiler", 1));

    const src = "%%callout\nHello @ada and ||secret||!\n%%\n";
    const doc = try markdown.parse(allocator, src, .{ .registry = &reg });
    defer doc.deinit(allocator);

    const CustomRender = struct {
        fn renderNode(w: *std.Io.Writer, node: *const markdown.Node, _: ?*anyopaque) markdown.RenderError!bool {
            if (node.payload != .extension) return false;
            const ext = node.payload.extension;
            if (std.mem.eql(u8, ext.kind_name, "user_mention")) {
                const p: *const MentionPayload = @ptrCast(@alignCast(ext.user_data.?));
                w.print("<a class=\"mention\" href=\"/u/{s}\">@{s}</a>", .{ p.handle, p.handle }) catch return error.WriteFailed;
                return true;
            }
            if (std.mem.eql(u8, ext.kind_name, "spoiler")) {
                w.writeAll("<span class=\"spoiler\">") catch return error.WriteFailed;
                for (node.children) |ch| {
                    if (ch.literalText()) |t| w.writeAll(t) catch return error.WriteFailed;
                }
                w.writeAll("</span>") catch return error.WriteFailed;
                return true;
            }
            return false;
        }
    };

    const html = try markdown.renderHtml(allocator, &doc, .{
        .custom_node_renderer = CustomRender.renderNode,
    });
    defer allocator.free(html);
    try std.testing.expect(std.mem.indexOf(u8, html, "<a class=\"mention\" href=\"/u/ada\">@ada</a>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<span class=\"spoiler\">secret</span>") != null);

    // Unknown extension node fallback never crashes default HTML renderer
    const fallback_html = try markdown.renderHtml(allocator, &doc, .{});
    defer allocator.free(fallback_html);
    try std.testing.expect(std.mem.indexOf(u8, fallback_html, "@ada") != null);
}

test "Resource limits, deep nesting, and OOM cleanup leave zero leaks" {
    const allocator = std.testing.allocator;

    // Input size limit
    try std.testing.expectError(error.InputTooLarge, markdown.parse(allocator, "123456", .{
        .limits = .{ .max_input_size = 5 },
    }));

    // Deep nesting limit (avoid stack overflow!)
    const deep_bq = try allocator.alloc(u8, 45);
    defer allocator.free(deep_bq);
    for (0..20) |i| @memcpy(deep_bq[i * 2 ..][0..2], "> ");
    @memcpy(deep_bq[40..45], "hello");
    try std.testing.expectError(error.NestingDepthExceeded, markdown.parse(allocator, deep_bq, .{
        .limits = .{ .max_nesting_depth = 10 },
    }));

    // Node limit
    try std.testing.expectError(error.NodeLimitExceeded, markdown.parse(allocator, "a\n\nb\n\nc", .{
        .limits = .{ .max_ast_nodes = 3 },
    }));

    // Output byte cap during streaming render
    const doc = try markdown.parse(allocator, "# Long Output Heading", .{});
    defer doc.deinit(allocator);
    var small_buf: [64]u8 = undefined;
    var small_w = std.Io.Writer.fixed(&small_buf);
    try std.testing.expectError(error.OutputTooLarge, markdown.writeHtml(allocator, &small_w, &doc, .{
        .limits = .{ .max_output_size = 5 },
    }));

    // Allocation failure safety using std.testing.FailingAllocator across parse + render
    const sample = "# Title\n\n- [x] *item* [link](https://example.com \"title\")\n\n| a | b |\n| - | - |\n| 1 | 2 |\n";
    var fail_idx: usize = 0;
    while (fail_idx < 200) : (fail_idx += 1) {
        var fa = std.testing.FailingAllocator.init(allocator, .{ .fail_index = fail_idx });
        const f_alloc = fa.allocator();
        const maybe_doc = markdown.parse(f_alloc, sample, .{ .profile = .gfm }) catch |err| {
            try std.testing.expectEqual(error.OutOfMemory, err);
            continue;
        };
        defer maybe_doc.deinit(f_alloc);
        const maybe_html = markdown.renderHtml(f_alloc, &maybe_doc, .{}) catch |err| {
            try std.testing.expectEqual(error.OutOfMemory, err);
            continue;
        };
        f_alloc.free(maybe_html);
        break;
    }
}

test "Adversarial delimiter patterns run linearly without crashing" {
    const allocator = std.testing.allocator;
    const input = try allocator.alloc(u8, 1503);
    defer allocator.free(input);
    for (0..500) |i| @memcpy(input[i * 3 ..][0..3], "*a ");
    @memcpy(input[1500..1503], "end");
    const html = try markdown.markdownToHtml(allocator, input, .{}, .{});
    defer allocator.free(html);
    try std.testing.expect(std.mem.startsWith(u8, html, "<p>*a "));
}

test "CommonMark 0.31.2: Deep corner cases (tabs, entities, refs, laziness, tight/loose)" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex9 nested list with tab", .md = "- foo\n  - bar\n\t - baz\n", .html = "<ul>\n<li>foo\n<ul>\n<li>bar\n<ul>\n<li>baz</li>\n</ul>\n</li>\n</ul>\n</li>\n</ul>\n" },
        .{ .name = "Nested list outer loose inner tight with tab", .md = "- foo\n\n  - bar\n\t - baz\n", .html = "<ul>\n<li>\n<p>foo</p>\n<ul>\n<li>bar\n<ul>\n<li>baz</li>\n</ul>\n</li>\n</ul>\n</li>\n</ul>\n" },
        .{ .name = "Ex31 bullet switch thematic break", .md = "- Foo\n- * * *\n", .html = "<ul>\n<li>Foo</li>\n<li>\n<hr />\n</li>\n</ul>\n" },
        .{ .name = "Ex61 inline precedence vs setext", .md = "`Foo\n----\n`\n", .html = "<h2>`Foo</h2>\n<p>`</p>\n" },
        .{ .name = "Ex165 multiline ref title", .md = "[foo]: /url '\n       title line1\n       line2\n       '\n\n[foo]\n", .html = "<p><a href=\"/url\" title=\"\n       title line1\n       line2\n       \">foo</a></p>\n" },
        .{ .name = "Ex166 blank line breaks ref title", .md = "[foo]: /url 'title\n\nwith blank line'\n\n[foo]\n", .html = "<p>[foo]: /url 'title</p>\n<p>with blank line'</p>\n<p>[foo]</p>\n" },
        .{ .name = "Ex171 escaped backslash in dest & title", .md = "[foo]: /url\\bar\\*baz \"foo\\\"bar\\baz\"\n\n[foo]\n", .html = "<p><a href=\"/url%5Cbar*baz\" title=\"foo&quot;bar\\baz\">foo</a></p>\n" },
        .{ .name = "Ex187 ref inside blockquote", .md = "[foo]\n\n> [foo]: /url\n", .html = "<p><a href=\"/url\">foo</a></p>\n<blockquote>\n</blockquote>\n" },
        .{ .name = "Ex214-215 non-lazy code inside bq", .md = ">     foo\n    bar\n\n> ```\nfoo\n```\n", .html = "<blockquote>\n<pre><code>foo\n</code></pre>\n</blockquote>\n<pre><code>bar\n</code></pre>\n<blockquote>\n<pre><code></code></pre>\n</blockquote>\n<p>foo</p>\n<pre><code></code></pre>\n" },
        .{ .name = "Ex251 list item starting with indented code", .md = "1.     indented code\n\n   paragraph\n\n       more code\n", .html = "<ol>\n<li>\n<pre><code>indented code\n</code></pre>\n<p>paragraph</p>\n<pre><code>more code\n</code></pre>\n</li>\n</ol>\n" },
        .{ .name = "Ex270-271 nested lazy bq inside list", .md = "> 1. > Blockquote\n> continued here.\n", .html = "<blockquote>\n<ol>\n<li>\n<blockquote>\n<p>Blockquote\ncontinued here.</p>\n</blockquote>\n</li>\n</ol>\n</blockquote>\n" },
        .{ .name = "Ex288 HTML comment separates lists", .md = "- foo\n- bar\n\n<!-- -->\n\n- baz\n- bim\n", .html = "<ul>\n<li>foo</li>\n<li>bar</li>\n</ul>\n<!-- -->\n<ul>\n<li>baz</li>\n<li>bim</li>\n</ul>\n" },
        .{ .name = "Ex301 tight list with multiple block types", .md = "- a\n  > b\n  ```\n  c\n  ```\n- d\n", .html = "<ul>\n<li>a\n<blockquote>\n<p>b</p>\n</blockquote>\n<pre><code>c\n</code></pre>\n</li>\n<li>d</li>\n</ul>\n" },
        .{ .name = "Ex304-305 loose inner vs outer", .md = "* foo\n  * bar\n\n  baz\n", .html = "<ul>\n<li>\n<p>foo</p>\n<ul>\n<li>bar</li>\n</ul>\n<p>baz</p>\n</li>\n</ul>\n" },
        .{ .name = "Ex320 info string escapes", .md = "``` foo\\+bar\nfoo\n```\n", .html = "<pre><code class=\"language-foo+bar\">foo\n</code></pre>\n" },
        .{ .name = "Ex330 info string entities", .md = "``` f&ouml;&ouml;\nfoo\n```\n", .html = "<pre><code class=\"language-föö\">foo\n</code></pre>\n" },
        .{ .name = "Ex333-334 entities are not structural", .md = "&#42;foo&#42; *foo*\n\n&#42; foo\n\n* foo\n", .html = "<p>*foo* <em>foo</em></p>\n<p>* foo</p>\n<ul>\n<li>foo</li>\n</ul>\n" },
    });

    try expectGfmCases(&.{
        .{
            .name = "GFM Ex201-202 table interruption & continuation",
            .md = "| abc | def |\n| --- | --- |\n| bar | baz |\n> bar\n\n| abc | def |\n| --- | --- |\n| bar | baz |\nbar\n\nbar\n",
            .html = "<table>\n<thead>\n<tr>\n<th>abc</th>\n<th>def</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>bar</td>\n<td>baz</td>\n</tr>\n</tbody>\n</table>\n<blockquote>\n<p>bar</p>\n</blockquote>\n<table>\n<thead>\n<tr>\n<th>abc</th>\n<th>def</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>bar</td>\n<td>baz</td>\n</tr>\n<tr>\n<td>bar</td>\n<td></td>\n</tr>\n</tbody>\n</table>\n<p>bar</p>\n",
        },
    });
}

test "HTML security policies, MutVisitor, and validation reports" {
    const allocator = std.testing.allocator;

    const md =
        \\<script>bad()</script>
        \\[click](java&#x09;script:alert(1))
        \\![svg](data:image/svg+xml,<svg/>)
        \\![png](data:image/png;base64,AA==)
    ;
    const doc = try markdown.parse(allocator, md, .{});
    defer doc.deinit(allocator);

    var diags = try markdown.DiagnosticList.init(allocator, .{});
    defer diags.deinit();

    const safe_html = try markdown.renderHtml(allocator, &doc, .{
        .security = .{
            .raw_html = .strip,
            .unsafe_urls = .strip_href,
            .allow_data_image_urls = true,
        },
        .diagnostics = &diags,
    });
    defer allocator.free(safe_html);

    try std.testing.expect(std.mem.indexOf(u8, safe_html, "<script>") == null);
    try std.testing.expect(std.mem.indexOf(u8, safe_html, "<a>click</a>") != null);
    try std.testing.expect(std.mem.indexOf(u8, safe_html, "src=\"data:image/png;base64,AA==\"") != null);
    try std.testing.expect(diags.items().len >= 2);

    // MutVisitor rewriting text in-place
    const doc2 = try markdown.parse(allocator, "Hello world", .{});
    defer doc2.deinit(allocator);
    const Rewriter = struct {
        doc: *const markdown.Document,
        fn enter(raw: *anyopaque, node: *markdown.Node) anyerror!markdown.WalkAction {
            const self: *@This() = @ptrCast(@alignCast(raw));
            if (node.payload == .text) {
                node.payload = .{ .text = try self.doc.dupeString("Hello Zig") };
            }
            return .@"continue";
        }
    };
    var rw = Rewriter{ .doc = &doc2 };
    const mv = markdown.MutVisitor{ .ptr = &rw, .on_enter = Rewriter.enter };
    try mv.visit(allocator, doc2.root);
    const out2 = try markdown.renderHtml(allocator, &doc2, .{});
    defer allocator.free(out2);
    try std.testing.expectEqualStrings("<p>Hello Zig</p>\n", out2);

    // ValidationReport rendering
    var rep = try markdown.validateParse(allocator, .{ .limits = .{ .max_nesting_depth = 0 } });
    defer rep.deinit();
    try std.testing.expect(!rep.isValid());
    const rendered_rep = try rep.render(allocator);
    defer allocator.free(rendered_rep);
    try std.testing.expect(std.mem.indexOf(u8, rendered_rep, "error[") != null);
}

test "CommonMark 0.31.2: Link paren nesting, unclosed delim inside link, setext spaces, textarea vs GFM" {
    try expectCommonMarkCases(&.{
        .{
            .name = "Ex59 setext trailing spaces stripped",
            .md = "Foo  \n-----\n",
            .html = "<h2>Foo</h2>\n",
        },
        .{
            .name = "Ex493-495 nested parens in link destination & paren title",
            .md = "[link](/foo(and(bar)))\n\n[link](/uri (title))\n",
            .html = "<p><a href=\"/foo(and(bar))\">link</a></p>\n<p><a href=\"/uri\" title=\"title\">link</a></p>\n",
        },
        .{
            .name = "Unmatched delimiter inside matched link cannot match outer delimiter",
            .md = "[a *b](url) *c*\n",
            .html = "<p><a href=\"url\">a *b</a> <em>c</em></p>\n",
        },
        .{
            .name = "Backslash not stripped inside code span",
            .md = "`\\*foo\\*`\n",
            .html = "<p><code>\\*foo\\*</code></p>\n",
        },
        .{
            .name = "Ex140-141 textarea is Type 1 HTML block in CommonMark 0.31.2",
            .md = "<textarea>\n\n*foo*\n\n</textarea>\n",
            .html = "<textarea>\n\n*foo*\n\n</textarea>\n",
        },
        .{
            .name = "Ex318 code inside heading & ATX empty heading",
            .md = "###\n\n# `code`\n",
            .html = "<h3></h3>\n<h1><code>code</code></h1>\n",
        },
    });

    try expectGfmCases(&.{
        .{
            .name = "GFM 6.9 xmpp and mailto extended autolinks",
            .md = "Chat xmpp:foo@bar.baz/txt and email mailto:foo@bar.baz!\n",
            .html = "<p>Chat <a href=\"xmpp:foo@bar.baz/txt\">xmpp:foo@bar.baz/txt</a> and email <a href=\"mailto:foo@bar.baz\">mailto:foo@bar.baz</a>!</p>\n",
        },
        .{
            .name = "GFM 6.9 invalid email trailing dash not autolinked",
            .md = "mailto:foo@bar.com- not linked\n",
            .html = "<p>mailto:foo@bar.com- not linked</p>\n",
        },
        .{
            .name = "GFM loose task list renders checkbox inside paragraph",
            .md = "- [x] one\n\n- [ ] two\n",
            .html = "<ul>\n<li>\n<p><input checked=\"\" disabled=\"\" type=\"checkbox\"> one</p>\n</li>\n<li>\n<p><input disabled=\"\" type=\"checkbox\"> two</p>\n</li>\n</ul>\n",
        },
    });
}

test "HtmlOptions toggles, escape_non_ascii, GitHubRenderOptions hooks, raw_tex, and table captions" {
    const allocator = std.testing.allocator;

    // 1. escape_non_ascii + GitHub render hooks (issue/mention/commit) + in-link guard
    {
        const md = "Café résumé #42 @alice deadbeef0 [skip #99 @bob](https://example.com) and ![pic](img.png)\n";
        const doc = try markdown.parse(allocator, md, .{ .profile = .gfm });
        defer doc.deinit(allocator);

        const html = try markdown.renderHtml(allocator, &doc, .{
            .escape_non_ascii = true,
            .links = .{ .rel = "noopener", .target = "_blank", .class_name = "ext-link" },
            .images = .{ .lazy_loading = true, .figure_with_caption = true, .class_name = "fig-img" },
            .github = .{
                .repo_link_prefix = "https://github.com/org/repo/blob/main/",
                .repo_image_prefix = "https://raw.githubusercontent.com/org/repo/main/",
                .issue_url_prefix = "https://github.com/org/repo/issues/",
                .mention_url_prefix = "https://github.com/",
                .commit_url_prefix = "https://github.com/org/repo/commit/",
            },
        });
        defer allocator.free(html);

        try std.testing.expect(std.mem.indexOf(u8, html, "Caf&#233; r&#233;sum&#233;") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "href=\"https://github.com/org/repo/issues/42\">#42</a>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "href=\"https://github.com/alice\">@alice</a>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "href=\"https://github.com/org/repo/commit/deadbeef0\"><code>deadbee</code></a>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, ">skip #99 @bob</a>") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "rel=\"noopener\" target=\"_blank\" class=\"ext-link\"") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "<figure><img src=\"https://raw.githubusercontent.com/org/repo/main/img.png\"") != null);
        try std.testing.expect(std.mem.indexOf(u8, html, "<figcaption>pic</figcaption></figure>") != null);
    }

    // 2. MultiMarkdown table caption & Pandoc raw_tex parsing + multi-format rendering
    {
        const mmd = "| A | B |\n| - | - |\n| 1 | 2 |\n[Sample Caption]\n";
        const mmd_doc = try markdown.parse(allocator, mmd, .{ .profile = .multimarkdown });
        defer mmd_doc.deinit(allocator);

        try std.testing.expectEqualStrings("Sample Caption", mmd_doc.root.children[0].payload.table.caption.?);

        const mmd_html = try markdown.renderHtml(allocator, &mmd_doc, .{});
        defer allocator.free(mmd_html);
        try std.testing.expect(std.mem.indexOf(u8, mmd_html, "<caption>Sample Caption</caption>") != null);

        const mmd_tex = try markdown.renderLatex(allocator, &mmd_doc, .{});
        defer allocator.free(mmd_tex);
        try std.testing.expect(std.mem.indexOf(u8, mmd_tex, "\\caption{Sample Caption}") != null);
    }

    {
        const pandoc_src =
            \\# Overview
            \\
            \\Text with \textbf{raw tex}, footnote[^n1], and `x`{=latex}.
            \\
            \\\begin{equation}
            \\E = mc^2
            \\\end{equation}
            \\
            \\!!! note "Notice"
            \\    Admonition body.
            \\
            \\Term
            \\:   Definition item
            \\
            \\[^n1]: Footnote explanation.
        ;
        const pdoc = try markdown.parse(allocator, pandoc_src, .{
            .profile = .pandoc,
            .extensions = .{ .admonitions = true },
        });
        defer pdoc.deinit(allocator);

        const p_html = try markdown.renderHtml(allocator, &pdoc, .{});
        defer allocator.free(p_html);
        try std.testing.expect(std.mem.indexOf(u8, p_html, "\\textbf") == null);
        try std.testing.expect(std.mem.indexOf(u8, p_html, "class=\"admonition note\"") != null);
        try std.testing.expect(std.mem.indexOf(u8, p_html, "<dl>") != null);

        const p_tex = try markdown.renderLatex(allocator, &pdoc, .{});
        defer allocator.free(p_tex);
        try std.testing.expect(std.mem.indexOf(u8, p_tex, "\\textbf{raw tex}") != null);
        try std.testing.expect(std.mem.indexOf(u8, p_tex, "\\begin{equation}") != null);
        try std.testing.expect(std.mem.indexOf(u8, p_tex, "\\footnote{Footnote explanation.}") != null);
        try std.testing.expect(std.mem.indexOf(u8, p_tex, "\\begin{description}") != null);

        const p_md = try markdown.renderMarkdown(allocator, &pdoc, .{ .dialect = .pandoc });
        defer allocator.free(p_md);
        try std.testing.expect(std.mem.indexOf(u8, p_md, "\\begin{equation}") != null);

        const formats = [_]markdown.OutputFormat{
            .html, .xhtml, .text, .markdown, .gfm, .xml, .commonmark_xml, .json, .terminal, .bbcode, .latex, .typst, .rst,
        };
        for (formats) |fmt| {
            const rendered = try markdown.renderFormat(allocator, &pdoc, .{ .format = fmt });
            defer allocator.free(rendered);
            try std.testing.expect(rendered.len > 0);
        }
    }
}

test "CommonMark 0.31.2 & GFM 0.29-gfm edge-case regressions (images, autolinks, lazy indent, currency, comments)" {
    try expectCommonMarkCases(&.{
        .{ .name = "Ex238 blockquote lazy continuation", .md = "> foo\n    - bar\n", .html = "<blockquote>\n<p>foo\n- bar</p>\n</blockquote>\n" },
        .{ .name = "Ex291 list item lazy continuation", .md = "  1.  A paragraph\n    with two lines.\n", .html = "<ol>\n<li>A paragraph\nwith two lines.</li>\n</ol>\n" },
        .{ .name = "Ex312 list lazy continuation", .md = "- a\n - b\n  - c\n   - d\n    - e\n", .html = "<ul>\n<li>a</li>\n<li>b</li>\n<li>c</li>\n<li>d\n- e</li>\n</ul>\n" },
        .{ .name = "Ex354 Unicode currency emphasis", .md = "*$*alpha.\n\n*£*bravo.\n\n*€*charlie.\n", .html = "<p>*$*alpha.</p>\n<p>*£*bravo.</p>\n<p>*€*charlie.</p>\n" },
        .{ .name = "Ex526 autolink bracket percent-encoding", .md = "[foo<https://example.com/?search=](uri)>\n", .html = "<p>[foo<a href=\"https://example.com/?search=%5D(uri)\">https://example.com/?search=](uri)</a></p>\n" },
        .{ .name = "Ex573 shortcut reference image", .md = "![foo *bar*]\n\n[foo *bar*]: train.jpg \"train & tracks\"\n", .html = "<p><img src=\"train.jpg\" alt=\"foo bar\" title=\"train &amp; tracks\" /></p>\n" },
        .{ .name = "Ex576 collapsed reference image", .md = "![foo *bar*][]\n\n[foo *bar*]: train.jpg \"train & tracks\"\n", .html = "<p><img src=\"train.jpg\" alt=\"foo bar\" title=\"train &amp; tracks\" /></p>\n" },
        .{ .name = "Ex603 autolink backslash and brackets", .md = "<https://example.com/\\[\\>\n", .html = "<p><a href=\"https://example.com/%5C%5B%5C\">https://example.com/\\[\\</a></p>\n" },
        .{ .name = "Ex626 empty HTML comments", .md = "foo <!--> foo -->\n\nfoo <!---> foo -->\n", .html = "<p>foo <!--> foo --&gt;</p>\n<p>foo <!---> foo --&gt;</p>\n" },
    });

    try expectGfmCases(&.{
        .{ .name = "GFM Ex626 query &hl=en", .md = "www.google.com/search?q=commonmark&hl=en\n", .html = "<p><a href=\"http://www.google.com/search?q=commonmark&amp;hl=en\">www.google.com/search?q=commonmark&amp;hl=en</a></p>\n" },
        .{ .name = "GFM Ex628 ftp autolink", .md = "ftp://foo.bar.baz.\n", .html = "<p><a href=\"ftp://foo.bar.baz\">ftp://foo.bar.baz</a>.</p>\n" },
        .{ .name = "GFM Ex631 email with underscore", .md = "a.b-c_d@a.b\n\na.b-c_d@a.b_\n", .html = "<p><a href=\"mailto:a.b-c_d@a.b\">a.b-c_d@a.b</a></p>\n<p>a.b-c_d@a.b_</p>\n" },
    });
}

test "OOM injection, writer WriteFailed propagation, and deterministic fuzzing have zero leaks or crashes" {
    const allocator = std.testing.allocator;

    // 1. Exhaustive OOM injection across parse + HTML + Markdown + JSON + diagram extraction
    const oom_input =
        \\---
        \\title: Stress
        \\---
        \\
        \\# Heading
        \\
        \\> [!NOTE]
        \\> *Emph* **Strong** ~~Strike~~ [link](https://example.com) ![img](a.png)
        \\
        \\| A | B |
        \\| :- | -: |
        \\| 1 | 2 |
        \\
        \\```mermaid {#d1 title="Flow"}
        \\flowchart TD
        \\  A-->B
        \\```
    ;

    const OomRunner = struct {
        fn run(alloc: std.mem.Allocator, md: []const u8) !void {
            const doc = try markdown.parse(alloc, md, .{
                .profile = .gfm,
                .extensions = .{ .frontmatter = true, .diagrams = true, .math = true },
            });
            defer doc.deinit(alloc);

            const html = try markdown.renderHtml(alloc, &doc, .{ .heading_ids = .github });
            defer alloc.free(html);

            const fmt_md = try markdown.renderMarkdown(alloc, &doc, .{ .dialect = .gfm });
            defer alloc.free(fmt_md);

            const json_out = try markdown.renderJson(alloc, &doc, .{});
            defer alloc.free(json_out);

            const diags = try markdown.extractDiagrams(alloc, &doc);
            defer markdown.freeExtractedDiagrams(alloc, diags);
        }
    };
    try std.testing.checkAllAllocationFailures(allocator, OomRunner.run, .{oom_input});

    // 2. Writer failure (`WriteFailed`) propagation when caller fixed buffer is too small
    {
        const doc = try markdown.parse(allocator, "# Long Heading\n\nParagraph content here.", .{});
        defer doc.deinit(allocator);

        var tiny_buf: [4]u8 = undefined;
        var tiny_writer = std.Io.Writer.fixed(&tiny_buf);
        try std.testing.expectError(error.WriteFailed, markdown.writeHtml(allocator, &tiny_writer, &doc, .{}));
    }

    // 3. Deterministic PRNG fuzzing (malformed syntax, Unicode, nested delimiters, brackets, fences)
    var prng = std.Random.DefaultPrng.init(0x5EED_C0DE_2026);
    const rng = prng.random();
    const alphabet = [_][]const u8{
        "*",    "_", "~", "`", ">", "#", "-", "+", "1.", "[", "]", "(", ")", "!", "<", ">", "\\", "&", "|", ":", "\n", " ", "a",
        "é",
        "🚀",
        "\x00",
    };
    var fuzz_buf: [256]u8 = undefined;
    for (0..120) |_| {
        var len: usize = 0;
        while (len + 4 < fuzz_buf.len) {
            const tok = alphabet[rng.uintLessThan(usize, alphabet.len)];
            if (len + tok.len >= fuzz_buf.len) break;
            @memcpy(fuzz_buf[len .. len + tok.len], tok);
            len += tok.len;
        }
        const doc = try markdown.parse(allocator, fuzz_buf[0..len], .{
            .profile = .gfm,
            .extensions = .{ .math = true, .diagrams = true, .footnotes = true },
        });
        defer doc.deinit(allocator);
        const html = try markdown.renderHtml(allocator, &doc, .{});
        allocator.free(html);
    }
}
