package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func (p *project) gitOutput(args ...string) ([]byte, error) {
	cmd := p.command("git", args...)
	cmd.Stdout, cmd.Stderr = nil, nil
	out, err := cmd.Output()
	if err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) && len(exit.Stderr) > 0 {
			err = errors.New(strings.TrimSpace(string(exit.Stderr)))
		}
		return nil, fmt.Errorf("git %s: %w", args[0], err)
	}
	return out, nil
}

// git is for answers of a word or a line.
func (p *project) git(args ...string) (string, error) {
	out, err := p.gitOutput(args...)
	return strings.TrimSpace(string(out)), err
}

// resolve is the commit ref names, or with none, where this branch left master.
func (p *project) resolve(ref string) (string, error) {
	if ref == "" {
		return p.git("merge-base", "master", "HEAD")
	}
	commit, err := p.git("rev-parse", "--verify", "--quiet", "--end-of-options", ref+"^{commit}")
	if err != nil {
		return "", fmt.Errorf("revision %s isn't in this repository", ref)
	}
	return commit, nil
}

// gitTree unpacks paths of a commit into dir.
func (p *project) gitTree(commit, dir string, paths ...string) error {
	archive := filepath.Join(dir, "tree.zip")
	args := append([]string{"archive", "--format=zip", "-0", "-o", archive, commit, "--"}, paths...)
	if _, err := p.git(args...); err != nil {
		return err
	}
	if err := unzip(archive, dir); err != nil {
		return err
	}
	return os.Remove(archive)
}
