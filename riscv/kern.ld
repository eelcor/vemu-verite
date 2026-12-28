/* Geheugen: 80000000 programma en werkgeheugen, 86000000 pak0.pak (door de host neergezet) */
ENTRY(_start)
MEMORY { ram (rwx) : ORIGIN = 0x80000000, LENGTH = 96M - 512 }
SECTIONS {
  .text : { *(.text.start) *(.text .text.*) } > ram
  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > ram
  .data : { . = ALIGN(16); *(.data .data.*) __global_pointer$ = . + 0x800; *(.sdata .sdata.*) } > ram
  .bss (NOLOAD) : { . = ALIGN(16); __bss_start = .; *(.sbss .sbss.* .bss .bss.* COMMON) . = ALIGN(16); __bss_end = .; } > ram
  .stapel (NOLOAD) : { . = . + 1M; . = ALIGN(16); _stapel = .; _vrij = .; } > ram
  /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.riscv.attributes) }
}
