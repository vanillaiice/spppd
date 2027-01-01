package main

import (
	"context"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
)

// project is the repository, and where what runs in it talks.
type project struct {
	ctx         context.Context
	root        string
	out, errOut io.Writer
}

// findRoot is the repository this program was built in (bin/spppd puts it in
// tools/bin/), so it works from any folder.
func findRoot() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", err
	}
	root := filepath.Dir(filepath.Dir(filepath.Dir(exe)))
	if _, err := os.Stat(filepath.Join(root, "src", "config.lua")); err != nil {
		return "", fmt.Errorf("%s isn't the SPPPD repository: run bin/spppd", root)
	}
	return root, nil
}

// path is a file of the repository.
func (p *project) path(parts ...string) string {
	return filepath.Join(append([]string{p.root}, parts...)...)
}

// command prepares a program to run in the repository, with LOVE set as the Makefile
// does, for the scripts that read it. It gets a process group of its own, so stopping
// spppd reaches whatever it started too: asked first, then made to by runCmd.
func (p *project) command(name string, args ...string) *exec.Cmd {
	cmd := exec.CommandContext(p.ctx, name, args...)
	cmd.Dir = p.root
	cmd.Stdout, cmd.Stderr = p.out, p.errOut
	cmd.Env = os.Environ()
	if os.Getenv("LOVE") == "" {
		cmd.Env = append(cmd.Env, "LOVE="+p.path("bin", "love12"))
	}
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGINT) }
	cmd.WaitDelay = 2 * time.Second
	return cmd
}

func (p *project) run(name string, args ...string) error {
	return p.runCmd(p.command(name, args...))
}

func (p *project) runCmd(cmd *exec.Cmd) error {
	err := cmd.Run()
	if p.ctx.Err() != nil && cmd.Process != nil {
		syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) // whatever's left of the group
	}
	if err != nil {
		return fmt.Errorf("%s: %w", filepath.Base(cmd.Path), err)
	}
	return nil
}

// love is the command line that runs the game from source: LOVE, which can carry
// arguments, or the LÖVE the game is pinned to. The program comes out absolute, so it
// also runs from another folder.
func (p *project) love(args ...string) ([]string, error) {
	line := strings.Fields(os.Getenv("LOVE"))
	if len(line) == 0 {
		line = []string{p.path("bin", "love12")}
	}
	if strings.Contains(line[0], "/") && !filepath.IsAbs(line[0]) {
		line[0] = p.path(line[0])
	}
	program, err := exec.LookPath(line[0])
	if err != nil {
		return nil, fmt.Errorf("LOVE: %w", err)
	}
	line[0] = program
	return slices.Concat(line, []string{"."}, args), nil
}

// loveCommand runs the game from source with more in its environment.
func (p *project) loveCommand(env []string, args ...string) (*exec.Cmd, error) {
	line, err := p.love(args...)
	if err != nil {
		return nil, err
	}
	cmd := p.command(line[0], line[1:]...)
	cmd.Env = append(cmd.Env, env...)
	return cmd, nil
}

func (p *project) runLove(env []string, args ...string) error {
	cmd, err := p.loveCommand(env, args...)
	if err != nil {
		return err
	}
	return p.runCmd(cmd)
}

// runHidden is runLove on a display nobody sees.
func (p *project) runHidden(env []string, args ...string) error {
	line, err := p.love(args...)
	if err != nil {
		return err
	}
	cmd := p.command(p.path("bin", "hidden-display"), line...)
	cmd.Env = append(cmd.Env, env...)
	return p.runCmd(cmd)
}

// artifactName is what a version's file is called: spppd-<version><suffix>.
func artifactName(version, suffix string) string {
	return "spppd-" + version + suffix
}
