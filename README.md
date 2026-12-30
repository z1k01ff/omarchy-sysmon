# System Load for Omarchy

CPU, RAM, video memory and disk in the Omarchy bar, for this computer and for your other machines over ssh.

![The widget in the bar and its panel](preview.png)

- **In the bar:** four numbers for this computer, then CPU and RAM for every other machine. Each machine has its own tint. On a narrow screen the others shrink to an icon.
- **Colors:** yellow means running low, red means almost out. Another machine's icon takes the color of whatever is worst there.
- **Click:** all machines in one table. Pick one to see its graphs, per-core load, temperatures, disk speed and hungriest programs. The up and down keys work too.
- **Right click:** btop.

It follows your Omarchy theme and language. English and Ukrainian are included.

## Install

It needs Omarchy 4.6 or newer.

```bash
omarchy plugin add https://github.com/z1k01ff/omarchy-sysmon.git --enable
```

## Your other machines

Open the panel and press **choose**. It lists the machines from your `~/.ssh/config`, and a click turns one on. Until you do, the widget connects to nothing.

A machine has to:

- run Linux
- let you in without a prompt: `ssh -o BatchMode=yes <host> true` prints nothing and succeeds
- have been visited once, so that its host key is known

Nothing is installed there and no port is opened.

To show every machine from `~/.ssh/config`, including ones you add later:

```bash
omarchy bar set z1k01ff.sysmon machines all
```

## Video memory

| Graphics | What is shown |
| --- | --- |
| AMD | the card's own memory, load and temperature |
| NVIDIA | the same, from `nvidia-smi`; a sleeping laptop card is left asleep |
| Intel and others without memory of their own | how much RAM your programs lent to graphics |

NVIDIA support has been tested only against sample `nvidia-smi` output, not on a real card.

## What it runs and touches

- `scripts/probe.sh` reads `/proc` and `/sys` every 2 seconds here and every 5 seconds on other machines. `df` runs once a minute.
- For each chosen machine it keeps one `ssh` connection open and sends the scripts through it. Port and agent forwarding are turned off for that connection.
- While the panel is open, `top` and `ps` run on the machine you are looking at.
- It reads `~/.ssh/config` for the names of machines. Your keys are used only by `ssh` itself.
- It writes one thing: your choice of machines, in Omarchy's `shell.json`.

## Remove

```bash
omarchy plugin remove z1k01ff.sysmon
```

This also removes the choice of machines from `shell.json`. The connections close within seconds.

## Development

```bash
node --test test/
omarchy agent look plugin .
```

To add a language, copy `i18n/en.json` to its Omarchy code, such as `i18n/de.json`, and translate the values.

## License

[MIT](LICENSE)
