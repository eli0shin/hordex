import UIKit

/// Pi's prompt in Horde, a terminal app (Eli, 2026-12-26). Words are corrected there with no bar
/// above the keys, as high as in Horde's shells, where nothing is corrected. Code stays as typed,
/// and delete right after a correction takes it back.
extension KeyboardTextTarget {
    /// Horde names the field; for a `/command` or an `@file` it also turns autocorrection off.
    var isPiPrompt: Bool { textContentType?.rawValue == "com.eli0shin.horde.prompt" }
}

@MainActor
extension FullKeyboardEngine {
    /// Delete right after an autocorrection in Pi's prompt, where no strip offers the revert:
    /// what delete and then the strip's revert do elsewhere, in one press. The space or mark goes
    /// and what you typed is back. Only while nothing was typed, deleted or moved since, so
    /// deleting back to an older correction takes letters as anywhere. False when it did nothing.
    func takesBackCorrection() -> Bool {
        guard retroactiveRepair.correctionIsFresh, target.isPiPrompt, (target.selectedText ?? "").isEmpty,
              let before = typingContext else { return false }
        let ending = spacePending ? 0 : 1
        guard autocorrect.revertibleCorrection(before: String(before.dropLast(ending))) != nil else { return false }
        revertCorrection(taking: ending, source: "backspace")
        return true
    }

    /// Whether the word that ends `before` is code in Pi's prompt, which nothing corrects: joined
    /// to a mark prose doesn't join to a word ("$path", "foo(bar", "/omw"), camelCase (elsewhere
    /// "isLinux" becomes "is Linux"), or one of `codeWords`. Autocorrect already leaves what
    /// follows a dot, a dash or an underscore.
    func endsInCode(_ before: String?) -> Bool {
        guard target.isPiPrompt, let before else { return false }
        let run = String(before.reversed().prefix { !$0.isWhitespace }.reversed())
        if run.contains(where: { "/@\\$=<>{}[]|~%&+*^".contains($0) }) || run.dropFirst().contains("(") { return true }
        guard let word = AutocorrectEngine.currentToken(in: before) else { return false }
        if word.dropFirst().contains(where: \.isUppercase), word != word.uppercased() { return true }
        return Self.codeWords.contains(word.lowercased())
    }

    /// `suggestions` for the bar, where Pi's prompt keeps one (a floating iPad keyboard, Tools in the bar): after
    /// code a correction is only offered, not highlighted, as space won't make it.
    func offeringCode(_ suggestions: [KeyboardSuggestion], before: String?) -> [KeyboardSuggestion] {
        guard suggestions.contains(where: \.willAutoReplace), endsInCode(before) else { return suggestions }
        return suggestions.map {
            guard $0.willAutoReplace else { return $0 }
            return KeyboardSuggestion(displayText: $0.displayText, replacement: $0.replacement, kind: .primary(autoReplace: false))
        }
    }

    /// Commands, tools and names in code that autocorrect would read as slips ("npm" became "nom",
    /// "tmux" "tux"). None is a likely slip for an English word. Any other becomes one of your
    /// words once you take its correction back.
    static let codeWords: Set<String> = Set("""
    argc args argv ascii async auth awk aws bool brew bun chmod chown cmd codegen config configs const cors cp cron css \
    csv ctrl ctx curl cwd daemon deno deps dev diff diffs dir dirs dns docker dockerfile dom elif elixir enum enums env \
    envs eslint exec fd fzf gcc gh ghostty git github gitignore golang grep grpc gzip hc herdr hordex homebrew href html \
    http https impl init ip iterm jq js jsonl jsx jwt k8s kubectl kwargs lang lib libs linter linux localhost lockfile ls \
    lsp lua makefile malloc middleware mkdir monorepo mutex mv mypy namespace neovim nginx nix npm npx nvim nvm oauth \
    openssl params parens pid pids pip pnpm postgres printf println proc psql pty pwd py pytest readme redis refactor \
    regex repl repo repos rg rgb rm rmdir rsync rustc rustfmt scp scss sed sh shellcheck src ssd sshd ssl stderr stdin \
    stdlib stdout struct structs subagent subagents submodule sudo svg symlink symlinks sync systemd tailscale tcp \
    testflight tls tmp tmux toml tsc tsconfig tsx tty tui tuple typedef typescript udp uint uid unix untracked usize usr \
    utf utils uuid uv vec vim vite vitest vm vscode wasm webhook webpack websocket wget worktree worktrees xargs xcode \
    xcodebuild xcodegen xcrun xml yaml yml zig zsh zshrc
    """.split(separator: " ").map(String.init))
}
