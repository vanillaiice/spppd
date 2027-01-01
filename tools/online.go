package main

import (
	"bytes"
	"context"
	"errors"
	"flag"
	"fmt"
	"net"
	"os/exec"
	"slices"
	"time"
)

const testUsage = `usage: spppd test <which>

  online [filter]  the network tests, through a real relay on this machine
  online-visual    the real game online against bots, hidden and silent
                   (VISIBLE=1 shows it)

Each starts a relay of its own on free ports, so they can run side by side.
`

func testCommand(p *project, args []string) error {
	flags := flag.NewFlagSet("test", flag.ContinueOnError)
	flags.SetOutput(p.errOut)
	flags.Usage = func() { fmt.Fprint(p.errOut, testUsage) }
	if err := flags.Parse(args); err != nil {
		return flagError(err)
	}
	rest := flags.Args()
	switch {
	case len(rest) >= 1 && len(rest) <= 2 && rest[0] == "online":
		filter := "network"
		if len(rest) == 2 {
			filter = rest[1]
		}
		return p.withRelay([]string{"-laps", "-ranked"}, func(p *project, address string) error {
			cmd, err := p.loveCommand([]string{"SPPPD_RELAY=" + address}, "--test", filter)
			if err != nil {
				return err
			}
			return p.runCmd(cmd)
		})
	case slices.Equal(rest, []string{"online-visual"}):
		return p.withRelay(nil, func(p *project, address string) error {
			line, err := p.love("--visual", "online")
			if err != nil {
				return err
			}
			cmd := p.command(p.path("bin", "hidden-display"), line...)
			cmd.Env = append(cmd.Env, "SPPPD_RELAY="+address)
			return p.runCmd(cmd)
		})
	}
	fmt.Fprint(p.errOut, testUsage)
	return errUsage
}

// withRelay builds the relay, runs it with nothing kept on disk, and calls test once
// it answers. What the relay said is only shown when something fails.
func (p *project) withRelay(more []string, test func(p *project, address string) error) error {
	binary := p.path("dist", "relay")
	build := p.command("go", "build", "-o", binary, ".")
	build.Dir = p.path("server")
	if err := p.runCmd(build); err != nil {
		return err
	}
	address, status, err := freePorts()
	if err != nil {
		return err
	}

	args := append([]string{"-addr", address, "-status", status, "-db=", "-temp-db=", "-quick-fill", "2s"}, more...)
	var said bytes.Buffer
	relay := p.command(binary, args...)
	relay.Stdout, relay.Stderr = &said, &said
	// The test stops if the relay does, rather than wait out its own time limits.
	ctx, cancel := context.WithCancel(p.ctx)
	defer cancel()
	if err := relay.Start(); err != nil {
		return err
	}
	stopped := make(chan struct{})
	go func() {
		relay.Wait()
		close(stopped)
		cancel()
	}()

	tested := *p
	tested.ctx = ctx
	if err = tested.waitForRelay(binary, address, status); err == nil {
		err = test(&tested, address)
	}
	select {
	case <-stopped:
		if p.ctx.Err() == nil {
			err = errors.Join(errors.New("the relay stopped before the test did"), err)
		}
	default:
		relay.Cancel()
		select {
		case <-stopped:
		case <-time.After(5 * time.Second):
			relay.Process.Kill()
			<-stopped
		}
	}
	if err != nil && p.ctx.Err() == nil {
		fmt.Fprintf(p.errOut, "\nwhat the relay said:\n%s\n", said.Bytes())
	}
	return err
}

// waitForRelay returns once the relay answers a game and serves its web side.
func (p *project) waitForRelay(binary, address, status string) error {
	ctx, cancel := context.WithTimeout(p.ctx, 10*time.Second)
	defer cancel()
	for {
		conn, err := net.DialTimeout("tcp", status, time.Second)
		if err == nil {
			conn.Close()
			// It takes no seat, so the tests find the relay empty.
			if err = exec.CommandContext(ctx, binary, "probe", address).Run(); err == nil {
				return nil
			}
		}
		select {
		case <-ctx.Done():
			return fmt.Errorf("the relay didn't answer at %s: %w", address, err)
		case <-time.After(20 * time.Millisecond):
		}
	}
}

// freePorts are two addresses on this machine nothing listens on, for UDP and TCP.
func freePorts() (udp, tcp string, err error) {
	packets, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		return "", "", err
	}
	defer packets.Close()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", "", err
	}
	defer listener.Close()
	return packets.LocalAddr().String(), listener.Addr().String(), nil
}
