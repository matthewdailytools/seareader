const libraryFormats = new Set(['epub', 'txt', 'pdf'])
const exchangeSchema = 'seareader.windows.reading-data'
const cloudExportSchema = 'seareader.cloud.export'
const maxImportBytes = 64 * 1024 * 1024
const maxOriginalBytes = 25 * 1024 * 1024
const maximumCoordinate = 2_147_483_647
const entityKinds = ['book', 'progress', 'bookmark', 'conflict']
const snapshotSections = { book: 'books', progress: 'progress', bookmark: 'bookmarks', conflict: 'conflicts' }

function boundedInteger(value, minimum = 0) {
  return Number.isInteger(value) && value >= minimum && value <= maximumCoordinate
}

function cleanedText(value, size = 240) {
  return typeof value === 'string' ? value.replaceAll('\u0000', '').trim().slice(0, size) : ''
}

function normalizedEncoding(value) {
  const encoding = typeof value === 'string' ? value.toLowerCase() : ''
  if (['big-5', 'cp950', 'windows-950'].includes(encoding)) return 'big5'
  if (['utf8', 'utf_8'].includes(encoding)) return 'utf-8'
  return /^[a-z0-9][a-z0-9_.-]{0,47}$/u.test(encoding) ? encoding : ''
}

export function normalizeImportedAnchor(format, position) {
  if (typeof position !== 'string' || position.length > 16 * 1024) return null
  if (format === 'pdf' && /^[0-9]+$/u.test(position) && boundedInteger(Number(position), 1)) {
    return { type: 'pdf', page: Number(position) }
  }
  const json = position.replace(/^native-(?:epub|page-view):/u, '')
  if (!json.startsWith('{')) return null
  let anchor
  try { anchor = JSON.parse(json) } catch { return null }
  if (format === 'pdf' && boundedInteger(anchor.page, 1)) return { type: 'pdf', page: anchor.page }
  if (format === 'txt' && boundedInteger(anchor.offset) && (anchor.chapter ?? 0) === 0 &&
      (anchor.lineFraction ?? 0) === 0 && anchor.textPosition == null && anchor.vertical == null &&
      anchor.verticalScroll == null && anchor.verticalPage == null && anchor.verticalEnd == null) {
    const encoding = normalizedEncoding(anchor.encoding)
    if (encoding) return { type: 'txt', offset: anchor.offset, encoding }
  }
  if (format === 'epub' && boundedInteger(anchor.chapter) && boundedInteger(anchor.offset)) {
    const context = typeof anchor.context === 'string' ? anchor.context : ''
    if (context.length <= 240 && !context.includes('\u0000') && context.trim()) {
      return { type: 'epub', chapter: anchor.chapter, offset: anchor.offset, context }
    }
    if (anchor.offset === 0 && (anchor.lineFraction ?? 0) === 0 && anchor.textPosition == null &&
        anchor.vertical == null && anchor.verticalScroll == null && anchor.verticalPage == null) {
      return { type: 'epub', chapter: anchor.chapter, offset: 0 }
    }
  }
  return null
}

function anchorKey(anchor) {
  if (anchor.type === 'pdf') return ['pdf', anchor.page]
  if (anchor.type === 'txt') return ['txt', anchor.offset, anchor.encoding]
  return ['epub', anchor.chapter, anchor.context || anchor.offset]
}

function cloudAnchor(format, anchor) {
  if (anchor?.type !== format) return null
  if (format === 'pdf') {
    return Number.isSafeInteger(anchor.page) && anchor.page > 0 ? { type: 'pdf', page: anchor.page } : null
  }
  if (!Number.isSafeInteger(anchor.offset) || anchor.offset < 0) return null
  if (format === 'txt') {
    if (typeof anchor.encoding !== 'string' || !/^[A-Za-z0-9_.-]{1,48}$/u.test(anchor.encoding)) return null
    return { type: 'txt', offset: anchor.offset, encoding: anchor.encoding }
  }
  if (!Number.isSafeInteger(anchor.chapter) || anchor.chapter < 0) return null
  const context = anchor.context
  if (context !== undefined && (typeof context !== 'string' || context.length > 240 || context.includes('\u0000'))) return null
  return { type: 'epub', chapter: anchor.chapter, offset: anchor.offset, ...(context ? { context } : {}) }
}

function finishPreview(books, skipped) {
  let records = 0
  for (const entry of books.values()) records += Number(Boolean(entry.progress)) + entry.bookmarks.size
  return { books: [...books.values()], records, skipped }
}

function previewCloudExport(data) {
  if (data.version !== 1 || Object.values(snapshotSections).some(key => !Array.isArray(data[key]))) {
    throw new Error('invalid_cloud_export')
  }
  const books = new Map()
  let skipped = data.conflicts.length
  for (const row of data.books) {
    const format = row?.format
    const sha256 = row?.sha256
    if (!libraryFormats.has(format) || typeof sha256 !== 'string' || !/^[0-9a-f]{64}$/u.test(sha256)) {
      skipped++
      continue
    }
    const id = `${format}:${sha256}`
    const title = cleanedText(row?.title)
    if (row.id !== id || (row.bookId !== undefined && row.bookId !== id) || !title) {
      skipped++
      continue
    }
    if (books.has(id)) throw new Error('duplicate_book')
    books.set(id, { id, book: { format, sha256, title, author: cleanedText(row.author) }, progress: null, bookmarks: new Map() })
  }
  for (const row of data.progress) {
    const entry = books.get(row?.bookId)
    const anchor = entry && cloudAnchor(entry.book.format, row.anchor)
    if (!anchor || row.id !== entry.id || entry.progress) { skipped++; continue }
    entry.progress = { bookId: entry.id, anchor }
    if (Number.isFinite(row.percent) && row.percent >= 0 && row.percent <= 100) entry.progress.percent = row.percent
  }
  const bookmarkIds = new Set()
  for (const row of data.bookmarks) {
    const entry = books.get(row?.bookId)
    const anchor = entry && cloudAnchor(entry.book.format, row.anchor)
    if (!anchor || typeof row.id !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9_-]{0,95}$/u.test(row.id) ||
        typeof row.label !== 'string' || row.label.length > 240 || bookmarkIds.has(row.id)) {
      skipped++
      continue
    }
    bookmarkIds.add(row.id)
    entry.bookmarks.set(row.id, { bookId: entry.id, anchor, label: cleanedText(row.label) })
  }
  return { ...finishPreview(books, skipped), preserveBookmarkIds: true }
}

