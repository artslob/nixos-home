# Plannotator on the iPhone: research notes

This file hands the research over to the next session (research done 2026-12-05). **Nothing has been changed yet.**
Discussion thread in the Plannotator Inbox: `msg_01M93DC96HPKAYY6V31BG6XGW2` ("Plannotator on iPhone").
Read it with `plannotator_inbox` `read_thread`.

## Goal

From the iPhone, see:

1. the Plannotator Inbox (messages, questions, the Plans page with saved plans, versions and diffs);
2. live plan reviews (the window the ExitPlanMode hook opens), so a waiting plan can be approved or annotated from
   the phone.

## What the user decided or said

- This session was research only. Implement one option in a new session.
- Scope: the Inbox **and** live plan reviews (answer to Q2 in the thread).
- **Security requirement (the user's own words, paraphrased):** opening Plannotator must need the iPhone's private
  key, like SSH today. Whoever takes over the VPS must not be able to open Plannotator.
- The user prefers self-hosted or standard tech to a third party (they asked about Headscale and standard protocols).
- They want a direct phone-to-loq path where possible, rather than every request going through the VPS.
- Today the iPhone reaches loq only by SSH, over WireGuard through the VPS.

## Current setup (host `loq`)

- WireGuard: `hosts/loq/wireguard.nix`. `wg0` = `10.0.0.2/24` and `fdc9:281f:04d7:9ee9::2/64`. The only peer is the
  hub `artslob.me:51820`, with `allowedIPs = 10.0.0.0/24` and its v6 /64. The hub is a VPS; its config is **not** in
  this repo.
- Firewall: only TCP 22 is open, and only on `wg0` (`networking.firewall.interfaces.wg0.allowedTCPPorts = [ 22 ]`).
- sshd (`hosts/common/default.nix`): keys only, `openFirewall = false`. `AllowTcpForwarding` is not set, so OpenSSH's
  default (yes) applies and `ssh -L` works. Three keys are authorized for `artslob` in `hosts/loq/wireguard.nix`; we
  don't know which one is the iPhone's.
- loq has public IPv6 on `wlo1` (`2a00:a041:e468:3900::/64`, home ISP).
- RTT loq ↔ VPS (10.0.0.1 and artslob.me) is about 74 ms, so the VPS is far away.
- Security fact about today's hub: loq accepts packets from the VPS peer with **any** source in `10.0.0.0/24`. A
  firewall rule like "allow only the iPhone's WG IP" on `wg0` can be spoofed by a compromised VPS. The hub also
  decrypts and re-encrypts all traffic, so it sees the inner traffic in clear; SSH stays encrypted.

## Plannotator facts (v0.29.8, as packaged here)

The package is `pkgs/plannotator.nix`: a prebuilt binary wrapped with `makeBinaryWrapper`, already with
`--set-default PLANNOTATOR_UPDATE_CHECK 0`. Skills come from `home/common/plannotator.nix`, and the Claude Code plugin
`plannotator@plannotator` is installed with the claude CLI. Upstream latest was v0.29.19 on 2026-12-05.
`~/.claude/settings.json` is not managed by Nix and has no `env` block.

The facts below were read from the binary's embedded JS (`strings` on
`/nix/store/…-plannotator-0.29.8/libexec/plannotator`), `plannotator --help`, `plannotator inbox --help` and the
`plannotator` skill.

### Inbox

- It always binds `127.0.0.1`. The port is sticky: it reuses the previous port from `~/.plannotator/inbox/inbox.json`
  (now `37607`) and picks a random one only if that port is taken. It is never 19432.
  - `PLANNOTATOR_PORT` and `PLANNOTATOR_REMOTE` appear not to affect it (`startOnLoopback(fetch, previous?.port)`).
    Verify this.
- Requests on the loopback port are answered as "local only" (refused) when any of these hold:
  - they carry Tailscale identity headers (`tailscale-headers-info`, `tailscale-user-login`);
  - they carry an `X-Forwarded-For` that is not loopback;
  - they carry Cloudflare edge headers.
- A reverse proxy must therefore look exactly like a local browser: `Host` = `localhost:37607` (or
  `127.0.0.1:37607`), no external `X-Forwarded-For`, and probably `Origin` = `http://localhost:37607` for writes
  (config has `inboxNotifications.allowedOrigin: http://localhost:37607`). Verify `Origin`.
