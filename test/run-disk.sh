#!/usr/bin/env bash
# Boots the ready-installed disk in QEMU (aarch64 'virt', NVMe + ramfb like UTM) and screenshots every 2 min.
set -u
DISK="$1"; OUT=shots; mkdir -p "$OUT"
START=$(date +%s)
if [ "${ARCH:-ARM64}" = x64 ]; then
  OVC=/usr/share/OVMF/OVMF_CODE_4M.fd; [ -f $OVC ] || OVC=/usr/share/OVMF/OVMF_CODE.fd
  OVV=/usr/share/OVMF/OVMF_VARS_4M.fd; [ -f $OVV ] || OVV=/usr/share/OVMF/OVMF_VARS.fd
  cp $OVV vars.img
  qemu-system-x86_64 -M q35 $( [ -w /dev/kvm ] && [ "${NOKVM:-0}" != 1 ] && echo "-accel kvm -cpu host" || echo "-accel tcg,thread=multi -cpu ${CPU:-max}" ) -smp ${SMP:-4} -m ${MEM:-4096} \
  -drive if=pflash,format=raw,readonly=on,file=$OVC -drive if=pflash,format=raw,file=vars.img \
  -vga std -device qemu-xhci -device usb-kbd -device usb-tablet \
  -drive if=none,id=hd,file="$DISK",format=qcow2,cache=unsafe $( [ "${IFACE:-nvme}" = virtio ] && echo "-device virtio-blk-pci,drive=hd,bootindex=0" || echo "-device nvme,drive=hd,serial=sl01,bootindex=0" ) \
  -display none -monitor unix:/tmp/mon,server,nowait -nic none &
else
truncate -s 64M efi.img vars.img
dd if=test/QEMU_EFI.fd of=efi.img conv=notrunc status=none
qemu-system-aarch64 -M virt -accel tcg,thread=multi -cpu max,pauth-impdef=on,sve=off -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=efi.img -drive if=pflash,format=raw,file=vars.img \
  -device ramfb -device qemu-xhci -device usb-kbd -device usb-tablet \
  -drive if=none,id=hd,file="$DISK",format=qcow2,cache=unsafe $( [ "${IFACE:-nvme}" = virtio ] && echo "-device virtio-blk-pci,drive=hd,bootindex=0" || echo "-device nvme,drive=hd,serial=sl01,bootindex=0" ) \
  -display none -monitor unix:/tmp/mon,server,nowait -nic none &
fi
QPID=$!
while kill -0 $QPID 2>/dev/null; do
  sleep 120
  echo "screendump /tmp/s.ppm" | socat - unix-connect:/tmp/mon >/dev/null 2>&1
  sleep 3
  if [ -f /tmp/s.ppm ]; then
    m=$(( ($(date +%s)-START)/60 ))
    convert /tmp/s.ppm "$OUT/latest.png"; cp "$OUT/latest.png" "$OUT/t$(printf %03d $m)min.png"
    echo "shot at ${m} min"
  fi
  ls -1 $OUT/t*.png 2>/dev/null | head -n -60 | xargs -r rm -f
  if [ $(( ($(date +%s)-START)/60 )) -ge ${MAX_MIN:-120} ]; then echo "time limit, stopping VM"; kill $QPID; fi
done
