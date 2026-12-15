// The portable installer runs without a Studio installation or Swift runtime.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"syscall"
	"time"
)

const usage = "Usage: adastudio install <latest|release-tag> [--destination <path>] [--format text|json]"

var validTag = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._+-]{0,79}$`)

type result struct {
	OK            bool   `json:"ok"`
	Command       string `json:"command"`
	Tag           string `json:"tag,omitempty"`
	InstalledPath string `json:"installedPath,omitempty"`
	Error         string `json:"error,omitempty"`
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	client := &http.Client{Timeout: 10 * time.Minute, CheckRedirect: checkRedirect}
	code := run(ctx, os.Args[1:], client, os.Stdout, os.Stderr)
	stop()
	os.Exit(code)
}

func parse(args []string) (string, string, error) {
	if len(args) < 2 || args[0] != "install" || !validTag.MatchString(args[1]) {
		return "", "", errors.New(usage)
	}
	options := map[string]string{}
	for i := 2; i < len(args); i += 2 {
		key := args[i]
		if i+1 == len(args) || options[key] != "" || args[i+1] == "" || strings.HasPrefix(args[i+1], "--") {
			return "", "", errors.New(usage)
		}
		value := args[i+1]
		if key != "--destination" && !(key == "--format" && (value == "json" || value == "text")) {
			return "", "", errors.New(usage)
		}
		options[key] = value
	}
	dest := options["--destination"]
	if runtime.GOOS == "darwin" && dest != "" && filepath.Ext(filepath.Clean(dest)) != ".app" {
		return "", "", errors.New("set --destination to a new .app path")
	}
	return args[1], dest, nil
}

func run(ctx context.Context, args []string, client *http.Client, out, stderr io.Writer) int {
	if len(args) == 1 && (args[0] == "--help" || args[0] == "help") {
		fmt.Fprintln(out, usage)
		return 0
	}
	asJSON := false
	for i := 1; i < len(args); i++ {
		if args[i-1] == "--format" && args[i] == "json" {
			asJSON = true
		}
	}
	selector, destination, err := parse(args)
	code := 2
	r := result{Command: "install"}
	if err == nil {
		code = 4
		ctx, cancel := context.WithTimeout(ctx, 30*time.Minute)
		defer cancel()
		r.Tag, r.InstalledPath, err = install(ctx, client, selector, destination)
		if err != nil && ctx.Err() != nil {
			err = ctx.Err()
		}
	}
	if err == nil {
		r.OK = true
		code = 0
	} else {
		if errors.Is(err, context.Canceled) {
			code = 130
		}
		r.Error = err.Error()
	}
	if asJSON {
		json.NewEncoder(out).Encode(r)
	} else if r.OK {
		fmt.Fprintf(out, "Installed Ada Studio %s at %s\n", r.Tag, r.InstalledPath)
	} else {
		fmt.Fprintln(stderr, r.Error)
	}
	return code
}

func location(dest, tag string) (string, error) {
	if dest != "" {
		return filepath.Abs(dest)
	}
	home, err := os.UserHomeDir()
	if err != nil || !filepath.IsAbs(home) {
		return "", errors.New("set HOME or specify --destination")
	}
	if runtime.GOOS == "darwin" {
		return filepath.Join(home, "Applications", "Ada Studio "+tag+".app"), nil
	}
	data := os.Getenv("XDG_DATA_HOME")
	if !filepath.IsAbs(data) {
		data = filepath.Join(home, ".local/share")
	}
	return filepath.Join(data, "ada-studio/releases", tag), nil
}

func stage(ctx context.Context, client *http.Client, tag, name, dest string) error {
	if _, err := os.Lstat(dest); err == nil {
		return errors.New("destination already exists, choose another --destination")
	} else if !os.IsNotExist(err) {
		return err
	}
	parent := filepath.Dir(dest)
	if err := os.MkdirAll(parent, 0755); err != nil {
		return err
	}
	work, err := os.MkdirTemp(parent, ".ada-install-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(work)
	archive := filepath.Join(work, "download")
	if err := download(ctx, client, tag, name, archive); err != nil {
		return fmt.Errorf("download %s: %w", name, err)
	}
	root := filepath.Join(work, "Studio")
	if runtime.GOOS == "darwin" {
		root += ".app"
	}
	if err := unpack(ctx, archive, name, root); err != nil {
		return fmt.Errorf("unpack %s: %w", name, err)
	}
	if err := verify(ctx, root); err != nil {
		return fmt.Errorf("verify %s: %w", name, err)
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := publish(root, dest); err != nil {
		return fmt.Errorf("install at %s: %w", dest, err)
	}
	return nil
}
