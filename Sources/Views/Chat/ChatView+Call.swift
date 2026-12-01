import UIKit
import SwiftUI

/// The Start Call control, its sheet wiring helpers and call-mode recovery.
/// Split from `ChatView.swift` so both files stay short.
extension ChatView {
    /// A call is the hands-free version of the same talker conversation.
    var callButton: some View {
        Button {
            voice.cancel()
            recoverUnsentVoice()
            startCall()
        } label: {
            Image(systemName: "phone.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Start call")
        .accessibilityHint("Hands-free voice call with Slaw Bot")
    }

    /// Creates the session once per chat, then opens the call screen. Reusing
    /// the session keeps one CallKit provider for the app instead of a new one
    /// on every call.
    func startCall() {
        let session = call ?? CallSession()
        session.makeClient = { [app] in app.voiceClient }
        session.onTurn = { [chat] prompt, reply in
            chat.appendVoiceTurn(prompt: prompt, reply: reply)
        }
        call = session
        showCall = true
    }

    /// Leaves call mode: close the screen, then release the audio stack. The
    /// session object stays until the next call so the cover does not lose its
    /// content while it dismisses.
    func closeCall() {
        showCall = false
        endCall()
    }

    /// Ends the call and releases the audio stack, so nothing lingers.
    func endCall() {
        call?.teardown(.appClosed)
    }

    /// Drops the call session when the chat itself goes away.
    func releaseCall() {
        call?.teardown(.appClosed)
        call = nil
    }

    /// Moves a call transcript the backend refused back into the text box.
    func recoverUnsentCall() {
        guard let text = call?.takeUnsentTranscript() else { return }
        draft = draft.isEmpty ? text : text + "\n" + draft
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
