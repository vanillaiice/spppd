// Command spppd runs the project's own chores: packing the game for each
// desktop, the tests against a relay, the race logs and the release. Run it through
// bin/spppd, which builds it first. The Makefile's targets call it too. Standard
// library only, so it builds anywhere Go does.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"slices"
	"syscall"
)

const usage = `usage: spppd <command>

  build   pack the game into dist/
  test    play the game against a relay on this machine
  log     play with races logged, and read the logs
  compare old and new sounds or cars, side by side
  bench   put the relay under load
  release check, fetch and upload a release's files
  version print the game's version (src/config.lua)

Each but version lists what it takes with -h.
`

// errUsage means the help has been printed already.
var errUsage = errors.New("usage")

func main() {
	// Ctrl-C and kill let a command stop what it started and clean up.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	err := run(ctx, os.Args[1:], os.Stdout, os.Stderr)
	interrupted := ctx.Err() != nil
	stop()
	switch {
	case interrupted:
		os.Exit(130)
	case err == nil:
	case errors.Is(err, errUsage):
		os.Exit(2)
	default:
		fmt.Fprintln(os.Stderr, "spppd:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, stdout, stderr io.Writer) error {
	if len(args) == 0 {
		fmt.Fprint(stderr, usage)
		return errUsage
	}
	commands := map[string]func(*project, []string) error{
		"build": buildCommand, "test": testCommand, "log": logCommand, "compare": compareCommand,
		"bench": benchCommand, "release": releaseCommand, "version": versionCommand,
	}
	if isHelp(args[0]) {
		fmt.Fprint(stdout, usage)
		return nil
	}
	command, ok := commands[args[0]]
	if !ok {
		fmt.Fprint(stderr, usage)
		return fmt.Errorf("unknown command %q", args[0])
	}
	root, err := findRoot()
	if err != nil {
		return err
	}
	return command(&project{ctx: ctx, root: root, out: stdout, errOut: stderr}, args[1:])
}

func versionCommand(p *project, args []string) error {
	if len(args) > 0 {
		return fmt.Errorf("version takes no arguments, got %q", args)
	}
	version, err := readVersion(p.root)
	if err != nil {
		return err
	}
	fmt.Fprintln(p.out, version)
	return nil
}

func isHelp(arg string) bool {
	return slices.Contains([]string{"help", "-h", "-help", "--help"}, arg)
}

// flagError is what a command returns when its flags don't parse. The flag package
// has said why, or shown the help that was asked for.
func flagError(err error) error {
	if errors.Is(err, flag.ErrHelp) {
		return nil
	}
	return errUsage
}
