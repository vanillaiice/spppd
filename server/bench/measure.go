package main

import (
	"bytes"
	"errors"
	"fmt"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

// load is what a scenario puts on the relay.
type load struct {
	rooms     int
	oneIP     bool          // everyone behind one address
	freeze    time.Duration // the relay is stopped for this long every second
	browsers  int           // loading the web side non-stop
	uploaders int           // sharing race logs non-stop
	hostile   bool          // each log unpacking to as much as the relay allows
}

const settle = time.Second // from the last seat to the first measured packet

// process is a relay under test.
type process struct {
	cmd    *exec.Cmd
	dir    string
	log    bytes.Buffer
	addr   *net.UDPAddr
	web    string
	exited chan struct{}
}

func freePort(network string) (int, error) {
	if network == "udp" {
		c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
		if err != nil {
			return 0, err
		}
		defer c.Close()
		return c.LocalAddr().(*net.UDPAddr).Port, nil
	}
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	defer l.Close()
	return l.Addr().(*net.TCPAddr).Port, nil
}

// start runs a relay as config/deploy.yml does, on a database of its own.
func start(binary string, procs int) (*process, error) {
	binary, err := filepath.Abs(binary)
	if err != nil {
		return nil, err
	}
	dir, err := os.MkdirTemp("", "spppd-bench-")
	if err != nil {
		return nil, err
	}
	udp, err1 := freePort("udp")
	tcp, err2 := freePort("tcp")
	if err := errors.Join(err1, err2); err != nil {
		return nil, err
	}
	p := &process{dir: dir, addr: &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: udp},
		web: fmt.Sprintf("http://127.0.0.1:%d", tcp), exited: make(chan struct{})}
	p.cmd = exec.Command(binary, "-addr", fmt.Sprintf("127.0.0.1:%d", udp), "-status", fmt.Sprintf("127.0.0.1:%d", tcp),
		"-db", filepath.Join(dir, "relay.db"), "-temp-db", filepath.Join(dir, "relay-temp.db"),
		"-analytics", "-tracks", "-laps", "-ranked", "-boards", "-racelogs", filepath.Join(dir, "racelogs"),
		"-web", "https://bench.invalid")
	p.cmd.Dir = dir
	p.cmd.Env = append(os.Environ(), "GOMAXPROCS="+strconv.Itoa(procs))
	p.cmd.Stdout, p.cmd.Stderr = &p.log, &p.log
	// A bench that's killed takes its relay with it.
	p.cmd.SysProcAttr = &syscall.SysProcAttr{Pdeathsig: syscall.SIGKILL}
	if err := p.cmd.Start(); err != nil {
		os.RemoveAll(dir)
		return nil, err
	}
	go func() {
		_ = p.cmd.Wait()
		close(p.exited)
	}()
	for range 100 {
		if resp, err := http.Get(p.web + "/api/status"); err == nil {
			resp.Body.Close()
			return p, nil
		}
		select {
		case <-p.exited:
			err := fmt.Errorf("the relay stopped at once:\n%s", p.log.String())
			os.RemoveAll(dir)
			return nil, err
		case <-time.After(50 * time.Millisecond):
		}
	}
	p.stop()
	return nil, errors.New("the relay never came up")
}

func (p *process) died() bool {
	select {
	case <-p.exited:
		return true
	default:
		return false
	}
}

// stop may be called twice.
func (p *process) stop() {
	_ = p.cmd.Process.Signal(syscall.SIGCONT)
	_ = p.cmd.Process.Kill()
	<-p.exited
	os.RemoveAll(p.dir)
}

// cpu is the processor time the relay has had, over all its threads.
func (p *process) cpu() time.Duration {
	files, _ := filepath.Glob(fmt.Sprintf("/proc/%d/task/*/schedstat", p.cmd.Process.Pid))
	total := time.Duration(0)
	for _, file := range files {
		text, _ := os.ReadFile(file)
		if ran, _, ok := strings.Cut(string(text), " "); ok {
			ns, _ := strconv.ParseInt(ran, 10, 64)
			total += time.Duration(ns)
		}
	}
	return total
}

