# Nubify Live Spaces — setting up your own LiveKit server

This folder is everything that runs on your **Oracle Cloud** server. The Nubify
app and the Firebase side are already written; they switch on once this server
works.

```
Phone (Nubify app) ──sign-in, room rules──▶ Firebase Cloud Functions
       │                                         │  (3 rooms a day, 7 speakers,
       │                                         │   60 minutes, busy check…)
       │  join pass (token)  ◀───────────────────┘
       ▼
Your Oracle server:  Caddy (HTTPS)  ─▶  LiveKit (the audio)
       ▲                                   │
       └── health_report.py every minute ──┴──▶ Firebase (admin dashboard)
```

## Free software vs free hosting (please read)

- **LiveKit is free software** (open source). You pay nothing to use it.
- **Oracle "Always Free" is free hosting, with limits.** It is free as long as you stay inside
  Oracle's Always Free resources. It is not unlimited, and Oracle can change its offer.
- **Oracle may take back idle Always Free servers.** Their current policy reclaims idle
  instances in free accounts. If that ever happens, upgrading the account to "Pay As You Go"
  stops it. You are still only charged for resources outside Always Free, so stay inside it.
- **DuckDNS** gives a free web address (e.g. `nubify-live.duckdns.org`).
- **Firebase** costs stay inside its free usage levels at your size.
  - Live Spaces adds no new paid scheduled job: its 2-minute safety check runs inside the
    existing game sweep.
- **Nobody can tell you how many rooms this server can carry without testing it.** Step 11 shows
  how to measure it before you raise any limit.

## The rules (all changeable later)

The rules live in Firestore at `platformConfig/liveSpaces`. You can change them in the Firebase
console, and the server reads them within a minute. If the document doesn't exist, these
defaults apply:

| Setting | Default | Meaning |
|---|---|---|
| `dailyRoomsPerUser` | 3 | rooms one person can start per UTC day |
| `maxActiveRooms` | 2 | rooms live at the same time |
| `maxSpeakers` | 7 | people allowed to speak at once (host included) |
| `maxListeners` | 100 | listeners per room |
| `maxMinutes` | 60 | room length |
| `emptyCloseMinutes` | 5 | an empty room closes after this |
| `warnMinutesBeforeEnd` | 5 | warning shown before the end |
| `maxCpuPercent` / `maxRamPercent` | 70 / 75 | new rooms wait above these |
| `maxNetworkMbps` | 0 (off) | set after load testing |
| `enabled` | true | false pauses new rooms |

**How the daily reset works:**
- The server writes the UTC date on each person's counter, e.g. `day: "2026-12-13"`, in
  `huddleQuota/{uid}`.
- When the date changes at 00:00 UTC (02:00 in Egypt), the old counter no longer counts, so
  nothing has to "reset" it.
- Only the server's clock is used, so changing the phone's time or time zone changes nothing.
- Deleting or ending a room never gives a room back. A failed start never uses one up.

---

## Step 1 — Create your Oracle Cloud account

1. Go to **https://www.oracle.com/cloud/free/** and tap **Start for free**.
2. Choose your country and enter your name and email. Open the email from Oracle and tap the
   link to verify it.
3. Choose a password and a **Cloud Account Name** (for example `nubify`). Write both down.
4. Choose your **Home Region**. **This can't be changed later.** Pick one close to Egypt, for
   example *Saudi Arabia West (Jeddah)*, *UAE East (Dubai)* or *France South (Marseille)*.
5. Enter your address and verify your phone number.
6. Add a debit or credit card. Oracle uses it to check you're a real person (it may hold a small
   amount and release it). Keep the **Always Free** plan; don't upgrade now.
7. Wait for the email saying **your account is ready** (it can take minutes to hours).
8. Sign in at **https://cloud.oracle.com** with your Cloud Account Name, email and password.

## Step 2 — Create the server (a "virtual machine")

1. In the Oracle console: **☰ menu → Compute → Instances → Create instance**.
2. **Name:** `nubify-live`.
3. **Image:** click *Change image* and choose **Canonical Ubuntu 24.04** (or 22.04).
4. **Shape:** click *Change shape* → **Ampere** → **VM.Standard.A1.Flex**. Choose
   **2 OCPUs and 12 GB memory** (look for the "Always Free-eligible" label).
   - If Oracle says **"Out of capacity"**, try another *Availability domain* in the same screen,
     or try again later. This is common and not your mistake.
5. **Networking:** keep the default new network and make sure **Assign a public IPv4 address**
   is on.
6. **SSH keys:** choose **Generate a key pair for me**, then **Download private key** and
   **Download public key**. Keep the private key safe (for example `C:\Users\<you>\.ssh\nubify-live.key`).
   Without it you can't get into the server.
