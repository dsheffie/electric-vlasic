/* The RTL 53C810 (es40_soc: sym810.sv) with no SCSI target: registers, interrupts
 * and the SCRIPTS processor, under axpcore's pal/toy_pal on es40_tb with the
 * checker and axpcore's sym810_t as a shadow (es40_tb --es40 true --sym810 true).
 *
 * The program does what a driver does: it programs pci0.3's configuration header
 * (BAR0, BAR1, command) and the Pchip0 DMA windows through the board model, writes
 * SCRIPTS into memory, starts them through DSP and polls ISTAT.  Every check is
 * also made, instruction by instruction and register access by register access,
 * against the shadow by es40_tb; the checks here are the test's own expectations.
 *
 *  - int     : INT, DSTAT SIR, DSPS = the vector, DSP past it
 *  - rw      : Read/Write: move, add, add with carry, or, and, xor, shifts, SET /
 *              CLEAR CARRY, SFBR moves
 *  - xfer    : CALL / RETURN, relative JUMP, data compare with mask, carry test
 *  - mm      : Memory Move memory -> memory, every A<1:0>, A<3:2> skew and
 *              lengths 1-21, with guard bytes; memory -> SCRATCHB and DSA ->
 *              memory through our own memory BAR
 *  - intfly  : INTFLY sets ISTAT INTF and SCRIPTS run on
 *  - sstep   : DCNTL SSM : SSI after each instruction, STD continues
 *  - abrt    : ISTAT ABRT stops a JUMP-to-self loop, DSTAT ABRT
 *  - sto     : SELECT of an absent ID times out (STIME0) : SIST1 STO, SIST0 UDC
 *  - stack   : the general purpose timer (STIME1) fires while DIP is pending :
 *              stacked behind it, SIP once DSTAT is read
 *  - sg      : SCRIPTS fetched through a scatter-gather window
 *  - iid, bf : a zero-count Block Move; a Memory Move to no window
 *  - irq     : DIEN SIR -> INTA/ -> Cchip DRIR<16>, gone once DSTAT is read
 *  - bars    : SCRATCHA through the I/O BAR and configuration registers 80h-FFh
 *
 * build (axpcore's start file, as the pal tests):
 *   alpha-linux-gnu-gcc-10 $AF -Wl,-Ttext-segment=0x01000000 ../../axpcore/alpha_start.S sym_test.c -o sym_test
 * (below the 256 MB of guest RAM a DMA reaches; $AF links at 0x20000000)
 * run:
 *   ./es40_tb -f sym_test --palcode ~/code/axpcore/pal/toy_pal --es40 true --sym810 true */
#include <stdint.h>

volatile uint64_t tohost __attribute__((aligned(64)));
volatile uint64_t fromhost __attribute__((aligned(64)));
uint64_t stack[1024] __attribute__((aligned(16)));
asm(".globl stack_end\nstack_end = stack+8192");
static volatile uint64_t htif_buf[8] __attribute__((aligned(64)));

static void htif_write(const char *buf, uint64_t len) {
  htif_buf[0] = 64;
  htif_buf[1] = 1;
  htif_buf[2] = (uint64_t)buf;
  htif_buf[3] = len;
  tohost = (uint64_t)htif_buf;
  asm volatile("call_pal 0xb0" ::: "memory");
}

static void terminate(uint64_t code) {
  tohost = (code << 1) | 1;
  asm volatile("call_pal 0xb0" ::: "memory");
  for(;;);
}

static void puts_(const char *p) {
  uint64_t n = 0;
  while(p[n]) {
    n++;
  }
  htif_write(p, n);
}

static void print_hex(const char *tag, uint64_t v) {
  char buf[48];
  int n = 0;
  while(tag[n]) {
    buf[n] = tag[n];
    n++;
  }
  buf[n++] = '=';
  for(int i = 15; i >= 0; i--) {
    uint64_t d = (v >> (4 * i)) & 15;
    buf[n++] = d < 10 ? '0' + d : 'a' + d - 10;
  }
  buf[n++] = '\n';
  htif_write(buf, n);
}

