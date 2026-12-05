/* sgreplay : /init for the ES40 SCSI hammer.
 *
 * 1. replays the SCSI commands NT 4.0 issued booting to logon on the ISS
 *    (/nt_cdb.trace, axpcore scsi_disk SCSI_CDB_TRACE : "I|O lun cdb status
 *    bytes fnv64"), the same CDBs in the same order, through SG_IO on the
 *    53C810's disk;
 * 2. then hammers : random READ(10) / WRITE(10), random LBA, length and user
 *    buffer offset, forever.
 *
 * checking : every 512-byte block read is compared with /blkhash (fnv32 of
 * each block of the disk image, built on the host) or, once this program has
 * written the block, with the pattern it wrote.  commands that are not block
 * reads compare their data with the trace's fnv64.  NT's DATA OUT bytes are
 * not in the trace, so its writes are replayed with this program's pattern. */
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <scsi/sg.h>

static uint32_t *g_blkhash;     /* image block hashes */
static uint32_t *g_written;     /* 0 = image, else the write seed of the block */
static uint64_t g_blocks;
static int g_fd;
static uint64_t g_cmds, g_bytes, g_errs;

static uint32_t fnv32(const uint8_t *p, size_t n) {
  uint32_t h = 0x811c9dc5u;
  for(size_t i = 0; i < n; i++) {
    h = (h ^ p[i]) * 0x01000193u;
  }
  return h;
}

static uint64_t fnv64(const uint8_t *p, size_t n) {
  uint64_t h = 0xcbf29ce484222325ULL;
  for(size_t i = 0; i < n; i++) {
    h = (h ^ p[i]) * 0x100000001b3ULL;
  }
  return h;
}

/* the pattern a write puts in a block : seed, lba, word index */
static void fill_block(uint8_t *b, uint32_t seed, uint64_t lba) {
  uint32_t *w = (uint32_t *)b;
  for(int i = 0; i < 128; i++) {
    uint32_t x = seed ^ (uint32_t)(lba * 2654435761u) ^ (uint32_t)(i * 40503u);
    x ^= x >> 13;
    x *= 0x5bd1e995u;
    w[i] = x ^ (x >> 15);
  }
}

static int sg(const uint8_t *cdb, int cdb_len, uint8_t *buf, uint32_t len, int dir,
	      uint8_t *status) {
  uint8_t sense[32];
  sg_io_hdr_t io;
  memset(&io, 0, sizeof(io));
  io.interface_id = 'S';
  io.cmd_len = cdb_len;
  io.cmdp = (uint8_t *)cdb;
  io.dxfer_direction = (len == 0) ? SG_DXFER_NONE : dir;
  io.dxfer_len = len;
  io.dxferp = buf;
  io.sbp = sense;
  io.mx_sb_len = sizeof(sense);
  io.timeout = 60000;
  if(ioctl(g_fd, SG_IO, &io) < 0) {
    perror("sgreplay: SG_IO");
    return -1;
  }
  *status = io.status;
  if(io.host_status || io.driver_status) {
    printf("sgreplay: host_status %x driver_status %x\n", io.host_status, io.driver_status);
    return -1;
  }
  g_cmds++;
  g_bytes += len;
  return 0;
}

static void check_blocks(const char *what, uint64_t lba, uint32_t n, const uint8_t *buf) {
  uint8_t want[512];
  for(uint32_t i = 0; i < n; i++) {
    const uint8_t *b = buf + 512 * (size_t)i;
    if(g_written[lba + i]) {
      fill_block(want, g_written[lba + i], lba + i);
      if(memcmp(b, want, 512) != 0) {
	int j = 0;
	while(b[j] == want[j]) {
	  j++;
	}
	printf("sgreplay: MISMATCH %s lba %llu block %u (written) : byte %d is %02x, want %02x (buf %p)\n",
	       what, (unsigned long long)(lba + i), i, j, b[j], want[j], (void *)b);
	g_errs++;
      }
    }
    else if(fnv32(b, 512) != g_blkhash[lba + i]) {
      printf("sgreplay: MISMATCH %s lba %llu block %u (image) : fnv %08x, want %08x (buf %p)\n",
	     what, (unsigned long long)(lba + i), i, fnv32(b, 512), g_blkhash[lba + i], (void *)b);
      g_errs++;
    }
  }
}

