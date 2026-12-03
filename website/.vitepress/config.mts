import { defineConfig } from 'vitepress'
import { groupIconMdPlugin, groupIconVitePlugin } from 'vitepress-plugin-group-icons'
import llmstxt from 'vitepress-plugin-llms'
import { treePlugin } from './tree'

const version = '3.1.4'
// Deployed to GitHub Pages at https://runcobo.github.io/runcobo/
const base = '/runcobo/'

export default defineConfig({
  title: 'Runcobo',
  description: 'A simple, intuitive and consistent web framework for Crystal.',
  base,
  cleanUrls: true,
  lastUpdated: true,
  sitemap: {
    hostname: 'https://runcobo.github.io/runcobo/',
  },
  head: [
    ['link', { rel: 'icon', type: 'image/svg+xml', href: `${base}logo.svg` }],
    ['meta', { name: 'theme-color', content: '#2b5fd9' }],
  ],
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
        ],
      },
    ],
    sidebar: [
      {
        text: 'Introduction',
        items: [
          { text: 'What is Runcobo?', link: '/guide/introduction' },
          { text: 'Installation', link: '/guide/installation' },
          { text: 'Quick Start', link: '/guide/quick-start' },
          { text: 'Project Structure', link: '/guide/project-structure' },
        ],
      },
      {
        text: 'Essentials',
        items: [
          { text: 'Actions', link: '/guide/actions' },
          { text: 'Routing', link: '/guide/routing' },
          { text: 'Request Contracts', link: '/guide/contracts' },
          { text: 'Filters', link: '/guide/filters' },
          { text: 'Responses', link: '/guide/responses' },
          { text: 'Views', link: '/guide/views' },
          { text: 'Request Bodies & Uploads', link: '/guide/uploads' },
        ],
      },
      {
        text: 'Database',
        items: [
          { text: 'Database Access', link: '/guide/database' },
          { text: 'Query Recipes', link: '/guide/query-recipes' },
          { text: 'Migrations', link: '/cli/database' },
          { text: 'Code Generation', link: '/cli/codegen' },
          { text: 'Pagination', link: '/guide/pagination' },
        ],
      },
      {
        text: 'Server',
        items: [
          { text: 'Server & Middleware', link: '/guide/server' },
          { text: 'Error Handling', link: '/guide/errors' },
          { text: 'Static Files', link: '/guide/static-files' },
          { text: 'Logging', link: '/guide/logging' },
          { text: 'Proxies & Client Info', link: '/guide/proxies' },
        ],
      },
      {
        text: 'Testing & Deployment',
        items: [
          { text: 'Testing', link: '/guide/testing' },
          { text: 'Deployment', link: '/guide/deployment' },
        ],
      },
      {
        text: 'cobo CLI',
        items: [
          { text: 'Overview', link: '/cli/' },
          { text: 'runcobo.yml', link: '/cli/configuration' },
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
