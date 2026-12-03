# Widora MangoPi M87X（MediaTek MT7987A / filogic 子目标）
# 本文件由 scripts/apply-board-support.sh 追加到 target/linux/mediatek/image/filogic.mk。
#
# 与主线 BPI-R4-Lite 的关键区别：
#   - M87X 从 SD 卡启动，GPT 分区与 vendor 固件一致：
#       bl2(4M@17k) / ubootenv(512k@4M) / factory(2M@4608k) /
#       fip(4M@6656k) / kernel(20M@12M, Linux FIT) / rootfs(32M 起)
#   - U-Boot 使用预编译 BL2 + FIP（board/m87x/prebuilt，来自已验证可启动的 vendor 固件），
#     不在 mainline 里编译 U-Boot，避免 DDR 训练/板级 defconfig 缺失。
#   - kernel 分区放“内核 + DTB”的 FIT；rootfs 分区放独立 squashfs，
#     内核 cmdline 用 root=PARTLABEL=rootfs rootwait。

define Build/m87x-gpt
	cp $@ $@.tmp 2>/dev/null || true
	ptgen -g -o $@.tmp -a 1 -l 1024 \
		-H \
		-t 0x83 -N bl2		-r	-p 4079k@17k \
		-t 0x83 -N ubootenv	-r	-p 512k@4M \
		-t 0x83 -N factory	-r	-p 2M@4608k \
		-t 0xef -N fip		-r	-p 4M@6656k \
		-t 0x2e -N kernel	-r	-p 20M@12M \
		-t 0x83 -N rootfs	-r	-p $(CONFIG_TARGET_ROOTFS_PARTSIZE)M@32M
	cat $@.tmp >> $@
	rm $@.tmp
endef

define Build/m87x-bl2
	cat $(TOPDIR)/board-support/m87x/mt7987-sdmmc-comb-bl2.img >> $@
endef

define Build/m87x-fip
	cat $(TOPDIR)/board-support/m87x/mt7987_m87x-u-boot.fip >> $@
endef

define Build/append-rootfs-squashfs
	cat $(KDIR)/root.squashfs >> $@
endef

define Device/widora_mangopi-m87x
  DEVICE_VENDOR := Widora
  DEVICE_MODEL := MangoPi M87X
  DEVICE_DTS := mt7987a-widora-mangopi-m87x
  DEVICE_DTC_FLAGS := --pad 4096
  DEVICE_DTS_DIR := ../dts
  DEVICE_DTS_LOADADDR := 0x4ff00000
  DEVICE_PACKAGES := kmod-usb3 kmod-phy-realtek mt7987-2p5g-phy-firmware \
	kmod-nvme kmod-usb-storage kmod-usb-storage-uas kmod-scsi-core \
	kmod-fs-ext4 kmod-fs-vfat kmod-fs-exfat kmod-fs-f2fs \
	e2fsprogs mkf2fs dosfstools f2fs-tools block-mount
  KERNEL_LOADADDR := 0x40000000
  KERNEL := kernel-bin | libdeflate-gzip
  KERNEL_INITRAMFS := kernel-bin | lzma | \
	fit lzma $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd | pad-to 64k
  KERNEL_INITRAMFS_SUFFIX := -recovery.itb
  IMAGES := kernel.itb
  IMAGE/kernel.itb := append-kernel | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb
  ARTIFACTS := squashfs-sdcard.img.gz
  ARTIFACT/squashfs-sdcard.img.gz := m87x-gpt sdmmc | pad-to 17k | m87x-bl2 | pad-to 6656k | m87x-fip | pad-to 12M | append-image squashfs-kernel.itb | pad-to 32M | append-rootfs-squashfs | check-size | libdeflate-gzip
ifeq ($(DUMP),)
  IMAGE_SIZE := $$(shell expr 32 + $$(CONFIG_TARGET_ROOTFS_PARTSIZE))m
endif
endef
TARGET_DEVICES += widora_mangopi-m87x