/* kernel-mode I/O through the SP1 superpage (es40_test.c) */
#define IO(pa) (0xfffffc0000000000UL | (1UL << 40) | ((pa) & 0xffffffffffUL))
#define PCHIP0 0x80180000000UL
#define CCHIP_DRIR 0x801a0000300UL
#define PCI0_IO 0x801fc000000UL
#define PCI0_CFG 0x801fe000000UL
#define PCI0_MEM 0x80000000000UL
#define SYM_DEV 3

/* where the test puts the 53C810 : BAR1 (memory), BAR0 (I/O, above the ISA ports) */
#define MEMBAR 0x81000000UL
#define IOBAR 0x18000UL
/* window 0 : direct, PCI 0x40000000 (1 GB) -> PA 0; window 1 : scatter-gather,
 * PCI 0xc0000000 (1 MB) through sg_ptes */
#define DIRECT(p) (0x40000000U + (uint32_t)(uint64_t)(p))
#define SG_PCI 0xc0000000U

static void set_mctl(uint64_t v) {
  register uint64_t a0 asm("$16") = v;
  asm volatile("call_pal 0x9d" : : "r"(a0) : "memory");
}

static void stq_io(uint64_t pa, uint64_t v) {
  asm volatile("stq %0, 0(%1)" : : "r"(v), "r"(IO(pa)) : "memory");
}
static uint64_t ldq_io(uint64_t pa) {
  uint64_t v;
  asm volatile("ldq %0, 0(%1)" : "=r"(v) : "r"(IO(pa)) : "memory");
  return v;
}
static void stl_io(uint64_t pa, uint32_t v) {
  asm volatile("stl %0, 0(%1)" : : "r"(v), "r"(IO(pa)) : "memory");
}
static uint32_t ldl_io(uint64_t pa) {
  int64_t v;
  asm volatile("ldl %0, 0(%1)" : "=r"(v) : "r"(IO(pa)) : "memory");
  return (uint32_t)v;
}
static void stb_io(uint64_t pa, uint8_t v) {
  asm volatile(".arch ev56\n\tstb %0, 0(%1)" : : "r"(v), "r"(IO(pa)) : "memory");
}
static uint8_t ldbu_io(uint64_t pa) {
  uint64_t v;
  asm volatile(".arch ev56\n\tldbu %0, 0(%1)" : "=r"(v) : "r"(IO(pa)) : "memory");
  return v;
}

/* the operating registers, through the memory BAR */
#define R(off) (PCI0_MEM + MEMBAR + (off))
#define SCNTL0 0x00
#define SFBR 0x08
#define DSTAT 0x0c
#define DSA 0x10
#define ISTAT 0x14
#define TEMP 0x1c
#define DBC 0x24
#define DNAD 0x28
#define DSP 0x2c
#define DSPS 0x30
#define SCRATCHA 0x34
#define DMODE 0x38
#define DIEN 0x39
#define DCNTL 0x3b
#define SIEN0 0x40
#define SIEN1 0x41
#define SIST0 0x42
#define SIST1 0x43
#define STIME0 0x48
#define STIME1 0x49
#define SCRATCHB 0x5c

static uint64_t fails = 0;
static void check(const char *tag, uint64_t got, uint64_t want) {
  if(got != want) {
    fails++;
    print_hex(tag, got);
    print_hex("  want", want);
  }
}

