import type MarkdownIt from 'markdown-it'

// Renders ```tree blocks as a file tree. Two spaces of indentation per level, a
// trailing / marks a folder, and text after `#` is a note:
//
//   src/
//     main.cr   # Starts the server
export function treePlugin(md: MarkdownIt) {
  const fence = md.renderer.rules.fence!
  md.renderer.rules.fence = (tokens, idx, options, env, self) => {
    const token = tokens[idx]
    if (token.info.trim() !== 'tree') return fence(tokens, idx, options, env, self)
    const rows = token.content
      .split('\n')
      .filter((line) => line.trim() !== '')
      .map((line) => {
        const depth = Math.floor((line.length - line.trimStart().length) / 2)
        const [rawName, ...rest] = line.trim().split(/\s+#\s?/)
        const note = rest.join(' # ')
        const folder = rawName.endsWith('/')
        const name = md.utils.escapeHtml(folder ? rawName.slice(0, -1) : rawName)
        const kind = rawName === '...' ? 'more' : folder ? 'folder' : 'file'
        return (
          `<div class="tree-row" style="--depth:${depth}">` +
          `<span class="tree-icon tree-${kind}"></span>` +
          `<span class="tree-name">${name}</span>` +
          (note ? `<span class="tree-note">${md.utils.escapeHtml(note)}</span>` : '') +
          `</div>`
        )
      })
    return `<div class="file-tree">${rows.join('')}</div>\n`
  }
}