// proc reads one "name: number" line of a file in the relay's /proc.
func (p *process) proc(file, name string) float64 {
	text, _ := os.ReadFile(fmt.Sprintf("/proc/%d/%s", p.cmd.Process.Pid, file))
	for line := range strings.Lines(string(text)) {
		if rest, ok := strings.CutPrefix(line, name+":"); ok {
			v, _ := strconv.ParseFloat(strings.Fields(rest)[0], 64)
			return v
		}
	}
	return 0
}

func measure(binary string, l load, length time.Duration, procs int) (result, error) {
	p, err := start(binary, procs)
	if err != nil {
		return nil, err
	}
	defer p.stop()
	field, err := seatField(p.addr, l)
	if err != nil {
		return nil, err
	}
	from := clock() + int64(settle)
	until := from + int64(length)
	stop := make(chan struct{})
	var driving, extra sync.WaitGroup
	for _, d := range field.drivers {
		d.from, d.until = from, until
		field.wait.Add(1)
		go d.listen(&field.wait)
		driving.Add(1)
		go d.drive(stop, &driving)
	}
	time.Sleep(settle)

	cpu, disk, began := p.cpu(), p.proc("io", "wchar"), time.Now()
	var web, logs tally
	for i := range l.browsers {
		extra.Go(func() { browse(p.web, i, stop, &web) })
	}
	for i := range l.uploaders {
		extra.Go(func() { share(p.web, i, l.hostile, stop, &logs) })
	}
	if l.freeze > 0 {
		extra.Go(func() {
			for {
				select {
				case <-stop:
					return
				case <-time.After(time.Second - l.freeze):
				}
				_ = p.cmd.Process.Signal(syscall.SIGSTOP)
				time.Sleep(l.freeze)
				_ = p.cmd.Process.Signal(syscall.SIGCONT)
			}
		})
	}
	time.Sleep(length)
	took := time.Since(began).Seconds()
	cpu, disk = p.cpu()-cpu, p.proc("io", "wchar")-disk
	peak := p.proc("status", "VmHWM") / 1024
	died := p.died()
	time.Sleep(300 * time.Millisecond) // the last updates may be on their way
	close(stop)
	driving.Wait()
	extra.Wait()
	field.close()
	p.stop() // its log can be read once it's gone

	var sent, got, packets int
	var lags []float32
	for _, d := range field.drivers {
		sent += d.sent
		packets += d.packets
		got += len(d.lags)
		lags = append(lags, d.lags...)
	}
	r := result{}
	if died {
		r["died"] = 1
		return r, nil
	}
	if bytes.Contains(p.log.Bytes(), []byte("DATA RACE")) {
		// Only a relay built with -race says so.
		return nil, fmt.Errorf("the relay has a data race:\n%s", p.log.String())
	}
	r["cpu"], r["rss"] = cpu.Seconds()/took*100, peak
	if l.browsers == 0 && l.uploaders == 0 {
		r["disk"] = disk / 1000 / took
	}
	if l.rooms == 0 {
		return r, nil
	}
	if len(lags) == 0 {
		return nil, errors.New("no updates arrived")
	}
	slices.Sort(lags)
	at := func(q float64) float64 { return float64(lags[int(q*float64(len(lags)-1))]) }
	r["delivered"] = float64(got) / float64(sent*3) * 100
	r["p50"], r["p99"], r["max"] = at(0.5), at(0.99), at(1)
	// With browsers and uploads going as fast as they're answered, the rest of the
	// relay's costs only say how fast that was.
	if l.browsers == 0 && l.uploaders == 0 {
		r["cpuPacket"] = float64(cpu.Microseconds()) / float64(packets)
	}
	if l.browsers > 0 {
		r["webRate"], r["web99"] = float64(len(web.took))/took, web.at(0.99)
	}
	if l.uploaders > 0 {
		r["logs"], r["web99"] = float64(len(logs.took)), logs.at(0.99)
	}
	return r, nil
}