7. Tap **Create**. After a minute the status is **Running**. Copy the **Public IP address**
   (for example `141.147.10.20`).

## Step 3 — Open the doors (ports)

Audio needs some network ports open. They have to be opened in **two** places.

**A. Oracle's Security List** (the cloud firewall):

1. On the instance page, open your **Subnet** link, then **Security Lists → Default Security List**.
2. Tap **Add Ingress Rules** and add each rule below with Source CIDR **0.0.0.0/0**:
   - TCP, destination port **80** (getting the HTTPS certificate)
   - TCP, destination port **443** (the app's secure connection)
   - TCP, destination port **7881** (audio fallback over TCP)
   - UDP, destination port **3478** (TURN relay)
   - UDP, destination port range **50000-60000** (the audio itself)

**B. Ubuntu's own firewall** (after Step 5, once you're connected). Oracle's Ubuntu blocks
almost everything by default, so run these one at a time:

```bash
sudo iptables -I INPUT 6 -p tcp -m multiport --dports 80,443,7881 -j ACCEPT
sudo iptables -I INPUT 6 -p udp --dport 3478 -j ACCEPT
sudo iptables -I INPUT 6 -p udp --dport 50000:60000 -j ACCEPT
sudo netfilter-persistent save
```

The last command keeps the rules after a restart.

## Step 4 — A free web address (DuckDNS)

1. Go to **https://www.duckdns.org** and sign in (Google or GitHub).
2. Type a name (for example `nubify-live`) and tap **add domain**.
3. In **current ip**, paste your server's public IP and tap **update ip**.
4. Your address is now `nubify-live.duckdns.org`.

## Step 5 — Connect to the server from your PC

Open **PowerShell** on your PC and run this (use your own key path and IP):

```powershell
ssh -i C:\Users\<you>\.ssh\nubify-live.key ubuntu@141.147.10.20
```

Type `yes` the first time. You're now "inside" the server, and every command from here runs
there. Now go back and do **Step 3 B**.

## Step 6 — Install Docker (it runs LiveKit and Caddy)

```bash
sudo apt update
sudo apt install -y docker.io docker-compose-v2
```

## Step 7 — Make your LiveKit keys

```bash
sudo docker run --rm livekit/livekit-server generate-keys
```

It prints an **API Key** and an **API Secret**. Copy both somewhere safe; you'll need them in
Steps 8 and 9.
- **Never put the secret inside the Flutter app,** and never share it.
- It only ever goes in two places: `livekit.yaml` on the server, and Firebase's secret store.

## Step 8 — Put the LiveKit files on the server

On the server:

```bash
mkdir -p ~/livekit && cd ~/livekit
nano docker-compose.yaml
```

Paste the contents of this folder's `docker-compose.yaml`, then save (`Ctrl+O`, Enter, `Ctrl+X`).
Do the same for:

- `nano Caddyfile`: paste `Caddyfile.example` and change the name to your DuckDNS name.
- `nano livekit.yaml`: paste `livekit.yaml.example` and fill in:
  - your API key and secret (in `keys:` and `webhook: api_key`)
  - leave the webhook URL for now; you'll fill it in Step 10.

Lock the config file so only you can read it, then start everything:

```bash
chmod 600 livekit.yaml
sudo docker compose up -d
```

**Check it works:** on your PC, open `https://nubify-live.duckdns.org` in a browser. It should
show **OK**. If it doesn't, wait a minute (Caddy is getting the certificate), then see
*Troubleshooting* at the end of this guide.

## Step 9 — Give Firebase the keys (on your PC)

In the Nubify project folder, run these one at a time. Each one asks you to paste a value; type
it yourself, and nobody else sees it:

```powershell
firebase functions:secrets:set LIVEKIT_API_KEY
```

```powershell
firebase functions:secrets:set LIVEKIT_API_SECRET
```

Then open `functions/.env` and add these two lines (your own DuckDNS name):

```
LIVEKIT_URL=wss://nubify-live.duckdns.org
NUBIFY_WITH_LIVE_SPACES=1
```

Then tell Claude **"deploy Live Spaces"**. It deploys `huddleCreate`, `huddleJoin`,
`huddleAction`, `huddleAllowance`, `huddleWebhook`, `huddleServerHealth` and the updated
`nubifyGameSweep`.

## Step 10 — Connect LiveKit's "webhook" and the health report

1. **Webhook:** the deploy output shows a URL for `huddleWebhook`. Put it in `livekit.yaml`
   under `webhook: urls:`, then restart LiveKit:

   ```bash
   cd ~/livekit && sudo docker compose restart livekit
   ```

