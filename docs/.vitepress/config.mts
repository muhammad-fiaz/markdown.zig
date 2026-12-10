import { defineConfig } from 'vitepress'

const BASE_PATH = '/markdown.zig/'
const SITE_URL = 'https://muhammad-fiaz.github.io/markdown.zig'
const REPO_URL = 'https://github.com/muhammad-fiaz/markdown.zig'
const OG_IMAGE = `${SITE_URL}/android-chrome-512x512.png`
const GA_ID = 'G-6BVYCRK57P'
const GTM_ID = 'GTM-P4M9T8ZR'
const ADSENSE_CLIENT_ID = 'ca-pub-2040560600290490'
const CLARITY_ID = 'z5vdzih779'

export default defineConfig({
  lang: 'en-US',
  title: 'markdown.zig',
  titleTemplate: ':title | markdown.zig',
  description: 'Modern Markdown parser, owned AST, extension framework, formatter, and multi-format renderer written in native Zig.',
  base: BASE_PATH,
  cleanUrls: false,
  lastUpdated: true,

  sitemap: {
    hostname: SITE_URL
  },

  head: [
    ['meta', { name: 'viewport', content: 'width=device-width, initial-scale=1.0' }],
    ['meta', { name: 'theme-color', content: '#d97706' }],
    ['meta', { name: 'author', content: 'Muhammad Fiaz <contact@muhammadfiaz.com>' }],
    [
      'meta',
      {
        name: 'keywords',
        content: 'zig, zig 0.17, markdown, commonmark, gfm, ast, markdown parser, markdown renderer, markdown formatter, zig library'
      }
    ],
    ['meta', { name: 'robots', content: 'index, follow' }],
    ['link', { rel: 'icon', href: `${BASE_PATH}favicon.ico` }],
    ['link', { rel: 'icon', type: 'image/png', sizes: '32x32', href: `${BASE_PATH}favicon-32x32.png` }],
    ['link', { rel: 'icon', type: 'image/png', sizes: '16x16', href: `${BASE_PATH}favicon-16x16.png` }],
    ['link', { rel: 'apple-touch-icon', sizes: '180x180', href: `${BASE_PATH}apple-touch-icon.png` }],
    ['link', { rel: 'manifest', href: `${BASE_PATH}site.webmanifest` }],
    ['meta', { property: 'og:type', content: 'website' }],
    ['meta', { property: 'og:site_name', content: 'markdown.zig' }],
    ['meta', { property: 'og:title', content: 'markdown.zig - Modular Markdown Engine for Zig' }],
    [
      'meta',
      {
        property: 'og:description',
        content: 'A modular, production-ready Markdown parsing, AST, extension, formatting, and rendering library written in native Zig with explicit allocators and caller-controlled I/O.'
      }
    ],
    ['meta', { property: 'og:url', content: `${SITE_URL}/` }],
    ['meta', { property: 'og:image', content: OG_IMAGE }],
    ['meta', { property: 'og:locale', content: 'en_US' }],
    ['meta', { name: 'twitter:card', content: 'summary_large_image' }],
    ['meta', { name: 'twitter:site', content: '@muhammadfiaz_' }],
    ['meta', { name: 'twitter:creator', content: '@muhammadfiaz_' }],
    ['meta', { name: 'twitter:title', content: 'markdown.zig - Modular Markdown Engine for Zig' }],
    [
      'meta',
      {
        name: 'twitter:description',
        content: 'CommonMark, GFM, multi-dialect Markdown parsing, AST traversal, formatting, custom extensions, and multi-format rendering in native Zig.'
      }
    ],
    ['meta', { name: 'twitter:image', content: OG_IMAGE }],
    [
      'script',
      {
        async: '',
        src: `https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=${ADSENSE_CLIENT_ID}`,
        crossorigin: 'anonymous'
      }
    ],
    [
      'script',
      {},
      `(function(w,d,s,l,i){w[l]=w[l]||[];w[l].push({'gtm.start':new Date().getTime(),event:'gtm.js'});var f=d.getElementsByTagName(s)[0],j=d.createElement(s),dl=l!='dataLayer'?'&l='+l:'';j.async=true;j.src='https://www.googletagmanager.com/gtm.js?id='+i+dl;f.parentNode.insertBefore(j,f);})(window,document,'script','dataLayer','${GTM_ID}');`
    ],
    [
      'script',
      {
        async: '',
        src: `https://www.googletagmanager.com/gtag/js?id=${GA_ID}`
      }
    ],
    [
      'script',
      {},
      `window.dataLayer=window.dataLayer||[];function gtag(){dataLayer.push(arguments);}gtag('js',new Date());gtag('config','${GA_ID}');`
    ],
    [
      'script',
      {},
      `(function(c,l,a,r,i,t,y){c[a]=c[a]||function(){(c[a].q=c[a].q||[]).push(arguments)};t=l.createElement(r);t.async=1;t.src="https://www.clarity.ms/tag/"+i;y=l.getElementsByTagName(r)[0];y.parentNode.insertBefore(t,y);})(window,document,"clarity","script","${CLARITY_ID}");`
    ],
    [
      'script',
      { type: 'application/ld+json' },
      JSON.stringify({
        '@context': 'https://schema.org',
        '@type': 'SoftwareApplication',
        name: 'markdown.zig',
        applicationCategory: 'DeveloperApplication',
        operatingSystem: 'Linux, Windows, macOS',
        programmingLanguage: 'Zig',
        softwareVersion: '0.0.1',
        datePublished: '2026',
        copyrightYear: 2026,
        license: 'https://opensource.org/licenses/MIT',
        url: `${SITE_URL}/`,
        codeRepository: REPO_URL,
        author: {
          '@type': 'Person',
          name: 'Muhammad Fiaz',
          email: 'contact@muhammadfiaz.com',
          url: 'https://github.com/muhammad-fiaz',
          sameAs: [
            'https://github.com/muhammad-fiaz',
            'https://twitter.com/muhammadfiaz_',
            'https://www.linkedin.com/in/muhammad-fiaz-/'
          ]
        },
        publisher: {
          '@type': 'Person',
          name: 'Muhammad Fiaz',
          email: 'contact@muhammadfiaz.com',
          url: 'https://github.com/muhammad-fiaz',
          sameAs: [
            'https://github.com/muhammad-fiaz',
            'https://twitter.com/muhammadfiaz_',
            'https://www.linkedin.com/in/muhammad-fiaz-/'
          ]
        }
      })
    ]
  ],

  transformPageData(pageData) {
    const isIndex = /(^|\/)index\.md$/.test(pageData.relativePath)
    const relativePath = isIndex
      ? pageData.relativePath.replace(/(^|\/)index\.md$/, '$1')
      : pageData.relativePath.replace(/\.md$/, '.html')
    const canonical = `${SITE_URL}/${relativePath}`
    const title = pageData.frontmatter.title
      ? `${pageData.frontmatter.title} | markdown.zig`
      : 'Modern Markdown Parser and Renderer for Zig | markdown.zig'
    const description =
      pageData.frontmatter.description ||
      'Modern Markdown parser, owned AST, extension framework, formatter, and multi-format renderer written in native Zig.'
    const keywords = pageData.frontmatter.keywords

    pageData.frontmatter.head ??= []
    pageData.frontmatter.head.push(
      ['link', { rel: 'canonical', href: canonical }],
      ['meta', { property: 'og:title', content: title }],
      ['meta', { property: 'og:description', content: description }],
      ['meta', { property: 'og:url', content: canonical }],
      ['meta', { name: 'twitter:title', content: title }],
      ['meta', { name: 'twitter:description', content: description }]
    )
    if (typeof keywords === 'string' && keywords.length > 0) {
      pageData.frontmatter.head.push(['meta', { name: 'keywords', content: keywords }])
    }
  },

  themeConfig: {
    logo: '/android-chrome-192x192.png',
    siteTitle: 'markdown.zig',

    nav: [
      { text: 'Home', link: '/' },
      { text: 'Guides', link: '/guides/', activeMatch: '/guides/' },
      { text: 'API Reference', link: '/api/', activeMatch: '/api/' },
      { text: 'Examples', link: '/examples/', activeMatch: '/examples/' },
      {
        text: 'Resources',
        items: [
          { text: 'Installation', link: '/guides/installation' },
          { text: 'Contributing', link: '/contributing' },
          { text: 'Security', link: '/security' },
          { text: 'Support', link: '/support' },
          { text: 'License', link: '/license' },
          { text: 'GitHub Releases', link: `${REPO_URL}/releases` }
        ]
      }
    ],

    sidebar: {
      '/guides/': [
        {
          text: 'Introduction',
          items: [
            { text: 'Guides Overview', link: '/guides/' },
            { text: 'Installation', link: '/guides/installation' },
            { text: 'Getting Started', link: '/guides/getting-started' }
          ]
        },
        {
          text: 'Core Concepts',
          items: [
            { text: 'Parsing', link: '/guides/parsing' },
            { text: 'Configuration', link: '/guides/configuration' },
            { text: 'Markdown Dialects', link: '/guides/dialects' },
            { text: 'Rendering', link: '/guides/rendering' },
            { text: 'Formatting', link: '/guides/formatting' },
            { text: 'AST & Traversal', link: '/guides/ast' }
          ]
        },
        {
          text: 'Extensibility & Operations',
          items: [
            { text: 'Custom Extensions', link: '/guides/extensions' },
            { text: 'Mermaid & Web Integration', link: '/guides/mermaid' },
            { text: 'Memory Management & I/O', link: '/guides/memory-management' },
            { text: 'Error Handling & Diagnostics', link: '/guides/error-handling' },
            { text: 'Security', link: '/guides/security' },
            { text: 'Performance', link: '/guides/performance' },
            { text: 'Migration', link: '/guides/migration' },
            { text: 'Troubleshooting', link: '/guides/troubleshooting' }
          ]
        }
      ],
      '/api/': [
        {
          text: 'API Reference',
          items: [
            { text: 'Overview', link: '/api/' },
            { text: 'Parser', link: '/api/parser' },
            { text: 'AST & Traversal', link: '/api/ast' },
            { text: 'Renderers', link: '/api/renderer' },
            { text: 'Formatter', link: '/api/formatter' },
            { text: 'Configuration & Validation', link: '/api/config' },
            { text: 'Extensions', link: '/api/extensions' },
            { text: 'Diagnostics & Errors', link: '/api/diagnostics' },
            { text: 'Memory & Ownership', link: '/api/memory' }
          ]
        }
      ],
      '/examples/': [
        {
          text: 'Examples',
          items: [
            { text: 'Overview', link: '/examples/' },
            { text: 'Basic Parsing', link: '/examples/basic' },
            { text: 'GitHub Flavored Markdown', link: '/examples/github-flavored-markdown' },
            { text: 'HTML Rendering & Safety', link: '/examples/html-rendering' },
            { text: 'Plain-Text Extraction', link: '/examples/plain-text' },
            { text: 'AST Inspection', link: '/examples/ast-inspection' },
            { text: 'Markdown Formatting', link: '/examples/formatting' },
            { text: 'Custom Extensions', link: '/examples/custom-extensions' },
            { text: 'Mermaid Diagrams', link: '/examples/mermaid' },
            { text: 'Custom Renderer & Writers', link: '/examples/custom-renderer' }
          ]
        }
      ]
    },

    search: {
      provider: 'local'
    },

    socialLinks: [
      { icon: 'github', link: REPO_URL },
      { icon: 'x', link: 'https://twitter.com/muhammadfiaz_' },
      { icon: 'linkedin', link: 'https://www.linkedin.com/in/muhammad-fiaz-/' }
    ],

    editLink: {
      pattern: `${REPO_URL}/edit/main/docs/:path`,
      text: 'Edit this page on GitHub'
    },

    docFooter: {
      prev: 'Previous',
      next: 'Next'
    },

    outline: {
      level: [2, 3],
      label: 'On this page'
    },

    footer: {
      message:
        '<a href="/markdown.zig/support">Support</a> | <a href="/markdown.zig/security">Security</a> | <a href="/markdown.zig/license">License</a>',
      copyright: 'Copyright © 2026 Muhammad Fiaz. Released under the MIT License.'
    }
  }
})