/* ---- SCRIPTS encodings (Data Manual chapter 6) ---- */
#define RW(opc, oper, reg, d8) ((1U << 30) | ((uint32_t)(opc) << 27) | ((uint32_t)(oper) << 24) | ((uint32_t)(reg) << 16) | ((uint32_t)(d8) << 8))
#define MOVE_IMM(reg, d8) RW(7, 0, reg, d8)          /* reg = data8 */
#define REG_OP(reg, oper, d8) RW(7, oper, reg, d8)   /* reg = reg op data8 */
#define TO_SFBR(reg, oper, d8) RW(6, oper, reg, d8)  /* SFBR = reg op data8 */
#define FROM_SFBR(reg, oper, d8) RW(5, oper, reg, d8) /* reg = SFBR op data8 */
#define OP_SHL 1
#define OP_OR 2
#define OP_XOR 3
#define OP_AND 4
#define OP_SHR 5
#define OP_ADD 6
#define OP_ADC 7
#define SET_CARRY 0x58000400U
#define CLEAR_CARRY 0x60000400U
#define JMP 0x80000000U                  /* conditional : with IF_* / IFNOT_* */
#define JUMP 0x80080000U                 /* always */
#define CALL 0x88080000U
#define RETURN 0x90080000U
#define INT 0x98080000U
#define INTFLY 0x98180000U
#define REL (1U << 23)
#define IF_DATA(d) (0x000c0000U | (d))   /* jump if SFBR == data */
#define IFNOT_DATA(d) (0x00040000U | (d))
#define MASK(m) ((uint32_t)(m) << 8)
#define IF_CARRY 0x00280000U
#define IFNOT_CARRY 0x00200000U
#define MEMMOVE(n) (0xc0000000U | (n))
#define SELECT_ATN(id) (0x41000000U | ((uint32_t)(id) << 16))
#define WAIT_PHASE 0x80030000U           /* JUMP if phase (wait for a valid phase) */

static uint32_t scr[256] __attribute__((aligned(64)));
static uint8_t mmbuf[256] __attribute__((aligned(64)));
static uint64_t sg_ptes[128] __attribute__((aligned(1024)));
static uint32_t sg_page[2048] __attribute__((aligned(8192)));

/* SCRIPTS start at pci; wait for DIP or SIP; returns ISTAT */
static uint8_t run(uint32_t pci) {
  asm volatile("mb" ::: "memory");
  stl_io(R(DSP), pci);
  uint8_t is;
  do {
    is = ldbu_io(R(ISTAT));
  } while((is & 0x03) == 0);
  asm volatile("mb" ::: "memory");
  return is;
}

static void t_int(void) {
  scr[0] = INT;
  scr[1] = 0xdead0001;
  uint8_t is = run(DIRECT(scr));
  check("int istat", is & 0x03, 0x01);
  check("int dstat", ldbu_io(R(DSTAT)), 0x84);      /* DFE | SIR */
  check("int dsps", ldl_io(R(DSPS)), 0xdead0001);
  check("int dsp", ldl_io(R(DSP)), DIRECT(&scr[2]));
  check("int istat after", ldbu_io(R(ISTAT)) & 0x03, 0);
}

