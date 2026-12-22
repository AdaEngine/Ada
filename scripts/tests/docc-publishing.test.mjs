import assert from 'node:assert/strict'
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { publish, edition } from '../docc-editions.mjs'

const sha = 'a'.repeat(40)
test('publication only accepts supported refs and distinct branch paths', () => {
  for (const ref of ['refs/heads/../test', 'refs/heads/release/../main', 'refs/tags/v1.x.3', 'refs/tags/v1.02.0', 'refs/pull/42']) {
    assert.throws(() => edition(ref, sha))
  }
  assert.notEqual(edition('refs/heads/release/a/b', sha).base, edition('refs/heads/release/a-b', sha).base)
})

test('retain history and link to stable topics or new guides on main', async t => {
  const dir = await mkdtemp(path.join(os.tmpdir(), 'ada-site-'))
  t.after(() => rm(dir, { recursive: true, force: true }))
  const raw = path.join(dir, 'raw')
  let previous = path.join(dir, 'previous')
  await mkdir(previous)
  const read = file => readFile(path.join(previous, file), 'utf8')
  let count = 0
  async function build(ref, revision = sha) {
    const next = path.join(dir, 'site-' + count++)
    await publish(raw, previous, next, ref, revision)
    previous = next
    return JSON.parse(await read('editions.json'))
  }
  async function page(route) {
    for (const part of [route, 'data/' + path.dirname(route)]) await mkdir(path.join(raw, part), { recursive: true })
    await writeFile(path.join(raw, route, 'index.html'), '<html><head><script>var baseUrl = "/"</script><title>Documentation</title></head><body><div id="app"></div></body></html>')
    await writeFile(path.join(raw, 'data', route + '.json'), JSON.stringify({ metadata: { title: route } }))
  }
  await page('documentation/adaengine')
  await page('documentation')
  await page('tutorials/start')
  assert.equal((await build('refs/heads/main')).defaultBase, '/branches/main/')
  await build('refs/tags/v1.10.0')
  await build('refs/tags/v1.9.0')
  await build('refs/tags/v2.0.0-beta.2')
  await build('refs/heads/develop')
  await page('documentation/adaengine/studiocli')
  const index = await build('refs/heads/main', 'b'.repeat(40))
  assert.equal(index.latest, '/versions/v1.10.0/')
  assert.equal(index.defaultBase, index.latest)
  assert.equal(index.editions.length, 5)
  assert.match(await read('versions/v1.10.0/modules/index.html'), /versions\/v1\.10\.0\/modules\//)
  assert.match(await read('documentation/index.html'), /versions\/v1\.10\.0\/modules\//)
  assert.match(await read('adaengine/index.html'), /versions\/v1\.10\.0\/adaengine\//)
  assert.match(await read('tutorials/start/index.html'), /versions\/v1\.10\.0\/tutorials\/start\//)
  assert.match(await read('documentation/adaengine/studiocli/index.html'), /branches\/main\/adaengine\/studiocli\//)
  assert.match(await read('adaengine/studiocli/index.html'), /location.search.*location.hash/)
  assert.match(await read('versions/v1.9.0/adaengine/index.html'), /src="\/versions\/v1.9.0\/js\/adaengine-editions.js"/)
  assert.match(await read('branches/develop/adaengine/index.html'), /baseUrl = "\/branches\/develop\/"/)
  assert.match(await read('sitemap.xml'), /versions\/v1.10.0\/sitemap-1.xml/)
  await assert.rejects(build('refs/tags/v1.10.0', 'b'.repeat(40)), /immutable/)
  await rm(path.join(raw, 'data/documentation/adaengine.json'))
  await assert.rejects(build('refs/heads/main'), /Missing DocC data/)
  assert.match(await read('branches/main/adaengine/index.html'), /adaengine/)
})
