import { defineConfig } from 'vitepress'

const SITE_URL = 'https://muhammad-fiaz.github.io/markdown.zig'
const REPOSITORY_URL = 'https://github.com/muhammad-fiaz/markdown.zig'

const GA_ID = 'G-6BVYCRK57P'
const GTM_ID = 'GTM-P4M9T8ZR'
const ADSENSE_CLIENT_ID = 'ca-pub-2040560600290490'
const CLARITY_ID = 'z5vdzih779'

const DEFAULT_KEYWORDS = [
  'zig',
  'zig 0.17',
  'markdown',
  'markdown parser',
  'markdown library',
  'markdown to html',
  'commonmark',
  'commonmark parser',
  'github flavored markdown',
  'gfm',
  'markdown ast',
  'markdown renderer',
  'html renderer',
  'native zig library',
  'zig markdown parser',
  'markdown compiler',
  'markdown specification'
].join(', ')

const SITE_DESCRIPTION =
  'A native Zig Markdown library implementing CommonMark and GitHub Flavored Markdown, with an owned AST, HTML rendering, plain-text conversion, and explicit memory management.'

const websiteJsonLd = JSON.stringify({
  '@context': 'https://schema.org',
  '@type': 'SoftwareApplication',
  name: 'markdown.zig',
  applicationCategory: 'DeveloperApplication',
  operatingSystem: 'Cross-platform',
  programmingLanguage: 'Zig',
  license: 'https://opensource.org/licenses/MIT',
  url: `${SITE_URL}/`,
  codeRepository: REPOSITORY_URL,
  author: {
    '@type': 'Person',
    name: 'Muhammad Fiaz',
    url: 'https://github.com/muhammad-fiaz'
  },
  publisher: {
    '@type': 'Person',
    name: 'Muhammad Fiaz',
    url: 'https://github.com/muhammad-fiaz'
  },
  description: SITE_DESCRIPTION,
  keywords: DEFAULT_KEYWORDS
})

