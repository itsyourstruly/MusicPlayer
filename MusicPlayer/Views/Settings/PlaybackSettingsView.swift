import SwiftUI

/// Minimal, transparent playback configuration view for configuring track crossfade duration,
/// auto-playback transitions, queue behaviors, and audio display preferences with typographic state toggles
/// and long-press explanation sheets.
public struct PlaybackSettingsView: View {
    @Bindable var libraryStore: LibraryStore
    @Bindable var playerService: AudioPlayerService
    @Environment(\.isCapitalizationEnabled) private var isCaps: Bool
    @State private var activeDetail: SettingOptionDetail? = nil

    // Initialize with configured properties
    public init(libraryStore: LibraryStore, playerService: AudioPlayerService) {
        self.libraryStore = libraryStore
        self.playerService = playerService
    }

    // Main view layout structure
    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                // Crossfade
                crossfadeSection

                Divider()
                    .overlay(libraryStore.settings.appTheme.separatorColor.opacity(0.4))

                // Track Selection
                trackSelectionSection

                Divider()
                    .overlay(libraryStore.settings.appTheme.separatorColor.opacity(0.4))

                // General Playback
                generalPlaybackSection
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(libraryStore.settings.appTheme.backgroundColor.ignoresSafeArea())
        .navigationTitle(AppCapitalization.format("PLAYBACK", enabled: isCaps))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Write only values that actually differ: any assignment to an @Observable property notifies
            // observers even when the value is unchanged, and `settings` is read by nearly every view, so
            // unconditional writes here re-rendered the whole app during the push animation.
            let settings = libraryStore.settings
            if !settings.autoPlayNext { libraryStore.settings.autoPlayNext = true }
            if !playerService.autoPlayNext { playerService.autoPlayNext = true }
            if playerService.playTrackInCurrentQueue != settings.playTrackInCurrentQueue {
                playerService.playTrackInCurrentQueue = settings.playTrackInCurrentQueue
            }
            if playerService.tapToPlayNext != settings.tapToPlayNext {
                playerService.tapToPlayNext = settings.tapToPlayNext
            }
            if playerService.smoothSkippingEnabled != settings.smoothSkippingEnabled {
                playerService.smoothSkippingEnabled = settings.smoothSkippingEnabled
            }
            if playerService.rememberPlaybackPosition != settings.rememberPlaybackPosition {
                playerService.rememberPlaybackPosition = settings.rememberPlaybackPosition
            }
            if playerService.rememberPlaybackPositionMinMinutes != settings.rememberPlaybackPositionMinMinutes {
                playerService.rememberPlaybackPositionMinMinutes = settings.rememberPlaybackPositionMinMinutes
            }
        }
        .sheet(item: $activeDetail) { detail in
            SettingOptionDetailSheet(detail: detail)
                .environment(\.appTheme, libraryStore.settings.appTheme)
        }
    }

    // MARK: - Crossfade Section
    private var crossfadeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            TypographicToggleRow(
                title: "CROSSFADE",
                isOn: $libraryStore.settings.isCrossfadeEnabled,
                onToggle: {
                    playerService.isCrossfadeEnabled = libraryStore.settings.isCrossfadeEnabled
                    libraryStore.saveSettings()
                },
                onLongPress: { activeDetail = SettingOptionCatalog.crossfadeTracks }
            )

            if libraryStore.settings.isCrossfadeEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(AppCapitalization.format("DURATION", enabled: isCaps))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Text(String(format: "%.1FS", libraryStore.settings.crossfadeDuration))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(libraryStore.settings.appTheme.accentColor)
                    }

                    Slider(
                        value: $libraryStore.settings.crossfadeDuration,
                        in: 0.0...15.0,
                        step: 0.5
                    )
                    .tint(libraryStore.settings.appTheme.accentColor)
                    .onChange(of: libraryStore.settings.crossfadeDuration) { _, newDuration in
                        playerService.crossfadeDuration = newDuration
                        libraryStore.saveSettings()
                    }
                }
                .padding(.top, 4)
                .transition(.opacity)
            }

            TypographicToggleRow(
                title: "TRANSITION TRACKS WHEN SKIPPING",
                isOn: $libraryStore.settings.smoothSkippingEnabled,
                onToggle: {
                    libraryStore.saveSettings()
                    playerService.smoothSkippingEnabled = libraryStore.settings.smoothSkippingEnabled
                },
                onLongPress: { activeDetail = SettingOptionCatalog.smoothSkipping }
            )
        }
    }

    // MARK: - Track Selection Section
    private var trackSelectionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            TypographicToggleRow(
                title: "KEEP QUEUE WHEN PLAYING TRACK",
                isOn: $libraryStore.settings.playTrackInCurrentQueue,
                onToggle: {
                    if libraryStore.settings.playTrackInCurrentQueue {
                        libraryStore.settings.tapToPlayNext = false
                        playerService.tapToPlayNext = false
                    }
                    libraryStore.saveSettings()
                    playerService.playTrackInCurrentQueue = libraryStore.settings.playTrackInCurrentQueue
                },
                onLongPress: { activeDetail = SettingOptionCatalog.playTrackInQueue }
            )

            TypographicToggleRow(
                title: "TAP TO PLAY NEXT",
                isOn: $libraryStore.settings.tapToPlayNext,
                onToggle: {
                    if libraryStore.settings.tapToPlayNext {
                        libraryStore.settings.playTrackInCurrentQueue = false
                        playerService.playTrackInCurrentQueue = false
                    }
                    libraryStore.saveSettings()
                    playerService.tapToPlayNext = libraryStore.settings.tapToPlayNext
                },
                onLongPress: { activeDetail = SettingOptionCatalog.tapToPlayNext }
            )
        }
    }

    // MARK: - General Playback Section
    private var generalPlaybackSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                TypographicToggleRow(
                    title: "SAVE PLAYBACK POSITION (LONG TRACKS)",
                    isOn: $libraryStore.settings.rememberPlaybackPosition,
                    onToggle: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            libraryStore.saveSettings()
                            playerService.rememberPlaybackPosition = libraryStore.settings.rememberPlaybackPosition
                        }
                    },
                    onLongPress: { activeDetail = SettingOptionCatalog.rememberPlaybackPosition }
                )

                if libraryStore.settings.rememberPlaybackPosition {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(AppCapitalization.format("MIN TRACK LENGTH", enabled: isCaps))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Text("\(Int(libraryStore.settings.rememberPlaybackPositionMinMinutes)) \(AppCapitalization.format("MIN", enabled: isCaps))")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(libraryStore.settings.appTheme.accentColor)
                        }

                        Slider(
                            value: $libraryStore.settings.rememberPlaybackPositionMinMinutes,
                            in: 10.0...60.0,
                            step: 1.0
                        )
                        .tint(libraryStore.settings.appTheme.accentColor)
                        .onChange(of: libraryStore.settings.rememberPlaybackPositionMinMinutes) { _, _ in
                            libraryStore.saveSettings()
                            playerService.rememberPlaybackPositionMinMinutes = libraryStore.settings.rememberPlaybackPositionMinMinutes
                        }
                    }
                    .padding(.top, 4)
                    .transition(.opacity)
                }
            }
        }
    }
}
