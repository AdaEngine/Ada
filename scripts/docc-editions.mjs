import { existsSync } from 'node:fs'
import { cp, mkdir, readFile, readdir, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { pathToFileURL } from 'node:url'
import { applyTheme } from './apply-docc-theme.mjs'
import { prepareDoccSearch } from './prepare-docc-search.mjs'

const origin = 'https://docs.adaengine.org'
const versionPattern = /^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([\w-]+(?:\.[\w-]+)*))?$/

export function edition(ref, sha) {
  if (!/^[a-f0-9]{40}$/.test(sha)) throw new Error('Expected the source commit SHA')
  const name = ref.split('/').slice(2).join('/')
  if (ref.startsWith('refs/heads/') && /^(main|develop|release(?:\/[a-zA-Z0-9][\w.-]*)+)$/.test(name) && !name.includes('..')) {
    return { ref, name, sha, kind: 'branch', base: '/branches/' + name.replaceAll('/', '~') + '/' }
  }
  const parts = versionPattern.exec(name)
  if (ref.startsWith('refs/tags/') && parts && !name.includes('_') && !parts[4]?.split('.').some(x => /^0\d+$/.test(x))) {
    return { ref, name, sha, kind: 'release', base: '/versions/' + name + '/', prerelease: !!parts[4] }
  }
  throw new Error('Unsupported documentation ref: ' + ref)
}

function byEdition(a, b) {
  if (a.kind !== b.kind) return a.kind === 'branch' ? -1 : 1
  if (a.kind === 'branch') return Number(b.name === 'main') - Number(a.name === 'main') || a.name.localeCompare(b.name)
  const parts = item => item.name.replace(/^v/, '').replace('-', '.').split('.')
  const left = parts(a)
  const right = parts(b)
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const x = left[i], y = right[i]
    if (x === y) continue
    if (!x || !y) return (!x ? 1 : -1) * (i === 3 ? -1 : 1)
    const numeric = value => /^\d+$/.test(value)
    if (numeric(x) !== numeric(y)) return numeric(x) ? 1 : -1
    if (numeric(x) && x.length !== y.length) return y.length - x.length
    return x < y ? 1 : -1
  }
  return a.name.localeCompare(b.name)
}

async function redirect(dir, route, target) {
  const folder = path.join(dir, route)
  await mkdir(folder, { recursive: true })
  const url = encodeURI(target).replaceAll('#', '%23').replaceAll('?', '%3F').replaceAll('&', '%26')
  const html = '<!doctype html><meta charset="utf-8"><title>Ada Documentation</title>' +
    '<link rel="canonical" href="' + origin + url + '">' +
    '<script>location.replace(' + JSON.stringify(url) + '+location.search+location.hash)</script>' +
    '<a href="' + url + '">Open documentation</a>'
  await writeFile(path.join(folder, 'index.html'), html)
}

async function aliases(output, index) {
  const routes = new Map()
  for (const base of new Set(['/branches/main/', index.defaultBase])) {
    if (!index.editions.some(item => item.base === base)) continue
    const topics = await readFile(path.join(output, base, 'topics.json'), 'utf8')
    for (const route of JSON.parse(topics)) {
      if (!/^(ada\w*|math|modules|tutorials)\//i.test(route) || route.includes('\\') || route.split('/').some(s => s.startsWith('.'))) {
        throw new Error('Unexpected public path ' + route)
      }
      routes.set(route, base + route)
    }
  }
  if (!routes.has('adaengine/')) throw new Error('Missing AdaEngine home')
  routes.set('', routes.get('adaengine/'))
  routes.set('documentation/', routes.get('modules/') ?? routes.get('adaengine/'))
  if (routes.has('adascripting/')) routes.set('adascript/', routes.get('adascripting/'))
  const entries = Array.from(routes)
  for (let i = 0; i < entries.length; i += 32) {
    await Promise.all(entries.slice(i, i + 32).map(async ([route, target]) => {
      await redirect(output, route, target)
      if (route && !route.startsWith('tutorials/') && route !== 'documentation/') {
        await redirect(output, 'documentation/' + route, target)
      }
    }))
  }
}

// Assemble a fresh tree. Neither the source archive nor the last successful site is mutated.
export async function publish(raw, previous, output, ref, sha) {
  const current = edition(ref, sha)
  const manifest = path.join(previous, 'editions.json')
  const old = existsSync(manifest) ? JSON.parse(await readFile(manifest, 'utf8')).editions : []
  const editions = old.map(item => edition(item.ref, item.sha))
  for (const group of ['branches', 'versions']) {
    const root = path.join(previous, group)
    if (!existsSync(root)) continue
    for (const name of await readdir(root)) {
      if (!editions.some(item => item.base === '/' + group + '/' + name + '/')) throw new Error('Unindexed edition ' + name)
    }
  }
  const prior = editions.find(item => item.ref === ref)
  if (current.kind === 'release' && prior && prior.sha !== sha) throw new Error('Release source revisions are immutable')
  await mkdir(output)
  const folder = path.join(output, current.base)
  await cp(raw, folder, { recursive: true })
  const settings = path.join(folder, 'theme-settings.json')
  if (!existsSync(settings)) await writeFile(settings, '{}\n')
  await applyTheme(folder)
  await prepareDoccSearch(folder, current.base)
  await redirect(folder, '', current.base + 'adaengine/')
  const retained = editions.filter(item => item.ref !== ref)
  for (const item of retained) {
    await cp(path.join(previous, item.base), path.join(output, item.base), { recursive: true })
  }
  const published = [current, ...retained].sort(byEdition)
  const latest = published.find(item => item.kind === 'release' && !item.prerelease)?.base ?? null
  const index = { editions: published, latest, defaultBase: latest ?? '/branches/main/' }
  await aliases(output, index)
  const maps = []
  for (const { base } of published) {
    const dir = path.join(output, base)
    if (!existsSync(path.join(dir, 'adaengine/index.html'))) throw new Error('Incomplete edition ' + base)
    for (const name of await readdir(dir)) {
      if (/^sitemap-\d+\.xml$/.test(name)) maps.push('<sitemap><loc>' + origin + base + name + '</loc></sitemap>')
    }
  }
  await writeFile(path.join(output, 'sitemap.xml'), '<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' + maps.join('\n') + '</sitemapindex>')
  await writeFile(path.join(output, 'robots.txt'), 'User-agent: *\nAllow: /\nSitemap: ' + origin + '/sitemap.xml\n')
  await writeFile(path.join(output, '.nojekyll'), '')
  await writeFile(path.join(output, 'CNAME'), 'docs.adaengine.org\n')
  await writeFile(path.join(output, 'editions.json'), JSON.stringify(index, null, 2) + '\n')
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await publish(...process.argv.slice(2))
}
