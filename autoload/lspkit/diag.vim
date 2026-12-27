" autoload/lspkit/diag.vim - the diagnostics of the buffers: signs,
" highlighted text, the message of the cursor line, the location list
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

let s:diags = {}      " bufnr -> {source: [diagnostic]}
let s:signs = {}      " bufnr -> [sign id]
let s:matches = {}    " window id -> [match id]
let s:sign_base = 7401000
let s:names = ['', 'Error', 'Warning', 'Info', 'Hint']
let s:texts = ['', 'E>', 'W>', 'I>', 'H>']
let s:echoed = ''

function! s:define_signs() abort
  for i in range(1, 4)
    let name = 'Lspkit' . s:names[i]
    execute 'sign define ' . name . ' text=' . get(g:, 'lspkit_sign_' . tolower(s:names[i]), s:texts[i])
          \ . ' texthl=' . name . 'Sign'
  endfor
endfunction
call s:define_signs()

" Set what {source} says about buffer {buf}, and show it.
function! lspkit#diag#set(buf, source, diags) abort
  let all = get(s:diags, a:buf, {})
  if empty(a:diags)
    if has_key(all, a:source)
      call remove(all, a:source)
    endif
  else
    let all[a:source] = a:diags
  endif
  let s:diags[a:buf] = all
  call lspkit#diag#show(a:buf)
endfunction

" The sources of diagnostics of buffer {buf}.
function! lspkit#diag#sources(buf) abort
  return keys(get(s:diags, a:buf, {}))
endfunction

" All the diagnostics of buffer {buf}, sorted by position.
function! lspkit#diag#get(buf) abort
  let res = []
  for diags in values(get(s:diags, a:buf, {}))
    call extend(res, diags)
  endfor
  return sort(res, function('s:compare'))
endfunction

function! s:compare(a, b) abort
  if a:a.lnum != a:b.lnum
    return a:a.lnum - a:b.lnum
  elseif a:a.col != a:b.col
    return a:a.col - a:b.col
  endif
  return a:a.severity - a:b.severity
endfunction

" The number of errors, warnings, informations and hints of buffer {buf}.
function! lspkit#diag#count(buf) abort
  let res = [0, 0, 0, 0]
  for d in lspkit#diag#get(a:buf)
    let res[d.severity - 1] += 1
  endfor
  return res
endfunction

" Forget everything about buffer {buf}.
function! lspkit#diag#clear(buf) abort
  if has_key(s:diags, a:buf)
    call remove(s:diags, a:buf)
  endif
  call lspkit#diag#show(a:buf)
endfunction

" ---------------------------------------------------------------- show

function! lspkit#diag#show(buf) abort
  if !bufexists(a:buf)
    return
  endif
  let diags = lspkit#diag#get(a:buf)
  call s:place_signs(a:buf, diags)
  " The highlights belong to the windows: those of this tab page showing
  " the buffer.
  if bufwinnr(a:buf) > 0
    let cur = win_getid()
    for nr in range(1, winnr('$'))
      if winbufnr(nr) == a:buf
        if nr == winnr()
          call s:highlight(diags)
        else
          noautocmd execute nr . 'wincmd w'
          call s:highlight(diags)
          noautocmd call win_gotoid(cur)
        endif
      endif
    endfor
  endif
  if a:buf == bufnr('%')
    let s:echoed = ''
    call lspkit#diag#echo()
  endif
  if exists('#User#LspkitDiagnostics')
    doautocmd <nomodeline> User LspkitDiagnostics
  endif
  if get(g:, 'loaded_statusquo', 0)
    call statusquo#redraw()
  endif
endfunction

