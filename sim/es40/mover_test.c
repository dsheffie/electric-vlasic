/* The RTL DMA mover (es40_soc: dma_mover behind dma_snoop_shim, on lane 1) against
 * the core's caches: runs under axpcore's pal/toy_pal on es40_tb with the checker.
 *
 * es40_tb plays the device side (mv_t in es40_tb.cc): this program writes GPA, LEN,
 * SEED and DOIT at test-device VA 0x70000200.., es40_tb hands the command to the
 * mover, and STATUS (+0x220) reads 0 until it is done, then 1 | errors << 8.
 *  - rd_l1d : guest bytes written by cached stores (dirty in the L1D), mover READ
 *             (guest -> staging); es40_tb checks staging against the checker's
 *             memory and the 16 sentinel bytes after LEN
 *  - rd_l2  : the same with the lines evicted from the L1D (dirty in the L2 only)
 *  - wr     : guard bytes around the buffer and the buffer itself dirty in the L1D,
 *             mover WRITE (staging -> guest); the CPU must then read the pattern
 *             in the buffer and its own guard bytes around it (the first and last
 *             guest lines are partial: their other bytes are the CPU's)
 * each over every guest byte offset 0..15 and lengths 1..4103.  The checker's
 * memory gets a WRITE's bytes at the STATUS read that sees it done, so every
 * later load is checked against it too.
 *
 * build (axpcore's start file, as the pal tests):
 *   alpha-linux-gnu-gcc-10 $AF ../../axpcore/alpha_start.S mover_test.c -o mover_test
 * run:
 *   ./es40_tb -f mover_test --palcode ../../axpcore/pal/toy_pal */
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

#define DEV ((volatile uint8_t *)0x70000000UL)
#define Q(off) (*(volatile uint64_t *)(DEV + (off)))

#define OP_READ 1
#define OP_WRITE 2
#define L1D_SIZE 0x10000UL
#define GUARD 0xa5

/* 128 KB : the first 64 KB is the buffer, +64 KB the L1D conflict range */
static uint8_t buf[0x20000] __attribute__((aligned(0x10000)));
static uint64_t fails = 0;

/* es40_tb's mv_pattern */
static uint8_t pattern(uint64_t seed, uint64_t i) {
  return (uint8_t)(seed ^ (i * 0x9dU) ^ (i >> 7));
}

static uint64_t mover(uint64_t op, uint64_t gpa, uint64_t len, uint64_t seed) {
  Q(0x200) = gpa;
  Q(0x208) = len;
  Q(0x210) = seed;
  /* the command is ordered after the CPU's stores (D4) */
  asm volatile("mb" ::: "memory");
  Q(0x218) = op;
  uint64_t st;
  do {
    st = Q(0x220);
  } while(st == 0);
  /* and the CPU's loads of the buffer after the status load */
  asm volatile("mb" ::: "memory");
  return st;
}

static const uint64_t lens[] = {1, 15, 16, 17, 31, 64, 200, 4103};
#define NLENS (sizeof(lens) / sizeof(lens[0]))

static void fill(uint64_t off, uint64_t len, uint64_t v) {
  volatile uint8_t *p = buf + off;
  for(uint64_t i = 0; i < len; i++) {
    p[i] = (uint8_t)(v + i * 7 + (i >> 5));
  }
}

int main(void) {
  uint64_t n = 0;

  /* rd_l1d : dirty in the L1D, guest -> staging */
  for(uint64_t o = 0; o < 16; o++) {
    for(uint64_t l = 0; l < NLENS; l++) {
      uint64_t off = 0x1000 + o;
      fill(off, lens[l], 0x31 + o + l);
      uint64_t st = mover(OP_READ, (uint64_t)buf + off, lens[l], 0);
      if(st != 1) {
	fails++;
	print_hex("rd_l1d", (o << 32) | (lens[l] << 8) | st);
      }
      n++;
    }
  }
  htif_write("rd_l1d done\n", 12);

  /* rd_l2 : dirty in the L2 only (the L1D conflict range evicts it) */
  for(uint64_t o = 0; o < 16; o += 5) {
    for(uint64_t l = 0; l < NLENS; l++) {
      uint64_t off = 0x3000 + o;
      fill(off, lens[l], 0x77 + o + l);
      volatile uint8_t *c = buf + off + L1D_SIZE;
      uint64_t sum = 0;
      for(uint64_t i = 0; i < lens[l] + 32; i += 16) {
	sum += c[i];
      }
      asm volatile("" :: "r"(sum));
      uint64_t st = mover(OP_READ, (uint64_t)buf + off, lens[l], 0);
      if(st != 1) {
	fails++;
	print_hex("rd_l2", (o << 32) | (lens[l] << 8) | st);
      }
      n++;
    }
  }
  htif_write("rd_l2 done\n", 11);

  /* wr : guards and buffer dirty in the L1D, staging -> guest */
  for(uint64_t o = 0; o < 16; o++) {
    for(uint64_t l = 0; l < NLENS; l++) {
      uint64_t off = 0x6000 + o, len = lens[l], seed = 0x40 + 3 * o + l;
      volatile uint8_t *p = buf + off;
      for(uint64_t i = 0; i < len + 64; i++) {
	p[(int64_t)i - 32] = GUARD;
      }
      uint64_t st = mover(OP_WRITE, (uint64_t)buf + off, len, seed);
      uint64_t bad = 0;
      for(uint64_t i = 0; i < len; i++) {
	bad += (p[i] != pattern(seed, i));
      }
      for(uint64_t i = 1; i <= 32; i++) {
	bad += (p[-(int64_t)i] != GUARD);
	bad += (p[len - 1 + i] != GUARD);
      }
      if((st != 1) || (bad != 0)) {
	fails++;
	print_hex("wr", (o << 40) | (len << 16) | (bad << 8) | st);
      }
      n++;
    }
  }
  htif_write("wr done\n", 8);

  print_hex("cases", n);
  print_hex("fails", fails);
  if(fails == 0) {
    htif_write("mover test PASS\n", 16);
  }
  else {
    htif_write("mover test FAIL\n", 16);
  }
  terminate(fails);
  return 0;
}
