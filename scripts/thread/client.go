// Command thread is the guest client for an Agora thread inbox.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"time"
)

const work = "/home/agent/work"
const cache = "/home/agent/.thread"

type File struct {
	Mode int    `json:"mode"`
	Data []byte `json:"data"`
}
type Tree map[string]*File
type Checkout struct {
	Base  string `json:"base"`
	Files Tree   `json:"files"`
}
type Reply struct {
	Plan   string `json:"plan"`
	State  string `json:"state"`
	Commit string `json:"commit"`
	Output string `json:"output"`
	Reason string `json:"reason"`
	ID     int    `json:"id"`
}

func request(method, path string, value, out any) error {
	config, err := os.ReadFile("/etc/kykeon/thread")
	if err != nil {
		return err
	}
	fields := strings.Fields(string(config))
	if len(fields) != 2 {
		return errors.New("invalid thread configuration")
	}
	var body io.Reader
	if value != nil {
		b, e := json.Marshal(value)
		if e != nil {
			return e
		}
		body = bytes.NewReader(b)
	}
	req, e := http.NewRequest(method, "http://"+fields[0]+path, body)
	if e != nil {
		return e
	}
	req.Header.Set("Authorization", "Bearer "+fields[1])
	client := http.Client{Timeout: 6 * time.Minute, Transport: &http.Transport{DisableKeepAlives: true}}
	resp, e := client.Do(req)
	if e != nil {
		return e
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
		return fmt.Errorf("%s", msg)
	}
	return json.NewDecoder(resp.Body).Decode(out)
}
func localTree() (Tree, error) {
	tree := Tree{}
	err := filepath.WalkDir(work, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		name, e := filepath.Rel(work, path)
		if e != nil {
			return e
		}
		if name == "." {
			return nil
		}
		if d.Name() == ".git" || d.Name() == ".jj" {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if name == "PLAN.md" || name == "GOAL.md" || name == "INSTRUCTIONS.md" {
			return nil
		}
		if d.IsDir() {
			return nil
		}
		info, e := d.Info()
		if e != nil {
			return e
		}
		if !info.Mode().IsRegular() {
			return fmt.Errorf("unsupported workspace file %s", name)
		}
		data, e := os.ReadFile(path)
		if e != nil {
			return e
		}
		mode := 0100644
		if info.Mode()&0111 != 0 {
			mode = 0100755
		}
		tree[name] = &File{mode, data}
		return nil
	})
	return tree, err
}
func delta(before, after Tree) Tree {
	changes := Tree{}
	for n, old := range before {
		if !reflect.DeepEqual(old, after[n]) {
			changes[n] = after[n]
		}
	}
	for n, newFile := range after {
		if before[n] == nil {
			changes[n] = newFile
		}
	}
	return changes
}
func save(path string, data []byte) error {
	f, e := os.CreateTemp(filepath.Dir(path), ".thread-*")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	_, e = f.Write(data)
	closeErr := f.Close()
	if e != nil {
		return e
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}
func remember(c Checkout) error {
	b, e := json.Marshal(c)
	if e != nil {
		return e
	}
	return save(cache+"/checkout", b)
}
func land(args []string) error {
	if len(args) == 2 && args[0] == "--status" {
		var r Reply
		if e := request("GET", "/land/"+args[1], nil, &r); e != nil {
			return e
		}
		fmt.Printf("%d %s %s %s\n%s\n", r.ID, r.State, r.Commit, r.Reason, r.Output)
		return nil
	}
	var old Checkout
	b, e := os.ReadFile(cache + "/checkout")
	if e != nil {
		return e
	}
	if e = json.Unmarshal(b, &old); e != nil {
		return e
	}
	local, e := localTree()
	if e != nil {
		return e
	}
	if len(args) == 1 && args[0] == "--refresh" {
		var latest Checkout
		if e = request("GET", "/checkout", nil, &latest); e != nil {
			return e
		}
		updates := delta(old.Files, latest.Files)
		for n, f := range updates {
			if !reflect.DeepEqual(local[n], old.Files[n]) && !reflect.DeepEqual(local[n], f) {
				prior, mine := old.Files[n], local[n]
				if prior == nil || mine == nil || f == nil {
					return fmt.Errorf("refresh conflict in %s (added or deleted); saved checkout remains intact", n)
				}
				mode := f.Mode
				if mine.Mode != prior.Mode {
					mode = mine.Mode
				}
				var merged struct {
					Data []byte `json:"data"`
				}
				if e = request("POST", "/merge-file", map[string][]byte{"base": prior.Data, "local": mine.Data, "incoming": f.Data}, &merged); e != nil {
					incoming := filepath.Join(cache, "incoming", n)
					if e = os.MkdirAll(filepath.Dir(incoming), 0700); e != nil {
						return e
					}
					if e = save(incoming, f.Data); e != nil {
						return e
					}
					return fmt.Errorf("refresh conflict in %s; incoming version at %s. Save your resolution separately, copy incoming over %s, refresh and reapply your resolution", n, incoming, n)
				}
				updates[n] = &File{Mode: mode, Data: merged.Data}
			}
		}
		for n, f := range updates {
			if f == nil && local[n] != nil {
				if e = os.Remove(filepath.Join(work, n)); e != nil {
					return e
				}
			}
		}
		for n, f := range updates {
			if f == nil {
				continue
			}
			p := filepath.Join(work, n)
			if e = os.MkdirAll(filepath.Dir(p), 0755); e != nil {
				return e
			}
			if e = save(p, f.Data); e != nil {
				return e
			}
			if e = os.Chmod(p, os.FileMode(f.Mode&0777)); e != nil {
				return e
			}
		}
		return remember(latest)
	}
	if len(args) != 3 || args[0] != "--title" {
		return errors.New("usage: land --title TITLE NOTE | --refresh | --status N")
	}
	var r Reply
	if e = request("POST", "/land", map[string]any{"base": old.Base, "changes": delta(old.Files, local), "title": args[1], "note": args[2]}, &r); e != nil {
		return e
	}
	fmt.Printf("land/%d %s %s\n%s\n", r.ID, r.State, r.Commit, r.Output)
	if r.State != "merged" && r.State != "pending" {
		return errors.New("landing failed")
	}
	return remember(Checkout{r.Commit, local})
}
func plan(args []string) error {
	prev, e := os.ReadFile(cache + "/plan")
	if e != nil {
		return e
	}
	local, e := os.ReadFile(work + "/PLAN.md")
	if e != nil {
		return e
	}
	var r Reply
	if len(args) == 0 {
		if e = request("GET", "/plan", nil, &r); e != nil {
			return e
		}
		if !bytes.Equal(prev, local) && string(local) != r.Plan {
			if e = save(cache+"/unsent-plan", local); e != nil {
				return e
			}
			fmt.Fprintln(os.Stderr, "Saved manual edits in "+cache+"/unsent-plan")
		}
	} else {
		payload := map[string]any{"base": string(prev)}
		if len(args) == 1 && args[0] == "push" {
			payload["plan"] = string(local)
		} else {
			if !bytes.Equal(prev, local) {
				return errors.New("manual plan edits present; run plan push first")
			}
			var fresh Reply
			if e = request("GET", "/plan", nil, &fresh); e != nil {
				return e
			}
			// The host compares edits to the last plan the agent saw, while the
			// fetched revision guards the interval between this read and PUT.
			payload["observed"] = fresh.Plan
			payload["args"] = args
			// If the operator edited the same item, the server detects the conflict against prev.
		}
		if e = request("PUT", "/plan", payload, &r); e != nil {
			return e
		}
	}
	if e = save(work+"/PLAN.md", []byte(r.Plan)); e != nil {
		return e
	}
	fmt.Print(r.Plan)
	return save(cache+"/plan", []byte(r.Plan))
}

// wholeTree reads every regular file under root, for a kept workspace or a
// seed repository. Version-control metadata stays in the guest.
func wholeTree(root string) (Tree, error) {
	tree := Tree{}
	err := filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		name, e := filepath.Rel(root, path)
		if e != nil || name == "." {
			return e
		}
		if d.Name() == ".git" || d.Name() == ".jj" {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		info, e := d.Info()
		if e != nil {
			return e
		}
		if d.IsDir() {
			return nil
		}
		if !info.Mode().IsRegular() {
			fmt.Fprintf(os.Stderr, "skipping %s: only regular files are kept\n", name)
			return nil
		}
		data, e := os.ReadFile(path)
		if e != nil {
			return e
		}
		mode := 0100644
		if info.Mode()&0111 != 0 {
			mode = 0100755
		}
		tree[filepath.ToSlash(name)] = &File{mode, data}
		return nil
	})
	return tree, err
}

