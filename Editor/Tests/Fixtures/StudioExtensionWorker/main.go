// Test-only, provider-independent native worker for the signed extension host.
package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

type jobRequest struct {
	ProtocolVersion int    `json:"protocolVersion"`
	JobID           string `json:"jobID"`
	Parameters      struct {
		Custom string `json:"custom"`
		Marker string `json:"marker"`
	} `json:"parameters"`
	Binding struct {
		SourceAsset string `json:"sourceAsset"`
		Nodes       []struct {
			ID string `json:"id"`
		} `json:"nodes"`
	} `json:"binding"`
}

func main() {
	if len(os.Args) == 3 && os.Args[1] == "--descendant" {
		time.Sleep(2 * time.Second)
		if err := os.WriteFile(os.Args[2], []byte("descendant survived"), 0600); err != nil {
			os.Exit(1)
		}
		return
	}
	if len(os.Args) != 2 || !filepath.IsAbs(os.Args[1]) {
		os.Exit(2)
	}
	requestPath := os.Args[1]
	data, err := os.ReadFile(requestPath)
	var request jobRequest
	if err != nil || json.Unmarshal(data, &request) != nil || request.ProtocolVersion != 3 ||
		request.Binding.SourceAsset != "" || len(request.Binding.Nodes) != 1 || request.Parameters.Custom != "Two steps" {
		os.Exit(2)
	}
	result := map[string]any{"protocolVersion": request.ProtocolVersion, "jobID": request.JobID}
	if request.Parameters.Marker != "" {
		self, err := os.Executable()
		if err != nil {
			os.Exit(2)
		}
		child := exec.Command(self, "--descendant", request.Parameters.Marker)
		child.Stdout = os.Stdout
		child.Stderr = os.Stderr
		if err := child.Start(); err != nil {
			os.Exit(2)
		}
		result["status"] = "fixtureChildStarted"
		_ = json.NewEncoder(os.Stdout).Encode(result)
		_ = child.Wait()
		return
	}

	track := map[string]any{
		"id": "root-motion", "nodeID": request.Binding.Nodes[0].ID, "channel": "translation", "interpolation": "linear",
		"keys": []map[string]any{
			{"id": "first", "time": 0, "value": []int{0, 0, 0}},
			{"id": "last", "time": 1, "value": []int{0, 0, 1}},
		},
	}
	result["clip"] = map[string]any{"id": "generated-clip", "name": "Fixture motion", "duration": 1, "repeats": true, "tracks": []any{track}}
	clip, err := json.Marshal(result)
	if err != nil || os.WriteFile(filepath.Join(filepath.Dir(requestPath), "clip.json"), clip, 0600) != nil {
		os.Exit(2)
	}
	delete(result, "clip")
	result["status"] = "completed"
	_ = json.NewEncoder(os.Stdout).Encode(result)
}
