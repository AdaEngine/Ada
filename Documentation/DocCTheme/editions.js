// DocC's router and data files still use /documentation/. Translate at the browser boundary.
(() => {
  const base = window.baseUrl || '/'
  const internal = base + 'documentation/'
  const replace = history.replaceState.bind(history)
  function publicPath(path) {
    if (path === internal || path === internal.slice(0, -1)) return base + 'modules/'
    return path.startsWith(internal) ? base + path.slice(internal.length) : path
  }
  const topic = () => publicPath(location.pathname).slice(base.length).replace(/\/?$/, '/')
  const exposeToRouter = () => {
    const route = topic()
    if (route !== '/' && !route.startsWith('tutorials/')) {
      const path = route === 'modules/' ? internal.slice(0, -1) : internal + route
      replace(history.state, '', path + location.search + location.hash)
    }
  }
  function cleanAddress() {
    if (publicPath(location.pathname) !== location.pathname) {
      replace(history.state, '', publicPath(location.pathname) + location.search + location.hash)
    }
    const canonical = document.querySelector('link[rel="canonical"]')
    if (canonical) canonical.href = 'https://docs.adaengine.org' + base + topic()
  }
  exposeToRouter()
  window.addEventListener('popstate', () => {
    exposeToRouter()
    setTimeout(cleanAddress, 0)
  }, true)
  for (const method of ['pushState', 'replaceState']) {
    const original = history[method].bind(history)
    history[method] = (...args) => {
      original(...args)
      cleanAddress()
    }
  }

  function fixLink(link) {
    const url = new URL(link.href, location.href)
    if (url.origin === location.origin && publicPath(url.pathname) !== url.pathname) {
      url.pathname = publicPath(url.pathname)
      link.href = url.href
    } else if (url.origin === 'https://docs.adaengine.org' && base !== '/') {
      const route = url.pathname.replace(/^\/documentation\//, '/')
      if (/^\/(ada\w*|math|tutorials|modules)\//i.test(route)) {
        link.href = base + route.slice(1) + url.search + url.hash
      }
    }
  }
  function notice(message) {
    const status = document.createElement('p')
    status.className = 'ada-edition-status'
    status.setAttribute('role', 'status')
    status.textContent = message
    const dismiss = document.createElement('button')
    dismiss.type = 'button'
    dismiss.textContent = 'Dismiss'
    dismiss.onclick = () => status.remove()
    status.append(dismiss)
    document.body.append(status)
  }

  async function switchEdition(select) {
    const target = select.value
    select.value = base // Keep the correct selection on a Back/Forward cache restore.
    select.disabled = true
    try {
      const route = topic()
      const response = await fetch(target + route, { method: 'HEAD' })
      if (response.ok) location.assign(target + route + location.search + location.hash)
      else if (response.status === 404) location.assign(target + 'adaengine/?topic-unavailable')
      else throw new Error('Edition unavailable')
    } catch {
      notice('Could not load this version. Please try again.')
    } finally {
      select.disabled = false
    }
  }

  function selector({ editions, latest }) {
    if (!editions.some(item => item.base === base)) return
    const select = document.createElement('select')
    select.className = 'ada-edition'
    select.setAttribute('aria-label', 'Documentation version')
    for (const [kind, label] of [['branch', 'Branches'], ['release', 'Releases']]) {
      const group = document.createElement('optgroup')
      group.label = label
      for (const item of editions.filter(entry => entry.kind === kind)) {
        const suffix = item.base === latest ? ' · Latest' : item.prerelease ? ' · Prerelease' : ''
        group.append(new Option(item.name + suffix, item.base, false, item.base === base))
      }
      if (group.children.length) select.append(group)
    }
    select.addEventListener('change', () => switchEdition(select))
    return select
  }

  window.addEventListener('DOMContentLoaded', () => {
    let select
    function mount() {
      if (!select || select.isConnected) return
      const title = document.querySelector('.nav-content .nav-title')
      if (title) title.append(select)
      else document.querySelector('.nav-content')?.prepend(select)
    }
    if (base !== '/') {
      fetch('/editions.json', { cache: 'no-cache' })
        .then(response => response.json())
        .then(index => { select = selector(index); mount() })
        .catch(() => { /* An archive must remain readable without its index. */ })
    }
    if (new URLSearchParams(location.search).has('topic-unavailable')) {
      notice('This topic is unavailable in this version. Showing the AdaEngine overview.')
    }
    cleanAddress()
    document.querySelectorAll('a[href]').forEach(fixLink)
    new MutationObserver(records => {
      mount()
      for (const { type, target, addedNodes } of records) {
        if (type === 'attributes' && target.matches('a[href]')) fixLink(target)
        for (const node of addedNodes) {
          if (node.nodeType !== 1) continue
          if (node.matches('a[href]')) fixLink(node)
          node.querySelectorAll('a[href]').forEach(fixLink)
        }
      }
    }).observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['href'] })
  })
})()
