/* link.ld - program starts at address 0, everything in one 64 KB RAM */
OUTPUT_ARCH("riscv")
ENTRY(_start)

SECTIONS
{
  . = 0x00000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text*) }
  . = ALIGN(16);
  .data      : { *(.data*) *(.sdata*) *(.rodata*) *(.srodata*) }
  .bss       : { *(.bss*) *(.sbss*) }
  _end = .;
  _stack_top = 0x00010000;   /* top of the 64 KB RAM; the stack grows down */
}
