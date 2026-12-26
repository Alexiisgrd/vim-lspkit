" autoload/lspkit/pos.vim - positions and file names, between Vim and the
" servers
" License: MIT (see LICENSE)
"
" Vim counts columns in bytes. A server counts them in UTF-16 code units,
" unless it agreed to count bytes ("utf-8"): {encoding} below is 'utf-8',
" 'utf-16' or 'utf-32'. Lines are 0-based for the servers, 1-based in Vim.

let s:save_cpo = &cpo
set cpo&vim

" The character column of a server for byte column {col} (0-based) of
" {line}.
function! lspkit#pos#to_server(line, col, encoding) abort
  if a:encoding ==# 'utf-8' || a:line !~# '[^\x00-\x7f]'
    return a:col
  endif
  let text = strpart(a:line, 0, a:col)
  let n = strchars(text)
  if a:encoding ==# 'utf-16'
    " Characters out of the first plane take two code units.
    for c in split(text, '\zs')
      if char2nr(c) > 0xffff
        let n += 1
      endif
    endfor
  endif
  return n
endfunction

" The byte column (0-based) of character column {character} of a server.
function! lspkit#pos#from_server(line, character, encoding) abort
  if a:encoding ==# 'utf-8' || a:line !~# '[^\x00-\x7f]'
    return a:character < strlen(a:line) ? a:character : strlen(a:line)
  endif
  let units = 0
  let bytes = 0
  for c in split(a:line, '\zs')
    if units >= a:character
      break
    endif
    let units += a:encoding ==# 'utf-16' && char2nr(c) > 0xffff ? 2 : 1
    let bytes += strlen(c)
  endfor
  return bytes
endfunction

" The position of the cursor, for a server: {'line': .., 'character': ..}.
function! lspkit#pos#cursor(encoding) abort
  let line = getline('.')
  return {'line': line('.') - 1,
        \ 'character': lspkit#pos#to_server(line, col('.') - 1, a:encoding)}
endfunction

" [lnum, col] in Vim (1-based, bytes) for position {pos} of a server, in the
" lines {lines} of the file (a list, or a buffer number).
function! lspkit#pos#to_vim(lines, pos, encoding) abort
  let lnum = a:pos.line + 1
  if type(a:lines) == v:t_list
    let line = get(a:lines, a:pos.line, '')
  else
    let line = get(getbufline(a:lines, lnum), 0, '')
  endif
  return [lnum, lspkit#pos#from_server(line, a:pos.character, a:encoding) + 1]
endfunction

" ---------------------------------------------------------------- URIs

" The URI of file {path}.
function! lspkit#pos#uri(path) abort
  let path = fnamemodify(a:path, ':p')
  if has('win32')
    let path = '/' . substitute(path, '\\', '/', 'g')
  endif
  " Escape what is not allowed in a URI path.
  let path = substitute(path, '[^A-Za-z0-9/._~:-]', '\=s:escape_bytes(submatch(0))', 'g')
  return 'file://' . path
endfunction

" The file name of URI {uri} ('' when it is not a file).
function! lspkit#pos#path(uri) abort
  if a:uri !~# '^file://'
    return ''
  endif
  let path = substitute(a:uri[7:], '%\(\x\x\)', '\=s:byte(submatch(1))', 'g')
  if has('win32')
    let path = substitute(substitute(path, '^/\ze\a:', '', ''), '/', '\\', 'g')
  endif
  return path
endfunction

" %XX for each byte of {char} (a multibyte character takes several).
function! s:escape_bytes(char) abort
  let res = ''
  for i in range(strlen(a:char))
    let res .= printf('%%%02X', char2nr(a:char[i]))
  endfor
  return res
endfunction

" The byte of hexadecimal {hex}.
function! s:byte(hex) abort
  return eval('"\x' . a:hex . '"')
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