export default defineConfig({
  title: 'markdown.zig',
  titleTemplate: ':title | markdown.zig',

  description: SITE_DESCRIPTION,

  base: '/markdown.zig/',
  lang: 'en-US',
  cleanUrls: false,
  lastUpdated: true,

  sitemap: {
    hostname: `${SITE_URL}/`,
    transformItems: (items) =>
      items.map((item) => ({
        ...item,
        url: item.url.startsWith('http')
          ? item.url
          : `${SITE_URL}/${item.url.replace(/^\/+/, '')}`
      }))
  },

  markdown: {
    theme: {
      light: 'github-light',
      dark: 'one-dark-pro'
    },
    lineNumbers: true
  },

  head: [
    ['meta', { name: 'theme-color', content: '#4f46e5' }],
    ['meta', { name: 'robots', content: 'index, follow' }],
    ['meta', { name: 'author', content: 'Muhammad Fiaz' }],
    ['meta', { name: 'publisher', content: 'Muhammad Fiaz' }],
    ['meta', { name: 'keywords', content: DEFAULT_KEYWORDS }],
    ['meta', { name: 'google-adsense-account', content: ADSENSE_CLIENT_ID }],

    ['link', { rel: 'icon', type: 'image/svg+xml', href: '/markdown.zig/favicon.svg' }],

    ['meta', { property: 'og:type', content: 'website' }],
    ['meta', { property: 'og:site_name', content: 'markdown.zig' }],
    ['meta', { property: 'og:image', content: `${SITE_URL}/og-image.svg` }],

    ['meta', { name: 'twitter:card', content: 'summary_large_image' }],
    ['meta', { name: 'twitter:image', content: `${SITE_URL}/og-image.svg` }],

    // Google AdSense
    [
      'script',
      {
        async: '',
        src: `https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=${ADSENSE_CLIENT_ID}`,
        crossorigin: 'anonymous'
      }
    ],

    // Google Tag Manager
    [
      'script',
      {},
      `(function(w,d,s,l,i){w[l]=w[l]||[];w[l].push({'gtm.start':
      new Date().getTime(),event:'gtm.js'});var f=d.getElementsByTagName(s)[0],
      j=d.createElement(s),dl=l!='dataLayer'?'&l='+l:'';j.async=true;
      j.src='https://www.googletagmanager.com/gtm.js?id='+i+dl;
      f.parentNode.insertBefore(j,f);})(window,document,'script','dataLayer','${GTM_ID}');`
    ],

    // Google Analytics 4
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
      `window.dataLayer=window.dataLayer||[];
      function gtag(){dataLayer.push(arguments);}
      gtag('js',new Date());
      gtag('config','${GA_ID}');`
    ],

    // Microsoft Clarity
    [
      'script',
      { type: 'text/javascript' },
      `(function(c,l,a,r,i,t,y){
      c[a]=c[a]||function(){(c[a].q=c[a].q||[]).push(arguments)};
      t=l.createElement(r);t.async=1;
      t.src='https://www.clarity.ms/tag/'+i;
      y=l.getElementsByTagName(r)[0];
      y.parentNode.insertBefore(t,y);
      })(window,document,'clarity','script','${CLARITY_ID}');`
    ],

    // Website structured data
    ['script', { type: 'application/ld+json' }, websiteJsonLd]
  ],

  transformHead({ pageData }) {
    const cleanPath = pageData.relativePath
      .replace(/index\.md$/, '')
      .replace(/\.md$/, '')

    const canonical = cleanPath
      ? `${SITE_URL}/${cleanPath}`
      : `${SITE_URL}/`

    const pageTitle =
      pageData.frontmatter.title ||
      pageData.title ||
      'markdown.zig'

    const pageDesc =
      pageData.frontmatter.description ||
      pageData.description ||
      SITE_DESCRIPTION

    const pageKeywords =
      pageData.frontmatter.keywords ||
      DEFAULT_KEYWORDS

    const breadcrumbJsonLd = JSON.stringify({
      '@context': 'https://schema.org',
      '@type': 'BreadcrumbList',
      itemListElement: [
        {
          '@type': 'ListItem',
          position: 1,
          name: 'markdown.zig',
          item: `${SITE_URL}/`
        },
        ...(cleanPath
          ? [
              {
                '@type': 'ListItem',
                position: 2,
                name: pageTitle,
                item: canonical
              }
            ]
          : [])
      ]
    })

    return [
      ['link', { rel: 'canonical', href: canonical }],

      ['meta', { name: 'description', content: pageDesc }],
      ['meta', { name: 'keywords', content: pageKeywords }],

      ['meta', { property: 'og:url', content: canonical }],
      ['meta', { property: 'og:title', content: `${pageTitle} | markdown.zig` }],
      ['meta', { property: 'og:description', content: pageDesc }],

      ['meta', { name: 'twitter:title', content: `${pageTitle} | markdown.zig` }],
      ['meta', { name: 'twitter:description', content: pageDesc }],

      ['script', { type: 'application/ld+json' }, breadcrumbJsonLd]
    ]
  },

  themeConfig: {
    siteTitle: 'markdown.zig',

    logo: '/markdown.zig/favicon.svg',

    search: {
      provider: 'local'
    },

    editLink: {
      pattern: `${REPOSITORY_URL}/edit/main/docs/:path`,
      text: 'Edit this page on GitHub'
    },

    nav: [
      { text: 'Home', link: '/' },

      {
        text: 'Guides',
        link: '/guides/getting-started',
        activeMatch: '/guides/'
      },

      {
        text: 'Examples',
        link: '/examples/',
        activeMatch: '/examples/'
      },

      {
        text: 'API Reference',
        link: '/api/',
        activeMatch: '/api/'
      },

      {
        text: 'Support',
        items: [
          {
            text: 'GitHub Sponsors',
            link: 'https://github.com/sponsors/muhammad-fiaz'
          },
          {
            text: 'Donate',
            link: 'https://pay.muhammadfiaz.com'
          },
          {
            text: 'Support & Sponsoring',
            link: '/support'
          },
          {
            text: 'Contributing',
            link: `${REPOSITORY_URL}/blob/main/CONTRIBUTING.md`
          },
          {
            text: 'Security Policy',
            link: '/security'
          },
          {
            text: 'MIT License',
            link: '/license'
          }
        ]
      }
    ],

    sidebar: {
      '/guides/': [
        {
          text: 'Introduction',
          items: [
            { text: 'Getting Started', link: '/guides/getting-started' },
            { text: 'Installation & Build Setup', link: '/guides/installation' },
            { text: 'Architecture Overview', link: '/guides/architecture' },
            { text: 'Supported Specifications', link: '/guides/specifications' }
          ]
        },

        {
          text: 'Markdown Parsing',
          items: [
            { text: 'Parsing Overview', link: '/guides/parsing' },
            { text: 'Block Parsing', link: '/guides/block-parsing' },
            { text: 'Inline Parsing', link: '/guides/inline-parsing' },
            { text: 'CommonMark Syntax', link: '/guides/commonmark' },
            { text: 'GitHub Flavored Markdown', link: '/guides/github-flavored-markdown' },
            { text: 'References & Links', link: '/guides/references-and-links' },
            { text: 'Extensions & Options', link: '/guides/extensions' }
          ]
        },

        {
          text: 'AST & Rendering',
          items: [
            { text: 'AST Overview', link: '/guides/ast' },
            { text: 'Document & Node Types', link: '/guides/ast-nodes' },
            { text: 'AST Traversal', link: '/guides/ast-traversal' },
            { text: 'HTML Rendering', link: '/guides/html-rendering' },
            { text: 'Plain Text Extraction', link: '/guides/plain-text' },
            { text: 'Source Positions', link: '/guides/source-positions' }
          ]
        },

        {
          text: 'Quality & Security',
          items: [
            { text: 'Memory Management', link: '/guides/memory-management' },
            { text: 'Security & HTML Escaping', link: '/guides/security' },
            { text: 'Resource Limits', link: '/guides/resource-limits' },
            { text: 'Testing & Specification Compliance', link: '/guides/testing' },
            { text: 'Performance', link: '/guides/performance' },
            { text: 'Troubleshooting', link: '/guides/troubleshooting' },
            { text: 'FAQ', link: '/guides/faq' }
          ]
        }
      ],

      '/examples/': [
        {
          text: 'Examples',
          items: [
            { text: 'Examples Overview', link: '/examples/' },
            { text: 'Basic Markdown to HTML', link: '/examples/basic-html' },
            { text: 'CommonMark Features', link: '/examples/commonmark' },
            { text: 'GFM Tables & Task Lists', link: '/examples/gfm' },
            { text: 'Parsing into an AST', link: '/examples/ast' },
            { text: 'Traversing the AST', link: '/examples/ast-traversal' },
            { text: 'Plain Text Extraction', link: '/examples/plain-text' },
            { text: 'Custom Parser Options', link: '/examples/options' },
            { text: 'Safe HTML Rendering', link: '/examples/safe-html' },
            { text: 'Resource Limits', link: '/examples/resource-limits' }
          ]
        }
      ],

      '/api/': [
        {
          text: 'API Reference',
          items: [
            { text: 'Overview & Conventions', link: '/api/' },
            { text: 'Markdown Configuration', link: '/api/markdown' },
            { text: 'Parser & Options', link: '/api/parser' },
            { text: 'Document & AST', link: '/api/ast' },
            { text: 'Node Types', link: '/api/nodes' },
            { text: 'HTML Renderer', link: '/api/html' },
            { text: 'Plain Text Utilities', link: '/api/plain-text' },
            { text: 'Validation & Utilities', link: '/api/utilities' },
            { text: 'Errors & Resource Limits', link: '/api/errors' }
          ]
        }
      ]
    },

    socialLinks: [
      {
        icon: 'github',
        link: REPOSITORY_URL
      }
    ],

    footer: {
      message: 'Released under the <a href="/markdown.zig/license">MIT License</a>.',
      copyright: 'Copyright © 2026 Muhammad Fiaz'
    }
  }
})
