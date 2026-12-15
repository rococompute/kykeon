// Command thread is the guest client for an Agora thread inbox.
package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"time"
)

const work = "/home/agent/work"

var cache = "/home/agent/.thread"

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

// Plan, landing, and completion calls are interactive. One deadline covers
// the whole command, including response bodies and both phases of a plan edit.
// A landing with CI returns once the host has recorded it.
const controlTimeout = 3 * time.Second

func transportTimeout(ctx context.Context) (time.Duration, error) {
	deadline, ok := ctx.Deadline()
	if !ok {
		return controlTimeout, nil
	}
	remaining := time.Until(deadline)
	if remaining <= 0 {
		return 0, context.DeadlineExceeded
	}
	return remaining, nil
}

func requestContext(ctx context.Context, method, path string, value, out any) error {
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
	return inboxRequest(ctx, "http://"+fields[0]+path, fields[1], method, body, out)
}

func inboxRequest(ctx context.Context, url, token, method string, body io.Reader, out any) error {
	timeout, err := transportTimeout(ctx)
	if err != nil {
		return err
	}
	req, e := http.NewRequestWithContext(ctx, method, url, body)
	if e != nil {
		return e
	}
	req.Header.Set("Authorization", "Bearer "+token)
	client := http.Client{Timeout: timeout, Transport: &http.Transport{DisableKeepAlives: true}}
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

type pendingLanding struct {
	ID    int  `json:"id"`
	Files Tree `json:"files"`
}

func settleLanding(r Reply, local Tree) error {
	fmt.Printf("land/%d %s %s\n%s\n", r.ID, r.State, r.Commit, r.Output)
	switch r.State {
	case "ci":
		saved, err := json.Marshal(pendingLanding{ID: r.ID, Files: local})
		if err != nil {
			return err
		}
		if err = save(cache+"/landing", saved); err != nil {
			return err
		}
		fmt.Printf("CI is running. Run land --status %d and wait until it leaves ci before landing again.\n", r.ID)
		return nil
	case "pending", "merged":
		return remember(Checkout{Base: r.Commit, Files: local})
	default:
		return errors.New("landing failed")
	}
}

func settleStatus(r Reply) error {
	fmt.Printf("%d %s %s %s\n%s\n", r.ID, r.State, r.Commit, r.Reason, r.Output)
	saved, err := os.ReadFile(cache + "/landing")
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var pending pendingLanding
	if json.Unmarshal(saved, &pending) != nil || pending.ID != r.ID || r.State == "ci" {
		return nil
	}
	if r.State == "pending" || r.State == "merged" {
		if err = remember(Checkout{Base: r.Commit, Files: pending.Files}); err != nil {
			return err
		}
	}
	return os.Remove(cache + "/landing")
}

func land(args []string) error {
	ctx, cancel := context.WithTimeout(context.Background(), controlTimeout)
	defer cancel()
	if len(args) == 1 && args[0] == "--status" {
		var items []struct {
			Reply
			Title string
		}
		if err := requestContext(ctx, "GET", "/land", nil, &items); err != nil {
			return err
		}
		if len(items) == 0 {
			fmt.Println("No landings recorded.")
		}
		for _, item := range items {
			fmt.Printf("land/%d %s %s %s\n", item.ID, item.State, item.Commit, item.Title)
		}
		return nil
	}
	if len(args) == 2 && args[0] == "--status" {
		var r Reply
		if e := requestContext(ctx, "GET", "/land/"+args[1], nil, &r); e != nil {
			return e
		}
		return settleStatus(r)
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
		if e = requestContext(ctx, "GET", "/checkout", nil, &latest); e != nil {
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
				if e = requestContext(ctx, "POST", "/merge-file", map[string][]byte{"base": prior.Data, "local": mine.Data, "incoming": f.Data}, &merged); e != nil {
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
		return errors.New("usage: land --title TITLE NOTE | --refresh | --status [N]")
	}
	var r Reply
	if e = requestContext(ctx, "POST", "/land", map[string]any{"base": old.Base, "changes": delta(old.Files, local), "title": args[1], "note": args[2]}, &r); e != nil {
		return fmt.Errorf("land: %w; run land --status to check for a recorded landing before resubmitting", e)
	}
	return settleLanding(r, local)
}
func plan(args []string) error {
	ctx, cancel := context.WithTimeout(context.Background(), controlTimeout)
	defer cancel()
	prev, e := os.ReadFile(cache + "/plan")
	if e != nil {
		return e
	}
	local, e := os.ReadFile(work + "/PLAN.md")
	if e != nil {
		return e
	}
	var r Reply
	var completingTask bool
	if len(args) == 0 {
		if e = requestContext(ctx, "GET", "/plan", nil, &r); e != nil {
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
			if e = requestContext(ctx, "GET", "/plan", nil, &fresh); e != nil {
				return e
			}
			// The host compares edits to the last plan the agent saw, while the
			// fetched revision guards the interval between this read and PUT.
			payload["observed"] = fresh.Plan
			payload["args"] = args
			completingTask = len(args) == 2 && args[0] == "done" && strings.Contains(fresh.Plan, "\n- [ ] ")
			// If the operator edited the same item, the server detects the conflict against prev.
		}
		if e = requestContext(ctx, "PUT", "/plan", payload, &r); e != nil {
			return fmt.Errorf("plan update: %w; run plan to inspect the saved items before retrying", e)
		}
	}
	if e = save(work+"/PLAN.md", []byte(r.Plan)); e != nil {
		return e
	}
	fmt.Print(r.Plan)
	if e = save(cache+"/plan", []byte(r.Plan)); e != nil {
		return e
	}
	if completingTask && !strings.Contains(r.Plan, "\n- [ ] ") {
		fmt.Println(`If this was your last task, run thread done "<summary>"`)
	}
	return nil
}

// stopHook asks for one more pass even when the agent forgot to create a plan
// item. Avoid an inbox request here: the agent may be reporting an outage.
func stopHook(input io.Reader, output io.Writer) error {
	var event struct {
		Active     *bool  `json:"stop_hook_active"`
		GrokActive *bool  `json:"stopHookActive"`
		Reason     string `json:"reason"`
		Subagent   string `json:"subagentType"`
	}
	if err := json.NewDecoder(input).Decode(&event); err != nil {
		return err
	}
	active := event.Active
	if active == nil {
		active = event.GrokActive
	}
	reply := map[string]string{}
	// Grok also emits Stop during session shutdown.
	if active != nil && !*active && event.Subagent == "" && (event.Reason == "" || event.Reason == "end_turn") {
		reply["decision"] = "block"
		reply["reason"] = `If a plan or thread command is in a background terminal, collect its exit status and output first. Run plan to check what Agora recorded before repeating any change. For each completed item, run plan done N and verify it succeeded. If land printed ci, run land --status N until it leaves ci before landing again. If the goal is met, run thread done "<summary>" with your result. If a command is stuck or you need operator input, report the blocker and leave the thread open.`
	}
	return json.NewEncoder(output).Encode(reply)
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

// A save carries up to 48 MiB of workspace; an agora command runs on the host
// for at most 600 seconds. Neither fits the interactive control deadline.
const (
	saveTimeout  = 2 * time.Minute
	agoraTimeout = 11 * time.Minute
)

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
	ctx, cancel := context.WithTimeout(context.Background(), saveTimeout)
	defer cancel()
	if e = requestContext(ctx, "POST", "/save", map[string]any{"files": tree}, &r); e != nil {
		return e
	}
	fmt.Printf("saved %d files\n", r.Saved)
	for _, c := range r.Conflicts {
		fmt.Println("kept the operator's newer copy of " + c)
	}
	return nil
}

// Market guests use the same authenticated length-prefixed workspace service
// for both durable and per-turn participants. Only the query verb is exposed.
func marketDatabase(config []byte, args []string) error {
	if len(args) != 4 || args[0] != "db" || args[1] != "query" || len(args[3]) > 65536 {
		return errors.New("usage: agora db query NAME SQL")
	}
	fields := strings.Fields(string(config))
	if len(fields) != 2 {
		return errors.New("invalid market database configuration")
	}
	conn, err := net.DialTimeout("tcp", fields[0], 5*time.Second)
	if err != nil {
		return err
	}
	defer conn.Close()
	if err = conn.SetDeadline(time.Now().Add(30 * time.Second)); err != nil {
		return err
	}
	var payload bytes.Buffer
	put := func(n int) { payload.Write(binary.BigEndian.AppendUint32(nil, uint32(n))) }
	values := []string{"db", fields[1], "query", args[2], args[3]}
	put(len(values))
	for _, value := range values {
		put(len(value))
		payload.WriteString(value)
	}
	frame := binary.BigEndian.AppendUint32(nil, uint32(payload.Len()))
	if _, err = conn.Write(append(frame, payload.Bytes()...)); err != nil {
		return err
	}
	var size uint32
	if err = binary.Read(conn, binary.BigEndian, &size); err != nil {
		return err
	}
	if size > 2<<20 {
		return errors.New("oversized database reply")
	}
	data := make([]byte, size)
	if _, err = io.ReadFull(conn, data); err != nil {
		return err
	}
	if len(data) < 4 || binary.BigEndian.Uint32(data) != 2 {
		return errors.New("invalid database reply")
	}
	data = data[4:]
	var reply []string
	for i := 0; i < 2; i++ {
		if len(data) < 4 {
			return errors.New("short database reply")
		}
		n := int(binary.BigEndian.Uint32(data))
		data = data[4:]
		if n > len(data) {
			return errors.New("short database field")
		}
		reply = append(reply, string(data[:n]))
		data = data[n:]
	}
	if len(data) != 0 || reply[0] != "ok" {
		return errors.New(reply[1])
	}
	fmt.Println(strings.TrimSpace(reply[1]))
	return nil
}

// agora asks the host to run one orchestration command. The host decides
// what is allowed; this side only carries guest files the command names.
func mailCommand(args []string) error {
	const usage = "usage: agora mail notifications [on|off] | inbox | read TURN | arrival | send RECIPIENT SUBJECT BODY REQUEST_ID [IN_REPLY_TO]"
	if len(args) == 0 {
		return errors.New(usage)
	}
	operation := args[0]
	data := map[string]any{}
	switch operation {
	case "notifications":
		if len(args) == 2 && (args[1] == "on" || args[1] == "off") {
			data["enabled"] = args[1] == "on"
		} else if len(args) != 1 {
			return errors.New(usage)
		}
	case "inbox", "arrival":
		if len(args) != 1 {
			return errors.New(usage)
		}
	case "send":
		if len(args) != 5 && len(args) != 6 {
			return errors.New(usage)
		}
		data["recipient"], data["subject"], data["body"], data["request_id"] = args[1], args[2], args[3], args[4]
		if len(args) == 6 {
			data["in_reply_to"] = args[5]
		}
	case "read", "ack-arrival":
		if len(args) != 2 {
			return errors.New(usage)
		}
		data["turn"] = args[1]
	default:
		return errors.New(usage)
	}
	var result map[string]any
	ctx, cancel := context.WithTimeout(context.Background(), controlTimeout)
	defer cancel()
	if err := requestContext(ctx, "POST", "/pi-mail/"+operation, data, &result); err != nil {
		return err
	}
	if operation == "arrival" {
		if len(result) == 0 {
			return nil
		}
		turn, ok := result["turn"].(string)
		if !ok || len(turn) != 32 || strings.Trim(turn, "0123456789abcdef") != "" {
			return errors.New("invalid arrival ID")
		}
		fmt.Println(turn)
	}
	return json.NewEncoder(os.Stdout).Encode(result)
}

func agora(args []string) error {
	config, err := os.ReadFile("/etc/kykeon/market-db")
	if err == nil {
		return marketDatabase(config, args)
	}
	if !errors.Is(err, os.ErrNotExist) {
		return err
	}
	if len(args) > 0 && args[0] == "mail" {
		return mailCommand(args[1:])
	}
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
	ctx, cancel := context.WithTimeout(context.Background(), agoraTimeout)
	defer cancel()
	if e := requestContext(ctx, "POST", "/agora", payload, &r); e != nil {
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
	case "run-kept":
		if len(args) < 2 {
			return errors.New("missing kept workspace command")
		}
		child := exec.Command(args[1], args[2:]...)
		child.Stdin, child.Stdout, child.Stderr = os.Stdin, os.Stdout, os.Stderr
		err := child.Run()
		if child.ProcessState == nil {
			return err
		}
		if saveErr := keep(nil); saveErr != nil {
			return fmt.Errorf("workspace checkpoint: %w", saveErr)
		}
		return err
	case "stop-hook":
		return stopHook(os.Stdin, os.Stdout)
	case "gremlin-submit":
		var review struct {
			Base  string            `json:"base"`
			Files map[string]string `json:"files"`
		}
		if err := json.NewDecoder(io.LimitReader(os.Stdin, 4<<20)).Decode(&review); err != nil {
			return err
		}
		var receipt map[string]any
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		return requestContext(ctx, "POST", "/gremlin-submit", review, &receipt)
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
			ctx, cancel := context.WithTimeout(context.Background(), controlTimeout)
			defer cancel()
			if err := requestContext(ctx, "POST", "/done", map[string]string{"summary": args[1]}, &reply); err != nil {
				return fmt.Errorf("thread completion: %w; check the thread state before retrying", err)
			}
			return nil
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