2. **Health report:** copy `health_report.py` to the server. In PowerShell on your PC:

   ```powershell
   scp -i C:\Users\<you>\.ssh\nubify-live.key livekit\health_report.py ubuntu@141.147.10.20:/home/ubuntu/livekit/
   ```

   Then on the server, create its settings file, using the `huddleServerHealth` URL from the
   deploy output and your API secret:

   ```bash
   sudo nano /etc/nubify-health.env
   ```

   ```
   HEALTH_URL=https://...huddleServerHealth...
   LIVEKIT_API_SECRET=your-api-secret
   ```

   ```bash
   sudo chmod 600 /etc/nubify-health.env
   sudo python3 /home/ubuntu/livekit/health_report.py && echo sent
   ```

   If it prints `sent`, make it run every minute:

   ```bash
   (sudo crontab -l 2>/dev/null; echo "* * * * * /usr/bin/python3 /home/ubuntu/livekit/health_report.py") | sudo crontab -
   ```

   The admin dashboard → **Live Spaces** → *Server health* now shows CPU, RAM, network,
   uptime, rooms and participants.

## Step 11 — Test it, then measure what your server can carry

**With real phones:**

| # | Test | What should happen |
|---|---|---|
| 1-2 | Start 3 rooms in one day, then a 4th | The 4th says "daily limit of 3 rooms" |
| 3-4 | End or delete a room, then try again | Still no room back |
| 5 | Two people start a room at the same moment while one slot is free | Only one succeeds |
| 6-7 | Bring 7 people on stage, then approve an 8th | "The stage is full (7 speakers)…" |
| 10 | Leave a room running | It ends at 60 minutes, with a warning at 55 |
| 11 | Everyone leaves | The room closes after 5 minutes |
| 12 | Host's phone goes offline while others stay | The room continues; after 3 minutes a co-host or speaker takes over |
| 13 | A speaker turns on airplane mode | They disappear from the stage within about a minute |
| 14-15 | Start a 3rd room while 2 are live | "The Live Spaces server is currently busy…" |
| 16 | `sudo reboot` the server during a room | People reconnect; a room that can't recover closes on its own |
| 17 | A listener tries to talk | Their mic can't send anything (LiveKit refuses it) |
| 18 | Turn Wi-Fi off and on during a room | "Reconnecting…", then back in |

**Load test (8-9: 100 listeners, 108th person)** with LiveKit's free command-line tool, run
from your PC rather than the server:

1. Install it:

   ```powershell
   winget install LiveKit.LiveKitCLI
   ```

2. Create a test room (rooms aren't created automatically):

   ```powershell
   lk room create --url https://nubify-live.duckdns.org --api-key <KEY> --api-secret <SECRET> loadtest
   ```

3. Simulate 7 speakers and 100 listeners for 5 minutes:

   ```powershell
   lk load-test --url wss://nubify-live.duckdns.org --api-key <KEY> --api-secret <SECRET> --room loadtest --audio-publishers 7 --subscribers 100 --duration 5m
   ```

While it runs, watch:
- **The admin dashboard:** CPU, RAM, network out.
- **The server**, with `htop`. Install it first with `sudo apt install -y htop`.
- **Your own phone:** join a real room and listen for broken sound.

Start small (1 speaker and 20 listeners), then go up step by step. Write down where CPU passes
about 70% or the sound starts breaking. Only then raise `maxActiveRooms` in
`platformConfig/liveSpaces`.

**Why speakers matter but aren't the whole story:**
- LiveKit is an **SFU**: it forwards each speaker's audio to every listener without mixing it
  (mixing everything on the server would use far more CPU).
- Outgoing traffic is roughly: speakers talking at once × listeners × about 24 kbps.
  For example, 1 speaker × 106 listeners ≈ 2.5 Mbps.
- CPU and RAM also grow with the number of connections, encryption and reconnects, so fewer
  speakers alone does not guarantee low RAM. That's why you measure.

## Troubleshooting

- **`https://…duckdns.org` doesn't show OK:**
  - Check that ports 80 and 443 are open in **both** Step 3 A and B.
  - Check that the DuckDNS IP is the server's IP.
  - Run `sudo docker compose logs caddy` to see what Caddy says.
- **The app connects but there's no sound:** UDP 50000-60000 isn't open (Step 3, both A and B).
- **Some university Wi-Fi blocks the audio:** TCP 7881 and TURN 3478 help. A few very strict
  networks also need TURN over TLS on port 443, which needs a second DuckDNS name; ask Claude
  when you get there.
- **See LiveKit's logs:** `sudo docker compose logs --tail 100 livekit`.
