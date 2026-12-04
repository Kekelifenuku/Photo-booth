import MessageUI
import SwiftUI
import UIKit

enum BoothFeedbackContact {
    static let email = "fenuku.kekeli8989@gmail.com"
}

struct BoothFeedbackMailComposer: UIViewControllerRepresentable {
    @Binding var isPresented: Bool

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.setToRecipients([BoothFeedbackContact.email])
        composer.setSubject("Photo Booth feedback")
        composer.setMessageBody("Hi,\n\nI’d like to share feedback about Photo Booth:\n\n", isHTML: false)
        composer.mailComposeDelegate = context.coordinator
        return composer
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: { isPresented = false })
    }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            controller.dismiss(animated: true, completion: onFinish)
        }
    }
}