export function previewReadingData(data) {
  if (data?.schema === cloudExportSchema) return previewCloudExport(data)
  const collections = ['books', 'nativeEpubPositions', 'readingPositions', 'bookmarks', 'annotations']
  if (data?.schema !== exchangeSchema || data.version !== 1 || collections.some(key => !Array.isArray(data[key]))) {
    throw new Error('invalid_exchange')
  }
  const books = new Map()
  let skipped = 0
  for (const row of data.books) {
    const format = typeof row?.format === 'string' ? row.format.toLowerCase() : ''
    const sha256 = typeof row?.id === 'string' ? row.id.toLowerCase() : ''
    const title = cleanedText(row?.title) || cleanedText(row?.originalTitle)
    if (!libraryFormats.has(format) || !/^[0-9a-f]{64}$/u.test(sha256) || !title) {
      skipped++
      continue
    }
    if (books.has(sha256)) throw new Error('duplicate_book')
    const id = `${format}:${sha256}`
    books.set(sha256, { id, book: { format, sha256, title, author: cleanedText(row.author) }, progress: null, bookmarks: new Map() })
  }

  for (const row of [...data.nativeEpubPositions, ...data.readingPositions]) {
    const entry = books.get(typeof row?.bookId === 'string' ? row.bookId.toLowerCase() : '')
    const anchor = entry && normalizeImportedAnchor(entry.book.format, row.position)
    if (!anchor) { skipped++; continue }
    if (entry.progress) continue
    entry.progress = { bookId: entry.id, anchor }
    if (boundedInteger(row.percent) && row.percent <= 100) entry.progress.percent = row.percent
  }

  for (const row of [...data.bookmarks, ...data.annotations]) {
    const entry = books.get(typeof row?.bookId === 'string' ? row.bookId.toLowerCase() : '')
    const anchor = entry && normalizeImportedAnchor(entry.book.format, row.position)
    const note = typeof row?.note === 'string'
    if (!anchor || (note && (row.highlight !== 'none' || row.quotation))) { skipped++; continue }
    const key = JSON.stringify(anchorKey(anchor))
    const label = note ? cleanedText(row.note) : ''
    if (!entry.bookmarks.has(key) || (label && !entry.bookmarks.get(key).label)) {
      entry.bookmarks.set(key, { bookId: entry.id, anchor, label })
    }
  }

  for (const section of ['recognizedPages', 'collections', 'collectionMemberships', 'manualOrder', 'rereads']) {
    if (Array.isArray(data[section])) skipped += data[section].length
  }
  if (Array.isArray(data.readingGoals?.days)) skipped += data.readingGoals.days.length
  if (Array.isArray(data.readingGoals?.finishes)) skipped += data.readingGoals.finishes.length
  if (data.preferences && typeof data.preferences === 'object') skipped += Object.keys(data.preferences).length
  return finishPreview(books, skipped)
}

async function sha256Hex(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes)
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('')
}

function node(tag, text = '', className = '') {
  const element = document.createElement(tag)
  if (text) element.textContent = text
  if (className) element.className = className
  return element
}

class RequestError extends Error {
  constructor(status, code) {
    super(code)
    this.status = status
    this.code = code
  }
}

async function request(path, { body, upload, raw, deviceId, method = 'GET' } = {}) {
  const headers = { Accept: raw ? '*/*' : 'application/json' }
  if (body !== undefined) headers['Content-Type'] = 'application/json'
  if (upload) headers['Content-Type'] = 'application/octet-stream'
  if (deviceId) headers['X-SeaReader-Device'] = deviceId
  const response = await fetch(`/api/v1${path}`, {
    method, headers, body: upload ?? (body === undefined ? undefined : JSON.stringify(body)),
    cache: 'no-store', credentials: 'same-origin', signal: AbortSignal.timeout(upload ? 120_000 : 30_000),
  })
  if (!response.ok) {
    const problem = await response.json().catch(() => ({}))
    throw new RequestError(response.status, problem.error || problem.code || 'failed')
  }
  return raw ? response : response.status === 204 ? null : response.json()
}

function post(path, body) {
  return request(path, { method: 'POST', body })
}

function operation(type, id, baseRev, value, restoredAtRev) {
  return { opId: crypto.randomUUID(), type, id, baseRev, value, ...(restoredAtRev ? { restoredAtRev } : {}) }
}

