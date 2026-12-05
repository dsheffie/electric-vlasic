#ifndef __X_DISPLAY_HH__
#define __X_DISPLAY_HH__
/* --display: the axfb screen in an X11 window (on the board, the Xtightvnc
 * display es40_vnc.sh starts, viewed over VNC), and the window's keyboard and
 * mouse as the PS/2 keyboard and mouse.  Kodiak's arm/x_display (after henry's
 * newport_arm.cc), re-targeted to axfb : a thread of its own redraws. */

#include <cstdint>
#include <deque>
#include <string>

struct axfb_t;

/* one input event from the window */
struct x_input_t {
  bool mouse;
  uint32_t keysym;     /* keyboard: the unshifted X keysym (es40_board_t::key_event) */
  bool down;
  int32_t dx, dy;      /* mouse: motion, y down positive */
  uint8_t buttons;     /* mouse: PS/2 <0> left <1> right <2> middle */
};

/* fb : the board model's axfb (mode, palette; read racily, a frame can tear);
 * vram_pa : where its VRAM really is (the PL serves BAR0 from DDR there).
 * false : the display or the VRAM cannot be opened, or the display is not
 * 24-bit RGB888 */
bool x_display_start(const std::string &disp, const axfb_t *fb, uint64_t vram_pa);
void x_display_stop();
/* append the input events since the last call */
void x_display_input(std::deque<x_input_t> *out);

#endif
