# Privacy policy

Last updated 2026-12-20. The rules for using the server are in [TERMS.md](TERMS.md).

This covers the official SPPPD online server at `spppd.xyz`, and the
website at the same address, both run by vanillaiice. If you play through a server
someone else runs, they decide what it keeps, and this policy doesn't apply to it.

Questions, or a request to see or delete what's held about you:
**vanillaiice1@proton.me**

## In short

- Racing offline sends nothing anywhere, and neither does the browser version, unless
  you turn on SHARE RACE LOGS (below). Your settings, records and tracks stay on
  your device.
- When it starts, the downloaded game asks spppd.xyz for the newest version number
  and the supporters' boards along the fences. Those are plain downloads that send
  nothing about you.
- Online, the server sees your IP address, because it can't send you anything without
  it. Other drivers never see it.
- A driver name is optional. Pick one and the server keeps the name, a key for each
  device you race on and a recovery key, and nothing else: no email, password, device
  ID or IP address with it. There are no ad networks or third-party trackers.
- The server counts players for statistics, but stores a keyed hash of each IP
  address, never the address itself, and deletes the hashes after 30 days.
- Send in a track and the server keeps the track, the name and email you gave with
  it, if any, and when it came. Not your IP address. The email is never shown.
- With a driver name, your best clean time-trial laps go on the public lap boards,
  with your name, car, setup and ghost. SEND MY LAPS on PROFILE turns it off.
- Race ranked and your rating and ranked results are public, under your driver name.
- SHARE RACE LOGS (SETTINGS, MORE) is off unless you turn it on. Then the game sends
  how you drove your offline races, with no name or account, to teach the bots.
- The website counts visits, downloads and browser plays with Umami, on the operator's own server.
  It sets no cookies and can't follow you to other sites.

## What the server handles

| What | Why | Kept |
| --- | --- | --- |
| Your IP address and port | To pass your packets to the others in your room, and theirs to you | While you're connected. Rooms of games that can get back into a race are also written to the server's disk every 2 seconds, so a server restart doesn't end your race, and are read back only within 35 seconds |
| Game packets: your car, paint, position, inputs, and the track if you host | To pass them to the others in your room | Not at all. The server passes them on without reading them, except in a ranked race (below) |
| The room code | To put you in the right room | Until the room empties, kept like your address |
| A random token for your seat, which only your game is told | To let you back into your seat if your connection drops, or the server restarts | Until you leave the room, kept like your address |
| A cookie worked out from your IP address and port, which only your game is told | To check that packets asking for a seat really come from your address | Not at all. It's worked out again when it's checked |
| Log lines: host, join, quick match, leave, away, back, voted out and time-out events, with IP address, port and room code. A new driver, and a driver signing in on another device, with the name, number, IP address and port | To run the server, fix problems and deal with abuse | In the server's log, about 10 MB of it, until newer lines overwrite them or the server is updated, whichever comes first |
| Recent activity on the admin dashboard: the same events, plus refused connections | Same as the log | The last 200 events, on the server's disk so they outlast a restart, and none older than 7 days |
| An IP address voted out of a quick match, and the addresses of the drivers who voted | To stop that address looking for a race for a while, and to keep it out of the voters' races | In memory only, never on disk: up to an hour for the wait, 30 minutes for keeping you apart, and the count of times that day until the day (UTC) is over. A restart forgets them |
| A banned IP address, when it was banned, and which admin banned it | To keep out someone who abused the server | Until the ban is lifted |
| If you pick one: your driver name and number, the day you made it, the day you last raced with it, when you last renamed it, and whether it's banned | To show your name to the others in every room you race in | Until you delete the driver |
| For each device signed in as that driver: a random key your game made, the kind of device it said it was ("Android", "Linux"), and the days it was added and last used | To check it's really you when you take a seat. Your game proves it holds the key without sending it again | Until you sign that device out, delete the driver, or sign in on more than 10 devices, when the one used least recently is dropped |
| Your driver's recovery key | To sign another device in when you type the recovery code | Until you delete the driver |

### Tracks