- An SSH tunnel that forwards the **same port number** (phone `localhost:37607` → loq `127.0.0.1:37607`) produces
  requests identical to local ones, so none of these quirks apply.
- Built-in remote access:
  - `plannotator inbox --tailscale`, `PLANNOTATOR_INBOX_TAILSCALE=1`, config `inboxTailscale: true`, or the Settings
    switch "Over your tailnet". These use `tailscale serve` (HTTPS, never funnel) and let in only the Tailscale login
    that owns the machine; `inboxTailscaleAllow` is used only when the machine is tagged and has no owner. MCP and
    agent tools stay local.
  - `plannotator inbox cloudflare-access setup --email <addr>` (Cloudflare Tunnel + Access). Never run setup or
    teardown unless the user asks.
- A LAN door for the coming native iPhone app exists (`inbox-lan.ts`: self-signed TLS, Bonjour, device token). It is
  hidden behind `PLANNOTATOR_INBOX_PHONES` until the app ships, and a browser can't use it. Check the release notes on
  bumps: the official iPhone app may become the best path.
- The page is one HTML file: 805 KB gzip, 2.5 MB raw, with `Cache-Control: private, no-cache` and an `ETag`. After
  the first load a reopen costs one revalidation round trip.
- The Inbox has a Plans page (upstream PR "Inbox: the Plans page", #3527 in backnotprop/plannotator). It does **not**
  list or link live reviews; it only counts them internally (`open_reviews`, used to gate updates).
- Answering a waiting plan review from the Inbox is not implemented: backnotprop/plannotator#3776 is open.
- Agent rules: don't run `plannotator inbox stop` or `restart` unless the user asks, because other sessions share the
  Inbox. `plannotator inbox status` is read-only.

### Live plan reviews (and annotate/review sessions)

- Each review is its own server, started by the plugin's hook (bare `plannotator`, JSON on stdin). By default it
  binds `127.0.0.1` on a random port.
- `PLANNOTATOR_PORT`: a fixed port or a range (for example `19500-19509`). The first free port of the range is used,
  in order. With a fixed port it retries 5 times, then fails.
- `PLANNOTATOR_REMOTE=1`:
  - binds `0.0.0.0`, default port 19432;
  - the host guard then allows IP-literal hosts and the machine's hostnames;
  - it **still opens the local browser** (it only skips Glimpse) and prints a QR code.
  - Unset, remote mode is detected from `SSH_TTY` or `SSH_CONNECTION`.
- `PLANNOTATOR_ALLOWED_HOSTS`: extra allowed `Host` names, comma-separated (`*` turns the check off).
  `PLANNOTATOR_URL_HOST`: the host printed in URLs.
- `PLANNOTATOR_TAILSCALE` and config `tailscale` apply only to `review`, `annotate`, `annotate-last` and `last`
  (`TAILSCALE_COMMANDS`), **not** to plan review.
- `PLANNOTATOR_READY_FILE=<path>`: once a session is ready, writes `{url, isRemote, port, target?, tailnet?}` to the
  file. `PLANNOTATOR_SKIP_BROWSER_OPEN=1` and `PLANNOTATOR_BROWSER=none` also exist.
- `plannotator sessions [--json]` lists live sessions with their URL and port, for example:
  `#1 plan pn-5d3a94 artslob-github-manager http://localhost:45039 2m ago …/plan.md`.

## Options considered

| Option | Path | Meets "iPhone key only"? | Changes on loq | Notes |
|---|---|---|---|---|
| **A. SSH tunnel** (Termius, Blink) over current WG | via VPS (~150 ms RTT) | **yes**: Plannotator never leaves 127.0.0.1 | only `PLANNOTATOR_PORT` range for plan reviews | iOS suspends the SSH app after it goes to the background and the tunnel dies (Blink `geo track` keeps it alive). Nothing else to install. |
| **B. mTLS reverse proxy** (Caddy on loq, own CA, client cert on the iPhone) | any VPN | **yes**: key = client cert on the phone | Caddy, CA, firewall port on the VPN interface | No tunnel step, survives the background. Safari client-cert behaviour (and in home-screen app mode) needs testing. The proxy must imitate localhost (see Inbox facts). |
| **C. Passkey auth proxy** (Authelia via Caddy `forward_auth`, or Pocket ID + oauth2-proxy/tinyauth) | any VPN | mostly: an iCloud Keychain passkey syncs to all of the user's Apple devices (YubiKey NFC for one device) | Caddy and an auth service; needs a **domain + trusted HTTPS** (WebAuthn won't work on a bare IP) | Most convenient, most moving parts. nixpkgs has `services.authelia`, `services.pocket-id`, `services.oauth2-proxy`, `services.tinyauth`. |
| **D. Tailscale SaaS** + Plannotator's "Over your tailnet" | direct (P2P) | Inbox: owner login only; plan reviews via `PLANNOTATOR_REMOTE` have **no** login check | `services.tailscale`, operator flag | Supported upstream path. Trusts Tailscale's control plane (Tailnet Lock removes most of that). HTTPS cert names go into public CT logs. On iOS it takes the one VPN slot. |
| **E. Headscale on the VPS** + Tailscale clients | direct (P2P), DERP relay fallback | only with A or B on top | `services.tailscale` on loq; Headscale on the VPS | No Tailnet Lock (none found). `tailscale serve` HTTPS is unsupported (juanfont/headscale#1921), so Plannotator's tailnet switch won't work: the Inbox needs A or B anyway. Default DERP map is Tailscale's public relays; turn on the embedded DERP (`derp.server.enabled`, STUN 3478/udp) and drop `derp.urls`. iOS app ≥ 1.38.1 supports a custom coordination server. |
| **F. WG reverse proxy without auth** | via VPS | **no** | proxy on `wg0` | Rejected: a compromised VPS can spoof any 10.0.0.x. |
| **G. IPv6 + plain WireGuard straight to loq** | direct when the phone has IPv6 | combine with A or B | router rule (inbound UDP to loq's WG port), DDNS AAAA, phone peer | Works only while loq is at home; hotel Wi-Fi is often IPv4-only; iOS WireGuard has no automatic fallback between tunnels. |
| NetBird / Nebula | direct | with A or B | — | NetBird = WireGuard + ICE + STUN/TURN (coturn), heavier self-host. Nebula: the lighthouse on the VPS can't add nodes (CA key kept off the VPS) but needs manual certs and configs. |

### Security model

Whoever controls the coordination point (today the WG hub VPS, or Headscale) gets **network reach** to loq, not a
login. SSH keys still stop them.

Exposing Plannotator without its own auth turns that reach into control of loq: the Inbox can start agent sessions.
So any exposure must sit behind something that needs a key that only the iPhone holds (A, B, C).

Never enable Tailscale SSH (`tailscale up --ssh`). If the SSH app reports a changed host key for loq, don't accept it.

### Speed (estimates; the phone↔VPS RTT was not measured)

| | Via VPS | Direct, same home Wi-Fi | Direct, phone on cellular |
|---|---|---|---|
| RTT | ~150 ms | ~3–10 ms | ~20–60 ms |
| First Inbox load (805 KB) | ~1–1.5 s | ~0.1–0.2 s | ~0.3–0.6 s (home upload) |

The cost of encryption (SSH, TLS, WireGuard) is negligible here; the path is what matters. An SSH tunnel on iOS adds
a reconnect each time the app was suspended.

## Recommendation

**Start with A (SSH tunnel)**: it meets the security requirement exactly and changes almost nothing.

Later options:

- **B (mTLS)** if the tunnel is annoying in daily use.
- **E (Headscale)** or **G (IPv6)** underneath, if the latency through the VPS is annoying. SSH or mTLS then ride the
  direct path.

## Implementation sketches (verify while implementing)

### A. SSH tunnel

1. Give plan reviews predictable ports. Add `--set-default PLANNOTATOR_PORT 19500-19509` to the wrapper in
   `pkgs/plannotator.nix`, next to `PLANNOTATOR_UPDATE_CHECK`.
   - Verify that the Inbox ignores it.
   - Annotate and review sessions share the range.
   - Size the range for concurrent sessions.
   - Keep `PLANNOTATOR_REMOTE` unset: binding stays on 127.0.0.1.
2. iPhone (Termius "Port Forwarding" rules, or Blink `ssh -L`): forward the same numbers, `37607→127.0.0.1:37607` and
   `19500..19509→127.0.0.1:<same>`, so that `http://localhost:…` links from the Inbox and from `plannotator sessions`
   open as-is.
3. Optional hardening: prefix the iPhone's authorized key with `permitopen="127.0.0.1:37607",permitopen="127.0.0.1:19500",…`
   (ask which key is the iPhone's).
4. Find live reviews:
   - run `plannotator sessions` in the same SSH app;
   - or bookmark `localhost:19500…19509` (the first waiting plan is usually on 19500);
   - optional helper: a wrapper for the hook invocation sets `PLANNOTATOR_READY_FILE`, waits for the file in the
     background (it must not block or eat stdin), then runs
     `plannotator inbox call send_message '<json>'` with "plan waiting: localhost:<port>, project X", so the link shows
     in the Inbox.

### B. mTLS proxy (Caddy on loq)

- Listen on the VPN address only (for example `10.0.0.2:8443`) and open that port on the VPN interface.
- `tls` with a server cert the iPhone trusts. Client auth: `client_auth { mode require_and_verify; trust_pool file <ca.pem> }`
  (Caddy ≥ 2.8 syntax). Keep the CA key on loq, never on the VPS. Install the client `.p12` on the iPhone.
- Inbox: `reverse_proxy 127.0.0.1:37607`, with:
  - `header_up Host localhost:37607`;
  - `X-Forwarded-For` loopback or removed;
  - `Origin` rewritten if writes are refused;
  - streaming (SSE) left unbuffered.
- Plan reviews: one listener per port in the range, each proxied to the same port on 127.0.0.1.
- Read the inbox log (`~/.plannotator/inbox/inbox.log`) when requests are refused.

### D or E. Tailscale or Headscale on loq

- `services.tailscale.enable = true;` and `services.tailscale.extraSetFlags = [ "--operator=artslob" ];` so
  Plannotator can run `tailscale serve` without sudo.
- The user runs `sudo tailscale up` once; with Headscale add `--login-server https://<headscale>`.
- Keep `tailscale0` closed in the firewall except for what you deliberately open.
- Check `tailscale status` and `tailscale ping <peer>` for "direct" or "relay".
- Headscale runs on the VPS (config not in this repo): TLS, embedded DERP with STUN 3478/udp, and no Tailscale DERP
  URLs.
- NAT traversal works unless both sides have hard (symmetric) NAT or UDP is blocked (some hotels); then traffic goes
  through DERP over 443.
- Port-forwarding UDP 41641 on the home router to loq (or loq's public IPv6) makes direct connections almost
  guaranteed while loq is at home.

## Decisions to ask the user (in the Inbox) before implementing

- Which option: A, B, C, D, E, G, or a combination.
- Which iOS SSH app: Termius, or Blink (paid; `geo track`).
- Size of the port range: how many concurrent plan, annotate and review sessions.
- Whether to build the Inbox notification helper for waiting plans.
- Which authorized key is the iPhone's, for `permitopen`.
- For B or C: domain name, DNS provider (Let's Encrypt DNS-01), or own CA. For E: where the VPS config lives and the
  Headscale domain.
- Whether the phone's WireGuard tunnel is also used for internet through the VPS. iOS runs one VPN at a time; a
  Tailscale or Headscale exit node on the VPS can replace that use.

## Rules for the implementing agent

- Never run `sudo`. Give the user the commands, for example `sudo nixos-rebuild switch --flake .#loq` and
  `sudo tailscale up`.
- Ask every question in the Plannotator Inbox (`:::question`), never with AskUserQuestion.
- Don't stop or restart the Inbox, and don't kill other Claude sessions' processes, without asking.

## Sources

- Tailscale encryption: https://tailscale.com/kb/1504/tailscale-encryption
- Tailnet Lock white paper: https://tailscale.com/docs/concepts/tailnet-lock-whitepaper
- Tailscale HTTPS certs (CT logs): https://tailscale.com/docs/how-to/set-up-https-certificates
- Tailscale iOS custom coordination server: https://tailscale.com/docs/how-to/set-up-custom-coordination-server?tab=ios
- Headscale DERP: https://git.laurivan.com/Mirrors/juanfont.headscale/src/branch/main/docs/ref/derp.md
- Headscale `tailscale serve` HTTPS gap: https://github.com/juanfont/headscale/issues/1921
- Plannotator plan review from the Inbox: https://github.com/backnotprop/plannotator/issues/3776
- Standards: STUN RFC 8489, TURN RFC 8656, ICE RFC 8445, PCP RFC 6887, NAT-PMP RFC 6886, IKEv2 RFC 7296
