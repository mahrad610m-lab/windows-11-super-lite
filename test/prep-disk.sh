#!/usr/bin/env bash
# Runs Windows' first boot (device setup + audit mode + sysprep /oobe /shutdown) on the runner.
# x64: tries KVM first; if the firmware/boot stalls, restarts automatically in software emulation (TCG).
# Uses the repo's own OVMF (Debian edk2, proven to boot this disk over NVMe).
# Exits 0 only if Windows shut itself down before the time limit.
set -u
DISK="$1"; OUT=shots; mkdir -p "$OUT"
START=$(date +%s)
cp "$DISK" /tmp/pristine.qcow2 2>/dev/null || true

boot() { # $1 = kvm|tcg
  if [ "${ARCH:-ARM64}" = x64 ]; then
    cp test/OVMF_X64_VARS.fd vars.img
    if [ "$1" = kvm ]; then ACC="-accel kvm -cpu host"; else ACC="-accel tcg,thread=multi -cpu Skylake-Client"; fi
    qemu-system-x86_64 -M q35 $ACC -smp 4 -m 4096 \
    -drive if=pflash,format=raw,readonly=on,file=test/OVMF_X64_CODE.fd -drive if=pflash,format=raw,file=vars.img \
    -vga std -device qemu-xhci -device usb-kbd -device usb-tablet \
    -drive if=none,id=hd,file="$DISK",format=qcow2,cache=unsafe -device nvme,drive=hd,serial=sl01,bootindex=0 \
    -display none -monitor unix:/tmp/mon,server,nowait -nic none &
  else
    truncate -s 64M efi.img vars.img; dd if=test/QEMU_EFI.fd of=efi.img conv=notrunc status=none
    qemu-system-aarch64 -M virt -accel tcg,thread=multi -cpu max,pauth-impdef=on,sve=off -smp 4 -m 4096 \
    -drive if=pflash,format=raw,readonly=on,file=efi.img -drive if=pflash,format=raw,file=vars.img \
    -device ramfb -device qemu-xhci -device usb-kbd -device usb-tablet \
    -drive if=none,id=hd,file="$DISK",format=qcow2,cache=unsafe -device nvme,drive=hd,serial=sl01,bootindex=0 \
    -display none -monitor unix:/tmp/mon,server,nowait -nic none &
  fi
  QPID=$!; T0=$(date +%s); LASTH=""; LASTCHG=$T0; NEXTSHOT=0
  while kill -0 $QPID 2>/dev/null; do
    sleep 60
    now=$(date +%s); m=$(( (now-START)/60 )); r=$(( (now-T0)/60 ))
    echo "screendump /tmp/s.ppm" | socat - unix-connect:/tmp/mon >/dev/null 2>&1; sleep 2
    h=$(md5sum /tmp/s.ppm 2>/dev/null | cut -c1-32)
    if [ "$h" != "$LASTH" ]; then LASTH=$h; LASTCHG=$now; fi
    if [ $m -ge $NEXTSHOT ] && [ -f /tmp/s.ppm ]; then convert /tmp/s.ppm "$OUT/prep-$1-$(printf %03d $m)min.png" && echo "[$1] shot at ${m} min"; NEXTSHOT=$((m+3)); fi
    still=$(( (now-LASTCHG)/60 ))
    if [ $r -le 15 ] && [ $r -ge 5 ] && [ $still -ge 5 ]; then echo "[$1] STALL at firmware/boot (screen unchanged ${still} min)"; convert /tmp/s.ppm "$OUT/prep-$1-stall.png"; kill $QPID; sleep 5; return 2; fi
    if [ $still -ge 30 ]; then echo "[$1] FROZEN: screen unchanged ${still} min"; convert /tmp/s.ppm "$OUT/prep-$1-frozen.png"; kill $QPID; sleep 5; return 2; fi
    if [ $m -ge ${MAX_MIN:-320} ]; then echo "TIME LIMIT"; kill $QPID; sleep 5; return 1; fi
  done
  wait $QPID; echo "[$1] Windows shut down after $(( ($(date +%s)-T0)/60 )) min"; return 0
}

if [ "${ARCH:-ARM64}" = x64 ]; then
  boot kvm && exit 0
  echo "== KVM attempt failed, restarting from the untouched disk in software emulation"
  cp /tmp/pristine.qcow2 "$DISK"
  boot tcg; exit $?
else
  boot tcg; exit $?
fi
