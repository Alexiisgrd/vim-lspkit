" autoload/lspkit/rpc.vim - JSON-RPC over the standard input and output of a
" job, with the "Content-Length" headers of the Language Server Protocol.
" License: MIT (see LICENSE)
"
" Vim 8.0 has no "lsp" channel mode: the channel is raw and the messages are
" cut out of the stream here.

let s:save_cpo = &cpo
set cpo&vim

let s:conns = {}      " id -> connection
let s:next_conn = 1

" Start {cmd} (a list) in {cwd} and talk JSON-RPC with it. {handlers}:
"   'notification': function(conn, method, params)
"   'request':      function(conn, id, method, params) (requests of the server)
"   'exit':         function(conn, status)
"   'stderr':       function(conn, text)
" Return the connection, or {} when the job cannot start.
function! lspkit#rpc#start(cmd, cwd, handlers) abort
  let conn = {'id': s:next_conn, 'cmd': a:cmd, 'buffer': '', 'next_id': 1,
        \ 'pending': {}, 'handlers': a:handlers, 'job': v:null, 'alive': 0}
  let s:next_conn += 1
  let opts = {'in_mode': 'raw', 'out_mode': 'raw', 'err_mode': 'raw',
        \ 'out_cb': function('s:on_out', [conn.id]),
        \ 'err_cb': function('s:on_err', [conn.id]),
        \ 'close_cb': function('s:on_close', [conn.id]),
        \ 'exit_cb': function('s:on_exit', [conn.id])}
  let cmd = a:cmd
  if a:cwd !=# '' && isdirectory(a:cwd)
    if has('patch-8.0.0902')
      let opts.cwd = a:cwd
    elseif has('unix')
      " No "cwd" for job_start() before 8.0.0902: let a shell change it.
      let cmd = ['/bin/sh', '-c', 'cd "$0" && exec "$@"', a:cwd] + cmd
    endif
  endif
  try
    let conn.job = job_start(cmd, opts)
  catch
    let conn.job = v:null
  endtry
  if type(conn.job) != v:t_job || job_status(conn.job) !=# 'run'
    return {}
  endif
  let conn.alive = 1
  let s:conns[conn.id] = conn
  return conn
endfunction

function! s:send(conn, msg) abort
  if !a:conn.alive
    return 0
  endif
  let body = json_encode(a:msg)
  call lspkit#log#write('-> ' . body)
  try
    call ch_sendraw(job_getchannel(a:conn.job),
          \ 'Content-Length: ' . strlen(body) . "\r\n\r\n" . body)
  catch
    return 0
  endtry
  return 1
endfunction

" Send a request; {Callback}(result, error) is called with the answer.
" Return the id of the request, or 0 when it could not be sent.
function! lspkit#rpc#request(conn, method, params, Callback) abort
  let id = a:conn.next_id
  let a:conn.next_id += 1
  let a:conn.pending[id] = a:Callback
  let msg = {'jsonrpc': '2.0', 'id': id, 'method': a:method, 'params': a:params}
  if !s:send(a:conn, msg)
    call remove(a:conn.pending, id)
    return 0
  endif
  return id
endfunction

function! lspkit#rpc#notify(conn, method, params) abort
  return s:send(a:conn, {'jsonrpc': '2.0', 'method': a:method, 'params': a:params})
endfunction

" Answer a request of the server.
function! lspkit#rpc#respond(conn, id, result, ...) abort
  let msg = {'jsonrpc': '2.0', 'id': a:id}
  if a:0
    let msg.error = a:1
  else
    let msg.result = a:result
  endif
  return s:send(a:conn, msg)
endfunction

" Forget the answer of request {id}.
function! lspkit#rpc#cancel(conn, id) abort
  if has_key(a:conn.pending, a:id)
    call remove(a:conn.pending, a:id)
    call lspkit#rpc#notify(a:conn, '$/cancelRequest', {'id': a:id})
  endif
endfunction

" Wait at most {timeout} milliseconds for the answer of request {id}.
" Return 1 when it came.
function! lspkit#rpc#wait(conn, id, timeout) abort
  let start = reltime()
  while has_key(a:conn.pending, a:id) && a:conn.alive
    if reltimefloat(reltime(start)) * 1000 > a:timeout
      return 0
    endif
    " Let the channel deliver what came.
    sleep 5m
    if has_key(a:conn.pending, a:id)
      call lspkit#rpc#poll()
    endif
  endwhile
  return !has_key(a:conn.pending, a:id)
