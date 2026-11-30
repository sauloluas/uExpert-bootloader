OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
  APP_DATA (rw) : ORIGIN = 0x00004000, LENGTH = 16K
  APP_CODE (rx) : ORIGIN = 0x00008000, LENGTH = 24K
  TOHOST   (rw) : ORIGIN = 0x0000FFFC, LENGTH = 4
}

PHDRS {
  text PT_LOAD FLAGS(5);
  data PT_LOAD FLAGS(6);
}

SECTIONS {
  .init 0x00008000 : ALIGN(4) {
    KEEP(*(.text.init))
  } > APP_CODE :text
  ASSERT(SIZEOF(.init) <= 0x100, "app startup code overlaps trap vector")

  .trap 0x00008100 : ALIGN(4) {
    KEEP(*(.text.trap))
  } > APP_CODE :text
  ASSERT(((ADDR(.trap) - 0x00008000) + SIZEOF(.trap)) <= 0x400,
         "app trap overlaps text")

  .text 0x00008400 : ALIGN(4) {
    *(.text .text.*)
  } > APP_CODE :text

  .rodata : ALIGN(4) {
    *(.rodata .rodata.*)
  } > APP_CODE :text

  .data 0x00004000 : ALIGN(4) {
    __data_start = .;
    *(.data .data.*)
    *(.sdata .sdata.*)
    *(.srodata .srodata.*)
    __data_end = .;
  } > APP_DATA :data

  __global_pointer$ = __data_start + 0x800;

  .bss (NOLOAD) : ALIGN(4) {
    __bss_start = .;
    *(.sbss .sbss.*)
    *(.bss .bss.*)
    *(COMMON)
    __bss_end = .;
  } > APP_DATA :data

  /* Shared with the bootloader: only one of them runs at a time. */
  __stack_top = 0x0000ff00;

  /* Simulation completion mailbox. Must match RV32_SOC_TOHOST_ADDR
     (0x0000fffc) and the tb_bootloader monitor (mem[16383]). */
  .tohost 0x0000fffc (NOLOAD) : ALIGN(4)
  {
    KEEP(*(.tohost))
  } > TOHOST :data
  ASSERT(SIZEOF(.tohost) == 4, "tohost must be exactly one 32-bit word")

  /DISCARD/ : {
    *(.comment)
    *(.eh_frame .eh_frame.*)
  }
}
