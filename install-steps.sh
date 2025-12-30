#!/usr/bin/env bash
cargo build --release;
sudo ./scripts/install.sh --skip-build --prefix=/var/lib/cartridge --systemd-dir=/etc/systemd/system --udev-dir=/etc/udev/rules.d

