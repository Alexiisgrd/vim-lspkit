" autoload/lspkit/server.vim - the language servers: one client for each
" server and project root, the documents it knows, the requests
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

let s:clients = {}    " 'name|root' -> client
let s:timers = {}     " bufnr -> timer of the pending didChange

let s:language_ids = {'sh': 'shellscript', 'bash': 'shellscript', 'cs': 'csharp',
      \ 'eruby': 'erb', 'terraform-vars': 'terraform-vars', 'objc': 'objective-c',
      \ 'objcpp': 'objective-cpp', 'tex': 'latex', 'text': 'plaintext'}

" ------------------------------------------------------------- clients

" Start the servers of buffer {buf} and give them the file.
function! lspkit#server#attach(buf) abort
  if !lspkit#enabled(a:buf)
    return
  endif
  let path = fnamemodify(bufname(a:buf), ':p')
  for [name, tool, exe] in lspkit#registry#for_buffer(a:buf, 'server')
    let root = lspkit#registry#root(tool, path)
    let key = name . '|' . root
    let client = get(s:clients, key, {})
    if empty(client) || client.status ==# 'exited' || client.status ==# 'failed'
      if !empty(client) && get(client, 'failures', 0) >= 3
        continue
      endif
      let client = s:start(key, name, tool, exe, root, empty(client) ? 0 : client.failures)
    endif
    if !has_key(client.docs, a:buf)
      let client.docs[a:buf] = {'uri': lspkit#pos#uri(path), 'version': 0, 'tick': -1,
            \ 'ft': getbufvar(a:buf, '&filetype'), 'opened': 0}
      call s:open(client, a:buf)
    endif
  endfor
endfunction

function! s:start(key, name, tool, exe, root, failures) abort
  let client = {'key': a:key, 'name': a:name, 'tool': a:tool, 'root': a:root, 'exe': a:exe,
        \ 'status': 'starting', 'docs': {}, 'capabilities': {}, 'encoding': 'utf-16',
        \ 'conn': {}, 'failures': a:failures, 'stopping': 0, 'stderr': [], 'messages': []}
  let s:clients[a:key] = client
  let handlers = {'notification': function('s:on_notification', [client]),
        \ 'request': function('s:on_request', [client]),
        \ 'exit': function('s:on_exit', [client]),
        \ 'stderr': function('s:on_stderr', [client])}
  let cmd = [a:exe] + a:tool.cmd[1:]
  call lspkit#log#write(a:name . ': start ' . join(cmd) . ' in ' . a:root)
  let client.conn = lspkit#rpc#start(cmd, a:root, handlers)
  if empty(client.conn)
    let client.status = 'failed'
    let client.failures += 1
    call s:message(client, 'cannot start ' . join(cmd))
    return client
  endif
  let params = {'processId': getpid(),
        \ 'clientInfo': {'name': 'vim-lspkit', 'version': lspkit#version()},
        \ 'rootUri': lspkit#pos#uri(a:root), 'rootPath': a:root,
        \ 'workspaceFolders': [{'uri': lspkit#pos#uri(a:root), 'name': fnamemodify(a:root, ':t')}],
        \ 'capabilities': s:capabilities(), 'trace': 'off'}
  if has_key(a:tool, 'init_options')
    let params.initializationOptions = a:tool.init_options
  endif
  call lspkit#rpc#request(client.conn, 'initialize', params,
        \ function('s:on_initialize', [client]))
  return client
endfunction

function! s:capabilities() abort
  let markup = ['plaintext', 'markdown']
  return {
        \ 'general': {'positionEncodings': ['utf-8', 'utf-16']},
        \ 'workspace': {'applyEdit': v:true, 'configuration': v:true, 'workspaceFolders': v:true,
        \   'workspaceEdit': {'documentChanges': v:true}, 'symbol': {}},
        \ 'textDocument': {
        \   'synchronization': {'didSave': v:true, 'willSave': v:false, 'willSaveWaitUntil': v:false},
        \   'completion': {'contextSupport': v:true, 'completionItem': {
        \     'snippetSupport': v:false, 'documentationFormat': markup,
        \     'labelDetailsSupport': v:true, 'deprecatedSupport': v:true}},
        \   'hover': {'contentFormat': markup},
        \   'signatureHelp': {'signatureInformation': {'documentationFormat': markup,
        \     'parameterInformation': {'labelOffsetSupport': v:true}}},
        \   'definition': {'linkSupport': v:true}, 'declaration': {'linkSupport': v:true},
        \   'typeDefinition': {'linkSupport': v:true}, 'implementation': {'linkSupport': v:true},
        \   'references': {}, 'documentHighlight': {},
        \   'documentSymbol': {'hierarchicalDocumentSymbolSupport': v:true},
        \   'formatting': {}, 'rangeFormatting': {}, 'rename': {'prepareSupport': v:true},
        \   'codeAction': {'codeActionLiteralSupport': {'codeActionKind': {'valueSet':
        \     ['', 'quickfix', 'refactor', 'source', 'source.fixAll', 'source.organizeImports']}}},
        \   'publishDiagnostics': {'relatedInformation': v:false}},
        \ 'window': {'workDoneProgress': v:false, 'showMessage': {}}}
endfunction

function! s:on_initialize(client, result, error) abort
  let client = a:client
  if a:error isnot v:null || type(a:result) != v:t_dict
    let client.status = 'failed'
    let client.failures += 1
    call s:message(client, 'did not start: ' . s:error_text(a:error))
    call lspkit#rpc#stop(client.conn)
    return
  endif
  let client.capabilities = get(a:result, 'capabilities', {})
  let client.server_info = get(a:result, 'serverInfo', {})
  let client.encoding = get(client.tool, 'encoding', get(client.capabilities, 'positionEncoding', 'utf-16'))
  let client.status = 'running'
  let client.failures = 0
  call lspkit#rpc#notify(client.conn, 'initialized', {})
  if has_key(client.tool, 'settings')
    call lspkit#rpc#notify(client.conn, 'workspace/didChangeConfiguration',
          \ {'settings': client.tool.settings})
  endif
  for buf in keys(client.docs)
    call s:open(client, str2nr(buf))
  endfor
  " The linters this server replaces stop.
  for buf in keys(client.docs)
    call lspkit#lint#run(str2nr(buf))
  endfor
endfunction

function! s:open(client, buf) abort
  if a:client.status !=# 'running' || !bufexists(a:buf)
    return
  endif
  let doc = a:client.docs[a:buf]
  if doc.opened
    return
  endif
  let doc.opened = 1
  let doc.version = 1
  let doc.tick = getbufvar(a:buf, 'changedtick')
  let tool = a:client.tool
  let lang = get(get(tool, 'language_id', {}), doc.ft, get(s:language_ids, doc.ft, doc.ft))
  call lspkit#rpc#notify(a:client.conn, 'textDocument/didOpen', {'textDocument': {
        \ 'uri': doc.uri, 'languageId': lang, 'version': doc.version, 'text': s:text(a:buf)}})
