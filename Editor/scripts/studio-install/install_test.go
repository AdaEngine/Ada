package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
)

type transport func(*http.Request) (*http.Response, error)

func (f transport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func fixture(t *testing.T) (*http.Client, string) {
	t.Helper()
	bin, err := os.ReadFile("/bin/true")
	if err != nil {
		t.Fatal(err)
	}
	arch := map[string]string{"amd64": "x86_64", "arm64": "aarch64"}[runtime.GOARCH]
	base := "AdaStudio-1.1.0-" + arch + "-linux"
	var buf bytes.Buffer
	gz := gzip.NewWriter(&buf)
	tarball := tar.NewWriter(gz)
	for name, b := range map[string][]byte{
		"AdaEditor": bin, "adastudio": bin, "ada-studio": bin, "lib/liblore.so": bin,
		"lib/libswiftCore.so": bin, "gravity-lsp": bin, "AdaPackageTool": bin,
		"AdaEditor_AdaEditor.resources/Assets/a": bin, "AdaEngine_AdaRender.resources/a": bin,
		"BuildSDK/sdk.json":                []byte(`{"schemaVersion":1,"engine":"AdaEngine","compiler":"AdaScript"}`),
		"BuildSDK/AdaEngine/Package.swift": []byte("// example"), "BuildSDK/AdaScript/gravity": bin,
		"BuildSDK/AdaScript/Package.swift": []byte("// example"), "BuildSDK/AdaScript/tools/aot_build.py": []byte("# example"),
	} {
		if err := tarball.WriteHeader(&tar.Header{Name: base + "/" + name, Mode: 0755, Size: int64(len(b))}); err != nil {
			t.Fatal(err)
		}
		if _, err := tarball.Write(b); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range []io.Closer{tarball, gz} {
		if err := c.Close(); err != nil {
			t.Fatal(err)
		}
	}
	archive := base + ".tar.gz"
	digest := fmt.Sprintf("%x  %s\n", sha256.Sum256(buf.Bytes()), archive)
	data := fmt.Sprintf(`{"tag_name":"v1.1.0","assets":[{"name":"%s","state":"uploaded"},{"name":"%s.sha256","state":"uploaded"}]}`, archive, archive)
	client := &http.Client{Transport: transport(func(r *http.Request) (*http.Response, error) {
		var body string
		switch r.URL.Path {
		case "/repos/AdaEngine/Ada/releases/tags/v1.1.0":
			body = data
		case "/repos/AdaEngine/Ada/releases":
			if r.URL.Query().Get("page") == "1" {
				body = "[" + strings.Repeat(`{"tag_name":"v2.0.0"},`, 99) + `{"tag_name":"v3","prerelease":true}]`
			} else {
				body = "[" + data + "]"
			}
		case "/AdaEngine/Ada/releases/download/v1.1.0/" + archive:
			body = buf.String()
		case "/AdaEngine/Ada/releases/download/v1.1.0/" + archive + ".sha256":
			body = digest
		default:
			return nil, fmt.Errorf("unexpected URL %s", r.URL)
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body)), Header: make(http.Header)}, nil
	})}
	return client, archive
}

func TestInstall(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux archive")
	}
	client, _ := fixture(t)
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_DATA_HOME", "relative")
	for _, selector := range []string{"latest", "v1.1.0"} {
		args := []string{"install", selector, "--format", "json"}
		dest := filepath.Join(home, ".local/share/ada-studio/releases/v1.1.0")
		if selector != "latest" {
			dest = filepath.Join(home, "Мой проект")
			args = append(args, "--destination", dest)
		}
		var out bytes.Buffer
		code := run(context.Background(), args, client, &out, io.Discard)
		var r map[string]any
		if code != 0 || json.Unmarshal(out.Bytes(), &r) != nil || r["tag"] != "v1.1.0" || r["installedPath"] != dest || r["ok"] != true {
			t.Fatalf("%d: %s", code, &out)
		}
		if _, err := os.Stat(filepath.Join(dest, "adastudio")); err != nil {
			t.Fatal(err)
		}
		if run(context.Background(), args, client, io.Discard, io.Discard) != 4 {
			t.Fatal("replaced existing destination")
		}
	}
}

func TestConflictingInstall(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux archive")
	}
	client, _ := fixture(t)
	parent := t.TempDir()
	args := []string{"install", "v1.1.0", "--destination", filepath.Join(parent, "target")}
	var wg sync.WaitGroup
	var codes [2]int
	for i := range codes {
		wg.Go(func() { codes[i] = run(context.Background(), args, client, io.Discard, io.Discard) })
	}
	wg.Wait()
	if codes != [2]int{0, 4} && codes != [2]int{4, 0} {
		t.Fatalf("expected one winner: %v", codes)
	}
	if entries, _ := os.ReadDir(parent); len(entries) != 1 {
		t.Fatal(entries)
	}
}