static void t_rw(void) {
  int n = 0;
  scr[n++] = MOVE_IMM(SCRATCHA, 0x5a); scr[n++] = 0;
  scr[n++] = REG_OP(SCRATCHA, OP_ADD, 0x13); scr[n++] = 0;      /* 6d */
  scr[n++] = TO_SFBR(SCRATCHA, 0, 0); scr[n++] = 0;             /* SFBR = 6d */
  scr[n++] = FROM_SFBR(SCRATCHA + 1, 0, 0); scr[n++] = 0;       /* A1 = 6d */
  scr[n++] = REG_OP(SCRATCHA + 1, OP_OR, 0x80); scr[n++] = 0;   /* ed */
  scr[n++] = REG_OP(SCRATCHA + 1, OP_AND, 0xf3); scr[n++] = 0;  /* e1 */
  scr[n++] = REG_OP(SCRATCHA + 1, OP_XOR, 0xff); scr[n++] = 0;  /* 1e */
  scr[n++] = MOVE_IMM(SCRATCHA + 2, 0x81); scr[n++] = 0;
  scr[n++] = CLEAR_CARRY; scr[n++] = 0;
  scr[n++] = REG_OP(SCRATCHA + 2, OP_SHL, 0); scr[n++] = 0;     /* 02, carry 1 */
  scr[n++] = REG_OP(SCRATCHA + 2, OP_SHL, 0); scr[n++] = 0;     /* 05, carry 0 */
  scr[n++] = REG_OP(SCRATCHA + 2, OP_SHR, 0); scr[n++] = 0;     /* 02, carry 1 */
  scr[n++] = MOVE_IMM(SCRATCHA + 3, 0xf0); scr[n++] = 0;
  scr[n++] = REG_OP(SCRATCHA + 3, OP_ADD, 0x20); scr[n++] = 0;  /* 10, carry 1 */
  scr[n++] = REG_OP(SCRATCHA + 3, OP_ADC, 0x01); scr[n++] = 0;  /* 12, carry 0 */
  scr[n++] = SET_CARRY; scr[n++] = 0;
  scr[n++] = REG_OP(SCRATCHA + 3, OP_ADC, 0x00); scr[n++] = 0;  /* 13 */
  scr[n++] = FROM_SFBR(SCRATCHB, OP_ADD, 0x01); scr[n++] = 0;   /* B0 = 6e */
  scr[n++] = INT; scr[n++] = 2;
  run(DIRECT(scr));
  check("rw dstat", ldbu_io(R(DSTAT)), 0x84);
  check("rw scratcha", ldl_io(R(SCRATCHA)), 0x13021e6d);
  check("rw scratchb0", ldbu_io(R(SCRATCHB)), 0x6e);
  check("rw sfbr", ldbu_io(R(SFBR)), 0x6d);
}

static void t_xfer(void) {
  int n = 0;
  /* 0 */ scr[n++] = MOVE_IMM(SCRATCHB, 0); scr[n++] = 0;
  /* 2 */ scr[n++] = CALL; scr[n++] = DIRECT(&scr[30]);
  /* 4 */ scr[n++] = MOVE_IMM(SFBR, 0x42); scr[n++] = 0;
  /* 6 */ scr[n++] = JMP | IFNOT_DATA(0x42); scr[n++] = DIRECT(&scr[40]);  /* not taken */
  /* 8 */ scr[n++] = JMP | IF_DATA(0x40) | MASK(0x03); scr[n++] = DIRECT(&scr[12]);  /* taken */
  /* 10 */ scr[n++] = INT; scr[n++] = 0xbad1;
  /* 12 */ scr[n++] = SET_CARRY; scr[n++] = 0;
  /* 14 */ scr[n++] = JMP | IFNOT_CARRY; scr[n++] = DIRECT(&scr[40]);  /* not taken */
  /* 16 */ scr[n++] = JMP | REL | IF_CARRY; scr[n++] = 16;              /* to 22 */
  /* 18 */ scr[n++] = INT; scr[n++] = 0xbad2;
  /* 20 */ scr[n++] = INT; scr[n++] = 0xbad3;
  /* 22 */ scr[n++] = REG_OP(SCRATCHB, OP_ADD, 0x10); scr[n++] = 0;
  /* 24 */ scr[n++] = INT; scr[n++] = 3;
  n = 30;
  /* 30 */ scr[n++] = REG_OP(SCRATCHB, OP_ADD, 0x01); scr[n++] = 0;
  /* 32 */ scr[n++] = RETURN; scr[n++] = 0;
  n = 40;
  /* 40 */ scr[n++] = INT; scr[n++] = 0xbad4;
  run(DIRECT(scr));
  check("xfer dstat", ldbu_io(R(DSTAT)), 0x84);
  check("xfer dsps", ldl_io(R(DSPS)), 3);
  check("xfer scratchb", ldbu_io(R(SCRATCHB)), 0x11);
  check("xfer temp", ldl_io(R(TEMP)), DIRECT(&scr[4]));
}

