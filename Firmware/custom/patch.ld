ENTRY(debounce_keys)
MEMORY {
   ROM (rx) : ORIGIN = 0x08014000, LENGTH = 4096
   RAM (rw) : ORIGIN = 0x200042f0, LENGTH = 416
}
SECTIONS {
   .text : { *(.text*) *(.rodata*) } > ROM
   .bss (NOLOAD) : { *(.bss*) *(COMMON) } > RAM
   .data : { *(.data*) } > RAM
   /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) *(.comment*) *(.note*) }
}
ASSERT(SIZEOF(.data) == 0, "data would require a startup copy")
