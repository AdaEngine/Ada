package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"runtime"
	"strings"
	"time"
)

const releasesURL = "https://api.github.com/repos/AdaEngine/Ada/releases"
const maxArchive = 2 << 30

type asset struct{ Name, State string }
type release struct {
	Tag               string `json:"tag_name"`
	Draft, Prerelease bool
	Assets            []asset
}

var macName = regexp.MustCompile(`^(?:Ada-Studio|AdaStudio|AdaEngine)-[A-Za-z0-9._+-]+-macOS(?:-(arm64|x86_64|universal))?(?:-notarized)?\.zip$`)
var linuxName = regexp.MustCompile(`^AdaStudio-[A-Za-z0-9._+-]+-(x86_64|aarch64)-linux\.tar\.gz$`)

func (r release) choose(platform, cpu string) (string, error) {
	if r.Draft || !validTag.MatchString(r.Tag) {
		return "", nil
	}
	names := map[string]int{}
	for _, a := range r.Assets {
		if a.State == "uploaded" {
			names[a.Name]++
		}
	}
	var native, universal []string
	for name, count := range names {
		if names[name+".sha256"] == 0 {
			continue
		}
		pattern := linuxName
		if platform == "darwin" {
			pattern = macName
		}
		m := pattern.FindStringSubmatch(name)
		if m == nil {
			continue
		}
		switch m[1] {
		case cpu:
			native = append(native, name)
		case "", "universal":
			universal = append(universal, name)
		default:
			continue
		}
		if count != 1 || names[name+".sha256"] != 1 {
			return "", fmt.Errorf("duplicate release assets for %s", name)
		}
	}
	if len(native) == 0 {
		native = universal
	}
	if len(native) > 1 {
		return "", fmt.Errorf("ambiguous %s builds for %s", platform, r.Tag)
	}
	if len(native) == 0 {
		return "", nil
	}
	return native[0], nil
}

func install(ctx context.Context, client *http.Client, selector, dest string) (string, string, error) {
	cpu := map[string]string{"amd64": "x86_64", "arm64": "arm64"}[runtime.GOARCH]
	if cpu == "" {
		return "", "", errors.New("unsupported host architecture")
	}
	if cpu == "arm64" && runtime.GOOS == "linux" {
		cpu = "aarch64"
	}
	for page := 1; ; page++ {
		var list []release
		var err error
		if selector == "latest" {
			err = metadata(ctx, client, fmt.Sprintf("%s?per_page=100&page=%d", releasesURL, page), &list)
		} else {
			var r release
			err = metadata(ctx, client, releasesURL+"/tags/"+selector, &r)
			if err == nil && r.Tag != selector {
				err = errors.New("GitHub returned a different release tag")
			}
			list = []release{r}
		}
		if err != nil {
			return "", "", fmt.Errorf("find release %s: %w", selector, err)
		}
		for _, r := range list {
			if selector == "latest" && r.Prerelease {
				continue
			}
			name, err := r.choose(runtime.GOOS, cpu)
			if err != nil {
				return "", "", err
			}
			if name == "" {
				continue
			}
			path, err := location(dest, r.Tag)
			if err != nil {
				return "", "", err
			}
			err = stage(ctx, client, r.Tag, name, path)
			if err == nil {
				return r.Tag, path, nil
			}
			if selector == "latest" && errors.Is(err, errArchitecture) && macName.MatchString(name) {
				kind := macName.FindStringSubmatch(name)[1]
				if kind == "" || kind == "universal" {
					continue
				}
			}
			return "", "", err
		}
		if len(list) < 100 {
			break
		}
	}
	return "", "", fmt.Errorf("no compatible %s %s distribution with SHA-256 for %s", runtime.GOOS, cpu, selector)
}

func checkRedirect(req *http.Request, via []*http.Request) error {
	u := req.URL
	if len(via) < 5 && u.Scheme == "https" && u.User == nil {
		switch u.Host {
		case "release-assets.githubusercontent.com", "objects.githubusercontent.com":
			if via[0].URL.Host == "github.com" {
				return nil
			}
		case "github.com":
			if strings.HasPrefix(u.Path, "/AdaEngine/Ada/releases/download/") {
				return nil
			}
		}
	}
	return errors.New("unexpected release redirect")
}

func fetch(ctx context.Context, client *http.Client, address string, w io.Writer, limit int64) error {
	req, err := http.NewRequestWithContext(ctx, "GET", address, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "Ada-Studio-CLI")
	resp, err := client.Do(req)
	if err != nil {
		var e *url.Error
		if errors.As(err, &e) {
			return e.Err
		}
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == 403 || resp.StatusCode == 429 {
		return fmt.Errorf("GitHub denied access or rate limited this request (HTTP %d), retry later", resp.StatusCode)
	}
	if resp.StatusCode != 200 {
		return fmt.Errorf("GitHub HTTP %d for %s", resp.StatusCode, req.URL.Path)
	}
	n, err := io.Copy(w, io.LimitReader(resp.Body, limit+1))
	if n > limit {
		return errors.New("response exceeds size limit")
	}
	return err
}

func metadata(ctx context.Context, client *http.Client, address string, value any) error {
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	var buf bytes.Buffer
	if err := fetch(ctx, client, address, &buf, 16<<20); err != nil {
		return err
	}
	return json.Unmarshal(buf.Bytes(), value)
}

func download(ctx context.Context, client *http.Client, tag, name, path string) error {
	// Build the URL from validated names. Never follow URLs supplied in asset metadata.
	address := "https://github.com/AdaEngine/Ada/releases/download/" + tag + "/" + name
	var digest bytes.Buffer
	if err := fetch(ctx, client, address+".sha256", &digest, 4096); err != nil {
		return err
	}
	fields := strings.Fields(digest.String())
	if len(fields) != 2 || len(fields[0]) != 64 || strings.TrimPrefix(fields[1], "*") != name {
		return errors.New("invalid SHA-256 sidecar")
	}
	file, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	hash := sha256.New()
	err = fetch(ctx, client, address, io.MultiWriter(file, hash), maxArchive)
	closeErr := file.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	if !strings.EqualFold(fields[0], fmt.Sprintf("%x", hash.Sum(nil))) {
		return errors.New("SHA-256 mismatch")
	}
	return nil
}
