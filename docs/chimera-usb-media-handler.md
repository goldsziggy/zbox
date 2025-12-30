# Chimera USB Media Handler

Small helper that fires a ChimeraOS [remote launch](https://github.com/ChimeraOS/chimeraos/wiki/Getting-Started#remote-launch) request as soon as a USB drive with launch metadata is detected.

## What it does
- Mounts the USB partition if it is not already mounted (configurable).
- Looks for a launch target:
  - `chimera-remote.url` or `chimera-remote.txt` at the root of the drive (first non-empty, non-comment line wins).
  - Falls back to `cartridge.yaml` with `platform: steam` and a numeric `appid`.
- Sends a GET request to the Chimera remote launcher (`http://<host>:8844/launch/<appid>` by default).

## Expected USB contents
Place one of the following at the root of the drive:

```
# chimera-remote.url (full URL)
http://chimeraos.local:8844/launch/620
```

or just the Steam app id:

```
# chimera-remote.txt (appid only)
620
```

If a `cartridge.yaml` is present with `platform: steam` and an `appid`, that value is used when no `.url`/`.txt` file exists.

## Running the handler
```bash
sudo scripts/chimera-usb-media-handler.sh /dev/sdX1
```

Environment overrides come from `/etc/chimera-usb-media-handler.env` (sample: `configs/chimera-usb-media-handler.env`).

Key variables:
- `CHIMERA_REMOTE_HOST` (default `chimeraos.local`)
- `CHIMERA_REMOTE_PORT` (default `8844`)
- `CHIMERA_REMOTE_SCHEME` (default `http`)
- `AUTO_MOUNT` (default `1`)
- `REMOTE_TARGET_FILES` (default `chimera-remote.url chimera-remote.txt`)

Remote launch must be enabled in the Chimera web app for the request to succeed.

## Example systemd hook
Pair the handler with a udev-triggered template unit:

`/etc/systemd/system/chimera-remote-launch@.service`
```
[Unit]
Description=Chimera remote launch for %I
After=systemd-udevd.service
Requires=dev-%i.device
After=dev-%i.device

[Service]
Type=oneshot
EnvironmentFile=-/etc/chimera-usb-media-handler.env
ExecStart=/usr/local/libexec/cartridge-launcher/chimera-usb-media-handler.sh %I
StandardOutput=journal
StandardError=journal
```

Udev rule example:
```
ACTION=="add", SUBSYSTEM=="block", ENV{ID_BUS}=="usb", ENV{DEVTYPE}=="partition", TAG+="systemd", ENV{SYSTEMD_WANTS}+="chimera-remote-launch@%k.service"
```

Reload udev/systemd after installing the unit/rule:
```bash
sudo systemctl daemon-reload
sudo udevadm control --reload-rules
```
