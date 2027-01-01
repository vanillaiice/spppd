package main

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
)

const benchUsage = `usage: spppd bench relay [-base ref] [-- bench flags]

How late updates reach the other drivers under load, how many never do, and what it
costs. In under a minute, or with -base, which puts that revision's relay through the
same load turn about, about five.

After --, flags for the bench: -list shows the scenarios, -only stall runs some.
`

func benchCommand(p *project, args []string) error {
	if len(args) == 0 || args[0] != "relay" {
		fmt.Fprint(p.errOut, benchUsage)
		if len(args) > 0 && (args[0] == "-h" || args[0] == "-help" || args[0] == "--help" || args[0] == "help") {
			return nil
		}
		return errUsage
	}
	flags := flag.NewFlagSet("bench relay", flag.ContinueOnError)
	flags.SetOutput(p.errOut)
	flags.Usage = func() { fmt.Fprint(p.errOut, benchUsage) }
	base := flags.String("base", "", "")
	if err := flags.Parse(args[1:]); err != nil {
		return flagError(err)
	}

	relay, bench := p.path("dist", "relay-new"), p.path("dist", "relay-bench")
	if err := p.goBuild(p.path("server"), relay, "."); err != nil {
		return err
	}
	if err := p.goBuild(p.path("server"), bench, "./bench"); err != nil {
		return err
	}
	line := []string{"-relay", relay}
	if *base != "" {
		old := p.path("dist", "relay-base")
		if err := p.buildOldRelay(*base, old); err != nil {
			return err
		}
		line = append(line, "-base", old, "-rounds", "3")
	}
	return p.run(bench, append(line, flags.Args()...)...)
}

func (p *project) buildOldRelay(ref, out string) error {
	commit, err := p.resolve(ref)
	if err != nil {
		return err
	}
	dir, err := os.MkdirTemp("", "spppd-relay-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	if err := p.gitTree(commit, dir, "server"); err != nil {
		return err
	}
	return p.goBuild(filepath.Join(dir, "server"), out, ".")
}

func (p *project) goBuild(dir, out, pkg string) error {
	build := p.command("go", "build", "-o", out, pkg)
	build.Dir = dir
	return p.runCmd(build)
}
