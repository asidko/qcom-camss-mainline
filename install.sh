#!/usr/bin/env bash
# qcom-camss-mainline installer — fetch + verify + install + prompt reboot.
# Run as root on the target phone: curl -fL <url>/install.sh | sudo bash

set -euo pipefail
log(){ echo "[$(date +%H:%M:%S)] $*"; }
die(){ echo "ERROR: $*" >&2; exit 1; }

# --- Configuration ---
# The release tag this installer targets. Pinned, not "latest", so re-runs are reproducible.
RELEASE_TAG="v0.2.0"
# Kernel release this binary was built against. vermagic must match exactly.
EXPECTED_KREL="6.14.7-sm7125"
# Module install path on the running kernel.
KREL="$(uname -r)"
KO_DST="/lib/modules/${KREL}/kernel/drivers/media/platform/qcom/camss/qcom-camss.ko"
KO_BACKUP="/root/qcom-camss.ko.orig"
DL_URL="https://github.com/asidko/qcom-camss-mainline/releases/download/${RELEASE_TAG}/qcom-camss.ko"
TMP_KO="/tmp/qcom-camss.ko.new"

preflight() {
  [ "$EUID" -eq 0 ] || die "must run as root"
  [ "$KREL" = "$EXPECTED_KREL" ] || die "running kernel '$KREL' != expected '$EXPECTED_KREL'; rebuild from source"
  [ -f "$KO_DST" ] || die "no qcom-camss.ko at $KO_DST"
  command -v curl >/dev/null || die "curl required"
  command -v strings >/dev/null || die "strings required (binutils)"
}

fetch_ko() {
  log "fetching $DL_URL"
  curl -fL -o "$TMP_KO" "$DL_URL"
}

verify_vermagic() {
  log "vermagic check"
  local vm; vm=$(strings "$TMP_KO" | grep -E '^vermagic=' | head -1 | sed 's/^vermagic=//')
  local want="${EXPECTED_KREL} SMP preempt mod_unload aarch64"
  echo "  got:  $vm"
  echo "  want: $want"
  [ "$vm" = "$want" ] || die "vermagic mismatch — abort"
}

backup_original() {
  log "backup original to $KO_BACKUP"
  # Don't overwrite an existing backup — it might be the pre-install original.
  cp -n "$KO_DST" "$KO_BACKUP"
}

install_new() {
  log "install patched .ko"
  install -m644 "$TMP_KO" "$KO_DST"
  depmod -a "$KREL"
}

preflight
fetch_ko
verify_vermagic
backup_original
install_new

cat <<EOF

DONE. Reboot to activate:

  sudo reboot

After reboot:
  ls /dev/media0 /dev/video0      # both present
  open Snapshot (GNOME camera)    # live preview, capture, record

Rollback if needed:
  sudo install -m644 $KO_BACKUP $KO_DST && sudo depmod -a && sudo reboot
EOF
