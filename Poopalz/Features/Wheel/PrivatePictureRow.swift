import OuroHX
import PhotosUI
import SwiftUI

/// A picture for your own log. It's blurred until you tap it, as you may not be alone.
struct PrivatePictureRow: View {
    let entry: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var isChoosing = false
    @State private var isTaking = false
    @State private var chosen: PhotosPickerItem?
    @State private var isShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Private picture")
                .font(.poopalz(.title3))
                .foregroundStyle(Palette.cocoa)
                .accessibilityAddTraits(.isHeader)
            if let picture = model.privatePictures.picture(of: entry) {
                Button { withAnimation(.smooth) { isShown.toggle() } } label: {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .blur(radius: isShown ? 0 : 28, opaque: true)
                        .frame(maxWidth: .infinity, maxHeight: isShown ? 420 : 120)
                        .clipShape(.rect(cornerRadius: 18, style: .continuous))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isShown ? "Your picture" : "Your picture, hidden")
                .accessibilityHint(isShown ? "Hides it" : "Shows it")
                .accessibilityIdentifier("picture.kept")
                OuroButton("Delete it", systemImage: "trash", tone: .destructive, variant: .plain, size: .sm) {
                    model.privatePictures.delete([entry])
                    isShown = false
                }
                .accessibilityIdentifier("picture.delete")
            } else {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take one", systemImage: "camera") { isTaking = true } }
                    Button("Choose one", systemImage: "photo") { isChoosing = true }
                } label: {
                    Label("Add a picture", systemImage: "camera")
                        .font(.poopalz(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.cocoa)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Palette.card, in: .capsule)
                        .overlay(Capsule().strokeBorder(Palette.line))
                }
                .accessibilityIdentifier("picture.add")
            }
            Text("It stays on this phone. Pals and Poopalz never get it, and it isn't backed up, so it goes if the phone does.")
                .font(.poopalz(.footnote, weight: .regular))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .photosPicker(isPresented: $isChoosing, selection: $chosen, matching: .images)
        .onChange(of: chosen) {
            guard let chosen else { return }
            self.chosen = nil
            Task { keep((try? await chosen.loadTransferable(type: Data.self)).flatMap(UIImage.init)) }
        }
        .fullScreenCover(isPresented: $isTaking) { PrivateCamera { keep($0) }.ignoresSafeArea() }
    }

    private func keep(_ image: UIImage?) {
        do {
            guard let image else { throw CocoaError(.fileReadCorruptFile) }
            try model.privatePictures.keep(image, for: entry)
            model.telemetry.count(.keptPicture)
        } catch { toast("That one wouldn't save. Try another?", tone: .destructive) }
    }
}

/// Apple's camera. What it takes goes to the log only, not to Photos.
private struct PrivateCamera: UIViewControllerRepresentable {
    let onTake: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onTake: onTake, close: { dismiss() }) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onTake: (UIImage) -> Void
        let close: () -> Void
        init(onTake: @escaping (UIImage) -> Void, close: @escaping () -> Void) { (self.onTake, self.close) = (onTake, close) }

        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { onTake(image) }
            close()
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) { close() }
    }
}
