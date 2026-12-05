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
 * goes to COM1 receive.
 *
 * SCSI (--dka0): the 53C810 at pci0.3 is axpcore's sym810_t here, in the board
 * model (the PL's sym810.sv is idle, es40_soc sym_rtl = 0).  Its PCI master
 * cycles into guest RAM -- SCRIPTS fetches, table reads, data -- go through the
 * PL's DMA mover behind the core's snoop shim (S00 0x1A-0x1C, 0x25), never
 * straight at DRAM: the core's caches are write-back.  The mover's staging
 * buffer is 8 MB into the window's staging region.
 *
 * axfb (--fb): our framebuffer at pci0.4 (--display :4 shows it, with the
 * keyboard and mouse, in a window on es40_vnc.sh's Xtightvnc); once the guest sets BAR0 the PL
 * decodes it (S00 0x26) and its accesses go to DDR at 0x18000000, which the
 * board model's snapshot reads -- they never come through the window.
 *
 * VGA (--vga ROM, --vga-snap BASE): axpcore's S3 Trio64 at pci0.2, as on the
 * ISS; its screen is written to BASE.txt / BASE.ppm as it changes. */
#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <string>
#include <fcntl.h>
#include <poll.h>
#include <csignal>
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
#include "x_display.hh"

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
  REG_MV_GPA = 0x1a,     /* write : the mover's guest byte address */
  REG_MV_LEN = 0x1b,     /* write : [31] to guest, [23:0] bytes */
  REG_MV_SEQ = 0x1c,     /* write : a new value issues the command */
  REG_MV_STAT = 0x25,    /* read : [31:16] commands done (mod 2^16), [1] busy */
  REG_FB_DECODE = 0x26,  /* write : axfb BAR0 decode {BAR0[31:23], 22'd0, enable} (es40_soc fb_decode) */
};
static const uint32_t MV_SPA = WIN_STG_PA + 0x800000u;   /* ip_hdl's MV_SPA */
static const uint32_t MV_MAX = 0x800000u;                /* to the end of staging */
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

static uint8_t *g_dram = nullptr;
static const uint32_t FB_PA = 0x18000000u;   /* es40_soc FB_PA : axfb's framebuffer in DDR */

/* es40_board_t::fb_decode : the PL takes BAR0 from here on */
static void arm_fb_decode(void *ctx, uint32_t v) {
  (void)ctx;
  g_d->write32(REG_FB_DECODE, v);
}
static uint32_t g_mv_seq = 0;
static win_svc_t *g_win = nullptr;
static bool g_in_mover = false;
/* debug : SIGUSR1 writes the board's I/O ring (ES40_IO_RING=<file>) */
static volatile sig_atomic_t g_io_dump = 0;
static void on_usr1(int) {
  g_io_dump = 1;
}

/* one mover command, waited for : the done count moves once it (and its POST
 * snoop) has finished.  the window is serviced while it waits : the mover's
 * snoops are taken only by an idle L2, and the core may be stalled in the L2
 * on an uncached load that only this loop answers (a deadlock otherwise :
 * 1539 commands ran before the first one hung).  the records cannot start a
 * nested DMA : the 53C810 model masters the bus only from tick(). */
static bool mover(uint64_t gpa, uint32_t n, bool to_guest) {
  if(g_in_mover) {
    fprintf(stderr, "es40_arm: a DMA while the mover is waited for\n");
    return false;
  }
  g_in_mover = true;
  const uint32_t done0 = g_d->read32(REG_MV_STAT) >> 16;
  g_d->write32(REG_MV_GPA, static_cast<uint32_t>(gpa));
  g_d->write32(REG_MV_LEN, (to_guest ? (1u << 31) : 0u) | n);
  g_d->write32(REG_MV_SEQ, ++g_mv_seq);
  for(uint64_t i = 0; i < 100000000ULL; i++) {
    if((g_d->read32(REG_MV_STAT) >> 16) != done0) {
      g_in_mover = false;
      return true;
    }
    win_service_one(g_win);
  }
  g_in_mover = false;
  fprintf(stderr, "es40_arm: the DMA mover did not finish (gpa 0x%llx, %u bytes, %s)\n",
	  static_cast<unsigned long long>(gpa), n, to_guest ? "to guest" : "from guest");
  return false;
}

/* es40_board_t::guest_dma : the 53C810's guest-RAM accesses through the mover */
static bool arm_guest_dma(void *ctx, uint64_t pa, uint8_t *buf, uint32_t n, bool wr) {
  (void)ctx;
  if(pa + n > (1ULL << MEM_BITS)) {
    return false;
  }
  /* debug : check each write into the guest by reading [pa-16, pa+c+16)
   * back through the mover before and after it : the body must be what was
   * written, the 16 bytes either side unchanged (the CPU may race them) */
  static const bool g_mv_verify = getenv("ES40_MV_VERIFY") != nullptr;
  while(n != 0) {
    const uint32_t c = std::min(n, MV_MAX);
    if(wr) {
      const bool chk = g_mv_verify and (pa >= 16) and (c <= 65536);
      static uint8_t before[65536 + 32];
      if(chk) {
	if(!mover(pa - 16, c + 32, false)) {
	  return false;
	}
	win_rmb();
	memcpy(before, g_dram + MV_SPA, c + 32);
      }
      memcpy(g_dram + MV_SPA, buf, c);
      win_wmb();
      if(!mover(pa, c, true)) {
	return false;
      }
      if(chk) {
	if(!mover(pa - 16, c + 32, false)) {
	  return false;
	}
	win_rmb();
	const uint8_t *after = g_dram + MV_SPA;
	for(uint32_t i = 0; i < c + 32; i++) {
	  const bool body = (i >= 16) and (i < c + 16);
	  const uint8_t want = body ? buf[i - 16] : before[i];
	  if(after[i] != want) {
	    fprintf(stderr, "es40_arm: mover verify : write gpa 0x%llx len %u : byte gpa 0x%llx is %02x, want %02x (%s, was %02x)\n",
		    static_cast<unsigned long long>(pa), c,
		    static_cast<unsigned long long>(pa - 16 + i), after[i], want,
		    body ? "body" : "margin", before[i]);
	  }
	}
      }
    }
    else {
      if(!mover(pa, c, false)) {
	return false;
      }
      win_rmb();
      memcpy(buf, g_dram + MV_SPA, c);
    }
    pa += c;
    buf += c;
    n -= c;
  }
  return true;
}

static void board_time() {
  /* now_ns() = icnt * 2 */
  g_cpu.icnt = read_cycles() * g_ns_per_cycle / 2;
}

/* debug : ES40_GAP_LOG prints every gap of more than 10 ms of guest time
 * between window records : the core's retired instructions across it (few =
 * the core sat waiting on this loop) and this process's wall-clock time */
static void gap_check(uint64_t pa) {
  static const bool g_gap = getenv("ES40_GAP_LOG") != nullptr;
  if(!g_gap) {
    return;
  }
  static uint64_t last_ns = 0, last_insn = 0;
  static struct timespec last_wall;
  const uint64_t ns = g_cpu.icnt * 2;
  const uint64_t insn = (static_cast<uint64_t>(g_d->read32(REG_INSNS + 1)) << 32) | g_d->read32(REG_INSNS);
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  if((last_ns != 0) && (ns - last_ns > 10000000ULL)) {
    double wall = (now.tv_sec - last_wall.tv_sec) * 1e3 + (now.tv_nsec - last_wall.tv_nsec) / 1e6;
    fprintf(stderr, "es40_arm: gap guest %.3f ms, core retired %llu insns, arm wall %.3f ms, at guest %.6f s, before pa %llx\n",
	    (ns - last_ns) / 1e6, static_cast<unsigned long long>(insn - last_insn), wall, ns / 1e9,
	    static_cast<unsigned long long>(pa));
  }
  last_ns = ns;
  last_insn = insn;
  last_wall = now;
}

static uint64_t win_read(void *ctx, uint64_t pa, uint32_t bytes) {
  (void)ctx;
  board_time();
  gap_check(pa);
  return g_board->io_read(pa, static_cast<int>(bytes));
}
static void win_write(void *ctx, uint64_t pa, uint64_t v, uint32_t bytes) {
  (void)ctx;
  /* debug : ES40_ARM_AT="pa:value:match" (hex) writes match to the retire
   * ring's trigger register (S00 0x0B) when the guest writes value to pa */
  static uint64_t g_at_pa = 0, g_at_v = 0, g_at_m = 0;
  static const bool g_at = getenv("ES40_ARM_AT") != nullptr &&
    sscanf(getenv("ES40_ARM_AT"), "%lx:%lx:%lx", &g_at_pa, &g_at_v, &g_at_m) == 3;
  if(g_at and (pa == g_at_pa) and (v == g_at_v)) {
    g_d->write32(0x0b, static_cast<uint32_t>(g_at_m));
    fprintf(stderr, "es40_arm: retire ring armed with %lx\n", g_at_m);
  }
  board_time();
  gap_check(pa);
  g_board->io_write(pa, v, static_cast<int>(bytes));
}

int main(int argc, char *argv[]) {
  std::string srm, stub, flash, toy, dpr, disk0, dka0, vga_rom, vga_snap;
  int com2_port = 0;
  int vnc_port = 0;
  std::string display;
  std::string vnc_password;
  bool fb_on = false;
  std::string fb_snap;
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
      ("dka0", po::value<std::string>(&dka0), "disk image for SCSI ID 0 on the 53C810 at pci0.3 (writes stay in memory; the file is never modified)")
      ("com2-tcp", po::value<int>(&com2_port), "COM2 on this TCP port (a kernel debugger : NT /DEBUGPORT=COM2)")
      ("vnc", po::value<int>(&vnc_port), "the axfb screen + keyboard + mouse over VNC on this TCP port (5900 = :0)")
      ("display", po::value<std::string>(&display), "with --fb : the screen in a window on this X display (es40_vnc.sh's Xtightvnc, :4), its keyboard + mouse as PS/2")
      ("vnc-password", po::value<std::string>(&vnc_password), "VNC Authentication with this password (8 characters at most; macOS Screen Sharing needs one)")
      ("fb", po::bool_switch(&fb_on), "axfb (our dumb PCI framebuffer) at pci0.4")
      ("fb-snap", po::value<std::string>(&fb_snap), "write the axfb picture to <base>.ppm as it changes")
      ("vga", po::value<std::string>(&vga_rom), "S3 Trio64 at pci0.2 with this BIOS ROM (86c764x1.bin)")
      ("vga-snap", po::value<std::string>(&vga_snap), "write the VGA screen to <base>.txt / <base>.ppm as it changes")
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
  g_dram = dram;
  memset(dram, 0, DRAM_SIZE);

  /* the board, and the console where the SROM leaves it */
  g_board = new es40_board_t(&g_cpu, MEM_BITS);
  g_board->vnc.password = vnc_password;
  if((not flash.empty() and not g_board->load_flash(flash.c_str())) or
     (not toy.empty() and not g_board->load_toy(toy.c_str())) or
     (not dpr.empty() and not g_board->load_dpr(dpr.c_str())) or
     (not disk0.empty() and not g_board->attach_disk(0, 0, disk0.c_str())) or
     (not dka0.empty() and not g_board->attach_scsi(0, dka0.c_str())) or
     (not vga_rom.empty() and not g_board->attach_vga(vga_rom.c_str())) or
     ((com2_port != 0) and not g_board->com2_tcp(com2_port)) or
     ((vnc_port != 0) and not g_board->vnc.listen_on(vnc_port))) {
    return 1;
  }
  if(fb_on) {
    g_board->attach_fb();
    g_board->fb_snap = fb_snap;
    g_board->fb.use_vram(dram + FB_PA);
    g_board->fb_decode = arm_fb_decode;
  }
  if(not display.empty() and
     (not fb_on or not x_display_start(display, &g_board->fb, phys_addr + FB_PA))) {
    fprintf(stderr, "es40_arm: --display needs --fb and a 24-bit X display\n");
    return 1;
  }
  std::deque<x_input_t> x_in;
  g_board->guest_dma = arm_guest_dma;
  g_board->vga_snap = vga_snap;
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
  g_win = &win;

  /* reset the PL (core, window), with the 21264's reset straps, then run the stub */
  g_d->write32(REG_BASE, static_cast<uint32_t>(phys_addr));
  g_d->write32(REG_MASK, static_cast<uint32_t>(DRAM_SIZE - 1));
  g_d->write32(REG_CONTROL0, 0);
  for(uint32_t r : {(uint32_t)WIN_DB_ANS_LO, (uint32_t)WIN_DB_ANS_HI, (uint32_t)WIN_DB_ANS_SEQ,
		    (uint32_t)WIN_DB_CONS, (uint32_t)REG_EIR, (uint32_t)REG_FB_DECODE}) {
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
  signal(SIGUSR1, on_usr1);
  for(;;) {
    if(g_io_dump) {
      g_io_dump = 0;
      if(getenv("ES40_IO_RING") != nullptr) {
	g_board->io_ring_dump(getenv("ES40_IO_RING"));
      }
    }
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
    /* the 53C810 runs SCRIPTS from board_tick : while it does, tick every
     * pass, not every 256th */
    const bool scripts = g_board->sym_present and g_board->sym.running;
    if(scripts or ((++iter & 255) == 0)) {
      /* the clocked events (the interval timer) */
      board_time();
      g_board->board_tick();
      if(not display.empty()) {
	x_display_input(&x_in);
	for(const x_input_t &e : x_in) {
	  if(e.mouse) {
	    g_board->mouse_motion(e.dx, e.dy, e.buttons);
	  }
	  else {
	    g_board->key_event(e.keysym, e.down);
	  }
	}
	x_in.clear();
      }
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
  x_display_stop();
  if(tty) {
    tcsetattr(0, TCSANOW, &old_tio);
  }
  printf("es40_arm: %llu records (%llu stores, %llu reads, %llu bad)\n",
	 static_cast<unsigned long long>(win.cons), static_cast<unsigned long long>(win.stores),
	 static_cast<unsigned long long>(win.reads), static_cast<unsigned long long>(win.bad_records));
  return 0;
}
