# bago

My dashboard on the Pi's 7 inch touch screen, drawn by [BagoEngine](https://github.com/Bebaz0/BagoEngine). This folder is only my configuration. The programs are in `~/bago/bin`.

| File | What it is |
|---|---|
| `dashboard/` | The pages, widgets and templates. The screen follows changes within two seconds |
| `labwc/rc.xml` | The window manager: no title bars, and touch rotated to match the screen |
| `sessao.sh` | What runs inside labwc: the rotation, the on-screen keyboard and the dashboard |
| `systemd/` | Starts both programs with the Pi |

## Install

Build `bago-server` and `bago-screen` on another machine, for ARM64 Debian trixie, and copy them to `~/bago/bin`. Then, on the Pi:

```bash
sudo apt install --no-install-recommends labwc wlr-randr chromium squeekboard wtype adwaita-icon-theme librsvg2-common libglib2.0-bin gsettings-desktop-schemas

cd ~/homelab/pi/bago   # fill in the first three copies, git ignores all of them
cp bago.env.example bago.env
cp dashboard/templates/servicos.yaml.example dashboard/templates/servicos.yaml
install -m 600 dashboard/secrets.env.example dashboard/secrets.env
cp dashboard/images/salao-da-mare.gif dashboard/images/cena.gif

sudo cp systemd/*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now bago-server bago-screen
```

The picture on the first page is `dashboard/images/cena.gif`. Any image or GIF can take its place, best at 505x278, and it stays out of git.

To close the dashboard, `sudo systemctl stop bago-screen`. To see what went wrong, `journalctl -u bago-server -u bago-screen`.