/* Memory Move memory -> memory : src and dst share A<1:0>; dst A<3:2> skewed */
static void t_mm(void) {
  uint64_t bad = 0;
  for(uint32_t a = 0; a < 4; a++) {
    for(uint32_t skew = 0; skew < 16; skew += 4) {
      for(uint32_t len = 1; len <= 21; len += 4) {
	volatile uint8_t *src = mmbuf + 8 + a;
	volatile uint8_t *dst = mmbuf + 96 + skew + a;
	for(int i = 0; i < 256; i++) {
	  ((volatile uint8_t *)mmbuf)[i] = 0xa5;
	}
	for(uint32_t i = 0; i < len; i++) {
	  src[i] = (uint8_t)(i * 7 + a + len);
	}
	scr[0] = MEMMOVE(len);
	scr[1] = DIRECT(src);
	scr[2] = DIRECT(dst);
	scr[3] = INT;
	scr[4] = 4;
	run(DIRECT(scr));
	check("mm dstat", ldbu_io(R(DSTAT)), 0x84);
	check("mm dnad", ldl_io(R(DNAD)), DIRECT(dst + len));
	for(int i = 96 - 16; i < 160; i++) {
	  uint8_t want = ((i >= 96 + (int)(skew + a)) && (i < 96 + (int)(skew + a + len))) ?
	    (uint8_t)((i - 96 - skew - a) * 7 + a + len) : 0xa5;
	  bad += (mmbuf[i] != want);
	}
      }
    }
  }
  check("mm bad bytes", bad, 0);

  /* memory -> SCRATCHB, DSA -> memory, through our own memory BAR */
  *(volatile uint32_t *)(mmbuf + 0) = 0x76543210;
  stl_io(R(DSA), 0xfeedf00d);
  *(volatile uint32_t *)(mmbuf + 4) = 0;
  scr[0] = MEMMOVE(4);
  scr[1] = DIRECT(mmbuf);
  scr[2] = MEMBAR + SCRATCHB;
  scr[3] = MEMMOVE(4);
  scr[4] = MEMBAR + DSA;
  scr[5] = DIRECT(mmbuf + 4);
  scr[6] = INT;
  scr[7] = 5;
  run(DIRECT(scr));
  check("mmr dstat", ldbu_io(R(DSTAT)), 0x84);
  check("mmr scratchb", ldl_io(R(SCRATCHB)), 0x76543210);
  check("mmr mem", *(volatile uint32_t *)(mmbuf + 4), 0xfeedf00d);
}

static void t_intfly(void) {
  scr[0] = INTFLY; scr[1] = 0x77;
  scr[2] = MOVE_IMM(SCRATCHB, 0x99); scr[3] = 0;
  scr[4] = INT; scr[5] = 6;
  uint8_t is = run(DIRECT(scr));
  check("intfly istat", is & 0x07, 0x05);             /* INTF | DIP */
  check("intfly scratchb", ldbu_io(R(SCRATCHB)), 0x99);
  check("intfly dstat", ldbu_io(R(DSTAT)), 0x84);
  stb_io(R(ISTAT), 0x04);                             /* clear INTF */
  check("intfly istat after", ldbu_io(R(ISTAT)) & 0x07, 0);
}

static void t_sstep(void) {
  scr[0] = MOVE_IMM(SCRATCHB, 1); scr[1] = 0;
  scr[2] = REG_OP(SCRATCHB, OP_ADD, 1); scr[3] = 0;
  scr[4] = INT; scr[5] = 7;
  stb_io(R(DCNTL), 0x10);                             /* SSM */
  run(DIRECT(scr));
  check("sstep 1", ldbu_io(R(DSTAT)), 0x88);          /* DFE | SSI */
  check("sstep 1 b", ldbu_io(R(SCRATCHB)), 1);
  stb_io(R(DCNTL), 0x14);                             /* SSM | STD */
  while((ldbu_io(R(ISTAT)) & 1) == 0) {
  }
  check("sstep 2", ldbu_io(R(DSTAT)), 0x88);
  check("sstep 2 b", ldbu_io(R(SCRATCHB)), 2);
  stb_io(R(DCNTL), 0x00);
  stb_io(R(DCNTL), 0x04);                             /* STD, no single step */
  while((ldbu_io(R(ISTAT)) & 1) == 0) {
  }
  check("sstep 3", ldbu_io(R(DSTAT)), 0x84);
}

