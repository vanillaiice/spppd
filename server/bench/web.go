package main

import (
	"bytes"
	"compress/zlib"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"math/rand/v2"
	"net/http"
	"slices"
	"sync"
	"time"
)

// tally is how long each answer took, in ms.
type tally struct {
	mu   sync.Mutex
	took []float64
}

func (t *tally) add(d time.Duration) {
	t.mu.Lock()
	t.took = append(t.took, float64(d.Microseconds())/1000)
	t.mu.Unlock()
}

func (t *tally) at(q float64) float64 {
	if len(t.took) == 0 {
		return 0
	}
	slices.Sort(t.took)
	return t.took[int(q*float64(len(t.took)-1))]
}

// browse loads the relay's public pages one after another, until stop.
func browse(web string, turn int, stop <-chan struct{}, out *tally) {
	client := &http.Client{Transport: &http.Transport{}, Timeout: 10 * time.Second}
	defer client.CloseIdleConnections()
	pages := []string{"/api/status", "/api/laps", "/api/rankings", "/api/status", "/api/laps/mirage", "/api/boards"}
	for ; ; turn++ {
		select {
		case <-stop:
			return
		default:
		}
		began := time.Now()
		resp, err := client.Get(web + pages[turn%len(pages)])
		if err != nil {
			continue
		}
		_, _ = io.Copy(io.Discard, resp.Body)
		resp.Body.Close()
		if resp.StatusCode == http.StatusOK {
			out.add(time.Since(began))
		}
	}
}

// raceLog is a log as the game writes one (src/race_log.lua): frames of zlib that
// make lines of text. Seeded, so both relays get the same ones. A hostile one is
// small on the wire and nearly the 64 MB the relay allows once unpacked.
func raceLog(car string, seed uint64, hostile bool) []byte {
	var out bytes.Buffer
	frame := func(text []byte) {
		var packed bytes.Buffer
		w := zlib.NewWriter(&packed)
		_, _ = w.Write(text)
		_ = w.Close()
		_ = binary.Write(&out, binary.LittleEndian, uint32(packed.Len()))
		out.Write(packed.Bytes())
	}
	header, _ := json.Marshal(map[string]any{
		"format": 1, "profile": "lite", "shared": true, "game": "5.3.2", "mode": "race", "seed": seed,
		"track":  map[string]any{"name": "mirage", "builtin": true, "hash": "daefb8b0870c2498"},
		"people": []map[string]string{{"car": car, "tier": "arcade"}},
	})
	frame([]byte("#SPPPDLOG 1\nH " + string(header) + "\n"))
	if hostile {
		line := []byte("F 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n")
		chunk := bytes.Repeat(line, (6<<20)/len(line))
		for range 10 {
			frame(chunk)
		}
	} else {
		// Three minutes at 20 lines a second for four cars, a frame a second.
		rng := rand.New(rand.NewPCG(seed, 1))
		for second := range 180 {
			var text []byte
			for tick := range 20 {
				for car := range 4 {
					text = fmt.Appendf(text, "F %d %d %.1f %.1f %.3f %.1f %.1f %.2f %d\n", second*20+tick, car,
						rng.Float64()*9000, rng.Float64()*9000, rng.Float64()*6, rng.Float64()*900, rng.Float64()*900, rng.Float64(), rng.IntN(7000))
				}
			}
			frame(text)
		}
	}
	frame([]byte(`E 3600 end {"t":180.5}` + "\n"))
	return out.Bytes()
}

// share sends race logs one after another, in parts as the game does, until stop.
func share(web string, who int, hostile bool, stop <-chan struct{}, out *tally) {
	const part = 48 << 10
	client := &http.Client{Transport: &http.Transport{}, Timeout: 30 * time.Second}
	defer client.CloseIdleConnections()
	car := firstCar(client, web)
	for n := 0; ; n++ {
		body := raceLog(car, uint64(who)<<32|uint64(n), hostile)
		sum := sha256.Sum256(body)
		parts := (len(body) + part - 1) / part
		began := time.Now()
		for i := range parts {
			select {
			case <-stop:
				return
			default:
			}
			piece := body[i*part : min((i+1)*part, len(body))]
			req, _ := http.NewRequest("POST", fmt.Sprintf("%s/api/racelogs?upload=%s&part=%d&parts=%d", web,
				hex.EncodeToString(sum[:16]), i+1, parts), bytes.NewReader(piece))
			// From someone else each time, as Caddy would say: the relay takes 30 an hour from one.
			req.Header.Set("X-Real-IP", fmt.Sprintf("10.%d.%d.%d", who, n>>8&255, n&255))
			resp, err := client.Do(req)
			if err != nil {
				break
			}
			_, _ = io.Copy(io.Discard, resp.Body)
			resp.Body.Close()
			if resp.StatusCode == http.StatusCreated {
				out.add(time.Since(began))
			}
		}
	}
}

func firstCar(client *http.Client, web string) string {
	resp, err := client.Get(web + "/api/laps")
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	var list struct {
		Cars []struct {
			ID string `json:"id"`
		} `json:"cars"`
	}
	if json.NewDecoder(resp.Body).Decode(&list) != nil || len(list.Cars) == 0 {
		return ""
	}
	return list.Cars[0].ID
}
