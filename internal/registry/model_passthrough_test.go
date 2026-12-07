package registry

import "testing"

func TestUnregisteredPassthroughProvider(t *testing.T) {
	cases := map[string]string{
		"claude-opus-99-0":        "claude",
		"Claude-Sonnet-99-0":      "claude",
		"gpt-99-nova":             "codex",
		"o9-mini":                 "codex",
		"gemini-99-pro":           "antigravity",
		"opus":                    "",
		"":                        "",
		"anthropic/claude-opus-5": "",
		"llama-4":                 "",
	}
	for model, want := range cases {
		if got := UnregisteredPassthroughProvider(model); got != want {
			t.Errorf("UnregisteredPassthroughProvider(%q) = %q, want %q", model, got, want)
		}
	}
	if !IsPassthroughModelFor("Codex", "gpt-99-nova") || IsPassthroughModelFor("claude", "gpt-99-nova") {
		t.Error("IsPassthroughModelFor mismatch")
	}
}
