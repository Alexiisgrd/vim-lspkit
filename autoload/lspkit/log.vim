" autoload/lspkit/log.vim - what was said with the servers, for :LspkitLog
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

let s:lines = []

" Keep {text}: the last g:lspkit_log_size lines in memory, and every line
" in the file g:lspkit_log_file when it is set.
function! lspkit#log#write(text) abort
  let size = get(g:, 'lspkit_log_size', 300)
  if size <= 0 && get(g:, 'lspkit_log_file', '') ==# ''
    return
  endif
  let line = strftime('%H:%M:%S') . ' ' . substitute(a:text, '[\r\n]\+', ' ', 'g')
  if size > 0
    call add(s:lines, strpart(line, 0, 2000))
    if len(s:lines) > size
      call remove(s:lines, 0, len(s:lines) - size - 1)
    endif
  endif
  let file = get(g:, 'lspkit_log_file', '')
  if file !=# ''
    try
      call writefile([line], expand(file), 'a')
    catch
    endtry
  endif
endfunction

function! lspkit#log#lines() abort
  return copy(s:lines)
endfunction

function! lspkit#log#clear() abort
  let s:lines = []
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
