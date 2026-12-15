import assert from 'node:assert/strict'
import { mkdtemp, mkdir, writeFile, readFile, rm } from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { prepareDoccSearch } from './prepare-docc-search.mjs'

test('search metadata and sitemap share the short canonical address', async t => {
  const dir = await mkdtemp(path.join(os.tmpdir(), 'ada-edition-'))
  t.after(() => rm(dir, { recursive: true, force: true }))
  await mkdir(path.join(dir, 'documentation/adaengine'), { recursive: true })
  await mkdir(path.join(dir, 'data/documentation'), { recursive: true })
  await writeFile(path.join(dir, 'documentation/adaengine/index.html'), '<html><head><title>Documentation</title></head><body><div id="app"></div></body></html>')
  await writeFile(path.join(dir, 'data/documentation/adaengine.json'), JSON.stringify({ metadata: { title: 'AdaEngine' } }))
  await prepareDoccSearch(dir)
  const url = 'https://docs.adaengine.org/adaengine/'
  assert.ok((await readFile(path.join(dir, 'sitemap-1.xml'), 'utf8')).includes(url), 'short canonical address missing')
  assert.ok((await readFile(path.join(dir, 'adaengine/index.html'), 'utf8')).includes('rel="canonical" href="' + url + '"'))
})