function downloadBlob(blob, filename) {
  const url = URL.createObjectURL(blob)
  const link = node('a')
  link.href = url
  link.download = filename.replace(/[\\/:*?"<>|]/gu, '-')
  document.body.append(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1_000)
}

function startAccount(root) {
  const copy = JSON.parse(root.dataset.copy)
  const t = (key, fields = {}) => (copy[key] ?? key).replace(/\{(\w+)\}/gu, (_, field) => fields[field] ?? '')
  const locale = document.documentElement.lang || 'zh-Hans'
  const timestamp = new Intl.DateTimeFormat(locale, { dateStyle: 'short', timeStyle: 'short' })
  const get = id => document.getElementById(`account-${id}`)
  const status = get('status')
  const retryButton = get('retry')
  const auth = get('auth')
  const workosForm = get('workos-form')
  const emailForm = get('email-form')
  const codeForm = get('code-form')
  const dashboard = get('dashboard')
  const library = get('library')
  const importForm = get('import')
  const importFile = get('import-file')
  const deleteStart = get('delete-start')
  const deleteConfirm = get('delete-confirm')
  const entities = Object.fromEntries(entityKinds.map(kind => [kind, new Map()]))
  const bookCards = new Map()
  const sessionChannel = typeof BroadcastChannel === 'function' ? new BroadcastChannel('seareader-session') : null
  let email = ''
  let session = null
  let deviceList = []
  let cursor = null
  let busy = false
  let refreshTask
  let retryTask
  let pendingLibraryRender = false
  let importPreview = null
  let availability
  let sessionGeneration = 0

  const accountUrl = new URL(location.href)
  let workosResult = accountUrl.searchParams.get('workos')
  if (workosResult !== null) {
    accountUrl.searchParams.delete('workos')
    history.replaceState(history.state, '', accountUrl)
  }

  function setStatus(key, fields) { status.textContent = key ? t(key, fields) : '' }

  function deviceName() { return `${t('genericDevice')} · ${navigator.platform || 'SeaReader'}`.slice(0, 80) }

  function showEmailForm() {
    emailForm.hidden = false
    codeForm.hidden = true
    codeForm.reset()
    get('code-email').textContent = ''
  }

  function resetImport() {
    importPreview = null
    importForm.reset()
    get('import-summary').textContent = ''
    get('import-books').replaceChildren()
    get('import-selection').hidden = true
    get('import-confirm').hidden = true
    get('import-confirm').disabled = true
  }

  function clearAccount() {
    sessionGeneration++
    session = null
    deviceList = []
    cursor = null
    retryTask = null
    retryButton.hidden = true
    for (const kind of entityKinds) entities[kind].clear()
    bookCards.clear()
    pendingLibraryRender = false
    library.replaceChildren()
    get('devices').replaceChildren()
    get('identity').textContent = ''
    get('last-sync').textContent = ''
    dashboard.hidden = true
    auth.hidden = true
    deleteConfirm.hidden = true
    deleteConfirm.reset()
    get('upload').reset()
    resetImport()
    showEmailForm()
  }

  async function showSignedOut() {
    clearAccount()
    const generation = sessionGeneration
    availability ??= request('/auth/availability').catch(() => undefined)
    const options = await availability
    if (generation !== sessionGeneration) return
    const registrationClosed = options?.registrationOpen === false
    const workosAvailable = options?.workosAvailable === true
    get('auth-intro').hidden = registrationClosed || workosAvailable
    get('registration-closed').hidden = !registrationClosed
    workosForm.hidden = !workosAvailable
    emailForm.hidden = !(options?.emailCodeAvailable ?? !registrationClosed)
    const emailButton = emailForm.querySelector('button[type="submit"]')
    emailButton.classList.toggle('button-primary', !workosAvailable)
    emailButton.classList.toggle('button-secondary', workosAvailable)
    auth.hidden = false
  }

  function showSignedIn(account) {
    session = account
    email = ''
    emailForm.reset()
    codeForm.reset()
    get('code-email').textContent = ''
    auth.hidden = true
    dashboard.hidden = false
    get('identity').textContent = account.email
  }

  function assertActive(account) {
    if (!account || session !== account) throw new RequestError(409, 'session_changed')
  }

  async function authenticated(account, path, options = {}) {
    assertActive(account)
    const result = await request(path, { ...options, deviceId: account.deviceId })
    assertActive(account)
    return result
  }

  async function syncSession() {
    clearAccount()
    const generation = sessionGeneration
    setStatus('loading')
    try {
      const account = await request('/me')
      if (generation !== sessionGeneration) return
      showSignedIn(account)
      await refresh(true, true, account)
      if (generation === sessionGeneration) setStatus('sessionChanged')
    } catch (error) {
      if (generation !== sessionGeneration) return
      if (error.status === 401 || error.code === 'session_changed') {
        await showSignedOut()
        if (!session) setStatus('signedOut')
      } else {
        setStatus(errorMessage(error))
        retryTask = syncSession
        retryButton.hidden = false
      }
    }
  }

  function errorMessage(error) {
    const code = error.code
    if (code === 'invalid_code') return 'invalidCode'
    if (error.status === 429) return 'rateLimited'
    if (code === 'file_too_large') return 'fileLarge'
    if (code === 'file_mismatch') return 'fileMismatch'
    if (code === 'quota_exceeded') return 'quotaExceeded'
    if (code === 'reauth_required') return 'reauthRequired'
    if (code === 'book_replaced') return 'bookReplaced'
    if (code === 'invalid_request') return 'invalid'
    if (error.status === 409) return 'stale'
    return error instanceof RequestError && error.status < 500 ? 'failed' : 'offline'
  }

  async function perform(work, { message = 'working', retry = true, account = session, generation = sessionGeneration } = {}) {
    if (busy || generation !== sessionGeneration || account !== session) return
    busy = true
    root.classList.add('account-working')
    retryTask = null
    retryButton.hidden = true
    setStatus(message)
    try {
      const outcome = await work(account)
      if (generation === sessionGeneration) setStatus(outcome ?? '')
    } catch (error) {
      if (generation !== sessionGeneration) return
      if (error.code === 'session_changed') {
        await syncSession()
      } else if (error.status === 401 && session && error.code !== 'invalid_code' && error.code !== 'reauth_required') {
        await showSignedOut()
        setStatus('signedOut')
      } else {
        setStatus(errorMessage(error))
        if (retry && (!(error instanceof RequestError) || error.status >= 500 || error.status === 429 || error.code === 'upload_in_progress')) {
          retryTask = account === session ? () => perform(work, { message, retry, account, generation }) : syncSession
          retryButton.hidden = false
        }
      }
    } finally {
      busy = false
      root.classList.remove('account-working')
    }
  }

  function button(textKey, action, style = 'secondary') {
    const element = node('button', t(textKey), `button ${style === 'danger' ? 'account-danger' : `button-${style}`}`)
    element.type = 'button'
    element.dataset.action = textKey
    if (action) element.addEventListener('click', action)
    return element
  }

  function textInput(label, name, options = {}) {
    const wrapper = node('label', t(label))
    const input = node(options.multiline ? 'textarea' : 'input')
    input.name = name
    if (options.type) input.type = options.type
    if (options.value !== undefined) input.value = options.value
    if (options.min !== undefined) input.min = options.min
    if (options.max !== undefined) input.max = options.max
    if (options.maxLength !== undefined) input.maxLength = options.maxLength
    if (options.required) input.required = true
    wrapper.append(input)
    return wrapper
  }

  function anchorText(anchor) {
    if (anchor?.type === 'pdf') return t('pdfPage', { page: anchor.page })
    if (anchor?.type === 'txt') return t('txtOffset', { offset: anchor.offset })
    if (anchor?.type === 'epub') return t('epubChapter', { chapter: anchor.chapter + 1 })
    return t('nativePosition')
  }

  function appendAnchor(parent, anchor) {
    parent.append(node('p', anchorText(anchor), 'account-anchor'))
    if (anchor?.context) parent.append(node('blockquote', anchor.context, 'account-excerpt'))
  }

  function detailsWithTitle(key, identifier) {
    const details = node('details', '', 'account-tool')
    if (identifier) details.dataset.details = identifier
    details.append(node('summary', t(key)))
    return details
  }

  function editorForm(key, revision, className) {
    const form = node('form', '', className)
    form.dataset.editor = key
    form.dataset.baseRev = revision
    form.addEventListener('input', () => { form.dataset.dirty = 'true' })
    form.addEventListener('compositionstart', () => { form.dataset.composing = 'true' })
    form.addEventListener('compositionend', () => { delete form.dataset.composing })
    return form
  }

  async function push(account, operations) {
    const output = []
    for (let index = 0; index < operations.length; index += 10) {
      const body = { operations: operations.slice(index, index + 10) }
      const response = await authenticated(account, '/sync/push', { method: 'POST', body })
      if (!Array.isArray(response.results) || response.results.length !== body.operations.length) {
        throw new RequestError(502, 'invalid_sync_response')
      }
      if (response.results.some(result => result.code === 'retry_later')) throw new RequestError(503, 'retry_later')
      output.push(...response.results)
    }
    return output
  }

  async function saveOperation(account, change, complete = 'saved', settle) {
    const [result] = await push(account, [change])
    settle?.(result)
    await refresh(true, false, account)
    if (result.code === 'book_replaced') return 'bookReplaced'
    if (result.status === 'rejected') throw new RequestError(result.code === 'invalid_request' ? 400 : 409, result.code)
    if (result.code === 'progress_conflict') return 'progressConflict'
    return result.status === 'conflict' ? 'stale' : complete
  }

  function positionEditor(book, position) {
    const editor = detailsWithTitle('updatePosition', 'position')
    const form = editorForm('position', position?.rev ?? 0, 'account-form')
    const anchor = position?.anchor
    if (book.format === 'pdf') {
      form.append(textInput('pageInput', 'page', { type: 'number', min: 1, max: maximumCoordinate, value: anchor?.page ?? 1, required: true }))
    } else {
      if (book.format === 'epub') {
        form.append(textInput('chapterInput', 'chapter', { type: 'number', min: 1, max: maximumCoordinate, value: (anchor?.chapter ?? 0) + 1, required: true }))
        form.append(textInput('contextInput', 'context', { value: anchor?.context ?? '', maxLength: 240 }))
      } else {
        form.append(textInput('encodingInput', 'encoding', { value: anchor?.encoding ?? 'utf-8', maxLength: 48, required: true }))
      }
      form.append(textInput('offsetInput', 'offset', { type: 'number', min: 0, max: maximumCoordinate, value: anchor?.offset ?? 0, required: true }))
    }
    const save = button('updatePosition', null, 'primary')
    save.type = 'submit'
    form.append(save)
    form.addEventListener('submit', event => {
      event.preventDefault()
      const values = new FormData(form)
      const next = { type: book.format }
      if (book.format === 'pdf') next.page = Number(values.get('page'))
      else {
        next.offset = Number(values.get('offset'))
        if (book.format === 'txt') {
          next.encoding = normalizedEncoding(values.get('encoding'))
          if (!next.encoding) { setStatus('invalid'); return }
        } else {
          next.chapter = Number(values.get('chapter')) - 1
          const context = String(values.get('context') ?? '')
          if (context.trim()) next.context = context
        }
      }
      const change = operation('progress.set', book.id, Number(form.dataset.baseRev), { bookId: book.id, anchor: next }, book.restoredAtRev)
      perform(account => saveOperation(account, change, 'saved', result => {
        if (result.status === 'applied' || result.status === 'unchanged' || result.code === 'progress_conflict') delete form.dataset.dirty
      }))
    })
    editor.append(form)
    return editor
  }

  function conflictPanel(book, position, conflicts) {
    const panel = node('section', '', 'account-conflicts')
    panel.append(node('h4', t('conflictTitle')))
    const resolve = candidateId => {
      const change = operation('progress.resolve', book.id, position?.rev ?? 0,
        { candidateId, candidateCount: conflicts.length }, book.restoredAtRev)
      perform(account => saveOperation(account, change, 'chosenPosition'))
    }
    if (position) {
      const current = node('div', '', 'account-conflict')
      current.append(node('strong', t('currentPosition')))
      appendAnchor(current, position.anchor)
      current.append(button('usePosition', () => resolve(null)))
      panel.append(current)
    }
    for (const candidate of conflicts) {
      const entry = node('div', '', 'account-conflict')
      entry.append(node('strong', candidate.deviceName || t('genericDevice')))
      appendAnchor(entry, candidate.anchor)
      entry.append(button('usePosition', () => resolve(candidate.id)))
      panel.append(entry)
    }
    return panel
  }

  function bookmarkEditor(book, position, bookmarks) {
    const group = detailsWithTitle('bookmarks', 'bookmarks')
    if (bookmarks.length === 0) group.append(node('p', t('noBookmarks'), 'account-meta'))
    for (const bookmark of bookmarks) {
      const form = editorForm(`bookmark:${bookmark.id}`, bookmark.rev, 'account-form account-bookmark')
      appendAnchor(form, bookmark.anchor)
      form.append(textInput('bookmarkNote', 'label', { value: bookmark.label, maxLength: 240 }))
      const actions = node('div', '', 'actions')
      const save = button('editBookmark', null, 'primary')
      save.type = 'submit'
      actions.append(save, button('deleteBookmark', () => {
        const change = operation('bookmark.delete', bookmark.id, bookmark.rev, { bookId: book.id }, book.restoredAtRev)
        perform(account => saveOperation(account, change))
      }))
      const conflictNotice = node('p', '', 'account-editor-notice')
      conflictNotice.setAttribute('role', 'status')
      form.append(actions, conflictNotice)
      form.addEventListener('submit', event => {
        event.preventDefault()
        const label = cleanedText(new FormData(form).get('label'))
        const change = operation('bookmark.upsert', bookmark.id, Number(form.dataset.baseRev), { bookId: book.id, anchor: bookmark.anchor, label }, book.restoredAtRev)
        perform(account => saveOperation(account, change, 'saved', result => {
          if (result.status === 'applied' || result.status === 'unchanged') {
            delete form.dataset.dirty
            conflictNotice.textContent = ''
          } else if (result.status === 'conflict' && result.entity) {
            form.dataset.dirty = 'true'
            form.dataset.baseRev = result.entity.rev
            conflictNotice.textContent = t('bookmarkConflict', { note: result.entity.label || t('emptyBookmarkNote') })
          }
        }))
      })
      group.append(form)
    }
    const currentKey = position && JSON.stringify(anchorKey(position.anchor))
    if (position && !bookmarks.some(bookmark => JSON.stringify(anchorKey(bookmark.anchor)) === currentKey)) group.append(button('addBookmark', () => {
      const change = operation('bookmark.upsert', crypto.randomUUID(), 0, { bookId: book.id, anchor: position.anchor, label: '' }, book.restoredAtRev)
      perform(account => saveOperation(account, change))
    }))
    return group
  }

  function originalPath(book) { return `/books/${encodeURIComponent(book.id)}/original` }

  function libraryCard(book, bookmarks, conflicts) {
    const position = entities.progress.get(book.id)
    const card = node('article', '', 'account-book')
    card.dataset.book = book.id
    card.dataset.bookGeneration = book.restoredAtRev ?? 0
    const header = node('div', '', 'account-book-heading')
    header.append(node('h3', book.title), node('span', book.format.toUpperCase(), 'account-format'))
    card.append(header)
    if (book.author) card.append(node('p', book.author, 'account-meta'))
    if (!book.hasOriginal) card.append(node('p', t('originalPending'), 'account-meta'))
    if (position) appendAnchor(card, position.anchor)
    else card.append(node('p', t('noPosition'), 'account-meta'))
    if (conflicts.length) card.append(conflictPanel(book, position, conflicts))
    card.append(positionEditor(book, position), bookmarkEditor(book, position, bookmarks))
    const actions = node('div', '', 'actions account-book-actions')
    if (book.hasOriginal) {
      actions.append(button('downloadOriginal', () => perform(async account => {
        const response = await authenticated(account, originalPath(book), { raw: true })
        const blob = await response.blob()
        assertActive(account)
        downloadBlob(blob, `${book.title}.${book.format}`)
        return 'exported'
      })), button('clearOriginal', () => {
        if (!confirm(t('clearOriginalConfirm'))) return
        perform(async account => {
          await authenticated(account, originalPath(book), { method: 'DELETE' })
          await refresh(true, false, account)
          return 'saved'
        })
      }))
    }
    actions.append(button('removeBook', () => {
      if (!confirm(t('removeBookConfirm'))) return
      const change = operation('book.delete', book.id, book.rev, {})
      perform(account => saveOperation(account, change))
    }, 'danger'))
    card.append(actions)
    return card
  }

  function replaceBookCard(before, after) {
    const active = before.contains(document.activeElement) ? document.activeElement : null
    const editor = active?.closest('[data-editor]')?.dataset.editor
    const section = active?.closest('details')?.dataset.details
    const open = new Set([...before.querySelectorAll('details[open]')].map(details => details.dataset.details))
    for (const details of after.querySelectorAll('details')) details.open = open.has(details.dataset.details)
    const drafts = before.dataset.bookGeneration === after.dataset.bookGeneration ? before.querySelectorAll('form[data-dirty]') : []
    for (const form of drafts) {
      const replacement = after.querySelector(`form[data-editor="${CSS.escape(form.dataset.editor)}"]`)
      if (!replacement) continue
      replacement.dataset.dirty = 'true'
      replacement.dataset.baseRev = form.dataset.baseRev
      for (const input of form.querySelectorAll('input[name], textarea[name]')) {
        replacement.elements.namedItem(input.name).value = input.value
      }
      const notice = replacement.querySelector('.account-editor-notice')
      if (notice) notice.textContent = form.querySelector('.account-editor-notice').textContent
    }
    before.replaceWith(after)
    if (!active) return
    const scope = (editor && after.querySelector(`[data-editor="${CSS.escape(editor)}"]`)) ||
      (section && after.querySelector(`[data-details="${CSS.escape(section)}"]`)) || after
    const counterpart = (active.name && scope.querySelector(`[name="${CSS.escape(active.name)}"]`)) ||
      (active.dataset.action && scope.querySelector(`[data-action="${CSS.escape(active.dataset.action)}"]`)) ||
      scope.querySelector('summary, button')
    counterpart?.focus({ preventScroll: true })
  }

  function rowsByBook(kind) {
    const groups = new Map()
    for (const row of entities[kind].values()) {
      if (!groups.has(row.bookId)) groups.set(row.bookId, [])
      groups.get(row.bookId).push(row)
    }
    return groups
  }

  function renderLibrary(force = false) {
    pendingLibraryRender = false
    const bookmarksByBook = rowsByBook('bookmark')
    const conflictsByBook = rowsByBook('conflict')
    const books = [...entities.book.values()].sort((left, right) => left.title.localeCompare(right.title, locale))
    for (const [id, view] of bookCards) {
      if (entities.book.has(id)) continue
      view.card.remove()
      bookCards.delete(id)
    }
    if (books.length === 0) {
      if (!library.querySelector('.account-empty')) library.append(node('p', t('emptyLibrary'), 'account-empty'))
      return
    }
    library.querySelector('.account-empty')?.remove()
    const active = document.activeElement
    const editing = active?.matches('input:not([type]), input[type="text"], input[type="number"], textarea') &&
      active.closest('form[data-editor]:is([data-dirty], [data-composing])')
    let next = library.firstElementChild
    for (const book of books) {
      const current = bookCards.get(book.id)
      const bookmarks = bookmarksByBook.get(book.id) ?? []
      const conflicts = conflictsByBook.get(book.id) ?? []
      const signature = JSON.stringify([book, entities.progress.get(book.id), bookmarks, conflicts])
      let card = current?.card
      if (!force && editing && current && signature !== current.signature &&
          card.dataset.bookGeneration === String(book.restoredAtRev ?? 0) && card.contains(editing)) {
        pendingLibraryRender = true
      } else if (!current || signature !== current.signature) {
        card = libraryCard(book, bookmarks, conflicts)
        if (current) {
          if (next === current.card) next = card
          replaceBookCard(current.card, card)
        }
        bookCards.set(book.id, { card, signature })
      }
      if (card !== next) library.insertBefore(card, next)
      next = card.nextElementSibling
    }
  }

  function renderDevices() {
    const list = get('devices')
    const devices = deviceList.map(device => {
      const item = node('li')
      const details = node('div')
      details.append(node('strong', device.name || t('genericDevice')))
      if (device.isCurrent || device.id === session?.deviceId) details.append(node('p', t('thisDevice'), 'account-meta'))
      else if (Number.isFinite(device.lastSeenAt)) details.append(node('p', timestamp.format(device.lastSeenAt), 'account-meta'))
      item.append(details)
      if (!device.isCurrent && device.id !== session?.deviceId) item.append(button('revokeDevice', () => {
        if (!confirm(t('revokeConfirm'))) return
        perform(async account => {
          await authenticated(account, `/devices/${encodeURIComponent(device.id)}`, { method: 'DELETE' })
          await refresh(false, true, account)
          return 'revoked'
        })
      }))
      return item
    })
    list.replaceChildren(...devices)
  }

  async function readSnapshot(account) {
    const data = await authenticated(account, '/sync/snapshot')
    if (session !== account) return false
    for (const kind of entityKinds) entities[kind] = new Map(data[snapshotSections[kind]].map(row => [row.id, row]))
    cursor = data.cursor
    return true
  }

  async function readChanges(account) {
    let changed = false
    for (;;) {
      let delta
      try { delta = await authenticated(account, `/sync/pull?cursor=${encodeURIComponent(cursor)}`) } catch (error) {
        if (error.status === 410) return readSnapshot(account)
        throw error
      }
      if (session !== account) return false
      for (const change of delta.changes) {
        const rows = entities[change.kind]
        if (!rows) continue
        if (change.entity) rows.set(change.id, change.entity)
        else {
          rows.delete(change.id)
          if (change.kind === 'book') {
            entities.progress.delete(change.id)
            for (const kind of ['bookmark', 'conflict']) {
              for (const row of entities[kind].values()) if (row.bookId === change.id) entities[kind].delete(row.id)
            }
          }
        }
        changed = true
      }
      if (cursor === delta.cursor && delta.hasMore) return readSnapshot(account)
      cursor = delta.cursor
      if (!delta.hasMore) return changed
    }
  }

  async function refresh(full = false, includeDevices = false, account = session) {
    if (refreshTask) {
      if (!full && !includeDevices) return refreshTask
      await refreshTask.catch(() => {})
    }
    assertActive(account)
    const run = (async () => {
      const changed = await (full || cursor === null ? readSnapshot(account) : readChanges(account))
      if (session !== account) return
      if (changed) renderLibrary(full && busy)
      get('last-sync').textContent = t('lastSync', { time: timestamp.format(new Date()) })
      if (includeDevices) {
        const response = await authenticated(account, '/devices')
        if (session !== account) return
        deviceList = response.devices
        renderDevices()
      }
    })()
    refreshTask = run
    try { await run } finally { if (refreshTask === run) refreshTask = undefined }
  }

  async function poll(includeDevices = false) {
    if (!session || document.hidden || busy || refreshTask) return
    const generation = sessionGeneration
    try { await refresh(false, includeDevices) } catch (error) {
      if (generation !== sessionGeneration) return
      if (error.code === 'session_changed') await syncSession()
      else if (error.status === 401) { await showSignedOut(); setStatus('signedOut') }
      else if (!retryTask) setStatus(errorMessage(error))
      return
    }
    if (!retryTask && status.textContent === t('offline')) setStatus('refreshed')
  }

  async function signInCode() {
    const generation = sessionGeneration
    await post('/auth/start', { email, locale })
    if (generation !== sessionGeneration) return
    emailForm.hidden = true
    codeForm.hidden = false
    get('code-email').textContent = t('codeDelivery', { email })
    codeForm.elements.code.focus()
    return 'codeSent'
  }

  workosForm.addEventListener('submit', event => {
    event.preventDefault()
    const generation = sessionGeneration
    perform(async () => {
      const result = await post('/auth/workos/start', { locale, deviceName: deviceName() })
      if (generation !== sessionGeneration) return
      const url = new URL(result?.url)
      if (url.protocol !== 'https:') throw new RequestError(502, 'invalid_redirect')
      location.assign(url.href)
    })
  })
  emailForm.addEventListener('submit', event => {
    event.preventDefault()
    email = emailForm.elements.email.value.trim()
    perform(signInCode)
  })
  get('resend').addEventListener('click', () => perform(signInCode))
  get('email-back').addEventListener('click', () => { showEmailForm(); emailForm.elements.email.focus() })
  codeForm.addEventListener('submit', event => {
    event.preventDefault()
    const code = codeForm.elements.code.value
    const generation = sessionGeneration
    perform(async () => {
      const account = await post('/auth/verify', { email, code, deviceName: deviceName() })
      sessionChannel?.postMessage('session-change')
      if (generation !== sessionGeneration) { await syncSession(); return }
      showSignedIn(account)
      await refresh(true, true, account)
      return 'refreshed'
    }, { retry: false })
  })
  get('sign-out').addEventListener('click', () => perform(async account => {
    await authenticated(account, '/auth/logout', { method: 'POST', body: {} })
    sessionChannel?.postMessage('session-change')
    await showSignedOut()
    if (!session) setStatus('signedOut')
  }))
  get('refresh').addEventListener('click', () => perform(async account => { await refresh(true, true, account); return 'refreshed' }))
  retryButton.addEventListener('click', () => retryTask?.())
  sessionChannel?.addEventListener('message', event => { if (event.data === 'session-change') void syncSession() })
  library.addEventListener('focusout', () => setTimeout(() => { if (pendingLibraryRender) renderLibrary() }, 0))
  addEventListener('focus', () => poll(true))
  addEventListener('online', () => poll(true))
  addEventListener('pageshow', event => { if (event.persisted) poll(true) })
  document.addEventListener('visibilitychange', () => poll(true))
  setInterval(() => poll(), 5_000)

  importFile.addEventListener('change', async () => {
    importPreview = null
    get('import-selection').hidden = true
    get('import-confirm').hidden = true
    get('import-confirm').disabled = true
    get('import-books').replaceChildren()
    const summary = get('import-summary')
    summary.textContent = ''
    const file = importFile.files[0]
    if (!file) return
    if (file.size > maxImportBytes) { summary.textContent = t('importLarge'); return }
    summary.textContent = t('importReading')
    let preview
    try { preview = previewReadingData(JSON.parse(await file.text())) } catch {
      if (importFile.files[0] === file) summary.textContent = t('importBad')
      return
    }
    if (importFile.files[0] !== file) return
    importPreview = preview
    summary.textContent = t('importSummary', {
      books: preview.books.length, records: preview.records, skipped: preview.skipped,
      bookWord: preview.books.length === 1 ? 'book' : 'books', recordWord: preview.records === 1 ? 'record' : 'records',
    })
    get('import-selection').hidden = preview.books.length === 0
    get('import-confirm').hidden = preview.books.length === 0
    get('import-confirm').disabled = preview.books.length === 0
    for (const entry of preview.books) {
      const label = node('label', '', 'account-choice')
      const box = node('input')
      box.type = 'checkbox'
      box.name = 'book'
      box.value = entry.id
      box.checked = true
      label.append(box, node('span', `${entry.book.title} · ${entry.book.format.toUpperCase()}`))
      get('import-books').append(label)
    }
  })

  get('import-books').addEventListener('change', () => {
    get('import-confirm').disabled = !get('import-books').querySelector('input:checked')
  })

  importForm.addEventListener('submit', event => {
    event.preventDefault()
    const selected = new Set(new FormData(importForm).getAll('book'))
    const entries = importPreview?.books.filter(entry => selected.has(entry.id)) ?? []
    const preserveBookmarkIds = importPreview?.preserveBookmarkIds
    if (!entries.length) { get('import-summary').textContent = t('selectBooks'); return }
    let changes
    perform(async account => {
      if (!changes) {
        await refresh(true, false, account)
        const pending = []
        const existingBookmarks = preserveBookmarkIds ? new Set() :
          new Set([...entities.bookmark.values()].map(row => JSON.stringify([row.bookId, anchorKey(row.anchor)])))
        for (const entry of entries) {
          const current = entities.book.get(entry.id)
          if (!current) pending.push(operation('book.upsert', entry.id, 0, entry.book))
          if (entry.progress && !entities.progress.has(entry.id)) pending.push(operation('progress.set', entry.id, 0, entry.progress, current?.restoredAtRev))
          for (const [key, value] of entry.bookmarks) {
            if (!preserveBookmarkIds && existingBookmarks.has(JSON.stringify([entry.id, anchorKey(value.anchor)]))) continue
            const id = preserveBookmarkIds ? key : (await sha256Hex(new TextEncoder().encode(JSON.stringify([entry.id, key])))).slice(0, 32)
            if (!entities.bookmark.has(id)) pending.push(operation('bookmark.upsert', id, 0, value, current?.restoredAtRev))
          }
        }
        changes = pending
      }
      const results = await push(account, changes)
      await refresh(true, false, account)
      resetImport()
      return results.some(result => result.status === 'rejected' || result.status === 'conflict') ? 'importPartial' : 'importComplete'
    })
  })

  const uploadForm = get('upload')
  uploadForm.addEventListener('submit', event => {
    event.preventDefault()
    const file = new FormData(uploadForm).get('book')
    const extension = /\.([^.]+)$/u.exec(file?.name ?? '')
    const format = extension?.[1]?.toLowerCase()
    if (!file?.size || !libraryFormats.has(format)) { setStatus('uploadBad'); return }
    if (file.size > maxOriginalBytes) { setStatus('fileLarge'); return }
    let book
    let create
    let restore
    let prepared = false
    perform(async account => {
      if (!book) {
        const sha256 = await sha256Hex(await file.arrayBuffer())
        const title = cleanedText(file.name.slice(0, extension.index)) || file.name.slice(0, 240)
        book = { id: `${format}:${sha256}`, format, sha256, title }
      }
      if (!prepared) {
        await refresh(true, false, account)
        if (!entities.book.has(book.id)) {
          create = operation('book.upsert', book.id, 0, { format: book.format, sha256: book.sha256, title: book.title })
        }
        prepared = true
      }
      if (create) {
        let [result] = await push(account, [create])
        if (result.code === 'record_deleted' && Number.isSafeInteger(result.rev)) {
          if (!restore) {
            if (!confirm(t('restoreOriginalConfirm'))) return 'uploadCancelled'
            restore = operation('book.restore', book.id, result.rev, create.value)
          }
          const [restored] = await push(account, [restore])
          result = restored
        }
        if (result.status === 'rejected') {
          await refresh(true, false, account)
          if (!entities.book.has(book.id)) throw new RequestError(409, result.code)
        }
      }
      await authenticated(account, originalPath(book), { method: 'PUT', upload: file })
      await refresh(true, false, account)
      uploadForm.reset()
      return 'uploadComplete'
    }, { message: 'uploadProgress' })
  })

  get('export').addEventListener('click', () => perform(async account => {
    const response = await authenticated(account, '/account/export', { raw: true })
    const blob = await response.blob()
    assertActive(account)
    downloadBlob(blob, 'SeaReader-cloud-data.json')
    return 'exported'
  }))
  deleteStart.addEventListener('submit', event => {
    event.preventDefault()
    perform(async account => {
      await authenticated(account, '/auth/reauth/start', { method: 'POST', body: { locale } })
      deleteConfirm.hidden = false
      deleteConfirm.elements.code.focus()
      return 'codeSent'
    })
  })
  deleteConfirm.addEventListener('submit', event => {
    event.preventDefault()
    const code = deleteConfirm.elements.code.value
    let verified = false
    perform(async account => {
      if (!verified) {
        await authenticated(account, '/auth/reauth/verify', { method: 'POST', body: { code } })
        verified = true
      }
      await authenticated(account, '/account', { method: 'DELETE' })
      sessionChannel?.postMessage('session-change')
      await showSignedOut()
      if (!session) setStatus('deleted')
    })
  })

  const generation = sessionGeneration
  perform(async () => {
    let account
    try { account = await request('/me') } catch (error) {
      if (error.status !== 401) throw error
      await showSignedOut()
      if (!session) setStatus(workosResult === 'success' || workosResult === 'failed' ? 'workosFailed' : '')
      return
    }
    if (generation !== sessionGeneration) return
    showSignedIn(account)
    const signedInWithWorkos = workosResult === 'success'
    if (signedInWithWorkos) {
      workosResult = null
      sessionChannel?.postMessage('session-change')
    }
    await refresh(true, true, account)
    return signedInWithWorkos ? 'signedIn' : workosResult === 'failed' ? 'workosFailed' : 'refreshed'
  }, { message: 'loading' })
}

if (typeof document !== 'undefined') {
  const root = document.querySelector('[data-account]')
  if (root) startAccount(root)
}
