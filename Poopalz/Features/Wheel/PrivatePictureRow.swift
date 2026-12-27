import AVFoundation
import OuroHX
import PhotosUI
import SwiftUI

/// A picture for your own log. It's blurred until you tap it, and again when you leave the app, as you may not be alone.
struct PrivatePictureRow: View {
    let entry: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var isChoosing = false
    @State private var isTaking = false
    @State private var isDeleting = false
    @State private var chosen: PhotosPickerItem?
    @State private var isShown = false
    @State private var picture: UIImage?
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Private picture")
                .font(.poopalz(.title3))
                .foregroundStyle(Palette.cocoa)
                .accessibilityAddTraits(.isHeader)
            if model.privatePictures.has(entry) {
                Button { withAnimation(reduceMotion ? nil : .smooth) { isShown.toggle() } } label: {
                    let image = Image(uiImage: picture ?? UIImage()).resizable()
                    if isShown {
                        image.scaledToFit()
                            .clipShape(.rect(cornerRadius: 18, style: .continuous))
                            .frame(maxWidth: .infinity, maxHeight: 420)
                            .contentShape(.rect)
                    } else {
                        Palette.card.frame(height: 120)
                            .overlay { image.scaledToFill().blur(radius: 28, opaque: true) }
                            .overlay {
                                Label("Tap to see it", systemImage: "eye.slash")
                                    .font(.poopalz(.subheadline, weight: .semibold))
                                    .foregroundStyle(Palette.cocoa)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Palette.card, in: .capsule)
                            }
                            .clipShape(.rect(cornerRadius: 18, style: .continuous))
                            .contentShape(.rect)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isShown ? "Your picture" : "Your picture, hidden")
                .accessibilityHint(isShown ? "Hides it" : "Shows it")
                .accessibilityIdentifier("picture.kept")
                OuroButton("Delete it", systemImage: "trash", tone: .destructive, variant: .plain, size: .sm) { isDeleting = true }
                    .accessibilityIdentifier("picture.delete")
            } else {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take one", systemImage: "camera", action: take) }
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
        .ouroConfirmDialog("Delete this picture?", isPresented: $isDeleting, description: "Poopalz can't get it back.",
                           confirmLabel: "Delete picture", tone: .destructive) {
            model.privatePictures.delete([entry])
            (isShown, picture) = (false, nil)
        }
        .photosPicker(isPresented: $isChoosing, selection: $chosen, matching: .images)
        .onChange(of: chosen) {
            guard let chosen else { return }
            self.chosen = nil
            Task { await keep((try? await chosen.loadTransferable(type: Data.self)).flatMap(UIImage.init)) }
        }
        .onChange(of: phase) { if phase != .active { isShown = false } }
        // Again when you're back, because a locked phone can't open it.
        .task(id: [model.privatePictures.changes, phase == .active ? 1 : 0]) {
            if let found = await model.privatePictures.picture(of: entry)?.byPreparingForDisplay() { picture = found }
        }
        .fullScreenCover(isPresented: $isTaking) { PrivateCamera { image in Task { await keep(image) } }.ignoresSafeArea() }
    }

    private func take() {
        guard ![.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) else {
            toast("Turn on Camera for Poopalz in the iPhone's Settings app first.", tone: .destructive)
            return
        }
        isTaking = true
    }

    private func keep(_ image: UIImage?) async {
        do {
            guard let image else { throw CocoaError(.fileReadCorruptFile) }
            try await model.keepPicture(image, for: entry)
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
