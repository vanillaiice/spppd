package main

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"io"
	"os"
	"path/filepath"
	"testing"
)

func writeLog(t *testing.T, path, text string) {
	t.Helper()
	var packed bytes.Buffer
	w := zlib.NewWriter(&packed)
	io.WriteString(w, text)
	w.Close()
	frame := binary.LittleEndian.AppendUint32(nil, uint32(packed.Len()))
	write(t, path, string(append(frame, packed.Bytes()...)), 0o644)
}

func TestRecordedRef(t *testing.T) {
	path := filepath.Join(t.TempDir(), "race.slog")
	for _, test := range []struct{ text, want string }{
		{"#SPPPDLOG 1\nH {\"commit\":\"b32ceaa1\",\"game\":\"5.4.0\"}\nS 1\n", "b32ceaa1"},
		{"#SPPPDLOG 1\nH {\"game\":\"5.4.0\"}\n", "refs/tags/v5.4.0"},
		{"#SPPPDLOG 1\nH {\"commit\":false,\"game\":\"5.4.0\"}\n", "refs/tags/v5.4.0"},
		{"#SPPPDLOG 1\nH {\"commit\":\"--output=x\",\"game\":\"next\"}\n", ""},
		{"#SPPPDLOG 1\nH []\n", ""},
		{"#SPPPDLOG 1\n", ""},
		{"something else\nH {}\n", ""},
	} {
		writeLog(t, path, test.text)
		ref, err := recordedRef(path)
		if ref != test.want || (err == nil) != (test.want != "") {
			t.Errorf("%q came from %q (%v), want %q", test.text, ref, err, test.want)
		}
	}
	for _, text := range []string{"", "ab", "\x10\x00\x00\x00short"} {
		write(t, path, text, 0o644)
		if ref, err := recordedRef(path); err == nil {
			t.Errorf("%q came from %q", text, ref)
		}
	}
}

func TestNewestLog(t *testing.T) {
	data := t.TempDir()
	t.Setenv("XDG_DATA_HOME", data)
	if path, err := newestLog(); err == nil {
		t.Errorf("found %s in nothing", path)
	}
	dir := filepath.Join(data, "love/spppd/racelogs")
	for _, name := range []string{"20270101-2.slog", "20270102-1.slog", "20270102-1.slog.csv", "20261231-9.slog"} {
		write(t, filepath.Join(dir, name), "", 0o644)
	}
	if err := os.Mkdir(filepath.Join(dir, "outbox"), 0o755); err != nil {
		t.Fatal(err)
	}
	if path, err := newestLog(); filepath.Base(path) != "20270102-1.slog" {
		t.Errorf("newest is %q, %v", path, err)
	}
}

func TestLogFlags(t *testing.T) {
	for _, verb := range logVerbs {
		for name := range logFlags {
			_, err := verb.parse([]string{"-" + name, "x"}, io.Discard)
			takes := false
			for _, flag := range verb.flags {
				takes = takes || flag == name
			}
			if (err == nil) != takes {
				t.Errorf("log %s -%s: %v", verb.name, name, err)
			}
		}
		if _, err := verb.parse([]string{"race.slog"}, io.Discard); err == nil {
			t.Errorf("log %s ignored an argument", verb.name)
		}
	}
}
