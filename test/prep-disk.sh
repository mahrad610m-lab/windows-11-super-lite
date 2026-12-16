#!/usr/bin/env bash
# Runs Windows' first boot (device setup + audit mode + sysprep /oobe /shutdown) on the runner.
# Exits 0 only if Windows shut itself down before the time limit.
set -u
DISK="$1"; OUT=shots; mkdir -p "$OUT"
START=$(date +%s)
if [ "${ARCH:-ARM64}" = x64 ]; then
  OVC=/usr/share/OVMF/OVMF_CODE_4M.fd; [ -f $OVC ] || OVC=/usr/share/OVMF/OVMF_CODE.fd
  OVV=/usr/share/OVMF/OVMF_VARS_4M.fd; [ -f $OVV ] || OVV=/usr/share/OVMF/OVMF_VARS.fd
  cp $OVV vars.img
  qemu-system-x86_64 -M q35 $( [ -w /dev/kvm ] && echo "-accel kvm -cpu host" || echo "-accel tcg,thread=multi -cpu max" ) -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=$OVC -drive if=pflash,format=raw,file=vars.img \
  -vga std -device qemu-xhci -device usb-kbd -device usb-tablet \
  -drive if=none,id=hd,file="$DISK",format=qcow2,cache=unsafe -device nvme,drive=hd,serial=sl01,bootindex=0 \
  -display none -monitor unix:/tmp/mon,server,nowait -nic none &
else
truncate -s 64M efi.img vars.img
dd if=test/QEMU_EFI.fd of=efi.img conv=notrunc status=none
qemu-system-aarch64 -M virt -accel tcg,thread=multi -cpu max,pauth-impdef=on,sve=off -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=efi.img -drive if=pflash,format=raw,file=vars.img \
  -device ramfb -device qemu-xhci -device usb-kbd -device usb-tablet \
  -drive if=none,id=hd,file="$DISK",format=qcow2,cache=unsafe -device nvme,drive=hd,serial=sl01,bootindex=0 \
  -display none -monitor unix:/tmp/mon,server,nowait -nic none &
fi
QPID=$!
while kill -0 $QPID 2>/dev/null; do
  sleep 300
  m=$(( ($(date +%s)-START)/60 ))
  echo "screendump /tmp/s.ppm" | socat - unix-connect:/tmp/mon >/dev/null 2>&1; sleep 3
  [ -f /tmp/s.ppm ] && convert /tmp/s.ppm "$OUT/prep-$(printf %03d $m)min.png" && echo "prep shot at ${m} min"
  h=$(md5sum /tmp/s.ppm 2>/dev/null | cut -c1-32); [ -z "${FIRST:-}" ] && FIRST=$h
  [ "$h" != "$FIRST" ] && CHANGED=1
  if [ $m -ge 40 ] && [ -z "${CHANGED:-}" ]; then echo "FROZEN: screen unchanged since boot (stuck at firmware), stopping early"; kill $QPID; sleep 5; exit 2; fi
  if [ $m -ge ${MAX_MIN:-320} ]; then echo "TIME LIMIT: Windows did not finish first boot"; kill $QPID; sleep 5; exit 1; fi
done
wait $QPID; echo "Windows shut down after $(( ($(date +%s)-START)/60 )) min"