endfunction

function! s:text(buf) abort
  let lines = getbufline(a:buf, 1, '$')
  return join(lines, "\n") . (getbufvar(a:buf, '&eol') || getbufvar(a:buf, '&fixeol') ? "\n" : '')
endfunction

" The running clients of buffer {buf}.
function! lspkit#server#for_buffer(buf) abort
  return filter(values(s:clients), 'has_key(v:val.docs, a:buf) && v:val.status ==# "running"')
endfunction

" All the clients, for :LspkitInfo.
function! lspkit#server#clients() abort
  return values(s:clients)
endfunction

" The buffer of {uri}, or -1 when it is not loaded.
function! lspkit#server#buffer(uri) abort
  for client in values(s:clients)
    for [buf, doc] in items(client.docs)
      if doc.uri ==# a:uri
        return str2nr(buf)
      endif
    endfor
  endfor
  let path = lspkit#pos#path(a:uri)
  if path ==# ''
    return -1
  endif
  let real = resolve(path)
  for buf in range(1, bufnr('$'))
    if bufloaded(buf) && resolve(fnamemodify(bufname(buf), ':p')) ==# real
      return buf
    endif
  endfor
  return -1
endfunction

" ------------------------------------------------------------ documents

" The buffer changed: tell its servers after a pause in typing.
function! lspkit#server#changed(buf) abort
  if empty(lspkit#server#for_buffer(a:buf))
    return
  endif
  if has_key(s:timers, a:buf)
    call timer_stop(s:timers[a:buf])
  endif
  let s:timers[a:buf] = timer_start(get(g:, 'lspkit_change_delay', 200),
        \ function('s:on_change_timer', [a:buf]))
endfunction

function! s:on_change_timer(buf, timer) abort
  if has_key(s:timers, a:buf)
    call remove(s:timers, a:buf)
  endif
  call lspkit#server#flush(a:buf)
endfunction

" Send the changes of buffer {buf} now (before a request: the positions
" must be those of the text the server knows).
function! lspkit#server#flush(buf) abort
  if has_key(s:timers, a:buf)
    call timer_stop(remove(s:timers, a:buf))
  endif
  if !bufexists(a:buf)
    return
  endif
  let tick = getbufvar(a:buf, 'changedtick')
  for client in lspkit#server#for_buffer(a:buf)
    let doc = client.docs[a:buf]
    if !doc.opened
      call s:open(client, a:buf)
      continue
    endif
    if doc.tick == tick || s:sync_kind(client) == 0
      continue
    endif
    let doc.tick = tick
    let doc.version += 1
    " The whole text: valid whatever kind of synchronization the server
    " asked for.
    call lspkit#rpc#notify(client.conn, 'textDocument/didChange', {
          \ 'textDocument': {'uri': doc.uri, 'version': doc.version},
          \ 'contentChanges': [{'text': s:text(a:buf)}]})
  endfor
