@testable import SakuraCordCore
import SwiftUI
import UIKit

/// Takes a photo with the camera and adds it to the composer as an attachment.
struct PadCameraCapture: ViewModifier {
    let model: AppModel
    let destination: MessageComposerDestination
    @Binding var isPresented: Bool
    @State private var photo: UIImage?

    func body(content: Content) -> some View {
        // Attaches after the camera has closed, when an error alert can show.
        content.fullScreenCover(isPresented: $isPresented, onDismiss: attachPhoto) {
            CameraPicker {
                photo = $0
                isPresented = false
            }
            .ignoresSafeArea()
        }
    }

    private func attachPhoto() {
        guard let photo else { return }
        self.photo = nil
        Task {
            guard let data = photo.jpegData(compressionQuality: 0.9),
                  let batch = ComposerPromisedFileStorage.makeBatch(writing: data, named: "Photo-\(Int(Date.now.timeIntervalSince1970)).jpg"),
                  await model.addPromisedComposerAttachments(batch, to: destination)
            else {
                model.errorMessage = String(localized: "Couldn’t attach the photo. Please try again.", bundle: #bundle)
                return
            }
        }
    }

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let finished: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finished: (UIImage?) -> Void
        init(finished: @escaping (UIImage?) -> Void) { self.finished = finished }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finished(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finished(nil) }
    }
}