endfunction

" Read what the servers sent and did not reach the callbacks yet. Without a
" terminal (vim -es), Vim 8.0 does not call the callbacks of the channels
" while it sleeps; job_status() also notices a job that exited.
function! lspkit#rpc#poll() abort
  for conn in values(s:conns)
    if !conn.alive
      continue
    endif
    let channel = job_getchannel(conn.job)
    if ch_status(channel) ==# 'open'
      let data = ch_readraw(channel, {'timeout': 0})
      if data !=# ''
        call s:on_out(conn.id, channel, data)
      endif
    endif
    call job_status(conn.job)
  endfor
endfunction

function! lspkit#rpc#stop(conn) abort
  if a:conn.alive && type(a:conn.job) == v:t_job
    call job_stop(a:conn.job)
  endif
endfunction

function! s:on_err(id, channel, text) abort
  let conn = get(s:conns, a:id, {})
  if !empty(conn) && has_key(conn.handlers, 'stderr')
    call conn.handlers.stderr(conn, a:text)
  endif
endfunction

" The output is closed: the job ends. Vim 8.0 calls exit_cb only when
" job_status() looks at the job.
function! s:on_close(id, channel) abort
  call s:check_exit(a:id, -1)
endfunction

function! s:check_exit(id, timer) abort
  let conn = get(s:conns, a:id, {})
  if empty(conn)
    return
  endif
  if job_status(conn.job) ==# 'run'
    call timer_start(50, function('s:check_exit', [a:id]))
  elseif has_key(s:conns, a:id)
    call s:on_exit(a:id, conn.job, job_info(conn.job).exitval)
  endif
endfunction

function! s:on_exit(id, job, status) abort
  let conn = get(s:conns, a:id, {})
  if empty(conn)
    return
  endif
  let conn.alive = 0
  call remove(s:conns, a:id)
  " Requests that will never get an answer.
  for [id, Callback] in items(conn.pending)
    call s:call(Callback, v:null, {'code': -32099, 'message': 'server exited'})
  endfor
  let conn.pending = {}
  if has_key(conn.handlers, 'exit')
    call conn.handlers.exit(conn, a:status)
  endif
endfunction

function! s:on_out(id, channel, text) abort
  let conn = get(s:conns, a:id, {})
  if empty(conn)
    return
  endif
  let conn.buffer .= a:text
  while 1
    let sep = stridx(conn.buffer, "\r\n\r\n")
    if sep < 0
      return
    endif
    let header = strpart(conn.buffer, 0, sep)
    let len = str2nr(matchstr(header, '\c\<content-length:\s*\zs\d\+'))
    let start = sep + 4
    if strlen(conn.buffer) < start + len
      return
    endif
    let body = strpart(conn.buffer, start, len)
    let conn.buffer = strpart(conn.buffer, start + len)
    call lspkit#log#write('<- ' . body)
    try
      let msg = json_decode(body)
    catch
      continue
    endtry
    if type(msg) == v:t_dict
      call s:dispatch(conn, msg)
    endif
  endwhile
endfunction

function! s:dispatch(conn, msg) abort
  let msg = a:msg
  if has_key(msg, 'method')
    let params = get(msg, 'params', {})
    if has_key(msg, 'id')
      if has_key(a:conn.handlers, 'request')
        call a:conn.handlers.request(a:conn, msg.id, msg.method, params)
      else
        call lspkit#rpc#respond(a:conn, msg.id, v:null,
              \ {'code': -32601, 'message': 'method not found'})
      endif
    elseif has_key(a:conn.handlers, 'notification')
      call a:conn.handlers.notification(a:conn, msg.method, params)
    endif
  elseif has_key(msg, 'id') && has_key(a:conn.pending, msg.id)
    let Callback = remove(a:conn.pending, msg.id)
    call s:call(Callback, get(msg, 'result', v:null), get(msg, 'error', v:null))
  endif
endfunction

function! s:call(Callback, result, error) abort
  try
    call a:Callback(a:result, a:error)
  catch
    call lspkit#log#write('callback error: ' . v:exception . ' at ' . v:throwpoint)
  endtry
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