static void t_abrt(void) {
  scr[0] = JUMP; scr[1] = DIRECT(&scr[0]);
  asm volatile("mb" ::: "memory");
  stl_io(R(DSP), DIRECT(scr));
  for(int i = 0; i < 50; i++) {
    check("abrt running", ldbu_io(R(ISTAT)) & 0x03, 0);
  }
  stb_io(R(ISTAT), 0x80);
  while((ldbu_io(R(ISTAT)) & 1) == 0) {
  }
  check("abrt dstat", ldbu_io(R(DSTAT)), 0x90);       /* DFE | ABRT */
  stb_io(R(ISTAT), 0x00);
  check("abrt istat", ldbu_io(R(ISTAT)), 0);
}

static void t_sto(void) {
  stb_io(R(STIME0), 0x01);                            /* SEL : 100us */
  scr[0] = SELECT_ATN(1); scr[1] = DIRECT(&scr[8]);
  scr[2] = WAIT_PHASE; scr[3] = DIRECT(&scr[8]);
  scr[4] = INT; scr[5] = 0xbad5;
  scr[8] = INT; scr[9] = 0xbad6;
  uint8_t is = run(DIRECT(scr));
  check("sto istat", is & 0x03, 0x02);                /* SIP */
  check("sto sist0", ldbu_io(R(SIST0)), 0x04);        /* UDC */
  check("sto sist1", ldbu_io(R(SIST1)), 0x04);        /* STO */
  check("sto istat after", ldbu_io(R(ISTAT)) & 0x03, 0);
  check("sto dsp", ldl_io(R(DSP)), DIRECT(&scr[4]));
  stb_io(R(STIME0), 0x00);
}

static void t_stack(void) {
  stb_io(R(SIEN1), 0x02);                             /* GEN enabled : it stops SCRIPTS */
  scr[0] = INT; scr[1] = 8;
  run(DIRECT(scr));
  stb_io(R(STIME1), 0x01);                            /* GEN : 100us from now */
  /* wait it out with DIP pending : the GEN interrupt stacks */
  for(int i = 0; i < 12000; i++) {
    asm volatile("" ::: "memory");
    check("stack istat", ldbu_io(R(ISTAT)) & 0x03, 0x01);
  }
  check("stack dstat", ldbu_io(R(DSTAT)), 0x84);
  check("stack istat sip", ldbu_io(R(ISTAT)) & 0x03, 0x02);
  check("stack sist1", ldbu_io(R(SIST1)), 0x02);
  check("stack istat clear", ldbu_io(R(ISTAT)) & 0x03, 0);
  stb_io(R(SIEN1), 0x00);
}

static void t_sg(void) {
  /* PCI SG_PCI + 0x2000 -> sg_page; the rest invalid */
  for(int i = 0; i < 128; i++) {
    ((volatile uint64_t *)sg_ptes)[i] = 0;
  }
  sg_ptes[1] = (((uint64_t)sg_page >> 13) << 1) | 1;
  stq_io(PCHIP0 + 0x040, SG_PCI | 3);                 /* WSBA1 : enabled, SG */
  stq_io(PCHIP0 + 0x140, 0);                          /* WSM1 : 1 MB */
  stq_io(PCHIP0 + 0x240, (uint64_t)sg_ptes);          /* TBA1 */
  sg_page[0] = MOVE_IMM(SCRATCHB, 0x3c); sg_page[1] = 0;
  sg_page[2] = JUMP | REL; sg_page[3] = 0x100 - 16;   /* to word 0x40 */
  sg_page[0x40] = INT; sg_page[0x41] = 9;
  run(SG_PCI + 0x2000);
  check("sg dstat", ldbu_io(R(DSTAT)), 0x84);
  check("sg dsps", ldl_io(R(DSPS)), 9);
  check("sg scratchb", ldbu_io(R(SCRATCHB)), 0x3c);
  /* an invalid PTE : a bus fault on the fetch */
  run(SG_PCI + 0x4000);
  check("sg bf", ldbu_io(R(DSTAT)), 0xa0);           /* DFE | BF */
}