static uint8_t *g_buf;   /* 1 MB + slack, page aligned */

static void rw10(bool wr, uint64_t lba, uint32_t n, uint32_t off, uint32_t seed, const char *what) {
  uint8_t cdb[10] = {(uint8_t)(wr ? 0x2a : 0x28), 0,
		     (uint8_t)(lba >> 24), (uint8_t)(lba >> 16), (uint8_t)(lba >> 8), (uint8_t)lba,
		     0, (uint8_t)(n >> 8), (uint8_t)n, 0};
  uint8_t *b = g_buf + off;
  uint8_t st;
  if(wr) {
    for(uint32_t i = 0; i < n; i++) {
      fill_block(b + 512 * (size_t)i, seed, lba + i);
    }
  }
  else {
    memset(b, 0xa5, 512 * (size_t)n);
  }
  if(sg(cdb, 10, b, 512 * n, wr ? SG_DXFER_TO_DEV : SG_DXFER_FROM_DEV, &st) < 0 || st != 0) {
    printf("sgreplay: %s %s lba %llu n %u failed (status %02x)\n", what, wr ? "WRITE" : "READ",
	   (unsigned long long)lba, n, st);
    g_errs++;
    return;
  }
  if(wr) {
    for(uint32_t i = 0; i < n; i++) {
      g_written[lba + i] = seed;
    }
  }
  else {
    check_blocks(what, lba, n, b);
  }
}

static int hexbytes(const char *s, uint8_t *out) {
  int n = 0;
  while(s[0] && s[1] && n < 16) {
    unsigned v;
    sscanf(s, "%2x", &v);
    out[n++] = (uint8_t)v;
    s += 2;
  }
  return n;
}

static void replay(const char *fn) {
  FILE *f = fopen(fn, "r");
  if(f == NULL) {
    printf("sgreplay: no %s\n", fn);
    return;
  }
  char line[256];
  uint32_t seed = 1;
  uint64_t lines = 0;
  while(fgets(line, sizeof(line), f)) {
    char dir, cdbhex[40];
    int lun;
    unsigned status;
    unsigned long long bytes, h;
    if(sscanf(line, "%c %d %39s %x %llu %llx", &dir, &lun, cdbhex, &status, &bytes, &h) != 6) {
      continue;
    }
    lines++;
    if(lun != 0) {
      continue;   /* /dev/sg0 is LUN 0 */
    }
    uint8_t cdb[16];
    int cl = hexbytes(cdbhex, cdb);
    uint8_t op = cdb[0];
    if(op == 0x28 || op == 0x08 || op == 0x2a || op == 0x0a) {
      uint64_t lba = (op & 0x20) ? ((uint64_t)cdb[2] << 24 | cdb[3] << 16 | cdb[4] << 8 | cdb[5])
	: ((uint64_t)(cdb[1] & 0x1f) << 16 | cdb[2] << 8 | cdb[3]);
      uint32_t n = (op & 0x20) ? (uint32_t)(cdb[7] << 8 | cdb[8]) : (cdb[4] ? cdb[4] : 256);
      if(n == 0 || n > 2048 || lba + n > g_blocks) {
	continue;
      }
      bool wr = (op == 0x2a || op == 0x0a);
      uint8_t st;
      uint8_t *b = g_buf;
      if(wr) {
	for(uint32_t i = 0; i < n; i++) {
	  fill_block(b + 512 * (size_t)i, seed, lba + i);
	}
      }
      if(sg(cdb, cl, b, 512 * n, wr ? SG_DXFER_TO_DEV : SG_DXFER_FROM_DEV, &st) < 0 || st != status) {
	printf("sgreplay: trace line %llu op %02x lba %llu n %u : status %02x, want %02x\n",
	       (unsigned long long)lines, op, (unsigned long long)lba, n, st, status);
	g_errs++;
	continue;
      }
      if(wr) {
	for(uint32_t i = 0; i < n; i++) {
	  g_written[lba + i] = seed;
	}
	seed++;
      }
      else {
	check_blocks("replay", lba, n, b);
      }
    }
    else {
      uint8_t st;
      memset(g_buf, 0, bytes + 1);
      if(sg(cdb, cl, g_buf, (uint32_t)bytes, (dir == 'O') ? SG_DXFER_TO_DEV : SG_DXFER_FROM_DEV, &st) < 0 ||
	 st != status) {
	printf("sgreplay: trace line %llu op %02x : failed / status %02x, want %02x\n",
	       (unsigned long long)lines, op, st, status);
	g_errs++;
	continue;
      }
      if(dir == 'I' && fnv64(g_buf, bytes) != h) {
	printf("sgreplay: trace line %llu op %02x : data fnv %016llx, want %016llx\n",
	       (unsigned long long)lines, op, (unsigned long long)fnv64(g_buf, bytes), h);
	g_errs++;
      }
    }
  }
  fclose(f);
  printf("sgreplay: replayed %llu trace commands : %llu SG commands, %llu MB, %llu errors\n",
	 (unsigned long long)lines, (unsigned long long)g_cmds, (unsigned long long)(g_bytes >> 20),
	 (unsigned long long)g_errs);
  fflush(stdout);
}