endfunction

function! s:sync_kind(client) abort
  let sync = get(a:client.capabilities, 'textDocumentSync', 1)
  return type(sync) == v:t_dict ? get(sync, 'change', 0) : sync
endfunction

function! lspkit#server#saved(buf) abort
  for client in lspkit#server#for_buffer(a:buf)
    let sync = get(client.capabilities, 'textDocumentSync', 1)
    let save = type(sync) == v:t_dict ? get(sync, 'save', 0) : 1
    if save is v:false || save is 0
      continue
    endif
    call lspkit#server#flush(a:buf)
    let params = {'textDocument': {'uri': client.docs[a:buf].uri}}
    if type(save) == v:t_dict && get(save, 'includeText', v:false) is v:true
      let params.text = s:text(a:buf)
    endif
    call lspkit#rpc#notify(client.conn, 'textDocument/didSave', params)
  endfor
endfunction

" The buffer is gone, or its file type changed: its servers forget it.
function! lspkit#server#detach(buf) abort
  if has_key(s:timers, a:buf)
    call timer_stop(remove(s:timers, a:buf))
  endif
  for client in values(s:clients)
    if has_key(client.docs, a:buf)
      let doc = remove(client.docs, a:buf)
      if doc.opened && client.status ==# 'running'
        call lspkit#rpc#notify(client.conn, 'textDocument/didClose',
              \ {'textDocument': {'uri': doc.uri}})
      endif
    endif
  endfor
endfunction

" ------------------------------------------------------------- requests

" The first running client of buffer {buf} that has {capability} (a key of
" the capabilities of the server, like 'hoverProvider'), or {}.
function! lspkit#server#with(buf, capability) abort
  for client in lspkit#server#for_buffer(a:buf)
    let value = get(client.capabilities, a:capability, v:false)
    if value isnot v:false && value isnot v:null && value isnot 0
      return client
    endif
  endfor
  return {}
endfunction

" Send {method} to {client} for buffer {buf}, after its changes. {params}
" may be a Funcref, called with the client. Return the id of the request.
function! lspkit#server#request(client, buf, method, params, Callback) abort
  call lspkit#server#flush(a:buf)
  let Params = a:params
  let params = type(Params) == v:t_func ? Params(a:client) : Params
  return lspkit#rpc#request(a:client.conn, a:method, params, a:Callback)
endfunction

