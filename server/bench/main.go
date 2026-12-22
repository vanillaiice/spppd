// The relay's bench: it starts a real relay binary with the flags the official
// one runs with, puts drivers on it that talk as the game does, and measures what
// they'd notice (how late the others' cars arrive, and how many updates never do)
// and what the server pays for it (CPU, memory, disk).
//
// With -base it runs a second relay through the same load, turn about, and shows
// the two side by side. `make bench-server` runs it, `make bench-server BASE=master`
// compares the working tree with a git ref. It never leaves this machine.
//
// Linux only: every driver has an address of its own in 127.0.0.0/8, and the
// relay's costs come from /proc.
package main

import (
	"flag"
	"fmt"
	"log"
	"os"
	"regexp"
	"sort"
	"strings"
	"time"
)

// result is one run of one scenario, by metric.
type result map[string]float64

// metric is a line of the report. Lower is better unless high is set.
type metric struct {
	key, label, unit string
	high             bool
}

var metrics = []metric{
	{"delivered", "updates delivered", "%", true},
	{"p50", "latency, median", "ms", false},
	{"p99", "latency, 99th", "ms", false},
	{"max", "latency, worst", "ms", false},
	{"cpu", "relay CPU", "% of a core", false},
	{"cpuPacket", "CPU per packet in", "µs", false},
	{"rss", "peak memory", "MB", false},
	{"disk", "written to disk", "kB/s", false},
	{"webRate", "web answers", "/s", true},
	{"web99", "web latency, 99th", "ms", false},
	{"logs", "race logs kept", "", true},
	{"died", "relay died", "times", false},
}

type scenario struct {
	name, about string
	load        load
}

var scenarios = []scenario{
	{"idle", "nobody on, as most of the day", load{}},
	{"evening", "2 races of 4, a normal evening", load{rooms: 2}},
	{"busy", "25 races of 4", load{rooms: 25}},
	{"full", "500 races of 4, as many players as the relay takes", load{rooms: 500}},
	{"lan", "4 races of 4 behind one address", load{rooms: 4, oneIP: true}},
	{"stall", "25 races, and the server freezes for 150 ms every second", load{rooms: 25, freeze: 150 * time.Millisecond}},
	{"web", "25 races, while 16 browsers load the status, boards and rankings non-stop", load{rooms: 25, browsers: 16}},
	{"logs", "25 races, while 4 players share race logs", load{rooms: 25, uploaders: 4}},
	{"bomb", "25 races, while 4 uploads each unpack to nearly 64 MB", load{rooms: 25, uploaders: 4, hostile: true}},
}

func main() {
	log.SetFlags(0)
	relay := flag.String("relay", "", "the relay binary to measure")
	base := flag.String("base", "", "another relay binary to compare it with")
	rounds := flag.Int("rounds", 1, "runs of each scenario; the report shows the median")
	length := flag.Duration("time", 3*time.Second, "how long each run is measured for")
	only := flag.String("only", "", "a regular expression of the scenarios to run")
	list := flag.Bool("list", false, "list the scenarios")
	procs := flag.Int("procs", 4, "cores the relay may use, as the official server has")
	flag.Parse()
	if *list {
		for _, s := range scenarios {
			fmt.Printf("%-8s %s\n", s.name, s.about)
		}
		return
	}
	if *relay == "" {
		log.Fatal("give the relay to measure with -relay, or run make bench-server")
	}
	pick, err := regexp.Compile(*only)
	if err != nil {
		log.Fatalf("-only: %v", err)
	}
	binaries := []string{*relay}
	if *base != "" {
		binaries = []string{*base, *relay}
	}
	failed := false
	for _, s := range scenarios {
		if !pick.MatchString(s.name) {
			continue
		}
		runs := make([][]result, len(binaries))
		for range *rounds {
			// Turn about, so whatever else this machine is doing falls on both.
			for i, binary := range binaries {
				r, err := measure(binary, s.load, *length, *procs)
				if err != nil {
					log.Printf("%s: %v", s.name, err)
					failed = true
					continue
				}
				runs[i] = append(runs[i], r)
			}
		}
		report(s, runs)
	}
	if failed {
		os.Exit(1)
	}
}

func median(runs []result, key string) (float64, bool) {
	var all []float64
	for _, r := range runs {
		if v, ok := r[key]; ok {
			all = append(all, v)
		}
	}
	if len(all) == 0 {
		return 0, false
	}
	sort.Float64s(all)
	if n := len(all); n%2 == 0 {
		return (all[n/2-1] + all[n/2]) / 2, true
	}
	return all[len(all)/2], true
}

// spread is the lowest and highest of a metric's runs, so a change smaller than
// the noise can be seen for what it is.
func spread(runs []result, key string) string {
	low, high, any := 0.0, 0.0, false
	for _, r := range runs {
		if v, ok := r[key]; ok {
			if !any {
				low, high, any = v, v, true
			}
			low, high = min(low, v), max(high, v)
		}
	}
	return number(low) + "-" + number(high)
}

func number(v float64) string {
	switch {
	case v != 0 && v < 10:
		return fmt.Sprintf("%.2f", v)
	case v < 100:
		return fmt.Sprintf("%.1f", v)
	}
	return fmt.Sprintf("%.0f", v)
}

func report(s scenario, runs [][]result) {
	fmt.Printf("\n%s: %s\n", strings.ToUpper(s.name), s.about)
	for _, m := range metrics {
		now, ok := median(runs[len(runs)-1], m.key)
		if !ok {
			continue
		}
		if len(runs) == 1 {
			fmt.Printf("  %-20s %9s %-12s (%s)\n", m.label, number(now), m.unit, spread(runs[0], m.key))
			continue
		}
		before, ok := median(runs[0], m.key)
		if !ok {
			continue
		}
		change := ""
		if before != 0 {
			change = fmt.Sprintf("%+.0f%%", (now-before)/before*100)
		}
		fmt.Printf("  %-20s %9s -> %-9s %-12s %6s   (%s -> %s)\n", m.label, number(before), number(now), m.unit, change,
			spread(runs[0], m.key), spread(runs[1], m.key))
	}
}
