/* es40_arm.cc -- the ARM side of the Electric Vlasic ES40 on the Ultra96-v2.
 *
 * The PL runs axpcore (the 21264) and the PA<43> split (rtl/es40/es40_soc.sv);
 * every I/O-space access the core makes is a record in the window's ring
 * (rtl/common/arm_window.sv).  This program runs the whole board behind it:
 * axpcore's es40_board_t (Tsunami, the M1543C and its 8259s / 8254 / RTC /
 * COM1 / 8042, flash, DPR, PCI config, IDE PIO), served by win_service.h -- the
 * same code es40_tb runs in co-sim.
 *
 * DRAM (the 496 MB the kernel reserves, base = S00 write 0x06, mask = write 0x08):
 *   0x00000000  guest RAM, pa = offset (256 MB : es40_board_t mem_bits 28)
 *               SRM's payload at 0x900000, the SROM stand-in (pal/srom_stub) at
 *               its ELF addresses (0xfef0000 ..)
 *   0x1e000000  the window's staging region (16 MB, to the end)
 *
 * Boot (as es40_tb --srm): the core resets in PALmode with PAL_BASE = the stub's
 * entry and I_CTL = 0x502086 (the reset straps, S00 0x04[25:24], 0x09, 0x0A),
 * then resumes at the stub, which enters SRM where the SROM would leave it.
 *
 * Time: the board model's clock (es40_board_t::now_ns = icnt * 2) comes from the
 * PL's cycle counter (S00 read 0x2a/0x2b), so its interval timer, RTC and 8254
 * keep real time at the PL clock (--ns-per-cycle, 20 at 50 MHz).
 *
 * The console: COM1 transmit goes to stdout (the model writes it); stdin, raw,
 * goes to COM1 receive. */
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <string>
#include <fcntl.h>
#include <poll.h>
#include <termios.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <boost/program_options.hpp>
#include "driver.hh"
#include "es40_board.hh"
#include "globals.hh"
#include "loadelf.hh"
#include "win_service.h"

namespace po = boost::program_options;

/* axpcore's ELF loader records these (the simulators define them) */
uint32_t globals::tohost_addr = 0;
uint32_t globals::fromhost_addr = 0;
std::map<std::string, uint32_t> globals::symtab;

/* S00_AXI registers (Kodiak's map; the ES40 meanings in ip_hdl/axi_is_the_worst_v1_0.v) */
enum {
  REG_CONTROL0 = 0x00, REG_CONTROL = 0x04, REG_RESUME_PC = 0x05, REG_BASE = 0x06,
  REG_MAGIC = 0x08, REG_MASK = 0x08,
  REG_PAL_BASE = 0x09,   /* reset_pal_base[31:0] (Kodiak's bp_pc) */
  REG_I_CTL = 0x0a,      /* reset_i_ctl[31:0] (Kodiak's bp_wp_addr) */
  REG_EIR = 0x2a,        /* write : alpha_eir[5:0], the Tsunami's irq_h<5:0> */
  REG_CYCLE_LO = 0x2a, REG_CYCLE_HI = 0x2b,   /* read : the PL's cycle counter */
  REG_STATUS = 0x03, REG_LAST_PC = 0x07, REG_INSNS = 0x28,
};
static const uint32_t CTRL_RESET = 1u << 0, CTRL_RESUME = 1u << 1;
static const uint32_t CTRL_PAL_EN = 1u << 24, CTRL_PALMODE = 1u << 25;
static const uint32_t STATUS_READY = 1u << 0;   /* ready_for_resume */
static const uint32_t MAGIC = 0x7370696d;
static const uint64_t DRAM_SIZE = 496ULL << 20;   /* reserved by the kernel: never past it */
static const uint32_t MEM_BITS = 28;              /* guest RAM 256 MB */
static const uint32_t RESET_I_CTL = 0x502086;     /* IC_EN, SDE1, SL_XMIT, ST_WAIT_64K, TB_MB_EN */

static Driver *g_d = nullptr;

static void doorbell(void *ctx, uint32_t reg, uint32_t v) {
  (void)ctx;
  g_d->write32(reg, v);
}

static uint64_t read_cycles() {
  for(;;) {
    const uint32_t hi0 = g_d->read32(REG_CYCLE_HI);
    const uint32_t lo = g_d->read32(REG_CYCLE_LO);
    const uint32_t hi1 = g_d->read32(REG_CYCLE_HI);
    if(hi0 == hi1) {
      return (static_cast<uint64_t>(hi1) << 32) | lo;
    }
  }
}

