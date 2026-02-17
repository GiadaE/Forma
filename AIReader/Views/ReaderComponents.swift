//
//  ReaderComponents.swift
//  AIReader
//
//  Reusable UI components for the Reader view.
//

import SwiftUI
import WebKit

// MARK: - WebView Wrapper

struct EPUBWebView: UIViewRepresentable {
    let webViewStore: WebViewStore

    func makeUIView(context: Context) -> WKWebView {
        let wv = webViewStore.webView
        wv.scrollView.contentInsetAdjustmentBehavior = .automatic
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) { }
}

// MARK: - Trailer Icon Button

struct TrailerIconButton: View {
    @Binding var isActive: Bool
    @Binding var isPulsing: Bool
    let action: () -> Void

    @State private var pulseScale: CGFloat = 1.0
    @State private var glowOpacity: Double = 0.0

    var body: some View {
        Button(action: action) {
            ZStack {
                // Glow effect when active
                if isActive {
                    Circle()
                        .fill(Color.purple.opacity(0.3))
                        .frame(width: 36, height: 36)
                        .blur(radius: 8)
                        .opacity(glowOpacity)

                    Circle()
                        .stroke(Color.purple.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 32, height: 32)
                        .scaleEffect(pulseScale)
                        .opacity(2 - pulseScale)
                }

                // Icon
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isActive ? Color.purple : Color.primary)
                    .scaleEffect(isActive ? 1.1 : 1.0)
            }
            .frame(width: 44, height: 44)
        }
        .onChange(of: isPulsing) { _, newValue in
            if newValue {
                startPulseAnimation()
            } else {
                stopPulseAnimation()
            }
        }
    }

    private func startPulseAnimation() {
        withAnimation(.easeOut(duration: 0.3)) {
            glowOpacity = 1.0
        }

        // Continuous pulse
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: false)) {
            pulseScale = 1.8
        }
    }

    private func stopPulseAnimation() {
        withAnimation(.easeOut(duration: 0.3)) {
            glowOpacity = 0
            pulseScale = 1.0
        }
    }
}

// MARK: - Map Toggle Button

struct MapToggleButton: View {
    @Binding var isEnabled: Bool
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isEnabled ? "map.fill" : "map")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isEnabled ? Color.green : Color.primary)
                .scaleEffect(isEnabled ? 1.1 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: isEnabled)
                .frame(width: 44, height: 44)
        }
    }
}

// MARK: - Summary Mode Sheet

struct SummaryModeSheet: View {
    @Binding var isPresented: Bool
    let onSelectMode: (SummaryMode) -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Choose Summary Mode")
                .font(.headline)
                .padding(.top, 20)

            VStack(spacing: 12) {
                Button {
                    isPresented = false
                    onSelectMode(.chapterOverview)
                } label: {
                    HStack {
                        Image(systemName: "doc.text")
                            .font(.title2)
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Chapter Overview")
                                .font(.headline)
                            Text("One summary for the entire chapter")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)

                Button {
                    isPresented = false
                    onSelectMode(.sectionSummaries)
                } label: {
                    HStack {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.title2)
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Section Summaries")
                                .font(.headline)
                            Text("Chapter split into sections with summaries")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal)

            Spacer()
        }
    }
}

// MARK: - Bottom Toolbar Button

struct BottomToolbarButton: View {
    let icon: String
    let isActive: Bool
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(Color.green)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(isActive ? .green : .gray)
                }
            }
            .frame(width: 44, height: 44)
            .background(isActive ? Color.green.opacity(0.15) : Color.clear)
            .clipShape(Circle())
        }
        .animation(.easeInOut(duration: 0.2), value: isActive)
    }
}
