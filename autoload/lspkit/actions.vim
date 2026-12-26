" autoload/lspkit/actions.vim - what you ask the server: documentation,
" definitions, references, renaming, formatting
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

function! lspkit#actions#none(what) abort
  echohl WarningMsg
  if empty(lspkit#server#for_buffer(bufnr('%')))
    echo 'lspkit: no language server for this buffer (see :LspkitInfo)'
  else
    echo 'lspkit: the server of this buffer does not do ' . a:what
  endif
  echohl None
endfunction

" Send {method} with the position of the cursor to the first server that
" has {capability}, and wait for the answer. Return [client, result], or
" [] (the message is shown).
function! s:ask(capability, method, what, ...) abort
  let buf = bufnr('%')
  let client = lspkit#server#with(buf, a:capability)
  if empty(client)
    call lspkit#actions#none(a:what)
    return []
  endif
  let params = lspkit#server#position(client)
  if a:0
    call extend(params, a:1)
  endif
  return s:wait(client, buf, a:method, params)
endfunction

function! s:wait(client, buf, method, params) abort
  let box = {}
  let id = lspkit#server#request(a:client, a:buf, a:method, a:params,
        \ {result, error -> extend(box, {'result': result, 'error': error})})
  if id == 0 || !lspkit#rpc#wait(a:client.conn, id, get(g:, 'lspkit_timeout', 3000))
    if id
      call lspkit#rpc#cancel(a:client.conn, id)
    endif
    call s:error('no answer from ' . a:client.name)
    return []
  endif
  if box.error isnot v:null
    call s:error(a:client.name . ': ' . get(box.error, 'message', string(box.error)))
    return []
  endif
  return [a:client, box.result]
endfunction

function! s:error(text) abort
  echohl ErrorMsg
  echomsg 'lspkit: ' . a:text
  echohl None
endfunction

" ------------------------------------------------------------ hover

" The documentation of the word under the cursor: on the command line when
" it is one short line, else in the preview window.
function! lspkit#actions#hover() abort
  let res = s:ask('hoverProvider', 'textDocument/hover', 'documentation (hover)')
  if empty(res)
    return
  endif
  let lines = type(res[1]) == v:t_dict ? lspkit#actions#markup(res[1].contents) : []
  if empty(lines)
    echo 'lspkit: nothing to say here'
  elseif len(lines) == 1 && strdisplaywidth(lines[0]) < &columns - 12
    echo lines[0]
  else
    call lspkit#actions#preview(lines)
  endif
endfunction

" The lines of the contents of a hover: MarkupContent, MarkedString or a
" list of them; the ``` lines of the code blocks taken out.
function! lspkit#actions#markup(contents) abort
  let parts = type(a:contents) == v:t_list ? a:contents : [a:contents]
  let lines = []
  for part in parts
    let text = type(part) == v:t_dict ? get(part, 'value', '') : part
    if type(text) != v:t_string || text =~# '^\s*$'
      continue
    endif
    if !empty(lines)
      call add(lines, '')
    endif
    for line in split(substitute(text, '\r', '', 'g'), "\n", 1)
      if line !~# '^\s*```'
        call add(lines, line)
      endif
    endfor
  endfor
  " No empty lines at the start and the end.
  while !empty(lines) && lines[0] =~# '^\s*$'
    call remove(lines, 0)
  endwhile
  while !empty(lines) && lines[-1] =~# '^\s*$'
    call remove(lines, -1)
  endwhile
  return lines
endfunction

" Show {lines} in the preview window (:pclose closes it).
function! lspkit#actions#preview(lines) abort
  let cur = win_getid()
  let preview = filter(range(1, winnr('$')), 'getwinvar(v:val, "&previewwindow")')
  if empty(preview)
    execute 'silent ' . max([1, min([len(a:lines), &previewheight])]) . 'new'
    setlocal previewwindow
  else
    execute preview[0] . 'wincmd w'
  endif
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted modifiable
  setlocal wrap linebreak nonumber norelativenumber nolist
  silent %delete _
  call setline(1, a:lines)
  setlocal nomodifiable nomodified
  " As high as the text, wrapped lines counted, up to 'previewheight'.
  let rows = 0
  let width = max([1, winwidth(0)])
  for line in a:lines
    let rows += max([1, (strdisplaywidth(line) + width - 1) / width])
  endfor
  execute 'resize ' . max([1, min([rows, &previewheight])])
  normal! gg
  call win_gotoid(cur)
endfunction

" ------------------------------------------------- going to definitions

let s:jumps = {
      \ 'definition': ['definitionProvider', 'textDocument/definition'],
      \ 'declaration': ['declarationProvider', 'textDocument/declaration'],
      \ 'typeDefinition': ['typeDefinitionProvider', 'textDocument/typeDefinition'],
      \ 'implementation': ['implementationProvider', 'textDocument/implementation']}

