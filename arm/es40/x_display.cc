/* x_display.cc -- es40_arm --display (x_display.hh).  Kodiak's arm/x_display.cc
 * (itself after henry's ultra96v2_driver/newport_arm.cc), re-targeted to axfb:
 * one thread owns the X connection, redraws the rows that changed at
 * FRAME_NS, and queues key and pointer events for the main loop, which feeds
 * them to the PS/2 keyboard and mouse (es40_board_t::key_event / mouse_motion).
 *
 * The VRAM is read through a mapping of its own, cacheable and read-only (the
 * board model's is the O_SYNC device mapping, ~10x slower to read).  The ARM's
 * caches are not coherent with the PL's writes, so each line is cleaned +
 * invalidated (dc civac, allowed at EL0 on arm64 Linux) before it is read;
 * this mapping is never written, so the clean is a no-op.  The mode and the
 * palette are read from the model racily: a frame can tear, the next is right. */
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <mutex>
#include <thread>
#include <vector>
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include "axfb.hh"
#include "x_display.hh"

static const long FRAME_NS = 40000000L;   /* 25 Hz */
/* the PS/2 mouse is relative and NT accelerates it, so the guest's cursor
 * drifts from ours; at our window's edge, push the guest past its edge too so
 * both clamp at the same place */
static const int32_t EDGE_PUSH = 64;

static std::thread g_thr;
static std::atomic<bool> g_stop{false};
static std::mutex g_lock;
static std::deque<x_input_t> g_in;

/* drop [p, p+n) from the ARM's caches so the next read comes from DRAM */
static void cache_inval(const uint8_t *p, uint32_t n) {
#ifdef __aarch64__
  const uintptr_t a0 = reinterpret_cast<uintptr_t>(p) & ~static_cast<uintptr_t>(63);
  for(uintptr_t a = a0; a < reinterpret_cast<uintptr_t>(p) + n; a += 64) {
    asm volatile("dc civac, %0" :: "r"(a) : "memory");
  }
  asm volatile("dsb sy" ::: "memory");
#else
  (void)p;
  (void)n;
#endif
}

static void push_input(const x_input_t &e) {
  std::lock_guard<std::mutex> lk(g_lock);
  g_in.push_back(e);
}

void x_display_input(std::deque<x_input_t> *out) {
  std::lock_guard<std::mutex> lk(g_lock);
  while(not g_in.empty()) {
    out->push_back(g_in.front());
    g_in.pop_front();
  }
}

struct x_win_t {
  Display *dpy = nullptr;
  Visual *vis = nullptr;
  Window win = 0;
  GC gc = nullptr;
  XImage *img = nullptr;
  uint32_t w = 0, h = 0;
};

/* (re)size the window and the XImage over cur to w x h */
static void x_resize(x_win_t *x, std::vector<uint32_t> *cur, std::vector<uint32_t> *prev,
		     uint32_t w, uint32_t h) {
  if(x->img != nullptr) {
    x->img->data = nullptr;   /* the vector owns the pixels */
    XDestroyImage(x->img);
  }
  x->w = w;
  x->h = h;
  cur->assign(static_cast<size_t>(w) * h, 0);
  prev->assign(static_cast<size_t>(w) * h, 0);
  XResizeWindow(x->dpy, x->win, w, h);
  x->img = XCreateImage(x->dpy, x->vis, 24, ZPixmap, 0, reinterpret_cast<char *>(cur->data()),
			w, h, 32, w * 4);
}

