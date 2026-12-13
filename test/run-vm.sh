#!/usr/bin/env bash
# Boots the Super Lite ISO in QEMU (aarch64 'virt', like UTM) and screenshots until the desktop shuts down.
set -u
ISO="$1"; OUT=shots; mkdir -p "$OUT"
truncate -s 64M efi.img vars.img
dd if=/usr/share/qemu-efi-aarch64/QEMU_EFI.fd of=efi.img conv=notrunc status=none
qemu-img create -f qcow2 disk.qcow2 40G >/dev/null
mkfs.vfat -C unattend.img 1440 >/dev/null && mcopy -i unattend.img test/autounattend.xml ::/autounattend.xml
START=$(date +%s)
qemu-system-aarch64 -M virt -accel tcg,thread=multi -cpu max,pauth-impdef=on,sve=off -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=efi.img -drive if=pflash,format=raw,file=vars.img \
  -device ramfb -device qemu-xhci -device usb-kbd -device usb-tablet \
  -drive if=none,id=hd,file=disk.qcow2,format=qcow2,cache=unsafe -device nvme,drive=hd,serial=sl01,bootindex=1 \
  -drive if=none,id=cd,media=cdrom,file="$ISO",readonly=on -device usb-storage,drive=cd,bootindex=0 \
  -drive if=none,id=ua,format=raw,file=unattend.img -device usb-storage,drive=ua \
  -display none -monitor unix:/tmp/mon,server,nowait -nic none &
QPID=$!
n=0
while kill -0 $QPID 2>/dev/null; do
  sleep 120; n=$((n+1))
  echo "screendump /tmp/s.ppm" | socat - unix-connect:/tmp/mon >/dev/null 2>&1
  sleep 3
  if [ -f /tmp/s.ppm ]; then
    m=$(( ($(date +%s)-START)/60 ))
    convert /tmp/s.ppm "$OUT/latest.png"; cp "$OUT/latest.png" "$OUT/t$(printf %03d $m)min.png"
    echo "shot at ${m} min"
  fi
  # keep only the newest 40 timed shots
  ls -1 $OUT/t*.png 2>/dev/null | head -n -40 | xargs -r rm -f
done
echo "VM stopped after $(( ($(date +%s)-START)/60 )) min"
