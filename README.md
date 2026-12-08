# Claude Computer

A cloud computer that Claude operates the way a person at a desk would: it sees the screen, moves the mouse, clicks, types and presses keys. You talk to Claude in chat ("create a Netflix account for me", "apply to this job"); Claude does it on the computer and hands back to you for passwords, CAPTCHAs and payments. You can watch live, or take over, from any browser, including your phone.

It runs on an AWS EC2 instance (Amazon Linux 2023), and everything, from setup to daily use, can be done from a Claude chat.

```
 You, in Claude chat ──► Claude (the brain)
        │                    │ Claude Computer connector (MCP over HTTPS, secret URL)
        │                    ▼
        │   ┌──────────── EC2 · Amazon Linux 2023 ────────────────┐
        │   │ Caddy (HTTPS)  /<token>/mcp   /<token>/view         │
        │   │ ┌──────────── Docker container ──────────────────┐  │
        │   │ │ server.py   MCP tools                          │  │
        │   │ │ desktop.py  the hands: xdotool + screenshots   │  │
        │   │ │ agent.py    delegate_task background agent     │  │
        │   │ │ Ubuntu desktop 1280x800 + Google Chrome        │  │
        │   │ │ noVNC live viewer                               │  │
        │   │ └────────────────────────────────────────────────┘  │
        │   │ control.sh (systemd): update / restart / settings    │
        │   └──────────────────────────────────────────────────────┘
        └──► AWS connector (optional): launch, stop, start the instance
```

## 1. Launch the instance

**From chat (with the AWS connector connected):** ask Claude to "launch my Claude Computer". It creates the CloudFormation stack below in your account and gives you the connector URL.

**Or from the AWS console:** CloudFormation → Create stack → Upload `deploy/ec2-cloudformation.yaml`.

| Parameter | Value |
|---|---|
| `AccessToken` | A random secret, 32+ letters/digits (e.g. `openssl rand -hex 24`). It goes in your connector URL. |
| `AnthropicApiKey` | Optional, only for `delegate_task`. Can be set later from chat. |
| `InstanceType` | `t3.medium` (default, ~$30/month running) |

The stack creates: a t3.medium Amazon Linux 2023 instance with a 30 GB encrypted disk, a fixed Elastic IP, a security group with only ports 443 and 80 open (80 is for the HTTPS certificate), and a Session Manager role for shell access without SSH keys. Instance metadata is locked to IMDSv2 with a hop limit of 1, so the desktop container can't read it.

First boot takes about 5–8 minutes (it builds the desktop image). The `Domain` output looks like `203-0-113-7.sslip.io`, and your connector URL is:

```
https://<Domain>/<AccessToken>/mcp
```

## 2. Connect it to Claude

claude.ai → **Settings → Connectors → Add custom connector**: name it *Claude Computer* and paste the connector URL. Enable it in your *Claude Cloud Agent* project. For Claude Code: `claude mcp add --transport http claude-computer "<connector URL>"`.

## 3. Use it, all from chat

| Say… | Claude uses |
|---|---|
| "Open netflix.com and start creating an account for me" | `open_url`, `click`, `type_text`, `screenshot`… |
| "Apply to this job; here's my resume" | `put_file` + the browser tools |
| "Do this in the background" | `delegate_task`, then `task_status` / `continue_task` |
| "Let me see the screen" / "I'll type the password" | `viewer_link`: a link that opens the live desktop in any browser |
| "Is the computer OK?" | `computer_status` |
| "Chrome is stuck" | `restart_browser` |
| "Restart the computer" | `restart_computer` |
| "Update yourself" | `update_computer` (pulls this repo, rebuilds) |
| "Use Opus for delegated tasks" / "Here's my API key" | `configure` |
| "The URL leaked" | `rotate_access_token` |
| "Stop the instance for tonight" / "Start it" | AWS connector (stop/start EC2) |

Logins persist: Chrome's profile, cookies and downloads live in a Docker volume, so once you sign in to a site, Claude stays signed in across restarts and updates.

### Delegated tasks

`delegate_task` runs a separate Claude agent on the computer (needs an Anthropic API key: say "set my API key to …" or pass it at launch). It uses the computer-use toolset with `AGENT_MODEL` (default `claude-sonnet-5-5`). When it reaches a password, 2FA, CAPTCHA, payment or irreversible step it pauses with status `needs_you` and says what to do; you do it through the viewer link, and Claude calls `continue_task`. Screenshots of every step and a log are kept in `~/tasks/<task_id>/`.

## How chat-side management works

The container can't run commands on the instance. Management tools drop a one-line request into `control/`; a systemd path unit on the host runs `deploy/control.sh`, which does only three things: `update` (git pull from this repo, rebuild, restart), `restart`, and `configure` (a fixed list of settings). Results show up in `computer_status`.

## Security

- The connector URL and viewer link contain the access token. **Anyone with them controls the computer.** Keep them private; `rotate_access_token` replaces it.
- Only 443 and 80 are open. The viewer also requires the VNC password, which is included in the link `viewer_link` returns.
- Secrets live in `/opt/claude-computer/.env` (mode 600). The launch parameters are also stored in the instance's user data, which anyone with EC2 read access to your AWS account can see.
- Treat anything you sign into on this computer as accessible to Claude.

## Limits worth knowing

- Claude stops and hands back for CAPTCHAs, passwords, 2FA, payments and irreversible steps (submitting an application, buying). It doesn't try to get around them.
- Sites challenge AWS IP addresses more often than home connections, so expect more CAPTCHAs.
- A Netflix signup ends at the payment step, which you complete in the viewer.
- Cost: t3.medium ~$0.042/hour, plus ~$2.40/month for the disk and $3.60/month for the Elastic IP. Stopping the instance stops the hourly charge.

## Other ways to run it

`claude-pc` (Mac CLI) can deploy to any Linux host over SSH (`claude-pc deploy ec2-user@IP`) or run locally in Docker Desktop (`claude-pc local`). See `claude-pc help`.

## Files

```
deploy/ec2-cloudformation.yaml  EC2 stack (Amazon Linux 2023)
deploy/bootstrap.sh             first-boot script (clones this repo, runs setup)
deploy/setup.sh                 installs Docker + plugins, secrets, HTTPS, starts it
deploy/control.sh               host side of update/restart/configure
deploy/install-control.sh       systemd units for control.sh
docker-compose.yml, Caddyfile   computer container + HTTPS
Dockerfile, docker/             Ubuntu desktop, Chrome, viewer, supervisor
computer/server.py              MCP server: tools + token auth
computer/desktop.py             the hands (xdotool + screenshots)
computer/agent.py               delegate_task agent loop
claude-pc                       optional Mac CLI
```
