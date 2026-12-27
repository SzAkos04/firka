import SwiftUI

/// The year in figures, to share.
struct RecapSummaryPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let again: () -> Void
    @State private var sharing = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.summary, recap), on: on, whole: false) {
                VStack(spacing: 16) {
                    RecapFinaleBoard(content: content).padding(18).modifier(RecapCardGround()).rises(on, after: 0.7)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(RecapShare.spoken(content))
                    let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    buttons {
                        Button { sharing = true } label: { RecapFinaleCapsule(title: "Megosztás", symbol: "square.and.arrow.up", bright: true) }
                            .accessibilityIdentifier("recapShare")
                        Button(action: again) { RecapFinaleCapsule(title: "Újra", symbol: "arrow.counterclockwise") }
                            .accessibilityIdentifier("recapAgain")
                    }
                    .buttonStyle(.plain).rises(on, after: 1.1)
                }
            }
        }
        .sheet(isPresented: $sharing) { RecapFinaleShareSheet(recap: recap) }
    }

    /// The student's own screen: with the average and the subject by the student's own name for it.
    private var content: RecapShare.Content {
        var c = RecapShare.content(.summary, of: recap, grades: true)
        (c.rows, c.reportAverage, c.best) = ([], nil, recap.top.first?.subject.name)
        return c
    }
}

struct RecapFinaleCapsule: View {
    let title: String
    let symbol: String
    var bright = false

    var body: some View {
        Label(title, systemImage: symbol).font(.system(.headline, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(bright ? RecapLook.onGo : RecapLook.fg)
            .background(bright ? RecapLook.go : RecapLook.rail, in: .capsule)
            .contentShape(.capsule)
    }
}

/// Which picture, as it will look, and the system's share sheet.
private struct RecapFinaleShareSheet: View {
    let recap: YearRecap
    @State private var picture = RecapShare.Picture.summary
    /// On from the start; the preview shows what goes out.
    @State private var grades = true
    /// The picture with what is on it: only the one of the present choice can be shared.
    @State private var rendered: (content: RecapShare.Content, image: UIImage)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let content = RecapShare.content(picture, of: recap, grades: grades)
        Group {
            if typeSize.isAccessibilitySize { ScrollView { sheet(content) } } else { sheet(content) }
        }
        .foregroundStyle(RecapLook.fg)
        .presentationBackground(RecapLook.ground[1])
        .task(id: content) {
            // the first one after the sheet has come up, the others after the tapped button has drawn itself
            try? await Task.sleep(for: .milliseconds(rendered == nil ? 400 : 50))
            guard !Task.isCancelled else { return }
            rendered = RecapShare.image(content).map { (content, $0) }
        }
    }

    private func sheet(_ content: RecapShare.Content) -> some View {
        let ready = rendered.flatMap { $0.content == content ? $0.image : nil }
        return VStack(spacing: 14) {
            HStack {
                Text("Mit osztasz meg?").font(.system(.title2, weight: .heavy))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Bezárás")
                .accessibilityIdentifier("recapShareClose")
            }
            let choices = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            choices { ForEach(RecapShare.pictures(recap)) { choice($0) } }
            preview(rendered?.image, content)
            if picture == .summary {
                Toggle("A jegyeim is látszódjanak", isOn: $grades).font(.headline)
                    .accessibilityIdentifier("recapShareGrades")
            }
            share(ready)
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
    }

    private func choice(_ p: RecapShare.Picture) -> some View {
        let title = switch p {
        case .persona: "Személyiség"
        case .top: "Top \(recap.top.count)"
        case .summary: "A tanévem"
        }
        return Button { picture = p } label: {
            Text(title).font(.system(.subheadline, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(p == picture ? RecapLook.onGo : RecapLook.fg)
                .background(p == picture ? RecapLook.go : RecapLook.rail, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(p == picture ? .isSelected : [])
        .accessibilityIdentifier("recapPicture-\(p.rawValue)")
    }

    private func preview(_ image: UIImage?, _ content: RecapShare.Content) -> some View {
        RoundedRectangle(cornerRadius: 18).fill(RecapLook.rail)
            .overlay { if let image { Image(uiImage: image).resizable() } else { ProgressView() } }
            .clipShape(.rect(cornerRadius: 18))
            .aspectRatio(9 / 16, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel("A kép előnézete: \(RecapShare.spoken(content))")
    }

    /// The system hands the picture over from memory: no file of ours is left behind.
    @ViewBuilder private func share(_ image: UIImage?) -> some View {
        let label = RecapFinaleCapsule(title: "Megosztás", symbol: "square.and.arrow.up", bright: true)
        if let image {
            let picture = Image(uiImage: image)
            ShareLink(item: picture, preview: SharePreview("A tanévem", image: picture)) { label }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recapShareSend")
        } else {
            label.accessibilityHidden(true)
        }
    }
}
