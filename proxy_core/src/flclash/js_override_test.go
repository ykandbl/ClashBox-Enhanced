package main

import (
	"strings"
	"testing"
)

func TestRunJsOverrideOnYaml(t *testing.T) {
	base := []byte("mode: rule\nrules:\n  - MATCH,Proxy\n")
	script := `
function main(config) {
  console.log("injecting custom rule");
  config.rules = config.rules || [];
  config.rules.unshift("DOMAIN-SUFFIX,openai.com,AI");
  return config;
}
`
	out, logs, err := runJsOverrideOnYaml(base, script, "demo")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if len(logs) != 1 || !strings.Contains(logs[0], "injecting custom rule") {
		t.Fatalf("expected console log, got %v", logs)
	}
	if !strings.Contains(string(out), "DOMAIN-SUFFIX,openai.com,AI") {
		t.Fatalf("expected injected rule in output yaml:\n%s", string(out))
	}
}

func TestRunJsOverrideTimeout(t *testing.T) {
	base := []byte("mode: rule\n")
	script := `function main(config) { while (true) {} return config; }`
	_, _, err := runJsOverrideOnYaml(base, script, "demo")
	if err == nil {
		t.Fatalf("expected timeout error for infinite loop")
	}
}
