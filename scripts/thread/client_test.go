package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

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
				!strings.Contains(reply["reason"], "thread done")) {
				t.Fatalf("missing thread completion reminder: %v", reply)
			}
		})
	}
}
