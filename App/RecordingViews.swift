import AVKit
import CaptureMedia
import StitchCore
import SwiftUI

struct RecordingHelp: View {
    var dismiss: () -> Void
    var openPicker: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    step("record.start", "record.start.detail", symbol: "record.circle")
                    step("record.scroll", "record.scroll.detail", symbol: "arrow.up.and.down")
                    step("record.finish", "record.finish.detail", symbol: "square.and.arrow.down")
                    Text("record.limit")
                        .font(.footnote)
                        .foregroundStyle(Palette.subdued)
                }
                .padding(22)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                Button(action: openPicker) {
                    Label("record.choose", systemImage: "film").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .padding()
                .background(.bar)
                .accessibilityIdentifier("record.choose")
            }
            .navigationTitle("record.help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("general.close", action: dismiss) } }
        }
    }

    private func step(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.green)
                .frame(width: 42, height: 42)
                .background(Palette.mint, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Palette.subdued)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct RecordingTrim: View {
    let input: RecordingInput
    @ObservedObject var workspace: Workspace
    @State private var player: AVPlayer
    @State private var start: Double
    @State private var end: Double

    init(input: RecordingInput, workspace: Workspace) {
        self.input = input
        self.workspace = workspace
        _player = State(initialValue: AVPlayer(url: input.url))
        _start = State(initialValue: input.initialRange.start)
        _end = State(initialValue: input.initialRange.end)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("trim.video.detail").foregroundStyle(Palette.subdued)
                    VideoPlayer(player: player)
                        .frame(height: 255)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                    slider("trim.start", value: Binding(get: { start }, set: { new in
                        start = new
                        if end < start + minimum { end = min(input.duration, start + minimum) }
                        seek(new)
                    }), range: 0...max(0.01, input.duration - minimum))
                    slider("trim.end", value: Binding(get: { end }, set: { new in
                        end = new
                        if start > end - minimum { start = max(0, end - minimum) }
                        seek(max(0, new - 0.05))
                    }), range: minimum...max(minimum + 0.01, input.duration))
                    if !valid {
                        Text("error.range").font(.footnote).foregroundStyle(Palette.warning)
                    }
                }
                .padding(22)
                .frame(maxWidth: 550)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle("trim.video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("general.cancel") { workspace.closeTrim(input) }.disabled(workspace.job != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    player.pause()
                    workspace.convert(input, range: VideoRange(start: start, end: end))
                } label: {
                    Label("trim.convert", systemImage: "arrow.down.to.line").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!valid || workspace.job != nil)
                .padding()
                .background(.bar)
                .accessibilityIdentifier("trim.convert")
            }
        }
        .onAppear { player.isMuted = true; seek(start) }
        .onDisappear { player.pause() }
        .overlay { if let job = workspace.job { WorkOverlay(job: job, cancel: workspace.cancel) } }
        .alert(item: $workspace.notice) { makeNotice($0) }
    }

    private var minimum: Double { min(0.25, input.duration) }
    private var valid: Bool { end > start && end - start <= Recording.maximumDuration && end <= input.duration }

    private func slider(_ label: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.headline)
                Spacer()
                Text(value.wrappedValue, format: .number.precision(.fractionLength(1)))
                    .monospacedDigit()
                Text("trim.seconds")
            }
            Slider(value: value, in: range) { Text(label) }
                .accessibilityValue(Text(L10n.format("trim.readout", value.wrappedValue)))
        }
    }

    private func seek(_ time: Double) {
        player.pause()
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}