" Show the diagnostics of the buffer in the current window (after entering
" it: the highlights belong to the windows).
function! lspkit#diag#refresh_window() abort
  call s:highlight(lspkit#diag#get(bufnr('%')))
endfunction

function! s:place_signs(buf, diags) abort
  for id in get(s:signs, a:buf, [])
    execute 'sign unplace ' . id . ' buffer=' . a:buf
  endfor
  let s:signs[a:buf] = []
  if !get(g:, 'lspkit_signs', 1)
    return
  endif
  " One sign per line: the most severe.
  let worst = {}
  for d in a:diags
    if d.lnum > 0 && (!has_key(worst, d.lnum) || d.severity < worst[d.lnum])
      let worst[d.lnum] = d.severity
    endif
  endfor
  let lines = len(getbufline(a:buf, 1, '$'))
  let id = s:sign_base + a:buf * 10000
  for [lnum, severity] in items(worst)
    let lnum = min([str2nr(lnum), max([1, lines])])
    execute 'sign place ' . id . ' line=' . lnum . ' name=Lspkit' . s:names[severity]
          \ . ' buffer=' . a:buf
    call add(s:signs[a:buf], id)
    let id += 1
  endfor
endfunction

" Highlight the text of the diagnostics in the current window.
function! s:highlight(diags) abort
  let win = win_getid()
  for id in get(s:matches, win, [])
    silent! call matchdelete(id)
  endfor
  let s:matches[win] = []
  if !get(g:, 'lspkit_highlights', 1)
    return
  endif
  let by_group = {}
  let last = line('$')
  for d in a:diags
    let group = 'Lspkit' . s:names[d.severity] . 'Text'
    let positions = get(by_group, group, [])
    let by_group[group] = positions
    if d.lnum > last
      continue
    endif
    let end_lnum = min([d.end_lnum, last])
    for lnum in range(d.lnum, end_lnum)
      let text_len = strlen(getline(lnum))
      let start = lnum == d.lnum ? d.col : 1
      let end = lnum == end_lnum ? d.end_col : text_len + 1
      if start > text_len
        " At the end of the line: the last character.
        let start = max([1, text_len])
        let end = start + 1
      endif
      call add(positions, [lnum, start, max([1, end - start])])
    endfor
  endfor
  for [group, positions] in items(by_group)
    " matchaddpos() takes 8 positions at a time in old Vims.
    let i = 0
    while i < len(positions)
      call add(s:matches[win], matchaddpos(group, positions[i : i + 7], 5))
      let i += 8
    endwhile
  endfor
endfunction

" ------------------------------------------------------ the cursor line

" The diagnostic under the cursor, or the first one of the line, or {}.
function! lspkit#diag#at_cursor() abort
  let lnum = line('.')
  let col = col('.')
  let best = {}
  for d in lspkit#diag#get(bufnr('%'))
    if d.lnum > lnum
      break
    endif
    if d.lnum == lnum || (d.lnum < lnum && d.end_lnum >= lnum)
      if empty(best) || (d.col <= col && (best.col > col || d.severity < best.severity))
        let best = d
      endif
    endif
  endfor
  return best
endfunction

" The text of diagnostic {d}: "[source] message [code]".
function! lspkit#diag#text(d) abort
  let code = get(a:d, 'code', '')
  let msg = a:d.message
  if code !=# '' && stridx(msg, code) < 0
    let msg .= ' [' . code . ']'
  endif
  return get(a:d, 'source', '') ==# '' ? msg : a:d.source . ': ' . msg
endfunction

" Show the message of the diagnostic of the cursor line below the status
" lines, cut to fit.
function! lspkit#diag#echo() abort
  if !get(g:, 'lspkit_echo', 1) || mode() !=# 'n'
    return
  endif
  let d = lspkit#diag#at_cursor()
  let text = empty(d) ? '' : substitute(lspkit#diag#text(d), '\s*\n\s*', ' ', 'g')
  if text ==# s:echoed
    return
  endif
  let s:echoed = text
  if text ==# ''
    echo ''
    return
  endif
  let width = &columns - 12
  if strdisplaywidth(text) > width
    let text = strcharpart(text, 0, width - 3) . '...'
  endif
  execute 'echohl Lspkit' . s:names[d.severity] . 'Sign'
  echo text
  echohl None
endfunction

" The full message under the cursor, even when it is long.
function! lspkit#diag#detail() abort
  let d = lspkit#diag#at_cursor()
  if empty(d)
    echo 'No diagnostic on this line'
    return
  endif
  execute 'echohl Lspkit' . s:names[d.severity] . 'Sign'
  for line in split(lspkit#diag#text(d), "\n")
    echomsg line
  endfor
  echohl None
endfunction

" ---------------------------------------------------- moving and listing

" Move to the next (or previous, {forward} = 0) diagnostic; wrap around.
function! lspkit#diag#jump(forward) abort
  let diags = lspkit#diag#get(bufnr('%'))
  if empty(diags)
    echo 'No diagnostic'
    return
  endif
  let here = [line('.'), col('.')]
  let target = {}
  if a:forward
    for d in diags
      if d.lnum > here[0] || (d.lnum == here[0] && d.col > here[1])
        let target = d
        break
      endif
    endfor
    let target = empty(target) ? diags[0] : target
  else
    for d in reverse(copy(diags))
      if d.lnum < here[0] || (d.lnum == here[0] && d.col < here[1])
        let target = d
        break
      endif
    endfor
    let target = empty(target) ? diags[-1] : target
  endif
  normal! m'
  call cursor(target.lnum, target.col)
  let s:echoed = ''
  call lspkit#diag#echo()
endfunction

" Put the diagnostics of the buffer in the location list of the window, and
" open it when {open} is set.
function! lspkit#diag#list(open) abort
  let buf = bufnr('%')
  let items = map(lspkit#diag#get(buf), '{"bufnr": buf, "lnum": v:val.lnum, "col": v:val.col,'
        \ . ' "type": "EWIN"[v:val.severity - 1], "text": lspkit#diag#text(v:val)}')
  call setloclist(0, items, 'r')
  if a:open
    if empty(items)
      echo 'No diagnostic'
      lclose
    else
      lopen
    endif
  endif
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
