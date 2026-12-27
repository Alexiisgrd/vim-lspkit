" autoload/lspkit.vim - vim-lspkit: the events of the buffers, :LspkitInfo,
" :LspkitLog, the status line
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

let s:lint_timers = {}

function! lspkit#version() abort
  return '0.1.0'
endfunction

" Does vim-lspkit work on buffer {buf}? Not when g:lspkit_enabled or
" b:lspkit_enabled is 0, not on special buffers (help, quickfix...), not on
" files too big (g:lspkit_max_size bytes).
function! lspkit#enabled(buf) abort
  if !get(g:, 'lspkit_enabled', 1) || !getbufvar(a:buf, 'lspkit_enabled', 1)
    return 0
  endif
  if getbufvar(a:buf, '&buftype') !=# '' || bufname(a:buf) ==# ''
    return 0
  endif
  if bufname(a:buf) =~# '^\a\+://'
    return 0
  endif
  let size = getfsize(bufname(a:buf))
  return size <= get(g:, 'lspkit_max_size', 2000000)
endfunction

" ------------------------------------------------------------- events

" The buffer is shown or got its file type: servers and linters.
function! lspkit#on_enter(buf) abort
  if !lspkit#enabled(a:buf)
    return
  endif
  call lspkit#server#attach(a:buf)
  if getbufvar(a:buf, 'lspkit_linted', -1) == -1
    call setbufvar(a:buf, 'lspkit_linted', 0)
    call lspkit#lint#run(a:buf)
  endif
  if get(g:, 'lspkit_omnifunc', 1) && getbufvar(a:buf, '&omnifunc') ==# ''
        \ && !empty(lspkit#server#for_buffer(a:buf) + s:starting(a:buf))
    call setbufvar(a:buf, '&omnifunc', 'lspkit#complete#omnifunc')
  endif
  call lspkit#diag#refresh_window()
endfunction

function! s:starting(buf) abort
  return filter(lspkit#server#clients(), 'has_key(v:val.docs, a:buf)')
endfunction

" The file type changed: the servers of the old one forget the buffer.
function! lspkit#on_filetype(buf) abort
  let ft = getbufvar(a:buf, '&filetype')
  for client in lspkit#server#clients()
    if has_key(client.docs, a:buf) && client.docs[a:buf].ft !=# ft
      call lspkit#server#detach(a:buf)
      break
    endif
  endfor
  call setbufvar(a:buf, 'lspkit_linted', -1)
  call lspkit#on_enter(a:buf)
endfunction

function! lspkit#on_change(buf) abort
  if !lspkit#enabled(a:buf)
    return
  endif
  call lspkit#server#changed(a:buf)
  if get(g:, 'lspkit_lint_on_change', 1)
    if has_key(s:lint_timers, a:buf)
      call timer_stop(s:lint_timers[a:buf])
    endif
    let s:lint_timers[a:buf] = timer_start(get(g:, 'lspkit_lint_delay', 500),
          \ function('s:on_lint_timer', [a:buf]))
  endif
endfunction

function! s:on_lint_timer(buf, timer) abort
  if has_key(s:lint_timers, a:buf)
    call remove(s:lint_timers, a:buf)
  endif
  " Not while typing: when Insert mode ends.
  if mode() ==# 'i' && bufnr('%') == a:buf
    call setbufvar(a:buf, 'lspkit_lint_pending', 1)
    return
  endif
  call lspkit#lint#run(a:buf)
endfunction

function! lspkit#on_insert_leave(buf) abort
  call lspkit#complete#leave()
  if getbufvar(a:buf, 'lspkit_lint_pending', 0)
    call setbufvar(a:buf, 'lspkit_lint_pending', 0)
    call lspkit#lint#run(a:buf)
  endif
endfunction

function! lspkit#on_write(buf) abort
  if !lspkit#enabled(a:buf)
    return
  endif
  call lspkit#server#saved(a:buf)
  call lspkit#lint#run(a:buf)
endfunction

function! lspkit#on_delete(buf) abort
  call lspkit#server#detach(a:buf)
  call lspkit#lint#forget(a:buf)
  call lspkit#diag#clear(a:buf)
endfunction

" :LspkitEnable, :LspkitDisable, :LspkitToggle ({bang}: this buffer only).
function! lspkit#set_enabled(on, buffer) abort
  let on = a:on < 0 ? !(a:buffer ? get(b:, 'lspkit_enabled', 1) : get(g:, 'lspkit_enabled', 1)) : a:on
  if a:buffer
    let b:lspkit_enabled = on
    let bufs = [bufnr('%')]
  else
    let g:lspkit_enabled = on
    let bufs = filter(range(1, bufnr('$')), 'bufloaded(v:val)')
  endif
  for buf in bufs
    if on
      call setbufvar(buf, 'lspkit_linted', -1)
      call lspkit#on_enter(buf)
    else
      call lspkit#server#detach(buf)
      call lspkit#diag#clear(buf)
    endif
  endfor
  if !on && !a:buffer
    call lspkit#server#stop('')
  endif
  echo 'lspkit: ' . (on ? 'on' : 'off') . (a:buffer ? ' for this buffer' : '')
endfunction

" Used by vim-tuner when an option changes.
function! lspkit#refresh() abort
  call lspkit#diag#show(bufnr('%'))
endfunction

" ---------------------------------------------------- the status line

" "E:2 W:1" for the status line: the errors and warnings of the buffer, ''
" when there are none.
function! lspkit#statusline() abort
  let [e, w, i, h] = lspkit#diag#count(bufnr('%'))
  let parts = []
  if e
    call add(parts, 'E:' . e)
  endif
  if w
    call add(parts, 'W:' . w)
  endif
  return join(parts)
endfunction

" The same for vim-status-quo: '' when the tabs of vim-keeping-tabs show them.
function! lspkit#statusquo() abort
  return exists('*keepingtabs#problems_shown') && keepingtabs#problems_shown()
        \ ? '' : lspkit#statusline()
endfunction

" ------------------------------------------------------------- :LspkitInfo

function! lspkit#info() abort
  let buf = bufnr('%')
  let ft = &filetype
  let lines = ['vim-lspkit ' . lspkit#version() . (get(g:, 'lspkit_enabled', 1) ? '' : ' (off)'),
        \ 'File type: ' . (ft ==# '' ? '(none)' : ft)
        \ . (lspkit#enabled(buf) ? '' : '   (lspkit does not work on this buffer)'), '']
  let all = lspkit#registry#all()
  call add(lines, 'Language servers:')
  let found = 0
  for client in lspkit#server#clients()
    if has_key(client.docs, buf)
      let found = 1
      let info = get(client, 'server_info', {})
      call add(lines, printf('  %s: %s%s', client.name, client.status,
            \ empty(info) ? '' : ' (' . get(info, 'name', '') . ' ' . get(info, 'version', '') . ')'))
      call add(lines, '    command: ' . join([fnamemodify(client.exe, ':~')] + client.tool.cmd[1:]))
      call add(lines, '    root:    ' . fnamemodify(client.root, ':~'))
      call add(lines, '    can:     ' . join(s:features(client.capabilities), ', '))
    endif
  endfor
  let known = s:known(all, 'server', ft)
  if !found
    call add(lines, '  none running')
  endif
  if !empty(known)
    call add(lines, '  for ' . ft . ': ' . join(known, ', '))
  endif
  call add(lines, '')
  call add(lines, 'Linters:')
  let status = lspkit#lint#status(buf)
  for [name, run] in items(status)
    call add(lines, printf('  %s: %s%s', name, run.status,
          \ has_key(run, 'count') ? ', ' . run.count . ' found' : ''))
    call add(lines, '    command: ' . join([fnamemodify(run.cmd[0], ':~')] + run.cmd[1:]))
  endfor
  if empty(status)
    call add(lines, '  none ran')
  endif
  let known = s:known(all, 'linter', ft)
  if !empty(known)
    call add(lines, '  for ' . ft . ': ' . join(known, ', '))
  endif
  let [e, w, i, h] = lspkit#diag#count(buf)
  call add(lines, '')
  call add(lines, printf('Diagnostics: %d errors, %d warnings, %d informations, %d hints', e, w, i, h))
  for line in lines
    echo line
  endfor
endfunction

" The tools known for {ft}: "name" when installed, "name (not found)".
function! s:known(all, type, ft) abort
  let res = []
  for name in sort(keys(a:all))
    let tool = a:all[name]
    if get(tool, 'type', '') ==# a:type && index(get(tool, 'filetypes', []), a:ft) >= 0
      call add(res, name . (lspkit#registry#executable(name, tool) ==# '' ? ' (not found)' : ''))
    endif
  endfor
  return res
endfunction

function! s:features(caps) abort
  let names = [['completionProvider', 'completion'], ['hoverProvider', 'hover'],
        \ ['signatureHelpProvider', 'signature'], ['definitionProvider', 'definition'],
        \ ['declarationProvider', 'declaration'], ['typeDefinitionProvider', 'type definition'],
        \ ['implementationProvider', 'implementation'], ['referencesProvider', 'references'],
        \ ['renameProvider', 'rename'], ['documentFormattingProvider', 'formatting'],
        \ ['documentRangeFormattingProvider', 'range formatting'],
        \ ['codeActionProvider', 'code actions']]
  let res = []
  for [key, name] in names
    let value = get(a:caps, key, v:false)
    if value isnot v:false && value isnot v:null && value isnot 0
      call add(res, name)
    endif
  endfor
  return empty(res) ? ['diagnostics'] : res
endfunction

" ------------------------------------------------------------- :LspkitLog

" The log in a scratch buffer (g:lspkit_log_size lines are kept).
function! lspkit#log() abort
  let lines = lspkit#log#lines()
  let win = bufwinnr('^lspkit-log$')
  if win > 0
    execute win . 'wincmd w'
  else
    silent botright new
    setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
    silent file lspkit-log
  endif
  setlocal modifiable nowrap
  silent %delete _
  call setline(1, empty(lines) ? ['(nothing yet)'] : lines)
  setlocal nomodifiable
  normal! G
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
