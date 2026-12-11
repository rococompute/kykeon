#define __ASSEMBLER__ 1
#include "layout.h"
ENTRY(_start)
PHDRS { code PT_LOAD FLAGS(5); }
SECTIONS {
  . = USER_TEXT;
  .text : { *(.text) } :code
  ASSERT(_start == ADDR(.text), "unexpected entry")
  ASSERT(SIZEOF(.text) <= PAGE_BYTES, "fixture exceeds text page")
  /DISCARD/ : { *(.comment) *(.note*) }
}