static uint64_t g_rng = 0x9e3779b97f4a7c15ULL;
static uint64_t rnd(void) {
  g_rng ^= g_rng << 13;
  g_rng ^= g_rng >> 7;
  g_rng ^= g_rng << 17;
  return g_rng;
}

int main(void) {
  mkdir("/dev", 0755);
  mknod("/dev/console", S_IFCHR | 0600, makedev(5, 1));
  mknod("/dev/sg0", S_IFCHR | 0600, makedev(21, 0));
  int c = open("/dev/console", O_RDWR);
  if(c >= 0) {
    dup2(c, 0);
    dup2(c, 1);
    dup2(c, 2);
  }
  setvbuf(stdout, NULL, _IOLBF, 0);
  printf("sgreplay: start\n");
  FILE *hf = fopen("/blkhash", "rb");
  if(hf == NULL) {
    printf("sgreplay: no /blkhash\n");
    for(;;) {
      pause();
    }
  }
  fseek(hf, 0, SEEK_END);
  g_blocks = ftell(hf) / 4;
  fseek(hf, 0, SEEK_SET);
  g_blkhash = malloc(g_blocks * 4);
  g_written = calloc(g_blocks, 4);
  fread(g_blkhash, 4, g_blocks, hf);
  fclose(hf);
  g_buf = aligned_alloc(8192, (1 << 20) + 8192);
  for(int i = 0; i < 600; i++) {
    g_fd = open("/dev/sg0", O_RDWR);
    if(g_fd >= 0) {
      break;
    }
    sleep(1);
  }
  if(g_fd < 0) {
    perror("sgreplay: /dev/sg0");
    for(;;) {
      pause();
    }
  }
  printf("sgreplay: %llu blocks\n", (unsigned long long)g_blocks);
  replay("/nt_cdb.trace");
  /* hammer : lengths 1..256 blocks, any byte offset in the buffer (every
   * gpa & 15), a third writes; every write's range is read back at once at
   * another offset, every read checked */
  uint32_t seed = 0x10000;
  for(uint64_t it = 1;; it++) {
    uint32_t n = 1 + (uint32_t)(rnd() % ((rnd() & 3) ? 16 : 256));
    uint64_t lba = rnd() % (g_blocks - n);
    uint32_t off = (uint32_t)(rnd() % 4096);
    if(rnd() % 3 == 0) {
      rw10(true, lba, n, off, seed++, "hammer");
      rw10(false, lba, n, (uint32_t)(rnd() % 4096), 0, "readback");
    }
    else {
      rw10(false, lba, n, off, 0, "hammer");
    }
    if((it & 1023) == 0) {
      printf("sgreplay: hammer %llu : %llu SG commands, %llu MB, %llu errors\n",
	     (unsigned long long)it, (unsigned long long)g_cmds, (unsigned long long)(g_bytes >> 20),
	     (unsigned long long)g_errs);
    }
  }
}
