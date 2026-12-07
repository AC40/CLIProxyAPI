package registry

import "strings"

// UnregisteredPassthroughProvider returns the provider that serves model when
// no provider has registered it, or "" when model is not passed through.
//
// Fork addition (AC40/CLIProxyAPI, branch bp-deploy): new upstream models work
// before the remote model catalog lists them. The upstream itself rejects
// unknown IDs.
//
//	claude-*            -> claude      (Claude OAuth)
//	gpt-*, o<digit>*    -> codex       (ChatGPT/Codex OAuth)
//	gemini-*            -> antigravity (Google OAuth; Gemini CLI login was removed upstream)
func UnregisteredPassthroughProvider(model string) string {
	m := strings.ToLower(strings.TrimSpace(model))
	provider := ""
	switch {
	case strings.HasPrefix(m, "claude-"):
		provider = "claude"
	case strings.HasPrefix(m, "gpt-"), len(m) > 1 && m[0] == 'o' && m[1] >= '0' && m[1] <= '9':
		provider = "codex"
	case strings.HasPrefix(m, "gemini-"):
		provider = "antigravity"
	default:
		return ""
	}
	if len(GetGlobalRegistry().GetModelProviders(m)) > 0 {
		return ""
	}
	return provider
}

// IsPassthroughModelFor reports whether provider serves the unregistered model.
func IsPassthroughModelFor(provider, model string) bool {
	p := UnregisteredPassthroughProvider(model)
	return p != "" && strings.EqualFold(strings.TrimSpace(provider), p)
}
