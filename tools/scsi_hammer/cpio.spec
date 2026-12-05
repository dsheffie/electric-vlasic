dir /dev 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/sg0 0600 0 0 c 21 0
dir /proc 0755 0 0
dir /sys 0755 0 0
file /init /mnt/ssd/alpha-linux-scsi-initramfs/sgreplay 755 0 0
file /blkhash /mnt/ssd/alpha-linux-scsi-initramfs/blkhash 644 0 0
file /nt_cdb.trace /mnt/ssd/alpha-linux-scsi-initramfs/nt_cdb.trace 644 0 0
