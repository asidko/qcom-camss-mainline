# qcom-camss-mainline

**Fixes the camera on Xiaomi Redmi Note 9 Pro (`joyeuse`) and other SM7125 (Atoll) phones running postmarketOS / mainline Linux.** Upstream `qcom-camss` ships a malformed CSIPHY v1.2.2 lane register table — sensors stream, but no frames reach `/dev/video0`. This swaps the table and adds the two missing PHY-enable writes.

<p align="center">
  <img src="screenshots/snapshot-preview.png" width="320" alt="GNOME Snapshot showing live camera preview on Redmi Note 9 Pro"/>
  <br/>
  <em>After install: GNOME Snapshot opens the front camera, shows live preview, captures photos and records video.</em>
</p>

## Quick install

Boot into your phone, then:

```bash
KREL=$(uname -r)
[ "$KREL" = "6.14.7-sm7125" ] || { echo "wrong kernel: $KREL"; exit 1; }

# fetch + verify
curl -fLO https://github.com/asidko/qcom-camss-mainline/releases/latest/download/qcom-camss.ko
strings qcom-camss.ko | grep '^vermagic'    # must contain: 6.14.7-sm7125

# backup + install
KO=/lib/modules/$KREL/kernel/drivers/media/platform/qcom/camss/qcom-camss.ko
sudo cp "$KO" /root/qcom-camss.ko.orig
sudo install -m644 qcom-camss.ko "$KO"
sudo depmod -a "$KREL"
sudo reboot
```

Or one-shot:

```bash
curl -fL https://github.com/asidko/qcom-camss-mainline/releases/latest/download/install.sh | sudo bash
sudo reboot
```

## After reboot

Open **Snapshot** (GNOME's camera app). Live preview, photos, video capture all work.

```bash
ls /dev/media0 /dev/video0           # both should exist
sudo dmesg | grep camss              # no -ENXIO errors
```

## Rollback

```bash
sudo install -m644 /root/qcom-camss.ko.orig \
  /lib/modules/$(uname -r)/kernel/drivers/media/platform/qcom/camss/qcom-camss.ko
sudo depmod -a && sudo reboot
```

The patch never touches `/boot`, DTBs, or any persistent device state. Rollback is byte-clean.

## Why reboot? Why not `modprobe`?

The driver leaks IRQ state on hot reload (`modprobe -r` then `modprobe` fails with `IRQ csiphy0 not found` — even the *original* `.ko`). Cold boot avoids it. Build off-device, then reboot once.

## Known issue

Occasional SMMU sticky-fault on the VFE0 write master (`SID=0x820 iova=0`) — camera goes black after a stream session, subsequent app opens see no preview. `sudo reboot` clears it. Root cause is a pre-existing race in upstream `vfe_wm_start` that enables the write master before `WM_IMAGE_ADDR` is programmed; not introduced by this patch. Fix planned for v0.2.0. Track in [#1](https://github.com/asidko/qcom-camss-mainline/issues/1).

## What this fixes

- **Patch 1** ([`patches/0001-…`](patches/0001-media-qcom-camss-Fix-lane_regs_sc7180-for-CSIPHY-v1.patch)): replaces `lane_regs_sc7180[5][23]` with the verbatim v1.2.2 2-phase table from downstream `cam_csiphy_1_2_2_hwreg.h::csiphy_2ph_v1_2_2_reg[5][19]`.
- **Patch 2** ([`patches/0002-…`](patches/0002-media-qcom-camss-Add-v1.2.2-common-reg-0x0884-write.patch)): adds `CTRL0 = 0x02` (v1.2.2 PHY-enable) and `CTRLn(33) = 0x01` (lane-config kickoff strobe) to `csiphy_lanes_enable()`.

Background, register-level breakdown, and silicon ID details: [`docs/DESIGN_DECISIONS.md`](docs/DESIGN_DECISIONS.md).

## Build from source

For any kernel other than `6.14.7-sm7125` you must rebuild against your tree. Full recipe (including Docker + OrbStack tuning for macOS hosts): [`docs/BUILD_FROM_SOURCE.md`](docs/BUILD_FROM_SOURCE.md).

## Verified hardware

- Xiaomi Redmi Note 9 Pro (`joyeuse`, Snapdragon 720G / SM7125)
- postmarketOS edge, `linux-postmarketos-qcom-sm7125 6.14.7-r0`
- Sensors: OV16A1Q (16 MP front, 4-lane D-PHY) + S5K5E9 (5 MP macro, 2-lane D-PHY)
- GNOME 47 + Snapshot 50

Should apply to other Atoll-family devices (`curtana`, `gram`) — silicon and DT are family-shared. Untested.

## Credits

Downstream register tables: [`MiCode/Xiaomi_Kernel_OpenSource@curtana-q-oss`](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/curtana-q-oss/drivers/media/platform/msm/camera/cam_sensor_module/cam_csiphy/include/cam_csiphy_1_2_2_hwreg.h). Upstream driver: Linaro (Robert Foss, Todor Tomov, Bryan O'Donoghue).

## License

GPL-2.0-only. See [`LICENSE`](LICENSE).
