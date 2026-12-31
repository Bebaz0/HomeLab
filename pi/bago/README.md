# bago

My dashboard on the Pi's 7 inch touch screen, drawn by [BagoEngine](https://github.com/Bebaz0/BagoEngine). This folder is only my configuration. The programs are in `~/bago/bin`.

| File | What it is |
|---|---|
| `dashboard/` | The pages, widgets and templates. The screen follows changes within two seconds |
| `labwc/rc.xml` | The window manager: no title bars, and touch rotated to match the screen |
| `sessao.sh` | What runs inside labwc: the rotation, the on-screen keyboard and the dashboard |
| `systemd/` | Starts both programs with the Pi. `bago-touch` turns the touch panel on again when it does not answer at boot |

## Install

Build `bago-server` and `bago-screen` on another machine, for ARM64 Debian trixie, and copy them to `~/bago/bin`. Then, on the Pi:

```bash
sudo apt install --no-install-recommends labwc wlr-randr chromium squeekboard wtype adwaita-icon-theme librsvg2-common libglib2.0-bin gsettings-desktop-schemas

cd ~/homelab/pi/bago   # fill in the copies, git ignores them
cp bago.env.example bago.env
cp dashboard/templates/servicos.yaml.example dashboard/templates/servicos.yaml
install -m 600 dashboard/secrets.env.example dashboard/secrets.env
cp dashboard/templates/cena.yaml.example dashboard/templates/cena.yaml

sudo cp systemd/*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now bago-server bago-screen bago-touch
```

The picture on the first page is the `image` line of `dashboard/templates/cena.yaml`: a file, or the direct link of an image or GIF up to 10 MB.

To close the dashboard, `sudo systemctl stop bago-screen`. To see what went wrong, `journalctl -u bago-server -u bago-screen`. If the touch does not work, `journalctl -b -u bago-touch`.