// keep sends the whole workspace to a thread whose workspace the host keeps.
func keep(args []string) error {
	if len(args) != 0 {
		return errors.New("usage: save")
	}
	tree, e := wholeTree(work)
	if e != nil {
		return e
	}
	var r struct {
		Saved     int      `json:"saved"`
		Conflicts []string `json:"conflicts"`
	}
	if e = request("POST", "/save", map[string]any{"files": tree}, &r); e != nil {
		return e
	}
	fmt.Printf("saved %d files\n", r.Saved)
	for _, c := range r.Conflicts {
		fmt.Println("kept the operator's newer copy of " + c)
	}
	return nil
}

// agora asks the host to run one orchestration command. The host decides
// what is allowed; this side only carries guest files the command names.
func agora(args []string) error {
	payload := map[string]any{"args": args}
	for i := 0; i+1 < len(args); i++ {
		switch args[i] {
		case "--goal":
			data, e := os.ReadFile(args[i+1])
			if e != nil {
				return e
			}
			payload["goal"] = string(data)
		case "--repo":
			if strings.HasPrefix(args[i+1], ".") || strings.HasPrefix(args[i+1], "/") {
				tree, e := wholeTree(args[i+1])
				if e != nil {
					return e
				}
				payload["repo_files"] = tree
			}
		}
	}
	var r struct {
		Status int    `json:"status"`
		Output string `json:"output"`
	}
	if e := request("POST", "/agora", payload, &r); e != nil {
		return e
	}
	fmt.Print(r.Output)
	if r.Output != "" && !strings.HasSuffix(r.Output, "\n") {
		fmt.Println()
	}
	if r.Status != 0 {
		os.Exit(r.Status)
	}
	return nil
}

func run(args []string) error {
	if len(args) == 0 {
		return errors.New("usage: thread plan|land|done|save|agora ...")
	}
	switch args[0] {
	case "plan":
		return plan(args[1:])
	case "land":
		return land(args[1:])
	case "save":
		return keep(args[1:])
	case "agora":
		return agora(args[1:])
	case "done":
		if len(args) == 2 {
			var reply map[string]string
			return request("POST", "/done", map[string]string{"summary": args[1]}, &reply)
		}
	}
	return errors.New("invalid thread command")
}
func main() {
	args := os.Args[1:]
	if name := filepath.Base(os.Args[0]); name == "land" || name == "plan" || name == "save" || name == "agora" {
		args = append([]string{name}, args...)
	}
	if e := run(args); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
