# How to: online play and the relay

[ARCHITECTURE.md, section 16](../../ARCHITECTURE.md#16-online-play) has every packet and rule.
A packet field and a status field are in [recipes](recipes.md).

| File | What it's for |
| --- | --- |
| `src/network_manager.lua` | The game's side: packets, rooms, the shared clock |
| `src/sim/remote_driver.lua` | Drives a rival's car from its packets |
| `src/account.lua`, `laps.lua`, `rankings.lua` | Drivers, lap boards, rankings |
| `server/main.go` | The relay: seats, rooms, limits |
| `server/match.go`, `ranked.go` | Quick matches, ranked races |
| `server/store.go`, `temp.go` | What's kept on disk |
| `server/status.go` | The public HTTP pages, each in a file of its own (`laps.go`, `tracks.go`) |
| `server/dashboard.go`, `dashboard.html` | The operator's page |

## How it fits together

Each game drives its own car and sends where it is 20 times a second. The relay passes packets on
to the room, and doesn't read them. So the relay can't tell who's winning, and most features are
in the game, not the server.

- Text, `|` between fields, sent over UDP. Packets get lost, doubled and swapped.
- **Nothing waits for an answer.** Whatever matters is sent again and again until the other
  side's packets show it arrived.
- `event|...` is for the relay itself. It's never passed on, so a player can't fake one.
- The relay writes the sender's seat on the front, so nobody can pose as somebody else.
- One player, the leader, decides the track, the laps and the start.

## Run it all on your computer

    make server
    ./dist/relay -addr 127.0.0.1:8080 -status 127.0.0.1:8081 -dashboard 127.0.0.1:9090 \
      -laps -ranked -tracks -db "" -temp-db ""

`-db ""` keeps everything in memory. Then:

1. Start two copies of the game with a save folder each, so they don't share a driver:
   `XDG_DATA_HOME=/tmp/a make run`, and `/tmp/b` in another terminal.
2. In both, SETTINGS, MORE, SERVER: `127.0.0.1:8080`.
3. HOST A ROOM in one, JOIN in the other.
4. `http://127.0.0.1:9090` is the dashboard, open to this computer only.
5. `curl 127.0.0.1:8081/api/status`

**Never test against the official relay.** Your rooms land in its numbers as if people had
played.

## Tests

| Command | What it does |
| --- | --- |
| `make test-server` | The relay's own tests |
| `cd server && go test -run Notice .` | Only those with that in the name |
| `./bin/love12 . --test network` | The game's packets, no relay |
| `./bin/love12 . --test "rivals over"` | How near rivals are to where they really are, on a simulated bad connection. No relay |
| `make test-online` | Games racing through a real relay here, some on a slow, uneven line that loses 15% of packets |
| `make test-online-visual` | The real menus, hosting and joining |
| `make bench-server BASE=master` | Your relay against master's, under load |

A relay test has no network. `setup()` gives a relay, a list of what it sent and a clock you
move by hand:

```go
relay, sent, _ := setup()
pair(relay)                                       // two players in a room
relay.Handle([]byte("event|lock|"), addr(1))      // as if player 1 sent it
if got := last(sent); ...                         // what the relay sent last
```

## Something new between games

Use this when the relay needn't know: horns, votes, looks.

1. Write a `network.packX` and `network.unpackX` pair, next to the others.
2. Send it from `network.update`, repeated until the other side shows it has it.
3. Read it in the `if kind == "sync" then ... elseif` chain.
4. Check everything you unpack, as the others do. It comes from a stranger: a huge number, a
   letter for a number, or 2 kB of nonsense must do nothing.
5. An old game ignores a kind it doesn't know. If a race would go wrong for someone without it,
   raise `network.FEATURES`, and check `network.roomFeatures()`, the level everyone in the room
   has, before using it.
6. Test it with bad input, then `make test-online`.

## Something new on the relay

A line of news, kept through a restart and served at `/api/notice`.

1. The table, in `schema` in `server/store.go`:

   ```sql
   CREATE TABLE IF NOT EXISTS notice (
     id INTEGER PRIMARY KEY,
     text TEXT NOT NULL);
   ```

   A new table is made on the next start. A new **column** on an old table needs a line in
   `migrate` as well, or existing servers never get it.
2. Reading and writing it, in a file of its own, `server/notice.go`:

   ```go
   // Notice is the line as stored, or "" for none.
   func (s *Store) Notice() (string, error) {
   	var text string
   	err := s.db.QueryRow(`SELECT text FROM notice WHERE id = 1`).Scan(&text)
   	if errors.Is(err, sql.ErrNoRows) {
   		return "", nil
   	}
   	return text, err
   }

   func (s *Store) SetNotice(text string) error {
   	_, err := s.db.Exec(`INSERT INTO notice (id, text) VALUES (1, ?)
   		ON CONFLICT (id) DO UPDATE SET text = excluded.text`, text)
   	return err
   }
   ```

   Always `?` for values. Never put text into the SQL yourself.
3. A small server that keeps it in memory, so a visitor never costs a query:

   ```go
   type NoticeServer struct {
   	store *Store
   	mu    sync.Mutex
   	text  string
   }

   func NewNoticeServer(store *Store) (*NoticeServer, error) {
   	text, err := store.Notice()
   	return &NoticeServer{store: store, text: text}, err
   }

   func (n *NoticeServer) handle(mux *http.ServeMux) {
   	mux.HandleFunc("GET /api/notice", func(w http.ResponseWriter, r *http.Request) {
   		n.mu.Lock()
   		text := n.text
   		n.mu.Unlock()
   		w.Header().Set("Content-Type", "application/json")
   		w.Header().Set("X-Content-Type-Options", "nosniff")
   		w.Header().Set("Cache-Control", "public, max-age=60")
   		json.NewEncoder(w).Encode(map[string]string{"text": text})
   	})
   }
   ```

   And a `Set` that checks the length, saves, then changes `text` under the lock.
4. A field on `Relay` in `main.go`, `notices *NoticeServer`, and in `newStatusPage`:
   `if relay.notices != nil { relay.notices.handle(mux) }`.
5. A flag in `main()`, `-notice`, off by default, that makes it.
6. A test that writes it, closes the store, opens it again and reads it. `t.TempDir()` gives a
   folder for the file.
7. `make test-server`.
8. On the official server, Caddy passes on only the paths it knows. Add the new one to
   `site/Caddyfile`, and deploy the site too.

A change from the dashboard is the same, plus a route in `dashboard.go` through `d.action` or
`d.authed`, so only somebody logged in reaches it, and a form in `dashboard.html`.

**One rule matters most:** nothing slow while holding `relay.mu`. No disk, no network, no big
loop. Every packet of every race waits for that lock.

## Watch real packets

    sudo tcpdump -i lo -A -n udp port 8080

It's all readable text. Or print in `network.update` as they arrive, one kind at a time: `sync`
comes 20 times a second from everyone.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| Can't join | Different `PROTOCOL`, or the room has started. The dashboard's activity says |
| Rivals jump about | Lost or late packets, or a clock that isn't shared yet |
| Rivals are all a little behind or ahead | The `clock` in `sync`, or the shared clock here: `travel` in the peer's state is how long its packet took |
| It works here and not over the internet | You waited for one packet instead of repeating it. `make test-online` loses 15% on purpose. To put a client on a bad line in a test, `badLine(client, loss)` |
| "database is locked" | Two relays on one file |
| A test hangs | Something takes `mu` twice. Go's locks can't be taken again by their holder |
| Tests pass and the race detector fails | Shared data read without the lock. It's a real bug |
