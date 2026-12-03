" Vim syntax file
" Language:    WLA-DX, minimal highlighting
" Maintainer:  Stephen Panicho stephen@undo.land
" Last Change:

" quit when a syntax file was already loaded
if exists("b:current_syntax")
  finish
endif

syn case ignore

syn match wlaImmediate "#"

" Labels
syn match wlaLabel "^@\?\w*:\?"
syn match wlaLabel "^[\-+]\+"

" Assembler directives
syn match wlaDirective "\(\s\|^\)\.\w\+\>"
syn match wlaFunc      "\(\s\|^\)\w\+("he=e-1

" Strings
syn match wlaString  /"[^"]*"/ contains=wlaStringEsc
syn match wlaStringEsc "\\."   contained

" Macro arg
syn match wlaMacroArg "\\\d\+"

syn case match

" Comments
syn match   wlaComment ";.*"                contains=wlaTodo,@Spell
syn keyword wlaTodo TODO FIXME XXX NOTE BUG contained

" -----------------------------------------------------------------------------

hi def link wlaDirective Statement
hi def link wlaLabel     Identifier
hi def link wlaFunc      Function

hi def link wlaImmediate Type

hi def link wlaString    String
hi def link wlaStringEsc SpecialChar

hi def link wlaMacroArg  Special

hi def link wlaComment   Comment
hi def link wlaTodo      Todo


let b:current_syntax = "wla_dx"
