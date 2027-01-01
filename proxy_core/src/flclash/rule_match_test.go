package main

import "testing"

func TestNormalizeRuleTarget(t *testing.T) {
	cases := []struct {
		input    string
		wantHost string
		wantPort uint16
	}{
		{"https://chatgpt.com/backend-api/conversation", "chatgpt.com", 0},
		{"api.openai.com:8443", "api.openai.com", 8443},
		{"[2606:4700:4700::1111]:443", "2606:4700:4700::1111", 443},
		{"2606:4700:4700::1111", "2606:4700:4700::1111", 0},
		{"  1.1.1.1  ", "1.1.1.1", 0},
		{"", "", 0},
	}
	for _, tc := range cases {
		host, port := normalizeRuleTarget(tc.input)
		if host != tc.wantHost || port != tc.wantPort {
			t.Fatalf("normalizeRuleTarget(%q) = (%q, %d), want (%q, %d)",
				tc.input, host, port, tc.wantHost, tc.wantPort)
		}
	}
}