/* the board's view of the CPU : its time base, the interrupt lines (static : zeroed) */
static alpha_state_t g_cpu;
static es40_board_t *g_board = nullptr;
static uint32_t g_ns_per_cycle = 20;

static void board_time() {
  /* now_ns() = icnt * 2 */
  g_cpu.icnt = read_cycles() * g_ns_per_cycle / 2;
}

static uint64_t win_read(void *ctx, uint64_t pa, uint32_t bytes) {
  (void)ctx;
  board_time();
  return g_board->io_read(pa, static_cast<int>(bytes));
}
static void win_write(void *ctx, uint64_t pa, uint64_t v, uint32_t bytes) {
  (void)ctx;
  board_time();
  g_board->io_write(pa, v, static_cast<int>(bytes));
}

int main(int argc, char *argv[]) {
  std::string srm, stub, flash, toy, dpr, disk0;
  uint64_t control = 0xa0050000ULL;   /* the BD address of the axi_is_the_worst slave (Kodiak's) */
  try {
    po::options_description desc("Options");
    desc.add_options()
      ("help", "Print help messages")
      ("srm", po::value<std::string>(&srm)->required(), "ES40 SRM ROM (cl67srmrom.exe)")
      ("stub", po::value<std::string>(&stub)->required(), "the SROM stand-in (axpcore pal/srom_stub, ELF)")
      ("flash", po::value<std::string>(&flash), "ES40 boot flash image (2 MB raw) : the SRM environment")
      ("toy", po::value<std::string>(&toy), "ES40 CMOS image (256 bytes)")
      ("dpr", po::value<std::string>(&dpr), "ES40 DPR image (ES40-Emu dpr.rom)")
      ("dqa0", po::value<std::string>(&disk0), "disk image for the primary IDE master (writes stay in memory; the file is never modified)")
      ("control", po::value<uint64_t>(&control), "physical address of the S00_AXI registers")
      ("ns-per-cycle", po::value<uint32_t>(&g_ns_per_cycle), "PL clock period in ns (20 = 50 MHz) : the board's time base")
      ;
    po::variables_map vm;
    po::store(po::parse_command_line(argc, argv, desc), vm);
    if(vm.count("help")) {
      std::cout << desc << "\n";
      return 0;
    }
    po::notify(vm);
  }
  catch(po::error &e) {
    std::cerr << "command-line error : " << e.what() << "\n";
    return -1;
  }

  /* the reserved DRAM and the PL's registers */
  uint64_t phys_addr = 0;
  int fd = open("/dev/rv64core_fpga", O_RDWR | O_SYNC);
  if(fd < 0 or ioctl(fd, 0, &phys_addr) < 0) {
    fprintf(stderr, "es40_arm: cannot get the FPGA memory region\n");
    return 1;
  }
  close(fd);
  g_d = new Driver(control);
  if(g_d->read32(REG_MAGIC) != MAGIC) {
    fprintf(stderr, "es40_arm: no core at 0x%llx\n", static_cast<unsigned long long>(control));
    return 1;
  }
  fd = open("/dev/mem", O_RDWR | O_SYNC);
  if(fd < 0) {
    perror("/dev/mem");
    return 1;
  }
  void *v = mmap(nullptr, DRAM_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, phys_addr);
  if(v == MAP_FAILED) {
    perror("mmap");
    return 1;
  }
  uint8_t *dram = static_cast<uint8_t*>(v);
  memset(dram, 0, DRAM_SIZE);

  /* the board, and the console where the SROM leaves it */
  g_board = new es40_board_t(&g_cpu, MEM_BITS);
  if((not flash.empty() and not g_board->load_flash(flash.c_str())) or
     (not toy.empty() and not g_board->load_toy(toy.c_str())) or
     (not dpr.empty() and not g_board->load_dpr(dpr.c_str())) or
     (not disk0.empty() and not g_board->attach_disk(0, 0, disk0.c_str()))) {
    return 1;
  }
  if(not es40_load_srm_rom(dram, srm.c_str())) {
    return 1;
  }
  if(not flash.empty() and es40_load_srm_flash(dram, g_board->flash.mem)) {
    printf("es40_arm: console loaded from the flash SRM partition\n");
  }
  uint64_t entry = 0;
  if(not load_alpha_elf(stub.c_str(), dram, entry)) {
    fprintf(stderr, "es40_arm: cannot load %s\n", stub.c_str());
    return 1;
  }
  printf("es40_arm: DRAM at 0x%llx, SRM + stub loaded, PAL_BASE 0x%llx\n",
	 static_cast<unsigned long long>(phys_addr), static_cast<unsigned long long>(entry));

  win_svc_t win;
  win_dev_t dev;
  dev.ctx = nullptr;
  dev.read = win_read;
  dev.write = win_write;
  win_init(&win, dram + WIN_STG_PA, doorbell, nullptr, dev);

  /* reset the PL (core, window), with the 21264's reset straps, then run the stub */
  g_d->write32(REG_BASE, static_cast<uint32_t>(phys_addr));
  g_d->write32(REG_MASK, static_cast<uint32_t>(DRAM_SIZE - 1));
  g_d->write32(REG_CONTROL0, 0);
  for(uint32_t r : {(uint32_t)WIN_DB_ANS_LO, (uint32_t)WIN_DB_ANS_HI, (uint32_t)WIN_DB_ANS_SEQ,
		    (uint32_t)WIN_DB_CONS, (uint32_t)REG_EIR}) {
    g_d->write32(r, 0);
  }
  g_d->write32(REG_PAL_BASE, static_cast<uint32_t>(entry));
  g_d->write32(REG_I_CTL, RESET_I_CTL);
  g_d->write32(REG_RESUME_PC, static_cast<uint32_t>(entry));
  const uint32_t straps = CTRL_PAL_EN | CTRL_PALMODE;
  g_d->write32(REG_CONTROL, straps | CTRL_RESET);
  usleep(10000);
  g_d->write32(REG_CONTROL, straps);
  for(int i = 0; (i < 1000) and not (g_d->read32(REG_STATUS) & STATUS_READY); i++) {
    usleep(1000);
  }
  if(not (g_d->read32(REG_STATUS) & STATUS_READY)) {
    fprintf(stderr, "es40_arm: the core is not ready after reset (status 0x%08x)\n", g_d->read32(REG_STATUS));
    return 1;
  }
  g_d->write32(REG_CONTROL, straps | CTRL_RESUME);
  usleep(1000);
  g_d->write32(REG_CONTROL, straps);
  printf("es40_arm: running: status 0x%08x, %u insns, last pc 0x%08x\n",
	 g_d->read32(REG_STATUS), g_d->read32(REG_INSNS), g_d->read32(REG_LAST_PC));
  fflush(stdout);

  /* the console: stdin raw, into COM1 */
  struct termios old_tio, tio;
  const bool tty = (tcgetattr(0, &old_tio) == 0);
  if(tty) {
    tio = old_tio;
    tio.c_lflag &= ~(ICANON | ECHO);
    tcsetattr(0, TCSANOW, &tio);
  }
  g_board->console_input_sent = true;   /* typed input goes in as it comes */
  uint32_t eir = 0;
  uint64_t iter = 0;
  for(;;) {
    /* the window, a batch at a time */
    for(int i = 0; i < 64; i++) {
      if(not win_service_one(&win)) {
	break;
      }
    }
    if(win.bad_records != 0) {
      fprintf(stderr, "es40_arm: a bad window record, stopping\n");
      break;
    }
    if((++iter & 255) == 0) {
      /* the clocked events (the interval timer) */
      board_time();
      g_board->board_tick();
      struct pollfd pfd = {0, POLLIN, 0};
      if(poll(&pfd, 1, 0) > 0) {
	uint8_t ch;
	if(read(0, &ch, 1) == 1) {
	  g_board->console_input.push_back((ch == '\n') ? '\r' : static_cast<char>(ch));
	  g_board->console_feed(g_board->uart[0]);
	  g_board->uart_irq_pending(g_board->uart[0]);
	}
      }
    }
    const uint32_t ne = static_cast<uint32_t>(g_cpu.eir) & 0x3f;
    if(ne != eir) {
      eir = ne;
      g_d->write32(REG_EIR, eir);
    }
  }
  if(tty) {
    tcsetattr(0, TCSANOW, &old_tio);
  }
  printf("es40_arm: %llu records (%llu stores, %llu reads, %llu bad)\n",
	 static_cast<unsigned long long>(win.cons), static_cast<unsigned long long>(win.stores),
	 static_cast<unsigned long long>(win.reads), static_cast<unsigned long long>(win.bad_records));
  return 0;
}
