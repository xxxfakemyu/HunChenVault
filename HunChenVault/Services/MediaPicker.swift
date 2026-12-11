import UIKit
import PhotosUI
import UniformTypeIdentifiers

/// 用 UIKit 直接 present 选择器。
/// SwiftUI 的 PhotosPicker 关不干净时会留一层透明遮罩，挡住整个设置页的点击。
final class MediaPicker: NSObject {
    static let shared = MediaPicker()

    private var docCompletion: (([URL]) -> Void)?
    private var photoCompletion: ((UIImage?) -> Void)?
    private var docVC: UIDocumentPickerViewController?
    private var photoVC: PHPickerViewController?

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
            ?? scenes.flatMap { $0.windows }.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    func pickDocuments(types: [UTType], completion: @escaping ([URL]) -> Void) {
        guard let host = Self.topViewController() else { return }
        docCompletion = completion
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        vc.allowsMultipleSelection = false
        vc.shouldShowFileExtensions = true
        vc.delegate = self
        docVC = vc
        host.present(vc, animated: true)
    }

    func pickPhoto(completion: @escaping (UIImage?) -> Void) {
        guard let host = Self.topViewController() else { return }
        photoCompletion = completion
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 1
        let vc = PHPickerViewController(configuration: config)
        vc.delegate = self
        photoVC = vc
        host.present(vc, animated: true)
    }
}

extension MediaPicker: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let done = docCompletion
        docCompletion = nil
        docVC = nil
        done?(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        docCompletion = nil
        docVC = nil
    }
}

extension MediaPicker: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else {
            let done = photoCompletion
            photoCompletion = nil
            photoVC = nil
            done?(nil)
            return
        }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            DispatchQueue.main.async {
                let done = self?.photoCompletion
                self?.photoCompletion = nil
                self?.photoVC = nil
                done?(object as? UIImage)
            }
        }
    }
}