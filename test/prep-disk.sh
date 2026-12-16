#!/usr/bin/env bash
# Runs Windows' first boot (device setup + audit mode + sysprep /oobe /shutdown) on the runner.
# Exits 0 only if Windows shut itself down before the time limit.
set -u
DISK="$1"; OUT=shots; mkdir -p "$OUT"
echo "== disk diagnostics"; qemu-img info "$DISK" | head -8
qemu-img convert -f qcow2 -O raw "$DISK" /tmp/d.raw 2>&1 | tail -2
sudo fdisk -l /tmp/d.raw 2>&1 | head -20
off=$(sudo fdisk -l -o Start /tmp/d.raw 2>/dev/null | awk '/^[0-9]+ *$/{print $1; exit}')
echo "ESP start sector: $off"
if [ -n "$off" ]; then sudo mkdir -p /mnt/esp; sudo mount -o ro,offset=$((off*512)) /tmp/d.raw /mnt/esp 2>&1 && { sudo find /mnt/esp -maxdepth 3 -iname '*.efi' | head; sudo umount /mnt/esp; }; fi
rm -f /tmp/d.raw; ls -l /usr/share/OVMF/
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
LASTH=""; LASTCHG=$(date +%s); NEXTSHOT=0
while kill -0 $QPID 2>/dev/null; do
  sleep 120
  now=$(date +%s); m=$(( (now-START)/60 ))
  echo "screendump /tmp/s.ppm" | socat - unix-connect:/tmp/mon >/dev/null 2>&1; sleep 2
  h=$(md5sum /tmp/s.ppm 2>/dev/null | cut -c1-32)
  if [ "$h" != "$LASTH" ]; then LASTH=$h; LASTCHG=$now; fi
  if [ $m -ge $NEXTSHOT ] && [ -f /tmp/s.ppm ]; then convert /tmp/s.ppm "$OUT/prep-$(printf %03d $m)min.png" && echo "prep shot at ${m} min"; NEXTSHOT=$((m+5)); fi
  still=$(( (now-LASTCHG)/60 ))
  if [ $still -ge 30 ]; then echo "FROZEN: screen unchanged for ${still} min, stopping early"; convert /tmp/s.ppm "$OUT/prep-final.png"; kill $QPID; sleep 5; exit 2; fi
  if [ $m -le 20 ] && [ $m -ge 8 ] && [ $still -ge 8 ]; then echo "FROZEN: screen unchanged for ${still} min right after boot (firmware/boot problem), stopping early"; convert /tmp/s.ppm "$OUT/prep-final.png"; kill $QPID; sleep 5; exit 2; fi
  if [ $m -ge ${MAX_MIN:-320} ]; then echo "TIME LIMIT: Windows did not finish first boot"; kill $QPID; sleep 5; exit 1; fi
done
wait $QPID; echo "Windows shut down after $(( ($(date +%s)-START)/60 )) min"
