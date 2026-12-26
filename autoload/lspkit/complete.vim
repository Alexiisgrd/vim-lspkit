" autoload/lspkit/complete.vim - completion from the language servers:
" shown by itself as you type, or with CTRL-X CTRL-O (the 'omnifunc')
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

let s:timer = -1
let s:sig_timer = -1
let s:request = {}    " the request on its way: {client, id, buf, lnum, col, line}
let s:shown = {}      " what complete() shows: {startcol, items, lsp}
let s:saved_cot = ''
let s:saved_shm = ''
let s:omni = {}       " the answer for the 'omnifunc'
let s:single = 0      " the menu shows one item, chosen: <Tab> accepts it

let s:kinds = ['', 'text', 'method', 'function', 'constructor', 'field', 'variable',
      \ 'class', 'interface', 'module', 'property', 'unit', 'value', 'enum', 'keyword',
      \ 'snippet', 'color', 'file', 'reference', 'folder', 'member', 'constant', 'struct',
      \ 'event', 'operator', 'type']

" --------------------------------------------------------- as you type

" The text changed in Insert mode.
function! lspkit#complete#changed() abort
  if !get(g:, 'lspkit_complete', 1) && !get(g:, 'lspkit_signature', 1)
    return
  endif
  if pumvisible() || !lspkit#enabled(bufnr('%'))
    return
  endif
  let before = strpart(getline('.'), 0, col('.') - 1)
  let last = matchstr(before, '.$')
  call s:signature_maybe(last)
  if !get(g:, 'lspkit_complete', 1)
    return
  endif
  let client = lspkit#server#with(bufnr('%'), 'completionProvider')
  if empty(client)
    return
  endif
  let triggers = get(client.capabilities.completionProvider, 'triggerCharacters', [])
  let triggers = type(triggers) == v:t_list ? triggers : []
  let word = matchstr(before, '\k*$')
  let context = {}
  if last !=# '' && index(triggers, last) >= 0
    let context = {'triggerKind': 2, 'triggerCharacter': last}
  elseif strchars(word) >= get(g:, 'lspkit_complete_min_chars', 2)
    let context = {'triggerKind': 1}
  else
    call s:cancel()
    return
  endif
  call s:cancel()
  let s:timer = timer_start(get(g:, 'lspkit_complete_delay', 100),
        \ function('s:on_timer', [client, context]))
endfunction

function! s:cancel() abort
  if s:timer >= 0
    call timer_stop(s:timer)
    let s:timer = -1
  endif
  if !empty(s:request)
    call lspkit#rpc#cancel(s:request.client.conn, s:request.id)
    let s:request = {}
  endif
endfunction

function! s:on_timer(client, context, timer, ...) abort
  let s:timer = -1
  if mode() !=# 'i' || pumvisible()
    return
  endif
  let buf = bufnr('%')
  if !has_key(a:client.docs, buf)
    return
  endif
  let req = {'client': a:client, 'buf': buf, 'lnum': line('.'), 'col': col('.'),
        \ 'line': getline('.'), 'tab': get(a:000, 0, 0)}
  let params = lspkit#server#position(a:client)
  let params.context = a:context
  let req.id = lspkit#server#request(a:client, buf, 'textDocument/completion', params,
        \ function('s:on_answer', [req]))
  let s:request = req
endfunction

" Still where the request was made?
function! s:same_place(req) abort
  return mode() ==# 'i' && bufnr('%') == a:req.buf && line('.') == a:req.lnum
        \ && col('.') == a:req.col && getline('.') ==# a:req.line
endfunction

function! s:on_answer(req, result, error) abort
  if s:request is a:req
    let s:request = {}
  endif
  if !s:same_place(a:req) || pumvisible()
    return
  endif
  let shown = a:error isnot v:null ? {'items': []} :
        \ lspkit#complete#items(a:result, a:req.line, a:req.col, a:req.client.encoding)
  if empty(shown.items)
    if a:req.tab
      " <Tab> asked for nothing: it was a <Tab> after all.
      call feedkeys("\<Tab>", 'n')
    endif
    return
  endif
  let shown.client = a:req.client
  let s:shown = shown
  " complete() must run from Insert mode itself: from a mapping.
  call feedkeys("\<Plug>(lspkit-complete-show)", 'm')
