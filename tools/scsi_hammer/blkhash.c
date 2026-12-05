/* fnv32 of every 512-byte block of a disk image, little-endian u32 each */
#include <stdint.h>
#include <stdio.h>
int main(int argc, char **argv) {
  FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb");
  uint8_t b[512];
  while(fread(b, 1, 512, in) == 512) {
    uint32_t h = 0x811c9dc5u;
    for(int i = 0; i < 512; i++) {
      h = (h ^ b[i]) * 0x01000193u;
    }
    fwrite(&h, 4, 1, out);
  }
  fclose(out);
  return 0;
}
