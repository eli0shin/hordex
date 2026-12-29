import UIKit

extension KeyboardViewController {
    func connectLocalDictation() {
        localDictation.corrections = {
            let language = LanguageLearning.dictationCode(LanguageSettings().effectiveDictationLanguage)
            return TypingJournal.sharedIfEnabled()?.dictationCorrections(language: language) ?? []
        }
        localDictation.currentDocument = { [weak self] in self?.currentDocument }
        localDictation.liveText = viewModel.liveText
        localDictation.onPhaseChange = { [weak self] in
            guard let self, self.isShown, !self.isSyncingFromBridge else { return }
            self.syncFromBridge(animated: true)
        }
        localDictation.onCaptureUnavailable = { [weak self] in
            guard let self else { return }
            // Lockdown Mode: the tap says why, with Open Hex, and the next one goes to Hex.
            self.syncLocalDictationAvailability(access: self.dictationAccess(now: Date().timeIntervalSince1970))
            self.viewModel.showDictationBlock(.webCapture)
        }
        localDictation.onTakenOver = { [weak self] in
            guard let self else { return }
            self.localDictation = KeyboardLocalDictation()
            self.connectLocalDictation()
        }
    }

    /// iOS replaced the keyboard as the phone turned: this one goes on with the recording the one
    /// before it was making.
    func takeOverHiddenRecording() {
        guard isShown, viewIfLoaded?.window != nil, !localDictation.isActive,
              let left = KeyboardLocalDictation.takeHiddenRecording(appearance: appearance) else { return }
        localDictation = left
        connectLocalDictation()
        left.showLiveWords(in: viewModel.liveText)
        left.keyboardReturned(in: view)
    }
}
