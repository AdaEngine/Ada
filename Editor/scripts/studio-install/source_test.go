package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestPlatformAssets(t *testing.T) {
	const linux = "AdaStudio-1.1.0-x86_64-linux.tar.gz"
	const arm = "AdaStudio-1.1.0-aarch64-linux.tar.gz"
	const intel = "Ada-Studio-1.1.0-20261213-macOS-x86_64-notarized.zip"
	const mac = "Ada-Studio-1.1.0-20261213-macOS-arm64-notarized.zip"
	const legacy = "AdaEngine-1.0.0-20261013-macOS.zip"
	var r = release{Tag: "v1.1.0"}
	for _, name := range []string{linux, arm, mac, legacy, intel} {
		r.Assets = append(r.Assets, asset{name, "uploaded"}, asset{name + ".sha256", "uploaded"})
	}
	for _, c := range []struct{ platform, cpu, want string }{
		{"linux", "x86_64", linux}, {"linux", "aarch64", arm}, {"darwin", "arm64", mac}, {"darwin", "x86_64", intel},
	} {
		if got, err := r.choose(c.platform, c.cpu); err != nil || got != c.want {
			t.Fatal(got, err)
		}
	}
	r.Assets = r.Assets[:5]
	if got, err := r.choose("darwin", "arm64"); err != nil || got != "" {
		t.Fatal("missing checksum", got, err)
	}
	r.Assets = append(r.Assets, r.Assets[0])
	if _, err := r.choose("linux", "x86_64"); err == nil {
		t.Fatal("accepted duplicates")
	}
	r = release{Tag: "older", Assets: []asset{{legacy, "uploaded"}, {legacy + ".sha256", "uploaded"}}}
	if got, err := r.choose("darwin", "x86_64"); got != legacy || err != nil {
		t.Fatal(got, err)
	}
	if got, err := r.choose("linux", "aarch64"); got != "" || err != nil {
		t.Fatal(got, err)
	}
	r.Draft = true
	if got, err := r.choose("darwin", "arm64"); got != "" || err != nil {
		t.Fatal(got, err)
	}
}

func TestUsageAndLocation(t *testing.T) {
	for _, args := range [][]string{
		{"install", "--format", "json"},
		{"install", "../bad", "--format", "json"},
		{"install", "v1", "--format", "json", "--format", "text"},
		{"install", "v1", "--format", "json", "--destination", ""},
	} {
		var out bytes.Buffer
		var report result
		if code := run(t.Context(), args, nil, &out, io.Discard); code != 2 || json.Unmarshal(out.Bytes(), &report) != nil || report.Error == "" {
			t.Fatal(args, code, out.String())
		}
	}
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_DATA_HOME", home)
	want := filepath.Join(home, "ada-studio/releases/v1")
	if runtime.GOOS == "darwin" {
		want = filepath.Join(home, "Applications/Ada Studio v1.app")
		if _, _, err := parse([]string{"install", "v1", "--destination", "Studio"}); err == nil {
			t.Fatal("missing .app suffix")
		}
	}
	if p, err := location("", "v1"); p != want || err != nil {
		t.Fatal(p, err)
	}
}

func TestInstallFailures(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux archive")
	}
	for _, test := range []string{"checksum", "cancel", "dangling", "rate limit", "tag mismatch"} {
		t.Run(test, func(t *testing.T) {
			client, _ := fixture(t)
			original := client.Transport
			dir := t.TempDir()
			dest := filepath.Join(dir, "target")
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			want := 4
			if test == "cancel" {
				want = 130
			}
			if test == "dangling" {
				if err := os.Symlink("missing", dest); err != nil {
					t.Fatal(err)
				}
			}
			client.Transport = transport(func(r *http.Request) (*http.Response, error) {
				if test == "rate limit" {
					return &http.Response{StatusCode: 429, Body: http.NoBody}, nil
				}
				if test == "tag mismatch" {
					return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"tag_name":"v2"}`))}, nil
				}
				resp, err := original.RoundTrip(r)
				if err == nil && strings.HasSuffix(r.URL.Path, ".tar.gz") {
					if test == "checksum" {
						resp.Body = io.NopCloser(strings.NewReader("changed"))
					}
					if test == "cancel" {
						cancel()
						return nil, context.Canceled
					}
				}
				return resp, err
			})
			var out bytes.Buffer
			code := run(ctx, []string{"install", "v1.1.0", "--format", "json", "--destination", dest}, client, &out, io.Discard)
			var report result
			if code != want || json.Unmarshal(out.Bytes(), &report) != nil || report.OK || report.Error == "" {
				t.Fatal(code, out.String())
			}
			if test == "checksum" && !strings.Contains(report.Error, "SHA-256 mismatch") {
				t.Fatal(report.Error)
			}
			if test == "dangling" {
				if link, err := os.Readlink(dest); err != nil || link != "missing" {
					t.Fatal("overwrote symlink")
				}
			} else if entries, _ := os.ReadDir(dir); len(entries) != 0 {
				t.Fatal("left files", entries)
			}
		})
	}
}

func TestRedirect(t *testing.T) {
	origin, _ := http.NewRequest("GET", "https://github.com/AdaEngine/Ada/releases/download/v1.1.0/a", nil)
	for _, url := range []string{"http://github.com/AdaEngine/Ada/releases/download/a", "https://github.com/unrelated/a", "https://release-assets.githubusercontent.com.invalid/a", "https://user@github.com/AdaEngine/Ada/releases/download/a"} {
		req, _ := http.NewRequest("GET", url, nil)
		if checkRedirect(req, []*http.Request{origin}) == nil {
			t.Fatal(url)
		}
	}
	req, _ := http.NewRequest("GET", "https://release-assets.githubusercontent.com/a", nil)
	if err := checkRedirect(req, []*http.Request{origin}); err != nil {
		t.Fatal(err)
	}
}

func TestPublishDoesNotReplaceEmptyFolder(t *testing.T) {
	parent := t.TempDir()
	target := filepath.Join(parent, "empty")
	if err := os.Mkdir(target, 0755); err != nil {
		t.Fatal(err)
	}
	if err := publish(t.TempDir(), target); !errors.Is(err, os.ErrExist) {
		t.Fatalf("expected exclusive publication: %v", err)
	}
}