Tracks sent in on [spppd.xyz/tracks](https://spppd.xyz/tracks/), or from the game's
track editor with SEND ONLINE, go to the same server, over HTTPS.

| What | Why | Kept |
| --- | --- | --- |
| The track, its title and scenery, the name you typed (optional), and when it was sent in | To check it, then show it on the tracks page for anyone to copy | Until it's rejected or deleted. A deleted track is gone from the backups within 7 days |
| Your email, if you give one | So the operator can write to you about your track, with feedback or questions. Only the operator sees it, on the admin dashboard. It's never shown on the site, in the track or to other players, and never used for anything else | Until the track is rejected or deleted, then gone from the backups within 7 days. Ask and it's deleted sooner |
| Your IP address | To stop one address sending more than 5 tracks an hour | In memory only, never on disk, for an hour. A restart forgets it |
| Which admin approved or hid it, and when | To run the page | As long as the track |

The game's TRACKS ONLINE screen reads the same list the page shows, from
spppd.xyz over HTTPS (or from the server you set in SETTINGS), only when you open it. It sends nothing but the game's version;
the proxy logs the request like any page. First the game asks the server, in one small
UDP packet, where its track list is; the server answers and keeps nothing. The name
and email you type for SEND ONLINE are kept in the game's settings on your device, so
you needn't type them again.

A line on the admin dashboard and in the log says a track came in, with its title and
name, but no IP address or email. The proxy in front of the website logs the request, as it does
every page (see below).

### Lap boards

With a driver name and SEND MY LAPS on (PROFILE, on unless you turn it off), the game
sends your best clean time-trial lap with each car on each built-in track to the same
server, over HTTPS. The boards are public, on [spppd.xyz/laps](https://spppd.xyz/laps/)
and in the game.

| What | Why | Kept |
| --- | --- | --- |
| Your driver number, the track, car, handling, gearbox, game version, lap time, when you drove it, and its ghost (where your car was, 15 times a second) | To put the lap on the board under your driver's name, and let others race its ghost | Until you beat it with that car on that track, it's deleted, or you delete the driver. Then gone from the backups within 7 days |
| Your IP address | To stop one address sending more than 60 laps an hour | In memory only, never on disk, for an hour. A restart forgets it |

Reading a board or a ghost sends nothing but the game's version, like TRACKS ONLINE.
The proxy logs the request like any page.

### Shared race logs

SHARE RACE LOGS (SETTINGS, MORE) is off unless you turn it on. When it's on, each
offline race on a built-in track that runs 30 seconds or more is logged on your
device, then sent between races to the same server, over HTTPS, to train the
computer drivers to drive more like people. Online races, freestyle and city maps are
never logged for sending, and the browser version can't send any. Turning it off
deletes the logs still waiting on your device. The logs aren't public: only the
operator reads them, to train the bots.

| What | Why | Kept |
| --- | --- | --- |
| The race log: your steering, throttle, brakes and other buttons, where your car went and how fast, 30 times a second, where the other cars were, laps, crashes and finishes, the track, cars, handling mode and your game's driving settings (gearbox, touch, pad or keys, camera), the game's version and system (like "Android"), and when it started | To teach the bots how people drive | Until the space set aside for logs (5 GB) fills, then the oldest go first. They aren't in the backups |
| A random ID your game made for itself (racelogs/install-id in its save folder) | To tell one player's logs from another's, so the bots learn from many people rather than a few | As long as the logs |
| Your IP address | To stop one address sending more than 30 logs an hour | In memory only, never on disk, for an hour. A restart forgets it |

No driver name, account, device ID or email is sent with a log. To have your logs
deleted, write with the ID from that file.

### Ranked races

RANKED needs a driver name. In a ranked race, and only there, the server reads your
car, handling and gearbox, and how far you've driven against the race clock, to check
the driving is possible and to place you. It keeps none of the packets. Once the race
is decided it keeps:

| What | Why | Kept |
| --- | --- | --- |
| Your driver number, rating, ranked races, wins and podiums, and the day of your last ranked race | For the rankings and your driver page, both public, and to match you with drivers near your rating | Until you delete the driver |
| Each ranked race: when, the track and laps, and for each driver the car, handling, gearbox, place, finish time, rating before and after, and the reason if the server flagged the driving | To show your results on your page, and so the operator can look into a flag | The race stays. Delete your driver and your results stay without your name or number, as "DELETED" in others' results |
| Two drivers who raced each other in the last day | So the same pair counts less after three races a day | In memory only, never on disk, for a day |

The rankings and driver pages are read like the lap boards: the game sends nothing but
its version, only when you open RANKINGS or PROFILE.

### Supporters' boards

Buy a board on [spppd.xyz/support](https://spppd.xyz/support/) and the operator adds it
on the dashboard, once it's paid for:

| What | Why | Kept |
| --- | --- | --- |
| The board's text and colours, where it goes, and its last day | To show it in the game. These are public: the game and the support page read them | Until the operator deletes it, after it ends. Then gone from the backups within 7 days |
| A note: your name, how you paid and how to reach you | To ask you before your month is over whether you'd like another. Only the operator sees it, on the admin dashboard | As long as the board. Ask and it's deleted sooner |

Paying goes through PayPal or your bank, under their own privacy policies; the
operator keeps their records of the payment as the law asks.

At start, the downloaded game reads the boards and the newest version number from
spppd.xyz, and keeps the boards on your device for when it's offline. It sends
nothing but the game's version, as TRACKS ONLINE does, and the proxy logs the request
like any page. The browser version asks for neither.

### Drivers

Your IP address is never stored with your driver. The server knows which address
holds which seat only while you're connected, as it does without a driver, and only
the sign-up and sign-in lines in the log put a name next to an address.

Each key crosses the network once, when your game makes it. The server has to keep
the keys to check your game's proofs, so if its database or a backup leaked, someone
could race under your name. Nothing else is in it: no email, no password you use
anywhere else.

DELETE DRIVER on the PROFILE screen deletes your driver, all its keys and its laps from
the server at once, and frees the name. The backups lose it within 7 days. SIGN OUT OF
THIS DEVICE deletes only that device's key.

The status page shows how many drivers are online and races running. Those are
counts, and say nothing about anyone.

Only the operator can see the log and the dashboard. The dashboard isn't reachable
from the internet, and it needs an admin login.

The server's database (bans, drivers and their keys, tracks, laps, ranked results, supporters' boards, admin logins and the
statistics below) is backed up
to rented storage, so it survives the server failing. The backup holds copies from
the last 7 days, so anything deleted from the server is gone from the backup 7 days
later. The key that IP hashes are made with isn't backed up, and nor are the rooms
and the dashboard's recent activity.

## Statistics

The official server runs with statistics turned on. It keeps:

- **Unique players:** for each day (UTC), a keyed hash (HMAC-SHA-256) of every IP
  address that hosted or joined a room. The key is random, made on the server, and
  never leaves it, so a hash can't be turned back into an address by trying every
  address. Hashes are deleted after 30 days. What stays is how many different
  addresses played that day.
- **Daily totals:** rooms hosted, joins, races started, drivers in them, refused
  connections, seats taken back after a lost connection, quick match races, new
  drivers, the most players at once, and traffic in and out.
- **Races:** when each room started racing and when it emptied, how many drivers it
  had, the game's protocol version, and whether it was a quick match. No addresses,
  room codes or names.

The totals are kept with no time limit, because nothing in them points to anyone.
They're used only to see how much the game is played and to plan the server. They're
not sold or shared, and not combined with anything else.

Anyone running their own server has statistics off unless they turn them on with
`-analytics`.

## The website

The website sets no cookies of its own. The home page shows the trailer in YouTube's
player, from YouTube's privacy-enhanced domain (youtube-nocookie.com), and it loads with the
page: YouTube sees your visit to that page, and Google's
[privacy policy](https://policies.google.com/privacy) covers what it collects. Nothing else on
the website loads from anyone else's servers.

Visits are counted with [Umami](https://umami.is), running on the operator's own
server at `stats.hblabs.xyz`. For each page you open, each download you start and each
time the browser version finishes loading, it records the page, the site that sent you,
your browser, operating system, device type, screen size, language and country. It works out the country from your IP address and
doesn't store the address. It groups one visit's pages under an ID made from a hash of
your IP address and browser that changes every month, so it can't follow you from one
month to the next, or to other sites. The counts are kept with no time limit, and used
only to see how much the game is looked at, played and downloaded.

The proxy in front of the website, which also serves the operator's other sites, logs
each request with your IP address, the page and your browser, to run the server and
deal with abuse. That log stays on the server.

The browser version at `/play/` is the same game, run in your browser. It keeps your
settings, records and tracks in your browser's own storage for this site, on your
device; clearing the site's data deletes them. It sends nothing while you play.

The downloads come from the game's releases on GitHub, so GitHub sees your IP address
when you download, under the [GitHub Privacy Statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).

## Why this is allowed

Under the GDPR, the server relies on legitimate interests: running an online game
needs your IP address, and keeping it safe needs logs and bans. The statistics are
kept as small as they can be and hashed, for the same interest in keeping the service
running. The website's visit counts rely on the same interest: knowing whether anyone
uses the game, without cookies or tracking you elsewhere.

A driver is different: it's kept because you asked for one, to give you what you
asked for, a name the others see. You can delete it whenever you like.

## Your rights

You can ask what's held about you, and ask for it to be corrected or deleted. For
your driver, give its name or number, or delete it yourself on the PROFILE screen.
For anything else, include your IP address and roughly when you played, so it can be
found, because nothing else ties it to you. A hash can only be matched by computing it again from your address on
the server. You can also complain to your data protection authority.

## Where it's stored

On one server rented from a hosting provider, which stores it for the operator and
does nothing else with it. It's never sent anywhere else.

## Changes

Changes are made in this file, with the date at the top. Big changes are also noted in
the game's [changelog](CHANGELOG.md).
