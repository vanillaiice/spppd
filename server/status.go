package main

// The public status, for the website's status page: whether the relay is up and
// how busy it is. -status serves it as JSON at /api/status. It holds counts only,
// nothing that points to anyone.

import (
	"encoding/json"
	"net/http"
)

// Status is what the page shows. If the relay answers at all, it's up.
// The server's own bots (isBot) count apart, as bots: players and looking are
// people only.
type Status struct {
	Up      bool `json:"up"`
	Players int  `json:"players"`
	Races   int  `json:"races"`   // rooms that are racing
	Looking int  `json:"looking"` // people in quick matches that haven't started
	Bots    int  `json:"bots"`    // the server's bots on it, racing or looking
}

func (r *Relay) Status() Status {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := Status{Up: true, Players: r.people()}
	out.Bots = len(r.clients) - out.Players
	for _, room := range r.rooms {
		if room.Locked {
			out.Races++
		} else if room.Kind != "" {
			for _, member := range room.members() {
				if !r.isBot(member.Account) {
					out.Looking++
				}
			}
		}
	}
	return out
}

// newStatusPage serves /api/status, /api/tracks when tracks isn't nil, /api/laps
// when laps isn't, and /api/boards when boards isn't.
func newStatusPage(relay *Relay, tracks *TrackServer, laps *LapServer, ranked *RankedServer, boards *BoardServer) http.Handler {
	mux := http.NewServeMux()
	if boards != nil {
		boards.handle(mux)
	}
	if ranked != nil {
		ranked.handle(mux)
	}
	if tracks != nil {
		tracks.handle(mux)
	}
	if laps != nil {
		laps.handle(mux)
	}
	if relay.raceLogs != nil {
		relay.raceLogs.handle(mux)
	}
	mux.HandleFunc("/api/status", func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("Content-Type", "application/json")
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Cache-Control", "public, max-age=5")
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			h.Set("Allow", "GET, HEAD")
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		_ = json.NewEncoder(w).Encode(relay.Status())
	})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		mux.ServeHTTP(w, r)
	})
}
