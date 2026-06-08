# Cribzy deployment on Linux / Raspberry Pi

This guide covers running cribzy as a single home-hub service with built-in pure-Elixir Zigbee support. No zigbee2mqtt, Mosquitto, or Home Assistant required.

## Requirements

- Linux server or Raspberry Pi (64-bit recommended)
- PostgreSQL
- USB Zigbee coordinator (Sonoff MG21 or Nabu Casa ZBT-2)
- User account in the `dialout` group for serial access

## Hardware profiles

Configure via environment variables in `/etc/cribzy/env` or your systemd unit.

### Nabu Casa ZBT-2 (development)

```bash
export ZIGBEE_SERIAL_PORT="/dev/serial/by-id/usb-Nabu_Casa_ZBT-2_<serial>-if00-port0"
export ZIGBEE_BAUD=460800
export ZIGBEE_FLOW_CONTROL=hardware
```

### Sonoff Zigbee 3.0 USB Dongle Plus (production)

```bash
export ZIGBEE_SERIAL_PORT="/dev/serial/by-id/usb-ITEAD_Sonoff_Zigbee_3.0_USB_Dongle_Plus_<serial>-if00-port0"
export ZIGBEE_BAUD=115200
export ZIGBEE_FLOW_CONTROL=none
```

Use stable `/dev/serial/by-id/...` paths. Avoid `/dev/ttyUSB0` — device order can change on reboot.

## Build release

On a build machine (or directly on the Pi):

```bash
mix deps.get
MIX_ENV=prod mix assets.deploy
MIX_ENV=prod mix release
```

The release is created at `_build/prod/rel/cribzy`.

## Install on the Pi

```bash
sudo mkdir -p /opt/cribzy
sudo cp -a _build/prod/rel/cribzy/. /opt/cribzy/
sudo useradd --system --home /opt/cribzy --shell /usr/sbin/nologin cribzy || true
sudo usermod -aG dialout cribzy
```

Create `/etc/cribzy/env`:

```bash
PHX_SERVER=true
PORT=4000
SECRET_KEY_BASE=<run: mix phx.gen.secret>
DATABASE_URL=ecto://cribzy:PASSWORD@localhost/cribzy_prod
ZIGBEE_ENABLED=true
ZIGBEE_MOCK=false
ZIGBEE_SERIAL_PORT=/dev/serial/by-id/...
ZIGBEE_BAUD=460800
ZIGBEE_FLOW_CONTROL=hardware
ZIGBEE_CHANNEL=15
ZIGBEE_TRACE=false
```

## systemd unit

Create `/etc/systemd/system/cribzy.service`:

```ini
[Unit]
Description=Cribzy home hub
After=network.target postgresql.service
Wants=postgresql.service

[Service]
Type=exec
User=cribzy
Group=cribzy
WorkingDirectory=/opt/cribzy
EnvironmentFile=/etc/cribzy/env
ExecStart=/opt/cribzy/bin/cribzy start
ExecStop=/opt/cribzy/bin/cribzy stop
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

Enable and start:

```bash
sudo systemctl daemon-reload
sudo systemctl enable cribzy
sudo systemctl start cribzy
```

Open `http://<pi-ip>:4000/zigbee` for the diagnostic dashboard.

## Database setup

```bash
sudo -u cribzy /opt/cribzy/bin/cribzy eval "Cribzy.Release.migrate"
```

If you don't have a release migration helper yet, run migrations before building the release:

```bash
MIX_ENV=prod mix ecto.create
MIX_ENV=prod mix ecto.migrate
```

## Network setup options

1. **Fresh network (default)** — cribzy forms a new Zigbee network on first boot. Re-pair all devices.
2. **Restore backup** — upload `coordinator_backup.json` from Zigbee2MQTT or ZHA on the `/zigbee` dashboard. Ember-to-Ember restore is supported; TI Z-Stack backups are not.

## Debugging

Enable protocol tracing:

```bash
ZIGBEE_TRACE=true
```

Check logs:

```bash
journalctl -u cribzy -f
```

Common issues:

| Symptom | Fix |
|---------|-----|
| Permission denied on serial | Add user to `dialout`, replug USB stick |
| Coordinator stuck connecting | Verify baud/flow-control profile matches stick |
| Restore fails | Ensure backup is Ember/EZSP (not Z-Stack) |

## Development without hardware

```bash
ZIGBEE_MOCK=true mix phx.server
```

Visit `/zigbee` to exercise the dashboard against the mock coordinator.