static void t_iid_bf(void) {
  scr[0] = 0x08000000; scr[1] = DIRECT(mmbuf);        /* Block Move with a zero byte count */
  run(DIRECT(scr));
  check("iid dstat", ldbu_io(R(DSTAT)), 0x81);
  scr[0] = MEMMOVE(4); scr[1] = DIRECT(mmbuf); scr[2] = 0x20000000;   /* no window */
  scr[3] = INT; scr[4] = 0xbad7;
  run(DIRECT(scr));
  check("bf dstat", ldbu_io(R(DSTAT)), 0xa0);
}

static void t_irq(void) {
  stb_io(R(DIEN), 0x04);                              /* SIR */
  scr[0] = INT; scr[1] = 10;
  run(DIRECT(scr));
  check("irq drir", (ldq_io(CCHIP_DRIR) >> 16) & 1, 1);
  check("irq dstat", ldbu_io(R(DSTAT)), 0x84);
  check("irq drir after", (ldq_io(CCHIP_DRIR) >> 16) & 1, 0);
  stb_io(R(DIEN), 0x00);
}

static void t_bars(void) {
  stl_io(R(SCRATCHA), 0x0badcafe);
  check("bars io", ldl_io(PCI0_IO + IOBAR + SCRATCHA), 0x0badcafe);
  check("bars io mirror", ldl_io(PCI0_IO + IOBAR + 0x80 + SCRATCHA), 0x0badcafe);
  check("bars cfg", ldl_io(PCI0_CFG + (SYM_DEV << 11) + 0x80 + SCRATCHA), 0x0badcafe);
  stb_io(PCI0_IO + IOBAR + SCRATCHA + 1, 0x11);
  check("bars mem", ldl_io(R(SCRATCHA)), 0x0bad11fe);
}

int main(void) {
  set_mctl(2 << 1);   /* SPE<1> : the 41-bit kernel superpage */
  /* pci0.3 : BAR0 (I/O), BAR1 (memory), command : I/O, memory, bus master */
  check("vendor", ldl_io(PCI0_CFG + (SYM_DEV << 11) + 0x00), 0x00011000);
  stl_io(PCI0_CFG + (SYM_DEV << 11) + 0x10, IOBAR);
  stl_io(PCI0_CFG + (SYM_DEV << 11) + 0x14, MEMBAR);
  stl_io(PCI0_CFG + (SYM_DEV << 11) + 0x04, 0x7);
  /* Pchip0 window 0 : direct, PCI 0x40000000 + 1 GB -> PA 0 */
  stq_io(PCHIP0 + 0x000, 0x40000001);
  stq_io(PCHIP0 + 0x100, 0x3ff00000);
  stq_io(PCHIP0 + 0x200, 0);
  check("istat reset", ldbu_io(R(ISTAT)), 0);
  check("scntl0 reset", ldbu_io(R(SCNTL0)), 0xc0);

  t_int(); puts_("int done\n");
  t_rw(); puts_("rw done\n");
  t_xfer(); puts_("xfer done\n");
  t_mm(); puts_("mm done\n");
  t_intfly(); puts_("intfly done\n");
  t_sstep(); puts_("sstep done\n");
  t_abrt(); puts_("abrt done\n");
  t_sto(); puts_("sto done\n");
  t_stack(); puts_("stack done\n");
  t_sg(); puts_("sg done\n");
  t_iid_bf(); puts_("iid/bf done\n");
  t_irq(); puts_("irq done\n");
  t_bars(); puts_("bars done\n");

  print_hex("fails", fails);
  puts_(fails ? "sym810 test FAIL\n" : "sym810 test PASS\n");
  terminate(fails);
  return 0;
}
