package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestTransportTimeoutFollowsContext(t *testing.T) {
	timeout, err := transportTimeout(context.Background())
	if err != nil || timeout != controlTimeout {
		t.Fatalf("call without a deadline got %s %v", timeout, err)
	}
	expired, cancel := context.WithTimeout(context.Background(), time.Millisecond)
	defer cancel()
	time.Sleep(5 * time.Millisecond)
	if _, err = transportTimeout(expired); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("expired context got %v", err)
	}
	bounded, cancelBounded := context.WithTimeout(context.Background(), time.Second)
	defer cancelBounded()
	timeout, err = transportTimeout(bounded)
	if err != nil || timeout <= 0 || timeout > time.Second {
		t.Fatalf("remaining deadline got %s %v", timeout, err)
	}
}

func useCache(t *testing.T) {
	t.Helper()
	previous := cache
	cache = t.TempDir()
	t.Cleanup(func() { cache = previous })
}

func readCheckout(t *testing.T) Checkout {
	t.Helper()
	body, err := os.ReadFile(cache + "/checkout")
	if err != nil {
		t.Fatal(err)
	}
	var stored Checkout
	if err = json.Unmarshal(body, &stored); err != nil {
		t.Fatal(err)
	}
	return stored
}

func TestLandingCiWaitsForStatusBeforeAdvancingCheckout(t *testing.T) {
	useCache(t)
	local := Tree{"a": {Mode: 0100644, Data: []byte("new")}}
	if err := remember(Checkout{Base: "base", Files: Tree{"a": {Mode: 0100644, Data: []byte("old")}}}); err != nil {
		t.Fatal(err)
	}
	if err := settleLanding(Reply{ID: 2, State: "ci", Commit: "abc"}, local); err != nil {
		t.Fatal(err)
	}
	if got := readCheckout(t); got.Base != "base" {
		t.Fatalf("checkout advanced while CI was running: %+v", got)
	}
	if err := settleStatus(Reply{ID: 1, State: "pending", Commit: "other"}); err != nil {
		t.Fatal(err)
	}
	if got := readCheckout(t); got.Base != "base" {
		t.Fatalf("status for another landing advanced the checkout: %+v", got)
	}
	if err := settleStatus(Reply{ID: 2, State: "pending", Commit: "abc"}); err != nil {
		t.Fatal(err)
	}
	got := readCheckout(t)
	if got.Base != "abc" || string(got.Files["a"].Data) != "new" {
		t.Fatalf("status did not adopt the recorded landing: %+v", got)
	}
	if _, err := os.Stat(cache + "/landing"); !os.IsNotExist(err) {
		t.Fatalf("recorded landing was kept after it finished: %v", err)
	}
}

func TestFailedLandingKeepsThePreviousCheckout(t *testing.T) {
	useCache(t)
	if err := remember(Checkout{Base: "base", Files: Tree{}}); err != nil {
		t.Fatal(err)
	}
	if err := settleLanding(Reply{ID: 4, State: "ci", Commit: "bad"}, Tree{}); err != nil {
		t.Fatal(err)
	}
	if err := settleStatus(Reply{ID: 4, State: "failed", Commit: "bad", Output: "exit 1"}); err != nil {
		t.Fatal(err)
	}
	if got := readCheckout(t); got.Base != "base" {
		t.Fatalf("failed landing replaced the checkout: %+v", got)
	}
}

func TestFinishedLandingRemembersImmediately(t *testing.T) {
	useCache(t)
	local := Tree{"a": {Mode: 0100644, Data: []byte("done")}}
	if err := settleLanding(Reply{ID: 1, State: "merged", Commit: "tip"}, local); err != nil {
		t.Fatal(err)
	}
	got := readCheckout(t)
	if got.Base != "tip" || string(got.Files["a"].Data) != "done" {
		t.Fatalf("merged landing was not remembered: %+v", got)
	}
}

func TestInboxDeadlineWhileReadingReply(t *testing.T) {
	var requests atomic.Int32
	release := make(chan struct{})
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		w.WriteHeader(http.StatusOK)
		w.(http.Flusher).Flush()
		<-release
	}))
	defer server.Close()
	defer close(release)
	ctx, cancel := context.WithTimeout(context.Background(), 250*time.Millisecond)
	defer cancel()
	var reply Reply
	err := inboxRequest(ctx, server.URL, "fixture", http.MethodPut, strings.NewReader("{}"), &reply)
	if !errors.Is(err, context.DeadlineExceeded) || requests.Load() != 1 {
		t.Fatalf("expected one request and a bounded wait for its body, got %d requests and %v", requests.Load(), err)
	}
}

func TestStopHook(t *testing.T) {
	for _, tc := range []struct {
		input string
		nudge bool
	}{
		{`{"stop_hook_active":false}`, true},
		{`{"stop_hook_active":true}`, false},
		{`{"stopHookActive":false}`, true},
		{`{"stopHookActive":true}`, false},
		{`{"stopHookActive":false,"reason":"shutdown"}`, false},
		{`{"stopHookActive":false,"reason":"end_turn","subagentType":"reviewer"}`, false},
		{`{}`, false},
	} {
		t.Run(tc.input, func(t *testing.T) {
			var out bytes.Buffer
			if err := stopHook(strings.NewReader(tc.input), &out); err != nil {
				t.Fatal(err)
			}
			var reply map[string]string
			if err := json.Unmarshal(out.Bytes(), &reply); err != nil {
				t.Fatal(err)
			}
			if !tc.nudge && len(reply) != 0 {
				t.Fatalf("expected to allow the stop, got %v", reply)
			}
			if tc.nudge && (reply["decision"] != "block" || !strings.Contains(reply["reason"], "plan done N") ||
				!strings.Contains(reply["reason"], "thread done") || !strings.Contains(reply["reason"], "land --status")) {
				t.Fatalf("missing thread completion reminder: %v", reply)
			}
		})
	}
}