" The identifier and the position of the cursor, for {client}.
function! lspkit#server#position(client) abort
  return {'textDocument': {'uri': a:client.docs[bufnr('%')].uri},
        \ 'position': lspkit#pos#cursor(a:client.encoding)}
endfunction

" ------------------------------------------------------ stop and restart

" Stop the clients whose name is {name} ('' for all of them).
function! lspkit#server#stop(name) abort
  for client in values(s:clients)
    if a:name !=# '' && client.name !=# a:name
      continue
    endif
    let client.stopping = 1
    if client.status ==# 'running'
      let conn = client.conn
      call lspkit#rpc#request(conn, 'shutdown', v:null,
            \ {result, error -> lspkit#rpc#notify(conn, 'exit', v:null)})
      " A server that does not exit by itself is stopped after a second.
      call timer_start(1000, {t -> lspkit#rpc#stop(conn)})
    elseif !empty(client.conn)
      call lspkit#rpc#stop(client.conn)
    endif
    call s:forget(client)
    call remove(s:clients, client.key)
  endfor
endfunction

" Stop the servers of buffer {buf} and start them again.
function! lspkit#server#restart(buf) abort
  let names = map(filter(values(s:clients), 'has_key(v:val.docs, a:buf)'), 'v:val.name')
  let bufs = []
  for client in filter(values(s:clients), 'index(names, v:val.name) >= 0')
    call extend(bufs, map(keys(client.docs), 'str2nr(v:val)'))
  endfor
  for name in names
    call lspkit#server#stop(name)
  endfor
  for buf in uniq(sort(add(bufs, a:buf), 'n'))
    call lspkit#server#attach(buf)
  endfor
endfunction

" Forget the diagnostics of {client}.
function! s:forget(client) abort
  for buf in keys(a:client.docs)
    call lspkit#diag#set(str2nr(buf), 'server:' . a:client.name, [])
  endfor
endfunction

" -------------------------------------------- what the servers send us

function! s:on_exit(client, conn, status) abort
  let client = a:client
  if client.stopping
    return
  endif
  let client.status = 'exited'
  let client.failures += 1
  let client.exit_status = a:status
  call s:forget(client)
  call s:message(client, 'stopped (exit ' . a:status . ')' . (empty(client.stderr) ? ''
        \ : ': ' . client.stderr[-1]))
  " Linters stand in for it.
  for buf in keys(client.docs)
    let client.docs[buf].opened = 0
    call lspkit#lint#run(str2nr(buf))
  endfor
endfunction

function! s:on_stderr(client, conn, text) abort
  for line in split(a:text, "\n")
    call add(a:client.stderr, line)
    call lspkit#log#write(a:client.name . ' (stderr): ' . line)
  endfor
  if len(a:client.stderr) > 50
    call remove(a:client.stderr, 0, len(a:client.stderr) - 51)
  endif
endfunction

function! s:on_notification(client, conn, method, params) abort
  if a:method ==# 'textDocument/publishDiagnostics'
    call s:diagnostics(a:client, a:params)
  elseif a:method ==# 'window/showMessage'
    let type = get(a:params, 'type', 3)
    call add(a:client.messages, a:params.message)
    if type <= get(g:, 'lspkit_message_level', 2)
      call s:message(a:client, a:params.message, type)
    endif
  elseif a:method ==# 'window/logMessage'
    call lspkit#log#write(a:client.name . ': ' . get(a:params, 'message', ''))
  endif
endfunction

function! s:diagnostics(client, params) abort
  let buf = lspkit#server#buffer(get(a:params, 'uri', ''))
  if buf < 0
    return
  endif
  let lines = getbufline(buf, 1, '$')
  let enc = a:client.encoding
  let diags = []
  for d in get(a:params, 'diagnostics', [])
    let [lnum, col] = lspkit#pos#to_vim(lines, d.range.start, enc)
    let [end_lnum, end_col] = lspkit#pos#to_vim(lines, d.range.end, enc)
    if end_lnum == lnum && end_col <= col
      let end_col = col + 1
    endif
    let code = get(d, 'code', '')
    let code = code is v:null ? '' : type(code) == v:t_string ? code : string(code)
    let message = get(d, 'message', '')
    call add(diags, {'lnum': lnum, 'col': col, 'end_lnum': end_lnum, 'end_col': end_col,
          \ 'severity': get(d, 'severity', 1) is v:null ? 1 : get(d, 'severity', 1),
          \ 'code': code,
          \ 'message': message, 'source': a:client.name, 'lsp': d})
  endfor
  call lspkit#diag#set(buf, 'server:' . a:client.name, diags)
endfunction

function! s:on_request(client, conn, id, method, params) abort
  let conn = a:conn
  if a:method ==# 'workspace/configuration'
    let settings = get(a:client.tool, 'settings', {})
    let res = []
    for item in get(a:params, 'items', [])
      let value = settings
      for part in split(get(item, 'section', ''), '\.')
        let value = type(value) == v:t_dict ? get(value, part, v:null) : v:null
      endfor
      call add(res, value)
    endfor
    call lspkit#rpc#respond(conn, a:id, res)
  elseif a:method ==# 'workspace/applyEdit'
    let ok = lspkit#edit#workspace(a:params.edit, a:client.encoding)
    call lspkit#rpc#respond(conn, a:id, {'applied': ok ? v:true : v:false})
  elseif a:method ==# 'workspace/workspaceFolders'
    call lspkit#rpc#respond(conn, a:id, [{'uri': lspkit#pos#uri(a:client.root),
          \ 'name': fnamemodify(a:client.root, ':t')}])
  elseif a:method =~# '^\%(client/\%(un\)\=registerCapability\|window/workDoneProgress/create\|window/showMessageRequest\)$'
    call lspkit#rpc#respond(conn, a:id, v:null)
  else
    call lspkit#rpc#respond(conn, a:id, v:null, {'code': -32601, 'message': 'method not found'})
  endif
endfunction

function! s:message(client, text, ...) abort
  let type = a:0 ? a:1 : 1
  call lspkit#log#write(a:client.name . ': ' . a:text)
  execute 'echohl' (type == 1 ? 'ErrorMsg' : type == 2 ? 'WarningMsg' : 'None')
  echomsg 'lspkit: ' . a:client.name . ': ' . a:text
  echohl None
endfunction

function! s:error_text(error) abort
  return type(a:error) == v:t_dict ? get(a:error, 'message', string(a:error)) : 'no answer'
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