static void x_main(x_win_t x, const axfb_t *fb, const uint8_t *vram) {
  std::vector<uint32_t> cur, prev;
  int32_t last_x = -1, last_y = -1, acc_dx = 0, acc_dy = 0;
  uint8_t buttons = 0;
  bool full = true;
  struct timespec next;
  clock_gettime(CLOCK_MONOTONIC, &next);
  while(not g_stop.load(std::memory_order_relaxed)) {
    while(XPending(x.dpy)) {
      XEvent e;
      XNextEvent(x.dpy, &e);
      if(e.type == Expose) {
	full = true;
      }
      else if(e.type == KeyPress or e.type == KeyRelease) {
	/* X autorepeat is a Release+Press pair with one timestamp; the guest
	 * repeats keys itself */
	if(e.type == KeyRelease and XPending(x.dpy)) {
	  XEvent nx;
	  XPeekEvent(x.dpy, &nx);
	  if(nx.type == KeyPress and nx.xkey.time == e.xkey.time and nx.xkey.keycode == e.xkey.keycode) {
	    XNextEvent(x.dpy, &nx);
	    continue;
	  }
	}
	const KeySym k = XLookupKeysym(&e.xkey, 0);
	if(k != NoSymbol) {
	  push_input({false, static_cast<uint32_t>(k), e.type == KeyPress, 0, 0, 0});
	}
      }
      else if(e.type == MotionNotify) {
	if(last_x >= 0) {
	  acc_dx += e.xmotion.x - last_x;
	  acc_dy += e.xmotion.y - last_y;
	}
	last_x = e.xmotion.x;
	last_y = e.xmotion.y;
	if(last_x <= 0) {
	  acc_dx -= EDGE_PUSH;
	}
	else if(last_x >= static_cast<int32_t>(x.w) - 1) {
	  acc_dx += EDGE_PUSH;
	}
	if(last_y <= 0) {
	  acc_dy -= EDGE_PUSH;
	}
	else if(last_y >= static_cast<int32_t>(x.h) - 1) {
	  acc_dy += EDGE_PUSH;
	}
      }
      else if(e.type == ButtonPress or e.type == ButtonRelease) {
	/* X 1/2/3 = left/middle/right -> PS/2 bits 0/2/1 */
	static const uint8_t s_bit[4] = {0, 1, 4, 2};
	if(e.xbutton.button >= 1 and e.xbutton.button <= 3) {
	  const uint8_t b = s_bit[e.xbutton.button];
	  buttons = (e.type == ButtonPress) ? (buttons | b) : (buttons & ~b);
	  push_input({true, 0, false, acc_dx, acc_dy, buttons});
	  acc_dx = 0;
	  acc_dy = 0;
	}
      }
    }
    if(acc_dx != 0 or acc_dy != 0) {
      push_input({true, 0, false, acc_dx, acc_dy, buttons});
      acc_dx = 0;
      acc_dy = 0;
    }

    if(fb->scanning()) {
      const uint32_t w = fb->width, h = fb->height;
      if(w != x.w or h != x.h) {
	x_resize(&x, &cur, &prev, w, h);
	full = true;
      }
      const uint32_t line_bytes = w * (fb->bpp / 8);
      for(uint32_t y = 0; y < h; y++) {
	cache_inval(vram + static_cast<uint64_t>(y) * fb->stride, line_bytes);
	fb->rgb_line(y, &cur[static_cast<size_t>(y) * w], vram);
      }
      /* a mode change mid-render: the next frame starts over at the new size */
      if(fb->width == w and fb->height == h) {
	uint32_t y0 = 0, y1 = h - 1;
	if(not full) {
	  while(y0 < h and memcmp(&cur[static_cast<size_t>(y0) * w], &prev[static_cast<size_t>(y0) * w], w * 4) == 0) {
	    y0++;
	  }
	  while(y1 > y0 and memcmp(&cur[static_cast<size_t>(y1) * w], &prev[static_cast<size_t>(y1) * w], w * 4) == 0) {
	    y1--;
	  }
	}
	if(y0 < h) {
	  XPutImage(x.dpy, x.win, x.gc, x.img, 0, y0, 0, y0, w, y1 - y0 + 1);
	  XFlush(x.dpy);
	  memcpy(&prev[static_cast<size_t>(y0) * w], &cur[static_cast<size_t>(y0) * w],
		 static_cast<size_t>(y1 - y0 + 1) * w * 4);
	}
	full = false;
      }
    }
    next.tv_nsec += FRAME_NS;
    if(next.tv_nsec >= 1000000000L) {
      next.tv_sec++;
      next.tv_nsec -= 1000000000L;
    }
    clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, nullptr);
  }
  if(x.img != nullptr) {
    x.img->data = nullptr;
    XDestroyImage(x.img);
  }
  XCloseDisplay(x.dpy);
}

bool x_display_start(const std::string &disp, const axfb_t *fb, uint64_t vram_pa) {
  const int fd = open("/dev/mem", O_RDONLY);   /* not O_SYNC: cacheable */
  void *v = (fd < 0) ? MAP_FAILED : mmap(nullptr, axfb_t::VRAM_SIZE, PROT_READ, MAP_SHARED, fd, vram_pa);
  if(fd >= 0) {
    close(fd);
  }
  if(v == MAP_FAILED) {
    perror("es40_arm: --display: mapping the VRAM");
    return false;
  }
  x_win_t x;
  x.dpy = XOpenDisplay(disp.c_str());
  if(x.dpy == nullptr) {
    fprintf(stderr, "es40_arm: cannot open X display %s\n", disp.c_str());
    return false;
  }
  const int scr = DefaultScreen(x.dpy);
  x.vis = DefaultVisual(x.dpy, scr);
  if(DefaultDepth(x.dpy, scr) != 24 or x.vis->red_mask != 0xff0000 or x.vis->blue_mask != 0xff) {
    fprintf(stderr, "es40_arm: X display %s is not 24-bit RGB888\n", disp.c_str());
    XCloseDisplay(x.dpy);
    return false;
  }
  x.win = XCreateSimpleWindow(x.dpy, RootWindow(x.dpy, scr), 0, 0, 640, 480, 0, 0, BlackPixel(x.dpy, scr));
  XStoreName(x.dpy, x.win, "Electric Vlasic (AlphaServer ES40)");
  XSelectInput(x.dpy, x.win, ExposureMask | KeyPressMask | KeyReleaseMask |
	       ButtonPressMask | ButtonReleaseMask | PointerMotionMask);
  XMapWindow(x.dpy, x.win);
  x.gc = DefaultGC(x.dpy, scr);
  g_stop = false;
  g_thr = std::thread(x_main, x, fb, static_cast<const uint8_t *>(v));
  fprintf(stderr, "es40_arm: screen on X display %s\n", disp.c_str());
  return true;
}

void x_display_stop() {
  if(g_thr.joinable()) {
    g_stop = true;
    g_thr.join();
  }
}
