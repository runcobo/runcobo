import { defineConfig } from 'vitepress'
import { groupIconMdPlugin, groupIconVitePlugin } from 'vitepress-plugin-group-icons'
import llmstxt from 'vitepress-plugin-llms'
import { treePlugin } from './tree'

const version = '3.7.0'
// Deployed to GitHub Pages at https://runcobo.github.io/runcobo/
const base = '/runcobo/'
const site = 'https://runcobo.github.io/runcobo/'
const tagline = 'Request to SQL. All typed.'
const summary =
  'Rails-style productivity at compiled speed: a Crystal web framework with typed actions, Jbuilder views, Swagger UI from your code and type-safe SQL, all checked by the compiler.'

export default defineConfig({
  title: 'Runcobo',
  titleTemplate: ':title | Runcobo',
  description: summary,
  lang: 'en-US',
  base,
  cleanUrls: true,
  // Links to the local development server in examples.
  ignoreDeadLinks: [/^https?:\/\/localhost/],
  lastUpdated: true,
  sitemap: {
    hostname: 'https://runcobo.github.io/runcobo/',
  },
  head: [
    ['link', { rel: 'icon', type: 'image/svg+xml', href: `${base}logo.svg` }],
    ['link', { rel: 'apple-touch-icon', href: `${base}apple-touch-icon.png` }],
    ['meta', { name: 'theme-color', content: '#2b5fd9' }],
    ['meta', { property: 'og:type', content: 'website' }],
    ['meta', { property: 'og:site_name', content: 'Runcobo' }],
    ['meta', { property: 'og:image', content: `${site}og-image.png` }],
    ['meta', { property: 'og:image:width', content: '1200' }],
    ['meta', { property: 'og:image:height', content: '630' }],
    ['meta', { name: 'twitter:card', content: 'summary_large_image' }],
    ['meta', { name: 'twitter:image', content: `${site}og-image.png` }],
    [
      'script',
      { type: 'application/ld+json' },
      JSON.stringify({
        '@context': 'https://schema.org',
        '@type': 'SoftwareSourceCode',
        name: 'Runcobo',
        description: summary,
        url: site,
        codeRepository: 'https://github.com/runcobo/runcobo',
        programmingLanguage: 'Crystal',
        license: 'https://opensource.org/licenses/MIT',
        version,
      }),
    ],
  ],
  // Per-page canonical URL and social preview text, so search engines index
  // https://runcobo.github.io/runcobo/... rather than any other copy.
  transformHead({ pageData, title, description }) {
    const path = pageData.relativePath.replace(/(^|\/)index\.md$/, '$1').replace(/\.md$/, '')
    const url = site + path
    const pageTitle = pageData.frontmatter.layout === 'home' ? `Runcobo — ${tagline}` : title
    return [
      ['link', { rel: 'canonical', href: url }],
      ['meta', { property: 'og:url', content: url }],
      ['meta', { property: 'og:title', content: pageTitle }],
      ['meta', { property: 'og:description', content: description }],
      ['meta', { name: 'twitter:title', content: pageTitle }],
      ['meta', { name: 'twitter:description', content: description }],
    ]
  },
  markdown: {
    theme: { light: 'github-light', dark: 'github-dark' },
    lineNumbers: false,
    config(md) {
      md.use(groupIconMdPlugin)
      md.use(treePlugin)
    },
  },
  vite: {
    plugins: [
      groupIconVitePlugin({
        customIcon: {
          '.cr': 'vscode-icons:file-type-crystal',
          crystal: 'vscode-icons:file-type-crystal',
          'shard.yml': 'vscode-icons:file-type-yaml-official',
        },
      }),
      llmstxt(),
    ],
  },
  themeConfig: {
    logo: '/logo.svg',
    nav: [
      { text: 'Guide', link: '/guide/introduction', activeMatch: '/guide/' },
      { text: 'CLI', link: '/cli/', activeMatch: '/cli/' },
      { text: 'API Reference', link: 'https://runcobo.github.io/runcobo/api/' },
      {
        text: `v${version}`,
        items: [
          { text: 'Changelog', link: 'https://github.com/runcobo/runcobo/blob/main/CHANGELOG.md' },
          { text: 'Releases', link: 'https://github.com/runcobo/runcobo/releases' },
          { text: 'Brand', link: '/brand' },
        ],
      },
    ],
    sidebar: [
      {
        text: 'Getting Started',
        items: [
          { text: 'Why Runcobo?', link: '/guide/introduction' },
          { text: 'Installation', link: '/guide/installation' },
          { text: 'Quick Start', link: '/guide/quick-start' },
          { text: 'Tutorial: A Blog', link: '/guide/example' },
          { text: 'Project Structure', link: '/guide/project-structure' },
          { text: 'Cheat Sheet', link: '/guide/cheatsheet' },
        ],
      },
      {
        text: 'Requests & Responses',
        items: [
          { text: 'Actions', link: '/guide/actions' },
          { text: 'Routing', link: '/guide/routing' },
          { text: 'Contracts', link: '/guide/contracts' },
          { text: 'Filters', link: '/guide/filters' },
          { text: 'Responses', link: '/guide/responses' },
          { text: 'Views', link: '/guide/views' },
          { text: 'Uploads & Request Bodies', link: '/guide/uploads' },
          { text: 'Cookies & Sessions', link: '/guide/cookies' },
          { text: 'Error Handling', link: '/guide/errors' },
        ],
      },
      {
        text: 'Database',
        items: [
          { text: 'Database Access', link: '/guide/database' },
          { text: 'Migrations', link: '/cli/database' },
          { text: 'Query Recipes', link: '/guide/query-recipes' },
          { text: 'Pagination', link: '/guide/pagination' },
          { text: 'Avoiding N+1 Queries', link: '/guide/n-plus-one' },
          { text: 'Code Generation', link: '/cli/codegen' },
        ],
      },
      {
        text: 'Features',
        items: [
          { text: 'OpenAPI', link: '/guide/openapi' },
          { text: 'Background Jobs', link: '/guide/jobs' },
          { text: 'Real-time', link: '/guide/realtime' },
          { text: 'Translations', link: '/guide/i18n' },
        ],
      },
      {
        text: 'Production',
        items: [
          { text: 'Server & Middleware', link: '/guide/server' },
          { text: 'Security', link: '/guide/security' },
          { text: 'Behind a Proxy', link: '/guide/proxies' },
          { text: 'Static Files', link: '/guide/static-files' },
          { text: 'Logging', link: '/guide/logging' },
          { text: 'Testing', link: '/guide/testing' },
          { text: 'Deployment', link: '/guide/deployment' },
        ],
      },
      {
        text: 'cobo CLI',
        items: [
          { text: 'Commands', link: '/cli/' },
          { text: 'runcobo.yml', link: '/cli/configuration' },
        ],
      },
      {
        text: 'Coming From',
        items: [
          { text: 'Ruby on Rails', link: '/migrate/rails' },
          { text: 'Rails Component Map', link: '/migrate/rails-map' },
          { text: 'Spring Boot', link: '/compare/spring-boot' },
          { text: 'FastAPI', link: '/compare/fastapi' },
          { text: 'Gin', link: '/compare/gin' },
          { text: 'Laravel', link: '/compare/laravel' },
          { text: 'Axum', link: '/compare/axum' },
        ],
      },
      {
        text: 'Help',
        items: [
          { text: 'FAQ', link: '/faq' },
        ],
      },
    ],
    outline: { level: [2, 3], label: 'On this page' },
    search: { provider: 'local' },
    socialLinks: [{ icon: 'github', link: 'https://github.com/runcobo/runcobo' }],
    editLink: {
      pattern: 'https://github.com/runcobo/runcobo/edit/main/website/:path',
      text: 'Edit this page on GitHub',
    },
    footer: {
      message: 'Released under the MIT License.',
      copyright: 'Copyright © Shootingfly and Runcobo contributors',
    },
  },
})
