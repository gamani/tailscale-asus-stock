# Tailscale on stock ASUS firmware

Run **Tailscale** on an ASUS router that keeps its **stock firmware**: no Merlin, no USB port, no Entware.

It turns the router into a subnet router for your tailnet, next to the official firmware and without modifying it. Built for an **ASUS ZenWiFi BD4** (ARMv7, about 440 MB of usable RAM), which has no USB port and no alternative firmware.

> [!WARNING]
> **It does not come back by itself after a reboot.** The stock firmware offers no way to run a script at boot without a USB port. You start it again with one SSH command (see [After a reboot](#after-a-reboot)).

This is an unofficial project, not affiliated with ASUS or Tailscale. Use it at your own risk, and try it on a router you can reach physically first.

## How it works

- Tailscale runs in [userspace networking mode](https://tailscale.com/kb/1112/userspace-networking), so it needs no TUN device and no kernel module. Subnet routing works in this mode.
- It does not touch the firewall, the routing table, the DNS settings, nvram or the boot sequence.
- The daemon and the command line tool are built from the official source as **one 19.5 MB binary, 7.6 MB compressed**, by leaving out the features a small subnet router does not need.
- The compressed binary stays in `/jffs`. It is unpacked in RAM when it starts.
- A guard process protects the router: it refuses to start with less than 130 MB of available memory, stops Tailscale below 60 MB, and marks it as the first process to kill if memory runs out.

Measured on the BD4: about 24 MB of RAM at startup, 31 MB after 23 hours.

## Requirements

- SSH access to the router (Administration > System in the ASUS web interface).
- About 8 MB free in `/jffs`, and 150 MB of available memory.
- An ARMv7 router (`uname -m` prints `armv7l`). For a 64-bit router, build with `GOARCH=arm64` (not tested).
- A computer with git and [Go](https://go.dev/dl/) to build the binary. On Windows, run `build.sh` from Git Bash.

Check your router first:

```sh
uname -m; df -h /jffs /tmp; grep MemAvailable /proc/meminfo
```

## Install

**1. Build the binary** on your computer:

```sh
./build.sh
```

**2. Prepare the settings:** copy `ts.conf.example` to `ts.conf` and edit it. The main setting is `TS_ROUTES`, the network you want to share.

**3. Copy the files to the router.** The stock SSH server has no SFTP, so send them through `cat`. On Windows, use `cmd`, not PowerShell. Replace the port and the address with yours.

```sh
ssh -p 22 admin@192.168.50.1 "mkdir -p /jffs/ts && chmod 700 /jffs/ts"
ssh -p 22 admin@192.168.50.1 "cat > /jffs/ts/ts.gz" < ts.gz
ssh -p 22 admin@192.168.50.1 "cat > /jffs/ts/ts.sh" < ts.sh
ssh -p 22 admin@192.168.50.1 "cat > /jffs/ts/ts.conf" < ts.conf
```

**4. Try it for one hour.** It stops by itself at the end:

```sh
ssh -p 22 admin@192.168.50.1 "sh /jffs/ts/ts.sh test"
```

The first time, it prints a login link. Open it to add the router to your tailnet, then approve the route in the [admin console](https://login.tailscale.com/admin/machines). If this router must stay connected, also disable key expiry for it.

**5. Start it for good:**

```sh
ssh -p 22 admin@192.168.50.1 "sh /jffs/ts/ts.sh stop; sh /jffs/ts/ts.sh start"
```

## Commands

| Command | What it does |
| --- | --- |
| `sh ts.sh test [seconds]` | Starts, then stops automatically (default: one hour) |
| `sh ts.sh start` | Starts with no time limit |
| `sh ts.sh status` | Shows the state, the memory used and the Tailscale address |
| `sh ts.sh stop` | Stops everything |

The log is in `/tmp/tsrun/log`. It is kept in RAM and capped at about 1 MB.

> [!CAUTION]
> Do not run `stop` through the tunnel itself: you would lock yourself out. Use the local network, or another way in.

## After a reboot

After a power cut or a firmware update, start it again from the local network:

```sh
ssh -p 22 admin@192.168.50.1 "sh /jffs/ts/ts.sh start"
```

The router keeps its identity in `/jffs/ts/state`, so there is no new login.

If you use Home Assistant, [`examples/home-assistant-alert.yaml`](examples/home-assistant-alert.yaml) sends a notification when the tunnel stays down.

**What was checked on the BD4 (firmware 3.0.0.6.102), without success:**

- `jffs2_exec`, `ubifs_exec`, `script_usbmount` and `jffs2_scripts` are gone from the firmware.
- cron jobs and `/etc` live in RAM. The system partition is read-only.
- `/jffs/.asusrouter` is no longer executed.
- `nvram set sshd_authkeys` is ignored from the command line, which rules out a simple key-based restart from another machine.

If your router has a USB port, look at [asuswrt-scripts](https://github.com/jacklul/asuswrt-scripts), which can start scripts at boot. If you know a clean way to do it without USB, please open an issue.

## Two sites with the same addresses

If both ends use the same range, for example `192.168.1.0/24`, share a [4via6 route](https://tailscale.com/kb/1201/4via6-subnets) instead. Get it with `tailscale debug via <site-id> 192.168.1.0/24`, put it in `TS_ROUTES`, then reach each device through its own IPv6 address.

## Security

- `state` holds the private key of the node. Never share or publish it. `.gitignore` already excludes it, along with `ts.conf`.
- Limit what the router can reach with your tailnet policy file, ideally with a tag.
- Tailscale does not update itself here. To update, build a newer version with `./build.sh vX.Y.Z` and replace `ts.gz`.

## Uninstall

```sh
sh /jffs/ts/ts.sh stop
rm -r /jffs/ts /tmp/tsrun
```

Then remove the node from the Tailscale admin console.

## License

[MIT](LICENSE) for the scripts in this repository. Tailscale itself is distributed by its authors under the BSD 3-Clause license.