" Go to the definition (or {kind}: 'declaration', 'typeDefinition',
" 'implementation') of the word under the cursor; when there are several,
" list them in the location list.
function! lspkit#actions#jump(kind) abort
  let [capability, method] = s:jumps[a:kind]
  let res = s:ask(capability, method, a:kind)
  if empty(res)
    return
  endif
  let items = s:locations(res[1], res[0].encoding)
  if empty(items)
    echo 'lspkit: no ' . a:kind . ' found'
  elseif len(items) == 1
    call s:go(items[0])
  else
    call setloclist(0, items, 'r')
    lopen
  endif
endfunction

" The references of the word under the cursor, in the location list.
function! lspkit#actions#references() abort
  let res = s:ask('referencesProvider', 'textDocument/references', 'references',
        \ {'context': {'includeDeclaration': v:true}})
  if empty(res)
    return
  endif
  let items = s:locations(res[1], res[0].encoding)
  if empty(items)
    echo 'lspkit: no reference found'
    return
  endif
  call setloclist(0, items, 'r')
  lopen
endfunction

" Location, Location[] or LocationLink[] to items of a location list.
function! s:locations(result, encoding) abort
  let list = type(a:result) == v:t_list ? a:result : type(a:result) == v:t_dict ? [a:result] : []
  let items = []
  let files = {}
  for loc in list
    let uri = get(loc, 'uri', get(loc, 'targetUri', ''))
    let range = get(loc, 'range', get(loc, 'targetSelectionRange', get(loc, 'targetRange', {})))
    let path = lspkit#pos#path(uri)
    if path ==# '' || empty(range)
      continue
    endif
    if !has_key(files, path)
      let buf = lspkit#server#buffer(uri)
      let files[path] = buf > 0 ? getbufline(buf, 1, '$') :
            \ filereadable(path) ? readfile(path) : []
    endif
    let [lnum, col] = lspkit#pos#to_vim(files[path], range.start, a:encoding)
    call add(items, {'filename': path, 'lnum': lnum, 'col': col,
          \ 'text': substitute(get(files[path], lnum - 1, ''), '^\s\+', '', '')})
  endfor
  return items
endfunction

function! s:go(item) abort
  normal! m'
  if fnamemodify(a:item.filename, ':p') !=# expand('%:p')
    try
      execute get(g:, 'lspkit_jump_command', 'edit') . ' ' . fnameescape(fnamemodify(a:item.filename, ':~:.'))
    catch /E37:/
      call s:error('the buffer is modified: save it, or set ''hidden''')
      return
    endtry
  endif
  call cursor(a:item.lnum, a:item.col)
  normal! zv
endfunction

" ------------------------------------------------------------- rename

function! lspkit#actions#rename(...) abort
  let buf = bufnr('%')
  let client = lspkit#server#with(buf, 'renameProvider')
  if empty(client)
    call lspkit#actions#none('renaming')
    return
  endif
  let old = expand('<cword>')
  let name = a:0 && a:1 !=# '' ? a:1 : input('New name: ', old)
  if name ==# '' || name ==# old
    return
  endif
  let res = s:wait(client, buf, 'textDocument/rename',
        \ extend(lspkit#server#position(client), {'newName': name}))
  if empty(res)
    return
  endif
  if type(res[1]) != v:t_dict
    echo 'lspkit: nothing to rename here'
    return
  endif
  let files = len(get(res[1], 'documentChanges', get(res[1], 'changes', {})))
  if lspkit#edit#workspace(res[1], client.encoding)
    redraw
    echo 'lspkit: renamed to ' . name . ' in ' . files . (files == 1 ? ' file' : ' files')
  endif
endfunction

" ---------------------------------------------------------- formatting

" Format the buffer, or lines {first} to {last}.
function! lspkit#actions#format(...) abort
  let buf = bufnr('%')
  let range = a:0 >= 2 && !(a:1 == 1 && a:2 == line('$'))
  let capability = range ? 'documentRangeFormattingProvider' : 'documentFormattingProvider'
  let client = lspkit#server#with(buf, capability)
  if empty(client)
    call lspkit#actions#none(range ? 'range formatting' : 'formatting')
    return 0
  endif
  let params = {'textDocument': {'uri': client.docs[buf].uri},
        \ 'options': {'tabSize': shiftwidth(), 'insertSpaces': &expandtab ? v:true : v:false,
        \ 'trimTrailingWhitespace': v:true, 'insertFinalNewline': v:true}}
  if range
    let params.range = {'start': {'line': a:1 - 1, 'character': 0},
          \ 'end': {'line': a:2, 'character': 0}}
  endif
  let res = s:wait(client, buf, range ? 'textDocument/rangeFormatting' : 'textDocument/formatting', params)
  if empty(res) || type(res[1]) != v:t_list
    return 0
  endif
  return lspkit#edit#apply(res[1], client.encoding)
endfunction

" Before writing, when g:lspkit_format_on_save is set.
function! lspkit#actions#format_on_save() abort
  if get(g:, 'lspkit_format_on_save', 0) && lspkit#enabled(bufnr('%'))
        \ && !empty(lspkit#server#with(bufnr('%'), 'documentFormattingProvider'))
    call lspkit#actions#format()
  endif
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
