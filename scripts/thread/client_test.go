package main

import (
	"bytes"
	"encoding/json"
	"strings"
	"testing"
)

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
