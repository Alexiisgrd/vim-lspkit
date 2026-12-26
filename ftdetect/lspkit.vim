" ftdetect/lspkit.vim - file types that old Vims (8.0) do not know, so that
" their language servers and linters can run. :setfiletype never replaces a
" file type already given.
" License: MIT (see LICENSE)

autocmd BufNewFile,BufRead *.pp setfiletype puppet
autocmd BufNewFile,BufRead *.epp setfiletype epuppet