endfunction

" Called by <Plug>(lspkit-complete-show) in Insert mode.
function! lspkit#complete#show() abort
  if empty(s:shown) || pumvisible()
    return ''
  endif
  let start = s:shown.startcol
  " Typed since: still a part of the same word?
  let typed = strpart(getline('.'), start - 1, col('.') - start)
  if col('.') < start || typed =~# '\s'
    return ''
  endif
  if s:saved_cot ==# ''
    let s:saved_cot = &completeopt
    " No "match 1 of 2" messages while the menu comes and goes.
    let s:saved_shm = &shortmess
    set shortmess+=c
  endif
  let items = s:filter(s:shown.items, typed)
  let &completeopt = get(g:, 'lspkit_completeopt', 'menuone,noinsert,noselect')
  " One item left: chosen (highlighted), <Tab> or CTRL-Y puts it in.
  let s:single = len(items) == 1 && get(g:, 'lspkit_complete_select_single', 1)
  if s:single
    let &completeopt = substitute(&completeopt, ',\=noselect', '', 'g')
  endif
  call complete(start, items)
  " Vim 8.0 closes the menu again when complete() is the last thing done
  " here (seen in a terminal, not understood): asking about it keeps it.
  call pumvisible()
  return ''
endfunction

" Put 'completeopt' back when the menu is closed.
function! lspkit#complete#done() abort
  let s:single = 0
  call s:restore()
  let item = v:completed_item
  if empty(item) || empty(s:shown)
    return
  endif
  " Edits elsewhere (an import...): after the word is in.
  let lsp = get(s:shown.lsp, item.word . "\t" . get(item, 'abbr', ''), {})
  let edits = get(lsp, 'additionalTextEdits', v:null)
  if type(edits) == v:t_list && !empty(edits)
    let enc = s:shown.client.encoding
    call timer_start(0, {t -> lspkit#edit#apply(edits, enc)})
  endif
endfunction

function! lspkit#complete#leave() abort
  call s:cancel()
  let s:shown = {}
  let s:single = 0
  call s:restore()
endfunction

function! s:restore() abort
  if s:saved_cot !=# ''
    let &completeopt = s:saved_cot
    let &shortmess = s:saved_shm
    let s:saved_cot = ''
  endif
endfunction

" A character typed while the menu shows: when it leaves one item, the
" menu is shown again with that item chosen.
function! lspkit#complete#char() abort
  if !pumvisible() || empty(s:shown) || s:single
        \ || !get(g:, 'lspkit_complete_select_single', 1)
    return
  endif
  let start = s:shown.startcol
  if col('.') < start
    return
  endif
  let typed = strpart(getline('.'), start - 1, col('.') - start) . v:char
  if typed !~# '\s' && len(s:filter(s:shown.items, typed)) == 1
    call feedkeys("\<C-e>\<Plug>(lspkit-complete-show)", 'm')
  endif
endfunction

" <Tab> and <S-Tab> in Insert mode (|g:lspkit_complete_tab|): with the menu,
" accept the only item or go to the next one; after a word, ask the server;
" else a real <Tab>.
function! lspkit#complete#tab(forward) abort
  if pumvisible()
    if s:single
      return "\<C-y>"
    endif
    return a:forward ? "\<C-n>" : "\<C-p>"
  endif
  if !a:forward
    return "\<S-Tab>"
  endif
  let before = strpart(getline('.'), 0, col('.') - 1)
  let client = before =~# '\k$' && lspkit#enabled(bufnr('%'))
        \ ? lspkit#server#with(bufnr('%'), 'completionProvider') : {}
  if empty(client)
    return "\<Tab>"
  endif
  call s:cancel()
  let s:timer = timer_start(0, function('s:on_timer', [client, {'triggerKind': 1}, -1, 1]))
  return ''
endfunction

" Map <Tab> and <S-Tab>, or take them back, after |g:lspkit_complete_tab|.
" A mapping of yours is never replaced.
function! lspkit#complete#map_tab(...) abort
  for [key, forward] in [['<Tab>', 1], ['<S-Tab>', 0]]
    let ours = maparg(key, 'i') =~# 'lspkit#complete#tab'
    if get(g:, 'lspkit_complete_tab', 1) && maparg(key, 'i') ==# ''
      execute 'inoremap <silent> <expr> ' . key . ' lspkit#complete#tab(' . forward . ')'
    elseif !get(g:, 'lspkit_complete_tab', 1) && ours
      execute 'iunmap ' . key
    endif
  endfor
endfunction

" ------------------------------------------------------------ the items

" The items of completion {result} of a server for the cursor at byte
" column {col} (1-based) of {line}: {'startcol': .., 'items': [complete()
" items], 'lsp': {word TAB abbr: item of the server}}.
function! lspkit#complete#items(result, line, col, encoding) abort
  let list = type(a:result) == v:t_dict ? get(a:result, 'items', []) :
        \ type(a:result) == v:t_list ? a:result : []
  let before = strpart(a:line, 0, a:col - 1)
  let startcol = a:col - strlen(matchstr(before, '\k*$'))
  " A server that says where the word starts.
  for item in list
    let edit = get(item, 'textEdit', v:null)
    if type(edit) == v:t_dict
      let range = has_key(edit, 'range') ? edit.range : get(edit, 'insert', {})
      if has_key(range, 'start')
        let col = lspkit#pos#from_server(a:line, range.start.character, a:encoding) + 1
        if col <= a:col
          let startcol = col
        endif
      endif
      break
    endif
  endfor
  let prefix = strpart(a:line, startcol - 1, a:col - startcol)
  let items = []
  let lsp = {}
  for item in sort(copy(list), function('s:by_sort_text'))
    let word = s:word(item, a:line, startcol, a:encoding)
    if word ==# ''
      continue
    endif
    let ftext = get(item, 'filterText', get(item, 'label', word))
    if prefix !=# '' && stridx(tolower(ftext), tolower(prefix)) != 0
          \ && stridx(tolower(word), tolower(prefix)) != 0
      continue
    endif
    let label = get(item, 'label', word)
    let detail = get(item, 'detail', '')
    let detail = type(detail) == v:t_string ? split(detail, "\n")[0 : 0] : []
    let doc = s:documentation(get(item, 'documentation', ''))
    let kind = get(item, 'kind', 0)
    let entry = {'word': word, 'abbr': label, 'kind': get(s:kinds, kind is v:null ? 0 : kind, ''),
          \ 'menu': strpart(get(detail, 0, ''), 0, 50), 'info': doc,
          \ 'icase': 1, 'dup': 1}
    call add(items, entry)
    let lsp[word . "\t" . label] = item
  endfor
  return {'startcol': startcol, 'items': items, 'lsp': lsp}
endfunction

function! s:by_sort_text(a, b) abort
  let a = get(a:a, 'sortText', get(a:a, 'label', ''))
  let b = get(a:b, 'sortText', get(a:b, 'label', ''))
  return a ==# b ? 0 : a ># b ? 1 : -1
endfunction

" The text an item puts in: the text of its edit, else insertText, else
" the label; snippets made plain; the first line only.
function! s:word(item, line, startcol, encoding) abort
  let edit = get(a:item, 'textEdit', v:null)
  if type(edit) == v:t_dict
    let word = edit.newText
  else
    let word = get(a:item, 'insertText', v:null)
    let word = type(word) == v:t_string && word !=# '' ? word : get(a:item, 'label', '')
  endif
  if get(a:item, 'insertTextFormat', 1) == 2
    let word = substitute(word, '\${\d\+:\([^}]*\)}', '\1', 'g')
    let word = substitute(word, '\${\d\+}\|\$\d\+', '', 'g')
  endif
  return get(split(word, "\n"), 0, '')
endfunction

function! s:documentation(doc) abort
  let doc = type(a:doc) == v:t_dict ? get(a:doc, 'value', '') : a:doc
  return type(doc) == v:t_string ? doc : ''
endfunction

function! s:filter(items, typed) abort
  if a:typed ==# ''
    return a:items
  endif
  let typed = tolower(a:typed)
  return filter(copy(a:items), 'stridx(tolower(v:val.word), typed) == 0'
        \ . ' || stridx(tolower(v:val.abbr), typed) == 0')
endfunction

" --------------------------------------------------------- 'omnifunc'

" CTRL-X CTRL-O: ask the server and wait for the answer.
function! lspkit#complete#omnifunc(findstart, base) abort
  if a:findstart
    let s:omni = {}
    let client = lspkit#server#with(bufnr('%'), 'completionProvider')
    if empty(client)
      return -3
    endif
    let box = {}
    let id = lspkit#server#request(client, bufnr('%'), 'textDocument/completion',
          \ extend(lspkit#server#position(client), {'context': {'triggerKind': 1}}),
          \ {result, error -> extend(box, {'result': result, 'error': error})})
    if !lspkit#rpc#wait(client.conn, id, get(g:, 'lspkit_timeout', 3000))
      call lspkit#rpc#cancel(client.conn, id)
      return -3
    endif
    if box.error isnot v:null
      return -3
    endif
    let s:omni = lspkit#complete#items(box.result, getline('.'), col('.'), client.encoding)
    let s:omni.client = client
    let s:shown = s:omni
    return s:omni.startcol - 1
  endif
  return empty(s:omni) ? [] : s:filter(s:omni.items, a:base)
endfunction

" ------------------------------------------------------- signature help

function! s:signature_maybe(last) abort
  if !get(g:, 'lspkit_signature', 1) || a:last ==# ''
    return
  endif
  let client = lspkit#server#with(bufnr('%'), 'signatureHelpProvider')
  if empty(client)
    return
  endif
  let provider = client.capabilities.signatureHelpProvider
  let triggers = type(provider) == v:t_dict ? get(provider, 'triggerCharacters', []) : []
  if index(type(triggers) == v:t_list ? triggers : [], a:last) < 0
    return
  endif
  if s:sig_timer >= 0
    call timer_stop(s:sig_timer)
  endif
  let s:sig_timer = timer_start(50, {t -> lspkit#complete#signature(0)})
endfunction

" Show the signature of the function being called; {wait}: wait for the
" answer (from a command).
function! lspkit#complete#signature(wait) abort
  let s:sig_timer = -1
  let client = lspkit#server#with(bufnr('%'), 'signatureHelpProvider')
  if empty(client)
    if a:wait
      call lspkit#actions#none('signature help')
    endif
    return
  endif
  let id = lspkit#server#request(client, bufnr('%'), 'textDocument/signatureHelp',
        \ lspkit#server#position(client), function('s:on_signature'))
  if a:wait
    call lspkit#rpc#wait(client.conn, id, get(g:, 'lspkit_timeout', 3000))
  endif
endfunction

function! s:on_signature(result, error) abort
  if type(a:result) != v:t_dict || empty(get(a:result, 'signatures', []))
    return
  endif
  let text = lspkit#complete#signature_text(a:result)
  let text = strpart(substitute(text, '\s*\n\s*', ' ', 'g'), 0, &columns - 15)
  echohl Normal
  echo text
  echohl None
endfunction

" "name(a, [b], c)": the active parameter in brackets.
function! lspkit#complete#signature_text(help) abort
  let index = get(a:help, 'activeSignature', 0)
  let index = type(index) == v:t_number && index < len(a:help.signatures) ? index : 0
  let sig = a:help.signatures[index]
  let label = sig.label
  let active = get(sig, 'activeParameter', get(a:help, 'activeParameter', 0))
  let params = get(sig, 'parameters', [])
  if type(active) != v:t_number || active < 0 || active >= len(params)
    return label
  endif
  let param = params[active].label
  if type(param) == v:t_list
    " Offsets in UTF-16 units: the same as characters for most labels.
    let start = byteidx(label, param[0])
    let end = byteidx(label, param[1])
  else
    let start = stridx(label, param)
    let end = start + strlen(param)
  endif
  if start < 0 || end < start
    return label
  endif
  return strpart(label, 0, start) . '[' . strpart(label, start, end - start) . ']' . strpart(label, end)
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
